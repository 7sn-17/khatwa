# Adhkar content cleanup audit

> **Current corpus — 2026-12-25.** The five Athkari groups now come from
> Athkari 4.0.10's bundled Hisn al-Muslim database (`sbh_msa_zkrlr.db`,
> categories الصباح 29، المساء 30، النوم 15، بعد الصلاة 13، الاستيقاظ 3), keeping
> its exact order, `prefix`, `text`, `repeat`, `note`, Quran `reference`
> (extracted from the bracketed labels) and light selective tashkeel. The 105
> supplications in `duas.json` keep their original Khatwa ids/text and each has
> one `category` among thirteen doors; `daily.json` remains 216. Current file
> counts: `morning_evening.json` 59, `sleep.json` 15, `prayer.json` 13,
> `waking.json` 3, `duas.json` 105, `daily.json` 216 — **411** items. The
> sections below are the historical cleanup record (counts before this
> selection change) and remain for provenance.

Clean-up of the six bundled Hisn al-Muslim files under
`assets/adhkar_content/` (schema `{id,text,repeat,type,reference,grading,verified}`,
plus optional metadata `sourceNote` where guidance or an alternative count had
to be kept). Ids and all original fields are preserved; no wording was invented
or reworded. The text now carries only the dhikr/dua wording with the source's
existing diacritics, and every item has a positive integer `repeat`.

## Category counts before / after

| File | Before | After | Change |
| --- | ---: | ---: | --- |
| `morning_evening.json` (الصباح والمساء share it) | 24 | 24 | — |
| `sleep.json` | 17 | 20 | +3 (split `hisn-114` into 4 cards) |
| `prayer.json` | 8 | 8 | — |
| `waking.json` (متنوعة) | 4 | 4 | — |
| `duas.json` | 105 | 105 | — |
| `daily.json` | 214 | 216 | +2 (split `hisn-133` and `hisn-243`) |
| **Total** | **372** | **377** | **+5** |

Landing categories read from the same files: morning 24, evening 24, sleep 20,
afterPrayer 8, misc 4, duas 105 (daily 216 is kept in its own file). The new
`test/features/adhkar/adhkar_content_cleanup_test.dart` holds these counts and
all the invariants below; `test/features/adhkar/adhkar_assets_test.dart` was
updated to the new file lengths.

## Splits (merged cards)

Each split card keeps the original id as its prefix, has its own text and its
own repeat:

| Original | New ids | Text | Repeat |
| --- | --- | --- | ---: |
| `sleep:hisn-114` | `hisn-114a` | يَنْفُثُ عَنْ يَسَارِهِ. | 3 |
| | `hisn-114b` | يَسْتَعِيذُ بِاللَّهِ مِنَ الشَّيطَانِ وَمِنْ شَرِّ مَا رَأَى. | 3 |
| | `hisn-114c` | لاَ يُحَدِّثْ بِهَا أَحَداً. | 1 |
| | `hisn-114d` | يَتَحَوَّلُ عَنْ جَنْبِهِ الَّذِي كَانَ عَلَيْهِ. | 1 |
| `daily:hisn-133` | `hisn-133a` | يَسْتَعِيذُ بِاللَّهِ. | 1 |
| | `hisn-133b` | يَنْتَهِي عَمَّا وَسْوَسَ فِيهِ. | 1 |
| `daily:hisn-243` | `hisn-243a` | بِسْمِ اللَّهِ. (sourceNote: ضَعْ يَدَكَ عَلَى الَّذِي تَألَّمَ مِنْ جَسَدِكَ وَقُلْ.) | 3 |
| | `hisn-243b` | أَعُوذُ بِاللَّهِ وَقُدْرَتِهِ مِنْ شَرِّ مَا أَجِدُ وَأُحَاذِرُ. (same sourceNote) | 7 |

`hisn-243` was not numbered `(1)/(2)` in the import, but it contained two
distinct dhikr with different counts (3 and 7) around one action sentence, so
splitting is the faithful way to keep both counters exact.

## Repetition counts

- Before: 360 of 372 entries had `repeat: null`; 12 carried a count.
- After: all 377 entries have an integer `repeat >= 1`. 42 entries carry a count
  above 1 (12 already present + 30 extracted); the remaining 335 are `1`.
- Count annotations removed from text and moved to `repeat`:

| File / id | Source count | `repeat` | Note |
| --- | --- | ---: | --- |
| `daily:hisn-031` | ثلاثاً (first phrase) | 3 | second phrase once; in `sourceNote` |
| `daily:hisn-033` | ثلاث مرات | 3 | |
| `daily:hisn-041` | ثلاث مرات | 3 | |
| `daily:hisn-119` | ثلاث مرات | 3 | third aloud/extra phrase kept in `sourceNote` |
| `daily:hisn-195` | مائة مرة | 100 | hadith context in `sourceNote` |
| `daily:hisn-236` | ثلاث مرات | 3 | Safa/Marwa narrative in `sourceNote` |
| `daily:hisn-243a` / `b` | ثلاثاً / سبع مرات | 3 / 7 | split |
| `daily:hisn-248` | أكثر من سبعين مرة | 70 | floor of "more than 70"; note keeps exact wording |
| `daily:hisn-249` | مائة مرة | 100 | |
| `daily:hisn-253` | مائة مرة | 100 | |
| `daily:hisn-254` | مائة مرة | 100 | |
| `daily:hisn-255` | عشر مرار | 10 | |
| `daily:hisn-258` | مائة تسبيحة | 100 | note keeps exact wording |
| `morning_evening:hisn-080` (also daily/duas) | أربع مرات | 4 | |
| `morning_evening:hisn-091` | مائة مرة | 100 | |
| `morning_evening:hisn-092` | عشر مرات | 10 | alternative "مرة واحدة عند الكسل" in `sourceNote` |
| `morning_evening:hisn-093` | مائة مرة إذا أصبح | 100 | timing in `sourceNote` |
| `morning_evening:hisn-094` | ثلاث مرات إذا أصبح | 3 | timing in `sourceNote` |
| `morning_evening:hisn-096` | مائة مرة في اليوم | 100 | timing in `sourceNote` |
| `morning_evening:hisn-097` | ثلاث مرات إذا أمسى | 3 | timing in `sourceNote` |
| `prayer:hisn-066` (also duas) | ثلاثاً (first phrase) | 3 | second dua once; in `sourceNote` |
| `prayer:hisn-067` (also duas) | ثلاثاً (first phrase) | 3 | second dua once; in `sourceNote` |
| `prayer:hisn-069` | ثلاثاً وثلاثين | 33 | tahlil once; breakdown in `sourceNote` |
| `prayer:hisn-072` | عشر مرات | 10 | timing in `sourceNote` |
| `sleep:hisn-099` | ثلاث مرات | 3 | reading action in `sourceNote` |
| `sleep:hisn-106` | 33 / 33 / 34 | 33 | exact 33/33/34 breakdown in `sourceNote` |
| `sleep:hisn-114a` / `b` | ثلاثاً / ثلاث مرات | 3 / 3 | split |

Pre-existing counts were preserved: `hisn-076=3`, `082=3`, `083=7`, `086=3`,
`087=3`, `098=10`, `130=3`, `138=3`, `148=7`.

### Recorded judgement calls

- `sleep:hisn-106` (`سبحان الله` 33 + `الحمد لله` 33 + `الله أكبر` 34) stays one
  formula with `repeat=33`; the exact 33/33/34 split is in `sourceNote`.
- `prayer:hisn-069` stays one formula with `repeat=33`; the tahlil is once and
  the breakdown is in `sourceNote`.
- `daily:hisn-031`, `prayer:hisn-066` and `hisn-067` each keep two short phrases
  in one card with `repeat=3`; `sourceNote` states that only the first phrase is
  repeated three times and the following phrase is once.
- `daily:hisn-217`'s "ثلاث تكبيرات" belongs to the takbir action before the
  quoted tahlil; the action stays in `sourceNote` and the tahlil has `repeat=1`.
- `daily:hisn-248` says "أكثر من سبعين مرة" (more than 70); `repeat=70` is the
  stated floor and `sourceNote` keeps the exact wording.

## Errors fixed

- Removed 255 leading editorial numbers `(n)` and unwrapped the `((…))` quote
  markers across all files; removed stray `))`/`((` and unbalanced wrappers.
- Removed option brackets `[…]` and Quran quotation braces `{…}`; normalized
  Latin punctuation to Arabic (`، ؛ ؟`) and unified every text to one final `.`.
- Removed kashida/tatweel justification artifacts (`بِيَـــــــدَيْكَ` →
  `بِيَدَيْكَ`, etc.) and fixed `لاِ يَمُوتُ` → `لاَ يَمُوتُ` in `hisn-209`.
- Replaced the broken token `{الـ%ـم%}` in `sleep:hisn-110` with `الم`:
  `يَقْرَأُ: الم تَنْزِيلَ السَّجْدَةِ، وَتَبَارَكَ الَّذي بِيَدِهِ الْمُلْكُ.`
- Moved 57 entries' action/timing/alternative/context wording to `sourceNote`
  (46 unique ids: `020–023, 031, 066, 067, 069–074, 092–097, 099, 106, 119,
  135, 138, 145, 146, 151, 155, 160, 162, 191, 195, 207, 217, 218, 236, 243a/b,
  248–249, 253–255, 258, 262–263`). `sourceNote` is metadata only and is not
  rendered by the reading screen.
- Guidance-only cards with no separate quoted wording (`hisn-024`, `026`, `115`,
  `134` removed the `يقول:` prefix, `239`, etc.) keep their cleaned guidance
  text because there is no other wording to show. Cards whose whole source entry
  is a hadith/virtue statement (e.g. `140`, `149`, `153`, `188`, `219–231`)
  likewise keep their cleaned wording; no quoted dhikr was dropped.
- 211 of 267 unique texts changed; the other 53 already had clean wording (their
  null `repeat` still became `1`). Text changed on 306 of the 377 final entries.

## Spot-check samples (before → after)

**`sleep:hisn-114` (merged → 4 cards, counts extracted)**

Before:
`(1) ((يَنْفُثُ عَنْ يَسَارِهِ)) (ثلاثاً). (2) ((يَسْتَعِيذُ بِاللَّهِ مِنَ الشَّيطَانِ وَمِنْ شَرِّ مَا رَأَى)) (ثَلاَثَ مَرَّاتٍ). (3) ((لاَ يُحَدِّثْ بِهَا أَحَداً)). (4) ((يَــتَحَوَّلُ عَنْ جَنْبِهِ الَّذِي كَانَ عَلَيْهِ.`

After: `hisn-114a` `يَنْفُثُ عَنْ يَسَارِهِ.` (3), `hisn-114b`
`يَسْتَعِيذُ بِاللَّهِ مِنَ الشَّيطَانِ وَمِنْ شَرِّ مَا رَأَى.` (3),
`hisn-114c` `لاَ يُحَدِّثْ بِهَا أَحَداً.` (1), `hisn-114d`
`يَتَحَوَّلُ عَنْ جَنْبِهِ الَّذِي كَانَ عَلَيْهِ.` (1).

**`daily:hisn-133` (merged → 2 cards)**

Before: `(1) ((يَسْتَعِيذُ بِاللَّهِ)). (2) ((يَنْتَهِي عَمَّا وَسْوَسَ فِيهِ.`
After: `hisn-133a` `يَسْتَعِيذُ بِاللَّهِ.` (1), `hisn-133b`
`يَنْتَهِي عَمَّا وَسْوَسَ فِيهِ.` (1).

**`sleep:hisn-110` (broken token)**

Before: `(12) ((يَقْرَأُ {الـ%ـم%}تَنْزِيلَ السَّجْدَةِ، وَتَبَارَكَ الَّذي بِيَدِهِ الْمُلْكُ.`
After: `يَقْرَأُ: الم تَنْزِيلَ السَّجْدَةِ، وَتَبَارَكَ الَّذي بِيَدِهِ الْمُلْكُ.`

**`morning_evening:hisn-092` (count + alternative)**

Before: `(18) ((لاَ إِلَهَ إِلاَّ اللَّهُ … قَدِيرٌ)) (عشرَ مرَّات)، أَوْ (مرَّةً واحدةً عندَ الكَسَلِ).`
After: text `لاَ إِلَهَ إِلاَّ اللَّهُ … قَدِيرٌ.` · `repeat: 10` ·
`sourceNote: أو مرة واحدة عند الكسل.`

**`daily:hisn-020` (action separated from dua)**

Before: `يَبْدَأُ بِرِجْلِهِ الْيُمْنَى))، وَيَقُولُ: ((أَعُوذُ … [بِسْمِ اللَّهِ، وَالصَّلَاةُ] [وَالسَّلَامُ عَلَى رَسُولِ اللَّهِ] ((اللَّهُمَّ افْتَحْ لِي أَبْوَابَ رَحْمَتِكَ.`
After: text `أَعُوذُ بِاللَّهِ العَظِيمِ، … مِنَ الشَّيْطَانِ الرَّجِيمِ. بِسْمِ اللَّهِ، وَالصَّلَاةُ وَالسَّلَامُ عَلَى رَسُولِ اللَّهِ. اللَّهُمَّ افْتَحْ لِي أَبْوَابَ رَحْمَتِكَ.` · `sourceNote: يَبْدَأُ بِرِجْلِهِ الْيُمْنَى، وَيَقُولُ.`

**`daily:hisn-243` (two dhikr, different counts)**

Before: `ضَعْ يَدَكَ عَلَى الَّذِي تَألَّمَ مِنْ جَسَدِكَ وَقُلْ: بِسْمِ اللَّهِ، ثَلاَثاً، وَقُلْ سَبْعَ مَرَّاتٍ: أَعُوذُ بِاللَّهِ وَقُدْرَتِهِ مِنْ شَرِّ مَا أَجِدُ وَأُحَاذِرُ.`
After: `hisn-243a` `بِسْمِ اللَّهِ.` (3) and `hisn-243b`
`أَعُوذُ بِاللَّهِ وَقُدْرَتِهِ مِنْ شَرِّ مَا أَجِدُ وَأُحَاذِرُ.` (7), both
with `sourceNote: ضَعْ يَدَكَ عَلَى الَّذِي تَألَّمَ مِنْ جَسَدِكَ وَقُلْ.`

**`daily:hisn-195` (hadith count)**

Before: `عَنِ ابْنِ عُمَرَ قَاَلَ: كَانَ يُعَدُّ … فِي الْمَجْلِسِ الوَاحِدِ مِائَةُ مَرَّةٍ … ((رَبِّ اغْفِرْ لِي، وَتُبْ عَلَيَّ، إِنَّكَ أَنْتَ التَّوَّابُ الغَفُورُ.`
After: text `رَبِّ اغْفِرْ لِي، وَتُبْ عَلَيَّ، إِنَّكَ أَنْتَ التَّوَّابُ الغَفُورُ.`
· `repeat: 100` · hadith context in `sourceNote`.

## 2026-12-20 — تصحيح ألفاظ المعوذات (البسملة)

* **الخطأ:** كانت ألفاظ المعوذات في ثلاثة مواضع (`morning_evening:hisn-076`،
  `sleep:hisn-099`، `prayer:hisn-070`) تبدأ كل سورة بمحارف عرض عربية تالفة
  (`ﭑ ﭒ ﭓ`) ظهرت في التطبيق كحروف مشوّهة، وكانت في الأصل تمثّل البسملة.
* **التصحيح:** استُبدلت في المواضع التسعة (ثلاث سور × ثلاثة عناصر) بالبسملة
  الصحيحة المشكولة: «بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ»، وصُحّح الفصل
  في «مِنَ الْجِنَّةِ وَالنَّاسِ». النصوص القرآنية للسور الثلاث طابقت نص
  المصحف القياسي (الإخلاص والفلق والناس) ومصدر «حصن المسلم».
* **التحقق:** أُضيف حارس في `adhkar_content_cleanup_test.dart` يمنع أي محارف
  عرض عربية أو PUA في المحتوى كله، ويتحقق من البسملة والنصوص في المواضع
  الثلاثة.
* **ملاحظة مصدر:** المحتوى مجموع من «حصن المسلم» وفق `docs/adhkar-screen.md`،
  لكن حقول `reference` و`verified` في العناصر تبقى فارغة/`false` لأن التدقيق
  السابق كان تنظيفاً نصياً لا مراجعة إسناد فردية لكل ذكر.


## 2026-12-20 — توزيع أذكار الصباح والمساء

* **الفصل بين الصباح والمساء:** كان التطبيق يعرض قائمة الصباح نفسها في
  المساء. أضيف لكل عنصر حقل اختياري `eveningText` حيث يختلف لفظ المساء
  (الأذكار 077، 078، 080، 081، 089، 090)، وحقل اختياري `periods` لعناصر
  الصباح وحدها (093، 094، 095) أو المساء وحده (097).
* **النتيجة:** قسم الصباح 23 ذكراً وقسم المساء 21 ذكراً، وكل قسم يعرض ألفاظه
  الصحيحة؛ الرقم 24 هو عدد عناصر الملف المصدر المشترك.
* **حدود التدقيق:** هذا تصحيح توزيع وألفاظ الأذكار الصباحية/المسائية وفق
  «حصن المسلم»، وليس مراجعة إسناد فردية لكل العناصر؛ حقول `reference` و
  `verified` تبقى فارغة/`false`.
