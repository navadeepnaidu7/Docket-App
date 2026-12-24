import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/validation/document_validators.dart';
import '../../../shared/prompt_flow/prompt_flow_controller.dart';
import '../../../shared/prompt_flow/prompt_step.dart';
import '../../../shared/prompt_flow/widgets/prompt_inputs.dart';
import '../../../shared/prompt_flow/widgets/prompt_slot_input.dart';
import '../../../shared/widgets/completion_celebration.dart';
import '../../mrz_scanner/domain/mrz_result.dart';
import '../../nfc/application/bac_key_format.dart';
import '../../nfc/application/chip_payload.dart';
import '../../nfc/application/nfc_service.dart';
import '../../nfc/domain/nfc_failure.dart';
import '../../nfc/presentation/nfc_prompt_step.dart';
import '../../mrz_scanner/presentation/mrz_scanner_screen.dart';
import '../../dashboard/application/wallet_order_provider.dart';
import '../application/passport_list_provider.dart';
import '../domain/passport_profile.dart';
import 'flow/passport_prompt_flow.dart';
import 'sheet/passport_sheet.dart';
import 'sheet/passport_stage.dart';

/// Which kind of passport the user said they were adding.
///
/// Passed in explicitly rather than set as a side effect on a shared draft
/// before pushing the route. The chip route exists only for [ePassport], so a
/// "Regular passport" is never offered a chip read it does not have — the
/// screen this replaces asked, then ignored the answer.
enum PassportKind { ePassport, regular }

class PassportPromptScreen extends ConsumerStatefulWidget {
  const PassportPromptScreen({super.key, required this.kind});

  final PassportKind kind;

  @override
  ConsumerState<PassportPromptScreen> createState() =>
      _PassportPromptScreenState();
}

class _PassportPromptScreenState extends ConsumerState<PassportPromptScreen> {
  late final PromptFlowController _flow;
  final NfcService _nfc = NfcService();
  final PassportStage _stage = PassportStage();
  String? _shownStep;
  Timer? _onward;

  NfcPhase _nfcPhase = NfcPhase.idle;
  NfcFailure? _nfcFailure;

  /// Consecutive BAC failures. The second one pads the document number to
  /// nine characters, which some issuers require.
  int _bacAttempts = 0;

  @override
  void initState() {
    super.initState();
    _flow = PromptFlowController(
      steps: buildPassportFlow(),
      initialFlags: <String, bool>{
        PassportFlag.isEPassport: widget.kind == PassportKind.ePassport,
      },
    );
    _flow.addListener(_arrived);
  }

  /// Starts the chip read as soon as its step appears, the way a card
  /// reader sheet does: holding the phone to the cover is the whole action.
  void _arrived() {
    final String id = _flow.current.id;
    if (id == _shownStep) return;
    _shownStep = id;
    if (id == PassportField.nfcRead && _nfcPhase == NfcPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _flow.current.id == PassportField.nfcRead) _readChip();
      });
    }
  }

  @override
  void dispose() {
    _onward?.cancel();
    _flow.removeListener(_arrived);
    _nfc.stopNfcRead();
    _flow.dispose();
    super.dispose();
  }

  // -- Chip -------------------------------------------------------------------

  Future<void> _readChip() async {
    // Final gate before touching the platform channel. The empty-is-valid date
    // validators meant a read could previously start with no BAC data at all
    // and come back as an opaque INVALID_ARGS.
    final Map<String, String> errors = DocumentValidators.validateBacTriple(
      passportNumber: _flow.state.value(PassportField.passportNumber),
      dateOfBirth: _flow.state.value(PassportField.dateOfBirth),
      expiryDate: _flow.state.value(PassportField.expiryDate),
    );
    if (errors.isNotEmpty) {
      setState(() {
        _nfcPhase = NfcPhase.failed;
        _nfcFailure = NfcFailure.fromCode('INVALID_ARGS');
      });
      return;
    }

    final String raw = _flow.state.value(PassportField.passportNumber);
    final String number = _bacAttempts > 0
        ? BacKeyFormat.padDocumentNumber(raw)
        : BacKeyFormat.toBacDocumentNumber(raw);
    final String? dob = BacKeyFormat.toBacDate(
      _flow.state.value(PassportField.dateOfBirth),
    );
    final String? expiry = BacKeyFormat.toBacDate(
      _flow.state.value(PassportField.expiryDate),
    );

    if (dob == null || expiry == null) {
      setState(() {
        _nfcPhase = NfcPhase.failed;
        _nfcFailure = NfcFailure.fromCode('INVALID_ARGS');
      });
      return;
    }

    setState(() {
      _nfcPhase = NfcPhase.waiting;
      _nfcFailure = null;
    });
    HapticService.impact();

    try {
      final Map<String, dynamic>? chip = await _nfc.startNfcRead(
        passportNumber: number,
        dateOfBirth: dob,
        expiryDate: expiry,
      );
      if (!mounted) return;

      if (chip == null) {
        setState(() => _nfcPhase = NfcPhase.idle);
        return;
      }

      _bacAttempts = 0;
      _applyChip(chip);
    } on NfcException catch (e) {
      if (!mounted) return;
      if (e.code == 'BAC_FAILED') _bacAttempts++;

      final NfcFailure failure = NfcFailure.fromCode(
        e.code,
        attempt: _bacAttempts,
      );
      if (failure.isSilent) {
        setState(() => _nfcPhase = NfcPhase.idle);
        return;
      }

      HapticService.error();
      setState(() {
        _nfcPhase = NfcPhase.failed;
        _nfcFailure = failure;
      });
    }
  }

  /// Folds a chip payload into the flow.
  ///
  /// The chip is the most trustworthy source there is, so its values take over
  /// from what was typed, and review marks them as chip-sourced. Mapping lives
  /// in [ChipPayload] so every DG field that reaches the card is covered —
  /// previously DG1 dates, DG2 photo, DG11 place of birth and DG12 issue
  /// metadata were read natively but only a subset was folded into the flow,
  /// and even that subset was dropped again on save.
  void _applyChip(Map<String, dynamic> chip) {
    _flow.applyScan(ChipPayload.toFlowValues(chip), source: FieldSource.chip);
    _flow.setFlag(PassportFlag.chipRead, value: true);

    HapticService.success();
    setState(() => _nfcPhase = NfcPhase.success);
    // The check is the confirmation; there is nothing to decide here.
    _onward?.cancel();
    _onward = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || _flow.current.id != PassportField.nfcRead) return;
      if (_nfcPhase == NfcPhase.success) _flow.next();
    });
  }

  /// Sends the user to the field most likely to be wrong, and back here after.
  void _recover(NfcRecovery action) {
    switch (action) {
      case NfcRecovery.retry:
        _readChip();
      case NfcRecovery.fixDetails:
        setState(() => _nfcPhase = NfcPhase.idle);
        _flow.jumpTo(
          PassportField.passportNumber,
          returnTo: PassportField.nfcRead,
        );
      case NfcRecovery.continueWithout:
        // Giving up on the chip means nothing else will supply the name,
        // nationality or sex, so those steps have to come back.
        setState(() => _nfcPhase = NfcPhase.idle);
        _flow.setFlag(PassportFlag.chipSkipped, value: true);
        _flow.next();
      case NfcRecovery.openSettings:
      case NfcRecovery.none:
        setState(() => _nfcPhase = NfcPhase.idle);
    }
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  void _onPrimary() {
    final PromptStep step = _flow.current;

    if (step.id == PassportField.review) {
      _save();
      return;
    }

    if (step.id == PassportField.method) {
      // The route tiles commit this step themselves.
      return;
    }

    if (step.id == PassportField.nfcRead) {
      switch (_nfcPhase) {
        case NfcPhase.idle:
          _readChip();
        case NfcPhase.failed:
          _recover(_nfcFailure?.primary ?? NfcRecovery.retry);
        case NfcPhase.waiting:
        case NfcPhase.reading:
          _nfc.stopNfcRead();
          setState(() => _nfcPhase = NfcPhase.idle);
        case NfcPhase.success:
          _flow.next();
      }
      return;
    }

    _flow.next();
  }

  /// Auto-advance once the slot row is full. Deferred a frame so the field
  /// is not disposed in the middle of [TextField.onChanged].
  void _advanceWhenFilled(String stepId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_flow.current.id != stepId) return;
      if (_flow.next()) HapticService.select();
    });
  }

  void _choosePath(PromptPath path) {
    HapticService.select();
    _flow.setPath(path);
    if (path == PromptPath.scan) {
      _openScanner();
      return;
    }
    _flow.next();
  }

  /// Opens the camera, then folds whatever it read into the flow.
  ///
  /// A cancelled or failed scan does not dead-end: the flow continues on the
  /// manual route with whatever was already collected. The screen this
  /// replaces returned the user to the method chooser with no explanation.
  Future<void> _openScanner() async {
    final MrzResult? result = await Navigator.of(context).push<MrzResult>(
      MaterialPageRoute<MrzResult>(builder: (_) => const MrzScannerScreen()),
    );

    if (!mounted) return;

    if (result == null) {
      _flow.setPath(PromptPath.manual);
      _flow.next();
      return;
    }

    // Every field the MRZ carries, including the ones the old screen collected
    // and then dropped on the floor: gender, the raw lines, issuing country.
    _flow.applyScan(
      <String, String>{
        PassportField.name: result.displayName,
        PassportField.passportNumber: result.passportNumber,
        PassportField.dateOfBirth: result.dateOfBirth,
        PassportField.expiryDate: result.expiryDate,
        PassportField.nationality: result.nationality,
        PassportField.gender: normaliseGender(result.gender),
        'mrzRaw': <String>[
          result.rawLine1,
          result.rawLine2,
        ].where((String l) => l.isNotEmpty).join('\n'),
        'capturedImagePath': result.capturedImagePath,
      },
      source: FieldSource.scanned,
      // A checksum mismatch is shown as "double-check this" rather than
      // blocking, but it is never presented as confirmed.
      trusted: result.checksumValid,
    );
    _flow.next();
  }

  void _save() {
    final PromptFlowState s = _flow.state;

    // Every field the card paints must come through here. Chip reads used to
    // land placeOfBirth / issueDate / issuingAuthority / photoBase64 in the
    // flow and then drop them on this constructor, so the wallet card showed
    // em-dashes and a placeholder portrait after a successful NFC read.
    final PassportProfile profile = PassportProfile(
      name: s.value(PassportField.name).trim(),
      passportNumber: s.value(PassportField.passportNumber).trim(),
      nationality: s.value(PassportField.nationality).trim().toUpperCase(),
      dateOfBirth: s.value(PassportField.dateOfBirth),
      expiryDate: s.value(PassportField.expiryDate),
      imagePath: s.value('capturedImagePath'),
      mrzRaw: s.value('mrzRaw'),
      photoBase64: s.value('photoBase64'),
      placeOfBirth: s.value('placeOfBirth').trim(),
      issueDate: s.value('issueDate'),
      issuingAuthority: s.value('issuingAuthority').trim(),
      gender: normaliseGender(s.value(PassportField.gender)),
      isEPassport: widget.kind == PassportKind.ePassport,
    );

    HapticService.success();
    SoundService.success();
    ref.read(passportListProvider.notifier).addPassport(profile);
    ref.read(walletOrderProvider.notifier).updateOrderOnItemAdded(profile.id);
    showWalletSaveCelebration(
      context,
      successTitle: 'Your passport is added',
      successDescription: "It's stored on this device.",
    );
  }

  // ── Step bodies ────────────────────────────────────────────────────────────

  static const Map<String, PassportMark> _marks = <String, PassportMark>{
    PassportField.name: PassportMark.name,
    PassportField.passportNumber: PassportMark.number,
    PassportField.dateOfBirth: PassportMark.dateOfBirth,
    PassportField.expiryDate: PassportMark.expiry,
    PassportField.nationality: PassportMark.nationality,
    PassportField.gender: PassportMark.sex,
  };

  /// Title and line for asking a field, then the title for checking a
  /// scanned one.
  static const Map<String, (String, String, String)> _fieldCopy =
      <String, (String, String, String)>{
        PassportField.name: (
          'Your Name',
          'As printed, including any middle names.',
          'Check Your Name',
        ),
        PassportField.passportNumber: (
          'Passport Number',
          'Printed at the top right of the photo page.',
          'Check the Number',
        ),
        PassportField.dateOfBirth: (
          'Date of Birth',
          'Day, month and year.',
          'Check Date of Birth',
        ),
        PassportField.expiryDate: (
          'Expiry Date',
          'Day, month and year.',
          'Check Expiry Date',
        ),
        PassportField.nationality: (
          'Nationality',
          'The three-letter code, like IND.',
          'Check Nationality',
        ),
        PassportField.gender: (
          'Sex',
          'As printed on the photo page.',
          'Check Sex',
        ),
      };

  /// Everything the sheet shows for the current step.
  _Step _describe() {
    final PromptStep step = _flow.current;
    final String id = step.id;
    final PromptFlowState s = _flow.state;

    if (id == PassportField.method) {
      _stage.show(PassportBeat.start);
      return _Step(
        key: 'method',
        title: 'Add Your Passport',
        body: const <SheetRun>[
          SheetRun('Scan the '),
          SheetRun('photo page', 1.2),
          SheetRun(' and Docket fills in the rest.'),
        ],
        primary: 'Scan Photo Page',
        onPrimary: () => _choosePath(PromptPath.scan),
        link: 'Enter Details Manually',
        onLink: () => _choosePath(PromptPath.manual),
      );
    }

    if (id == PassportField.review) {
      final bool verified = s.flag(PassportFlag.chipRead);
      _stage.show(PassportBeat.review);
      final List<(String, String, String)> rows = <(String, String, String)>[
        (PassportField.name, 'Name', s.value(PassportField.name)),
        (
          PassportField.passportNumber,
          'Number',
          s.value(PassportField.passportNumber),
        ),
        (
          PassportField.dateOfBirth,
          'Date of birth',
          _date(s.value(PassportField.dateOfBirth)),
        ),
        (
          PassportField.expiryDate,
          'Expires',
          _date(s.value(PassportField.expiryDate)),
        ),
        (
          PassportField.nationality,
          'Nationality',
          s.value(PassportField.nationality),
        ),
        (PassportField.gender, 'Sex', _sex(s.value(PassportField.gender))),
      ];
      return _Step(
        key: 'review',
        title: 'Ready to Add',
        body: const <SheetRun>[SheetRun('Tap a detail to change it.')],
        input: PassportReviewList(
          rows: rows,
          chipVerified: verified,
          onEdit: (String stepId) =>
              _flow.jumpTo(stepId, returnTo: PassportField.review),
        ),
        inputHeight: PassportReviewList.heightFor(
          rows.length,
          chipVerified: verified,
        ),
        primary: 'Add to Wallet',
        onPrimary: _save,
      );
    }

    if (id == PassportField.nfcRead) return _chipStep();

    // A field of the photo page.
    _stage.show(PassportBeat.field, focus: _marks[id]);
    final (String ask, String hint, String check) =
        _fieldCopy[id] ?? (step.question(s), step.helper?.call(s) ?? '', '');
    final bool confirming = _flow.isConfirming;
    final bool trusted = _flow.state.flags['trustedScan'] ?? true;
    return _Step(
      key: '$id${confirming ? '-check' : ''}',
      title: confirming ? check : ask,
      body: <SheetRun>[
        SheetRun(
          !confirming
              ? hint
              : s.sourceOf(id) == FieldSource.chip
              ? 'Read from the chip.'
              : trusted
              ? 'Read from the photo page.'
              : 'The scan was unclear. Check it against the page.',
        ),
      ],
      input: _input(step),
      inputHeight: step.kind == PromptStepKind.choice && !confirming
          ? 64.0 * step.choices.length
          : 96,
      error: _flow.currentError,
      primary: confirming ? "That's Right" : 'Continue',
      onPrimary: _onPrimary,
      link: step.skippable && !confirming ? 'Skip for Now' : null,
      onLink: _flow.skip,
    );
  }

  _Step _chipStep() {
    switch (_nfcPhase) {
      case NfcPhase.idle:
      case NfcPhase.waiting:
      case NfcPhase.reading:
        final bool reading = _nfcPhase != NfcPhase.idle;
        _stage.show(PassportBeat.chipWaiting);
        return _Step(
          key: 'chip',
          title: 'Place Phone on Back Cover',
          body: const <SheetRun>[
            SheetRun('Keep it in place until the chip is read.'),
          ],
          // The read starts by itself; this only shows if it was stopped.
          primary: reading ? null : 'Start Reading',
          onPrimary: _onPrimary,
          link: 'Skip the Chip',
          onLink: _skipChip,
        );
      case NfcPhase.success:
        _stage.show(PassportBeat.chipDone);
        return const _Step(
          key: 'chip-done',
          title: 'Chip Read',
          body: <SheetRun>[
            SheetRun('Your details came straight from the chip.'),
          ],
        );
      case NfcPhase.failed:
        _stage.show(PassportBeat.chipFailed);
        final NfcFailure? failure = _nfcFailure;
        final NfcRecovery? second = failure?.secondary;
        return _Step(
          key: 'chip-failed-${failure?.code}-$_bacAttempts',
          title: failure?.title ?? 'The Chip Did Not Read',
          body: <SheetRun>[SheetRun(failure?.body ?? '')],
          primary: _labelFor(failure?.primary),
          onPrimary: _onPrimary,
          link: second == null || second == NfcRecovery.none
              ? null
              : _labelFor(second),
          onLink: _onSecondary,
        );
    }
  }

  void _skipChip() {
    if (_nfcPhase == NfcPhase.waiting || _nfcPhase == NfcPhase.reading) {
      _nfc.stopNfcRead();
    }
    _recover(NfcRecovery.continueWithout);
  }

  Widget _input(PromptStep step) {
    // A value that came from a scan or the chip is confirmed, not re-asked.
    if (_flow.isConfirming) {
      return Align(
        alignment: Alignment.topCenter,
        child: PromptConfirmValue(
          value: _flow.state.value(step.id),
          source: _flow.state.sourceOf(step.id),
          mono: step.style == PromptInputStyle.mono,
          trusted: _flow.state.flags['trustedScan'] ?? true,
          onChange: () => _flow.setValue(step.id, _flow.state.value(step.id)),
        ),
      );
    }

    if (step.id == PassportField.passportNumber ||
        step.kind == PromptStepKind.date) {
      final String stepId = step.id;
      return Align(
        alignment: Alignment.topCenter,
        child: PromptSlotInput(
          key: ValueKey<String>(stepId),
          value: _flow.state.value(stepId),
          label: step.label ?? stepId,
          isDate: step.kind == PromptStepKind.date,
          hasError: _flow.currentError != null,
          onChanged: (String value) => _flow.setValue(stepId, value),
          onSubmitted: _onPrimary,
          onComplete: () => _advanceWhenFilled(stepId),
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: switch (step.kind) {
        PromptStepKind.choice => PromptChoiceList(
          choices: step.choices,
          value: _flow.state.value(step.id),
          onChanged: (String v) => _flow.setValue(step.id, v),
        ),
        _ => PromptTextInput(
          step: step,
          value: _flow.state.value(step.id),
          hasError: _flow.currentError != null,
          onChanged: (String v) => _flow.setValue(step.id, v),
          onSubmitted: _onPrimary,
        ),
      },
    );
  }

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// 1990-01-31 as 31 Jan 1990; anything else as it is.
  static String _date(String iso) {
    final RegExpMatch? m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(iso);
    if (m == null) return iso;
    final int month = int.parse(m.group(2)!);
    if (month < 1 || month > 12) return iso;
    return '${int.parse(m.group(3)!)} ${_months[month - 1]} ${m.group(1)}';
  }

  static String _sex(String code) => switch (code) {
    'M' => 'Male',
    'F' => 'Female',
    'X' => 'Unspecified',
    _ => code,
  };

  static String _labelFor(NfcRecovery? action) => switch (action) {
    NfcRecovery.retry => 'Try Again',
    NfcRecovery.fixDetails => 'Check My Details',
    NfcRecovery.continueWithout => 'Continue Without the Chip',
    NfcRecovery.openSettings => 'Open Settings',
    _ => 'Continue',
  };

  void _onSecondary() {
    if (_flow.current.id == PassportField.nfcRead) {
      _recover(
        _nfcPhase == NfcPhase.failed
            ? (_nfcFailure?.secondary ?? NfcRecovery.none)
            : NfcRecovery.continueWithout,
      );
      return;
    }
    _flow.skip();
  }

  /// Unwinds one step, or leaves when there is nowhere left to go.
  ///
  /// `Navigator.pop`, never `maybePop`: that would consult this screen's own
  /// PopScope and re-enter the handler.
  void _back() {
    if (_flow.current.id == PassportField.nfcRead &&
        (_nfcPhase == NfcPhase.waiting || _nfcPhase == NfcPhase.reading)) {
      _nfc.stopNfcRead();
      setState(() => _nfcPhase = NfcPhase.idle);
    }
    if (_flow.back()) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _flow,
      builder: (BuildContext context, Widget? _) {
        final _Step step = _describe();
        return PassportSheet(
          stage: _stage,
          copyKey: step.key,
          title: step.title,
          body: step.body,
          input: step.input,
          inputHeight: step.inputHeight,
          error: step.error,
          canPop: _flow.isFirstStep,
          onBack: _back,
          primaryLabel: step.primary,
          onPrimary: step.onPrimary,
          linkLabel: step.link,
          onLink: step.onLink,
        );
      },
    );
  }
}

/// One step as the sheet shows it.
class _Step {
  const _Step({
    required this.key,
    required this.title,
    required this.body,
    this.primary,
    this.onPrimary,
    this.input,
    this.inputHeight = 0,
    this.error,
    this.link,
    this.onLink,
  });

  final String key;
  final String title;
  final List<SheetRun> body;
  final Widget? input;
  final double inputHeight;
  final String? error;
  final String? primary;
  final VoidCallback? onPrimary;
  final String? link;
  final VoidCallback? onLink;
}
