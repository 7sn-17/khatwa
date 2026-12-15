/// Demo scaffolding for the Azkar Lab.
///
/// **Nothing in this file is real content.** Every record is explicitly marked
/// `isPlaceholder: true`, its text says so in plain Arabic, and the content
/// validator refuses any placeholder the moment a collection is checked for
/// release. The records exist only so the architecture and its tests have
/// something to carry; they must be deleted, never published. See
/// `docs/azkar-lab.md` → *Content safety*.
library;

import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// The banner the demo UI shows above every screen.
const String kDemoDataNotice =
    'بيانات تجريبية — ليست أذكاراً حقيقية، ولا تُنشر ولا تُعتمد.';

/// Placeholder records shaped like real entries, for the architecture only.
///
/// There is one bucket's worth of each category, so filtering, ordering and
/// validation can all be exercised. The texts are written to be unmistakably
/// fake: they describe themselves as placeholders rather than resembling any
/// remembrance. Do not treat any field here as content.
const List<Zikr> kDemoAzkarRecords = <Zikr>[
  Zikr(
    id: 'demo-morning-1',
    category: AzkarCategory.morning,
    title: 'عنصر تجريبي ١',
    text: 'نصّ تجريبي يحلّ مكان الذكر — ليس ذكراً ولا يُنشر.',
    repeatCount: 1,
    source: 'مصدر تجريبي ١ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-morning-2',
    category: AzkarCategory.morning,
    title: 'عنصر تجريبي ٢',
    text: 'سطر عرض ثانٍ للتحقّق من الترتيب والتصفية.',
    repeatCount: 3,
    source: 'مصدر تجريبي ٢ (يُستبدل بمصدر موثّق)',
    order: 2,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-evening-1',
    category: AzkarCategory.evening,
    title: 'عنصر تجريبي ٣',
    text: 'نصّ تجريبي لقسم المساء — للبنية فقط.',
    repeatCount: 1,
    source: 'مصدر تجريبي ٣ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-after-prayer-1',
    category: AzkarCategory.afterPrayer,
    title: 'عنصر تجريبي ٤',
    text: 'نصّ تجريبي لقسم ما بعد الصلاة — للبنية فقط.',
    repeatCount: 5,
    source: 'مصدر تجريبي ٤ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-sleep-1',
    category: AzkarCategory.sleep,
    title: 'عنصر تجريبي ٥',
    text: 'نصّ تجريبي لقسم النوم — للبنية فقط.',
    repeatCount: 1,
    source: 'مصدر تجريبي ٥ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-general-1',
    category: AzkarCategory.general,
    title: 'عنصر تجريبي ٦',
    text: 'نصّ تجريبي لقسم الأذكار العامة — للبنية فقط.',
    repeatCount: 10,
    source: 'مصدر تجريبي ٦ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
  Zikr(
    id: 'demo-supplication-1',
    category: AzkarCategory.supplication,
    title: 'عنصر تجريبي ٧',
    text: 'نصّ تجريبي لقسم الأدعية — للبنية فقط.',
    repeatCount: 1,
    source: 'مصدر تجريبي ٧ (يُستبدل بمصدر موثّق)',
    order: 1,
    isPlaceholder: true,
  ),
];
