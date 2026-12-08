/// The "what's new" decision logic.
///
/// Pure Dart so the two rules that keep the dialog honest — show it **once per
/// patch**, and **never on a fresh install** — are unit-tested without Flutter.
library;

/// A patch that has just started running and has not been announced yet.
class WhatsNew {
  /// Creates an announcement.
  const WhatsNew({required this.seq, this.notes, this.versionName});

  /// The running patch's `seq`.
  final int seq;

  /// The notes published with the patch, when the app kept them.
  final String? notes;

  /// The base build's marketing version, when known.
  final String? versionName;
}

/// Whether the "what's new" dialog should be shown on this cold start.
///
/// It shows only when the patch the app *just installed* is the one now running
/// and it has not been announced yet. A fresh install, a rolled-back or failing
/// patch, and an already-announced patch all return false.
bool shouldAnnouncePatch({
  required bool hasLaunchedBefore,
  required int? bootedSeq,
  required int pendingSeq,
  required int announcedSeq,
  required bool bootHealthy,
}) {
  if (!hasLaunchedBefore) return false; // fresh install: nothing to announce
  if (pendingSeq <= 0) return false; // we installed nothing
  if (bootedSeq == null) return false; // no patch is running
  if (!bootHealthy) return false; // a patch that fails is not news
  if (bootedSeq != pendingSeq) return false; // rolled back or replaced
  if (bootedSeq <= announcedSeq) return false; // already shown once
  return true;
}

/// Turns release notes into display lines: blanks dropped and a leading bullet
/// marker stripped, so `- fix` and plain lines render the same way.
List<String> whatsNewLines(String? notes) {
  if (notes == null) return const <String>[];
  return notes
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .map((line) => line.replaceFirst(RegExp(r'^[-*•]\s*'), ''))
      .toList(growable: false);
}
