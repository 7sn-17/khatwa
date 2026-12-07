# AGENTS.md

## What this repo is
Planning-only repository for the **Group Quran Wird** app (daily group Quran reading with personal + group streaks).

There is **no source code yet** — Phase 0 (Flutter/Supabase setup) has not started. Do not look for a Flutter project, manifests, lockfiles, CI, or test scripts; they do not exist. Do not invent a project structure.

Intended stack (from the docs, not yet implemented): Flutter, **Android only**, Supabase backend, free tier only. Arabic-first with i18n structure from day one.

## Sources of truth
- `PRD.md` — full product and back-end requirements (translated from Arabic). Authority for behavior.
- `tasks.md` — phased task checklist derived from the PRD. Authority for sequence. Mark work done as `[x]`; leave untouched items `[ ]`.

Keep the two in sync: a requirement change means editing `PRD.md` and the matching `tasks.md` tasks.

High-value PRD sections (read these instead of the whole file):
- §8 streak logic · §10.4 daily points formula · §14 data model · §15 back-end logic · §16 **binding edge cases** · §18 acceptance criteria · Appendix A **mushaf/QCF rendering spec**.

## Hard constraints (easy to violate)
- **Free tier only, by design.** No paid service, no ads, no monetization. Cache aggressively, no polling, batch jobs, no `SELECT *`, paginate long lists.
- **Cloudflare is never used** — no domain, no infrastructure for it.
- **Supabase is the only source of truth** (Postgres, Google Auth, Realtime, Edge Functions, `pg_cron`). **Firebase = FCM/Analytics/Crashlytics only** — never Firestore, never Firebase Auth.
- **Mushaf is 100% local** in the app (604 pages, `QCF_P001`–`QCF_P604`). The server never sends mushaf data. Never render mushaf pages with a system font.
- **Syria time (`Asia/Damascus`) from the server is the only time authority.** Never trust the device clock. Exactly **two** scheduled jobs per day: 06:00 (distribute wird) and 00:00 (streaks/points) — no per-group or per-user jobs.
- The user's `personal_page_pointer` is independent of the group's `current_group_page`. No number from the phone (pages, time) is trusted; the server recalculates.
- Login is **Google only**. The app is **Arabic only** now, but build the i18n layer from the start.

## Logic that is load-bearing (do not "simplify" away)
- Personal streak breaks on any missed day. Group streak **freezes** (does not break) when exactly one member misses; it **breaks** only on 2+ misses, or the same person missing two consecutive days.
- **Bidding is future reading, not days off.** Extra pages advance the personal pointer; the user must still read every day until the group catches up.
- Daily points = `pages_read × 10` + speed points (1st 40 / 2nd 30 / 3rd 20 / others 10) + 20 if finished before 12:00. Ranking uses period points (daily/weekly/monthly), never the lifetime total.
- Each completion carries an `idempotency_key` (prevents double-count on double press / reconnect). Offline completions sync with their real client time, but server midnight still decides the day.
- On admin leaving without a successor, the **oldest member becomes admin** automatically.

## Scope boundaries
- The PRD is **back end only**. Screen/UX design is a separate later phase owned by the product owner — do not add UI/design specs.
- **Not in MVP / not Phase 0–1:** bidding, points, freeze, public groups, reporting/banning, advanced admin features, ImageKit, khatmah certificate/certificate details. Build them in their own phases (tasks.md Phases 4–6).
- Out of scope entirely: iOS/Apple login, website/domain, monetization, audio/tafsir/translation in v1.
