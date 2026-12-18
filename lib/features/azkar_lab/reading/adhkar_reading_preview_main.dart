// Standalone entry for on-device review:
//   flutter run -t lib/adhkar_preview/main.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ProviderScope(child: _PreviewApp()));

class _PreviewApp extends StatefulWidget {
  const _PreviewApp();
  @override
  State<_PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<_PreviewApp> {
  AdhkarVariant _v = AdhkarVariant.day;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(),
      home: Builder(
        builder: (context) => Stack(
          children: [
            AdhkarReadingScreen(variant: _v),
            // preview-only day/night switch, beside the back button
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 64,
              child: Material(
                color: Colors.black38,
                shape: const CircleBorder(),
                child: IconButton(
                  icon: Icon(
                    _v == AdhkarVariant.day ? Lu.moon : Lu.sun,
                    color: Colors.white70,
                    size: 20,
                  ),
                  onPressed: () => setState(
                    () => _v = _v == AdhkarVariant.day
                        ? AdhkarVariant.night
                        : AdhkarVariant.day,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
