import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'shared_preferences_provider.g.dart';

/// The loaded [SharedPreferences] instance.
///
/// Overridden in `main()` once `SharedPreferences.getInstance()` resolves; the
/// thrown default keeps it from being read before that. Kept alive because it is
/// a process-wide singleton that the long-lived group providers read.
@Riverpod(keepAlive: true)
SharedPreferences sharedPreferences(Ref ref) =>
    throw UnimplementedError('Override in main()');
