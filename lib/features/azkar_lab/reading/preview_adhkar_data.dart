/// Preview content for the reading screen.
///
/// **Not verified.** These entries exist so the screen can be laid out, tapped
/// and tested; they are **not** a content library and must never be presented
/// as authentic adhkar. Every entry is `verified: false`, and the lab shows
/// [kAdhkarPreviewNotice] above the reader.
///
/// The Arabic strings are the ones this repository already carries (the hero
/// verse from `app_ar.arb` and the short, universally memorised remembrances
/// the Adhkar preview lab already ships). Nothing is written from memory, and
/// no citation, grading or explanation is invented.
library;

import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';

/// The banner the lab shows wherever preview content is on screen.
const String kAdhkarPreviewNotice =
    'بيانات تصميم غير مُتحقَّقة — لا تُنشر ولا تُعدّ نصاً معتمداً.';

/// The preview collections, in the lab's switcher order.
const List<AdhkarCollection> kPreviewCollections = <AdhkarCollection>[
  AdhkarCollection(
    id: 'morning',
    title: 'أذكار الصباح',
    subtitle: 'بداية مباركة',
    items: <AdhkarItem>[
      AdhkarItem(
        id: 'preview-morning-verse',
        collectionId: 'morning',
        text: '﴿ أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ ﴾',
        repeat: 1,
        type: AdhkarItemType.quran,
        reference: '(الرعد: 28)',
      ),
      AdhkarItem(
        id: 'preview-morning-tasbih',
        collectionId: 'morning',
        text: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
        repeat: 3,
      ),
      AdhkarItem(
        id: 'preview-morning-istighfar',
        collectionId: 'morning',
        text: 'أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ',
        repeat: 3,
      ),
      AdhkarItem(
        id: 'preview-morning-baqiyat',
        collectionId: 'morning',
        text:
            'سُبْحَانَ اللَّهِ، وَالْحَمْدُ لِلَّهِ، '
            'وَلَا إِلَهَ إِلَّا اللَّهُ، وَاللَّهُ أَكْبَرُ',
        repeat: 1,
      ),
    ],
  ),
  AdhkarCollection(
    id: 'evening',
    title: 'أذكار المساء',
    subtitle: 'هدوء وطمأنينة',
    items: <AdhkarItem>[
      AdhkarItem(
        id: 'preview-evening-hawqala',
        collectionId: 'evening',
        text: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
        repeat: 1,
      ),
      AdhkarItem(
        id: 'preview-evening-tahlil',
        collectionId: 'evening',
        text:
            'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، '
            'لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ، '
            'وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
        repeat: 1,
      ),
      AdhkarItem(
        id: 'preview-evening-tasbih',
        collectionId: 'evening',
        text: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
        repeat: 1,
      ),
    ],
  ),
  AdhkarCollection(
    id: 'sleep',
    title: 'أذكار النوم',
    subtitle: 'راحة وسكينة',
    items: <AdhkarItem>[
      AdhkarItem(
        id: 'preview-sleep-istighfar',
        collectionId: 'sleep',
        text: 'أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ',
        repeat: 3,
      ),
      AdhkarItem(
        id: 'preview-sleep-verse',
        collectionId: 'sleep',
        text: '﴿ أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ ﴾',
        repeat: 1,
        type: AdhkarItemType.quran,
        reference: '(الرعد: 28)',
      ),
    ],
  ),
];
