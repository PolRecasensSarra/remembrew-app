/// Why a coffee of the Coffee DB is reported. The names are the values of
/// `states.reportReason` in schema/catalog.json (a test keeps them equal); the
/// order here is the one on screen.
enum ReportReason {
  wrongData('Wrong details'),
  duplicate('Duplicate'),
  spam('Spam'),
  offensive('Offensive'),
  copyright('Copyright'),
  other('Other');

  const ReportReason(this.label);

  final String label;
}
