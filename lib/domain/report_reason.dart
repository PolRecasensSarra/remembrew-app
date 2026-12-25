import '../l10n/l10n.dart';

/// Why a coffee of the Coffee DB is reported. The names are the values of
/// `states.reportReason` in schema/catalog.json (a test keeps them equal); the
/// order here is the one on screen.
enum ReportReason {
  wrongData,
  duplicate,
  spam,
  offensive,
  copyright,
  other;

  String get label => switch (this) {
    wrongData => l10n.reasonWrongData,
    duplicate => l10n.reasonDuplicate,
    spam => l10n.reasonSpam,
    offensive => l10n.reasonOffensive,
    copyright => l10n.reasonCopyright,
    other => l10n.reasonOther,
  };
}
