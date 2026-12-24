# Passport add sheet

Status: implemented (18 December 2026). The passport flow drawn the way a system setup sheet
draws a card reader or a watch passcode: flat objects on a black page and a few words in the
middle. Source: `lib/features/passport/presentation/sheet/` and `passport_prompt_screen.dart`.

## Decisions

- Flat, seen straight on. No perspective or 3D turns: objects are set apart by tone, a
  hairline edge, a soft shadow and overlap. Revised the same day from a tilted 3D first pass,
  by owner direction, against the card reader and watch passcode references.
- Always dark, in both app themes.
- Words sit in the middle under the picture: a short title and one line, then a link for the
  quieter choice (Enter Details Manually, Skip the Chip, Skip for Now). Onboarding keeps its
  longer copy; this flow does not. A compact white button sits at the bottom only when the
  step needs one.
- The photo page is the main object: a heading band, a photograph well, details as bars and
  the machine-readable lines as dots, so no real or invented data is ever shown. The start
  scans it with a white line; on each detail step only that field and its part of the
  machine-readable lines are white.
- The chip step shows the closed cover. A phone rises from below onto it, rests, sinks away
  and comes back until the chip answers, its lower half fading into the page. The read
  starts by itself when the step appears; Start Reading only shows if it was stopped.
- Success draws a white check on the phone and moves on to review after 1.5 seconds. A
  failure lights the chip symbol and keeps the recovery copy and actions from `NfcFailure`.
- Back during a read stops it and returns a step.
- Transitions: objects hand over in sequence, the outgoing one blurring away slightly smaller
  before the next sharpens into place; never two objects blurred over each other. Words and
  buttons cross through blur. When the keyboard or a long answer needs room, the picture
  shrinks first and then gives way.
- Review is a plain list (grey label, white value, hairlines) with no panel behind it.
- Unchanged: the flow definition and its validation, every chip recovery path, the camera
  scanner and the save celebration.

## Notes

- Only the motion curves are shared with onboarding
  (`features/onboarding/presentation/graphite/graphite_motion.dart`).
- Review frames: `flutter test --no-pub tool/passport_flow_preview_test.dart` writes every
  state and three transitions, frame by frame, to `build/passport-flow-preview`.
- Not yet checked on a phone: frame rate, the real keyboard, and a real NFC read through these
  screens.
