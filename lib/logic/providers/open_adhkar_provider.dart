import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_adhkar_provider.g.dart';

/// A request, from an adhkar reminder tap, to open one adhkar section.
///
/// The category travels as its stable key (`morning`, `evening`, `sleep`) so
/// logic never imports a UI presentation enum; the shell maps it and opens the
/// existing reading screen. Kept alive so a cold-start tap survives until the
/// shell is built.
@Riverpod(keepAlive: true)
class OpenAdhkar extends _$OpenAdhkar {
  @override
  String? build() => null;

  /// Asks the shell to open [categoryKey]'s adhkar reading screen.
  void request(String categoryKey) {
    if (state == categoryKey) return;
    state = categoryKey;
  }

  /// The shell has opened it, so it must not be applied twice.
  void consumed() => state = null;
}
