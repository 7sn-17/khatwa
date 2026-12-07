# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

## Users

Arabic-speaking Muslims who read Qur'an together in a small, trusted circle —
family, friends, or a study group (2–10 members). They read on a phone, often in
the evening or between daily tasks, and care about not letting the group down.
Two secondary roles: a **group admin** who starts a group and sets the daily
pages, and an **app admin** (the product owner). _(Inferred from PRD §2; confirm
if there is a primary persona beyond "the group member".)_

## Product Purpose

Khatwa («خطوة», "step") gives a group a shared, sequential daily Qur'an wird
(a fixed number of pages a day, starting at page 1) and turns showing up into a
habit. Each member marks their wird done; the app keeps a personal streak and a
group streak so momentum is shared. Success is a group that keeps reading day
after day without the app getting in the way.

## Positioning

The streak model is the differentiator: the **personal** streak breaks on any
missed day, but the **group** streak *freezes* on exactly one person's miss and
only *breaks* on two-or-more misses or the same person missing twice in a row —
reading is the point, the streak is not a collective punishment (PRD §8). The
wird is future reading (bidding advances your own pointer; it never buys a day
off), and **server time in `Asia/Damascus` is the only clock**, so changing the
phone clock cannot cheat it (PRD §7.3, §10.2).

## Operating Context

- A **6:00 AM** Syrian-time job hands out the day's wird; a **midnight** job
  settles the streaks and the group page pointer (points join it in Phase 4).
  Exactly two jobs a day.
- The **mushaf is 100% local** in the app (604 QCF pages); the server never
  sends Qur'an pages.
- Reading happens offline as often as online; a finish is kept locally and
  synced later with its real time.
- One person in a group is the admin; membership is by a 6-digit code.

## Capabilities and Constraints

- **Supabase is the only source of truth** (Postgres, Google Auth, Realtime,
  Edge Functions, `pg_cron`). **Firebase is FCM/Analytics/Crashlytics only** —
  never Firestore, never Firebase Auth. **Cloudflare is never used.**
- **Android only**; **Arabic first** (structure ready for English). A signed
  APK released via GitHub Releases, with an in-app updater.
- **Firebase Cloud Messaging** is wired for release builds (Analytics and
  Crashlytics too); the four real notifications land in Phase 1.5.
- **Free tier only, by design:** cache aggressively, no polling, batch jobs,
  no `SELECT *`, paginate, precompute leaderboards.
- Auth is **Google only** (native, no browser hop).
- Out of scope entirely: iOS/Apple login, a website/domain, monetization, and
  audio/tafsir/translation in v1.
- Advanced features (bidding, points, freeze, public groups, reporting/banning,
  ImageKit, khatmah certificate) are **later phases**, not the first version.

## Brand Commitments

- Name **«خطوة» / Khatwa**; Android package `com.hasan.khatwa`.
- **Arabic-first**, RTL, no hardcoded strings (all copy lives in `l10n`).
- The product owner owns final visual design; the current screens are
  deliberately replaceable temporary interfaces (Phase 2) and the real design
  lands in Phase 7 without touching the backend.
- **Binding visual constraint (owner's choice):** a *calm, warm, mushaf-like*
  reading world — the app should feel quiet and dignified, never gamified or
  loud. _(Recorded as given; expanded into a visual world under design work.)_

## Evidence on Hand

- `PRD.md` — the authority for product behaviour (back end).
- `tasks.md` — the authority for phase order.
- `AGENTS.md` — repo, cloud, and architecture constraints.
- No testimonials, benchmarks, customers, pricing, or press exist. Future work
  must not fabricate them.

## Product Principles

1. **Reading first, streak second.** Never let gamification make users read for
   the streak instead of the Qur'an.
2. **The server is the judge.** Trust only server time and server-recomputed
   numbers; never the device clock or user-supplied counts.
3. **Kind to the group.** One person's miss softens the group, it does not
   punish it.
4. **Quiet and dependable.** Works offline, no polling, no nagging; the app
   disappears into the daily habit.
5. **Free-tier discipline.** Every query, notification, and job must justify
   itself against the free plan.

## Accessibility & Inclusion

- Arabic RTL layout and Arabic numerals as appropriate; readable type at the
  system font scale (respect the Android font-size setting).
- Usable on modest, low-end Android devices and weak connections.
- Text contrast and touch targets must meet Android/Material minimums.
