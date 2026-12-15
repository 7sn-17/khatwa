/// The Adhkar **preview** entry point — a temporary, isolated harness.
///
///     flutter run -t lib/features/adhkar_preview/main.dart
///
/// It exists for one reason: to let the owner inspect the real Adhkar screen on
/// a real Android device before approving any integration or merge. It is **not
/// part of the app**: nothing in `lib/` outside this folder imports it, it
/// registers no route of the app's, and it touches no backend, Firebase,
/// credential or existing feature. `test/features/adhkar_preview/` enforces all
/// of that, and `docs/adhkar-preview.md` lists what to delete.
///
/// The root has a `ProviderScope` because the app's own root does, and the
/// lint rightly insists on it. It is installed with **no overrides**, so it
/// exposes nothing: the isolation test already forbids this folder from
/// importing `khatwa/logic/` or `khatwa/data/`, which is what actually keeps
/// the harness away from the backend.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/adhkar_preview/adhkar_preview_app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: AdhkarPreviewApp()));
}
