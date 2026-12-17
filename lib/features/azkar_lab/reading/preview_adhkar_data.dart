import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';

/// Preview-only content (isolated from production data).
/// Texts are well-known morning adhkar; the owner should re-verify wording
/// and repetition counts against the app's approved source before release.
const String previewCollectionTitle = 'أذكار الصباح';
const String previewCollectionSubtitle = 'أذكار الصباح من السنة النبوية';

const List<AdhkarItem> previewAdhkar = [
  // short, initially completed (remaining 0)
  AdhkarItem(
    id: 'radeetu',
    collectionId: 'morning',
    text:
        'رَضِيتُ بِاللَّهِ رَبًّا، وَبِالْإِسْلَامِ دِينًا، '
        'وَبِمُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ نَبِيًّا',
    repeat: 3,
    initialRemaining: 0,
  ),
  // long
  AdhkarItem(
    id: 'kursi',
    collectionId: 'morning',
    text:
        'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا '
        'تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَهُ مَا فِي السَّمَاوَاتِ '
        'وَمَا فِي الْأَرْضِ ۗ مَنْ ذَا الَّذِي يَشْفَعُ عِنْدَهُ '
        'إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا '
        'خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِنْ عِلْمِهِ إِلَّا '
        'بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ '
        'ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ '
        'الْعَظِيمُ',
    repeat: 1,
  ),
  // medium
  AdhkarItem(
    id: 'ikhlas',
    collectionId: 'morning',
    text:
        'قُلْ هُوَ اللَّهُ أَحَدٌ، اللَّهُ الصَّمَدُ، لَمْ يَلِدْ '
        'وَلَمْ يُولَدْ، وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
    repeat: 3,
  ),
  AdhkarItem(
    id: 'falaq',
    collectionId: 'morning',
    text:
        'قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ، مِن شَرِّ مَا خَلَقَ، وَمِن '
        'شَرِّ غَاسِقٍ إِذَا وَقَبَ، وَمِن شَرِّ النَّفَّاثَاتِ فِي '
        'الْعُقَدِ، وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ',
    repeat: 3,
  ),
  AdhkarItem(
    id: 'nas',
    collectionId: 'morning',
    text:
        'قُلْ أَعُوذُ بِرَبِّ النَّاسِ، مَلِكِ النَّاسِ، إِلَٰهِ '
        'النَّاسِ، مِن شَرِّ الْوَسْوَاسِ الْخَنَّاسِ، الَّذِي '
        'يُوَسْوِسُ فِي صُدُورِ النَّاسِ، مِنَ الْجِنَّةِ وَالنَّاسِ',
    repeat: 3,
  ),
  AdhkarItem(
    id: 'bika_asbahna',
    collectionId: 'morning',
    text:
        'اللَّهُمَّ بِكَ أَصْبَحْنَا، وَبِكَ أَمْسَيْنَا، وَبِكَ '
        'نَحْيَا، وَبِكَ نَمُوتُ، وَإِلَيْكَ النُّشُورُ',
    repeat: 1,
  ),
  // long
  AdhkarItem(
    id: 'sayyid_istighfar',
    collectionId: 'morning',
    text:
        'اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ، '
        'خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ '
        'وَوَعْدِكَ مَا اسْتَطَعْتُ، أَعُوذُ بِكَ مِنْ شَرِّ مَا '
        'صَنَعْتُ، أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ، وَأَبُوءُ '
        'بِذَنْبِي فَاغْفِرْ لِي، فَإِنَّهُ لَا يَغْفِرُ الذُّنُوبَ '
        'إِلَّا أَنْتَ',
    repeat: 1,
  ),
  AdhkarItem(
    id: 'bismillah_la_yadurr',
    collectionId: 'morning',
    text:
        'بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي '
        'الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ',
    repeat: 3,
  ),
  AdhkarItem(
    id: 'la_ilaha_wahdahu',
    collectionId: 'morning',
    text:
        'لَا إِلَٰهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ '
        'الْمُلْكُ وَلَهُ الْحَمْدُ، وَهُوَ عَلَى كُلِّ شَيْءٍ '
        'قَدِيرٌ',
    repeat: 10,
  ),
  // short
  AdhkarItem(
    id: 'subhanallah',
    collectionId: 'morning',
    text: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
    repeat: 100,
  ),
  AdhkarItem(
    id: 'istighfar',
    collectionId: 'morning',
    text: 'أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ',
    repeat: 3,
  ),
];

/// The banner the lab shows wherever preview content is on screen.
const String kAdhkarPreviewNotice =
    'بيانات تصميم غير مُتحقَّقة — لا تُنشر ولا تُعدّ نصاً معتمداً.';

/// The preview collections, for the lab's switcher.
///
/// Only the morning set exists: the delivery package ships morning adhkar and
/// nothing else is invented here.
const List<AdhkarCollection> kPreviewCollections = <AdhkarCollection>[
  AdhkarCollection(
    id: 'morning',
    title: previewCollectionTitle,
    subtitle: previewCollectionSubtitle,
    items: previewAdhkar,
  ),
];
