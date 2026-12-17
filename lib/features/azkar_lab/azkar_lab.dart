/// The Azkar Lab's home: the unverified-content notice, a collection switcher
/// and **one** entry that opens the restored reading screen.
///
/// It is a lab harness, not a product screen: it mounts no router, touches no
/// backend, and the content it lists is the unverified preview set.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/azkar_lab/reading/preview_adhkar_data.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The lab's home.
class AzkarLabHome extends StatefulWidget {
  /// Creates the lab home.
  const AzkarLabHome({this.onToggleTheme, super.key});

  /// Flips the preview between day and night, when a harness wires it.
  final VoidCallback? onToggleTheme;

  @override
  State<AzkarLabHome> createState() => _AzkarLabHomeState();
}

class _AzkarLabHomeState extends State<AzkarLabHome> {
  int _index = 0;

  AdhkarCollection get _selected => kPreviewCollections[_index];

  void _open() {
    final night = Theme.of(context).brightness == Brightness.dark;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => AdhkarReadingScreen(
          title: _selected.title,
          subtitle: _selected.subtitle,
          items: _selected.items,
          variant: night ? AdhkarVariant.night : AdhkarVariant.day,
          onShareText: (text) async {
            await SharePlus.instance.share(ShareParams(text: text));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.card,
        foregroundColor: t.ink,
        title: const Text('مختبر الأذكار'),
        actions: <Widget>[
          if (widget.onToggleTheme != null)
            IconButton(
              onPressed: widget.onToggleTheme,
              tooltip: 'تبديل الوضع',
              icon: const Icon(Lu.moon),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            _Notice(t: t),
            const SizedBox(height: 16),
            Text(
              'المجموعة',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (var i = 0; i < kPreviewCollections.length; i++)
                  ChoiceChip(
                    label: Text(kPreviewCollections[i].title),
                    selected: i == _index,
                    onSelected: (_) => setState(() => _index = i),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _selected.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _selected.subtitle,
                    style: TextStyle(fontSize: 13, color: t.muted),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_selected.items.length} بطاقات',
                    style: TextStyle(fontSize: 12.5, color: t.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            KhatwaButton(
              label: 'افتح شاشة القراءة',
              expand: true,
              onPressed: _open,
            ),
          ],
        ),
      ),
    );
  }
}

/// The unverified-content banner.
class _Notice extends StatelessWidget {
  const _Notice({required this.t});

  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.goldSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.gold.withValues(alpha: 0.4)),
      ),
      child: Text(
        kAdhkarPreviewNotice,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.6,
          fontWeight: FontWeight.w600,
          color: t.goldText,
        ),
      ),
    );
  }
}
