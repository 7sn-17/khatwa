import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/azkar_lab/demo/azkar_lab_demo_app.dart';
import 'package:material_ui/material_ui.dart';

/// The Azkar Lab's own entry point.
///
/// Run it on a device or emulator with nothing else of Khatwa:
///
/// ```sh
/// flutter run -t lib/features/azkar_lab/demo/main.dart
/// ```
///
/// It needs no `.env`, no Supabase project and no Firebase config: the lab
/// reads only the local demo records in
/// `lib/features/azkar_lab/data/demo_azkar_data.dart`. The production app's
/// `lib/main.dart` never imports any of this.
void main() {
  runApp(const ProviderScope(child: AzkarLabDemoApp()));
}
