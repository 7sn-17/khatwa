/// Why an update document could not be read from **any** mirror.
///
/// This is the only thing the UI is allowed to know about the fallback: the
/// tiers themselves, their URLs and their errors never leave the data layer.
/// The `kind` is mapped to one short, honest sentence at the presentation edge.
enum UpdateFailureKind {
  /// No mirror could be reached at all (DNS/socket failure on every tier).
  offline,

  /// Every mirror that was tried ran out of time.
  timeout,

  /// Mirrors answered, but with an error status or an unreadable document.
  server,

  /// A mirror answered with something that is not the expected JSON.
  malformed,

  /// Anything else (a programming error, a cancelled client, …).
  unknown,
}

/// The single failure a check reports after every mirror was exhausted.
///
/// [detail] is developer-facing only (it names the tier and the exception) and
/// must never be shown to a user; [kind] is what the UI localizes.
class UpdateFailure implements Exception {
  /// Creates a failure.
  const UpdateFailure(this.kind, {this.detail = ''});

  /// The one class of problem the user needs to understand.
  final UpdateFailureKind kind;

  /// Per-tier diagnostics, joined; for logs and the debug card only.
  final String detail;

  /// Collapses every attempt into one honest cause.
  ///
  /// A mirror that *answered* with an error status is the strongest signal: it
  /// proves the device is online, so the server is the one at fault. Only when
  /// nothing answered does the problem belong to the connection or the clock.
  static UpdateFailureKind dominant(List<UpdateFailure> failures) {
    if (failures.isEmpty) return UpdateFailureKind.unknown;
    if (failures.any((f) => f.kind == UpdateFailureKind.server)) {
      return UpdateFailureKind.server;
    }
    if (failures.any((f) => f.kind == UpdateFailureKind.malformed)) {
      return UpdateFailureKind.server;
    }
    if (failures.any((f) => f.kind == UpdateFailureKind.timeout)) {
      return UpdateFailureKind.timeout;
    }
    if (failures.any((f) => f.kind == UpdateFailureKind.offline)) {
      return UpdateFailureKind.offline;
    }
    return UpdateFailureKind.unknown;
  }

  @override
  String toString() =>
      'UpdateFailure(${kind.name}${detail.isEmpty ? '' : ': $detail'})';
}
