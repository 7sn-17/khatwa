# The Adhkar section (الأذكار)

Opened from the «الأذكار» card in «عُدّة». The landing loads the bundled
content, shows the six categories with their real item counts, and each card
opens the reading screen with that category's real items. Back from a category
returns to the landing; back from the landing returns to «عُدّة». Nothing says
Adhkar is «قريباً».

## Files

```
lib/features/adhkar/data/adhkar_content.dart       // loads/parses bundled JSON
lib/ui/screens/adhkar/
  adhkar_landing_screen.dart                      // production host + back + load states
  adhkar_landing_view.dart                        // hero + six-card grid + reminder
  adhkar_landing_hero.dart                        // full-bleed hero + daily capsule
  adhkar_landing_card.dart                        // category card + real count bar
  adhkar_landing_style.dart                       // geometry + photo scrims
  adhkar_landing_content.dart                     // daily capsule model/excerpt
  adhkar_dhikr_sheet.dart                         // daily remembrance sheet
  adhkar_image_slots.dart                         // slot enum, asset map, slot view
  dua_categories_screen.dart                      // الأدعية doors picker (13 pure-Dart cards)
  adhkar_style.dart                               // shared old-screen geometry/overlay
  adhkar_screen.dart                              // earlier tab-body composition (legacy, unrouted)
  adhkar_hero_card.dart / adhkar_category_card.dart / adhkar_reminder_strip.dart
  adhkar_period.dart                              // Damascus 18:00–05:00 rule for the legacy hero
lib/features/azkar_lab/reading/                    // reading screen (production)
lib/features/azkar_lab/reading/adhkar_colors.dart  // AdhkarPalette.fromTokens
lib/ui/models/adhkar_category_view.dart            // category + dua-door presentation model
lib/ui/widgets/design/adhkar_icons.dart            // only Icon Monks importer
assets/adhkar/adhkar_image_01..08.jpg              // eight owner-created images
assets/adhkar_content/*.json                       // 411 bundled items (six files)
assets/adhkar_lab/cards/*.png                      // reading-card artwork (owner-supplied)
```

The preview host, preview entry points, preview workflow,
`tool/patch_android_preview.py`, the preview-only content notice, the demo
dataset and the temporary `collection_placeholder.png` were deleted in 1.2.0.
`AdhkarScreen`/its widgets and tests remain as the earlier composition but are
not routed; production uses `AdhkarLandingScreen`.

## Landing

1. **Hero** — full-bleed `image01` by day / `image08` in dark, with a dark
   token scrim, the title «الأذكار» inside the banner, the tagline, and the
   day's first morning remembrance in a capsule (tap opens its detail sheet).
   The title sits below the status bar via `MediaQuery.paddingOf(context).top`.
2. **Grid** — two RTL columns, six category cards; each card is a live button
   showing its artwork, icon disc, title/subtitle and a capsule bar with the
   **real** count (`AdhkarContent.forCategory(id).length`) and a gold forward
   button. «عرض الكل» stays hidden (no destination). The five adhkar cards open
   `AdhkarReadingScreen`; **«الأدعية»** opens `DuaCategoriesScreen` — thirteen
   pure-Dart library-icon doors with Khatwa token gradients, large type and
   each door's real count (no adhkar photos are reused). «أبواب الأدعية» and
   each dua category screen use the clean pure-Dart `DuaScreenHeader` — centred
   title and centred subtitle, plain borderless back control, no image/header
   area, no placeholder and no stray border; the category grid sits directly
   below. Each door card uses the same `.985` press contraction/spring as the
   adhkar category cards. Category screens list the shared dua cards.
3. **Reminder strip** — «تذكّر دائمًا .. ذكر الله هو سر السعادة والطمأنينة».
4. **Back** — a circular back control at the physical top-left pops to «عُدّة».
   The list keeps 122 dp bottom clearance (the shell's bar sits above the root,
   but the landing is pushed as a sub-route and keeps the app convention).

No diamond/square/line decorative motif is drawn: the old ornament divider was
removed from the hero, reminder strip and legacy hero.

## Theme — one Khatwa identity

The adhkar branch's «Morning sage / Evening deep green» app-wide palette was
reverted. `lib/core/theme/app_theme.dart` and `design_tokens.dart` are back to
the production `main` values exactly, and `KhatwaColors.stripLight` /
`.stripDark` are gone. The adhkar screens now read the same theme as the rest of
the app:

* **Landing** — `KhatwaTokens.of(context)` for ground, text, chips, icons and
  the reminder strip. Text/scrims **on photos** use `AdhkarStyle.overlay`
  (`KhatwaTokens.dark` as tokens, production values) for legibility in both
  modes; this is a scrim, not a second palette.
* **Footer of the legacy card** — `AdhkarStyle.footerFill` maps to
  production tokens: light `t.pri` (emerald), dark `t.card`.
* **Reading screen** — `AdhkarPalette.fromTokens(t)`:
  `background→t.bg`, `card→t.card`, `cardCompleted→t.card2`, `footer→t.soft`,
  `gold→t.gold`, `softGold→t.goldText`, `goldHairline→t.gold2`,
  `textPrimary→t.ink`, `textMuted→t.muted`, `divider→t.line`,
  `progressTrack→t.soft`, `progressFill→t.pri`, `barSurface→t.card`,
  `checkFill→t.gold`, `checkIcon→t.bg`, `headerScrim→KhatwaTokens.dark.bg`
  (the photo header's dark scrim only). `AdhkarVariant` still selects the
  day/night **card artwork**, not a colour identity.

### App-wide tokens restored from `main`

| Token | Restored value |
|---|---|
| `KhatwaColors.emerald` / `KhatwaTokens.light.pri` | `#0E5A4F` |
| `KhatwaColors.lightBackground` / `KhatwaTokens.light.bg` | `#F1F5F3` |
| `KhatwaColors.darkBackground` / `KhatwaTokens.dark.bg` | `#0B1513` |
| `KhatwaColors.darkCard` / `KhatwaTokens.dark.card` | `#142520` |
| `KhatwaColors.darkSurface` | `#1B2E29` |
| `KhatwaColors.lightLine` / `KhatwaTokens.light.line` | `#E0E8E4` |
| `KhatwaColors.darkLine` / `KhatwaTokens.dark.line` | `#22372F` |
| `KhatwaColors.lightSoft` / `KhatwaTokens.light.soft` | `#E2EFEA` |
| `KhatwaColors.darkSoft` / `KhatwaTokens.dark.soft` | `#1B332B` |
| `KhatwaTokens.light.pri` / `.card2` / `.soft` / `.accent` | `#0E5A4F` / `#E2EFEA` / `#E2EFEA` / `#0E5A4F` |
| `KhatwaTokens.dark.card2` / `.soft` | `#1B332B` / `#1B332B` |
| `AppTheme` seed / primary / secondary | `KhatwaColors.emerald` / `KhatwaColors.emerald` / gold |
| `KhatwaBottomNav` dark surface + bar line/inactive/active | `#14211D`, `#22352E`/`#E0E8E4`, `#93A79D`/`#66766F`, `#45B08F`/`emerald` |
| Onboarding slide dark card | `#1B332B` |

No `stripLight`/`stripDark` token remains.

## Images and licences

All artwork used by this section is **owner-created / owner-supplied** and was
committed to the repository by the product owner (Hasan):

* `assets/adhkar/adhkar_image_01..08.jpg` — the eight landing/reading photos
  (committed 2026-12-16 in `510a153`, described as the owner's JPEGs; no
  third-party stock source). Slot list: 01 hero day, 02 الصباح, 03 المساء,
  04 الصلاة, 05 النوم, 06 الأدعية, 07 متنوعة, 08 hero night.
* `assets/adhkar_lab/cards/adhkar_landscape_{day,night}.png` and
  `adhkar_corner_ornament_{day,night}.png` — the reading-card artwork, copied
  byte-identically from the owner's delivery (commit `da62b65`, 2026-12-17).
  They are not redrawn, recompressed or resized.

No third-party licence is required for these owner-supplied assets; no artwork
was substituted. The earlier temporary placeholder was removed.

## Content

`AdhkarContent` reads `assets/adhkar_content/*.json` (bundled, offline):
`morning_evening.json` 59 (الصباح 29 والمساء 30, split by `periods`),
`sleep.json` 15, `prayer.json` 13 (أذكار بعد الصلاة), `waking.json` 3
(الاستيقاظ), `duas.json` 105 (the original Khatwa ids, each assigned to exactly
one of thirteen `category` doors), `daily.json` 216 — **411 items** in the six
files. The five Athkari groups are taken from **Athkari 4.0.10**'s bundled
Hisn al-Muslim database (`sbh_msa_zkrlr.db`) in its exact selection and order,
preserving its prefix (`prfx`), count (`count`), notes/virtues (`note`),
bracketed Quran references (moved to `reference`), and its light selective
tashkeel. The duas keep their existing text and notes and add a `category` key;
the old `sourceNote` remains readable as the card's note. The earlier cleanup
audit and its historical counts remain in `docs/adhkar-content-audit.md`.

Every item has a positive integer `repeat` (the stated count, or 1 when none is
stated). The reading screen's **remaining** pill starts at the required count
and decrements to zero on each tap (card or pill); the stored counter still
records completed taps, so progress and server facts keep their meaning. Card
counts are real category lengths; the progress bar and font-size control act on
the whole category. `Share` is the small corner control and opens the system
share sheet with the rendered card image alone; it never changes the count.
`prefix` and `note` are optional fields; both are rendered on the card (prefix
small and faded near the top, note/reference small and faded under the dhikr).

## 2026-12-26 — local reminders and Profile consistency

* **Three local adhkar reminders:** morning (07:00), evening (17:00) and sleep
  (21:30) Damascus wall-clock, one persisted «تذكير الأذكار» switch in
  Settings → الإشعارات (default on), no per-category switches or custom times;
  offline, with a fresh MAX-importance channel `adhkar_reminders_v1`. Tapping
  a reminder opens its category reading screen. See
  `docs/local-reminders-audit.md`.
* **Statistics adhkar consistency:** the Statistics screen (not Profile) shows
  one compact table for every dhikr category except du'a — morning, evening,
  sleep, after prayer and waking — with current consecutive completed days and
  total completed days from `my_adhkar_stats()` over real
  `adhkar_item_completions` using canonical category totals and server Damascus
  days. A day counts only when the whole category is completed; today-incomplete
  keeps a live streak, a missed yesterday resets it to zero. The stats RPC also
  returns today/per-prayer flags and the client merges local completion so the
  card, consistency table and points never disagree; the card now schedules
  waking/morning/evening/sleep/five after-prayer windows from prayer times.

## Legacy `AdhkarScreen`

`lib/ui/screens/adhkar/adhkar_screen.dart` and its widgets are the earlier
tab-body design. They are not mounted or routed in 1.2.0; their tests stay
green (`test/ui/adhkar_screen_test.dart`), adapted only for the restored theme
tokens and the removed ornament.

## 1.2.1 reading polish (2026-12-18)

* **Floating footer:** `AdhkarReadingScreen` overlays a rounded card-surface
  bar with 14 px side margins, a soft `KhatwaTokens.shadow`, progress/count and
  the font control; it stacks vertically on very narrow widths.
* **Counter:** every dhikr starts at `0`. A tap increments; at `repeat` it is
  complete; one more tap resets to `0`. Overall progress counts items whose
  count reached `repeat`.
* **Font:** default is the smallest step (`minFontSize = 20`). The control is a
  single pill with a clear `Aa` centre and disabled ends at min/max.
* **Share as image:** `AdhkarCardShare` paints a 1080 px-wide PNG of the card
  (active light/dark tokens, artwork, dhikr text, reference, and the app icon
  with the collection/repetition footer), verifies the PNG and shares **the
  image alone** — no caption or subject text is attached.
* **Landing void:** the 122 px bottom padding after the grid is gone; the
  reminder strip sits in a `SliverFillRemaining` aligned to the bottom with
  safe-area padding, so tall screens have no dead area under it.
* **Daily sheet:** the «لا يتوفّر مصدر موثّق…» line is deleted; the sheet uses
  active tokens for its inner box, not the photo overlay.

## 1.3.10 — صورة الذكر (2026-12-20)

* **ملاءمة النص:** ارتفاع البطاقة يتبع النص فعلاً (`topInset + block +
  footerGap + landscapeHeight` بحد أدنى 620px بدل 1180px ثابتة)، وتباعد
  الأسطر أخف، فنص قصير لم يعد يجلس في فراغ كبير.
* **تذييل جديد:** تذييل الصورة يعرض اسم مجموعة الذكر (مثل «أذكار الصباح»)
  وعدد التكرار («تُقال ٣ مرات» / «تُقال مرة واحدة») بدل «خطوة» وحدها، مع
  بقاء أيقونة التطبيق كعلامة؛ شريط الصورة السفلي بقي هادئاً خلف التذييل.

## 2026-12-26 — الأدعية وتنظيف الحواف

* **قصّ الحواف:** بطاقات أبواب الأدعية تُقصّ الآن داخل `ClipRRect` بحواف
  دائرية (`Clip.antiAlias`) قبل رسم الدائرة الزخرفية؛ لا يظهر حد مستقيم أو
  شريحة عند الزاوية العلوية في الوضعين الفاتح والداكن. راجعت بقية البطاقات
  ذات الزخارف الممتدة (أذكار اليوم، بطاقات الأذكار، بطاقات التطبيق، ترشيحات
  الترتيب، الورد، المجموعة) وكانت محاطة بـ`ClipRRect` أو `HeroArc`، ولم يبقَ
  غير بطاقة الأدعية.
* **مشاركة الصورة (تحديث 2026-12-26 مساءً):** عنوان المجموعة يظهر كبيراً
  وعريضاً في وسط أعلى الصورة، وتحته عدد التكرار («تُقال مرة واحدة» / «تُقال
  N مرات») في الوسط؛ شارة QR الموحّدة في الزاوية اليمنى السفلى بألوان تتبع
  الوضع الفاتح/الداكن (خلفية داكنة ووحدات فاتحة في الوضع الليلي)، بلا لوحة
  تذييل منفصلة ولا تكرار للأيقونة أو
  الاسم، والصورة وحدها بلا نص أو موضوع.

## 1.3.11 — مشاركة الصورة بلا نص (2026-12-20)

* **الصورة وحدها:** `AdhkarCardShare.shareParamsFor` يرسل ملف PNG فقط؛ أُزيل
  `text` (نص الذكر) ولم يُضف `subject` أو أي نص بديل. المشاركة النصية المنفصلة
  إن وُجدت لم تتغيّر. تصميم الصورة القديم وتذييله (الأيقونة واسم المجموعة وعدد
  التكرار) كما هو.


## 1.3.0 — الإصدار النهائي (2026-12-20)

* **مشاركة الصورة وحدها** ضمن الإصدار الأول للجميع: تصل صورة الذكر إلى
  واتساب وغيرها بلا نص مكرّر تحتها، مع بقاء تصميم الصورة وتذييلها كما هو.


## 1.3.2 OTA — بطاقة أذكار اليوم وحفظ التقدّم (2026-12-20)

* **بطاقة اليوم الزمردية:** حلّت `AdhkarTodayCard`
  (`lib/ui/widgets/adhkar_today_card.dart`) مكان حاوية «هذا الأسبوع» في
  شاشة اليوم، بنفس الموضع والهوامش (أسفل بطاقات السلاسل، فوق «مجموعاتي»).
  أُزيلت بطاقة الأسبوع ونصوصها غير المستخدمة، وبقيت بيانات الأسبوع في
  النماذج حيث تحتاجها الشاشات الأخرى.
* **حسب الوقت:** تنتقل البطاقة بين أذكار الصباح بعد الفجر، والمساء بعد
  العصر، والنوم ليلاً (مع رجوع إلى ٤:٠٠/١٥:٠٠/٢١:٠٠ عند غياب المواقيت)،
  وتُحدَّث عند تغيّر المواقيت أو الموقع وعند عودة التطبيق. لا تعرض أي عبارة
  توقيت، وتستعمل تدرّجات زمردية هادئة فاتحة/داكنة مع قصّ الزوايا ٢٦ بلا ظل.
* **التقدّم الحقيقي:** يُحفظ تقدّم كل فئة لكل يوم محلي في
  `AdhkarProgressStore` فوق `SharedPreferences` (حد أقصى ١٤ يوماً) عبر
  `AdhkarProgressService`. المكتمل يبقى في مكانه بشارة ذهبية و«أتممتها اليوم،
  تقبل الله» وقابلاً للضغط؛ وقيد التقدّم يعرض «أكملت X من Y» مع خط ذهبي؛
  والفترة التالية تبدأ فئتها الخاصة من صفر. الضغط يفتح شاشة القراءة الموجودة
  لنفس الفئة عبر `openAdhkarCategory`، وتُستعاد العدّادات عند إعادة الفتح.

## 2026-12-26 — أبواب أدعية بلا صور، حبّة عدّ أكبر، خطوط، ولمسات ضغط

* **أبواب الأدعية (Dart خالص):** أُعيد بناء `DuaCategoriesScreen` بشبكة بطاقات
  من أيقونات Lucide وتدرّجات من رموز Khatwa (زمردي/ذهبي/أزرق/وردي)، بلا أي
  صورة من صور الأذكار: اسم الباب ووصفه وعدده الحقيقي بخط كبير، وترويسة تدرّج
  زمردي (`AdhkarHeader` مع `imageAsset: null`). شاشة قراءة الدعاء تستعمل
  الترويسة نفسها بلا صورة.
* **حبّة العدّ:** صارت عريضة وممتلئة في منتصف أسفل البطاقة (نحو 48% من عرض
  البطاقة، بحدّ أدنى 140px وأقصى 220px)، برقم 28px واضح وظل خفيف لا يصطدم
  بشريط التقدّم، وتبقى قريبة من الحافة السفلية للبطاقة.
* **الضغط:** البطاقة والحبّة تنقبضان فور لمس الشاشة وترتدّان عند الإفلات
  (transform فقط، مناسب لـ90fps)، والرقم يتدحرج عند النقص، وعلامة الإتمام أكبر
  تُرسم وتنبثق؛ كل ذلك يحترم `MediaQuery.disableAnimations`.
* **اختيار الخط:** داخل الشريط العائم زرّ نوع الخط يعرض الخط الحالي ويفتح
  `KhatwaDialogCard` بمعاينة كل خط من خطوط التطبيق المضمّنة (`kAdhkarFontOptions`
  في `adhkar_fonts.dart`: أميري وخطوة). الاختيار يُطبَّق فوراً ويُحفظ في
  `AdhkarProgressStore`/`AdhkarProgressService` (`khatwa.adhkar.font.v1`)،
  ويُستعمل أيضاً في صورة المشاركة. إضافة خط مستقبلي = مدخل واحد في القائمة.
* **أحجام النوافذ (إصلاح شامل):** صُغِّرت `KhatwaCelebration` لتلتفّ حول
  محتواها (بلا عرض ثابت 300px، حلقة 78px وحشوات متوازنة)، و`KhatwaDialogCard`
  (زر الإغلاق فوق المحتوى بدل صفّ فارغ، حلقة 50px، حد أقصى 360px)، ونوافذ
  التأكيد والتنبيه والتحديث و«ما الجديد» وبطاقة إتمام الورد وتعديل الاسم
  وتأكيد الأدمن ومنتقي الوقت وورقة الذكر: حشوات مضغوطة، أزرار `minHeight`
  تنمو مع الخط الكبير، ولا `KhatwaDialogBody` متداخل. راجع قائمة الأسطح في
  تقرير التغيير.

## 2026-12-25 — محتوى أذكاري، بطاقة جديدة، وحركات

* **محتوى أذكاري:** أُخذت مجموعات الصباح (٢٩) والمساء (٣٠) والنوم (١٥) وبعد
  الصلاة (١٣) والاستيقاظ (٣) من قاعدة بيانات تطبيق «أذكاري» 4.0.10
  (`sbh_msa_zkrlr.db`) بنفس الاختيار والترتيب والبريفكس والعدد والملاحظات
  والمراجع، مع تشكيلها الخفيف المنتقى. استُخرجت المراجع القرآنية بين الأقواس
  إلى حقل `reference`، وحُفظت الفضائل في `note`.
* **أبواب الأدعية:** الأدعية الـ١٠٥ الأصلية بقيت كما هي، وصُنّفت كلها في باب
  واحد من ثلاثة عشر باباً (الهم والقلق، الرزق والبركة، الشفاء والعافية،
  الدراسة والامتحانات، الاستغفار والتوبة، الصلاة والعبادة، النوم والاستيقاظ،
  الطعام واللباس والمنزل، الحماية من الشرور، المطر والرياح، الآخرة والجنائز،
  الأدعية الجامعة، أدعية الصباح والمساء). بطاقة «الأدعية» تفتح شاشة اختيار
  الأبواب ببطاقات صور بعدّادات حقيقية، وكل باب يفتح أدعيته في نفس شاشة
  القراءة.
* **البطاقة:** البريفكس صغير باهت في أعلى البطاقة، والذكر في المنتصف تماماً،
  والمرجع والملاحظة صغيران باهتان تحته، وأيقونة المشاركة صغيرة في الزاوية،
  وحُذف تذييل «التكرار/مشاركة». زر العدّ حبّة عائمة تحت البطاقة مباشرة تحمل
  العدد المتبقي فقط، والضغط على البطاقة أو الحبّة ينقصه؛ الحالة المكتملة
  بشارة ذهبية متحركة. الخط المستعمل هو Amiri المضمّن للنص القرآني/الذكر
  وIBM Plex Sans Arabic للواجهة والملاحظات — دون خط جديد.
* **الحركات:** ضغط بنبض خفيف (transform فقط)، ورقم الحبّة يتدحرج عند النقص،
  وعلامة الإتمام تُرسم وتنبثق، والبطاقة تهدأ عند الإتمام، وشريط التقدّم
  يتحرك بسلاسة. إتمام المجموعة يعرض `KhatwaCelebration` («أنهيته لليوم»)
  مرة واحدة لكل إتمام، قابلاً للإغلاق باللمس، ويحترم تقليل الحركة
  (`MediaQuery.disableAnimations`) وإعداد «تقليل التأثيرات».


## 2026-12-27 — real Athkari card font + many free faces

* **Default font is now the exact Athkari 4.0.10 reading font.** Extracted
  from `assets/fonts/muhannad_font.ttf` in the Athkari XAPK: 662,796 bytes,
  SHA-256 `68829f7a70d33aa589ef42c42a22e100f6a388be9c08ad79174de65b7004e83e`,
  Flutter family `Muhannad` (label «مهند»). Its internal family/PostScript name
  is still **Droid Naskh Shift Alt** (Regular, Version 1.10, designer Pascal
  Zoghbi, © 2010 Google), but this is a different, larger build than the AOSP
  SystemUI file Khatwa previously bundled; its own name table declares
  **Apache License 2.0** (no standalone licence file exists in the Athkari
  APK). Licence record: `assets/fonts/adhkar/muhannad/LICENSE.txt`.
* **Athkari card settings replicated for the default `Muhannad` face:** main
  text weight 400, line-height 1.6, `TextAlign.justify`, no letter spacing;
  prefix `max(12, round(0.4 × (size − 20) + 14))` (14 at default size 20);
  note size `max(11, round(0.3 × (size − 20) + 12))` (12 at 20), both scaling
  with the chosen body size. Prefix uses the reading face; reference, note and prefix follow the chosen reading font; counters and all UI chrome stay in IBM Plex Sans Arabic. The
  shared PNG follows the same default metrics. Existing faces keep their old
  metrics unchanged (weight 500, height 1.7, centred, fixed 13.5/12 metadata).
* **Existing fonts are kept and more free faces added.** The picker now lists
  22 faces, shown to members only as neutral numbered names **خطوة 1 … خطوة 22**
  (never the actual font names; the default Muhannad is خطوة 1). The 8 added
  faces (Noto Kufi Arabic, Noto Sans Arabic, Rakkas, Lalezar, Harmattan,
  Changa, Readex Pro, Kufam) are SIL OFL 1.1 from Google Fonts with `OFL.txt`
  beside each TTF under `assets/fonts/adhkar/`.
* Qumra/Qomra remains excluded (strictly commercial); the free faces above
  replace it. The former About sources section was removed; licence copy stays
  in the ARB strings for the website.

## وقت الأذكار (2027-01-01)

* كل مجموعة أذكار تُحسب مرة واحدة في نافذتها: الاستيقاظ من الفجر إلى 9:00،
  الصباح من الفجر إلى 18:00 (ثانوي بعد الاستيقاظ)، المساء من 18:00 إلى الفجر
  التالي، والنوم من العشاء إلى الفجر التالي، وأذكار بعد الصلاة من كل صلاة إلى
  الصلاة التالية (العشاء إلى الفجر).
* نافذة النوم/العشاء/المساء تعبر منتصف الليل بنفس تاريخ بدايتها، ولا تترست
  بمنتصف الليل؛ وبعد الفجر تبدأ نافذة جديدة. التقدم الناقص يُستكمل داخل النافذة،
  والقراءة خارج النافذة لا تُحسب، والمزامنة دون إنترنت تستخدم وقت الإتمام
  الحقيقي ونافذته.
* أذكار بعد الصلاة: خمس نوافذ مستقلة فقط، مرة لكل صلاة، والقراءة قبل دخول وقت
  الصلاة لا تُحسب لها، وإعادة القراءة داخل النافذة نفسها لا تضيف نقاطاً.
