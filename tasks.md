# tasks.md — Tasks for the Khatwa App (خطوة / Step)

> **What this file is:** the current task list. The previous list described the back end first and simple temporary interfaces. That work is done: the back end is complete server-side, and the final design has been built natively in Flutter and merged into `main` (version 1.2.0+27). This file starts from that point and takes the app from **demo data to real data, then to release and launch**.
>
> **Repo:** https://github.com/7sn-17/khatwa.git · **Package:** `com.hasan.khatwa` (never change it) · **App:** Android first, Arabic first.
>
> **How to read this file:**
> - Work is organised in stages (A–F), in order. Do not start a stage before the previous stage's exit criteria are met.
> - `[ ]` means not done. When done it becomes `[x]`.
> - After each stage there is an **Exit Criteria** section — what must be fully true before moving on.
> - The design is finished and merged. **Do not redesign any screen.** Wiring must keep the design untouched; only the data source behind each screen changes.
> - Architecture (from `AGENTS.md`): strict layering `ui → logic → data`; `lib/ui/` never imports `data/` or `supabase_flutter`; all strings in `lib/l10n/*.arb`; Riverpod + freezed + build_runner.
> - Full product rules are in `PRD.md`. The design spec is `design_reference/khatwa-design-handoff.md`. The project state as of 2026-12-10 is recorded in this repo's `docs/` — read it before starting Stage A.
>
> **Already done (do not redo):**
> - Core back end (database, auth, profiles, groups, daily wird, streaks, account deletion), bidding / points / freeze / encouragement, public groups / reports / bans / join approval, khatmah archive / certificate payload, daily backlog — all complete server-side, migrations applied to live Supabase, SQL tests passing.
> - Notifications / Realtime / offline / backup infrastructure, ImageKit avatars, signed APK updater + OTA patches.
> - Real QCF mushaf reader (604 fonts, RTL PageView).
> - Final design built natively in Flutter and merged into `main` (PR #8, merge commit `34493dd`, version 1.2.0+27). Local checks green: format, analyze, 104 tests.
> - UI polish pass (v1.2.1+28, 2026-12-10): 60fps bottom nav with an in-place
>   icon swap and a compositor-driven spring; the bar colour now fills the
>   gesture strip; every screen clears the status bar; the system status/nav
>   bars match the app (colour + icon contrast); every full-screen blur
>   removed (no more jank or black flash); back = double-press to exit with
>   predictive back; animated segments, grid↔list and touch ripples; a branded
>   launch screen; the About hero uses the app icon; the docs rule in
>   `AGENTS.md` made exhaustive.
> - One update window (the design one) driven by the real updater — the old
>   `features/…/update_dialog.dart` and the Settings stub (`0.3.2`, its own
>   GitHub fetch) are gone; Settings shows the real installed version. The
>   day/night switch cross-fades (the design tokens are now a real
>   `ThemeExtension`, so they animate and are correct in dark mode).
> - UI polish pass 2 (2026-12-10, committed to `main`; ships with the next
>   version bump or OTA patch): the bottom bar keeps its original wave shape,
>   its 1 px hairline and its spring-driven floating circle (restored at the
>   owner's request), but the travelling icon no longer shows the previous tab —
>   the circle takes the pressed tab's icon the instant the tap lands. The seam
>   under the bar is gone as well: the Android navigation-bar divider is
>   transparent and its contrast scrim is switched off, so the bar and the
>   phone's gesture strip read as one surface. The toast is opaque (a
>   `BoxDecoration` paints the gradient *instead* of the colour, so the old
>   translucent gradient was its whole background); blur is back but reduced
>   (σ4–5) and optional via Appearance → "تقليل التأثيرات"; confirm and update
>   dialogs put the dim on the route so it no longer "shrinks inside" on
>   dismiss, and the light-mode dim is lighter; the mushaf quick actions are one
>   joined segmented control again and the grid/list toggle ripples at the
>   touch point; the group bid badge is one shared widget (members = ranking)
>   and ranking rows open a read-only profile sheet; Today group cards
>   press-scale; the name editor is an on-brand dialog with a pencil affordance
>   in the Settings card; the About hero is centred. The Profile screen now
>   shows the **real** signed-in user — display name, the real Google email
>   (the fake one is gone) and the Google/uploaded photo through
>   `KhatwaAvatar` — with a camera badge whose picker uploads through the
>   signed `ImageKitService` to `ProfileController.setAvatar`. The mushaf reader
>   now draws the **real page** (it was a blank placeholder): it renders the
>   page's verses in the matching `QCF_P{page}` font, loaded at runtime with
>   `FontLoader` for the first 10 bundled pages and cached per process, and falls
>   back to the existing "font not bundled" placeholder beyond them — never a
>   system font. The reader chrome lost its gradient scrim and every shadow, and
>   now adapts its ink to the page (dark on the parchment, light on the dark
>   page).
> - OTA pipeline hardened (2026-12-10, after a `PATCH_NATIVE_CHANGE` refused the
>   patch for the 1.2.1 host): every CI job is pinned to `ubuntu-24.04`,
>   `flutter_patcher` is pinned exactly in `pubspec.yaml`, and the release job now
>   runs one `patch` against the host it just built and records **OTA health:
>   OK / FAILED** in its run summary — so an un-patchable build is known on
>   release day, not during an emergency. `v1.2.2+29` shipped as a patchable host
>   (`Built a patchable OTA host`). Rule in `AGENTS.md`; triage order in
>   `docs/OTA.md` → *Keeping OTA healthy*.
> - Profile polish (2026-12-10): the photo now **fills** its circle (`ClipOval` +
>   `BoxFit.cover`, no gold ring, 68px, camera badge 26px), and the last image URL
>   is persisted (`avatarCacheProvider`) so a cold start shows the right picture
>   from the first frame instead of flashing the Google picture while the profile
>   loads — the same pattern group images will use. The name dialog now closes on
>   an outside tap (its dim moved onto the route barrier; rule in `AGENTS.md`),
>   the Appearance rows are spaced like every other row group, and wird
>   notifications use the same switch as «تقليل التأثيرات».
> - Encourage-heart (2026-12-10): **every** «شجّعه» button now pops a heart when
>   the encouragement is really sent — the Today sheet and both group-screen
>   buttons, through one shared `KhatwaHeart.burst` in
>   `lib/ui/widgets/design/encourage_heart.dart`. It rides the overlay on
>   purpose (the button becomes «شجّعته» the instant the server accepts, so it
>   cannot be drawn inside the button), it fires only on an accepted nudge so a
>   refused one is never celebrated, and it is a single 26px icon on a
>   `Transform` + fade — no full-screen layer, so it needs no reduced-effects
>   switch. New token pair `KhatwaColors.heart` / `heartDark`.

---

## Stage A: Verify the merged `main` and sync Termux

**Status: complete (2026-12-10).** `main` is synced, the old branch is gone, CI is
green and the app has been installed and used on a real device through several
releases (the 1.2.0+27 baseline, now 1.2.2+29). Stage B starts below.

### Tasks

- [x] On Termux, confirm the working tree is clean; preserve any local work first — never discard it silently.
- [x] Sync the local copy with GitHub `main` using the Git commands you judge appropriate; confirm `origin/main` head is `686c83e` (`ce0daef`, "chore: bump version to 1.2.0+27 for design rebuild release", plus two `[skip ci]` catalog mirrors).
- [x] Verify the sync: `pubspec.yaml` shows `1.2.0+27`; `lib/ui/screens/` contains `about`, `admin_settings`, `create_group`, `group`, `group_log`, `groups`, `login`, `mushaf`, `notifications`, `profile`, `ranking`, `statistics`, `wird`; the old `lib/ui/screens/home/` is gone.
- [x] Delete the `design/ui-screens` branch if it still exists remotely and locally.
- [x] Verify through GitHub Actions (Flutter is NOT installed on the phone): Verify job green, detect job reports a new release, release job builds and publishes the 1.2.0+27 APK. Record the release link: https://github.com/7sn-17/khatwa/releases/latest/download/Khatwa.apk
- [x] Install the APK on a real device and open every tab once; confirm the app launches, the wave navigation works, and light/dark mode both render. Verified on the current build: `1.2.0+27` was the Stage A baseline, and every release after it has been installed and used on the phone since (now `1.2.2+29`) — versions only move forward, so the device carries `1.2.2+29`, and the wave bar, every tab and both themes render.

### Exit Criteria for Stage A

- The Termux copy matches GitHub `main` exactly (same head commit, same version).
- CI is green on `main` and the current APK is published and installs (`1.2.0+27` was the Stage A baseline; the published build is now `1.2.2+29`, and a release only moves forward).
- The old branch is deleted.

---

## Stage B: Live-data wiring — from demo data to real data

**Goal:** delete the demo/placeholder layer screen by screen. Every value on every screen must come from a real Riverpod provider / Supabase RPC. The design does not change; only the data source does. The demo data the new screens import today is `lib/ui/placeholder/placeholder_data.dart`; the older `lib/logic/demo/demo_state.dart` is no longer imported by anything and must go too.

**Order inside this stage matters:** core first (B.1), then bidding/points (B.2), then public groups/reports/bans (B.3), then khatmah/backlog (B.4). Verify each sub-stage on a real device before starting the next.

### B.1 Core wiring (Today, Groups, Group, Profile, Login)

- [ ] Wire the Today screen to the real providers: today's assignment (`my_today_assignment`), group chooser (switching groups changes wird pages, surah, group streak, this-week strip and bidding; personal streak stays the same), countdown to midnight (Asia/Damascus), "لم يُنهوا بعد" list with "شجّعه" per unfinished member.
  > **Started 2026-12-10 — the data path is wired, the bidding half is not.**
  > Live now: the groups card (`my_groups_today` — one small call for every
  > tile, never a `group_day_view` per group), the group chooser (the choice is
  > persisted as `selected_group_id`), today's wird (`my_today_assignment`,
  > cache-first, with the offline finish queue), the surah name for the range
  > (local mushaf data), personal/group streaks, the seven-day strip
  > (`my_week_summary` — the caller's own week only, because `points_ledger` is
  > private), the «لم يُنهوا بعد» list with «شجّعه» (`nudge_member`; the 2-a-day
  > limit, the finished/non-member rules and the notification are all
  > server-side), finish/undo, and the «بانتظار موافقة المشرف» state for joining
  > a group that needs approval. Two RPCs are new
  > (`*_stage_b_week_summary.sql`, `*_stage_b_my_groups_today.sql`), both
  > recorded in `supabase/README.md`. The presentation models moved out of the
  > demo file into `lib/ui/models/ui_models.dart`, with the mapping in
  > `ui_mappers.dart`, so the design is untouched.
  > **Still open on this box:** the *bidding* half — the «مزايدو اليوم» row, the
  > bid badges and the pointer move — plus the freeze chip. Both are Stage B.2
  > and are deliberately invisible until then rather than fed invented numbers
  > (the `bids` table has no read RPC yet by design).
  >
  > **The group streak on the cards (2026-12-10).** It was the one number the
  > tiles could not show, and the reason was the schema: `streaks` carried both
  > streaks on one row per member, so the group-level value was copied onto
  > every member's row — a member who joined after the last recompute kept a
  > stale `0`, and `group_day_view` joined that table once per member to read a
  > single group-wide number. It now lives on `groups.group_streak` (with
  > `last_group_success_date`, which was written and never read), written only
  > by `recompute_streaks`; `streaks` keeps personal data only. The app reads it
  > with the group list it already fetches, so the card costs **exactly what it
  > did before** — no extra query, no extra row — and the old per-member copy
  > that could read `0` is gone rather than worked around. Write cost fell
  > (the group's member rows are written once instead of twice, plus one group
  > row) and `group_day_view` lost a per-member join. Freeze/broken/new rules
  > are unchanged: the counter still counts successful days after the last
  > break, so a freeze day adds nothing and breaks nothing. Pinned by
  > `supabase/tests/stage_b_group_streak.sql` (10 checks, all true on the live
  > project) and a Dart unit test for the null-means-nothing rule.
  > See `supabase/README.md` → *The group streak has one home*.
- [x] Wire finish / undo: `complete_wird` (idempotent, one press, trust-based) and same-day `undo_wird` (before midnight only); offline finish is saved locally and syncs with the real finish time.
  > Done with the Today wiring above. `TodayWird.complete()` sends a fresh
  > idempotency key (pressing twice, or syncing the same finish twice, counts
  > once); `undo()` is the same-day cancel the server allows before midnight
  > only. A finish made with no connection lands in `PendingWirdStore` with its
  > real `clientTime` and is pushed on the next load — the server still decides
  > the day, so a changed phone clock cannot cheat — and the screen shows the
  > queued state («سيُزامَن») instead of claiming the server confirmed it.
- [x] Wire the Groups tab to the real groups list (create / join-by-code / discover public groups); group rows open the real group screen; press effect stays a light fade.
  > **Done 2026-12-10.** The tab reads `public_groups_list` through
  > `publicGroupsProvider` — one small paged call for the whole page (≤ 30 rows,
  > clamped to 50 server-side), never one call per card, and the RPC never
  > returns an invite code. `is_member` and `is_full` come from the server, so
  > the card carries a truth the prototype's static list could not: «انضم» joins
  > through `join_public_group`, «عضو» opens the real group screen, and a full
  > group's pill says «ممتلئة» — the tap then answers with the server's own
  > sentence instead of sending a request that is certain to be refused. Nothing
  > is invented — the pill says what is actually true about this group and this
  > caller.
  >
  > Join-by-code is the real flow (`join_group_by_code`), including the
  > «بانتظار موافقة المشرف» state for a group that needs approval, and the group
  > just joined becomes the shown one so Today follows. **Create is real too:**
  > the create screen now performs `MyGroups.create` itself, with the type and
  > join policy those three privacy chips mean, so no screen fabricates a group
  > locally any more (Today's empty state was fixed the same way).
  >
  > **Nothing claims the server's answer before it arrives.** The create button
  > disables and reads «جارٍ الإنشاء…» for the whole round trip and its success
  > popup comes only after the group really exists; both join-by-code sheets own
  > their call, wait on the button and keep the typed code on a refusal; a public
  > join shows a counting pill on the card it belongs to; and a full group's pill
  > says «ممتلئة» rather than a muted «انضم» that would claim you can join. The
  > rule is in `AGENTS.md` (design system → server waits).
  >
  > The tab no longer imports `placeholder_data.dart`: its demo store, its demo
  > log writes and its fake groups are gone. Search filters the page that was
  > fetched (discovery is paged; the tab never pulls the whole table). Press
  > feedback and every pixel are unchanged — the native cards keep their 0.99
  > press scale, their soft flash and their stagger.
  >
  > **Verified live:** `supabase/tests/stage_b_public_groups.sql`, 15 checks all
  > `true` on the live project (what discovery returns and what it must not, a
  > ban staying gone, the real member count, `is_member` / `is_full`, the invite
  > code never returned, `not_public`, an idempotent join, `p_limit`). The
  > database was left with 0 groups, 0 memberships and only the two real
  > accounts. See `supabase/README.md` → *the Groups tab discovers real public
  > groups*.
- [ ] Wire the Group screen (Wird / Members / Ranking tabs): group day view (`group_day_view`, cache-first, 2-second coalesced refresh after Realtime events), member list with real completion state / points / streak, member detail sheet, khatmah progress ring + Juz bar.
  > **Data half done 2026-12-10.** The screen now reads the real **wird** and the
  > real **members**: today's assignment through `todayWirdProvider` and the day
  > view through `groupDayProvider` (cache-first, with its 2-second coalesced
  > Realtime refresh), mapped by the same `uiTodayWird` / `uiMember` mappers the
  > Today screen uses. Finish and undo go through the same provider as Today —
  > including the offline queue and the «سيُزامَن» state — with the screen's 380ms
  > undo animation kept. The prototype's seeded member list is deleted, and the
  > header counts come from `my_groups_today`.
  >
  > Members now show their **real** completion state, personal streak, name and
  > picture. Points and the Ranking tab are B.2 (`group_leaderboard`), so the rows
  > carry no invented score. The member sheet and the bidders card still hold
  > demo detail — B.2 and the sheet's own pass.
  > **Scoped 2026-12-10 from the live schema (starting now).** The screen is the
  > last demo-heavy one (6k lines). What the real tables can carry:
  >
  > * **Real from today:** the group row (`name`, `invite_code`,
  >   `current_group_page`, `pages_per_day`, `group_streak`, `admin_id`) for the
  >   header, the invite/share sheet and the admin gate; the day view
  >   (`group_day_view` → members with completion, personal streak and role); the
  >   wird range (`my_today_assignment`); and the khatmah ring — `groups` really
  >   has `khatmah_number` and `khatmah_started_at` beside `current_group_page`.
  > * **B.2, so it stays honestly empty rather than demo:** today's points and
  >   the group ranking (`group_leaderboard` is that task's repository work),
  >   bids and freezes. The Ranking tab must not show invented rows.
  > * **The switches are real now (owner's decision, 2026-12-10).** The prototype's
  >   `GroupSettingsStore` is replaced by four `groups` columns — encourage,
  >   bidding, freeze, ranking — all on by default and enforced by guard triggers
  >   on the server, so a disabled feature is refused, not merely hidden, and
  >   costs no notification or leaderboard. The Group screen reads them off the
  >   group row and hides the disabled feature; the admin settings screen sends
  >   one small call per flip. See `supabase/README.md` → *the group's feature
  >   switches are real*.
  > * Points/streak in the member sheet: the day view's personal streak is real;
  >   member points are B.2.
  >
  > The provider work is already there: `GroupDay` is cache-first and coalesces a
  > 2-second refresh after a Realtime event, exactly the behaviour this box asks
  > for, so the screen only has to read it.
  >
  > **Leaving is real now (2026-12-10).** The menu's «مغادرة المجموعة» calls
  > `leave_group` instead of dropping the group from a demo list: the confirm
  > closes, a small non-dismissible busy card (`showKhatwaBusy`) carries the wait,
  > and the goodbye overlay plays only after the server answered. No successor
  > named → the oldest member becomes admin (PRD §6.3); the last member out
  > deletes the group. Today falls back to another group because `currentGroup`
  > resolves against the real memberships.
  >
  > **The next slice (decided 2026-12-10).** The members list, today's wird and
  > finish/undo must move **together**: a real member list beside a finish button
  > that still writes to the demo store would show the user as unfinished after
  > they finished — worse than the honest demo. So: `_members` from
  > `groupDayProvider` (real status, streak, role, picture), `_today` from
  > `uiTodayWird` (same mapper as Today), and finish/undo awaiting
  > `todayWirdProvider(...).complete()` / `.undo()` with a busy button (the
  > server-wait rule), keeping the 380ms undo animation and the success popup.
  > **The bid and freeze actions stay reachable until B.2 on purpose:** gating
  > them behind `FeatureFlags` would hide the very controls the per-group
  > switches exist to demonstrate (and their off-state reason). They already
  > honour `bidding_on` / `freeze_on`, so the switch is visible end-to-end; what
  > is missing there is the server write, which is B.2's own task.
- [ ] Wire the empty state (user in no group): create / join / discover actions work; general ranking is still visible.
- [ ] Wire Create Group: live preview, picture/icon choice, the three privacy options (public / private by code / private by admin approval), pages per day (free number + quick options 1, 2, 5, 10, half Juz, Juz), 6-digit invite code.
  > **Status 2026-12-10:** the create runs end-to-end inside the screen now — it
  > waits on its own button («جارٍ الإنشاء…»), calls the server with the right
  > type and join policy, shows its success popup only after the group exists,
  > and hands the real group (id and invite code) to the caller. What is left
  > here is the screen's material half: the live preview bound to the real
  > choices, **persisting the icon / colour / picture** (a group row has no such
  > columns yet, so the chosen look is kept for the session only — today it is
  > the one thing that does not survive a restart), and showing the generated
  > 6-digit code in the success popup.
- [ ] Wire Admin Group Settings (admin only): general settings (name, picture, pages per day — applies from the next day), privacy, members management, supervision (delete group with confirmation; members notified; read pages preserved in personal records).
  > **Started 2026-12-10:** the four feature switches are already real and wired —
  > they write through `set_group_settings` on every flip (one small call, no list
  > refetch) and the server refuses a disabled feature's own writes. What is left
  > here is everything else on that screen: name / picture / pages / privacy
  > through their real RPCs, members management, and supervision.
- [x] Wire Group Log bottom sheet: real events (join, leave, removal, name/pages/privacy change, code regeneration, admin transfer, freeze used, streak broken, bidding) with date/time and actor; search, type filter, grouping by day, "load more".
  > **Done 2026-12-10.** The sheet reads `group_log` and nothing else: every event
  > is a trigger that really fired, with the actor's **and** the subject's name
  > resolved server-side (a member who left is not in the day view, so the screen
  > could not have named them), grouped under «اليوم» / «أمس» / a date from the
  > **server's** Damascus day and clock — never the device's. Every kind the
  > triggers write has its own Arabic sentence, and an unknown kind (a newer
  > server than the build) says so plainly rather than vanishing.
  >
  > **The demo layer here is gone, writers included.** `GroupLogStore` and its 12
  > seeded events were deleted, and so were the nine places that *wrote* to it
  > (finish / bid / freeze / encourage in three screens, and the admin settings
  > actions) — an event the UI invented would appear in a real log as something
  > that never happened. The sheet's demo store, its `_kHtmlLogEvents` seed and the
  > string-matched day labels went with it.
  >
  > **Its cost is bounded, because a log is exactly what eats a free tier:**
  > one paged read of ≤ 50 rows on `(group_id, created_at desc, id desc)`, search
  > and filtering local on what is already loaded, the next page only when
  > «تحميل المزيد» is pressed (no polling, no realtime subscription on the table, so
  > an insert broadcasts nothing), and a **nightly** `prune_group_events(180)` in
  > bounded batches — the function existed but was never scheduled, which was the
  > one way this table could grow without limit. Migrations
  > `20261210180000…subject`, `20261210190000…times`, `20261210200000…budget`;
  > suite `stage_b_group_log.sql` (13 checks, all true live). See
  > `supabase/README.md` → *the group log* and *the log's cost is bounded*.
- [ ] Wire Profile / Settings: real profile from Google login (editable name, picture, persistent after logout/login), day/night switch, Statistics (pages read, streak, bar chart, 28-day heatmap, badges), account deletion (admin transferred first if admin).
- [ ] Wire Login: Google sign-in works on device in under 10 seconds; test with a test account.
- [x] Fix the known seams: `join_group_by_code` must handle the `{ok, pending}` approval response ("waiting for moderator" state); `create_group` must pass the `type` parameter; the `Group` model must carry `join_policy`.
  > All three are done: the `{ok, pending}` answer shows the
  > «بانتظار موافقة المشرف» state in both join paths; `create_group` is called
  > with the real type **and** the join policy the privacy chips mean
  > (`groupTypeAndPolicy` in `ui_mappers.dart`, one shared mapping); and
  > `Group.joinPolicy` is decoded from the row the repository already selected.
- [ ] Delete the demo data for each screen as it is bound. No screen may read `placeholder_data.dart` (or `demo_state.dart`) at the end of B.1.

### Exit Criteria for B.1

- Today, Groups, Group, Create Group, Admin Settings, Group Log, Profile, Settings, Statistics and Login all show real data for a real test user in a real group.
- Finish → undo → finish again works, including offline finish syncing after reconnection.
- A full on-device day cycle works: 06:00 wird arrives → finish → midnight streak updates.
- Realtime updates arrive in under 3 seconds (a friend finishing appears without reopening the screen).
- No demo data remains on any B.1 screen.

### B.2 Bidding, points, freeze, encouragement

- [ ] Create the Bids/Points repository + provider: `place_bid`, `complete_bid`, `cancel_bid`, `buy_freeze`, `use_freeze`, `my_freeze`, `my_points_balance`, `nudge_member`, `group_leaderboard`.
  > **Started 2026-12-10.** `group_leaderboard` is in (`fetchLeaderboard` +
  > `groupLeaderboardProvider`); `nudge_member` already was, from the Today pass.
  > Now also in: the bid models and calls (`place_bid`, `complete_bid`,
  > `cancel_bid`) and the whole freeze set (`my_freeze`, `buy_freeze`,
  > `use_freeze`) in `PointsRepository` + `PointsError`, with the `groupBids` /
  > `myFreeze` providers. `my_points_balance` is still the one not wired (it is
  > the lifetime balance the Profile/Statistics pass owns — so the member
  > sheet's own row and the Statistics screen wait for that pass).
  >
  > **`my_points_balance` turned out to be the wrong shape (2026-12-10).** The
  > Profile card needs the lifetime pages as well as the points, so the read is
  > `my_totals()` — both numbers in one row, own rows only (5 live checks). The
  > Profile now shows real pages, points, freezes and the shown group's personal
  > streak; its old constants (486 / 2460 / 0 / 24) are deleted.
  > **The server contract was verified before any UI was written**
  > (`supabase/tests/stage_b2_bids.sql`, 19 checks, all true live). It also
  > settled a design question worth recording: **bidding is a two-step**, and it
  > has to be. Finishing the wird marks the portion done; the bid pages are pages
  > the member still has to read, so `complete_bid` refuses until the wird is
  > finished, and the bid's own `completed_at` is a later moment — which is what
  > `recompute_day_points` anticipates with
  > `greatest(a.completed_at, b.completed_at)` as `finished_at` (the speed rank
  > belongs to whoever finished the whole reading). An earlier draft of this work
  > made `complete_wird` complete the bid automatically; that would have claimed
  > pages the member had not read, and the live checks plus that `greatest`
  > caught it. The undone side needed nothing either: `on_completion_deleted`
  > already returns the bid to `active` and restores the pointer.
- [x] Wire bidding on Today and in the Group screen: bid sheet (one counter + one summary line + one confirm button), gold "bid and finished" badge vs dashed "bid but not yet finished" badge next to the name, "مزايدو اليوم" row under the wird (collapsing after the first three, no progress bar). A bid counts only if finished; the bidder's personal pointer advances past bid pages.
  > **Done 2026-12-10.** `group_bids` is the one read behind the bidders row and
  > every badge, so both states are real — including «مزايد ولم يُنهِ», which the
  > leaderboard cannot express because it counts completed bids only. The sheet
  > writes through `place_bid` (and `cancel_bid` while the bid is still
  > uncounted), and **one** implementation of it is shared by the Today and group
  > screens: a bid placed from either comes from the same code and the same
  > assignment. The second step is its own control («أنهيت المزايدة» →
  > `complete_bid`), because the bid pages are pages the member still has to
  > read: it is what advances their own pointer past the bid pages and what
  > makes the pages count. Both controls go dead and say they are working until
  > the server answers, and a refusal keeps the sheet's numbers on screen with
  > one clean sentence (`PointsError` → `pointsErrorMessage`).
- [x] Wire freeze: small icon with counter on the wird card, accordion details (how to earn / how to use / this group's details), buy (70 points, one per month, one stored) and use (before midnight only, protects personal and group streak).
  > **Done 2026-12-10.** The chip's counter and progress are `my_freeze`'s real
  > balance capped at the real price (never the prototype's "40 of 70"), and the
  > protected-today state comes from the assignment's own `status = 'frozen'`.
  > Using it runs the confirm, then a busy card (the sheet is already gone by
  > then), then the ice overlay — and buying is offered **only** when the server
  > would accept it (`can_buy`: 70 points and none bought this month), with its
  > own spinner and in-place refusal. Both actions invalidate the freeze and the
  > day, so what the chip shows afterwards is the server's answer.
- [ ] Wire encouragement ("شجّعه"): button only on unfinished members, max 2 per day per sender → recipient, no effect on streak or points; a finished member gets a different button, never encouragement.
- [ ] Wire Ranking (general + group): one single unified ranking, no explanation of how it is calculated; daily ranking by that day's points only; weekly/monthly sum that period's daily points; filter is an icon only (top-left, opposite the title); podium for the top three, "أنت" marker on the user's own row; no progress bar in group ranking.
  > **Group ranking done 2026-12-10; the general one is not.** `group_leaderboard`
  > is wired through `fetchLeaderboard` + `groupLeaderboardProvider` and mapped by
  > `uiLeaderboard`: the server's place is the order and its points are the score,
  > so the screen never sorts or scores — the prototype's `_kMemberPages` map and
  > its `sortedRanking` call are gone. The same read gives the member rows their
  > real today points. It is **one** small call per group-screen open, which the
  > day view cannot replace (neither the day view nor the ranking carries a
  > lifetime total, so the member sheet shows a dash rather than a `0`); D.1 moves
  > it to the precomputed table. Still B.2 here: the general/cross-group ranking,
  > the period filter (day / week / month — the RPC already takes it), the podium
  > for the top three and the bid/freeze read models.
- [ ] Wire Statistics / member sheet / profile to show **total points**, never today's points.

### Exit Criteria for B.2

- A bid placed, finished and counted end-to-end; an unfinished bid shows the dashed badge and does not count.
- Freeze buy/use works and protects the streak; encouragement respects the 2-per-day limit.
- Ranking shows real daily/weekly/monthly points with no calculation explanation anywhere.

### B.3 Public groups, reports, bans, join approval

- [ ] Create the repository + provider: `public_groups_list`, `join_public_group`, `set_join_policy`, `group_join_requests`, `approve_join_request`, `reject_join_request`, `cancel_join_request`, `my_join_requests`, `report_member`, `group_reports`, `review_report`, `kick_member`, `ban_member`, `unban_member`, `admin_ban_user`, `admin_ban_ip`, `my_app_admin`.
- [ ] Wire public-groups discovery: real cards with member counts, full flag, is-member flag, join button; public/private conversion works without members leaving.
- [ ] Wire join approval: pending-request list for the admin (approve / reject), "waiting for moderator" state for the requester, cancel request.
- [x] Wire reporting: report form (reason dropdown with 9 reasons + "أخرى" last, details optional except for "أخرى", no name field), one report per person per day; the group admin reviews and acts (kick vs ban — a banned member cannot return with the same code or from the public list). **No escalation:** a report stays inside its group.
- [x] Wire the Supervision tab: reports list, join requests, member management.

### Exit Criteria for B.3

- A public group can be discovered and joined; a private approval group shows the pending flow end-to-end.
- A report can be filed, reviewed and acted on (kick and ban both verified, including ban blocking rejoin).

### B.4 Khatmah, backlog, certificate

- [ ] Wire khatmah: archive view (`group_khatmahs`), 10-pages-left heads-up, completion celebration, admin restart from page 1 (`restart_khatmah`), end group.
  > **Data path done 2026-12-10; the screens are what remain.** The group model
  > now carries the round itself (`khatmah_number`, `khatmah_started_at`), so the
  > khatmah card shows real numbers *and* which round the group is reading
  > («الختمة 2»). `group_khatmahs` is readable through a `Khatmah` model and the
  > `khatmahs(group)` provider, and `restart_khatmah` is on `MyGroups` (the admin
  > restart re-reads the group and the archive, because the server archives the
  > finished round when it settles it). Remaining: the archive list UI, the
  > 10-pages-left heads-up and the completion celebration that consumes those.
- [ ] Wire the daily backlog labels (`due_start_page` / `due_end_page`): backlog vs today vs ahead; owed pages earn no points.
- [ ] Build the certificate drawing (shareable image) from the existing certificate payload (group, number, date range, pages per day, every reader including members who left).
- [ ] Remove the demo layer entirely: `lib/ui/placeholder/placeholder_data.dart` and `lib/logic/demo/demo_state.dart`. No code may import them.

- [x] Admin settings: every tab real (name, pages, privacy, members, supervision).
  > **Done 2026-12-10.** The screen opens with `group_admin_overview` (settings,
  > counts, my limit request, and the decision once it exists) and saves with one
  > `update_group`; the member cap is 2–10 with the reason-required request above
  > it; the wird send time is gone and the two per-group reminders are enforced
  > where they are enqueued; the roster, join requests and reports are the
  > server's, with accept/reject, kick, transfer admin, and dismiss/remove/ban;
  > the invite code is minted by the server; the group screen's report form calls
  > `report_member` for real.
  > **Removed rather than faked:** nothing — the two features that were waiting on
  > a `send-notifications` kind are now built (see the note below), and the report
  > «تحذير» action was replaced by the real member warning on the Members tab.
  > **Removed outright:** the Support feature (two tables, eight functions, the
  > tab, the providers, the models and the l10n) and report escalation — a report
  > stays inside its group. This is a cost reduction, not a hidden feature.
  > **App admin:** an in-app panel (`lib/ui/screens/app_admin/`) exists for
  > `is_app_admin`, gated on the server flag, showing only member-limit requests —
  > the app admin types the exact final cap (it may differ from the request) plus
  > an optional note, or rejects with a **required** reason. Approving moves
  > `groups.max_members` at once and notifies **the group's admins only**;
  > a rejection notifies them with the reason. Members are never told either way.
  > Each card also opens the group's earlier requests (one indexed read, only when
  > the card is opened). Verified live: 21 + 9 checks, plus the end-to-end join
  > test (10/10 refused → approve 15 → the same join succeeds, 11/15).

- [x] Member messages: «تحذير» to one member, and «إعلان المجموعة» to all.
  > **Done 2026-12-10.** No longer hidden — both are shipped and deployed.
  > `warn_member(group, member, body)` writes one text (≤300, sanitised) to
  > **exactly that member**; one field only, no hidden internal reason; the owner
  > cannot be warned, nor a non-member, nor by anyone who is not that group's
  > admin. `send_group_announcement(group, body)` (≤500) reaches **every current
  > member**, at most **2 a day per group** (a third is refused). Both queue a
  > row in `notifications_log` (`member_warning`, `group_announcement`) rendered
  > by `send-notifications`, which is **deployed** (v10) with both kinds — nothing
  > is queued-and-forgotten. The Members tab carries the «تحذير» action per row
  > (never on the admin's own row, never in member mode) and the General tab
  > carries «إرسال إعلان»; both use the "wait for the server" pattern. Verified
  > live: 50 checks in `tests/stage_d_app_admin_security.sql`.

- [x] App-admin security audit and hardening.
  > **Done 2026-12-10.** The owner's account is the only app admin (set once from
  > the console; `docs/SETUP.md` §10). `profiles.is_app_admin` cannot be changed
  > by any client — the grant excludes it and a trigger refuses the write — and
  > all six app-admin RPCs refuse a non-admin with `forbidden` on their first
  > line. RLS is on for every table (none off), `member_limit_requests` is **not**
  > in the Realtime publication and has no client grant, and every decision
  > appends one row to the insert-only `app_admin_actions`. A report's read lost
  > its app-admin bypass, and a group's own admins now read the **group's** latest
  > request (not just their own row), which fixes a group with two admins seeing
  > nothing while the server refused their request. See
  > `docs/stage-d-app-admin-hardening.md` for the full findings and the cost table.

### Exit Criteria for Stage B

- The demo layer is deleted and nothing imports it.
- Every screen shows real data; no placeholder values remain anywhere.
- Verification is green on GitHub Actions, tested on 3+ Android screen sizes.

---

## Stage C: Notifications

- [ ] Implement **local notifications** for the fixed reminders: 6:00 AM wird, afternoon reminder (only if not finished), 10:00 PM last warning. Scheduled once on the phone; they must not depend on the server. Reschedule correctly after reboot and after the app updates.
- [ ] Keep server-side notifications for things only the server can know: friend finished, friend bid, winner, join/leave/kick, khatmah approaching/complete, streak broken/frozen, freeze available, achievements (7/30/100 days), weekly summary.
- [ ] Cap friend-finished push: FCM only for the **first 3 finishers per group per day**; the rest appear in-app only or in a daily digest. Implement in `enqueue_friend_finished` + `send-notifications`.
- [x] Wire the Notifications bottom sheet to the real notifications list (clean rows with icon, title, detail, time; tapping opens the relevant screen; unread badge on the bell, fully visible, not clipped).
  > **Done 2026-12-10.** The list is `my_notifications` — the member's own
  > `notifications_log` rows that were **really sent**, with the Arabic title and
  > body the `send-notifications` function wrote on delivery. A pending or
  > skipped row never appears, the time and the Damascus day come from the
  > server, and the read state is real: `mark_notifications_read` on tap and on
  > «تعليم الكل كمقروء», with `my_unread_notifications` behind the bell badge.
  > Both controls go dead while the server answers. Verified live
  > (`supabase/tests/stage_c_notifications.sql`, 16 checks).
  > **Corrected against the plan:** tapping marks the row read — that is the
  > approved design's own behaviour (`renderNotifs`) — rather than opening a
  > screen. The row keeps its `group_id`, so deep-linking stays a small
  > follow-up that needs no new read.
- [ ] Enforce the encouragement limit (max 2 per day per sender → recipient) and the notification dedupe keys (each notification sent once, never repeated if already finished; nothing after midnight).
- [ ] Verify on device: notifications arrive at 06:00, 16:00 and 22:00; a friend finishing triggers the capped push; Realtime updates still arrive in under 3 seconds.

### Exit Criteria for Stage C

- All fixed reminders arrive as local notifications with the phone offline.
- Friend-finished push stops after the third finisher of the day in a group.
- The notifications sheet shows real notifications and opens the right screen per notification.

---

## Stage D: Free-tier fixes, admin dashboard, per-group limit override

> These fixes were approved by the owner on 2026-12-09. They protect the free tier as the user count grows. Current live usage is tiny (15.9 MB / 500 MB, 5 MAU), so this stage is about building the guards now, not about an emergency.
>
> **Audit verdict:** the plan is already good, but three of its six safety gauges are blind. The biggest cost is the `friend_finished` fan-out — it is quadratic: every finish sends a push to every other member. At 100 users it is fine for years; at 500 users it lasts about 2 years only if these fixes are applied.

### D.1 Free-tier consumption — how to measure it and how to fix it

- [ ] Instrument all six usage metrics (database, egress, Realtime messages, Edge invocations, storage, MAU) into `record_daily_usage`, so the 70% alert / 90% auto-pause can fire for every metric. Fix the `edge_invocations` mapping (currently a proxy, not the real count).
- [ ] Build the precomputed leaderboard table (written once by the midnight job — day/week/month rows); `group_leaderboard()` becomes a plain read of it. Never compute the ranking live per request.
- [ ] Make `recompute_day_points` incremental: update only the finishing user's ledger row instead of deleting and re-inserting the whole group-day; enqueue `freeze_available` only when a user's balance actually crosses 70.
- [ ] Archive old rows automatically: monthly job moving `daily_assignments` / `completions` / `points_ledger` older than 12 months to an archive table; shorten the notification window from 60 to 30 days automatically when the database passes 60%.
- [ ] Dispatcher: from 96 runs a day to about 8 (06:00, 16:00, 22:00 plus hourly catch-up); run `prune_notifications` once a day, not on every run. Coalesce pokes (at most one per minute).
- [ ] Rate-limit the expensive read RPCs per user per minute (`group_leaderboard`, `public_groups_list`, `group_day_view`); cache-first in the client; never prefetch all groups' day views.
- [ ] Add a cached `member_count` column on `groups` (maintained by trigger); the public-groups list reads it instead of three subqueries per row. Add retention/pruning for `code_attempts` / `reports` (e.g. 90 days) and verify `device_tokens` registers once per device.
- [ ] Count the weekly backup in the egress budget (monthly full + weekly data-only dump of the small tables, or accept it and watch the gauge).
- [ ] Verify the 70% alert and 90% auto-pause fire for each of the six metrics in a test, not just in code.

### Exit Criteria for D.1

- The leaderboard reads the precomputed table; the points recompute is incremental.
- All six usage metrics are recorded daily and the 70% / 90% thresholds can fire for each.
- Dispatcher runs about 8 times a day, not 96.
- Old rows are archived; the database stays well under its limit as users grow.

### D.2 Admin dashboard — full specification

> Visible only in Settings, only to the owner's admin account (`is_app_admin`). Full app control. This is a future update, after live-data wiring is verified.

- [ ] Flag the owner's profile `is_app_admin` (one-time SQL) and verify the dashboard is visible only to that account, and invisible to every other account.
- [ ] View all groups: paginated list, 20–50 per page, with name, member count, pages per day, khatmah progress, admin name. Reading only from aggregates — `usage_daily`, `daily_stats`, `usage_alerts` and a new daily `admin_stats` rollup — never full-table reads. No live "all groups realtime" feed.
- [ ] View all users: paginated list, 20–50 per page, with name, groups, total pages read, streak, join date. Same aggregate-only rule.
- [ ] Edit a group: change name, picture, pages per day, privacy, join policy. Open / change a group as the admin.
- [ ] Per-group member-limit override: default stays 10, never remove the limit entirely. The admin can raise the limit for one group (e.g. a public group or a teacher's group with students). `public_groups_list.is_full` must read the per-group limit, not a hardcoded 10.
- [ ] Fan-out rule for raised limits — up to 20 members: notifications as-is; 21–50 members: turn off FCM friend-finished for that group (Realtime / digest only); over 50 members: also turn off FCM friend-bid, ranking from the precomputed table only.
- [ ] Handle reports sent by group admins: there is no report queue — a report stays inside its group (decided 2026-12-10). The app admin's only group-facing queue is member-limit requests, which is built (see the Stage D note).
- [ ] Ban accounts and IPs: `admin_ban_user`, `admin_ban_ip`, unban, and verify a banned account / IP cannot join or log in.
- [ ] App statistics: users, groups, pages read, usage (the six metrics), daily / weekly / monthly. From the `admin_stats` rollup only.
- [ ] Run a real `pg_dump` / restore check (`tool/backup_db.sh` + `restore_check.sh`).

### Exit Criteria for D.2

- The admin dashboard works for the owner only, with paginated aggregate reads.
- A group with a raised limit follows the fan-out rule (verified at 21–50 and over 50).
- Reports can be handled end-to-end; bans work for accounts and IPs.

---

## Stage E: Mushaf — solve the big size, on-demand download

> **Problem:** the full Quran is 604 pages, one QCF font per page, about 150 MB as TTF (about 208 MB in a production build). A direct APK from GitHub re-downloads all of it on every update. This stage is the approved solution.
>
> **Rejected solutions (do NOT use them):** font compression to WOFF2 (the owner rejected it — it could break the writing, and Flutter only accepts TTF/OTF anyway); splitting the app into an APK plus a separate fonts file.
>
> **Approved solution (owner approved 2026-12-09): on-demand download, download once, never re-ask.** The user downloads the Quran data once, it stays on the phone, and a later APK update does NOT ask to download it again. The app itself stays small; the data is downloaded once and kept.
>
> **Why the 7 MB Quran Android app is 7 MB:** it ships without the Quran data at all — the app is 7 MB, the data is downloaded after install. That is the same on-demand idea, and it is why our approved solution works.

### E.1 On-demand download — full specification

- [ ] Download once: on first open of the Mushaf, offer the download once, clearly, with size and progress. After it finishes, never ask again — not after an app update, not after a restart, not after a new APK.
- [ ] Background download: the download continues in the background, even if the user leaves the app or locks the phone. Show progress in the app and in a system notification.
- [ ] Weak internet: the download must work on weak internet — slow, unstable, dropping. It must resume after interruption, never restart from zero, never leave a broken or half file, never crash the reader.
- [ ] All cases: handle every case — no internet at start, internet drops mid-download, phone storage full, app killed mid-download, update installed mid-download, user cancels and resumes later. In every case the user must face no problem, and the reader must never be broken.
- [ ] High speed: use parallel / chunked downloading where possible, so the download is fast on a good connection, not slow one file at a time.
- [ ] Verify the download: check the downloaded data is complete and correct before marking it done; if it is corrupt, re-download only the corrupt part, not everything.
- [ ] Keep the data across updates: store the Quran data outside the APK, in app storage that survives an APK update. Test it: install 1.2.0+27, download the data, install the next APK, confirm the data is still there and the reader opens without asking.
- [ ] Show clear progress: percent, MB downloaded / total, speed, time remaining, pause / resume button. Never leave the user guessing.
- [ ] Wire the existing QCF reader to the download: dev builds bundle the first 10 pages; production downloads the rest on demand. Keep the surah banner, Basmala exceptions (pages 1 and 187), bookmarks, go-to-page, Ajza button, search.
- [ ] Wire "اقرأ الآن" on the Today screen to open the assigned wird page in the real reader.
- [ ] Verify dark/light mode in the reader, correct font and writing on a real phone screen, and the design quality against the Ayah app reference (same page shape, beautiful design, stronger than the Ayah screenshots).

### E.2 Decision task — single-Unicode-font test

- [ ] Build a side-by-side test of pages 1, 2 and 255 in the single-Unicode-font approach (one font for the whole Quran, about 10 MB total, as in `qcf_quran_lite`) versus the current 604-font QCF approach, and let the owner judge whether the reflowed layout is acceptable. If yes, adopt it; if no, keep the 604-font reader with on-demand download.
  - The single-font approach is the only method that is bundled, fully offline, one ordinary TTF, one APK, and about 10 MB — no on-demand, no compression, no split. Its trade-off: pages are not pixel-perfect copies of the printed Madinah Mushaf with exactly 15 lines per page; line breaks reflow with screen width and font size.

### Exit Criteria for Stage E

- A fresh install downloads the Quran data once, in the background, and survives an app update without re-downloading.
- Weak internet, interruption, cancellation and resume are all tested and work with no problem for the user.
- The reader opens the assigned wird page from Today and renders correctly in both themes.
- The owner has decided the single-font question from the side-by-side test.

---

## Stage F: OTA, release and launch

### F.1 OTA patches and the 1.2.0+27 release

- [ ] Verify the OTA patch flow end-to-end (`patch.yml`): a small Dart-only fix ships as a patch (background resumable download, atomic install, auto-rollback on failure, "what's new" card); a full APK always supersedes a patch.
- [ ] Confirm the 1.2.0+27 release is published and the direct link works: https://github.com/7sn-17/khatwa/releases/latest/download/Khatwa.apk
- [ ] Test the in-app update check (Settings): the button itself becomes the loading indicator (no intermediate window), then the update window shows current version → new version with a scrollable "what's new" fetched from the GitHub Release.
- [ ] Test share app: opens the phone's native share directly (no intermediate sheet) with a description + the direct download link.

### F.2 Launch

- [ ] Full scenario testing from PRD §16 (all user journeys, including edge cases: joining mid-khatmah, admin leaving, group deletion, khatmah completion and restart, offline finish, undo after midnight — must not count).
- [ ] Performance test: 100 users / 20 groups, free-plan usage under 30% for one week.
- [ ] Fix every failure found in testing before launch; record user feedback as tasks without changing the launched version immediately.
- [ ] Google Play listing: name, description, privacy policy, account deletion flow; closed testing first, then open testing.
- [ ] First-week monitoring: Crashlytics, usage, missed notifications, user feedback.

### Exit Criteria for Stage F

- OTA patch flow verified; 1.2.0+27 released and downloadable from the direct link.
- Play listing live in closed testing, then open testing; first-week monitoring in place.

---

## Future ideas (NOT committed — do not build unless the owner asks)

From PRD Appendix B: share a page as an image, share an ayah as image/text, copy an ayah as normal text, audio reading of the page while reading, short tafsir on long-press of an ayah with highlight, family mode. Plus: global (cross-group) ranking (needs a product/privacy decision first), IP-ban enforcement in an Edge Function, certificate design refinements.

---

## Key files

| File | What it is |
|---|---|
| `PRD.md` | Product requirements (back end + product rules) |
| `tasks.md` | This task list — Stages A–F |
| `AGENTS.md` | Architecture and hard constraints (read it first) |
| `docs/OTA.md`, `docs/RELEASING.md`, `docs/SETUP.md` | Update flow, release flow, setup |
| `docs/free-plan-exit-plan.md` | Free-plan limits and exit plan |
| `lib/ui/placeholder/placeholder_data.dart` | The demo data the new screens import — delete screen by screen |
| `lib/logic/demo/demo_state.dart` | Older demo module, no longer imported — delete |
| `lib/features/updates/` | APK updater + OTA patches |
| `supabase/migrations/` | 23 migrations, all applied to live Supabase |
| `supabase/tests/` | 11 SQL test suites |
| `.github/workflows/ci.yml` | Verify → detect → release |
| `.github/workflows/patch.yml` | OTA hotfixes |
| `design_reference/khatwa-design-handoff.md` | The design spec for the Flutter screens |
