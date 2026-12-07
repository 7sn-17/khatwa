import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'shared_preferences_provider.g.dart';

/// The loaded [SharedPreferences] instance.
///
/// Overridden in `main()` once `SharedPreferences.getInstance()` resolves; the
/// thrown default keeps it from being read before that.
@riverpod
SharedPreferences sharedPreferences(Ref ref) =>
    throw UnimplementedError('Override in main()');
