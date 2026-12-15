import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/azkar_lab/application/azkar_lab_providers.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';
import 'package:khatwa/features/azkar_lab/presentation/azkar_lab_strings.dart';
import 'package:material_ui/material_ui.dart';

/// The Azkar Lab's demo screen.
///
/// This is a scaffold for the *architecture*, not a design. It shows the demo
/// records, the filter and the content-check result so each boundary can be
/// exercised by hand; the real UI will be designed by the owner and built
/// separately. It therefore uses a plain Material theme and none of the app's
/// design tokens — see `docs/azkar-lab.md` → *UI*.
class AzkarLabHomeScreen extends ConsumerWidget {
  /// Creates the demo screen.
  const AzkarLabHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedAzkarCategoryProvider);
    final records = ref.watch(azkarFilteredRecordsProvider);
    final validation = ref.watch(azkarValidationProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('مختبر الأذكار')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _DemoNotice(),
            _ValidationBanner(validation: validation),
            _CategoryFilterBar(selected: selected),
            const Divider(height: 1),
            Expanded(
              child: records.when(
                data: (list) => list.isEmpty
                    ? const Center(child: Text('لا توجد عناصر في هذا التصنيف.'))
                    : _RecordList(records: list),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => _ErrorText(error: error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text(
        kDemoDataNotice,
        textAlign: TextAlign.center,
        style: TextStyle(color: scheme.onErrorContainer),
      ),
    );
  }
}

class _ValidationBanner extends StatelessWidget {
  const _ValidationBanner({required this.validation});

  final AsyncValue<AzkarValidationResult> validation;

  @override
  Widget build(BuildContext context) {
    return validation.when(
      data: (result) => _BannerRow(
        icon: result.isValid ? Icons.check_circle : Icons.error,
        text: result.isValid
            ? 'فحص المحتوى: البنية والمصادر سليمة (وبيانات تجريبية، فلا تُنشر).'
            : 'فحص المحتوى: ${result.problems.length} ملاحظة.',
      ),
      loading: () => const _BannerRow(
        icon: Icons.hourglass_empty,
        text: 'جارٍ فحص المحتوى…',
      ),
      error: (error, _) =>
          _BannerRow(icon: Icons.error, text: 'تعذّر فحص المحتوى: $error'),
    );
  }
}

class _BannerRow extends StatelessWidget {
  const _BannerRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text('تعذّر تحميل البيانات التجريبية: $error'),
      ),
    );
  }
}

class _CategoryFilterBar extends ConsumerWidget {
  const _CategoryFilterBar({required this.selected});

  final AzkarCategory? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(selectedAzkarCategoryProvider.notifier);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          _CategoryChip(
            label: 'الكل',
            selected: selected == null,
            onSelected: () => controller.select(null),
          ),
          for (final category in AzkarCategory.values)
            _CategoryChip(
              label: category.titleAr,
              selected: selected == category,
              onSelected: () => controller.select(category),
            ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelected(),
      ),
    );
  }
}

class _RecordList extends StatelessWidget {
  const _RecordList({required this.records});

  final List<Zikr> records;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: records.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _RecordTile(zikr: records[index]),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.zikr});

  final Zikr zikr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    zikr.title ?? zikr.id,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                _StatusBadge(status: zikr.status),
              ],
            ),
            const SizedBox(height: 6),
            Text(zikr.text),
            const SizedBox(height: 6),
            Text(
              'التكرار: ${zikr.repeatCount}',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              'المصدر: ${referenceLabel(zikr.reference)}',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              'التصنيف: ${zikr.category.titleAr} (${zikr.category.id})',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// How a citation is shown: the owner's exact wording when supplied, otherwise
/// the collection and its location. This is display only — it never rewrites
/// the stored citation.
String referenceLabel(SourceReference? reference) {
  if (reference == null) return 'لا يوجد مصدر';
  final attribution = reference.attribution?.trim();
  if (attribution != null && attribution.isNotEmpty) return attribution;
  final location = reference.location?.trim();
  if (location == null || location.isEmpty) return reference.collection;
  return '${reference.collection} — $location';
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final ContentStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.id,
        style: TextStyle(fontSize: 12, color: scheme.onSecondaryContainer),
      ),
    );
  }
}
