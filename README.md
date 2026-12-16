<div align="center">

[**English**](README.md) · [العربية](README.ar.md)

<br/>

<img src="assets/icon/app_icon.png" alt="Khatwa app icon" width="120" height="120">

<h1>خطوة · Khatwa</h1>

<p>
  <b>A daily group Quran wird — pick a goal with your group, read together,<br/>
  and let the streak carry you.</b>
</p>

<p><sub>رفيقك في ورد القرآن اليومي · Arabic-first · Android</sub></p>

<a href="https://github.com/7sn-17/khatwa/releases/latest"><img alt="Latest version" src="https://img.shields.io/github/v/release/7sn-17/khatwa?label=version&style=flat-square&color=0E5A4F"></a>
<a href="https://github.com/7sn-17/khatwa/actions/workflows/ci.yml"><img alt="Build status" src="https://img.shields.io/github/actions/workflow/status/7sn-17/khatwa/ci.yml?label=build&style=flat-square&logo=github"></a>
<img alt="Platform: Android" src="https://img.shields.io/badge/platform-Android-3DDC84?style=flat-square&logo=android&logoColor=white">
<img alt="Made with Flutter" src="https://img.shields.io/badge/Made%20with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white">
<img alt="Backend: Supabase" src="https://img.shields.io/badge/Backend-Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white">
<img alt="License: Proprietary" src="https://img.shields.io/badge/license-Proprietary-6B7280?style=flat-square">

</div>

---

## About the Project

**Khatwa (خطوة — “a step”)** turns reading the Quran into a shared daily habit. A
group agrees on a number of pages, Khatwa hands each member their *wird* every
morning, and the app keeps everyone going with personal and group streaks, points
and a friendly leaderboard.

It is **Arabic-first**, **Android-only** and built to run on a free tier: the
phone owns the reading (the mushaf's page fonts it downloads once and keeps),
while Supabase is the single source of truth for groups, assignments and
rankings.

> **Why it exists** — reading alone is easy to drop. Reading together, with a
> streak on the line and a place on the board, is not.

| | |
| --- | --- |
| 🎯 **What** | A daily *group* Quran wird with streaks, points and ranking |
| 📱 **Platform** | Android 7.0+ (arm64 and armeabi-v7a) |
| 🗣️ **Language** | Arabic (English-ready i18n) |
| 💸 **Cost** | Free — no ads, no tracking, nothing to buy |
| 🧱 **Stack** | Flutter · Supabase · Firebase (FCM) · ImageKit |

---

## Screenshots

<div align="center">

<table>
  <tr>
    <td><img src="docs/screenshots/01-today.png" height="360" alt="Today"></td>
    <td><img src="docs/screenshots/02-quran.png" height="360" alt="Mushaf reader"></td>
    <td><img src="docs/screenshots/03-group.png" height="360" alt="Group"></td>
    <td><img src="docs/screenshots/04-ranking.png" height="360" alt="Ranking"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Today</b></sub></td>
    <td align="center"><sub><b>Mushaf</b></sub></td>
    <td align="center"><sub><b>Group</b></sub></td>
    <td align="center"><sub><b>Ranking</b></sub></td>
  </tr>
</table>

</div>

---

## Key Features

| | Feature | What it does |
| --- | --- | --- |
| 📖 | **Quran reader (text mushaf)** | The full 604-page Madinah mushaf, drawn from its own printed text in the QCF v2 page fonts (downloaded once, kept forever, so it reads fully offline). Select an ayah to copy, share, bookmark or read its tafsir — the Muyassar and the Mukhtasar, both bundled — and search the Quran's text. Browse by surah, juz or page, pick your own reading direction, and read night mode in the app's own colours. |
| 👥 | **Group wirds** | Create a group or join one with a four-character code. Khatwa splits the daily pages for the group and tells each member exactly what to read today. |
| ✅ | **Finish, undo, offline** | “I finished my wird” is idempotent and can be undone before midnight. If the network is down, the finish is queued and synced later with its real time. |
| 🔥 | **Streaks** | A personal streak that breaks on any missed day, and a group streak that *freezes* (not breaks) on a single miss. |
| 🏆 | **Points & leaderboard** | 10 for showing up, a point a page for the wird (capped at 20) and every mazayada page uncapped, +5 before noon and 3/2/1 for the day's first three — ranked on five boards (points, khatmahs, activity, streak, invitations) from precomputed tables. |
| ⏩ | **Bids (reading ahead)** | Take pages past today's portion, from your own pointer: raise, lower or cancel it all day, and it moves only the bidder, never anyone else's share. |
| 🎁 | **Invitations** | Every account carries its own six-character code. A friend who enters it earns you both 5 points, and the invitations board ranks the friends who joined *and* finished their first wird. |
| 🔔 | **Notifications** | The morning wird, encouragement nudges, group announcements and achievement milestones — each with its own switch. |
| ⚡ | **Realtime** | Finishes and nudge states appear for the rest of the group instantly, over one Supabase Realtime channel per group that is torn down when you leave the screen. |
| 🕌 | **Khatmah rounds** | Run a full khatmah together, with a per-member share and a record of every completed round. |
| 💡 | **Suggestions board (رأيك مسموع)** | An anonymous in-app board — post an idea, upvote others, and watch what ships. |
| 🔄 | **OTA updates** | A signed in-app APK updater **and** background hotfixes via `flutter_patcher`, applied on the next launch with automatic rollback. |
| 🌙 | **Day & night** | A full light/dark theme built from a single token set, plus a reduced-effects mode for weaker devices. |

---

## Tech Stack

| Area | Technology |
| --- | --- |
| **App** | <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white"> <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white"> <img alt="Riverpod" src="https://img.shields.io/badge/Riverpod-0E5A4F?style=flat-square"> <img alt="freezed" src="https://img.shields.io/badge/freezed-2D3748?style=flat-square"> |
| **Backend** | <img alt="Supabase" src="https://img.shields.io/badge/Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white"> <img alt="PostgreSQL" src="https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white"> <img alt="pg_cron" src="https://img.shields.io/badge/pg__cron-336791?style=flat-square&logo=postgresql&logoColor=white"> |
| **Push** | <img alt="Firebase Cloud Messaging" src="https://img.shields.io/badge/Firebase%20FCM-FFCA28?style=flat-square&logo=firebase&logoColor=black"> |
| **Images** | <img alt="ImageKit" src="https://img.shields.io/badge/ImageKit-0E5A4F?style=flat-square"> |
| **Updates** | <img alt="GitHub Releases" src="https://img.shields.io/badge/GitHub%20Releases-181717?style=flat-square&logo=github&logoColor=white"> <img alt="flutter_patcher" src="https://img.shields.io/badge/flutter__patcher-0E5A4F?style=flat-square"> |
| **CI/CD** | <img alt="GitHub Actions" src="https://img.shields.io/badge/GitHub%20Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white"> |

- **Supabase** is the single source of truth: Postgres, Google sign-in, Realtime,
  Edge Functions and `pg_cron` — protected by Row Level Security, with every
  trusted write behind a `SECURITY DEFINER` RPC.
- **Firebase** is used for FCM / Analytics / Crashlytics **only** — never
  Firestore, never Firebase Auth.
- **ImageKit** receives avatar uploads signed by an Edge Function; the private
  key never leaves the server.

---

## Architecture

Khatwa is layered with a strict **downward** dependency — `ui → logic → data` —
so a screen can be redesigned or replaced without touching the backend.

```text
lib/
├── ui/        Screens & widgets — never import data/ or supabase_flutter
├── logic/     Riverpod providers, controllers & services
├── data/      Models, repositories, the only SupabaseClient
├── core/      Config, constants, theme, router
├── features/  Self-contained features (in-app APK updater + OTA patches)
└── l10n/      .arb string sources (Arabic-first)
```

> **Design system** — a single token set per brightness (`design_tokens.dart`)
> drives both `ThemeData`s, so light and dark can never drift apart. IBM Plex
> Sans Arabic and a vendored Lucide icon font are bundled; nothing is fetched at
> runtime.

More in [`AGENTS.md`](AGENTS.md), [`PRD.md`](PRD.md) and [`tasks.md`](tasks.md).

---

## Download & Install

<div align="center">

<a href="https://github.com/7sn-17/khatwa/releases/latest">
  <img alt="Download the v1.0.2 APK" src="https://img.shields.io/badge/⬇%20Download-APK%20·%20v1.0.2-0E5A4F?style=for-the-badge&logo=android&logoColor=white">
</a>

<br/><br/>

**Latest release:** [**v1.0.2**](https://github.com/7sn-17/khatwa/releases/latest)

</div>

1. Open the [latest release](https://github.com/7sn-17/khatwa/releases/latest).
2. Download the APK for your phone:
   - **`Khatwa.apk`** — 64-bit phones (arm64-v8a). This is almost certainly
     yours, and the only build that receives silent OTA hotfixes.
   - **`Khatwa-armeabi-v7a.apk`** — older 32-bit phones (armeabi-v7a).
3. When Android asks, allow **“Install unknown apps”** for your browser or file
   manager, then open the APK and install.

> **Android 7.0 (API 24)+.** Both builds are the same app: the 32-bit one exists
> so an older device can install it at all. Khatwa keeps itself current — it
> checks for a newer APK (the right one for your phone's architecture) and, on
> the 64-bit build, for signed OTA hotfixes — and never installs anything without
> your tap.

---

## How to Build

> The `android/` platform folder is **generated, not committed**. See
> [`docs/SETUP.md`](docs/SETUP.md) for the `.env` values and
> `google-services.json` a build needs.

```bash
# 1. Clone
git clone https://github.com/7sn-17/khatwa.git
cd khatwa

# 2. Dependencies + code generation
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 3. Build signed release APKs (one per architecture)
flutter build apk --release --split-per-abi --target-platform android-arm64
flutter build apk --release --split-per-abi --target-platform android-arm
```

Run it in development with `flutter run`, and reproduce CI locally with:

```bash
dart format lib test
flutter analyze
flutter test
node --test supabase/functions/send-notifications/render_test.mjs   # Edge Function text
```

---

## Documentation

| Document | Contents |
| --- | --- |
| [`PRD.md`](PRD.md) | Product requirements — the authority for behaviour |
| [`tasks.md`](tasks.md) | The build sequence and phase status |
| [`AGENT_PROMPT.md`](AGENT_PROMPT.md) | **The standing brief for a new agent**: what to read, in what order, and the rules |
| [`AGENTS.md`](AGENTS.md) | Repository, architecture and design-system rules |
| [`docs/SETUP.md`](docs/SETUP.md) | Cloud projects, Google sign-in, Firebase/FCM, signing |
| [`docs/RELEASING.md`](docs/RELEASING.md) | The automated signed-APK release pipeline |
| [`docs/OTA.md`](docs/OTA.md) | Over-the-air patches: baselines, runbook, signing |
| [`docs/mushaf-reader.md`](docs/mushaf-reader.md) | The text mushaf: the pack, the fonts, selection, tafsir, search |
| [`supabase/README.md`](supabase/README.md) | Database schema, RPCs and scheduled jobs |

---

## Contributing & Support

Contributions, bug reports and feature ideas are welcome.

- **Read first:** [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`AGENTS.md`](AGENTS.md).
- **Bugs & ideas:** open an [issue](https://github.com/7sn-17/khatwa/issues) — or
  send it from the app itself through **«رأيك مسموع»**.
- **Security:** report privately, never in a public issue — see [`SECURITY.md`](SECURITY.md).
- **Workflow:** branch from `main`, keep the `ui → logic → data` layering, and
  open a PR.

---

## License

**Proprietary — © 2026 Hasan ([@7sn-17](https://github.com/7sn-17)). All rights reserved.**

Khatwa is a free, non-commercial app. The source is published for transparency
and distribution; **no rights to reuse, modify or redistribute are granted**
without written permission.

---

<div align="center">

<a href="https://github.com/7sn-17"><img alt="GitHub profile" src="https://img.shields.io/badge/GitHub-@7sn--17-181717?style=flat-square&logo=github&logoColor=white"></a>
<a href="https://github.com/7sn-17/khatwa/issues"><img alt="Open an issue" src="https://img.shields.io/badge/Issues-open%20one-0E5A4F?style=flat-square&logo=github&logoColor=white"></a>

<br/><br/>

Made with ❤️ for the Quran community.

<sub>﴿ وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا ﴾</sub>

</div>
