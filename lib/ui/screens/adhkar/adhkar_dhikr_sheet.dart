/// The detail sheet behind the hero's daily remembrance: the whole text, its
/// source when one is known, and nothing invented (owner, 2026-12-17).
///
/// It is a plain `showModalBottomSheet` on purpose: the lab may not reach the
/// app's own dialog helper (`navigation_and_feedback.dart`) — the isolation
/// test forbids it — so the lab keeps its own small surface instead of widening
/// the guard.
library;

import 'package:khatwa/ui/screens/adhkar/adhkar_landing_content.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Opens [dhikr]'s detail sheet.
Future<void> showAdhkarDailyDhikrSheet(
  BuildContext context,
  AdhkarDailyDhikr dhikr,
) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => _DhikrSheet(dhikr: dhikr),
  );
}

class _DhikrSheet extends StatelessWidget {
  const _DhikrSheet({required this.dhikr});

  final AdhkarDailyDhikr dhikr;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    const d = AdhkarLandingStyle.overlay;
    final source = dhikr.source;
    final repeat = dhikr.repeat;
    // The sheet lives over the app's ground, so it reads the active theme —
    // only the circle inside it borrows the photo palette.
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: t.line),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: t.goldSoft,
                      ),
                      child: Icon(
                        Icons.auto_awesome,
                        size: 17,
                        color: t.goldText,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'أذكار اليوم',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: d.bg.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: d.gold2.withValues(alpha: 0.30),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    dhikr.text,
                    textAlign: TextAlign.start,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      height: 1.9,
                      color: d.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (repeat != null)
                  _DetailRow(label: 'التكرار', value: repeat, t: t),
                if (source != null)
                  _DetailRow(label: 'المصدر', value: source, t: t),
                if (repeat == null && source == null)
                  Text(
                    // Honest by construction: the lab holds no verified
                    // reference for this one, so it says so rather than
                    // guessing at a collection or a number.
                    'لا يتوفّر مصدر موثّق لهذا الذكر في هذا العرض.',
                    style: TextStyle(fontSize: 13, color: t.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One labelled line in the sheet.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, required this.t});

  final String label;
  final String value;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: t.goldText,
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: t.ink, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}
