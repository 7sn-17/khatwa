/// Demo scaffolding for the Azkar Lab.
///
/// **Nothing in this file is real content.** Every record is a `placeholder`:
/// its text says so in plain Arabic, and its citation is explicitly fake. The
/// release validator refuses any status other than `verified`, so scaffolding
/// can never be mistaken for approved content. The records exist only so the
/// architecture and its tests have something to carry; they must be deleted,
/// never published. See `docs/azkar-lab.md` → *Content safety*.
library;

import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// Placeholder records shaped like real entries, for the architecture only.
///
/// There is at least one record per category, so filtering, ordering and
/// validation can all be exercised. The texts are written to be unmistakably
/// fake, and every citation is a `مرجع تجريبي` — it describes itself as a
/// stand-in rather than resembling any real source. Do not treat any field
/// here as content.
const List<Zikr> kDemoAzkarRecords = <Zikr>[
  Zikr(
    id: 'demo-morning-1',
    category: AzkarCategory.morning,
    title: 'عنصر تجريبي ١',
    text: 'نصّ تجريبي يحلّ مكان الذكر — ليس ذكراً ولا يُنشر.',
    repeatCount: 1,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ١ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ١',
    ),
    order: 1,
  ),
  Zikr(
    id: 'demo-morning-2',
    category: AzkarCategory.morning,
    title: 'عنصر تجريبي ٢',
    text: 'سطر عرض ثانٍ للتحقّق من الترتيب والتصفية.',
    repeatCount: 3,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٢ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٢',
    ),
    order: 2,
  ),
  Zikr(
    id: 'demo-evening-1',
    category: AzkarCategory.evening,
    title: 'عنصر تجريبي ٣',
    text: 'نصّ تجريبي لقسم المساء — للبنية فقط.',
    repeatCount: 1,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٣ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٣',
    ),
    order: 1,
  ),
  Zikr(
    id: 'demo-after-prayer-1',
    category: AzkarCategory.afterPrayer,
    title: 'عنصر تجريبي ٤',
    text: 'نصّ تجريبي لقسم ما بعد الصلاة — للبنية فقط.',
    repeatCount: 5,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٤ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٤',
    ),
    order: 1,
  ),
  Zikr(
    id: 'demo-sleep-1',
    category: AzkarCategory.sleep,
    title: 'عنصر تجريبي ٥',
    text: 'نصّ تجريبي لقسم النوم — للبنية فقط.',
    repeatCount: 1,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٥ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٥',
    ),
    order: 1,
  ),
  Zikr(
    id: 'demo-general-1',
    category: AzkarCategory.general,
    title: 'عنصر تجريبي ٦',
    text: 'نصّ تجريبي لقسم الأذكار العامة — للبنية فقط.',
    repeatCount: 10,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٦ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٦',
    ),
    order: 1,
  ),
  Zikr(
    id: 'demo-supplication-1',
    category: AzkarCategory.supplication,
    title: 'عنصر تجريبي ٧',
    text: 'نصّ تجريبي لقسم الأدعية — للبنية فقط.',
    repeatCount: 1,
    status: ContentStatus.placeholder,
    reference: SourceReference(
      kind: SourceKind.book,
      collection: 'مرجع تجريبي ٧ (يُستبدل بمصدر موثّق)',
      location: 'موضع تجريبي ٧',
    ),
    order: 1,
  ),
];
