import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/adhkar_preview/adhkar_preview_app.dart';
import 'package:material_ui/material_ui.dart';

/// Standalone Adhkar preview entry point.
///
/// `flutter run -t lib/adhkar_preview/main.dart` — the Adhkar landing screen
/// with all six categories wired to the existing reading screen.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: AdhkarPreviewApp()));
}
