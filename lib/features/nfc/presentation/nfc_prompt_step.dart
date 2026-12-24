/// What the chip step is currently doing. The passport sheet draws each
/// phase; see `passport/presentation/sheet/`.
enum NfcPhase { idle, waiting, reading, success, failed }
