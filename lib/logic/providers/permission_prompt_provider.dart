import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/services/permission_prompt_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'permission_prompt_provider.g.dart';

/// The record of which first-run permission explanations have been shown.
@Riverpod(keepAlive: true)
PermissionPromptStore permissionPromptStore(Ref ref) =>
    PermissionPromptStore(ref.watch(sharedPreferencesProvider));
