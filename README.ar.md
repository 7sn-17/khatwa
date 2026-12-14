<div align="center" dir="rtl">

[English](README.md) · [**العربية**](README.ar.md)

<br/>

<img src="assets/icon/app_icon.png" alt="أيقونة تطبيق خطوة" width="120" height="120">

<h1>خطوة · Khatwa</h1>

<p>
  <b>وردُ القرآن اليومي مع مجموعتك — تتّفقون على مقدار، تقرؤون معاً،<br/>
  ويحملُك الالتزام يوماً بعد يوم.</b>
</p>

<p><sub>رفيقك في ورد القرآن اليومي · عربيٌّ أولاً · أندرويد</sub></p>

<a href="https://github.com/7sn-17/khatwa/releases/latest"><img alt="أحدث إصدار" src="https://img.shields.io/github/v/release/7sn-17/khatwa?label=version&style=flat-square&color=0E5A4F"></a>
<a href="https://github.com/7sn-17/khatwa/actions/workflows/ci.yml"><img alt="حالة البناء" src="https://img.shields.io/github/actions/workflow/status/7sn-17/khatwa/ci.yml?label=build&style=flat-square&logo=github"></a>
<img alt="المنصّة: أندرويد" src="https://img.shields.io/badge/platform-Android-3DDC84?style=flat-square&logo=android&logoColor=white">
<img alt="مبنيّ بـ Flutter" src="https://img.shields.io/badge/Made%20with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white">
<img alt="الخادم: Supabase" src="https://img.shields.io/badge/Backend-Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white">
<img alt="الرخصة" src="https://img.shields.io/badge/license-Proprietary-6B7280?style=flat-square">

</div>

---

## عن المشروع

**«خطوة»** يحوّل قراءة القرآن إلى عادةٍ يوميّةٍ مشتركة. تتّفق المجموعة على عدد
صفحاتٍ ثابت، فيوزّع «خطوة» على كل عضوٍ ورده كل صباح، ويُبقي الجميع متحفّزين
بالسلاسل الشخصية والجماعية، والنقاط، ولوحة ترتيبٍ ودّية.

التطبيق **عربيٌّ أولاً**، **لأندرويد فقط**، ومبنيّ ليعمل على الطبقة المجانية: الهاتف
يتكفّل بالقراءة (مصحفٌ من 604 صفحات يُنزّله مرةً واحدة)، و**Supabase** هو المصدر
الوحيد للحقيقة في المجموعات والأوراد والترتيب.

> **لماذا وُجد؟** — القراءة وحدك يسهل تركها؛ أمّا القراءة معاً، وسلسلةٌ على المحكّ
> وموضعٌ في الترتيب، فلا.

| | |
| --- | --- |
| 🎯 **ما هو** | وردُ قرآنٍ يوميٌّ **جماعيّ** مع سلاسل ونقاط وترتيب |
| 📱 **المنصّة** | أندرويد 7.0 فأحدث (arm64 وarmeabi-v7a) |
| 🗣️ **اللغة** | العربية (جاهز للتعريب لاحقاً) |
| 💸 **التكلفة** | مجاني — بلا إعلانات، بلا تتبّع، بلا مشتريات |
| 🧱 **التقنيات** | Flutter · Supabase · Firebase (FCM) · ImageKit |

---

## لقطات الشاشة

<div align="center">

<table>
  <tr>
    <td><img src="docs/screenshots/01-today.png" height="360" alt="اليوم"></td>
    <td><img src="docs/screenshots/02-quran.png" height="360" alt="المصحف"></td>
    <td><img src="docs/screenshots/03-group.png" height="360" alt="المجموعة"></td>
    <td><img src="docs/screenshots/04-ranking.png" height="360" alt="الترتيب"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>اليوم</b></sub></td>
    <td align="center"><sub><b>المصحف</b></sub></td>
    <td align="center"><sub><b>المجموعة</b></sub></td>
    <td align="center"><sub><b>الترتيب</b></sub></td>
  </tr>
</table>

</div>

---

## أبرز المزايا

| | الميزة | ما تفعله |
| --- | --- | --- |
| 📖 | **قارئ القرآن (صور الصفحات)** | المصحف كاملاً بصور الصفحات المطبوعة (604 صفحات). يُنزَّل مرةً واحدة ويبقى معك، فتُقرأ بلا إنترنت. تصفّح بالسور أو الأجزاء أو الصور المصغّرة، واختر اتجاه القراءة، مع وضعٍ ليليّ يقلب الصفحة دون أن يمسّ الملف المحفوظ. |
| 👥 | **أوراد المجموعة** | أنشئ مجموعةً أو انضمّ برمزٍ من أربعة أحرف أو أرقام. يقسّم «خطوة» صفحات اليوم على المجموعة ويخبر كل عضوٍ بما عليه أن يقرأه اليوم بالضبط. |
| ✅ | **إتمام، تراجع، بلا إنترنت** | زر «أنهيت وردي» لا يُحتسب مرّتين، ويمكن التراجع عنه قبل منتصف الليل. وإن انقطع الاتصال يُحفَظ الإتمام ويُزامَن لاحقاً بوقته الحقيقي. |
| 🔥 | **السلاسل** | سلسلة شخصية تنكسر بأي يومٍ فائت، وسلسلة جماعية **تتجمّد** (لا تنكسر) عند غيابٍ واحد. |
| 🏆 | **النقاط والترتيب** | ١٠ نقاط للحضور، ونقطة عن كل صفحة ورد (بسقف ٢٠)، وكل صفحة مزايدة بنقطة بلا سقف، و+٥ قبل الظهر، و٣/٢/١ لأول ثلاثة أنهوا — على **خمس لوحات**: النقاط، والختمات، والنشاط، والسلسلة، والدعوات. |
| ⏩ | **المزايدة (قراءةٌ متقدّمة)** | خُذ صفحاتٍ بعد نصيب اليوم، من مؤشّرك أنت: ترفعها أو تخفّضها أو تلغيها خلال اليوم كله، ولا تمسّ نصيب غيرك. |
| 🎁 | **الدعوات** | لكل حسابٍ كودُه الخاص من ستّ خانات. من يدخل كودك تكسبان معاً ٥ نقاط، ولوحة الدعوات تحتسب من انضمّ بكودك **وأتمّ أول وردٍ له**. |
| 🔔 | **الإشعارات** | ورد الصباح، ودعوات التشجيع، وإعلانات المجموعة، وإنجازاتك — ولكلٍّ مفتاحه الخاص. |
| ⚡ | **المزامنة الفورية** | إتمام الأعضاء وحالة التشجيع تظهر لبقية المجموعة لحظياً، عبر قناةٍ واحدة لكل مجموعة تُغلَق حين تترك الشاشة. |
| 🕌 | **دورات الختمة** | أتمّوا ختمةً كاملةً معاً، بنصيبٍ لكل عضو، وسجلٍّ لكل دورةٍ أُنجزت. |
| 💡 | **«رأيك مسموع»** | لوحة اقتراحاتٍ داخل التطبيق بلا أسماء — اطرح فكرتك، وصوّت لما يعجبك، وتابع ما يُنفَّذ. |
| 🔄 | **التحديثات** | تحديث APK موقّعٌ من داخل التطبيق، **وإصلاحاتٌ سريعة** في الخلفية عبر `flutter_patcher` تُطبَّق عند التشغيل التالي مع تراجعٍ تلقائيّ عند الفشل. |
| 🌙 | **نهار وليل** | مظهرٌ كاملٌ بنمطيه مبنيٌّ من مجموعة رموزٍ واحدة، مع وضعٍ لتقليل المؤثرات على الأجهزة الضعيفة. |

---

## التقنيات المستخدمة

| المجال | التقنية |
| --- | --- |
| **التطبيق** | <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white"> <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white"> <img alt="Riverpod" src="https://img.shields.io/badge/Riverpod-0E5A4F?style=flat-square"> <img alt="freezed" src="https://img.shields.io/badge/freezed-2D3748?style=flat-square"> |
| **الخادم** | <img alt="Supabase" src="https://img.shields.io/badge/Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white"> <img alt="PostgreSQL" src="https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white"> <img alt="pg_cron" src="https://img.shields.io/badge/pg__cron-336791?style=flat-square&logo=postgresql&logoColor=white"> |
| **الإشعارات** | <img alt="Firebase Cloud Messaging" src="https://img.shields.io/badge/Firebase%20FCM-FFCA28?style=flat-square&logo=firebase&logoColor=black"> |
| **الصور** | <img alt="ImageKit" src="https://img.shields.io/badge/ImageKit-0E5A4F?style=flat-square"> |
| **التحديثات** | <img alt="GitHub Releases" src="https://img.shields.io/badge/GitHub%20Releases-181717?style=flat-square&logo=github&logoColor=white"> <img alt="flutter_patcher" src="https://img.shields.io/badge/flutter__patcher-0E5A4F?style=flat-square"> |
| **البناء الآلي** | <img alt="GitHub Actions" src="https://img.shields.io/badge/GitHub%20Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white"> |

- **Supabase** هو المصدر الوحيد للحقيقة: Postgres، ودخول Google، والمزامنة الفورية،
  والدوال الطرفية، و`pg_cron` — بحماية Row Level Security، وكل كتابةٍ موثوقةٍ خلف
  دالّة `SECURITY DEFINER`.
- **Firebase** للإشعارات والتحليلات والأعطال **فقط** — لا Firestore ولا دخول Firebase.
- **ImageKit** يستقبل صور الحساب بتوقيعٍ من دالّة طرفية؛ المفتاح الخاص لا يغادر الخادم.

---

## بنية المشروع

«خطوة» مبنيٌّ بطبقاتٍ ذات تبعيةٍ **نزولية** صارمة — `ui → logic → data` — فيمكن
إعادة تصميم أي شاشةٍ أو استبدالها دون المساس بالخادم.

```text
lib/
├── ui/        الشاشات والعناصر — لا تستورد data/ أو supabase_flutter
├── logic/     مزوّدات Riverpod والمتحكّمات والخدمات
├── data/      النماذج والمستودعات، وSupabaseClient الوحيد
├── core/      الإعدادات والثوابت والمظهر والموجّه
├── features/  ميزات قائمة بذاتها (محدّث APK + الإصلاحات السريعة)
└── l10n/      ملفات النصوص .arb (بالعربية أولاً)
```

> **نظام التصميم** — مجموعة رموزٍ واحدة لكل نمط (`design_tokens.dart`) تبني كِلا
> `ThemeData`، فلا يفترق النهار عن الليل أبداً. خطّ IBM Plex Sans Arabic وخطّ
> أيقونات Lucide مُضمَّنان داخل التطبيق؛ ولا يُجلب شيءٌ من الشبكة وقت التشغيل.

التفاصيل في [`AGENTS.md`](AGENTS.md) و[`PRD.md`](PRD.md) و[`tasks.md`](tasks.md).

---

## التحميل والتثبيت

<div align="center">

<a href="https://github.com/7sn-17/khatwa/releases/latest">
  <img alt="نزّل تطبيق v1.0.2" src="https://img.shields.io/badge/⬇%20نزّل-التطبيق%20·%20v1.0.2-0E5A4F?style=for-the-badge&logo=android&logoColor=white">
</a>

<br/><br/>

**أحدث إصدار:** [**v1.0.2**](https://github.com/7sn-17/khatwa/releases/latest)

</div>

1. افتح [أحدث إصدار](https://github.com/7sn-17/khatwa/releases/latest).
2. نزّل الملف المناسب لجهازك:
   - **`Khatwa.apk`** — أجهزة 64-بت (arm64-v8a)، وهي الغالبة، وهي وحدها التي
     تتلقّى الإصلاحات السريعة.
   - **`Khatwa-armeabi-v7a.apk`** — الأجهزة الأقدم 32-بت (armeabi-v7a).
3. حين يطلب أندرويد ذلك، اسمح بـ**«تثبيت تطبيقات مجهولة المصدر»** لمتصفّحك أو
   مدير الملفات، ثم افتح الملف وثبّته.

> **أندرويد 7.0 (API 24) فأحدث.** النسختان التطبيق نفسه؛ وجود نسخة 32-بت هو ما
> يجعل التثبيت ممكناً على جهاز أقدم. ويبقى «خطوة» محدَّثاً: يتحقّق من إصدار APK
> أحدث (المناسب لمعمارية جهازك) ومن الإصلاحات السريعة على نسخة 64-بت، ولا يثبّت
> شيئاً دون لمسةٍ منك.

---

## طريقة البناء

> مجلد `android/` **يُولَّد ولا يُحفظ في المستودع**. راجع
> [`docs/SETUP.md`](docs/SETUP.md) لمعرفة قيم `.env` وملف `google-services.json`
> التي يحتاجها البناء.

```bash
# ١. استنساخ المستودع
git clone https://github.com/7sn-17/khatwa.git
cd khatwa

# ٢. الحزم وتوليد الكود
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# ٣. بناء نسختَي إصدار موقّعتين (واحدة لكل معمارية)
flutter build apk --release --split-per-abi --target-platform android-arm64
flutter build apk --release --split-per-abi --target-platform android-arm
```

للتشغيل أثناء التطوير استخدم `flutter run`، ولإعادة ما يفحصه CI محليّاً:

```bash
dart format lib test
flutter analyze
flutter test
```

---

## التوثيق

| المستند | المحتوى |
| --- | --- |
| [`PRD.md`](PRD.md) | متطلبات المنتج — المرجع في السلوك |
| [`tasks.md`](tasks.md) | خطة البناء وحالة المراحل |
| [`AGENTS.md`](AGENTS.md) | قواعد المستودع والبنية ونظام التصميم |
| [`AGENT_PROMPT.md`](AGENT_PROMPT.md) | **البريف الجاهز لأيّ وكيل جديد**: ماذا يقرأ، وبأيّ ترتيب، وما لا يجوز خرقُه |
| [`docs/SETUP.md`](docs/SETUP.md) | المشاريع السحابية، ودخول Google، وFirebase/FCM، والتوقيع |
| [`docs/RELEASING.md`](docs/RELEASING.md) | خطّ الإصدار الآليّ الموقّع |
| [`docs/OTA.md`](docs/OTA.md) | الإصلاحات السريعة: الأسس، ودليل التنفيذ، والتوقيع |
| [`docs/mushaf-reader.md`](docs/mushaf-reader.md) | قارئ المصحف بصور الصفحات |
| [`supabase/README.md`](supabase/README.md) | مخطّط قاعدة البيانات والدوال والمهامّ المجدولة |

---

## المساهمة والدعم

نرحّب بالمساهمات والتقارير والأفكار.

- **اقرأ أولاً:** [`AGENT_PROMPT.md`](AGENT_PROMPT.md) — البريف الكامل لأيّ وكيل جديد
  (ماذا يقرأ، وبأيّ ترتيب، وكيف يتحقّق ويُصدر) — ثم [`AGENTS.md`](AGENTS.md)
  و[`CONTRIBUTING.md`](CONTRIBUTING.md).
- **عثرت على خلل أو أردت ميزة؟** افتح [issue](https://github.com/7sn-17/khatwa/issues)
  — أو أرسلها من داخل التطبيق عبر **«رأيك مسموع»**.
- **الأمان:** أبلغ عنه على انفراد، لا في issue عامّة — راجع [`SECURITY.md`](SECURITY.md).
- **سير العمل:** تفرّع من `main`، حافظ على طبقات `ui → logic → data`، ثم افتح PR.

---

## الرخصة

**ملكية خاصة — © 2026 حسن ([@7sn-17](https://github.com/7sn-17)). جميع الحقوق محفوظة.**

«خطوة» تطبيقٌ مجانيٌّ غير تجاري. الشيفرة منشورةٌ للشفافية والتوزيع؛ و**لا تُمنح أي
حقوقٍ لإعادة الاستخدام أو التعديل أو إعادة التوزيع** دون إذنٍ كتابي.

---

<div align="center" dir="rtl">

<a href="https://github.com/7sn-17"><img alt="حساب GitHub" src="https://img.shields.io/badge/GitHub-@7sn--17-181717?style=flat-square&logo=github&logoColor=white"></a>
<a href="https://github.com/7sn-17/khatwa/issues"><img alt="افتح issue" src="https://img.shields.io/badge/Issues-open%20one-0E5A4F?style=flat-square&logo=github&logoColor=white"></a>

<br/><br/>

صُنع بـ ❤️ لخدمة مجتمع القرآن.

<sub>﴿ وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا ﴾</sub>

</div>
