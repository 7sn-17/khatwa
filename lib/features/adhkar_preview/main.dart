/// The Adhkar **preview** entry point — a temporary, isolated harness.
///
///     flutter run -t lib/features/adhkar_preview/main.dart
///
/// It exists for one reason: to let the owner inspect the real Adhkar screen on
/// a real Android device before approving any integration or merge. It is **not
/// part of the app**: nothing in `lib/` outside this folder imports it, it
/// registers no route and no provider of the app's, and it touches no backend,
/// Firebase, credential or existing feature. `test/features/adhkar_preview/`
/// enforces all of that, and `docs/adhkar-preview.md` lists what to delete.
library;

import 'package:khatwa/features/adhkar_preview/adhkar_preview_app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // There is no `ProviderScope`, on purpose. The Adhkar screen reads no
  // provider, and the isolation test keeps it that way — so this harness cannot
  // quietly grow a dependency on production state, and a provider read here
  // would fail loudly instead of reaching a backend this build has no
  // credentials for.
  // ignore: missing_provider_scope
  runApp(const AdhkarPreviewApp());
}
