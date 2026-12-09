# tasks.md — Tasks for the Group Quran Wird App

> **Important note:**
> This file is built on `PRD.md`, and it is for the **Back End first**, then very simple temporary interfaces.
> The final design of interfaces and screens **is not here**. The product owner will create the design himself later, and then it will be implemented. Therefore all interfaces in these phases are very simple and ordinary, and built in a way that makes changing the design and screens and adding other buttons easy at any time, without changing the Back End.
>
> **Launch is not the last phase.** Launch is in the middle. After launch come advanced updates and features over time. Building the app with all features complete and integrated in one go will take a very long time, so we start step by step.
>
> **Advanced phases are not in the first version.** Bidding, points, freeze, public groups, reporting and banning, advanced admin features, ImageKit, and the khatmah certificate are all future updates after launch, not in the first version.
>
> **How to read this file:**
> - Each phase has a bold title, and tasks under it.
> - After the tasks of each phase (and each sub-phase) there is an **Exit Criteria** — what must be fully met before moving to the next phase, and finishing this phase.
> - `[ ]` means a task not done yet. When done it becomes `[x]`.

---

## **Phase 0: Setup and Preparation**

### Tasks
- [x] Clone the starter project `flutter-quran-app` (https://github.com/Epic-Apps-Hub/flutter-quran-app) as the starting point, and study the end project `quran-app` (https://github.com/Epic-Apps-Hub/quran-app) and Skoon (https://github.com/Epic-Apps-Hub/Skoon-Flutter-Islamic-App). The full QCF technical foundation, what to reuse, what to fix, and what to improve is in Appendix A of `PRD.md` — do not rely on watching the tutorial video, the knowledge is written there. *(Done: the written study is Appendix A of `PRD.md`; the mushaf reader itself is Phase 2.)*
- [x] Create a new Flutter project (package `com.hasan.khatwa`, app name «خطوة»), with Android support only at first.
- [x] Connect the project to GitHub (https://github.com/7sn-17/khatwa), trunk-based on `main` (a short-lived `dev` branch was later removed). Public per product owner's decision.
- [x] Create a new Supabase project (free plan, `khatwa`, eu-central-1), and enable Postgres, Auth, Realtime, Edge Functions, and `pg_cron` (+`pg_net`).
- [x] Create a new Firebase project (free plan, `khatwa-quran`), and enable FCM, Analytics, and Crashlytics only. No Firestore, no Firebase Auth.
- [ ] Set up Google Login in Supabase Auth and in Google Cloud Console, and test login with a test account.
- [x] Set up GitHub Actions for automatic testing before every merge into `main` (`.github/workflows/ci.yml`: format → analyze → test).
- [x] Create an environment configuration file (`.env` from `.env.example`), without putting any secret keys in the code or in GitHub.
- [x] Set up the folder structure: full separation between the data layer (Supabase), the logic layer, and the interface layer, so changing interfaces later is easy without touching the Back End.
- [x] Set up the i18n system from the start (Arabic only now, and the structure ready for English later).

### Exit Criteria for Phase 0
- The project runs on Android, and connects to Supabase and Firebase without errors.
- Google login works with a test account, and returns the name and picture.
- There is no secret key in the code or in GitHub.
- The layer separation is clear, and a whole screen can be changed without changing any Back End code.

> **Phase 0 status (2026-12-08):** Done: cloud projects (Supabase + Firebase), GitHub repo, CI, `.env` config, folder structure, i18n, and the starter-project study (its written output is Appendix A of `PRD.md`). The Android deep-link, permission and Firebase-plugin edits are automated by `tool/patch_android_release.py`, so `android/` is generated (not committed). **Remaining manual steps** (need console/device access — see `docs/SETUP.md`): run `./tool/bootstrap.sh` on a machine with the Flutter SDK, configure Google sign-in in Google Cloud + Supabase and confirm the <10s login on a device, and flag the owner's profile `is_app_admin` so the free-plan alerts reach them.

---

## **Phase 1: Core Back End — MVP**

This is the most important phase. Everything here must be very strong and without any failure, before any interface or launch.
Because Phase 1 has many tasks, it is split into sub-phases: 1.1, 1.2, 1.3, 1.4, and 1.5. Each sub-phase has its own tasks and its own exit criteria.

### **Phase 1.1: Database, Auth, and Profiles**

#### Tasks
- [x] Create the core database tables only: `profiles`, `groups`, `group_members`, `daily_assignments`, `completions`, `streaks`, `daily_stats`.
- [x] Create RLS policies for each table: each user sees only their groups, and cannot write about others.
- [x] Implement Google login only, and save the profile: name is editable and saved, picture is the Google URL only (text, without file upload).
- [x] Implement account deletion: delete personal data, remove membership, and transfer admin before deletion if the user is an admin.
- [x] Set up the i18n structure and the folder separation from Phase 0, and confirm that no interface code calls Supabase directly.

#### Exit Criteria for Phase 1.1
- A new user logs in with Google in less than 10 seconds, and their name and picture appear correctly.
- The profile name can be edited, and the new name remains after logout and login.
- RLS blocks a user from reading or editing a group they are not in.
- Account deletion works, and admin is transferred before deletion.

> **Phase 1.1 status (2026-12-07):** Applied to Supabase
> (`nauuumdjpdqnqgcdtwkb`) and verified with SQL-level tests:
> the 7 core tables + RLS (a non-member sees 0 groups, cannot read or edit
> another group, cannot edit another profile, can edit their own), the
> `on_auth_user_created` trigger (Google name/picture saved), and account
> deletion (`delete_my_account` RPC + `delete-account` Edge Function, with admin
> handed to the oldest member, or the group ended when nobody is left).
> The app profile layer (repository → controller → UI, with tests) is done and
> the UI calls only the logic layer. Remaining manual step: configure Google
> sign-in in Google Cloud + Supabase (Phase 0) and confirm the <10s login on a
> device.

### **Phase 1.2: Groups and Invite Code**

#### Tasks
- [x] Implement creating a private group: name, daily number of pages (free number + quick options 1, 2, 5, 10, half a Juz, a Juz), start always from page 1.
- [x] Implement group limits: minimum 2, maximum 10, creation limit 3 groups as admin and 5 groups as a member.
- [x] Implement the 6-digit invite code, immediate joining without approval, and code regeneration.
- [x] Implement joining in the middle of a khatmah: start from the current day's wird, without asking them to read what has passed.
- [x] Implement admin transfer: the admin chooses a successor, and if they leave without choosing, the oldest member becomes admin automatically.
- [x] Implement a member leaving: the streak stays as it is, and does not break because of their leaving.
- [x] Implement ending a group by the admin: no temporary pause, pausing means ending.

#### Exit Criteria for Phase 1.2
- Creating a group of 2 to 10 members works, and the 6-digit code works.
- Anyone with the code joins immediately, without waiting for approval.
- Regenerating the code works, and the old code stops working immediately.
- A person joining in the middle starts from today's wird, and their personal streak starts from the day they joined.
- If the admin leaves without choosing a successor, the oldest member becomes admin automatically.
- If a member leaves, the group streak is not affected by their leaving.

> **Phase 1.2 status (2026-12-07):** The group RPCs are applied to Supabase
> (`phase_1_2_groups`) and verified with SQL-level tests as real users:
> create with the 3-groups-as-admin limit, join by 6-digit code (immediate,
> idempotent, format-checked), the 10-member cap, the 5-groups-as-member limit,
> mid-khatmah join (pointer = the group's current page, today's assignment
> created at `current_group_page + 1`), code regeneration with the old code
> dying at once, admin transfer, admin-leave-without-successor → the oldest
> member, member-leave clearing the membership and streak row, ending a group
> (finished, cannot be joined), and RLS isolation. The app layer (repository →
> `MyGroups` controller → groups list, create/join dialogs, group screen with
> invite code/members/leave/transfer/end) is implemented with tests. Note: the
> "minimum 2" is a product guideline, not enforced at creation (the creator
> starts alone; the cap of 10 is enforced on join).
>
> **Runtime hotfix (2026-12-07, 0.1.1+2):** The first signed APK hung forever on
> the native splash. Cause: `main()` awaited `Firebase.initializeApp` /
> `FirebaseAnalytics` / `FirebaseMessaging` with no error handling, and the
> release `android/` project (generated by `flutter create` in CI) had neither
> `google-services.json` nor the Google Services Gradle plugin, so those calls
> threw and `runApp` never ran. The release manifest also lacked the `INTERNET`
> permission (the Flutter template declares it only for debug/profile). Fixed in
> `lib/core/bootstrap/` (per-step timeouts, an on-screen copyable error screen,
> Retry/Continue, Firebase/FCM non-critical) and in
> `tool/patch_android_release.py` (INTERNET + POST_NOTIFICATIONS, guarded
> google-services plugin). The workflow now sanitizes `.env`, validates its
> keys, and writes `google-services.json` from a new `GOOGLE_SERVICES_JSON`
> secret when present.

### **Phase 1.3: Daily Wird and Completion**

#### Tasks
- [x] Implement the daily wird distribution: one scheduled job at 6:00 AM Syria time (`Asia/Damascus`), creating the wird for all groups in one batch.
- [x] Implement the daily assignment per user: `start_page` = `personal_page_pointer + 1`, and `end_page` = `start_page + pages_per_day - 1`.
- [x] Implement the "I finished my wird" button: one press, with `idempotency_key` to prevent duplication, and server time is the judge, not phone time.
- [x] Implement undoing a finish: possible before 12:00 AM on the same day only, and not possible after midnight.
- [x] Implement changing the number of pages in the middle of a khatmah: the admin can change it, but it applies from the next day only.
- [x] Implement offline work: the finish is saved locally and syncs later with the real finish time, and is not counted twice.

#### Exit Criteria for Phase 1.3
- Today's wird arrives at 6:00 AM Syria time, and the pages are correct and sequential from page 1.
- The "I finished my wird" button works with one press, and is not counted twice when pressed twice.
- Undo works before midnight, and does not work after it.
- Changing the number of pages does not affect today's wird, and applies from tomorrow.
- When the internet disconnects, the finish is not lost and is not duplicated.

> **Phase 1.3 status (2026-12-07):** Migration `20261207195457_phase_1_3_daily_wird`
> is applied and verified with SQL-level tests as real users: batch distribution
> (`start = pointer + 1`, `end = start + pages - 1`, capped at 604, idempotent
> per day), `my_today_assignment`, idempotent `complete_wird` (double press
> counts once; a mismatched day is rejected), same-day-only `undo_wird`, the
> completion triggers (assignment marked done, personal pointer advanced, both
> reversed on undo), `update_group_pages` (admin only, today untouched), and
> `create_group` now seeds the founder's first wird. `distribute_daily_wird` is
> scheduled with **pg_cron** as `khatwa_distribute_daily_wird` at `0 3 * * *` UTC
> (06:00 `Asia/Damascus`). Writes to `completions` go through the RPCs only.
> The app adds `DailyAssignment`, `WirdRepository`, a `TodayWird` controller, an
> offline queue (`PendingWirdStore`, idempotency-keyed), a real wird screen
> (pages + finish + undo, offline-aware), the admin "change pages" dialog, and
> controller tests (6). Known 1.3 boundary: `current_group_page` is not advanced
> yet (the 00:00 job in 1.4 does that), so the groups-home rail and mid-khatmah
> joins still start from page 1 until Phase 1.4.

### **Phase 1.4: Streaks and the Midnight Job**

#### Tasks
- [x] Implement the personal streak: +1 every day they finish, and breaks and returns to zero immediately if they do not read for one day.
- [x] Implement the group streak with the new logic: freezes if only one person did not read, and breaks if two or more did not read on the same day, or the same person did not read for two consecutive days.
- [x] Implement the job at 12:00 AM Syria time: calculates streaks for all groups in one batch, updates the group page pointer, and there is no grace period after midnight.
- [x] Implement what members see: who finished and who did not, by name and picture, and the number of days of the personal and group streak, and when the group streak froze.
- [x] Implement the scheduled job failure handling: if a job fails once, the next run checks what it missed and completes it, and a whole day is not lost.

#### Exit Criteria for Phase 1.4
- The personal streak breaks on one absence.
- The group streak freezes on one person's absence, and breaks on two people's absence, or the same person absent for two days.
- The midnight job works for all groups in one batch, and the group page advances correctly.
- If a scheduled job fails once, the next run completes what was missed.

> **Phase 1.4 status (2026-12-08):** Migration `20261207205436_phase_1_4_streaks`
> is applied and verified with SQL-level tests as real users. `group_day_results`
> + a `job_state` watermark make the midnight job idempotent and self-catching-up
> (a 3-day gap was backfilled in one run). Verified: all-completed → succeeded;
> one first-time miss → freeze (streak held); the same member missing twice in a
> row → break; two members missing the same day → break; a lone member's miss →
> break; a leftover `pending` past day → `missed`; the group pointer advanced by
> `pages_per_day` per finalized day; the group streak recomputed correctly after
> a late offline finish that flipped a finalized day back to succeeded; a finish
> on the wrong day still rejected; `group_day_view` and the `daily_stats` row;
> and RLS (a member reads, a non-member sees nothing, `job_state` is private).
> The real pg_cron run at 21:00 UTC (00:00 Damascus) succeeded and marked the
> seeded day broken as expected. App: `GroupMemberDay` + `DayStatus` (a `core`
> enum, so screens stay off the data layer), `groupDayProvider`, a group screen
> that shows the group streak, the last freeze day, and each member's personal
> streak and today's status, plus pull-to-refresh; the wird controller refreshes
> the day view on finish/undo. Points, the winner, and the purchasable freeze
> stay in Phase 4 (PRD §10–§11, §15.1): the midnight job deliberately does not
> compute them yet.

> **Firebase/FCM enablement (2026-12-08, 0.3.1+5):** The `GOOGLE_SERVICES_JSON`
> secret is set, so the release now writes `google-services.json`, cross-checks it
> against `.env` (project id / Android app id / API key) and fails loudly when it
> is missing or mismatched; `tool/patch_android_release.py` applies the Google
> Services Gradle plugin (now required for a release) and adds the
> `firebase_messaging_installation_id_enabled` meta-data to the release manifest.
> Analytics and Crashlytics initialize through `FirebaseBootstrap`. Notification
> delivery itself (token handling, the permission prompt, the four messages) is
> still Phase 1.5.

> **Notification test harness (2026-12-08, 0.3.2+6):** The app asks for the
> notification permission at startup (fire-and-forget, so it never blocks the
> splash), the profile screen shows the FCM registration id (a Firebase
> Installation ID, `register()` + `onRegistered`) with a copy button and a
> re-request button, and a message that arrives while the app is open shows as a
> snackbar. This exists only to test delivery from the Firebase console; the
> four real notifications are Phase 1.5.

### **Phase 1.5: Notifications, Realtime, Offline, Free Tier, and Backup**

#### Tasks
- [x] Implement basic FCM notifications: today's wird at 6 AM, afternoon reminder if not finished, last warning at 10 PM, notification "a friend finished their wird".
- [x] Implement basic Realtime: one channel per group, and an event only on finishing, without polling, and without a repeated question to the server.
- [x] Implement local cache: today's wird and member status are saved locally, and update only on a Realtime event or when the app is opened.
- [x] Implement daily usage monitoring for the free plan, with an alert at 70% and 90%.
- [x] Implement the weekly manual backup (`pg_dump`), keep the last 4 copies, and test restoring one successfully.
- [x] Test all scenarios in Section 16 of `PRD.md` for Phase 1: weak internet, double press, clock change, failed scheduled job.

#### Exit Criteria for Phase 1.5
- Notifications arrive at their times, and do not arrive after midnight.
- Who finished appears to other members within 3 seconds on a good connection.
- There is no polling, and no server call without need.
- Free plan usage after a week of trial use is less than 30% of any limit.
- The backup has been tested by restoring it successfully at least once.
- All Phase 1 scenarios pass without any known failure.

> **Phase 1.5 status (2026-12-08):** Backend applied to Supabase: migrations
> `phase_1_5_notifications` + `phase_1_5_function_privileges`, the
> `send-notifications` Edge Function (FCM HTTP v1), and the
> `khatwa_notify_dispatch` pg_cron job (every 15 minutes). Verified with
> SQL-level tests as real users (33 checks): the queue writers and their
> `dedupe_key`, the 06:00 wird / 16:00 reminder / 22:00 warning dispatcher and
> its catch-up, the "a friend finished" fan-out, the stale/after-midnight prune,
> `register_device` / `unregister_device`, the 70%/90% usage alerts and the
> automatic 90% pause, and the access rules (`tests/phase_1_5_notifications.sql`).
> Realtime is on `daily_assignments` with `replica identity full` (one channel per
> group). A restore smoke test (`tests/phase_1_5_backup_roundtrip.sql`) passed:
> every core table's rows reloaded into a scratch schema with nothing lost.
>
> App: the device registers its Firebase Installation id on sign-in and forgets
> it on sign-out (`DeviceRegistration` + `DeviceRegistrar`, `ui/widgets/`); the
> group screen subscribes to one Realtime channel per group, patches the member
> status at once, and coalesces a single refresh for the streaks; today's wird
> and the day view are cached locally (`GroupDayStore`) and read on open, offline
> included; a foreground message shows as a snackbar and a tapped notification
> opens that group's wird (`PushNotifications`). The Phase 1.4 profile token card
> is replaced by a real "notifications ready" card.
>
> Remaining manual step (cannot run from this Termux checkout — no `pg_dump`
> client and no database password): run `tool/backup_db.sh` and
> `tool/restore_check.sh` once on a machine with the PostgreSQL client tools to
> perform and verify the off-site `pg_dump`/restore (PRD §18.13). The scripts and
> the data round-trip are already tested (`tests/phase_1_5_backup_roundtrip.sql`).
>
> **Sender tightening (2026-12-08):** the `send-notifications` Edge Function now
> holds one drain at a time and a poke that arrives while another drain holds the
> slot **waits** for it (a few seconds) instead of being dropped, so a burst of
> completions no longer leaves a "a friend finished" row for the 15-minute
> dispatcher. Verified live against the deployed function.
>
> **Notification permission (2026-12-08):** `PushService` coalesces the
> permission request and the FID registration (a call made while one is in
> flight returns the same future) and skips the dialog when the permission is
> already granted, so startup and the profile card can never race the plugin
> ("a request for permissions is already running"). The redundant
> `NotificationService` startup step was removed; the request is now a single
> fire-and-forget call in `FirebaseBootstrap`.

### **Phase 1.6: Group Lifecycle and Storage Cleanup**

#### Tasks
- [x] Implement deleting a group for good (admin only): the row and everything it owns (members, assignments, completions, streaks, day results, queued notifications) are removed, so a dead group stops consuming free-plan storage.
- [x] Implement leaving as the last member: the group is deleted instead of left behind as a `deleted` husk.
- [x] Implement account deletion that leaves no husk: the groups the user admins and is the last member of are deleted, the rest are handed to the oldest remaining member, and every other membership is freed by the cascade.
- [x] Expose **Delete group** (admin) in the group screen, and keep `MyGroups` alive so leaving/ending from the group screen can no longer race the notifier's own disposal.

#### Exit Criteria for Phase 1.6
- Deleting a group removes every row it owns, and an ended group remains only as history.
- A last member leaving, or an account being deleted, leaves no orphan group behind.

> **Phase 1.6 status (2026-12-08):** leaving/ending a group showed a client error
> even though the server call succeeded (`end_group`/`leave_group` return 204):
> `MyGroups` was autoDispose and is called from the group screen, which does not
> watch it, so the notifier was disposed mid-`await` and the next `ref` use
> threw. `MyGroups` is now `keepAlive`. A new `delete_group` (admin only) hard
> deletes the row and everything it owns, and leaving as the last member now
> deletes the group instead of leaving a `deleted` husk, so dead groups stop
> consuming free-plan storage (PRD §6.5). The group screen gained a **Delete
> group** action and a graceful "no longer available" state.
>
> Account deletion follows the same rule: `delete_my_account` now deletes the
> groups the user admins and is the last member of, and transfers the rest, so
> deleting an account leaves no husk (PRD §5.3, §6.5). Signing out unregisters the
> device and clears the local cache (PRD §12.5, §15.4).
>
> **Known temporary-UI gap (Phase 2):** the groups list shows only `active`
> groups, so after an admin **ends** a group it leaves the list and cannot be
> reached to **delete** it from the app. The backend supports deleting a
> `finished` group (`delete_group` has no status restriction); the simple
> interface to reach it is a Phase 2 item.

### **Phase 1.7: Robustness and Hardening**

#### Tasks
- [x] Make the 06:00 distribution self-catching-up: a recorded watermark plus the 15-minute dispatcher re-runs it when the day was missed, so a failed job no longer loses the whole day (PRD §16.16).
- [x] Advance the group pointer only on a day that actually had participants, so an empty day cannot skip pages (PRD §7.1).
- [x] Count only `active` groups against the admin (3) and member (5) limits, so ending groups cannot lock a user out (PRD §6.1).
- [x] Apply the 90% pause after the notification enqueue, so a paused reminder can never slip out (PRD §3.2.9).
- [x] Pin `search_path` on the internal functions, add the flagged covering indexes, and treat `groups.admin_id` as nullable in the `Group` model.

#### Exit Criteria for Phase 1.7
- A failed 06:00 job is caught up later the same day, and a day with no readers does not move the group pointer.
- Adding or ending groups never traps a user against the limits.

> **Phase 1.7 status (2026-12-08):** Migration
> `*_phase_1_7_robustness.sql` is applied and passes `tests/phase_1_7_robustness.sql`
> (20 checks, all green). It hardens the backend before Phase 2: the 06:00
> distribution records a watermark and the 15-minute dispatcher re-runs it when a
> day was missed, so a failed 06:00 job no longer loses the whole day (PRD §16.16);
> the midnight job advances the group pointer only on a day that had participants,
> so an empty day no longer skips pages (PRD §7.1); the admin/member limits count
> only `active` groups, so ending groups cannot lock a user out (PRD §6.1); the 90%
> pause is applied after queueing, so a paused reminder can never slip out
> (PRD §3.2.9); `generate_invite_code`/`set_updated_at` pin `search_path` and the
> flagged foreign keys get covering indexes; and the client write surface is
> column-scoped — `profiles` only `display_name`/`avatar_url`, and the internal
> tables lose their dead write grants (PRD §15.5). The `Group` model now treats
> `admin_id` as nullable (the FK is `on delete set null`), so a profile removed
> without a hand-over cannot crash decoding.

### **Phase 1.8: Client Trust Surface**

#### Tasks
- [x] Reset the table grants to the exact client surface: `anon` gets nothing, and `authenticated` gets `SELECT` on the readable tables plus the two column-scoped writes on `profiles` — no `INSERT`/`UPDATE`/`DELETE`/`TRUNCATE` on the group tables.
- [x] Make future `public` tables private by default, and drop the four policies the write revokes made dead.
- [x] Verify it with `supabase/tests/phase_1_8_trust_surface.sql`: the grants, the default privileges, the dropped policies, and a real member/non-member RLS check run as `authenticated`.

#### Exit Criteria for Phase 1.8
- The only client write paths are the RPC API plus the two editable `profiles` columns; every group write goes through a `SECURITY DEFINER` function.
- A non-member can read neither a group nor its day view, and no client role can `TRUNCATE` a `public` table.

> **Phase 1.8 status (2026-12-08):** Migration
> `20261208120000_phase_1_8_trust_surface.sql` is applied. Supabase's default
> privileges had granted `ALL` on every new `public` table to `anon` and
> `authenticated` — including `TRUNCATE` (which ignores RLS) and direct
> `INSERT`/`DELETE` on `groups`/`group_members` — and the Phase 1.7 revokes left
> those in place. The client surface is now exactly: `SELECT` on `profiles`,
> `groups`, `group_members`, `daily_assignments`, `completions`, `streaks`,
> `group_day_results` and `notifications_log`, plus `INSERT`/`UPDATE` of only
> `display_name`/`avatar_url` on `profiles`; everything else is RPC-only, `anon`
> holds no table privilege, future `public` tables start private, and the four
> dead policies are dropped. Verified: `phase_1_8_trust_surface.sql` (13 checks),
> the existing `phase_1_5_notifications.sql` (36) and `phase_1_7_robustness.sql`
> (20) suites all pass, and the client RPC surface (create/join/complete/undo/
> day view/device registration) was re-driven as the `authenticated` role.

### **Phase 1.9: Brand Assets**

#### Tasks
- [x] Generate the launcher icon (square + round + adaptive foreground) from `assets/icon/app_icon.png` exactly as drawn — only scaled, never cropped or redrawn.
- [x] Draw a white status-bar notification icon from the mark and set it as FCM's `default_notification_icon` (plus `default_notification_color`).
- [x] No splash screen: the launch window is the app's own background (a transparent Android 12 icon, a plain progress indicator while startup runs). A designed splash is deferred to the design phase (Phase 7).
- [x] Run the brand-asset generator in `tool/bootstrap.sh` and in the release job before `flutter build`.

#### Exit Criteria for Phase 1.9
- A cold start goes from the app background straight to the app, with no separate splash screen and no cropped or redrawn logo anywhere.
- The launcher icon is the provided artwork, and notifications show the white mark in the status bar.

> **Splash removed (2026-12-08, 0.4.5+13):** the animated «خطوة» intro was
> removed at the product owner's request; startup now shows a plain progress
> indicator and opens the app. The designed splash is deferred to Phase 7.

### Exit Criteria for Phase 1 (All Sub-Phases Together)
- All exit criteria of 1.1–1.9 are met.
- A full day cycle works end to end: wird at 6 AM, finish during the day, streak calculation at midnight, without any manual intervention.
- The only client write surface is the RPC API plus the two editable `profiles` columns.

> **Phase 1 remaining manual verification (needs a device or the PostgreSQL
> client tools; tracked, not skipped):** the on-device day cycle and the <3s
> realtime finish, the four notifications actually arriving at 06:00 / afternoon
> / 22:00 (and never after midnight), the <10s Google login, the free-plan usage
> after a week, and one real `pg_dump`/restore with `tool/backup_db.sh` +
> `tool/restore_check.sh`. Everything that can be checked without a device — the
> schema, RLS, the jobs, the limits, the notification queue and the trust
> surface — is covered by the committed SQL suites in `supabase/tests/`.

---

## **Phase 2: Very Simple Temporary Interfaces — Replaceable**

This phase is not design. It is very simple and ordinary interfaces, whose only goal is to test the Back End, and to make the app work.

### Tasks
- [x] Implement the mushaf page rendering from Appendix A of `PRD.md`: 604 QCF fonts `QCF_P001`–`QCF_P604`, `PageView` reversed RTL with 605 items (cover + 604), `getPageData` / `getVerseQCF`, surah header and Basmala with the page 1 and 187 exceptions, first-glyph hair-space fix, and responsive font size with `flutter_screenutil` tested on at least 3 Android screen sizes. Do not use a system font for mushaf pages. *(Done: the data is vendored in `third_party/quran_data`, the 604 TTF fonts are fetched by `tool/fetch_mushaf_assets.sh`, and the reader is `lib/ui/screens/mushaf/`. The system-font rule is enforced by loading the exact `QCF_P{page}` font per page; the 3-screen-size check is the manual item below.)*
- [x] Simple login screen: Google button only, without any decoration. *(Done in Phase 1.1.)*
- [x] Groups screen: simple list, create group button, code input field to join. *(Done in Phase 1.2.)*
- [x] Today's wird screen: display the required pages today (numbers only), "I finished my wird" button, and undo button. *(Done in Phase 1.3, with a "read the wird" button opening the mushaf at the first page.)*
- [x] Group screen: simple members list, who finished and who did not, and the number of days of the personal and group streak. *(Done in Phase 1.4.)*
- [x] Profile screen: editable name, picture from Google, and account deletion button. *(Done in Phase 1.1.)*
- [x] Full separation between interface and logic: each screen calls the logic layer only, and does not call Supabase directly. So replacing the design later is done by changing the screens only, without changing any other code.
- [x] Prepare places for future buttons in the code: reserved places for bidding, "Keep it up", and ranking buttons, but hidden now, so screens do not need to be rebuilt when they are added. *(Done: `FeatureFlags` + `FeatureAction`, off by default, revealed per build with `--dart-define`.)*
- [ ] Test each screen on more than one Android screen size, and confirm that it works and does not break, even if it is simple. *(Manual: needs a device; the reader scales from a 392.73 x 800.73 design via `flutter_screenutil`.)*

### Exit Criteria for Phase 2
- All Phase 1 functions can be done from the simple interfaces, without using the database directly.
- Any screen can be deleted and replaced with a new screen, without changing any Back End code or logic layer code.
- The app works on at least 3 different Android screen sizes, without errors.

> **Phase 2 status (2026-12-09, 0.5.3+17):** The simple screens already existed
> from Phase 1 (login, groups, group, wird, profile). This release adds the
> reader: the mushaf is fully local (`third_party/quran_data` + QCF TTF page
> fonts), the `PageView` has 605 items (cover + 604) and reads right-to-left,
> the page font is loaded per page and never replaced by a system font, the
> surah header and Basmala follow the page 1 / page 187 exceptions, the
> first-glyph hair-space fix is applied, and sizes scale with
> `flutter_screenutil` (design 392.73 x 800.73). The "read the wird" button on
> the wird screen opens page `start_page`.
>
> **Dev subset (0.5.2):** for the iterative UI phase the fonts are **not** all
> bundled: `tool/fetch_mushaf_assets.sh` (run by bootstrap and CI before
> `flutter pub get`) fetches only the first 10 pages (~4.6 MB) by default, so the
> APK stays small. Pages past the limit show a "not bundled in the dev build"
> placeholder, never tofu. For a production release set the repository variable
> `FULL_MUSHAF_BUILD=true`; the script then downloads all 604 (~208 MB) and the
> reader works on every page with no app change. The future
> bidding/"Keep it up"/ranking slots are reserved with compile-time flags.
> Remaining: the on-device check on at least 3 screen sizes.
>
> **Surah banner + UI polish (0.5.3):** the surah header is a custom Flutter
> banner (deep-green name, gold rules with a diamond, ayah count and position),
> rendered as a real block between surahs rather than an inline span, so it
> always shows on top of the QCF page. The login and profile screens were
> polished to match the warm mushaf theme (brand hero + tagline, avatar ring,
> soft bordered cards); no behaviour changed.
>
> **Unified updates + OTA (0.6.0):** a second update channel on top of the APK
> updater — signed over-the-air **patches** (`flutter_patcher`) that carry Dart
> and asset changes only, downloaded in the background (resumable, exponential
> backoff, atomic install) and applied on the next launch. Robustness: the native
> engine verifies and installs atomically, and a patch that fails to start is
> turned off and blacklisted so the built-in code runs again. The user never sees
> two prompts: a newer full release always supersedes a patch. A just-applied
> patch shows a themed "ما الجديد" card once per patch (never on a fresh
> install), and a quiet strip reports background progress. CI builds a patchable
> host (with a plain-APK fallback), keeps every baseline on a rolling `patches`
> release, and publishes hotfixes through the `OTA patch` workflow. New tests
> cover selection, the resumable downloader, the announcement rules and the
> controller flow. See `docs/OTA.md`.
>
> **OTA visibility + scheduling fix (0.7.0):** the update flow could fail
> silently and a completed check used to silence the OTA channel for an hour.
> `Profile → التحديثات` now has a **"فحص التحديثات"** button that forces both the
> release and the OTA check (bypassing every cooldown) and an expandable status
> card showing the installed build, catalog URL, last result, engine
> availability, host strategy, accepted/running `seq`, boot status and last
> install. A **cold start always checks** the OTA catalog; only a resume honours
> the short 15-minute cooldown, and a failure never arms it. The cold-start
> sequence is per-step guarded and time-boxed so one failure cannot abort the
> steps behind it.
>
> **Silent mirror fallback + client-lifetime fix (0.8.0):** both catalogs
> (`update.json`, `patch.json`) are now read by one shared, silent waterfall —
> GitHub Releases → jsDelivr → `raw.githubusercontent.com` → Supabase
> `app_catalogs` — with a 10 s per-request cap, exponential backoff, and a 40 s
> ceiling. Only the few-KB catalogs are mirrored; **the APK and `.fptc` binaries
> are never copied** (free-tier egress), and no GitHub API is used, so a check
> costs no quota. A `404` anywhere means "nothing published" (never an error);
> only a full exhaustion surfaces, as one typed failure the UI turns into a
> single honest sentence (`offline` / `timeout` / `server`) — no tier, host or
> HTTP code is ever shown. The shared `http.Client` is now keep-alive and never
> closed by a provider, fixing `Bad state: Client is closed` failures on
> in-flight requests. CI commits the `updates/*.json` mirror copies and upserts
> the Supabase rows on every release and patch.
>
> **Approved design system — batch 1 (0.9.0): theme, Login, Profile.** The
> prototype in `design_reference/` is transcribed into
> `lib/core/theme/design_tokens.dart` (light + dark tokens, radii, spacing,
> motion, type) and `app_theme.dart`, with IBM Plex Sans Arabic bundled and
> Lucide vendored + mapped by codepoint (`tool/generate_lucide_icons.mjs`).
> Login is designed in that language (the prototype has no login screen);
> Profile is rebuilt as the design's settings screen — compact account strip,
> a new day/night switch persisted by `theme_mode_controller`, row groups with
> their value beside them, an in-place update check (spinner while checking,
> "جديد" badge, hidden long-press diagnostics), a designed rename dialog and an
> About dialog with the real contact links. The updates row, the download strip
> and the "ما الجديد" card are restyled to the same tokens with their logic
> untouched. Rows for screens that do not exist yet (statistics, privacy, app
> sharing) are styled but hidden behind `FeatureFlags`. The remaining screens
> (Today, Groups, Group, Ranking, Statistics, Mushaf shell) are later batches.

---

## **Phase 3: First Launch — In the Middle, Not at the End**

Launch here means the app works and is available to users, but it is not complete. Development continues after it.

### Tasks
- [ ] Full testing: test all scenarios in Section 16 of `PRD.md`, including weak internet, double press, clock change, and failed scheduled job.
- [ ] Performance testing on the free plan: simulate 100 users and 20 groups, and confirm that usage is less than 30%.
- [ ] Fix all failures found in testing, and re-test until no known failure remains.
- [ ] Set up the app page in Google Play: name, description, privacy policy, and account deletion button, without any false claims.
- [ ] Upload the first version to Google Play (closed testing first, then open).
- [ ] Monitor the first week after launch: crashes in Crashlytics, daily usage, notifications that did not arrive, and fix them immediately.
- [ ] Collect feedback from the first users, and record it as tasks for the next phases, without changing anything in the launched version immediately.

### Exit Criteria for Phase 3
- The app is available on Google Play, and works for real users.
- There is no failure that prevents reading, finishing, or notifications.
- All acceptance criteria in Section 18 of `PRD.md` for Phase 1 are met.
- A list of user feedback is recorded for the next phases.

---

## **Phase 4: Advanced Update 1 — Bidding, Points, Freeze, and "Keep It Up"**

This phase is not in the first version. It starts after launch and after the first version is stable.

### Tasks
- [x] Create the tables `bids`, `points_ledger`, and `freezes`.
- [x] Implement bidding: choose extra pages before finishing, the extra pages are future pages, the personal pointer advances, and the user does not get days off.
- [x] Implement the daily points formula: `(number of pages × 10) + speed points (40 / 30 / 20 / 10) + 20 if finished before noon`.
- [x] Implement the daily ranking by that day's points only, not by the lifetime total.
- [x] Implement freeze: price 70 points, one per month, must be activated before midnight, and on the freeze day the streak does not increase and does not decrease.
- [x] Implement the "Keep it up" button: a notification to a friend who has not finished, with a limit of twice a day from the same person to the same friend.
- [x] Implement bidding, winner, and freeze notifications.
- [x] Implement weekly and monthly ranking: the sum of that week and that month only.
- [ ] Add the places for these features in the simple interfaces, or in the new design if it is ready at that time. *(Deferred by agreement: the backend comes first; the current screens read sample data and are wired at the end of the backend phase.)*

### Status — backend complete (2026-12-09)

Migration `20261209160000_phase_4_points_bids_freeze.sql`, suite
`supabase/tests/phase_4_points_bids_freeze.sql` (all checks pass). Points are
derived by `recompute_day_points()`, so late finishes and undos are exact.
The five new notification types have their Arabic text in
`supabase/functions/send-notifications/index.ts` (deployed, version 4).

### Exit Criteria for Phase 4
- Bidding works, does not give days off, and the personal pointer advances correctly.
- The winner is calculated according to the formula, and appears with their number of pages and finish time.
- Freeze works at its price and limit, and cannot be activated after midnight.
- The "Keep it up" button is limited to twice a day, and does not send more.
- Daily, weekly, and monthly rankings are correct, and do not use the lifetime total.

---

## **Phase 5: Advanced Update 2 — Public Groups, Reporting, Banning, and Advanced Admin Features**

This phase is not in the first version. It starts after Phase 4 and after it is stable.

### Tasks
- [x] Create the `reports` table, and create the public groups list.
- [x] Implement public groups: anyone creates a public group, anyone joins it without a code, and convert the group from private to public and vice versa.
- [x] Implement reporting: any member reports another member, with reason and details, and the admin sees the report and monitors.
- [x] Implement banning inside a group: the admin bans a member, and the banned person cannot return to it.
- [x] Implement advanced admin features: kick a member, change the number of pages (applies from the next day), regenerate the code, convert private/public, appoint a successor, end or delete the group.
- [x] Implement app admin banning: ban a violating user's account, ban their IP, and review escalated reports.
- [x] Implement ImageKit for custom pictures: upload one picture, resize 200×200, convert to WebP, with the Google picture remaining the default. *(Shipped in v1.1.0: the device uploads to ImageKit with a signature from `imagekit-auth`, and the app requests one canonical square, face-aware avatar 240 px wide with `f-auto` (WebP/AVIF where the client supports it) — 240 px because that is a crisp 2× of the largest avatar the design renders.)*
- [x] Implement a limit on code entry attempts: more than 10 wrong attempts in an hour pauses attempts temporarily.
- [x] Implement joining, leaving, kicking, and banning notifications.
- [x] Moderator approval for code joins (owner, 2026-12-09): the code opens a
  request instead of joining, with `join_policy` = open / approval / code as
  one switch, a pending-request list for the moderator, approve/reject/cancel,
  and the new texts. See `docs/phase-5b-join-approval.md`.

### Status — backend complete (2026-12-09)

Migrations `20261209180000_phase_5_public_groups_reports_bans.sql` and
`20261209183000_phase_5_empty_day_and_app_admin.sql`; suite
`supabase/tests/phase_5_public_groups_reports_bans.sql` (all checks pass),
plus the five earlier suites re-run green. The send-notifications function
carries the new Arabic texts (deployed v5). See
`docs/phase-5-public-groups-reports-bans.md`.

Phase 5b added join-by-approval and fixed the repeating reminder; the `(late)`
note was removed and the rest of the colloquial wording kept (owner preference).
See `docs/phase-5b-join-approval.md`.

The public-group, reporting and admin screens are wired in the phase-end
pass (the screens still read sample data); IP-ban enforcement moves into an
Edge Function when one becomes user-facing.

### Exit Criteria for Phase 5
- Public groups work, private/public conversion works, and current members do not leave on conversion.
- Reporting works with its details, and the admin sees the reason.
- Banning inside a group and app admin banning work, and the banned person cannot return.
- Uploading a custom picture works via ImageKit, and the Google picture still works.
- All admin features work, and do not affect other members' streaks incorrectly.

---

## **Phase 6: Advanced Update 3 — Khatmah, Certificate, and Continuous Improvement**

This phase is at the end, and its details are decided when reaching it.

### Tasks
- [x] Implement the khatmah completion celebration (604 pages) and the khatmah completion notification for the whole group. *(The backend closes the khatmah at 604, archives it and notifies every member; the celebration screen is the app's at wiring time.)*
- [x] Implement the khatmah certificate: decide its content at that time with the product owner, then implement it and store it. *(Decided with the owner: the full certificate, drawn and shared by the app. The server stores the group, number, Hijri-convertible date range, pages per day and every reader with their pages; the drawing is the design phase.)*
- [x] Implement restarting a new khatmah from page 1, and archiving finished groups.
- [ ] Review all user feedback since launch, and implement the agreed improvements. *(Nothing to review yet: real usage is one group and one member.)*
- [x] Review free plan usage, and prepare the migration plan (Section 3.3 in `PRD.md`) if usage approaches the limit. *(See `docs/free-plan-exit-plan.md`: 3% of the database, 0.01% of MAU, and a 60-day notification retention was added as the one real growth guard.)*
- [x] Implement a future benefit for points, if the product owner decides so at that time. *(Owner's decision, 2026-12-09: points stay the ranking currency plus the 70-point freeze; nothing new.)*
- [ ] Optional future ideas (from Appendix B of `PRD.md`, NOT committed, NOT in the MVP): share the page as an image, share an ayah as image/text, copy an ayah as normal text, audio reading of the page while reading, short tafsir on long-press of an ayah with highlight, and family mode. Record them here only so they are not lost; implement any of them only if the product owner asks for it in an advanced phase.

### Status — backend part done (2026-12-09)

Migration `20261209200000_phase_6_khatmah_archive.sql`, suite
`supabase/tests/phase_6_khatmah.sql`, send-notifications v8. The khatmah
closes at page 604, is archived with its certificate payload, notifies every
member, and can be restarted from page 1. The free-plan review is written.
See `docs/phase-6-khatmah-archive.md`.

Open: drawing the certificate (the design phase) and the user-feedback review
(there is not enough real usage yet).

Phase 6b — the daily backlog (owner's approval, 2026-12-09): the wird now
ends where the group's portion for the day ends, so a missed day is a backlog
that one finish clears instead of a permanent lag; owed pages earn no points;
a closed khatmah hands out nothing. See `docs/phase-6b-daily-backlog.md`.

### Exit Criteria for Phase 6
- The khatmah ends correctly, the certificate is issued, and restarting a new khatmah works from page 1.
- There are no critical user feedback items without handling.
- The migration plan is ready and tested, in case the free limit ends.

---

## **Phase 7: Design Phase — After the Back End**

This phase is separate, and starts after finishing the Back End, when the product owner's design is ready.

> **Status (branch `design/ui-screens`, not merged):** all screens rebuilt natively from the approved prototype on demo data; no back-end or logic-layer code changed. Live-data wiring (replacing the demo placeholder data with the real providers) is still pending, so this branch is design-only and must not ship as-is.

### Tasks
- [ ] Receive the screen and interface design from the product owner.
- [ ] Replace the simple temporary interfaces with the new design, screen by screen, without changing any code in the Back End or in the logic layer.
- [ ] Add any new buttons from the design, and connect them to the functions that already exist.
- [ ] Test the new design on more than one screen size, and confirm that every function works as it was before changing the design.
- [ ] Confirm that the design supports light and dark mode, if that is in the received design.

### Exit Criteria for Phase 7
- All screens are in the new design, and all Back End functions work as they were.
- No Back End code was changed because of the design.
- The app works on all tested screen sizes, without errors.

---

## Summary of Phases in Order

1. **Phase 0:** Setup and Preparation.
2. **Phase 1:** Core Back End — MVP.
   - **Phase 1.1:** Database, Auth, and Profiles.
   - **Phase 1.2:** Groups and Invite Code.
   - **Phase 1.3:** Daily Wird and Completion.
   - **Phase 1.4:** Streaks and the Midnight Job.
   - **Phase 1.5:** Notifications, Realtime, Offline, Free Tier, and Backup.
   - **Phase 1.6:** Group Lifecycle and Storage Cleanup.
   - **Phase 1.7:** Robustness and Hardening.
   - **Phase 1.8:** Client Trust Surface.
   - **Phase 1.9:** Brand Assets.
3. **Phase 2:** Very Simple Temporary Interfaces — Replaceable.
4. **Phase 3:** First Launch — In the Middle, Not at the End.
5. **Phase 4:** Advanced Update 1 — Bidding, Points, Freeze, and "Keep It Up".
6. **Phase 5:** Advanced Update 2 — Public Groups, Reporting, Banning, and Advanced Admin Features.
7. **Phase 6:** Advanced Update 3 — Khatmah, Certificate, and Continuous Improvement.
8. **Phase 7:** Design Phase — After the Back End, with the Product Owner's Design.

> **Design rebuild — 1.0.0.** Every screen was rebuilt from the prototype
> (`design_reference/khatwa-desingn.html`): Today, Mushaf, Groups, Ranking,
> group detail, settings + statistics/privacy/about/create, and the floating
> nav with its custom outline/fill glyphs and sliding pill. The sample data
> lives behind `lib/logic/demo/demo_state.dart` and is the only placeholder in
> the app. The real local mushaf reader is unchanged. Login uses the official
> Google G vector. Follow-up: bind the demo provider to Supabase.

> **Images — 1.1.0.** ImageKit is wired end to end: `imagekit-auth` mints
> upload signatures (private key in `app_secrets`, never on the device), the
> data layer uploads client-side, and `KhatwaImage`/`KhatwaAvatar` render from a
> one-year disk cache. The avatar in اليوم and الإعدادات can be changed from the
> gallery; the bytes are seeded into the cache so it appears immediately.

