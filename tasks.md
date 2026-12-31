# tasks.md — Tasks for the Khatwa App (خطوة / Step)

> **One-group system update — 2026-12-28:**
> - [x] One active group per member enforced server-side (`group_members_one_active_per_user_idx`, atomic join/create/leave/approval, ahead refusal + bidder exception).
> - [x] Personal progress (`user_progress`, cycle-keyed `page_reads`/`page_credits`) survives leave/join/migration/group deletion; completed khatmas and points preserved; restart creates a fresh reading cycle (604 + 5 = 609).
> - [x] Full backlog join, live backlog start movement both ways, trust completion, backlog pages count in pages ranking with 0 points; admin transfer notifies oldest remaining member; sole member deletes group; idempotent migration report.
> - [x] App: concise leave-confirm popup with Edit-Name-style buttons, distinct ahead-refusal popup, Groups screen with restored plus/code icons + top search + «مجموعتي» + green side-by-side bottom card, labelled «% من الختمة», Today card without group pill + surah name, two-tie podium sheet for 2+ ties, AdhkarTodayCard shorter vertical padding, verification badge sheet order/X fix, About six cards.
> - [x] Device-test round: `current_page` both ways + monotonic pointer + credit claim before page_reads (`20261228040000`, applied), `device_test_fixes.sql`, SQL suites green; trial APK only (`test_build=true`), no publish; launch remains an OTA patch on the current official release.
> - [x] Follow-up (2026-12-28): report phone push explicitly enabled for app admins only and phone tap opens the reports desk; profile Group row app-admin only; Groups green card short hint and compact search-to-section gap (`20261228070000`, applied; SQL harness 397 checks green).
> - [x] Return reminder (2026-12-29): device-local `تذكير بالعودة` channel, 30-reminder batch scheduled on every app open/resume from the first text (+2 days 18:00 device time, then +3 days), cancel/reset on open, tap opens Today, no permission prompt and no app-settings entry; tests in `test/logic/return_reminder_plan_test.dart`.
> - [x] Reader backlog carry (2026-12-29): next assignment starts from last stopped page (`current_page`, unopened missed start) via `member_progress_base`; Today/batch/lazy/join/refresh + one-time repair; wird reader ignores stale saved/account page; trusted finish unchanged (`20261229090000_reader_backlog_carry.sql`, `reader_backlog_carry.sql`, reader tests).
> - [x] Reader controls follow-up (2026-12-29): recitation transport previous/next icons mirrored for RTL; ayah selection drag targets whole ayah spans with midpoint/release commit; tests in `recitation_test.dart` and `qcf_page_selection_test.dart`.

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
> **Ranking V2 update — 2026-12-25 (later owner request, not an old Stage item):**
> the ranking tab, points economy, 16 server badges + celebrations, Profile V2
> and the Statistics sources/badges are implemented in
> `supabase/migrations/2026122501/2/3…` and the Flutter files under
> `lib/ui/screens/ranking`, `lib/ui/screens/member`, `lib/ui/screens/statistics`
> and `lib/ui/widgets/design/{badges,badge_celebration,badge_stats_grid,points_sources_card}.dart`.
> SQL suite `supabase/tests/ranking_v2.sql` and the full isolated harness pass
> (272 checks), and the three migrations are applied to the remote project with
> the live objects verified. Flutter CI is green (681 tests, analyze clean).
> points/progress/eligibility rules are in `PRD.md` §10.4/§11 and
> `docs/points-economy.md`. Delivery is planned as an **OTA patch** (Dart/UI
> only) against the 1.3.3+34 host. Owner device-test fixes applied on
> `feature/ranking-badges-v8`: badge celebration settles still after entrance;
> podium/list gap; my-rank value + icon; podium unit word + icon; staggered
> step rise + golden stars; classification-specific empty copy; podium for
> 1–3 people; auto-shrink/2-line names on podium, rows and my-rank. Flutter CI
> is green (686 tests, analyze clean) and SQL suites pass (272 checks). CI's
> Gradle/patcher attempts are now capped at 12 minutes with live logs and
> timeout fail-fast (3 network-fetch retries max). Preview build 36 was tested
> on device; the owner's second round of fixes is implemented (About contact
> order; daily/all-time points source selector; full-fit podium names; profile
> avatar headroom; flat period switcher; subtle continuous podium stars;
> guarded horizontal scrollers; newest-first expandable admin users rows;
> admin statistics redesign) with `20261225040000_ranking_v2_device_fixes.sql`
> applied remotely and the harness green (274 checks). Delivery is the OTA
> patch against the current public `1.3.3+34` host, per the owner's direct
> release request; no new preview build.
>
> **Already done (do not redo):**
> - Core back end (database, auth, profiles, groups, daily wird, streaks, account deletion), bidding / points / freeze / encouragement, public groups / reports / bans / join approval, khatmah archive / certificate payload, daily backlog — all complete server-side, migrations applied to live Supabase, SQL tests passing.
> - Notifications / Realtime / offline / backup infrastructure, ImageKit avatars, signed APK updater + OTA patches.
> - The mushaf reader — **replaced in Stage E** by one PNG reader over the printed page images (the QCF fonts and the vendored Quran text are gone). **Then replaced again on 2026-12-16:** the PNG reader was retired and the reader draws the QCF v2 printed mushaf from **text** — our own bundled layout pack plus one downloaded page font per page, with two bundled tafsir books (الميسر، المختصر). The `qcf_quran` package and the vendored `third_party/quran_data` stay gone. See `docs/mushaf-reader.md` and `docs/superpowers/specs/2026-12-16-qcf-text-mushaf-design.md`; the PNG-era entries below are history, not current behaviour.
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
>   system font. **Superseded in Stage E:** the reader now shows the printed page
>   image and no font is involved. The reader chrome lost its gradient scrim and every shadow, and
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

**Goal:** delete the demo/placeholder layer screen by screen. Every value on
every screen must come from a real Riverpod provider / Supabase RPC. The design
does not change; only the data source does. **The layer is gone (2026-12-11):**
`lib/ui/placeholder/placeholder_data.dart` and `lib/logic/demo/demo_state.dart`
are deleted, and nothing in `lib/` or `test/` references them or their
symbols. Nothing may reintroduce them (AGENTS.md).

**Status (audited 2026-12-11, before the final pass — read from the code, not assumed).**
The pass and its evidence are written up in `docs/stage-b-live-data.md`: what was
wired, the two security findings it closed, what the new reads cost, the live
verification, and what is honestly still open.
This section was rewritten so every tick matches the code. A box whose own
blockquote admitted an unfinished half was unchecked and split, so a ticked box
now means its whole content is live. Figures are the honest share of the work in
each sub-stage.

| Sub-stage | Complete | The remaining half, in one line |
|---|---|---|
| B.1 | ~97% | Login's on-device check (under 10s, the three refusal sentences) — code-real, needs a device |
| B.2 | 100% | — |
| B.3 | 100% | — |
| B.4 | 100% | — |

Exact remaining items — the same work as the boxes below, ticked as it
closes. This is the whole of what the final pass must finish:

- [x] Today: the bid controls were behind the off-by-default `FeatureFlags.bidding`.
- [x] Router: the Today red dot read `PlaceholderData.groups…`.
- [x] Group screen: the header/khatmah ring, the server finish time, another
  member's role, and the local «حظر».
- [x] Create Group: the look persists, the picture picker uploads for real, and
  the popup shows the real invite code.
- [x] Admin Settings: the look saves, delete-group and leave are real, and the
  transfer has one implementation.
- [ ] A group with a picture cannot be reverted to icon/colour: `update_group`'s
  null means "leave unchanged", so `picture_url` cannot be cleared. Needs a
  clear sentinel in `update_group` (small follow-up).
- [x] Profile / Settings: sign-out, delete-account and the fake notifications
  toggle.
- [x] Statistics: a real screen on real data.
- [x] Mushaf: real bookmarks, a real last-read position, and the real
  «ورد اليوم» page.
  > **Done 2026-12-11.** The screen no longer imports `placeholder_data.dart`.
  > The seeded demo bookmarks (`{293, 562}`) and the static demo reading position
  > (page 293) are gone. Both are now the device's own persisted state —
  > `MushafPrefsStore` over `SharedPreferences` behind
  > `mushafBookmarksProvider` / `mushafReadingPositionProvider` — because a
  > bookmark and a reading position are the device's convenience, not data the
  > server owns: the mushaf is fully local and offline-first, so there is nothing
  > to sync and no request to make. On a first-ever open there is no stored page,
  > so the hero shows **page 1** (سورة الفاتحة) rather than inventing a mid-Quran
  > position, and the bookmarks sheet is honestly empty. «ورد اليوم» now resolves
  > the real `currentGroupProvider` + `todayWirdProvider` and opens today's
  > assigned `startPage`, or keeps the existing «لا ورد بعد» note when there is no
  > group, no wird, or nothing cached offline.
- [x] B.2: the member sheet's lifetime points (`—` when unknown), the nudge `can I today` server state, and the standalone ranking screen's row data.
- [x] B.3: the member's own pending request + cancel, wired on the Groups tab.
- [x] B.3: `admin_ban_user` / `admin_ban_ip` stay **deliberately unwrapped** —
  the app-admin panel shows only member-limit requests by decision, so a wrapper
  would be dead code. The RPCs exist server-side and are covered by the
  security suite; wrapping them belongs to a future admin tool.
- [x] B.4: the daily backlog labels («متأخرات» / «وِرد اليوم» / «متقدّم»).
- [x] B.4: the khatmah archive UI and the certificate drawing.
- [x] B.4: the 10-pages-left heads-up (verified live).
- [x] The demo layer: both files deleted, with zero references left.

**Order inside this stage matters:** core first (B.1), then bidding/points (B.2), then public groups/reports/bans (B.3), then khatmah/backlog (B.4). The demo
layer is deleted only after every screen above is bound. Verify each sub-stage on
a real device before starting the next.

### B.1 Core wiring (Today, Groups, Group, Profile, Login)

- [x] Today — the real data path (the bidding half is its own box below).
  > Done 2026-12-10. Live: the groups card (`my_groups_today` — one small call
  > for every tile, never a `group_day_view` per group), the group chooser (the
  > choice is persisted as `selected_group_id`), today's wird
  > (`my_today_assignment`, cache-first, with the offline finish queue), the surah
  > name for the range (local mushaf data), personal/group streaks, the seven-day
  > strip (`my_week_summary` — the caller's own week only, because
  > `points_ledger` is private), the «لم يُنهوا بعد» list with «شجّعه»
  > (`nudge_member`; the 2-a-day limit, the finished/non-member rules and the
  > notification are all server-side), finish/undo, the «بانتظار موافقة المشرف»
  > state for joining a group that needs approval, and the real bell badge
  > (`my_unread_notifications`). Two RPCs are new (`*_stage_b_week_summary.sql`,
  > `*_stage_b_my_groups_today.sql`), both recorded in `supabase/README.md`. The
  > presentation models moved out of the demo file into
  > `lib/ui/models/ui_models.dart`, with the mapping in `ui_mappers.dart`, so the
  > design is untouched. The freeze chip's counter and protected state are
  > `my_freeze` + the assignment's own `status = 'frozen'`, and it is drawn only
  > when there is something true to show.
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
- [x] Today — the bidding half, exactly as designed.
  > **Done 2026-12-11.** The off-by-default `FeatureFlags.bidding` gate is gone
  > (the `bidding` field is deleted from `feature_flags.dart`), so the designed
  > Today bid surfaces are live: the «زايد» hero button in both hero states, the
  > «أنهيت وردي ومزايدتي» finish label, and the dashed pending-bid strip with
  > «أنهيت المزايدة». They honour the shown group's real `bidding_on` switch,
  > read from the group row the screen already holds (no extra call): when a group
  > disabled bidding the controls are hidden, because the server refuses a bid
  > there. The «مزايدو اليوم» row and the per-member bid badges stay on the Group
  > screen, where the approved design puts them (`gdBidders`, `bidBadge()`);
  > the owner confirmed this reading on 2026-12-11.
- [x] Router — the Today tab's red dot reads a real signal.
  > **Done 2026-12-11.** The dot was fed by `PlaceholderData.groups`. It now
  > reads the existing `groupsTodayProvider` — the same `my_groups_today` call
  > the Today card already makes, so no new request and no new provider — and is
  > visible while any of the caller's groups has `doneCount < memberCount`. The
  > shell watches it, so finishing or joining re-evaluates the dot on its own.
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
- [x] The empty state (user in no group) is real: create / join-by-code /
  discover, each opening the real flow.
  > The widget is `lib/ui/widgets/no_group_empty_state.dart`, rendered by Today.
  > Create opens `CreateGroupScreen` (which owns the server create), join opens
  > the real join-by-code sheet, and discover switches to the Groups tab (which
  > reads `public_groups_list`). No demo store, no local list. The general
  > ranking stays visible to a user with no group, as the Ranking tab itself.
- [x] Group screen — the real wird, the real roster, and the shared finish/undo.
  > **Done 2026-12-10.** The screen reads the real **wird** and the real
  > **members**: today's assignment through `todayWirdProvider` and the day view
  > through `groupDayProvider` (cache-first, with its 2-second coalesced Realtime
  > refresh), mapped by the same `uiTodayWird` / `uiMember` mappers the Today
  > screen uses. Finish and undo go through the same provider as Today — including
  > the offline queue and the «سيُزامَن» state — with the screen's 380ms undo
  > animation kept. The prototype's seeded member list is deleted, and the header
  > counts come from `my_groups_today`. The Ranking tab is `group_leaderboard`
  > through `groupLeaderboardProvider` (server places and scores; the screen never
  > sorts), merged row-by-row with the real roster, with a real error/retry state.
  > The bidder cards are derived only from real `groupBids` rows. Leaving is real:
  > `leave_group` with the busy card and the successor rule (PRD §6.3).
  >
  > **The switches are real (owner's decision, 2026-12-10).** The prototype's
  > `GroupSettingsStore` is replaced by four `groups` columns — encourage,
  > bidding, freeze, ranking — all on by default and enforced by guard triggers on
  > the server, so a disabled feature is refused, not merely hidden, and costs no
  > notification or leaderboard. The Group screen reads them off the group row and
  > hides the disabled feature; the admin settings screen sends one small call per
  > flip. See `supabase/README.md` → *the group's feature switches are real*.
  >
  > **The report target is real:** the form's `userId` is the `group_day_view`
  > `user_id` of the member whose sheet was opened, never a placeholder lookup.
- [x] Group screen — closed the four holes the audit found (2026-12-11).
  > - **Header / khatmah ring:** both now read the watched `groupProvider` row
  >   (mapped through `uiGroup`) instead of the `widget.group` snapshot, so a
  >   write refreshes them; `widget.group` stays only as the not-yet-loaded
  >   fallback.
  > - **Finish time:** `group_day_view` gained one output column,
  >   `finished_at` — the assignment's `completed_at` in the Damascus zone as
  >   `HH24:MI`, null until the member finishes. `UiMember.finishedAt` is now
  >   populated from it, so «أنهى HH:MM» is a server fact and never the phone's
  >   clock. It rides the row the screen already reads (no extra call). Pinned by
  >   `supabase/tests/stage_b1_group_day_view.sql` (7 checks, green live).
  > - **Role chip:** `uiMember()` now maps `GroupMemberDay.isAdmin`, so
  >   «مشرف» shows on any admin member, in the members list and the ranking.
  > - **«حظر»:** the fake local block is deleted. The design's «حظر» is a
  >   *personal notification mute* («لن تصلك إشعاراته بعد الآن»), which has no
  >   backend; the owner chose to remove the button rather than fake it or build
  >   the mute inside this batch. It is recorded under *Future ideas*. «إبلاغ»
  >   (report) remains.
- [x] Wire Create Group — the real server create (name, pages/day, the three
  privacy options, and the wait-for-the-server button).
  > **Status 2026-12-10:** the create runs end-to-end inside the screen now — it
  > waits on its own button («جارٍ الإنشاء…»), calls the server with the right
  > type and join policy, shows its success popup only after the group exists,
  > and hands the real group (id and invite code) to the caller.
- [x] Create Group — the material half (2026-12-11).
  > **The schema and data layer landed first:** `icon_name`, `cover` and
  > `picture_url` on `groups`, `update_group` taking all three (null = leave
  > unchanged), and `uiGroup()` preferring them with the id-hash only as a
  > fallback. Verified live: `supabase/tests/stage_b1_group_identity.sql`, 11
  > checks.
  > **Then the screen:** `MyGroups.create` takes the look and writes it with one
  > `updateGroup` right after the create (the same shape it already used for
  > `joinPolicy`), so the choice survives a restart. The two cover palettes are
  > now one (`kGroupCovers`, the prototype's 8) shared by the picker, the mapper
  > and the admin screen, so every index the picker offers renders as itself. The
  > picture picker is real: a gallery pick uploads through the signed ImageKit
  > path behind a spinner and a dead control, exactly like the Profile avatar. The
  > success popup shows the server's real 6-digit invite code for the
  > private-by-code choice.
- [x] Wire Admin Group Settings — general settings, the feature switches, the
  members, the join requests and the reports.
  > **Done 2026-12-10.** The screen opens with `group_admin_overview` (settings,
  > counts, my limit request, and the decision once it exists) and saves with one
  > `update_group`; the member cap is 2–10 with the reason-required request above
  > it; the two per-group reminders are enforced where they are enqueued; the
  > roster, join requests and reports are the server's, with accept/reject, kick,
  > transfer admin (Members tab), and dismiss/remove/ban; the invite code is
  > minted by the server; the group screen's report form calls `report_member` for
  > real. The four feature switches write through `set_group_settings` on every
  > flip (one small call, no list refetch).
- [x] Admin Settings — the supervision half and the group look (2026-12-11).
  > - **Delete group** calls the real `MyGroups.end` behind the confirm: the row
  >   goes dead with a spinner, the screen closes only after the server answers,
  >   and a refusal says one clean sentence. Members-notified and
  >   read-pages-preserved are the server's behaviour.
  > - **Transfer** now has one implementation: the Supervision sheet is a picker
  >   that hands the chosen member to the Members tab's real `transferAdmin`, so
  >   there is never a second transfer path to drift.
  > - **The picture upload** is real, through the same signed ImageKit path as
  >   Create Group, with a spinner and a dead control while it runs.
  > - **Member-mode leave** calls the real `MyGroups.leave` with the same
  >   wait-for-the-server pattern.
  > - **The icon/colour drafts are saved** with the rest of the settings, in the
  >   one `updateGroup` the General tab already makes.
  > - **Known limitation:** a group that has a picture cannot be reverted to
  >   icon/colour from the screen. `update_group`'s null means "leave unchanged",
  >   so there is no way to clear `picture_url`; rather than ship a remove button
  >   that silently does nothing, the pickers are hidden while a picture is set.
  >   The fix is a clear sentinel on `update_group` — tracked as an open item.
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
- [x] Profile / Settings — the real identity and the real totals.
  > **Done 2026-12-10.** The card shows the real signed-in user: display name,
  > the real Google email, and the Google/uploaded photo through `KhatwaAvatar`,
  > with a camera badge whose picker uploads through the signed `ImageKitService`
  > to `ProfileController.setAvatar`; the last image URL is persisted
  > (`avatarCacheProvider`) so a cold start shows the right picture from the first
  > frame. The name editor is an on-brand dialog writing `profileController.rename`.
  > Pages / points / freezes come from `my_totals` + `my_freeze`, the shown
  > group's personal streak from the day view, and Settings shows the real
  > installed version with the real update flow.
- [x] Profile / Settings — the four holes the audit found (2026-12-11).
  > - **Sign-out** now awaits the real `ProfileController.signOut()`; the row goes
  >   dead with a spinner while the server answers, and the effect plays only
  >   after it returns.
  > - **Delete account** now awaits `ProfileController.deleteAccount()` (the
  >   `delete-account` Edge Function, which transfers group admin first, then
  >   signs out). It no longer claims success: the session ends and the app
  >   returns to Login. One clean sentence on failure.
  > - **The «التنبيهات» switch is gone.** It was local state with no backend; the
  >   switch returns in Stage C, wired to the real local-notification scheduling.
  >   It is a Stage C item, not a hidden feature.
  > - **Statistics is real** (see the box below), so the `statistics` FeatureFlag
  >   field is deleted rather than left off.

- [x] Statistics — a real screen, on real data (2026-12-11).
  > Every number is now a server fact. The hero's pages, points and khatmah
  > progress come from `my_totals`; the streak is the signed-in member's own
  > `personalStreak` from the current group's day view (the same source the
  > Profile card uses, never a client-side recount); freezes are `my_freeze`;
  > and the week/month/all bars, the 28-day heatmap and the consistency figure
  > all come from one `my_stats(180)` read (below). The fabricated `_demo*`
  > constants, the hardcoded series, the invented heatmap and the
  > `placeholder_data.dart` import are gone. It has a real loading state, an
  > honest all-zero state («لا توجد بيانات بعد»), and one clean sentence plus a
  > retry on failure. The badge grid judges each badge by a real number and drops
  > one — the bid badge — that had no real source rather than guessing it. The
  > week labels are the design's own fixed list (Sunday → Friday → «اليوم»), the
  > same one the Today strip uses.
- [x] Wire Login — real Google sign-in.
  > The flow lives in `app_router.dart` `_LoginRoute`: `_signIn()` calls
  > `authRepositoryProvider.signInWithGoogle()`, redirects home when a session
  > already exists or completes, and shows **one** honest Arabic sentence
  > (`l10n.loginFailed`) on failure. `login_screen.dart` is pure presentation and
  > its old "no auth implemented here" comment is stale.
- [ ] Login — verify on a real device: under 10 seconds from tap to signed-in,
  and one clean Arabic sentence each for a cancelled sign-in, a network failure
  and a wrong account. (Code path is real; the device timing and the three
  refusal sentences are what remain.)
- [x] Fix the known seams: `join_group_by_code` must handle the `{ok, pending}` approval response ("waiting for moderator" state); `create_group` must pass the `type` parameter; the `Group` model must carry `join_policy`.
  > All three are done: the `{ok, pending}` answer shows the
  > «بانتظار موافقة المشرف» state in both join paths; `create_group` is called
  > with the real type **and** the join policy the privacy chips mean
  > (`groupTypeAndPolicy` in `ui_mappers.dart`, one shared mapping); and
  > `Group.joinPolicy` is decoded from the row the repository already selected.
- [ ] Delete the demo data for each screen as it is bound. No screen may read
  `placeholder_data.dart` (or `demo_state.dart`) at the end of B.1.

### Exit Criteria for B.1

- Today, Groups, Group, Create Group, Admin Settings, Group Log, Profile, Settings, Statistics and Login all show real data for a real test user in a real group.
- Finish → undo → finish again works, including offline finish syncing after reconnection.
- A full on-device day cycle works: 06:00 wird arrives → finish → midnight streak updates.
- Realtime updates arrive in under 3 seconds (a friend finishing appears without reopening the screen).
- No demo data remains on any B.1 screen.

### B.2 Bidding, points, freeze, encouragement

- [x] The Bids/Points repository + provider.
  > **Done 2026-12-10.** `group_leaderboard` (`fetchLeaderboard` +
  > `groupLeaderboardProvider`), `nudge_member`, the bid set (`place_bid`,
  > `complete_bid`, `cancel_bid`) and the freeze set (`my_freeze`, `buy_freeze`,
  > `use_freeze`) are all wrapped in `PointsRepository` / `GroupRepository` with
  > their providers. **`my_points_balance` was superseded, not skipped:** the
  > Profile card needs the lifetime pages beside the points, so the read is
  > `my_totals()` — both numbers in one row, own rows only (5 live checks), under
  > `myTotalsProvider`. The server contract was verified before any UI was written
  > (`supabase/tests/stage_b2_bids.sql`, 19 checks, all true live).
  >
  > It also settled a design question worth recording: **bidding is a two-step**,
  > and it has to be. Finishing the wird marks the portion done; the bid pages are
  > pages the member still has to read, so `complete_bid` refuses until the wird is
  > finished, and the bid's own `completed_at` is a later moment — which is what
  > `recompute_day_points` anticipates with
  > `greatest(a.completed_at, b.completed_at)` as `finished_at`.
- [x] Wire bidding on Today and in the Group screen: bid sheet (one counter + one summary line + one confirm button), gold "bid and finished" badge vs dashed "bid but not yet finished" badge next to the name, "مزايدو اليوم" row under the wird (collapsing after the first three, no progress bar). A bid counts only if finished; the bidder's personal pointer advances past bid pages.
  > **Done 2026-12-10** (the today-face visibility is B.1's bidding box, which
  > removes the `FeatureFlags.bidding` gate). `group_bids` is the one read behind
  > the bidders row and every badge, so both states are real — including
  > «مزايد ولم يُنهِ», which the leaderboard cannot express because it counts
  > completed bids only. The sheet writes through `place_bid` (and `cancel_bid`
  > while the bid is still uncounted), and **one** implementation of it is shared
  > by the Today and group screens. The second step is its own control
  > («أنهيت المزايدة» → `complete_bid`), because the bid pages are pages the
  > member still has to read: it is what advances their own pointer past the bid
  > pages and what makes the pages count. Both controls go dead and say they are
  > working until the server answers, and a refusal keeps the sheet's numbers on
  > screen with one clean sentence.
- [x] Wire freeze: small icon with counter on the wird card, accordion details (how to earn / how to use / this group's details), buy (70 points, one per month, one stored) and use (before midnight only, protects personal and group streak).
  > **Done 2026-12-10.** The chip's counter and progress are `my_freeze`'s real
  > balance capped at the real price, and the protected-today state comes from the
  > assignment's own `status = 'frozen'`. Using it runs the confirm, then a busy
  > card, then the ice overlay — and buying is offered **only** when the server
  > would accept it (`can_buy`: 70 points and none bought this month), with its
  > own spinner and in-place refusal. Both actions invalidate the freeze and the
  > day, so what the chip shows afterwards is the server's answer.
- [x] Wire encouragement («شجّعه») — the write and the server rules.
  > The button calls `nudge_member`; the 2-a-day limit per sender→recipient, the
  > non-member refusal and the queued notification are all server-side, and the
  > heart fires only on an accepted nudge, never a refused one.
- [x] Encouragement — the button-state half (2026-12-11).
  > `group_day_view` gained `nudges_today`: the caller's nudge count for that
  > member today (0 when never), counted exactly as `nudge_member` does. It rides
  > the roster read the screen already makes, so a used-up sender sees «شجّعته»
  > before the tap instead of learning the 2-a-day limit from a refusal.
  > **A security change came with it, and was handled deliberately:** those rows
  > belong to the recipient, whose RLS a member may not read, so the function
  > became `SECURITY DEFINER` and took over the boundary RLS used to give it —
  > `is_group_member(p_group)` in its `where` clause, `search_path` still pinned
  > to `''`, grants re-issued. A non-member (and a privileged caller with no JWT
  > identity) now sees zero rows; the suite pins that. Verified live:
  > `stage_b1_group_day_view` 11 checks, `stage_b2_bids` 19,
  > `phase_1_8_trust_surface` 13, `stage_b_group_streak` 10 — all green.
  > The group screen's member sheet and members tab had **never** called the
  > server for a nudge (they only added to a session set); they now do, so the
  > heart fires only on an accepted nudge, like Today. A finished member is never
  > offered encouragement.
- [x] Wire Ranking — the group ranking and its real controls.
  > `group_leaderboard` is wired through `fetchLeaderboard` +
  > `groupLeaderboardProvider` and mapped by `uiLeaderboard`: the server's place
  > is the order and its points are the score, so the screen never sorts or scores
  > — the prototype's `_kMemberPages` map and its `sortedRanking` call are gone.
  > The period filter (`day` / `week` / `month`) is passed straight to the RPC, the
  > podium is built from the top three real entries, and «أنت» is driven by
  > `LeaderboardRow.isMe`. It is **one** small call per open; D.1 moves it to the
  > precomputed table.
- [ ] Ranking — the two honest gaps:
  - [x] the standalone Ranking screen now passes the real roster — it watches the
    same `groupDayProvider` + `groupBidsProvider` the Group screen uses (through a
    new `uiRoster` mapper), so every row carries the member's real personal streak
    and today's bid badge instead of the mapper's synthetic `0`.
  - [x] the general / cross-group ranking has no server source and **stays
    honestly empty** — a documented decision, not a demo row (the screen shows
    «soon», and no source is invented in this batch).
- [x] Wire the Profile to lifetime points, never today's.
  > Done with `my_totals` (above): the card's pages, points and freezes are the
  > real lifetime values.
- [ ] The member sheet and Statistics show **total** points, never today's:
  - [ ] the member sheet's own row shows a lifetime total when the server can
    give one and «—» when it cannot — never a `0` that reads as "measured zero";
  - [x] the Statistics screen reads real data (`my_totals`, `my_stats`, the real
    heatmap series) — done above.

- [x] `my_stats` — the one read behind Statistics.
  > **Done 2026-12-11.** `my_stats(days)` returns one row per Damascus day,
  > oldest first, `days` clamped to 1..366 (default 180), for **every** group the
  > caller belongs to: that day's status, `pages_read`, `points` and whether a
  > freeze protected it. `SECURITY DEFINER` filtered on `auth.uid()` because
  > `points_ledger` is private; `source = 'freeze_purchase'` rows are excluded
  > because a purchase is not reading. A day with no assignment reads
  > `none / 0 / 0 / false`, never a gap. **Cost:** one read of at most 366 of the
  > caller's own rows, once per Statistics open. Pinned by
  > `supabase/tests/stage_b1_my_stats.sql` (12 checks, green live).

### Exit Criteria for B.2

- A bid placed, finished and counted end-to-end; an unfinished bid shows the dashed badge and does not count.
- Freeze buy/use works and protects the streak; encouragement respects the 2-per-day limit.
- Ranking shows real daily/weekly/monthly points with no calculation explanation anywhere.

### B.3 Public groups, reports, bans, join approval

- [x] The repository + provider for the wrapped set: `public_groups_list`,
  `join_public_group`, `set_join_policy`, `group_join_requests`,
  `approve_join_request`, `reject_join_request`, `report_member`, `group_reports`,
  `review_report`, `kick_member`, `ban_member`, `unban_member`, `my_app_admin`.
  > All wrapped in `GroupRepository` / `AppAdminRepository` with their providers
  > (a few are called straight off the repository provider by their screen, which
  > is the same layer).
- [x] B.3 wrappers: `cancel_join_request` and `my_join_requests` are in.
  `admin_ban_user` / `admin_ban_ip` stay **deliberately unwrapped**: the
  app-admin panel shows only member-limit requests (a decision, not an omission),
  so a Dart wrapper would be dead code with no caller.
- [x] Wire public-groups discovery: real cards with member counts, full flag,
  is-member flag, join button; public/private conversion works without members
  leaving.
  > **Done 2026-12-10.** `publicGroupsProvider` → `public_groups_list`, one small
  > paged call for the whole page; each card carries the server's `is_member` /
  > `is_full` / member count, «انضم» joins through `join_public_group`, «عضو»
  > opens the real group, and «ممتلئة» is the server's own answer. Verified live:
  > `supabase/tests/stage_b_public_groups.sql`, 15 checks. The public/private
  > conversion itself is `update_group` (Admin Settings' privacy), covered there.
- [x] Wire the admin's half of join approval: the pending-request list with
  approve / reject, and the requester's «بانتظار موافقة المشرف» state.
  > The admin list is `group_join_requests` through `adminJoinRequestsProvider`
  > with `approve_join_request` / `reject_join_request`; the requester's waiting
  > state is shown by both join paths when the server answers
  > `{ok, pending}`, and the server carries the «how long ago» (`minutes_ago` /
  > `day_offset`) that the list shows.
- [x] Join approval — the requester's own view (2026-12-11).
  > `my_join_requests` and `cancel_join_request` are wrapped
  > (`fetchMyJoinRequests` / `cancelJoinRequest`) and exposed through
  > `myJoinRequestsProvider`. The design has no "my requests" screen, so nothing
  > was invented: the Groups tab's card carries a «بانتظار الموافقة» pill for a
  > group the caller is waiting on (from the server row, not a local flag), and
  > tapping it opens a small waiting sheet whose «إلغاء الطلب» calls the server
  > with the button dead and a spinner («جارٍ الإلغاء…») until it answers, then
  > re-reads. The join-by-code waiting state offers the same. One small read on
  > the tab, never one per card.
- [x] Wire reporting: report form (reason dropdown with 9 reasons + "أخرى" last, details optional except for "أخرى", no name field), one report per person per day; the group admin reviews and acts (kick vs ban — a banned member cannot return with the same code or from the public list). **No escalation:** a report stays inside its group.
- [x] Wire the Supervision tab: reports list, join requests, member management.

### Exit Criteria for B.3

- A public group can be discovered and joined; a private approval group shows the pending flow end-to-end.
- A report can be filed, reviewed and acted on (kick and ban both verified, including ban blocking rejoin).

### B.4 Khatmah, backlog, certificate

- [x] Khatmah — the data path.
  > **Done 2026-12-10.** The group model carries the round itself
  > (`khatmah_number`, `khatmah_started_at`), so the khatmah card shows real
  > numbers *and* which round the group is reading («الختمة 2»). `group_khatmahs`
  > is readable through a `Khatmah` model and the `khatmahs(group)` provider, and
  > `restart_khatmah` is on `MyGroups` (the admin restart re-reads the group and
  > the archive, because the server archives the finished round when it settles
  > it).
- [ ] Khatmah — the screens:
  - [x] the archive list UI (2026-12-11): a collapsible «الحلقات السابقة» section
    inside the khatmah card, reading `khatmahs(group)` **only when open**, with
    honest empty/loading/error states and the admin restart (shown only when the
    round is complete — exactly when the server accepts it — with a confirm and
    the wait-for-the-server pattern). Every number on the card now comes from the
    group's own pointer, not the member's wird end.
  - [x] the 10-pages-left heads-up (2026-12-11): real server signal, verified
    live — \`settle_khatmah\` queues ONE \`khatmah_approaching\` per current member
    when the group's pointer is within ten pages of the end, and the sender
    renders it («بقي القليل على الختمة» / «بقيت {remaining} صفحات في «{group}»
    حتى تكتمل الختمة.»). The boundary and the payload are pinned by the new
    \`supabase/tests/stage_b4_khatmah_heads_up.sql\` (6 checks, green live): eleven
    pages left sends nothing, ten sends one per member with nothing archived, a
    repeated run cannot repeat it, the payload carries the real pages left and
    the group's name (the very fields the sentence fills), one page left is still
    a heads-up, and page 604 closes the round, archives it, and swaps in the
    finish notice. The card shows the same fact in-app as «N صفحة متبقية».
  - [x] the completion celebration (2026-12-11): the design's own confetti
    overlay, extracted from the create screen into a shared
    `KhatwaCelebration` (that screen is unchanged), shown on the group screen
    when the SERVER's own state says the round is complete (the group's pointer
    at 604 — never the member's own wird), once per round per device (a tiny
    `SharedPreferences` store; the durable record stays the server's
    `khatmah_finished` notification). It never fires on a failed read, and the
    copy matches the inbox's own wording so the two agree. The icon is a
    parameter, so the khatmah shows a mushaf and create keeps its users icon.
  - [x] end group wired to `end_group` (the admin delete-group action, done in
    B.1's Admin Settings pass).
- [x] Wire the daily backlog labels (2026-12-11).
  > `due_start_page` / `due_end_page` are mapped into `DailyAssignment` and
  > carried to the Today card, which labels the range «متأخرات» / «وِرد اليوم» /
  > «متقدّم» from the server's own due range and the group's live page — never a
  > client-side page recount. No new call: `my_today_assignment` returns
  > `setof daily_assignments` (its `select a.*` already carried the two columns
  > Phase 6b added), so the only change is that the app reads them. Owed pages
  > still earn no points, which the points ledger already decides.
- [x] Build the certificate drawing (2026-12-11).
  > - **The payload** is now decoded: `Khatmah.certificate` carries
  >   `KhatmahCertificate` (group, round, pages, pages per day, the date range, the
  >   member count and every member with their pages — including members who have
  >   since left). An empty `{}` payload decodes to null, so an old round without
  >   one cannot be mistaken for a real certificate.
  > - **Drawn natively** in `lib/ui/screens/khatmah/certificate_sheet.dart` with
  >   the app's own tokens and bundled font only — emerald/gold, the round number,
  >   the group name, the period, a three-fact strip and the member list.
  > - **A real shareable image.** A `RepaintBoundary` is captured with
  >   `toImage`, then exported as PNG: shared through `share_plus`, and saved as a
  >   real file in the app's own documents directory (`path_provider`). The
  >   crispness is 3x but *derived from the drawn size* and capped at the GPU's
  >   texture limit: a 50-member certificate at a flat 3x would exceed it and the
  >   capture would fail, and a failed capture is worse than a smaller real image.
  >   No gallery plugin is bundled and none was added: the app saves the file and
  >   the share sheet is how it reaches the gallery — the saved sentence says
  >   exactly that.
  > - **Honest states.** An empty payload shows one clean sentence instead of an
  >   empty certificate; both export controls go dead with «جارٍ تجهيز الشهادة…»
  >   until the work is done; a failure says one clean sentence.
  > - **Dates** come only from the server's `started_day`/`finished_day`. The
  >   Hijri range is attempted through `intl` inside a try/catch with an extra
  >   year-equality guard, so a fallback can never mislabel a Gregorian date as
  >   Hijri; if the calendar data is unavailable the certificate shows the
  >   Gregorian range alone. Arabic is Modern Standard; ~16 new keys in both arb
  >   files.
- [x] Remove the demo layer entirely: both files are deleted and no code imports
  them (2026-12-11).
  > `placeholder_data.dart` had four importers when this stage began
  > (`app_router`, `statistics`, `mushaf` and `khatwa_widgets` through its
  > `ui_models` re-export); each was rewired to real providers or a direct
  > `ui_models` import before the file went, so nothing was deleted out from under
  > a screen. `demo_state.dart` had none. A repo-wide grep for both paths and for
  > every symbol they defined returns nothing. AGENTS.md now states that the demo
  > layer is gone and must not be reintroduced.
- [ ] Admin settings: every tab real (name, pages, privacy, members, supervision).
  > **Partly done 2026-12-10.** The screen opens with `group_admin_overview` and
  > saves with one `update_group`; the cap is 2–10 with the reason-required
  > request; the roster, join requests and reports are the server's; the feature
  > switches are real; and the report form calls `report_member`.
  > **Removed rather than faked:** the Support feature (two tables, eight
  > functions, the tab, the providers, the models and the l10n) and report
  > escalation — a report stays inside its group; this is a cost reduction.
  > **Still open:** supervision's delete-group / transfer and the group-picture
  > upload (see the B.1 Admin Settings box) — so this box stays unchecked until
  > those are real.

- [x] App admin: an in-app panel for `is_app_admin`, gated on the server flag,
  showing only member-limit requests.
  > **Done 2026-12-10.** The app admin types the exact final cap (it may differ
  > from the request) plus an optional note, or rejects with a **required**
  > reason. Approving moves `groups.max_members` at once and notifies **the
  > group's admins only**; a rejection notifies them with the reason. Members are
  > never told either way. Each card also opens the group's earlier requests (one
  > indexed read, only when the card is opened). Verified live: 21 + 9 checks,
  > plus the end-to-end join test (10/10 refused → approve 15 → the same join
  > succeeds, 11/15).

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

- [x] The demo layer is deleted and nothing imports it.
- [x] Every screen shows real data; no placeholder values remain anywhere
  (verified by a repo-wide grep for both deleted paths and every symbol they
  defined, and by the live suite set: **360 checks, 0 failing**, 22 suites).
- [x] Verification is green on GitHub Actions.
- [ ] On-device checks that a screen cannot prove (honest gaps, not claims):
  the full day cycle (06:00 wird → finish → midnight streaks), Realtime
  arriving in under 3 seconds, Login in under 10 seconds with the three
  refusal sentences, and 3+ Android screen sizes. These need a real device.

**B.4 is done** (2026-12-11): the khatmah archive list UI and the admin restart,
the certificate drawing, the completion celebration, and the 10-pages-left
heads-up — each verified (the heads-up and the archive by live SQL, the
certificate and the celebration by the analyzer and the repo's own rules). What
remains for Stage B as a whole is only what a screen cannot prove: the four
on-device checks above, and the two recorded gaps in
`docs/stage-b-live-data.md` → *Still open* (a group picture cannot be cleared,
and the Login timing check).

---

## Stage C: Notifications

- [x] Implement **local notifications** for the fixed reminders (2026-12-11).
  > **The device owns all three now.** The member picks الصباح / بعد الظهر / المساء
  > per group (06:00 / 16:00 / 22:00 Damascus by default) on «تذكيرات الورد», and
  > `ReminderService` schedules them locally: Damascus wall-clock instants (the
  > app's only time authority), exact alarms where the OS allows them and inexact
  > otherwise (with the screen saying which), a stable FNV-1a id per
  > `(group, slot)` so an alarm is never orphaned, and an idempotent reschedule on
  > every launch plus the boot receiver after a reboot. Finishing the wird silences
  > today's afternoon and evening and remembers it for the day, so the launch
  > reschedule cannot re-arm what it silenced; the morning reminder the member
  > asked for still fires; undoing re-arms only slots still ahead. An out-of-band
  > stored time is clamped to its band (the 06:00 floor) and the screen is told.
  > The server's own 16:00/22:00 reminders, `enqueue_reminder_notifications` and
  > `groups.remind_afternoon`/`remind_evening` were **removed** for this: two
  > reminders is not a setting to keep in two places. The 06:00 wird is not a
  > reminder — it is the day being handed out — and is unchanged.
  > The Android side lands in `tool/patch_android_release.py` (boot permission,
  > exact-alarm permission, wake lock, vibrate, the plugin's two receivers, core
  > library desugaring), because CI's analyze cannot see the generated `android/`.
  > **Device-only checks remain**, listed in `docs/stage-c-notifications.md`.
- [x] Keep server-side notifications for things only the server can know
  (2026-12-11).
  > Everything in that list is real, and the two that did not exist were added:
  > `achievement` (personal streaks of 7, 30 and 100 days) and
  > `weekly_summary`. Both ride the existing 00:00 Damascus job — no new schedule —
  > and both are governed by the member's «السلسلة» switch. The weekly summary is
  > **one row per member per week, never one per group**, and it is delivered
  > **in-app only** (no FCM): that lets the text be a whole week long, and it costs
  > no push quota at all. The milestones are personal and told once per member per
  > milestone, ever, at the highest milestone reached and not yet told. Nothing
  > goes to the group: a group-wide achievement push is news about one person sent
  > to ten.
- [x] Cap friend-finished push (2026-12-11): FCM only for the **first 3
  finishers per group per day**; the rest appear in-app only.
  > `notifications_log` gained `push_enabled` (default true, so every other kind is
  > untouched). `enqueue_friend_finished` counts the finishers ahead of this one and
  > writes the tail with `push_enabled = false`; `send-notifications` (v12)
  > **renders those rows and marks them sent without calling FCM**, so they still
  > reach the inbox and the bell — only the interruption is gone. That path runs
  > before the Firebase secret is read, so an in-app notice lands even when the push
  > channel does not. **No digest was built**: it is deferred below, by the product
  > owner's decision.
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
- [x] Enforce the encouragement limits and the notification dedupe keys
  (2026-12-11).
  > The limit is now **one per sender per recipient per Damascus day** and **five
  > received per recipient per group per day**, with a third refusal for a recipient
  > who turned «التشجيعات» off — each with its own name (`already_nudged_today`,
  > `recipient_daily_limit`, `recipient_muted`) and the product owner's own
  > sentence in the app. `group_day_view` carries the recipient's switch as
  > `can_nudge`, read in the same pass as `nudges_today`, so the button can show
  > that a member is not taking encouragement before it is tapped. Every dedupe key
  > was audited against the rule "at most once per (recipient, kind, subject, day)":
  > `friend_bid` was the one that broke it — it carried the bid's page count, so
  > raising a bid announced the same friend's bid twice — and its key is now the
  > bidder's day, group and user.
- [ ] Verify on device (cannot be ticked from CI — the exact list, thirteen items,
  is in `docs/stage-c-notifications.md`): a reminder set a few minutes ahead
  arrives ±1 minute with the screen off; it survives a reboot and an OTA patch;
  three groups × three reminders all fire; the three encouragement sentences; each
  switch really stopping its kind while warnings and announcements still arrive;
  the friend-finished push stopping after the third; a timezone change landing at
  the Damascus time; the weekly summary appearing in the sheet and never as a push;
  and **Realtime under 3 seconds** (Part 9).
  > **Realtime is NOT verified**: there is no device in this checkout. If it
  > exceeds 3 seconds on a phone it is a real issue to log, not something to paper
  > over.

### Exit Criteria for Stage C

- All fixed reminders arrive as local notifications with the phone offline.
  **Code-complete and device-pending** (see the list above).
- Friend-finished push stops after the third finisher of the day in a group —
  **done and SQL-verified**; the device check is the push not arriving for the
  fourth.
- The notifications sheet shows real notifications, with the server's own unread
  count and real mark-read — **done and verified** (16 checks).
  > **Corrected against the plan:** the third criterion used to say "opens the
  > right screen per notification". The approved design marks a row read on tap
  > instead (`renderNotifs`), which is what the sheet does. Deep-linking would need
  > a destination per kind; it stays a small follow-up, and the row already keeps
  > its `group_id` so it needs no new read.
- Six real switches on «الإشعارات», enforced where the server queues a
  notification — **done and verified** (25 new checks across four suites).
- The encouragement limits (1/sender, 5/recipient per group per day) and the mute
  — **done and verified**.

### Stage C status

| Step | Done | Remaining |
| --- | --- | --- |
| C.1 preferences + enforcement | 100% | — |
| C.2 reminders go local | ~95% | the on-device checks (timing, reboot, OTA patch, timezone) |
| C.3 the two new kinds | 100% | — |
| C.4 the friend-finished cap | 100% | — |
| C.5 the screens | 100% | the three encouragement sentences on a phone |
| C.6 Realtime < 3s | 0% | **a device** — logged, not ticked |

---

## Stage D: Free-tier fixes, admin dashboard, per-group limit override

> These fixes were approved by the owner on 2026-12-09. They protect the free tier as the user count grows. Current live usage is tiny (15.9 MB / 500 MB, 5 MAU), so this stage is about building the guards now, not about an emergency.
>
> **Audit verdict:** the plan is already good, but three of its six safety gauges are blind. The biggest cost is the `friend_finished` fan-out — it is quadratic: every finish sends a push to every other member. At 100 users it is fine for years; at 500 users it lasts about 2 years only if these fixes are applied.

### D.1 Free-tier consumption — how to measure it and how to fix it

- [ ] Instrument all six usage metrics (database, egress, Realtime messages, Edge invocations, storage, MAU) into `record_daily_usage`, so the 70% alert / 90% auto-pause can fire for every metric. Fix the `edge_invocations` mapping (currently a proxy, not the real count).
- [x] Build the precomputed leaderboard table (written once by the midnight job — day/week/month rows); `group_leaderboard()` becomes a plain read of it. Never compute the ranking live per request.
  > Done the useful half: `leaderboard_days` holds one row per member per day,
  > written by the same statement that writes the ledger, and `group_leaderboard`
  > reads it (day, week and month are aggregates over it). Not written by the
  > midnight job — it is kept current at completion time, which is what makes
  > today's board right without a per-request compute.
- [x] Make `recompute_day_points` incremental: update only the finishing user's ledger row instead of deleting and re-inserting the whole group-day; enqueue `freeze_available` only when a user's balance actually crosses 70.
  > Done, and stronger than the line asked: it writes only the rows whose values
  > changed (`is distinct from`), prunes the ones that no longer belong, and
  > enqueues `freeze_available` for exactly the members it touched. The live suite
  > proves it — a second recompute of the same day leaves the ledger row's identity
  > unchanged.
- [ ] Archive old rows automatically: monthly job moving `daily_assignments` / `completions` / `points_ledger` older than 12 months to an archive table; shorten the notification window from 60 to 30 days automatically when the database passes 60%.
- [ ] Dispatcher: from 96 runs a day to about 8 (06:00, 16:00, 22:00 plus hourly catch-up); run `prune_notifications` once a day, not on every run. Coalesce pokes (at most one per minute).
- [ ] Rate-limit the expensive read RPCs per user per minute (`group_leaderboard`, `public_groups_list`, `group_day_view`); cache-first in the client; never prefetch all groups' day views.
- [ ] Add a cached `member_count` column on `groups` (maintained by trigger); the public-groups list reads it instead of three subqueries per row. Add retention/pruning for `code_attempts` / `reports` (e.g. 90 days) and verify `device_tokens` registers once per device.
  > **Partly done (2026-12-11):** `groups.member_count` exists, is maintained by a
  > trigger on memberships, is used by the dashboard's group list and request
  > cards, and `public_groups_list.is_full` already reads `max_members`. Still
  > open from this line: retention/pruning for `code_attempts` / `reports`, and
  > the once-per-device `device_tokens` check.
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
- [x] View all groups: paginated list, 20–50 per page, with name, member count, pages per day, khatmah progress, admin name. Reading only from aggregates — `usage_daily`, `daily_stats`, `usage_alerts` and a new daily `admin_stats` rollup — never full-table reads. No live "all groups realtime" feed.
  > `admin_groups_list(search, limit, offset)` — server-side search, 20 per page,
  > name, owner, member count against the ceiling, wird, visibility and khatmah
  > progress, read from `groups` plus at most one profile join per page.
- [x] View all users: paginated list, 20–50 per page, with name, groups, total pages read, streak, join date. Same aggregate-only rule.
  > `admin_users_list(search, limit, offset)` — server-side search on name or
  > email, 20 per page, with the group count and page total computed for that page
  > only, plus the banned flag.
- [x] Edit a group: change name, picture, pages per day, privacy, join policy. Open / change a group as the admin.
  > **Superseded by the approved design (2026-12-11).** The dashboard deliberately
  > does not edit another group's settings — the owner's spec keeps the name, wird
  > and privacy with the group's own admin, and gives the app admin three powers
  > instead: open the group, set its member limit, delete it. See the "Non-goals"
  > section of the dashboard write-up in `docs/stage-d-admin-surface.md`.
- [x] Per-group member-limit override: default stays 10, never remove the limit entirely. The admin can raise the limit for one group (e.g. a public group or a teacher's group with students). `public_groups_list.is_full` must read the per-group limit, not a hardcoded 10.
  > `admin_set_group_limit(group, limit)` — 2–50, never below the member count, the
  > limit is never removed, and it returns the settled numbers so the card updates
  > in place. The request path (`review_member_limit_request`) remains the way a
  > group asks for one.
- [ ] Fan-out rule for raised limits — up to 20 members: notifications as-is; 21–50 members: turn off FCM friend-finished for that group (Realtime / digest only); over 50 members: also turn off FCM friend-bid, ranking from the precomputed table only.
  > **Not done.** The fan-out rule (turn FCM friend-finished off at 21–50 members,
  > and more above 50) is a notification-cost decision that the approved dashboard
  > design does not include, and the group ceiling is 50, so the "over 50" arm is
  > unreachable today. Left open on purpose, with the note here rather than a
  > silent skip.
- [x] Handle reports sent by group admins: there is no report queue — a report stays inside its group (decided 2026-12-10). The app admin's only group-facing queue is member-limit requests, which is built (see the Stage D note).
  > Already true, and unchanged: there is no report queue and no escalation. The
  > app admin's only group-facing queue is member-limit requests.
- [x] Ban accounts and IPs: `admin_ban_user`, `admin_ban_ip`, unban, and verify a banned account / IP cannot join or log in.
  > `admin_ban_phone_ip(user, reason)` bans the account **and** every address it was
  > seen at, in one action; `admin_unban_phone_ip(user)` lifts both. The address is
  > captured when the device registers (the sign-in path sees the request IP) and is
  > never returned to a client or drawn on a card. A banned account or address is
  > refused at that same entry point. Live: one ban covers the account and its
  > address together, and the unban lifts both.
- [x] App statistics: users, groups, pages read, usage (the six metrics), daily / weekly / monthly. From the `admin_stats` rollup only.
  > `admin_stats` is **one row**: users/groups/khatmahs are cheap counters moved by
  > triggers, pages are recomputed nightly (and once at migration time). The
  > dashboard reads that row and nothing else. The six free-tier usage metrics and
  > the daily/weekly/monthly breakdown are **not** part of the approved design and
  > stay open in D.1.
- [ ] Run a real `pg_dump` / restore check (`tool/backup_db.sh` + `restore_check.sh`).
  > Still owner-side: it needs a machine with `pg_dump` and somewhere to restore
  > into. Unchanged by this pass.

### Exit Criteria for D.2

- The admin dashboard works for the owner only, with paginated aggregate reads.
- A group with a raised limit follows the fan-out rule (verified at 21–50 and over 50).
- Reports can be handled end-to-end; bans work for accounts and IPs.

---

### D.3 Group roles — an owner, admins, and members

- [x] Schema: `group_members.role` becomes `owner | admin | member`, with
  exactly one owner per group and `groups.admin_id` kept equal to the owner
  row (2026-12-11).
  > A partial unique index caps the owner at one; two triggers keep the pointer
  > and the `role = 'owner'` row the same fact in both directions, and hand a
  > group that loses its owner to its oldest member. Migration
  > `20261211150000_stage_d_group_roles.sql`; the backfill turned each group's
  > current `admin_id` into its owner (the roster tables were empty).
- [x] Permissions: `is_group_admin` is `role in ('owner','admin')` and the new
  `is_group_owner` is `role = 'owner'` (2026-12-11).
  > Everything already gated on `is_group_admin` (settings, joins, reports,
  > warnings, announcements, end/restart khatmah, limit requests) therefore
  > works for an owner unchanged.
- [x] Actions: `promote_admin`, `demote_admin`, `transfer_ownership`, owner-only,
  plus one shared removal rule (2026-12-11).
  > An admin may remove a plain member; only the owner may remove an admin; the
  > owner is never removable and hands the group over or leaves. `delete_group`
  > is owner-only; `end_group` stays an admin power. `transfer_admin` survives
  > as an alias of `transfer_ownership` so an older build still works — and now
  > requires the owner like the rest.
- [x] App: role pills, and controls that follow the caller's role (2026-12-11).
  > «المالك» and «مشرف» pills next to names (members, ranking, member sheet, the
  > admin roster), the caller's gate read from the roster's `role` instead of
  > `admin_id`, and split handlers: the owner promotes/demotes/hands over, an
  > admin gets «إزالة» for plain members only — the server refuses the rest, and
  > every new refusal has its own sentence.
- [x] Live verification (2026-12-11).
  > `supabase/tests/stage_d_group_roles.sql` — **26 checks, 0 failing**, run
  > against the project: the creator owns the new group, exactly one owner per
  > group, the role domain, promote/demote, the removal rules both ways, the
  > owner's kick, warnings, the roster order, the three-group ceiling counting
  > owned groups, the hand-over, a refused second owner row, and the owner
  > leaving handing the group on.
- [ ] Verify on a device: two admins see each other's pills, the owner's
  promote/demote/hand-over confirm and settle, an admin sees no leadership
  control, and a refusal says its own sentence.

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Role domain + one owner per group | 100% | — |
| Predicates (`is_group_admin` / `is_group_owner`) | 100% | — |
| Leadership RPCs + removal rules | 100% | — |
| App badges + role-aware controls | 100% | — |
| Live verification (26 checks) | 100% | — |
| Device pass | 0% | **a device** |

---
### D.4 The app-admin dashboard and its cost guards (2026-12-11)

The owner's design specification, implemented as written: five sections behind a
revealed menu, four headline numbers, groups with a member-limit override, users
with one phone+IP ban, the member-limit queue with previews, and one broadcast to
everyone on one channel.

- [x] Cost guards (2026-12-11).
  > `groups.member_count` (trigger-maintained); `admin_stats` (one row, cheap
  > counters + a nightly recompute at 00:15 Damascus); `recompute_day_points`
  > rewritten to touch only what changed; `leaderboard_days` as the precomputed
  > rollup `group_leaderboard` reads; `register_device` captures the caller's
  > address for the ban and refuses a blocked account or address. Migration
  > `20261211160000_stage_d2_admin_dashboard.sql`.
- [x] The dashboard's server surface (2026-12-11).
  > `admin_stats_get`, `admin_groups_list`, `admin_group_members`,
  > `admin_users_list`, `admin_set_group_limit`, `admin_delete_group`,
  > `admin_ban_phone_ip`, `admin_unban_phone_ip`, `admin_broadcast`,
  > `my_popup_notifications`. Every one opens with the `forbidden` guard, every
  > table stays revoked from `anon`/`authenticated`, and every decision appends to
  > `app_admin_actions` (its vocabulary widened for the new actions).
- [x] The app (2026-12-11).
  > `lib/ui/screens/app_admin/` rebuilt as the dashboard (the old one-card panel is
  > deleted, not left beside it); the entry row still server-gated; the role, group
  > and user models; the repository and providers; `AnnouncementGate` + the popup
  > for in-app announcements, read once per app entry; 114 new Arabic strings.
- [x] Live verification (2026-12-11).
  > `supabase/tests/stage_d2_admin_dashboard.sql` — **29 checks, 0 failing**, run
  > against the project, cleaning up after itself (it also proved the recompute is
  > incremental, which the old delete-and-reinsert could not have passed).
- [ ] Redeploy `send-notifications` (owner step).
  > The source now carries the `app_broadcast_push` and `group_deleted` render
  > cases, but the deployed function is the old one until it is pushed. In-app
  > broadcasts are unaffected (they never reach FCM); a **push** broadcast needs
  > this before it goes out.
- [ ] Device pass: the eight checks listed in `docs/stage-d-admin-surface.md`
  (menu motion, search pause, in-place limit update, ban both ways, request
  previews, broadcast on both channels, the popup shown exactly once).

### D.5 Cost tiers, the balanced formula, and the global board (2026-12-11)

- [x] The ceiling is 300 (column, override, request, review), and the dashboard's
  stepper reaches it.
- [x] The push tiers, in one server function: friend-finished (top three in
  1–30, none at 31+) and bids (all in 1–10, the day's first three above it, none
  from the fourth). Protected kinds are never tiered.
- [x] Realtime steps aside above 30 members; the ranking's manual refresh (pull)
  is the replacement.
- [x] The formula: 10 a page, +30 before noon, +50 for a completed bid, 0
  backlog; `finish_rank` is a fact, not points.
- [x] `global_points_days` + `global_totals` + `get_global_leaderboard` with the
  three sorts (all-time points, all-time khatmahs, periodic points) and
  `my_global_rank`; the ranking's general scope is now the real app-wide board,
  with the sub-filter shown only for periodic activity.
- [x] «الختمات المكتملة» on the profile (self and others) from `khatmah_members`.
- [x] Ranking UI: rows open a read-only profile; the nudge is offered inside a
  group and **not drawn** on the app-wide board.
- [x] Live proof: `supabase/tests/stage_d3_tiers_ranking.sql` — 33 checks, 0
  failing (ceiling, both bid tiers, both friend-finished tiers, the four formula
  cases, the cross-group aggregate, the two cheap plans, the khatmah count and
  its guard, and the three sorts' ordering).
- [x] `send-notifications` redeployed — **v13**, single `index.ts`,
  `verify_jwt: false`, and byte-for-byte the committed source (21,952 bytes,
  same FNV-1a), so a *push* broadcast now carries the app admin's own title and
  body. In-app broadcasts and every decision announcement were unaffected either
  way, because their copy is written server-side at insert time.
- [x] Released as **1.2.3+31** — `Khatwa.apk` + `update.json` on the `v1.2.3`
  release, all three catalog tiers in sync (GitHub Releases, the committed
  `updates/update.json`, the `app_catalogs` row), and **OTA health: OK**. Two
  build fixes were needed on the way, both in generated-project territory: the
  `android/` project now gets `compileSdk = 37` from
  `tool/patch_android_release.py` (a fresh `pub get` resolves
  `flutter_local_notifications` / `androidx.core` 1.19, which require 37 while
  Flutter's default is 36), and that new step had to import `pathlib`.
- [ ] Device pass for this batch (see `docs/ranking-and-tiers.md`).

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Tiers (wird + bids), server-enforced | 100% | — |
| Balanced formula + rollups | 100% | — |
| Global board (3 sorts) + profile khatmahs | 100% | — |
| Realtime gate at 30 members + manual refresh | 100% | — |
| Live verification (33 checks) | 100% | — |
| Function redeploy (`send-notifications` v13) | 100% | — |
| Release 1.2.3+31 (APK + OTA host, OTA health OK) | 100% | — |
| Device pass | 0% | **a device** |

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Cost guards (stats, member count, incremental recompute, rollup) | 100% | — |
| Dashboard RPCs + guards + audit | 100% | — |
| Dashboard UI (shell, five sections, cards, sheets) | 100% | — |
| In-app announcements (popup once per entry) | 100% | — |
| Live verification (29 checks) | 100% | — |
| Device pass | 0% | **a device** |
| Fan-out rule at 21+ members | 0% | a cost decision, still open in D.1 |

---

## Stage E: Mushaf — solve the big size, on-demand download

> **Updated 2026-12-11 — what was actually built.** The mushaf is no longer 604
> fonts: it is 604 printed **page images** that the app downloads and keeps, with
> **one PNG reader** behind every entry point. `FULL_MUSHAF_BUILD`, the build-time
> font fetch and the vendored Quran text are gone; the implementation record,
> the download and cache rules and the device checklist are in
> `docs/mushaf-reader.md`. The older framing below (one QCF font per page) is kept
> because it is what the stage was planned against.

> **Problem:** the full Quran is 604 pages, one QCF font per page, about 150 MB as TTF (about 208 MB in a production build). A direct APK from GitHub re-downloads all of it on every update. This stage is the approved solution.
>
> **Rejected solutions (do NOT use them):** font compression to WOFF2 (the owner rejected it — it could break the writing, and Flutter only accepts TTF/OTF anyway); splitting the app into an APK plus a separate fonts file.
>
> **Approved solution (owner approved 2026-12-09): on-demand download, download once, never re-ask.** The user downloads the Quran data once, it stays on the phone, and a later APK update does NOT ask to download it again. The app itself stays small; the data is downloaded once and kept.
>
> **Why the 7 MB Quran Android app is 7 MB:** it ships without the Quran data at all — the app is 7 MB, the data is downloaded after install. That is the same on-demand idea, and it is why our approved solution works.

### E.1 On-demand download — superseded by the approved PNG reader

> **The plan below was replaced before it was built.** It assumed the 604 QCF
> fonts, a one-off «adownload the mushaf» prompt with percent, speed and a
> pause button, a system notification for the download, and a choice between the
> 604-font and single-font approaches. The product owner's Stage E spec
> (2026-12-11) rejects all of that: the reader shows **printed page images**,
> there is **no dialog, no download prompt and no progress barrier** anywhere,
> the download is silent and needs no notification, and «no weak-internet
> indication anywhere» replaces «show clear progress». The build-time font fetch,
> `FULL_MUSHAF_BUILD`, `third_party/quran_data` and the QCF reader are gone.
> What was actually built is recorded below and in `docs/mushaf-reader.md`; the
> old list is kept only so the reversal is on the record.

- [x] **One reader, one entry point.** `openMushafReader` is the only way in:
  اقرأ الآن (Today and a group), the Mushaf tab, a bid's extra pages and
  `/read/:page`. No second reader, no WebView, no image viewer.
- [x] **Page images, downloaded once and kept forever.** One file per page in a
  versioned folder under the app's *support* directory (never the OS cache),
  served from the phone for the life of the install — never re-fetched by an
  open, a restart or an APK update.
- [x] **Silent background sweep, in priority order:** the page on screen, then
  today's wird, then its neighbours, then the visible thumbnails, then the
  rest in page order. Three in flight, the on-screen page outside that limit.
- [x] **Weak internet:** a dropped download resumes from a `.part` file with a
  Range request, corrupt or truncated answers are discarded and re-fetched,
  failures back off (30 s doubling to 10 min, reset on the first success), and
  the queue is derived from the disk — so an interrupted session resumes exactly
  where it stopped, across a kill or a restart, with no queue file to go stale.
- [x] **Verified before it lands:** PNG signature, a sane size and the `IEND`
  terminator, checked on the `.part` file, which is only then moved into place.
  A file that still will not decode is discarded by the reader and fetched again.
- [x] **Keep the data across updates:** the pages live outside the APK, so a new
  APK never re-downloads them (device check 10 in `docs/mushaf-reader.md`).
- [x] **Dark/light in the reader:** the app's mode follows automatically, as a
  paint-time colour filter, with no mode control inside the reader.
- [x] **The Mushaf tab:** السور (114) / الأجزاء (30) / الصفحات (604 thumbnails),
  each opening the one reader at its page, with the 604-grid virtualised.
- [x] **Direction setting:** Settings → القراءة → اتجاه التمرير, three options,
  device-local, default swipe-right, proven by widget tests in the Arabic locale.
- [x] **QCF fully removed** (spec §9): the fonts, the fetch script, the vendored
  `quran_data` package, the font reader, and every code/config/doc reference.
- [ ] **Deliberately not built, from the superseded plan:** the download prompt,
  the percent / speed / time-remaining progress UI, the pause-resume button, the
  system notification, and Wi-Fi-only handling. The approved spec forbids each
  of them; the only download state the user ever sees is the quiet line in
  Settings → القراءة.
- [ ] **Moot now:** the single-Unicode-font side-by-side of E.2 — the reader no
  longer renders text at all.
- [x] **Kept from the old plan:** bookmarks, go-to-page and the ajza entry, which
  survived into the tab.

### Exit Criteria for Stage E

- [x] A fresh install downloads pages silently, in the background, and keeps
  them across an APK update.
- [x] Weak internet, interruption and resume leave the user with no problem: a
  page that cannot be fetched is simply fetched again later, with nothing shown.
- [x] The reader opens the assigned wird page from Today (اقرأ الآن) and shows
  it identically in both modes.
- [x] One reader only, everywhere; QCF gone; `flutter analyze` and
  `flutter test` green in GitHub Actions (see the Stage E commits).
- [ ] **The device pass — the remaining work.** Paging in all three directions,
  zoom and pan, the overlay, the 604 grid, night mode, an offline cached page and
  an offline uncached page, and cache survival across a restart and an APK
  update. The checklist is in `docs/mushaf-reader.md` (§Device checks).

**Channel:** shipped as **`1.3.0+33`**, a new APK — not a patch. The stage is
Dart-only, so `patch.yml` was the first choice, but it *removes* the last QCF
assets, and a patch can never remove an asset from the installed host
(`docs/OTA.md` → *Keeping OTA healthy*, rule 5). The release job's own health
check reports whether `1.3.0+33` can take patches from here on.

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

## Onboarding & Login (design pass)

Not a stage: a design pass the product owner asked for on top of the working app.
Two exports (`khatwa_onboarding_flutter.zip`, `khatwa_login_flutter.zip`) were
integrated natively and wired to the app's own logic. Full write-up:
`docs/onboarding-and-login.md`.

- [x] Place the two screens natively in `lib/ui/screens/` (2026-12-11).
  > `onboarding/onboarding_screen.dart` (three animated slides) and a
  > replacement `login/login_screen.dart`. Native Flutter only — no HTML/CSS/JS
  > copied from the prototype and no WebView. The design is untouched: colours,
  > sizes, spacing, radii, gradients, shadows and timings are the export's, and
  > the palette was audited token-by-token against the prototype's custom
  > properties (all exact matches).
- [x] Wire the Onboarding screens to a first-launch flag (2026-12-11).
  > `/onboarding` is the router's `initialLocation`; `_OnboardingRoute` owns the
  > `onboarding_seen` SharedPreferences flag, reads it before building (so a
  > member who has seen the screens never sees one flash) and writes it in
  > `onDone` before routing to `/login`. «تخطّي» and «ابدأ رحلتك» both land
  > there.
- [x] Wire Login to the real Google OAuth (2026-12-11).
  > The flow was already in `app_router.dart` `_LoginRoute` and is unchanged: the
  > exported screen's interface (`onGoogleSignIn`, `isLoading`, `errorMessage`)
  > is identical to the one it replaced, so busy/success/error and the
  > cancelled-picker case keep working with no new wiring. Loading, success and
  > error are all behind the button itself.
- [x] The one approved UI change: swap the numbers «41» and «45» on the first
  slide (2026-12-11).
  > The two elements traded places and each keeps its own count-up range; the
  > arrow stays between them. Nothing else on either screen was touched.
- [x] No old onboarding/login placeholder left behind (2026-12-11).
  > There was no onboarding placeholder to delete; the old login screen was
  > replaced in place. Eleven dead login l10n keys were deleted with it (the
  > eight the replaced screen owned, plus three already-unused leftovers), and
  > nothing else in `lib/`, `test/`, `docs/` or `tool/` referenced any of them.
- [x] Scale both screens with the app's own `flutter_screenutil` units
  (2026-12-11).
  > `.w` / `.h` / `.sp` against the shared 392.73 × 800.73 design frame, where
  > the factor is 1.0 — pixel-identical to the design there, and now scaling
  > like every other screen elsewhere. Round shapes keep `.w` on both axes;
  > motion, alphas, shadow blur and unitless line-heights stay raw on purpose.
- [x] Two strings corrected and one adopted, in both arb files (2026-12-11).
  > `loginWelcomeTitle` → «مرحبًا بك في خطوة» (the export's wording; the old
  > «أهلاً بعودتك» was wrong for a first-time member). `onboardingWeekDays` →
  > «سحنثرخج» (the export shipped the weekday initials rotated by one), and the
  > 17 keys the two screens need were added to `app_ar.arb` and `app_en.arb`.
- [x] A signed-in member skips onboarding **and** login (2026-12-11).
  > The router's `redirect` — one place, and it runs **before any route is
  > built** — sends a signed-in member straight to `/`. It can do that because
  > the session is read synchronously off the client rather than from the auth
  > stream, whose first event lands a frame or more late; waiting that frame is
  > exactly the flash the redirect exists to prevent. `appRouter` became a
  > provider to have `ref` available for it, and is built once (`keepAlive`) so
  > an auth event never rebuilds it and throws away the member's place.
- [x] Signing out returns to the login screen at once (2026-12-11).
  > The same redirect: the router is asked to refresh whenever the auth state
  > changes, so a sign-out leaves the app's own screens immediately — and the
  > reader/`/` are not reachable while signed out either. No screen navigates
  > for itself any more: `_LoginRoute` owns only the button's state and
  > `_OnboardingRoute` only the flag.
- [ ] Verify on a device (cannot be ticked from CI — the list is in
  `docs/onboarding-and-login.md`): a fresh install opens the screens and a
  reload does not; skip/next/start all reach login; Google sign-in lands home in
  under 10 seconds; a cancelled picker shows nothing and a failure shows one
  sentence; **signing out lands on login at once**; **a signed-in relaunch goes
  straight to the app with no login flash**; both screens in light and dark; a
  narrow, a wide and a short screen; the avatar fallbacks with no network; and an
  OTA patch carrying both screens.

### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Screens placed + design preserved | 100% | — |
| Onboarding first-launch flag | 100% | the device check |
| Login OAuth wiring | 100% | the device check (B.1's timing check) |
| One router `redirect` decides every entry (signed in / seen / signed out) | 100% | the device check |
| Sign-out returns to login immediately | 100% | the device check |
| 41/45 swap | 100% | — |
| Dead keys removed, strings corrected | 100% | — |
| `flutter_screenutil` conversion | 100% | — |
| Tapped-notification deep link (see the follow-up below) | 100% | the device check |
| Device pass | 0% | **a device** |

### Follow-up: a tapped notification opens its group's wird

- [x] Fixed (2026-12-11) — found while integrating the entry screens, reported
  rather than silently changed, then fixed on the owner's request.
  > A tap used to go to `/groups/<id>/wird`, a path with no route. The group's
  > wird is a **tab inside the shell** and the shown group is **state** there, so
  > the tap now writes `openTodayProvider` and asks the router for the shell; the
  > shell takes the request — immediately while it is up, and in `initState` on a
  > cold start — switches to Today and, when the tap named a group, selects it
  > (`SelectedGroupId.select`, the state the Today tab reads). A group the member
  > is not in is dropped rather than stored, and a notification that names no
  > group (a milestone, the weekly summary) opens Today without changing the
  > shown group. Detail: `docs/onboarding-and-login.md`.
- [ ] Verify on a device: a tapped notification opens the right screen — that
  group's wird when it names one, Today when it does not — both from the
  background and on a cold start.

---

## Splash & Tagline (design pass)

Not a stage either: the product owner's third design export — a new launch
screen (`khatwa_splash_flutter.zip`) and a tagline change. Full write-up:
`docs/splash-and-launch.md`.

- [x] Replace the Flutter launch screen with the export (2026-12-11).
  > `launch_screen.dart` was replaced whole (the old dotted-pulse screen is
  > gone) and the export's new `khatwa_wordmark.dart` was added: the name
  > «خطوة» as vector outlines from the app's own font (body + its three dots),
  > so the right-to-left reveal never depends on text layout. Design untouched:
  > colours, spacing, radii, shadows, the 2.5 s timeline and the wording are the
  > export's.
- [x] Scale the screen with the app's own `flutter_screenutil` units
  (2026-12-11).
  > `.w` / `.h` / `.sp` against the shared 392.73 × 800.73 frame. Round shapes
  > keep `.w` on both axes; motion, alphas, blur sigmas, shadow offsets and
  > unitless line-heights stay raw, as on every other converted screen.
- [x] Startup waits for nothing but real work — no artificial delay
  (2026-12-11).
  > The export's bundled `app_bootstrap.dart` proposed a 2700 ms
  > `LaunchScreen.minimumDisplay` wait so the sequence always finished. That is
  > the delay the owner ruled out, so it was **not** taken: the repo's bootstrap
  > already hands over the moment `.env`, storage, Supabase and Firebase are
  > done, and the export's constant was not carried into the new screen. A
  > handover mid-sequence is intended; reduce-motion gets the end state at once.
- [x] Native launch frame re-checked end to end, and the conventional drawable
  made truthful (2026-12-11).
  > Verified by running the generator into a scratch `res/`: `splash_background`
  > and its night variant are `#0E4F45` — **exactly** `KhatwaColors.hero` — the
  > launch theme paints that colour (bars included), and Android 12+ keeps its
  > transparent icon so no system icon appears. `LaunchScreen`'s first frame is
  > that same flat emerald and nothing else, which is what makes the handoff
  > invisible. The app icon is deliberately **not** drawn natively: the sequence
  > starts from nothing, so a static icon would have to flash away. Also: the
  > template's white `drawable/launch_background.xml` (+ its `v21` twin) is now
  > written as the same emerald, so the two definitions can never disagree.
- [x] Guard so the native ground can never drift from the Flutter splash
  (2026-12-11).
  > `test/brand_ground_test.dart` reads the generator's `HERO` constant and
  > fails when it no longer equals `KhatwaColors.hero` — the two live in
  > different languages and neither can see the other.
- [x] New tagline, everywhere the app shows it (2026-12-11).
  > «خطوة نحو رضا الله» → «خطوة صغيرة.. تبني عادة عظيمة»: `appTagline` in both
  > arb files (About), the splash's two new beats (`launchTaglineLead` /
  > `launchTaglineTrail`), the share sheet's `_appShareText()` and
  > `AppConstants.shareTextAr`. The login screen already read the new sentence
  > (`loginSmallStep`) and stays as it is. `design_reference/` keeps the old
  > line on purpose — it is the approved prototype, not a surface users read.
- [ ] Verify on a device (the list is in `docs/splash-and-launch.md`):
  emerald-to-emerald with no white or black flash on a cold **and** a slow
  start, light and dark; the instant handover; reduce-motion; no Android 12+
  system icon; the new tagline on the splash, About and the share sheet; narrow
  / wide / short screens.

### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Splash replaced, design preserved | 100% | — |
| Wordmark (vector, from the app font) | 100% | — |
| No artificial delay in startup | 100% | — |
| Native ground exact + conventional drawable | 100% | — |
| Ground guard (theme ⇄ generator) | 100% | — |
| New tagline on every app surface | 100% | — |
| Device pass | 0% | **a device** |

---

## Future ideas (NOT committed — do not build unless the owner asks)

- **A daily digest for the friend-finished tail** (deferred from Stage C by the
  product owner). Today the fourth finisher onwards is delivered in-app only, one
  row each; a digest would collect them into one row per member per day. It needs
  a decision on when it is built (the 00:00 job is the obvious host, so no new
  schedule), and the row would ride the existing in-app path
  (`push_enabled = false`). Deliberately **not** built now.

A per-member **notification mute** (the member sheet's designed «حظر»: «لن تصلك
إشعاراته بعد الآن»). It needs a small `member_blocks` table, a mute filter in the
inbox reads and a guard where notifications are queued — removes a notification
the user asked not to get, at the cost of one tiny table and one indexed check.
The button is removed from the sheet until then. Plus, from
PRD Appendix B: share a page as an image, share an ayah as image/text, copy an ayah as normal text, audio reading of the page while reading, short tafsir on long-press of an ayah with highlight, family mode. Plus: global (cross-group) ranking (needs a product/privacy decision first), IP-ban enforcement in an Edge Function, certificate design refinements.

---

## Batch 7 — «رأيك مسموع»: the suggestions board (2026-12-12)

The product owner's full specification, built end to end: a migration proven
live, the data/logic layers, the screen, the admin tools and their undo.

- [x] **The server.** `suggestions` (no author column at all) and
  `suggestion_likes` (one per member, enforced by the primary key), three
  partial indexes, a trigger that owns `likes_count`, and seven RPCs. Both
  tables are revoked from `anon`/`authenticated`, so the server — not a hidden
  button — refuses a member who is not the app admin. Delete is soft and the undo
  restores state and likes; delete and undo are appended to the insert-only
  `app_admin_actions`. The creation cap (ten a Damascus day) is a counter keyed
  by `md5(member || day)` and pruned daily, so it names nobody.
  **Live proof: 29 checks** (`supabase/tests/batch_7_suggestions.sql`).
- [x] **No identity, no clock.** The display model is id, title, body, category,
  status, `likesCount`, `likedByMe` — no author, no avatar, no `isMine`, no
  date; a test asserts the table has no sender column and the shape has no
  `created_at`.
- [x] **The data + logic layers.** `Suggestion` + the three enums, the stats
  model, one-RPC-per-method repository with the server's names mapped to
  `SuggestionError`, and a `SuggestionsBoard` notifier: both lists, paging in
  batches of 30, an optimistic like settled by the server's own row (rolled back
  on refusal), the local re-sort the screen asks for after ~520 ms, the state
  move between lists, and delete/restore with the remembered position.
- [x] **The screen.** Hugeicons Megaphone 02 beside the bell (plain, lifted 2dp,
  48dp target) opening a pushed sub-screen: header, the deep-green hero with the
  three **server** counts, the admin panel (app admin only), «الترتيب», the
  cards, and «تم تنفيذها» closed by default.
- [x] **The card.** Rank circle + category (+ «الأكثر طلباً» for first place in
  like order only) at the top, the status badge opposite, title, body, and the
  like alone and centred between two hairlines. No name, no photo, no date.
- [x] **The send sheet.** Four kinds, 60/300 counters, the 8-character floor, an
  inline readiness line, and a button that blocks repeats and closes only after
  the server confirms; a refusal keeps every letter typed. Success shows the
  celebration with the megaphone, scrolls to the card and rings it in gold for
  1.6 s.
- [x] **Admin mode.** Built only for `my_app_admin` and only while the panel's
  switch is on: the work list (all / new / in progress), the per-card state
  control and the red delete. Every change is announced with «تراجع»; a delete
  asks first in the centred confirmation (title only — there is no author).
- [x] **Motion + accessibility + dark mode**: 250 ms entry, 380 ms elastic
  floating button, a 0.6→1.35→1 heart pulse, the 6.5 s calm gold bar, a 300 ms
  chevron, all skipped under reduce-motion; the like announces its state and
  count, the implemented bar announces expanded/collapsed, and sort/state options
  announce the selected one.
- [ ] Device pass for this batch.

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Server (2 tables, trigger, 7 RPCs) + 29 live checks | 100% | — |
| Data + logic layers | 100% | — |
| Screen, card, send sheet, done section | 100% | — |
| Admin mode + undo (state and delete) | 100% | — |
| Motion, a11y, dark mode | 100% | — |
| Device pass | 0% | **a device** |

---

## Pre-launch audit (2026-12-12) — before the v1.0.0 Clean Slate

A read-everything audit (QA and DBA) ahead of launch, with the fixes it found.
Two migrations, applied and proven live by `supabase/tests/audit_launch.sql`
(**25 checks**).

- [x] **The black-box flash in dialogs is gone at the root.** There is no
  Lottie, Rive, GIF or image sequence in the app — every success/celebration
  animation is native (`TweenAnimationBuilder` + `CustomPaint` + `OverlayEntry`),
  so the "black square" was not a decoder placeholder. The cause was the shared
  `_KhatwaDialogRoute`/`_KhatwaBottomSheetRoute`: both wrapped the route's
  **full-screen, still-transparent, animating barrier** in a `BackdropFilter`,
  which samples an empty backdrop on the opening frames and paints a black
  rectangle (and forces a `saveLayer` every frame). The barriers are now the
  plain dim the design always drew underneath; the toast keeps its own small,
  clipped blur, and `blurEffectsProvider` still removes every blur when
  «تقليل التأثيرات» is on.
- [x] **One group, one face.** `uiGroup` passed `null` for the stored
  `icon_name`, so the icon chosen at creation was replaced by an id-derived
  glyph on Today and My Groups; and `public_groups_list` returned neither
  `cover`, `icon_name` nor `picture_url`, so Discover invented its own and the
  same group looked different on different tabs. Both mappers now read the
  group's own columns — the uploaded picture wins, then the chosen gradient +
  icon, and only a group that never chose falls back to an id-derived one —
  the discovery RPC carries all three
  (`20261212230000_group_look_consistency.sql`), and `afterGroup` already
  invalidates `myGroupsProvider`/`publicGroupsProvider`/`groupsTodayProvider`,
  so a picture or icon changed in settings repaints every screen at once.
- [x] **The closed-day hole is shut.** `complete_wird` accepted any
  `p_client_time` that fell on the assignment's own day, so a tampered client
  could reopen a day from a week ago and take its points and streak. It now
  refuses an assignment older than **yesterday** (Damascus) with `wrong_day`;
  the offline queue's pre-midnight path still works, and an entry the server
  refuses is dropped by `_sync` instead of retried forever.
- [x] **The nightly prune index.** `prune_group_events` orders by `created_at`
  while the only index led with `group_id` — a full scan and sort every night.
- [x] **The unindexed cascade deletes:** `group_events.actor_id`,
  `leaderboard_days.user_id`, `suggestion_likes.user_id`.
- [x] **The bell no longer lags a live push:** a foreground message re-reads the
  unread count (and an open inbox) instead of waiting for the next pull.
- [x] **Two stale comments corrected:** `points_repository` and
  `points_provider` claimed `complete_wird` calls `complete_bid` — it does not,
  and the screen's own second request is the real path.
- [x] **Audited and clean:** the group cap under `for update` (no over-limit
  join), the discovery read agreeing with it, `place_bid`/`complete_bid`/
  `cancel_bid` using the server clock and clamping pages, every private table
  revoked from the client, every app-admin RPC behind `forbidden`, `anon`
  executing nothing, the Realtime channel removed with its last listener, both
  crawls watermarked and bounded (`job_state`), and the 15-minute dispatcher
  pruning before *and* after its enqueues.
- [ ] Device pass for the UI points (empty states, the bell on a live push).

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Server hardening + indexes + 25 live checks | 100% | — |
| Client fixes (bell, comments) | 100% | — |
| Device pass | 0% | **a device** |

---

## Clean Slate — the v1.0.0 launch (2026-12-12)

The first stable release, on a wiped slate. There were no real users, so the
whole test history was removed before publishing:

- **Database emptied** (through the Supabase MCP): every group, member,
  assignment, completion, bid, ledger/streak/khatmah row, the group log, the
  notification log, the suggestions board, the app-admin trail and the usage
  meter are cleared, and only the app admin's own account stays in
  `auth.users`/`profiles`. `admin_stats` and `global_totals` were recomputed
  from reality and the catalogs cleared, so the only populated tables left are
  the config/secret/state ones (`app_secrets`, `feature_flags`,
  `server_config`, `usage_limits`, `job_state`, `notify_state`).
  `app_catalogs` is re-written by CI on the next release.
- **Every old GitHub release and tag deleted** (`v0.1.0` … `v1.3.1`, plus the
  `patches` prerelease that carried the OTA `.fptc` files and the rolling
  baseline archive) — so v1.0.0 is the only release and its OTA baseline is
  built fresh.
- **Catalogs reset:** `updates/patch.json` is the empty catalog and
  `updates/update.json` is regenerated by the release job.
- **Version:** `pubspec.yaml` → `1.0.0+1`; `release_notes/ar.txt` rewritten as
  the launch introduction; `release_notes/patch_ar.txt` cleared (no patches
  yet).

> Note: with the `versionCode` reset to `1`, a device still running an old
> `1.3.x` build sees `1.0.0` as an *older* semantic version and is not offered
> the update in-app — it must install the v1.0.0 APK directly. Acceptable here
> precisely because there are no real users.

- [x] Database wiped to the admin account alone
- [x] Old releases, tags and OTA baselines deleted
- [x] Catalogs and patch notes reset
- [x] `version: 1.0.0+1` + launch notes
- [ ] Device pass on the published v1.0.0 APK

---

## Batch 6 — the wird settings that apply, empty states, refresh, battery and invite share (2026-12-12)

The device report, plus a follow-up on the reader. The server half is a
migration proven live; the rest is Dart and assets.

- [x] **The group's wird settings are real.**
  - "Start page" was a stepper with **no server parameter at all**: it moved,
    saved "successfully", and wrote nothing. `update_group` now takes
    `p_start_page` and stores the pointer (`start - 1`).
  - `pages_per_day` reached the group row but not today's assignment, so Today
    kept the old range until the next 06:00 pass. Both fields now recompute
    today's **pending** rows in the same transaction.
  - The screen says which happened — «طُبِّق على ورد اليوم» or «سيُطبَّق من الغد» —
    from the server's own `group_wird_effect`, and a standing hint under the
    steppers says it before the save. Completed days keep their history.
  - `finalize_group_day` now moves the pointer to the day's own `due_end_page`,
    so raising the count after a settled day cannot skip pages.
  - Live proof: `supabase/tests/batch_6_wird_settings.sql`, **8 checks**.
  - Today/Groups invalidate on save, so the wird card is the new range at once.
- [x] **Dummy-UI sweep.** Two dead controls found and fixed, both on that screen:
  the start-page stepper (above) and the **«الانضمام بالكود» switch**, which only
  moved a local bool — removed (the code card, copy and regenerate are real, and
  the join policy is the real control). Everything else audited: every switch
  writes to Supabase or SharedPreferences, every stepper/field reaches its RPC,
  and the only `onPressed: null` states are the server's own answers (a finished
  member cannot be nudged, a save is in flight), now derived from
  `onPressed == null` rather than a decorative flag.
- [x] **Illustrated empty states.** One `KhatwaEmptyState` (art + title + one
  sentence + the action that ends it) with four monoline SVGs under
  `assets/illustrations/`, tinted to the theme emerald, so a single file is
  right in light and dark. Applied to discovery (empty and no-match),
  notifications, bookmarks, the group log and the reminders list; Today's
  no-group card keeps its own designed hero.
- [x] **Pull-to-refresh** on Today, the Groups tab, Rankings (already), Profile
  and the notifications sheet (via `showKhatwaSheet(onRefresh: …)`): invalidate,
  then await the fresh reads, so the spinner lasts exactly as long as the work.
  Static surfaces are excluded on purpose.
- [x] **One-tap energy saving**: the row now asks Android directly for
  `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` on this package, with the battery list
  as fallback, and `tool/patch_android_release.py` declares the permission the
  dialog requires (so it takes effect on the next **APK**, not an OTA patch).
- [x] **The group invitation opens the native share sheet** with the fixed
  invitation text; copy-code stays its own button.
- [x] **Reader: the page, not a screenshot.** Sharing sends the stored PNG at
  full resolution (no `RepaintBoundary`, no filter, no overlays) and downloads
  it first when the page is not on the phone.
- [x] **Reader layout, per the follow-up**: close / title / bookmark / share /
  ⋮; the direction arrow is gone, the settings sheet holds **only** the three
  directions, and the ⋮ menu is jump, day/night and reading settings.
- [x] **Reader motion**: neighbours are built and decoded ahead
  (`allowImplicitScrolling`), a one-page jump animates like a swipe, the turn is
  a 230 ms eased slide, and a long jump stays instant on purpose.
- [ ] Device pass for this batch.

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Wird settings server + 8 live checks | 100% | — |
| Start page + today/tomorrow report in the screen | 100% | — |
| Dummy-UI sweep (2 dead controls fixed) | 100% | — |
| Illustrated empty states | 100% | — |
| Pull-to-refresh (5 surfaces + sheet) | 100% | — |
| One-tap battery (needs the next APK for the manifest) | 100% | — |
| Native invite share | 100% | — |
| Reader share / layout / motion | 100% | — |
| Device pass | 0% | **a device** |

---

## Batch 5 — group pictures, ranking taps, the reader's bars, and account deletion (2026-12-12)

A Dart-only batch, shipped as an **OTA patch** on the same host (the newest patch
per host supersedes the older ones and contains them).

- [x] **Group pictures are no longer zoomed.** The square tile asked ImageKit for
  the wide `cover` crop (1200×600) and then let `BoxFit.cover` squeeze that 2:1
  image into a 1:1 box — a second crop of the middle half. It now asks for the
  same square transform the profile avatar asks for (`ImageUrls.tile`), and the
  tiles in Today's group list (34→46) and the discovery cards (56→66) are bigger,
  with the discovery skeleton raised to the same geometry so nothing shifts.
- [x] **Every ranking row opens the profile again.** The rows below the podium
  were wired; the podium and both «my rank» cards were not — and with a small
  group every member sits on the podium, so nothing was tappable. All three now
  open the read-only sheet, and the nudge is never offered on your own line.
- [x] **The storage row says what it is:** «تم تحميل صور المصحف 344 من 604».
- [x] **The app admin can delete an account** — a danger action with the
  strongest confirmation, `admin_delete_account` (forbidden guard, refuses self
  and another app admin, leaves every group the way `leave_group` does) and the
  `delete-account` function's app-admin branch for the auth user (v3).
  Live proof: `supabase/tests/batch_5_admin_delete_account.sql`, 12 checks.
- [x] **Mushaf:** the bookmarks tab is gone (three tabs), and the bookmarks are
  one shared bottom sheet opened from the quick tools or a long press on the
  reader's bookmark. The reader's top bar carries three controls — bookmark
  (tap saves, long press lists), the page-turn direction (a cycling toggle that
  persists), and «المزيد» (jump, share the page as an image, bookmarks) — and
  the bottom scrubber no longer spans the bar: a quick settings button sits
  beside it with the three directions, a zoom reset and the bookmark list.
- [ ] Device pass for this batch.

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Group picture crop + sizes | 100% | — |
| Ranking rows / podium / my-rank taps | 100% | — |
| Storage text | 100% | — |
| Admin account deletion (+ server, + 12 live checks) | 100% | — |
| Bookmarks sheet + reader's three top controls + short scrubber | 100% | — |
| Device pass | 0% | **a device** |

---

## The loading engine and the hybrid caching policy (2026-12-11)

A Dart-only batch, shipped as an **OTA patch** on the same host as the batch
below it (the patch channel carries the newest patch per host, so this one
supersedes the earlier one and contains it).

- [x] **The no-flash gate**, in two shared widgets
  (`lib/ui/widgets/design/khatwa_load_gate.dart`): existing data always wins
  (a Realtime push or a refresh never flashes a skeleton), nothing at all for
  the first 300 ms (a quick read shows no loading UI), a failure states itself
  with «إعادة المحاولة», and the swap is a 150 ms fade.
- [x] **`KhatwaSkeleton`** — one theme-tinted shimmer, drawn at the exact size
  and radius of the widget it replaces, flat under reduced motion, wrapped in a
  `RepaintBoundary`. Screen skeletons live next to the widgets they mirror:
  Today (card + stats row + week strip), the Groups tab's cards, the ranking's
  podium + rows, and the profile's stats.
- [x] **Buttons that wait**: `busy`/`busyLabel` on `KhatwaButton`,
  `KhatwaGoldButton` and the admin save bar — dead, spinner **inside**, size
  unchanged, second tap swallowed. «أنهيت وردي» keeps its offline queue
  («سيُزامَن») instead, deliberately.
- [x] **The caching split documented and enforced**: dynamic reads are
  network-first and never painted stale; the member's own facts are cache-first;
  the locally saved wird is an offline fallback **and only when it is today's**
  (a cached range from yesterday is ignored).
- [x] **Honest offline refusals**: `GroupError.offline` / `PointsError.offline`
  are mapped from a socket failure, a timeout or a dropped connection — never
  from a server answer — and the UI says «لا يوجد اتصال بالإنترنت. يرجى المحاولة
  لاحقاً.» for a create, a join, a bid or an admin save.
- [x] **Verified in CI**: `test/ui/khatwa_load_gate_test.dart` — no skeleton
  inside 300 ms, the skeleton at exactly 300 ms, data instant mid-refresh, the
  error + working Retry, the shimmer and its reduced-motion fallback, and a busy
  button that keeps its size and eats a second tap.
- [ ] Device pass: the 2-second-delay skeleton, the Realtime instant update, the
  airplane-mode error states, and the bid's offline sentence.

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| 300 ms gate + fade | 100% | — |
| Skeletons at exact size (Today, Groups, Rankings, Profile) | 100% | — |
| Busy/inside-spinner buttons (+ double-tap guard) | 100% | — |
| Hybrid caching rule + today-only offline fallback | 100% | — |
| Offline refusals named and stated | 100% | — |
| Widget tests in CI | 100% | — |
| Device pass | 0% | **a device** |

---

## Batch 3 + 4 — state invalidation, bidding after the wird, reader/bookmarks, avatars

A large Dart-only batch (shipped as an **OTA patch** on `1.3.0+33`), plus four
server corrections. What it covers, and how each was verified:

- [x] **State invalidation, in one place.** `lib/logic/providers/invalidation.dart`
  owns every "after a write, these reads are stale" list; every mutation funnels
  through it and invalidates immediately, so a rename, a new group, a finished
  wird or a decision shows at once — no restart. A provider cannot invalidate
  itself, so the helpers take `self: false` from inside `MyGroups`, which
  refreshes its own row with `ref.invalidateSelf()`.
- [x] **Bidding after the wird.** `place_bid` no longer refuses a finished day
  (bidding is extra reading); `complete_bid` keeps `finish_wird_first`; the app's
  fourth wird state (wird done, bid pending) is real.
- [x] **`can_nudge` back on the roster.** The Stage D reorder had dropped it;
  `group_day_view` answers it from the recipient's own «التشجيعات» switch.
- [x] **The late dispatcher no longer lies.** `enqueue_wird_notifications` tells
  only members who still owe the day (`a.status = 'pending'`), and
  `dispatch_notifications` prunes again after it enqueues.
- [x] **`send-notifications` retry fixed** (`attempts` → `row.attempts`).
- [x] **App-admin «عرض الملف» and «إرسال تحذير»** on the user card — named
  buttons beside the ban, backed by `admin_warn_user` + the `app_warning` kind
  (migration `*_batch_3_4_app_admin_warning.sql`); a non-admin, the admin
  themselves and another app admin are all refused server-side.
- [x] **Onboarding:** «تخطّي» goes straight to login (it no longer walks to the
  last slide), and the wird slide's range reads «41 ← 45» in RTL.
- [x] **Reminders explain themselves:** one `KhatwaConfirm` first (stored, shown
  once per install), then the OS permission dialog. *(Superseded by the launch
  pass below: both permissions are now asked at the start of the first session,
  never from the reminders sub-screen — which only reports the state.)*
- [x] **Real member photos** (not initials) in the member list, the ranking
  (group and app-wide), the unfinished-members sheet, the bidders row, the
  group-admin roster and the app-admin user card — all through one `KhatwaAvatar`
  (photo when present, letter otherwise). Names already propagated via the
  invalidation pass.
- [x] Reader: gesture axis from the setting + flick velocity, 190 ms turns, the
  minimal top bar with the bookmark on the RTL left, and real bookmarks with a
  list in the Mushaf tab.
- [x] Live proof: `supabase/tests/batch_3_4_server_fixes.sql` (14 checks) and
  `supabase/tests/batch_3_4_app_admin_warning.sql` (9 checks) — all true against
  the live project; both applied migrations and the `send-notifications` v14
  redeploy are live.
- [x] Released as an **OTA patch** on `1.3.0+33` (Dart/assets only), notes in
  `release_notes/patch_ar.txt`.
- [ ] Device pass for this batch (see the checklist in the patch notes).

#### Status

| Item | Done | Remaining |
| --- | --- | --- |
| Invalidation everywhere (no restart needed) | 100% | — |
| Bidding after the wird + `can_nudge` + dispatcher fixes | 100% | — |
| App-admin view-profile / send-warning (+ server) | 100% | — |
| Onboarding skip + RTL range | 100% | — |
| First-session permission prompts (notifications + exact alarms) | 100% | — |
| Real avatars in every member list | 100% | — |
| Live verification (23 checks over 2 suites) | 100% | — |
| OTA patch on 1.3.0+33 | 100% | — |
| Device pass | 0% | **a device** |

---

## Device-test batch 2 — the wird card, settings and the false errors

Shipped as **1.2.4+32** — a new APK/host, not an OTA patch. The patch was the
first choice (the whole batch is Dart-only) but `patch.yml` refused it with
`PATCH_NATIVE_CHANGE: Native plugin/build hook changed: sqflite`: `pubspec.lock`
is not committed, so the patch job resolved a different `sqflite` than the host
build hours earlier. A native change cannot be hot-fixed, so the batch ships as
a host (see `docs/OTA.md`). Write-up and the device checks:
`docs/wird-card-and-settings.md`.

| Item | Done | Remaining |
| --- | --- | --- |
| «حدث خطأ» on create/bid (real causes found and fixed) | 100% | — |
| Wird card: five states, one shared widget, server points | 100% | — |
| Bidders card collapses when empty | 100% | — |
| Group pictures drawn everywhere | 100% | — |
| Today header shows the real name/photo; renames propagate | 100% | — |
| Notification switches inline in Settings | 100% | — |
| Group-admin reminders removed; start-page floors at 1 | 100% | — |
| Launch-screen minimum time; SegTabs contrast; admin SafeArea | 100% | — |
| Device pass on this patch | 0% | **a device** |

Two things deliberately **not** done, and why:

* **The two wird cards are still two cards.** The *behaviour* is one widget
  (`WirdActionBlock`), used verbatim by both screens — so the five states cannot
  drift. Folding the surrounding chrome into one card as well means relocating
  ~15 file-private widgets across two 5,000-line screens; that is its own
  change, and it was not worth the risk inside a hotfix.
* **The start-page stepper is display-only.** `update_group` has no start-page
  argument, so the value has never been saved; the floor fix is honest about
  the bound but the control still does not write. It needs a product decision
  (wire it to `groups.current_group_page`, or drop the control).
* **The perceived-performance pass is not in this patch.** One of its three
  items shipped — the «جارٍ المغادرة…» overflow is fixed. The other two are a
  cross-cutting policy, not a hotfix: a 300 ms «no flash» gate plus a shared
  `KhatwaSkeleton`, and a cache-first read for today / groups / profile / group
  details (each needs a local store, a background refresh and a silent update,
  and the offline sentence needs one network-failure kind in the repositories).
  Scoped as its own change so it can be tested on a device instead of guessed.

---

## Pre-release polish — the owner's launch report (1.0.0)

The owner installed the first 1.0.0 build and reported eight things. All are
fixed in the same release (the APK is rebuilt from scratch, not patched):

- [x] **Suggestion card's outline.** The fill lived in a child `DecoratedBox`,
  so two anti-aliased rounded edges met at the corners and left the hairline
  looking broken. The fill now rides the same `BoxDecoration` as the border, and
  the content is clipped one pixel inside it (`suggestion_card.dart`).
- [x] **Reader day/night button did nothing.** The ⋮ row wrote
  `themeModeControllerProvider`, but the app is painted from
  `khatwaThemeNotifier` — a second source of truth that also meant the Profile
  switch never persisted. One notifier now drives the theme, and `KhatwaApp`
  writes every change back through the controller (`app_theme.dart`,
  `app.dart`, `mushaf_reader_screen.dart`).
- [x] **Shared page had no background.** The published page PNG paints its
  paper as a *transparent* palette entry, so the raw file arrived with nothing
  behind it (and the ink vanished on a dark chat theme).
  `mushaf_share_image.dart` flattens the page onto its paper before it is
  shared.
- [x] **Yellow double underline under «تم إرسال اقتراحك».** The celebration card
  is a raw `OverlayEntry` with no `Material` ancestor, so Flutter's fallback
  `DefaultTextStyle` (yellow, double underline) leaked through. Both texts now
  set `TextDecoration.none`, like the toast already did.
- [x] **Messages that sat at the edge instead of the centre.** A Column given
  loose width shrinks to its longest line, so `textAlign: center` did nothing:
  «أحسنتم جميعاً» in the unfinished-members sheet and the empty «طلبات الانضمام»
  block in admin settings now stretch and centre.
- [x] **Permissions asked in the wrong place.** The notifications dialog fired
  when the reminders sub-screen opened, and the notification request was raised
  silently at startup. Both permissions are now explained and asked at the start
  of the first session — notifications first, then the exact-alarm access the
  reminder needs, each behind the app's own reason (`first_run_prompts.dart`,
  `PermissionPromptStore`); the sub-screen only reports the state, and
  `firebase_bootstrap` no longer prompts.
- [x] **The «الأجزاء» entry card** under the Mushaf hero duplicated the الأجزاء
  tab; removed, with the juz sheet it opened.
- [x] **The three quick tools** (العلامات / آخر قراءة / صفحة محددة) were one
  joined bar; they are now three separate rounded cards.

Status: 8/8 fixed. **CI is the verifier** (there is no Flutter SDK on the
phone); the release is rebuilt as `1.0.0+1` with the old release, tag and OTA
baseline deleted.

---

## Notifications that never arrived — the FID root fix (2026-12-12)

«شجّعته» reached nobody, and the server said why: `device_tokens` held **zero**
rows, so every pushable row was written off as `skipped / no_device` — and the
inbox reads only `sent` rows, so the encouragement vanished from the app
entirely (no push, no bell, nothing). Two independent faults produced that, and
both are fixed at the root:

- [x] **The FID is uploaded on every callback, not once.** The app kept the
  cached FID but never re-sent it; the upload only ran when the plugin emitted
  inside one 20-second window, so after the database wipe the account stayed
  unreachable while the phone still held the id. `DeviceRegistration` now
  subscribes to `onRegistered` for the whole session and uploads **every** FID
  (FCM's own guidance: a cached id must still be re-sent, because the server's
  row can be gone), and at sign-in it uploads the cached one first, without
  waiting for the plugin. `registrationId()` no longer trusts a single event:
  an already-registered instance emits nothing, so it falls back to
  `unregister()` + `register()`, which reuses the same FID. Failures go to
  Crashlytics instead of being swallowed.
- [x] **`message.fid`, not `message.token`.** FCM now targets a Firebase
  Installation ID; `token` is deprecated (the `device_tokens.token` column keeps
  its name but holds the FID — documented in the migration).
- [x] **No device ≠ no notification.** The function renders the row and marks it
  `sent` (`error = 'no_device'` kept for diagnosis) so it still reaches the
  inbox, instead of `skipped` (which the inbox never shows).
- [x] **Interactive kinds are instant.** `enqueue_notification` pokes the sender
  for every interactive kind, so an encouragement, a bid, a join decision, a
  warning, an announcement or a kick no longer waits for the quarter-hour
  dispatcher. Scheduled and batch kinds stay batched on purpose.
- [x] **The app was calling `register_device` correctly — the RPC was broken.**
  It captured the address into a PL/pgSQL variable named `ip`, the same name as
  the column it inserts into, so Postgres rejected every call as ambiguous
  (`42702`) and the API answered **400**. That is why nothing was ever stored
  (and why the ban feature never saw an address either). `assert_not_blocked`
  had the same collision. Both now use `client_ip`, and the capture is isolated
  so a failure there cannot cost a device its registration. Regression traced
  to the ban feature (`stage_d2`), which is why older builds worked.
- [x] **FCM leg proven** with a deliberately invalid FID: `NOT_FOUND`, i.e. the
  endpoint, service account and `message.fid` field are all right, and the
  stale row was auto-dropped.
- [x] **The day's dropped encouragements re-delivered.** The six `nudge` rows
  the bug had skipped today were written back as `sent` with their real text, so
  the recipients read what was already sent to them.

Proof, live: a test notification queued for the app admin (`app_broadcast_push`)
came back `sent` with its rendered title/body, and a new nudge created seconds
later was delivered at once — both while no device was registered, i.e. through
the new inbox path. Real push delivery then needs a registered FID, which the
OTA patch installs.

Status: server deployed (`send-notifications` **v15** + the
`notifications_fid_delivery` migration); the Dart half ships as an **OTA patch**
(no version bump — `release_notes/patch_ar.txt`).

---

## Interaction polish — five reports (2026-12-12)

All five were traced to a specific line, not adjusted by eye.

- [x] **The reader's scrubber vanished under the finger.** The chrome's
  four-second timer ran regardless of what the member was doing, so a long,
  precise drag lost the bar mid-gesture. `Slider.onChangeStart` now cancels the
  timer (`_holdChrome`) and only the release restarts it (`onSeekEnd` →
  `_scheduleHide`), so the bar stays for a drag of any length.
- [x] **A shared certificate could arrive incomplete.** The export captured
  immediately after `setState` (a frame still being painted), trusted the
  result, and used a hardcoded 4096 texture assumption — a GPU with a smaller
  limit returns a clamped or partly empty image instead of failing, which is
  exactly "missing text / wrong elements". The capture now waits for
  `endOfFrame`, verifies the decoded size **and** a complete PNG (`IEND`), and
  steps the ratio down (`1 → 0.75 → 0.55 → 0.4`) until it is whole. The design
  is untouched.
- [x] **The shared mushaf page could be a broken file.** A page that failed to
  decode was returned and shared anyway (transparent ground, no ink). The
  renderer now answers `null`, and the reader discards the page, fetches it
  once more and retries; only then does it say «تعذّر تجهيز الصفحة».
- [x] **Black squares on press, on some devices only.** Material 3's Android
  default is `InkSparkle`, a press effect drawn with a **fragment shader** that
  some GPUs composite as a black rectangle; it was the only device-dependent
  drawing triggered by a press. The theme now uses `InkRipple` (a real vector
  ripple) with the brand's emerald tint, and the nav's travelling icon fades on
  its ink's alpha instead of opening an `Opacity` layer every frame.
- [x] **A member's photo looked zoomed and cropped in the profile sheet.** The
  sheet's `Column` stretches its children, so the fixed-width avatar became a
  full-width × 62 ellipse and `BoxFit.cover` zoomed the photo into it (the list,
  inside a `Row`, was fine). `KhatwaAvatar` now sizes itself through
  `Align(widthFactor: 1)`, which keeps the circle in a loose parent and centres
  it in a tight one — fixed for every call site.
- [x] **The screen changed before the indicator arrived.** The body was an
  `IndexedStack` that swapped instantly while the bar's circle was still
  travelling. A tab tap now also fades/rises the new screen in over **340 ms**
  (`_tabArrival`), matched to the spring's ~0.3 s settle, so the two finish
  together. The fade rests at 1.0 (no layer when idle).
- [x] **«أنهيت وردك» collapsed when «أنهيت مزايدتي» appeared.** The thanks box
  was `Expanded` beside an intrinsic-width gold step, so the label got the
  leftover pixels and wrapped letter by letter. The pair now sits side by side
  only when a `LayoutBuilder` proves it fits (`_sideBySideWidth` measures the
  labels with the member's own `TextScaler` plus the real chrome); otherwise the
  completion keeps the full row and the step moves underneath. Nothing shrinks,
  nothing is hidden, both actions unchanged.
- [x] **The admin's requests and reports showed initials, not photos.** The
  roster passed `avatar_url` to `KhatwaAvatar`, but the join-request row threw
  away the URL its RPC already returned, and `group_reports` returned no avatar
  at all. The report RPC now returns `reporter_avatar_url` /
  `reported_avatar_url`, `ReportEntry`/`GroupReport` carry the reported
  member's photo, and both cards pass it through.
- [x] **Pictures are framed, not squeezed.** Adding a profile or group picture
  uploaded the picked file raw and let `BoxFit.cover` decide the framing, so a
  face could be cropped by surprise. `image_cropper.dart` is now the one editor:
  drag, pinch-zoom, rotate, a circle (or tile) guide, and a real
  high-resolution crop from `CropGeometry.sourceRect` (never a screenshot), with
  the export at 720 px square. All three upload paths (profile, admin settings,
  create group) go through it, and `crop_geometry_test.dart` pins the maths:
  centred square at rest, half at 2×, never outside the photo, square under a
  quarter turn.
- [x] **The ranking tab opens on «الترتيب العام».** The scope started on the
  member's group; it now starts app-wide (the board that exists even with no
  group), and the group roster is only read when a group board is shown.
- [x] **The bottom bar's third tab reads «مجموعات».** It shared the string
  Today's own groups section uses («مجموعاتي»), so the tab and the section looked
  like the same place; the tab now has its own label (`groupsTitle`) while the
  section keeps `myGroups`.
- [x] **اليوم's three stat cards could clip their label.** They were a fixed 80px
  tall, so «سلسلة المجموعة» wrapping to a second line on a narrow phone (or any
  label at a large system text scale) spilled out of the card. 80px is now a
  floor and the row measures its tallest card (`IntrinsicHeight` +
  `CrossAxisAlignment.stretch`), so all three grow together and nothing is
  clipped, shrunk or truncated. The avatar stack takes its width as a parameter
  because a `LayoutBuilder` cannot report an intrinsic size.
- [x] **The encouragement notice said the same thing twice.** «{name} يقول لك»
  was followed by «{name} يقول: شدّ حيلك وأنهِ وِردك.» — the title restated in the
  text. The body is now «شدّ حيلك وأنهِ وِردك.»; the name belongs to the title
  (owner's report, 2026-12-12).
- [x] **The points economy was rebalanced** (`docs/points-economy.md`). Pages were
  worth ×10 with no cap, so a group that chose 20 pages out-scored one that chose
  5 on the app-wide board, and a day ran to ~140 points and a month to thousands.
  A day is now: **10 for finishing the wird** + 1 a page (capped at 10 at the
  time) + 1 a completed bid page (capped at 10 at the time; both caps moved on
  2026-12-13 — the mazayada's was removed and the wird's raised to 20, see the
  last two entries) + 5 before noon + 3/2/1 for the first three — 10–38
  a day (usually ~15–26), ~800 a month. A bid is no longer paid twice (the flat
  50 is gone), the early bonus and the order come from the wird's own completion,
  and the freeze price moved to 100 in one function (`freeze_price()`). History
  was recomputed in the new scale.
- [x] **Ranking ties are no longer decided by a UUID.** Every board orders by
  points, then pages, then the earlier finish, and equal members share the place
  (`rank()`); the group board stopped using `row_number()`.

Verification: `dart format` + `./tool/preflight.sh` clean; CI is the build
verifier (no Flutter SDK here). The device pass needs the four gestures —
scrub for >5 s, share a certificate on a weak device, press every bar tab and
button, switch tabs, and open a member's profile from a group.

---

## Notification delivery: the phone, not just the bell (2026-12-12)

The owner's report: a friend bid, the phone stayed quiet, and the news was only
in the bell (plus a white card). Traced to the queue and the presentation, not
to Firebase:

- [x] **A bid/join waited for the quarter-hour dispatcher.** Those rows are one
  bulk `insert … select` (`place_bid`, the join path), and no caller poked the
  sender — observed live: queued 17:21, sent 17:23 by an unrelated nudge's poke.
  A statement-level trigger on `notifications_log` now pokes once per
  transaction (coalesced with a transaction-local setting, fail-soft), so every
  kind — present and future — leaves at once. Verified live: a join row with no
  explicit poke was pushed in **1 s**.
- [x] **Every bid was pushed; the rule is the first three.** `push_allowed`
  pushed every bid in a group of ≤10. It now returns `p_ordinal < 3` at every
  group size; from the fourth bid the row is inbox-only (`push_enabled =
  false`).
- [x] **The phone's channel was the SDK's generic one.** `send-notifications`
  now sends `channel_id = khatwa_activity`, and the app creates that channel at
  startup («أخبار المجموعة», high importance), so a push is a heads-up carrying
  the app's own name instead of "Miscellaneous".
- [x] **A live message was a bare snackbar.** While the app is open the system
  shows nothing, so the message is now the app's own banner — the inbox's icon,
  the server's words, and «عرض» to open the group's wird — instead of a line of
  grey text that is easy to miss.
- [x] **The in-app card.** The white announcement popup is now the app's emerald
  hero surface (gold seal, cream text, gold button), so a broadcast reads as the
  app speaking rather than a system dialog.

Deployed: migration `notification_delivery_and_bid_push`, `send-notifications`
**v16**. The client half ships in the same OTA patch as the interaction fixes.

---

## Key files

| File | What it is |
|---|---|
| `PRD.md` | Product requirements (back end + product rules) |
| `tasks.md` | This task list — Stages A–F |
| `AGENTS.md` | Architecture and hard constraints (read it first) |
| `docs/OTA.md`, `docs/RELEASING.md`, `docs/SETUP.md` | Update flow, release flow, setup |
| `docs/free-plan-exit-plan.md` | Free-plan limits and exit plan |
| `lib/ui/models/` | The design's presentation models and the pure mappers that build them from real entities |
| `lib/features/updates/` | APK updater + OTA patches |
| `supabase/migrations/` | 53 migrations, all applied to live Supabase |
| `supabase/tests/` | 29 SQL test suites, each self-cleaning |
| `.github/workflows/ci.yml` | Verify → detect → release |
| `.github/workflows/patch.yml` | OTA hotfixes |
| `docs/onboarding-and-login.md` | The onboarding + login design pass |
| `docs/splash-and-launch.md` | The splash, the native launch frame and the tagline |
| `design_reference/khatwa-design-handoff.md` | The design spec for the Flutter screens |
- [x] **Black squares: the scan, and the two blur layers that were left.** The
  ink splash was fixed earlier; the scan found three more offscreen layers that
  a weak GPU can paint as a black rectangle — the **splash name** painted through
  an `ImageFilter.blur` on every frame (plus the tagline's blurred
  `ImageFiltered`), the **login word** blurring itself in frame by frame, and the
  **toast's `BackdropFilter`**, which sat under an *opaque* card: invisible, and
  a layer per frame. All three are gone (fade/rise/scale instead; the toast is
  flat under «تقليل التأثيرات»). The app now draws **no** `BackdropFilter`, no
  `ImageFiltered`, and no `InkSparkle` anywhere.
- [x] **The reader's scrubber felt sluggish.** It was a Material 3 slider with
  603 divisions, and the M3 slider paints one tick mark per division — 603 draw
  calls a frame on a 604-page mushaf — while every pointer move rebuilt the whole
  bottom bar (settings button and «إنهاء الورد») and re-formatted the page label.
  The scrubber is now its own widget (one `Slider` per frame), the theme and the
  label are cached, and the tick marks are switched off.
- [x] **The «two yellow lines» under «جارٍ المغادرة…» were Flutter's overflow
  stripes**, not a decoration: a dialog/button whose content cannot fit paints a
  yellow-and-black band at the overflowing edge (invisible on the developer's
  phone, guaranteed on a short screen or at a large text scale). `KhatwaDialogBody`
  now caps every dialog body at 85% of the screen and scrolls it, `KhatwaGoldButton`/
  `KhatwaOutlineButton` take their height as a **minimum** (a wrapped label grows
  the button), and the leave confirm, the busy card and the announcement popup
  all use the cap.
- [x] **«جارٍ المغادرة…» was drawn in Flutter's error style.** A dialog page
  that draws no `Material` hands every `Text` `WidgetsApp._errorTextStyle` —
  yellow, monospace and **double-underlined** — so the busy card's message wore
  the famous yellow double underline (the owner's «two yellow lines»). Every
  dialog page now gets a transparency `Material`: `_KhatwaDialogRoute` wraps its
  own `pageBuilder` (so every dialog route is covered at once), and the busy
  card, the admin confirm, the announcement popup, the what's-new dialog and the
  update dialog each wrap theirs. The scattered per-`Text`
  `decoration: TextDecoration.none` band-aids are no longer load-bearing.
- [x] **An English name inside an Arabic sentence.** The ARB messages now carry
  `U+2068`…`U+2069` around every `{name}`/`{group}` placeholder (92 messages in
  each locale), so a Latin name renders as its own run instead of reordering the
  Arabic and its punctuation around it — and the Edge Function's `fill()`
  isolates `name`, `group`, `group_name`, `reason`, `message` and `metric`, which
  is what stopped a leading English name from flipping an Android notification's
  whole paragraph to left-to-right. Numbers are deliberately left alone.
- [x] **Bidding: edited all day, and a counted bid is a fact.** `place_bid` was
  already an upsert, so raising and lowering worked — but it also reset a
  **completed** bid to active, so a member could read 5, complete, re-bid 15 and
  complete again, leaving the day's points derived from pages nobody read. It now
  refuses a completed bid (`bid_already_completed`), `undo_wird` takes the
  completion back (bid → active, day recomputed), and the sheet's stepper offers
  the whole remaining khatmah instead of an arbitrary 20. One bid per day, so the
  notice, the points and the pointer keep one source. Two suite checks added.
- [x] **Account deletion would have failed on the all-time totals.** The live
  `global_totals` trigger recomputed a member's row when their points rows were
  deleted — including the cascade of a deleted account, whose profile is gone by
  then, so the foreign key refused the row and the deletion aborted. The recompute
  now returns quietly when the member no longer exists. (Caught by the phase-4
  suite's own cleanup, and fixed in the same pass as the freeze CHECK that still
  demanded exactly 70.)
- [x] **The tabs can be swiped, and the swipe can never fight another screen.**
  The shell's `IndexedStack` + fade/rise is replaced by one `PageView`
  (`lib/ui/widgets/tab_pager.dart`: `KhatwaTabPager` + `KhatwaTabController`).
  A tab that has been shown once stays mounted (state, scroll position and open
  providers — keep-alive instead of `IndexedStack`, now built on first visit),
  a tab tap **animates** the pages to it over `kTabArrival` (the bar's own
  spring beat), and the bar's travelling circle *follows the member's finger*
  while they drag the pages instead of springing on its own. RTL is left to the
  ambient `Directionality`, so tab 0 sits at the right exactly where the bar
  mirrors it and a left swipe lands on the tab on the right.
  **The dealbreaker is the reader.** The pager reads
  `ModalRoute.of(context).isCurrent` and parks itself on
  `NeverScrollableScrollPhysics` whenever it is not the route on top — the
  reader, a sheet, a dialog, any pushed screen — so a horizontal swipe in the
  reader turns a Quran page and never a tab, and the swipe comes back the moment
  the reader closes. A fact, not a flag anyone must remember to release. The
  shell adds `KhatwaOverlays.blockingVisible` for its own overlays. Proven by
  `test/ui/tab_pager_test.dart` (RTL direction + pixel geometry, state and
  scroll survival, the blocking overlay, a pushed route taking and returning the
  swipe, `goTo`, and the bar following a finger). See `docs/shell-tabs.md`.
- [x] **The wird completes in the reader, and reading on becomes a mazayada
  session.** When every page of today's wird has been on screen (a position rule,
  seeded with the page the reader opened on — a jump is not reading, and reading
  back and forth counts once; `WirdReading`), the reader raises a completion card
  with the owner's words, the pages done, and **exactly two actions**:
  «إنهاء الورد» (the day's reading ends) and «مزايدة» (the wird is finished
  through the same provider اليوم reads, and a session opens). The card is not
  dismissible. While the session is open a persistent bar carries «مزايدة جارية»,
  the pages read and «إنهاء مزايدة», and the page is inset by it so the Quran is
  never covered; «إنهاء مزايدة» records the session and returns the member.
  Several independent sessions live in one day: `bids` became the session store
  (one row per session, `started_at`, a partial-unique idempotency key), a
  completed session is never rewritten, `place_bid` opens or reshapes the one
  still open, and `record_mazayada_session` records what was really shown —
  counting only pages **above the member's own pointer**, so nothing is counted
  twice, whatever the reading does. The day's sessions are **summed** and still
  capped at ten points; an open pledge follows the reading; the wird still comes
  first; a session cannot cross midnight; undo cancels a measured session and
  returns a commitment to open. `complete_mazayada` answers «أنهيت مزايدتي» for
  the whole day, and the card's pending state is counted-against-total, so a
  confirmed session can never hide one still open. An offline session is held on
  the device with its key and landed by the `pendingMazayada` pump. One provider
  is the state the reader and اليوم share. Proven by
  `supabase/tests/mazayada_sessions.sql` (20 live checks),
  `test/features/mushaf/wird_reading_test.dart`,
  `test/logic/mazayada_session_test.dart` and
  `test/ui/mushaf_done_card_test.dart`. See `docs/mazayada-sessions.md`.

- [x] **The mazayada's daily cap of 10 was removed** (owner, 2026-12-13). The
  2026-12-12 rebalance paid a completed bid 1 a page *up to ten*; a mazayada is
  reading the member chose to do beyond the day, so every page of it is now
  recorded and paid: `pages_points = least(the wird's own pages, 10) +
  bid_pages` — one line of `recompute_day_points`
  (`20261213003000_mazayada_uncapped_points.sql`), with the groups that have an
  assignment today recomputed inside the migration so the day in progress is
  scored by the rule in force. The *wird's* own cap stays (that part is chosen by
  the group, so it must not decide the score), `pages_read` never had a cap so
  the stored page counts are unchanged, and finished days are deliberately not
  re-scored — the ledger describes the day that was. Client: the bid FX's
  `pending × 10` (the old economy's page reward) is now `pending`, so it claims
  exactly the points confirmed. Proven live by `mazayada_sessions.sql` (5.2:
  6+6 = 12 pages → 12 points, 30 for the day) and `points_economy.sql` (1.1: a
  15-page bid → 43). See `docs/points-economy.md` and
  `docs/mazayada-sessions.md`.

- [x] **The wird's own page cap moved from 10 to 20** (owner, 2026-12-13).
  `pages_points = least(billable, 20) + bid_pages` — a usual daily portion is
  paid a page a point in full (a 15-page wird is 15, a 20-page one is 20), and the
  cap is now only a ceiling for a very heavy load (a 25-page wird pays what a
  20-page one pays). One number in one function
  (`20261213004000_wird_cap_20.sql`), with the groups that have an assignment
  today recomputed inside the migration; finished days keep the numbers they were
  scored with. The mazayada stays uncapped on top. Proven live by
  `points_economy.sql`'s new section 6 (a 25-page portion → 20 points and 38 for
  the day, a 15-page one → 15 and 32, and a 30-page mazayada on top → 50 and 68),
  with sections 1–5 updated for a 20-page group that now pays in full.

- [x] **«تفصيل نقاط اليوم» in the Statistics screen** (owner, 2026-12-13). The
  card shows what the day's points were made of — the wird's own pages, the speed
  bonus, the mazayada and the flat attendance — each with its own colour and
  glyph, a donut whose middle carries the share that came from reading, and the
  day's total at the bottom in the app's gold-on-emerald; a day with nothing yet
  gets the owner's gentle sentence instead of a donut of zeros. Server: the ledger
  now records the mazayada's own part (`bid_points`), because `pages_points`
  holds the two page parts together, and `my_stats` answers the four parts of
  every day (`20261213005000_points_breakdown.sql`) — so the card is a read of
  what the screen already asks for, with no extra request. Past days are
  backfilled with what they really paid, and the total shown is the ledger's own
  field, never a sum computed on the phone. Client: `PointsBreakdownCard`
  (`ui/widgets/design/points_breakdown.dart`), `UiPointsBreakdown` +
  `uiPointsBreakdown(DayStat)`, `DayStat`'s four component fields, eleven
  messages, and `test/ui/points_breakdown_test.dart`. Proven live by
  `points_economy.sql` section 7 (19 checks: A splits 20 wird + 15 mazayada with
  the identities holding, `my_stats` answers the same numbers in one read, and a
  capped 25-page wird under a 30-page mazayada reads 20 + 30), with
  `stage_b1_my_stats.sql` still green (12/12).

- [x] **Notification retention is ten days, pruned in bounded batches**
  (owner, 2026-12-13). It was sixty days, deleted in one unbounded statement
  behind a once-a-day marker. Now: `notification_retention_days()` is the one
  place the number lives (ten), the delete takes at most `p_limit` rows a call,
  oldest first, and it runs with every dispatch instead of once a day — so a
  window that shrinks drains over the next few runs and an empty one is an index
  probe. The boundary is unchanged (a row goes when its day is older than ten
  days) and the stale `job_state` marker is gone. Proven live by
  `supabase/tests/notification_retention.sql` (the value, the boundary, the
  batching draining over calls, the stale/fresh pending behaviour, the grants).
- [x] **The fake «db_bytes 9999.99%» alerts stopped** (owner's report,
  2026-12-13). The number was never computed: the limit is 500 MB and the
  database is 18 MB, and the phase 1.5 suite temporarily sets the limit to 1 byte
  to exercise the threshold — `least(…, 9999.99)` then turned the honest 1.9
  billion per cent into exactly what reached the phone, and the alert (addressed
  to *every* app admin) had its cleanup scoped to the suite's fixture users, so
  the real admin's copy survived and was pushed. Fixed: the suite takes back every
  alert row it causes (its exception path too — one transaction, so nothing is
  visible to the sender), the display cap is gone and the column can hold the
  value (`numeric(14,2)`), the alert carries the **measurement** (the metric in
  Arabic, the size in MB next to the limit — Edge Function v19), and it rings
  **once per metric per day per admin**. `notify_after_insert` (the poke
  trigger's function) lost its PUBLIC grant. Proven live:
  `phase_1_5_notifications.sql` 36/36, and no alert row survives a full suite run.
- [x] **Deleting your own account works when you belong to a group** (found while
  verifying the alert, 2026-12-13). `group_events.actor_id` references
  `profiles(id) on delete set null`, and the group log writes `member_left` from
  the `group_members` AFTER DELETE trigger — during a profile delete the insert
  ran after the profile row was gone in the same command, so the foreign key
  aborted the whole transaction. `log_group_event` now drops an actor whose
  profile no longer exists: the event stays, the member who left with their
  account is not named. `batch_5_admin_delete_account.sql` 12/12,
  `stage_b_group_log.sql` 13/13, and `phase_1_core_mvp.sql` 30/30 (whose two
  remaining failures were pre-owner-role wordings: the successor of a deleted
  owner, and the taker of a hand-over, are the **owner** now).

- [x] **One reading position, held against the account** (owner, 2026-12-13).
  «اقرأ الآن» everywhere — the wird card, a mazayada session, the Mushaf tab's
  continue card — opens on the page the member was **last shown**, on any device:
  one position, no per-activity copy, no daily reset, saved the moment the page
  changes and never merely because the reader was opened. Server:
  `reading_positions` (private, one row per account) with
  `my_reading_position` / `set_reading_position`, which keeps a navigation only
  when it is newer than what is stored — the claimed moment capped at the
  server's `now()` — and always answers the row that won
  (`20261213010000`, `20261213011000`). Client: the position is kept **per
  account** on the device (page, moment, pending) with the pre-account device-only
  page handed to the first account that asks; the device answers first and the
  account is asked once behind the first frame (adopt a newer page, hand over a
  newer one); a failed push leaves the value pending for the next navigation or
  session; a device with none of its own follows the account's answer, so a fresh
  install opens where the member stopped. Statistics are untouched — the wird, the
  mazayada sessions and every history stay exactly as they were. Only the tab's
  surah/juz/search entries name an exact page (`resumeFromSaved: false`). Proven
  live by `supabase/tests/reading_position.sql` (11 checks) and
  `test/logic/reading_position_test.dart`.
- [x] **Referrals, and five boards to rank them** (owner, 2026-12-13). Every
  account carries its own six-character code (no confusables, assigned by a
  trigger); a member is referred **once** because `referrals` is keyed by
  `invitee_id`; self-referral is refused by the RPC *and* by a CHECK; +5/+5 is a
  ledger row of its own `source`, recomputed from the table so a replay cannot
  pay twice; and only a referral the invitee **read** into being (their first
  finished wird) counts on the invitations board. `global_totals` gained indexed
  `streak` and `invitations` columns moved live by triggers, so
  `get_global_leaderboard` / `my_global_rank` sort an index for all five boards.
  Client: the first-run «هل لديك كود دعوة؟» after the permission prompts (a skip
  is final, an offline code is kept and landed by itself), the exact invitation
  message with the member's own code, the five-board ranking with a podium and
  premium cards. Group invite codes became **four**
  characters, normalised on both sides. Live: `supabase/tests/referrals.sql`,
  with phase 1.5, points-economy and mazayada suites still green.
  > Superseded in part by the **later 2026-12-13 batch** (Batch 8, below): the
  > Profile invitation hub and the «؟» invitation sheet are gone (a Settings
  > gift and a board help modal took their places), and `has_redeemed_invite`
  > now records the fact.
- [x] **The completion card waits for the page turn *past* the wird** (owner,
  2026-12-13, reported on the reader). Landing on the wird's last page no longer
  raises «أنهيت وردك»: the member is still reading that page, so the overlay's
  ordinary «أنهيت وردي» is the manual way to finish there, and the card is raised
  on the one fact that means the wird is behind them —
  `WirdReading.completionDue`, i.e. `saw(lastPage + 1)`. A jump past the wird (a
  slider, a bookmark) is still not a page turn and claims nothing, and opening
  *on* the last page seeds nothing. Proven by
  `test/features/mushaf/wird_reading_test.dart` (landing does not raise it,
  turning past does). First item of the audit below.
- [ ] **Wird & Mazayada engine audit** (owner, 2026-12-13, second request): the
  deep root-cause audit of `personal_page_pointer` vs `current_group_page` vs the
  mazayada sessions, the engine rebuild, and the
  `audit_wird_mazayada_integrity.sql` suite. **Not started** beyond the card fix
  above — the referral work was in flight and was carried to a verified state
  first. The lead established from the code: advancing is already monotonic
  (`greatest(...)`) and the next assignment already starts at `pointer + 1`, but
  the **undo** path assigns `start_page - 1` outright, which can jump the pointer
  back past pages read afterwards and is the most likely cause of the re-read
  report. Carried forward as the next change.
- [x] **1.0.2: 32-bit support, the display fix, and «إحصائياتي» where it
  belongs** (owner, 2026-12-13). A **native** release — the manifest, the
  Android entry point and a second ABI — so it ships as an APK, never as a
  patch:
  - **`armeabi-v7a`**: the release job now builds and signs two APKs — the arm64
    `Khatwa.apk` (the `flutter_patcher` host) and `Khatwa-armeabi-v7a.apk`.
    `update.json` carries `apkUrls` for both while `apkUrl` stays the arm64
    build for clients too old to read the map, and the app resolves its own
    architecture once (`AndroidAbi` over `dart:ffi`) **when it parses the
    catalog**, so a 32-bit phone is never offered an APK it cannot install (the
    installer would refuse it, and "no build for you" reads as *up to date*).
    A patch host is arm64-only by construction, so `PatchController` refuses to
    look for a patch on any other ABI. Proven by
    `test/features/updates/android_abi_test.dart`, six new manifest-selection
    cases, and two patch-controller tests (a 32-bit device reads no catalog and
    asks the engine nothing).
  - **«إصلاح التشوهات البصرية»**: an Appearance switch that starts the app
    without Impeller for the devices where it paints black squares. Turning it
    on asks first («تنبيه هام»; «إلغاء» stays off), turning it off never asks,
    and it works through a marker file that Android's `MainActivity` reads
    before the engine is created — hence the restart. Proven by
    `test/ui/display_fix_row_test.dart`.
  - **Profile**: the «نشاطي» heading is gone, and «إحصائياتي» now sits directly
    under the points card on the card's own soft surface. Proven by
    `test/ui/profile_stats_section_test.dart`.
- [x] **A time the member reads is a twelve-hour clock** (owner, 2026-12-13).
  The reminders screen showed the stored value raw (`13:05`, `21:00`) and the
  group log had its own private copy of the same conversion. One helper now
  (`clockLabel`, `lib/core/time/clock_label.dart`) turns `HH:mm` into
  `1:05 مساءً`, both screens call it, noon and midnight both read `12`, and a
  value that is not a time is shown as itself instead of becoming `12:00`.
  Only the **display** changed: `HH:mm` is still what is stored, scheduled,
  sent and compared, and a countdown stays a duration. Proven by
  `test/core/clock_label_test.dart` (afternoon, morning, noon/midnight, minutes
  padding, and the not-a-time cases).

## Batch 8 — 1.0.3: the invitation modal, the board help, and the dual-track release (2026-12-13, later that day)

- [x] **Redeeming a code is one premium modal** (`RedeemInviteDialog`). The
  first-run question and the Settings gift open the **same** widget, so the
  field, the refusals, the success state and the server call cannot differ. The
  field uppercases and keeps letters/digits as they are typed
  (`CodeTextInputFormatter`), «تفعيل» dies and spins while the server thinks
  (`KhatwaGoldButton`), a refusal states one clean sentence **in place** and
  keeps what was typed, and a success turns the medallion into a check and names
  the points inside the modal. One tap sends one request; the server is
  idempotent behind it (the `referrals` key is the invitee). Proven by
  `test/ui/redeem_invite_dialog_test.dart` (uppercasing, a double tap sending
  one call, a refusal keeping the field, the celebration, dark mode on a small
  screen).
- [x] **The ranking explains itself** (owner, 2026-12-13). The «؟» moved out of
  the board chips and up to the screen's header, beside the filter, and it now
  opens `RankingHelpDialog`: the five boards, each with its glyph and one plain
  sentence, plus the tie rule — scrollable, on the premium surface, in both
  themes. The **periodic** board's metric reads «نشاط اليوم» instead of a bare
  «N نقاط» that looked like the member's lifetime total. A podium name is drawn
  alone and ellipsised, with a small gold «أنت» pill underneath: the bracketed
  `(أنت)` suffix was eating the width long names needed. Proven by
  `test/ui/ranking_help_dialog_test.dart` (all five named, the body scrolls, dark
  mode at a 1.7 text scale on a 320-px screen).
- [x] **Settings carries the invitation as an action, not a card.** The large
  invitation card is gone; the header's gold **gift** opens the redeem modal and
  becomes a **checkmark for ever** once `has_redeemed_invite` is true (tapping it
  then answers «لقد قمت بتفعيل كود دعوة مسبقاً» instead of opening a form the
  server would refuse). «مشاركة التطبيق» now sends the **same** message as the
  invitation system — one constant, `AppConstants.referralShareAr`, and the old
  `_appShareText()` is deleted — and the row spins while it waits for the
  member's code rather than opening a sheet with a hole in it. Proven by
  `test/ui/invite_gift_button_test.dart` and the share-message test in
  `test/logic/referral_test.dart`.
- [x] **Anti-cheat: `profiles.has_redeemed_invite`** (owner, 2026-12-13).
  Monotonic, written by `enter_referral_code` in the **same transaction** as the
  link, reported by `my_referral_stats()`, and protected by a SECURITY INVOKER
  trigger of its own (the `is_app_admin` pattern) on top of the table's grants —
  a member cannot clear it and redeem again. It is a **second witness, never the
  guard**: the RPC asks the flag *and* the `referrals` row, and the primary key
  is the third lock, so no path can pay twice. `enter_referral_code` keeps its
  name — 1.0.2 already calls it, and renaming the redeem RPC would break
  installed clients for nothing. Migration
  `supabase/migrations/20261213016000_invite_redemption.sql`; live proof
  `supabase/tests/stage_e_invite_redeem.sql` (16 checks, 0 failed): a valid code
  pays +5/+5 and sets the flag (only the invitee's), a **second** code is
  refused `already_referred` with nothing more paid, a self-redeem `own_code`, an
  unknown code `invalid_code` leaving the member unredeemed, and the flag
  un-writable from a client.
- [x] **1.0.3 ships for every architecture** (owner, 2026-12-13). A normal
  release — `Khatwa.apk` (arm64) and `Khatwa-armeabi-v7a.apk` — with `update.json`
  naming both under `apkUrls`. The **dual-track** route was started and then
  cancelled: nothing was published for build 4, no `.fptc` and no catalog entry,
  because a full release for everyone leaves a patch for the previous build with
  nothing to do (`PatchController` steps aside for a newer full release). The
  mechanism stays documented and available (`platforms: arm32-only`
  + `apkFor`'s authoritative map) for a change that is genuinely 32-bit-only.
  The `apkFor` rule it left behind is still load-bearing either way: a partial
  map must mean "no build for this architecture", never a silent fallback.
- [x] **The patch catalog can no longer ship an empty card.** `patch.yml` fell
  back to `release_notes/patch_ar.txt`, and an *empty* file — which is what the
  repository held — would have been `cat`-ed into the catalog as empty notes:
  the "what's new" card would have appeared with nothing in it. The fallback now
  treats a missing **or** blank file as absent and uses its own sentence, and the
  file itself carries that generic line instead of being empty.
- [ ] **Offline pre-check on «تفعيل»**: the brief asked for the button to be
  disabled when offline. **Not done, deliberately**: the app has no connectivity
  package, and adding one is a *native* change that would make this release
  unpatchable (`PATCH_NATIVE_CHANGE`) — the exact opposite of what this
  dual-track release exists to do. The design already answers offline better than
  a gate could: the code is **kept** (`PendingReferralStore`) and landed by
  itself, and the modal says so, while a disabled button would refuse a member
  behind a captive portal or a wrong connectivity guess. Recorded here rather
  than silently skipped.
- [x] **The 32-bit build fetches its engine from Flutter's bucket, not Maven
  Central** (owner, 2026-12-13 — after two releases shipped without the 32-bit
  APK). `io.flutter:armeabi_v7a_release` is published to Maven Central, which
  throttles a shared runner's IP with HTTP 429; six attempts with waits up to
  240s still failed, and the documented fallback then published the release
  arm64-only. An init script (`~/.gradle/init.gradle`, written by both `ci.yml`
  and `patch.yml`) declares `https://storage.googleapis.com/download.flutter.io`
  **first** in every project's repositories — same coordinates (pom + jar),
  no rate limit — so the engine never asks Central and everything else still
  resolves from Google/Central. It is an init script deliberately: outside
  `android/`, so `flutter_patcher`'s native fingerprint and every OTA baseline
  stay untouched. The Gradle cache epoch also moved to `v3`, because an existing
  key is never rewritten and the old cache could never hold the arm32 engine.

## Batch 9 — an OTA patch: a quieter gift, your own code, four-character codes (2026-12-13)

Owner's second pass over the invitation work, in the same session.

- [x] **The Settings gift is quiet.** It was a gold-filled chip in the header and
  competed with the screen's own title; it is now the same card-coloured circle
  as the control opposite it, with only the glyph in gold, and the redeemed state
  is a plain muted check. `test/ui/invite_gift_button_test.dart` still holds both
  states.
- [x] **The modal has a «كودك» face.** A link under the field — «ليس لديك كود؟
  اعرض كودك وشاركه» — turns the window into the member's **own** code: big,
  tappable to copy, with «نسخ الكود» and «مشاركة الدعوة» (the one ready message),
  and a link back to entering a friend's. `copyReferralCode`/`shareReferralInvite`
  live in `lib/ui/widgets/referral_share.dart`, so the modal and
  «مشاركة التطبيق» send the same message and say the same confirmation. Proven by
  the new case in `test/ui/redeem_invite_dialog_test.dart`.
- [x] **An invitation code is four characters** (owner, 2026-12-13): the same
  shape as a group's, so it can be read aloud in one breath.
  `20261213017000_referral_code_4.sql` re-mints the generator (4), re-mints every
  code already handed out in one pass, adds the column's own `CHECK` (the shape
  is the column's rule, not the RPC's memory) and tightens the RPC's validation.
  **A previously shared code stops working** — said plainly in the release notes
  rather than discovered later. Client: `referralCodeLength` is 4, the field's
  hint says four, and the formatter caps at four.
- [x] **«مشاركة التطبيق» says what it is for:** its subtitle now reads «ادعُ
  رفقتك إلى خطوة — أعطهم كود دعوتك لتكسب نقاطاً», the existing sentence plus the
  owner's phrase.
- [x] **The ranking help window belongs to the app.** The first version put five
  boxes inside a box on the premium ground, with one row tinted differently to the
  rest — cluttered and inconsistent. It is now the app's own dialog surface
  (`showKhatwaDialog`, the same card/radius/shadow as every other window), one
  tint for all five rows, hairlines instead of nested boxes, the tie rule in its
  own soft strip, and a single emerald «تم».
  `test/ui/ranking_help_dialog_test.dart` still proves all five are named, the body
  scrolls, and it reads at 1.7× text on a 320-px screen.
- [ ] **The engine repository fix is ready but not shipped** — it changes
  `tool/patch_android_release.py` so `settings.gradle.kts` lists Flutter's own
  bucket before Central (the template's `PREFER_SETTINGS` rejects a project-level
  repository, which is how the first attempt failed). It is **deliberately held
  back**: it edits `android/`, which is the host's identity, so it cannot ride an
  OTA patch for 1.0.3+7 — a patch built with it would be refused
  (`PATCH_NATIVE_CHANGE`). It lands with the next full APK, which then records a
  new baseline. Reported as planned, not silently dropped.
- [x] **The member roster's clock is twelve-hour too** (owner's report,
  2026-12-13: the roster still showed `17:45`). The rule had been applied to the
  two screens that were named — the reminders screen and the group log — and the
  roster was never audited, so four call sites passed the server's raw `HH:mm`
  straight into `finishedAtLabel`: the roster row, the member sheet, the day-view
  card and the group-day list. The conversion now lives **with the label**
  (`finishedAtText(hhmm, l10n)` in `lib/core/time/clock_label.dart`), so a caller
  hands over the server clock and gets the app's sentence; all four sites go
  through it, `test/core/clock_label_test.dart` pins the sentence, and
  `test/ui/raw_clock_guard_test.dart` fails the build if any screen under
  `lib/ui` ever calls the label directly again. The server keeps sending `HH:mm`
  — that shape is what is stored, compared and scheduled.
- [x] **Both windows now follow the app's theme** (owner: the invitation screens
  were emerald-only while the rest of the app has day and night, and neither the
  code window nor the ranking help was liked). `premium_dialog.dart` is deleted:
  there is **one** dialog surface, `KhatwaDialogCard` (theme card colour, 26
  radius, the emerald medallion, ink/muted text, a close control, the keyboard
  lifting it), and both `RedeemInviteDialog` and `RankingHelpDialog` are built on
  it. Emerald is the emphasis — medallion, link, primary button — never the
  ground. The field, the code pane, the secondary button and the error line all
  read `dark*`/`light*` pairs, so the two windows are correct in both modes.
- [x] **One update row, and 1.0.4 carries the engine fix** (owner, 2026-12-13). A
  «التحديثات السريعة» status row was built to explain a patch that seemed never
  to arrive, then **rejected by the owner in the same session**: it read like a
  technical dashboard and cluttered Settings. It is gone — widget, strings, test
  — and `test/ui/no_ota_status_row_test.dart` fails the build if it comes back.
  The single «تحديثات التطبيق» row now runs both channels through
  `checkEverything` (full release first, it wins; then the fast update), tested
  by `test/features/updates/check_everything_test.dart`; the member sees exactly
  what they saw before — the release dialog, the top progress strip, and «ما
  الجديد» after the restart. `PatchState` keeps its diagnostics for the code, and
  none of them are displayed. The engine bucket fix ships with 1.0.4 (both APKs),
  which also means patches for the 1.0.3+7 host are refused from here on
  (`PATCH_NATIVE_CHANGE`) — 1.0.4 records its own baseline instead.
- [x] **«رأيك مسموع»: a like now lands on an implemented suggestion too**
  (owner's report, 2026-12-13). The server always allowed it (its only condition
  is "not deleted"), and the card drew the pill — but `SuggestionsNotifier.like`
  searched only the **active** list and returned early otherwise, so every tap in
  «تم تنفيذها» did nothing at all: no heart, no count, no request. It now finds
  the card in whichever list it lives in, updates that list optimistically,
  applies the server's own row (the count it returns) and reverts exactly on a
  refusal. The done list is never re-ordered — a position in like order means
  nothing once a suggestion ships. Proven by a new case in
  `test/logic/suggestions_board_test.dart` (optimistic count, the server's row,
  one call, the active list untouched).
- [x] **The OTA host is deterministic again** (1.0.4 rebuild). `flutter_patcher
  build` runs its own Gradle build **first** in the job, on a cold cache, so it
  fetched the engine from Maven Central and met the 429 — four releases in a row
  lost their host that way, while the *plain* builds after it succeeded because
  the artifacts were cached by then. A warm-up step now builds the plain arm64
  APK **before** the patcher, through the project's patched `android/` (where the
  engine bucket is declared), so the patcher finds everything locally; and that
  same warm-up APK is the fallback, so a failure costs nothing extra. The
  patcher's own report is printed on failure (it used to leave a bare "network"
  sentence with no evidence).
- [x] **The release notes have a signature** (owner, 2026-12-14). Every release
  writes three parts: a **lead line** that changes with the version, the bullets,
  and **the closing du'a, verbatim** — «نسأل الله أن يجعل «خطوة» عوناً لك على وردك،
  وأن يتقبّل منك.» The rule lives in `AGENTS.md` and `docs/RELEASING.md` (with the
  exact sentence to copy), and 1.0.4 is the first release written that way. A
  patch card stays short on purpose: it is a card after a restart, not a release
  page.
- [x] **The periodic boards are rolling, not calendar** (owner's report,
  2026-12-14: the weekly board showed nothing, and «لها مشاكل كثيرة»). It was
  empty because `date_trunc('week')` restarts on **Monday** — today — so the
  range was "today only", and nobody had finished a wird yet. The month would
  have done the same on the 1st. All three windows now roll: today, the **last
  7 days**, the **last 30** — so a board is never blank because a calendar
  turned over. `20261214000000_rolling_period_boards.sql` rewrites
  `group_leaderboard`, `get_global_leaderboard` and `my_global_rank` (the last
  two must agree, or «ترتيبك» contradicts the list it sits under); the labels now
  say «آخر ٧ أيام» / «آخر ٣٠ يوماً» and the help text matches. Applied live and
  verified: day/week/month answered 0/0/6 before, and week now returns the same
  members as the month.
- [x] **The invitation links look pressable** (owner's report, 2026-12-14): the
  two — «ليس معك كود؟ اعرض كودك وشاركه» and «معك كود صديق؟ أدخِله هنا» — are
  underlined, take `colorScheme.primary` (the app's own emerald **pair**, so dark
  mode is no longer a near-invisible mint on the dark card), and the field's hint
  is drawn in ink at 62% instead of the muted tone.
- [x] **Loading shapes look like what they promise.** The podium was one 252px
  slab; it is now the podium — three pods with their avatars, two lines and step
  blocks at the real heights — and the profile card's statistics button is its
  label plus chevron instead of an empty bar.
- [x] **Create Group: a wider look.** Twelve more icons (trophy, award, target,
  trending, timer, pencil, bell, gift, list, hash, key, lock) and four more cover
  colours, **appended** because a stored cover is an index; the label→icons gap
  that read as a stray space is 6px like the rest of the page. No migration: the
  column only checks `length <= 40`.
- [x] **One sentence when the connection goes** (owner, 2026-12-14). The app now
  says «لا يوجد اتصال بالإنترنت — بعض الأزرار والمزايا لن تعمل حتى يعود الاتصال»
  **once per episode**: on the first frame of a session opened offline, and on a
  resume that finds the network gone. `ConnectivityWatch` (wrapping the shell)
  probes with a **DNS lookup of the backend's own host** — no request, no payload,
  and deliberately **no connectivity plugin**, because a native plugin cannot ride
  an OTA patch and because "is Wi-Fi on" is not the question (a captive portal has
  Wi-Fi and no internet). `shouldAnnounceOffline` is pure and tested: staying
  offline is never re-announced, and a recovery re-arms the next drop.
  `test/logic/connectivity_test.dart`.
- [x] **The host was unpatchable because of the engine bucket** (found, fixed,
  1.0.4+10). `flutter_patcher` injects its runtime into `libflutter.so` and
  verifies that binary against the engine manifest first; Flutter's bucket serves
  the same *coordinates* with a **byte-different** `.so`, so three releases in a
  row died with `ENGINE_INJECTION_FAILED` and fell back to a plain APK
  (`ota: false`). The bucket is now **opt-in** (`--engine-bucket`) and is used
  only by the **32-bit** build, which no patcher touches; the step runs after the
  OTA health check so both the health check and the recorded baseline see the
  pristine `android/`. The failure was invisible until the fallback started
  printing the patcher's own report — that printing is what turned "network"
  into a named cause.
- [x] **Strict Golden Rule: never publish a non-OTA release** (owner,
  2026-12-14). Three releases in a row (+8, +9, +10) shipped with `ota: false`,
  each silently without a patch channel and each forcing a 30 MB reinstall for
  the next fix. Now enforced, and the plain-APK fallback is **gone**:
  * `AGENTS.md` has a **Strict Golden Rules** section carrying the rule verbatim;
  * the arm64 build step fails outright when `flutter_patcher` cannot produce a
    host (it used to warn and ship a plain APK);
  * the health check fails on `PATCH_NATIVE_CHANGE` instead of warning;
  * a `Fail fast: the host must be patchable` step reads the `update.json` the
    release would publish and aborts if `ota` is not `true` — before anything is
    uploaded or published;
  * the only exception is the dual-track `platforms: arm32-only` run, which
    publishes no host by design.
  `gh workflow run ci.yml -f drill_ota_gate=true` proves the gate end to end: it
  rewrites the catalog with `ota: false` just before the check, so the run must
  abort and publish nothing.
- [x] **The golden-rule gate is provable, in one script.** `tool/check_ota_gate.sh`
  is what the release job runs before anything is uploaded, and
  `gh workflow run ci.yml -f drill_ota_gate=true` runs an `ota_gate_self_test` job
  that hands the same script a catalog with `ota: false` (it must refuse) and a
  patchable one (it must pass). The release job is skipped during a drill, so the
  proof costs seconds and cannot publish. The first drill attempt did prove the
  *outcome* — the release job failed and published nothing — but it stopped at a
  `BASELINE_RELEASE_CONFLICT` (rebuilding versionCode 11 with different bytes)
  rather than at the gate, which is why the gate was extracted and given its own
  deterministic test.
- [x] **`AGENT_PROMPT.md` — the standing brief** (owner, 2026-12-14). A
  paste-ready prompt for an agent that knows nothing about this project: the
  read-order (`AGENTS.md` → `PRD.md` → `tasks.md` → README → CI → the server →
  docs → design_reference → lib → test), the non-negotiables, the Termux reality
  (no Flutter/Android SDK, `./tool/preflight.sh`, CI is the verifier), the work
  loop, the release/patch law with the golden rule, a **docs index** answering
  "which file answers which question" for every document in `docs/`, and a
  *traps we have already paid for* list (analyzer-only findings, protected
  `Notifier.state`, `ScreenUtilInit` in tests, gated Localizations, a YAML scalar
  with two colons, ARB parity, the engine bucket vs the patcher,
  `BASELINE_RELEASE_CONFLICT`). Linked from `AGENTS.md` (near the top) and both
  READMEs, and itself under the same rule: it is updated in the same change when
  the repo's shape changes.

- [x] **Owner batch — multi-group audit, settings/limit fixes, anti-cheat,
  referrals, suggestion author & reply (2026-12-15).** Audited live and in code,
  then fixed the parts that were provably broken:
  * **Settings would not save** once a limit was granted: `update_group` refused
    any `p_max_members` above 10, so a form that posted the whole row failed on
    an unrelated field. It now keeps or lowers the granted limit; only a *raise*
    past `max(10, current)` needs a request. The `member_limit_requests` CHECKs
    and `review_member_limit_request` now agree with the documented 300 ceiling
    (they stopped at 50 while the request RPC accepted 300).
  * **Repeatable requests** were already correct at the DB (the unique index is
    partial, `status='pending'`); a new request is allowed the moment the
    previous one is settled.
  * **«15 ← 15»**: with no assignment yet, `uiTodayWird` used the group's
    `currentGroupPage` for *both* ends, so a 5-page group rendered a one-page
    range. It now shows the portion the group is about to hand out. The stale
    `pages_per_day=1` that produced it could not be corrected because of the
    save bug above.
  * **Today leaked a finish across groups**: `_finished`/`_nudgedOut` were reset
    only by the pill chooser, so a notification tap into another group painted
    it as finished. They reset on any group change now.
  * **Mazayada session** was one device-wide slot; it is keyed by assignment now,
    and both it and the wird count only the next sequential page.
  * **Anti-cheat**: `completionDue` requires `isComplete`, a jump never sets
    `passedTheEnd`, a wird opens at its own start when the saved page is outside
    it, and the reader says «يبدو أنك انتقلت لصفحة بعيدة…» instead of
    congratulating.
  * **Referrals**: `enter_referral_code` is response-idempotent (a replay of the
    same code returns the success, not `already_referred`), confirms at once when
    the invitee already reads (existing pending rows backfilled), and the Edge
    Function renders `referral_joined` (it had no case, so the notice was a blank
    «خطوة»). The offline pump had **no consumer** and is now driven by the
    connectivity watch; the modal has a 15 s timeout and can no longer hang.
  * **Suggestions**: `author_id` (admin-only, never in a public RPC),
    `admin_reply_suggestion`, `admin_list_suggestions`, a push to app admins on a
    new suggestion, and an in-app-only like notice.
  Deferred (documented, not silently dropped): the 3-column admin users grid and
  its per-user action sheet, the admin-reply/author widgets, and server-side
  reading-log validation (the client gate lands first; build-11 clients are
  accepted until patched).

- [x] **Reset permissions (owner, 2026-12-15) — the server half is built and
  verified live.** App admin: any user, any group, or global. Group admin: only
  a plain member of their own group, never global, never another group, never
  another admin, never the owner. Regular member: never. Enforced in
  `assert_may_reset` (the RPC), not by hiding a control. A persisted marker
  (`member_resets`) plus BEFORE INSERT guards on `points_ledger` /
  `leaderboard_days` mean a recompute can never bring the points back. Every
  allowed call is audited. `supabase/tests/batch_8_member_resets.sql` — 18
  checks, green live. Design of record: `docs/reports-penalties.md`.
  Still open: the admin member-sheet actions that call these RPCs (they arrive
  with the unified member sheet).

- [x] **A reply reaches the suggestion's author (owner, 2026-12-15) — server
  half built and verified live.** A trigger on `suggestions` queues
  `suggestion_admin_reply`: the first reply pushes once and lands in the inbox;
  an edit never pushes again and only refreshes the card while it is unread;
  the author's own admin reply, and a legacy suggestion with no author, notify
  nobody; the message is «الإدارة» and never a name. No switch owns the kind.
  `supabase/tests/batch_8_suggestion_reply_notice.sql` — 12 checks, green.
  Edge `send-notifications` renders it (v20) and now carries `suggestion_id` in
  the push data. Still open: the in-app route for that payload (deep-link work).

- [~] **Notification deep links (owner, 2026-12-15) — partly built, verified on
  CI.** Every tap now marks its card read (the sender carries the row's own
  `notification_id`), and a notice about a suggestion opens «رأيك مسموع» on that
  idea instead of a group's wird (`openSuggestionProvider`, the same
  value-not-a-route rule as Today). Cold start, background and foreground all
  end in the same `_open`. Still open: the inbox row does not route yet
  (`UiNotification` carries no `data`), `admin_new_suggestion` does not switch
  the board into admin mode, no Android notification tag, and the widget tests
  for payload → route. See `docs/notification-deep-links.md`.

- [ ] **Local reminders — audited, not built (owner, 2026-12-15).** The day-end
  warning exists as `ReminderSlot.evening` (22:00) but its words are not the
  owner's and delivery is unreliable: `syncAll()` cancels everything *then*
  reschedules (non-atomic — a kill between leaves no reminders at all),
  `cancelAll()` sweeps unrelated notifications, a never-opened «التذكيرات»
  screen means an empty known-groups list while the master switch claims ON,
  the OS permission is only requested inside that screen, and only one day ahead
  is armed. The server's afternoon/evening reminders were removed in
  `20261211132000`, so there is nothing to dedupe with. Audit and the proposed
  non-repeating next-occurrence design: `docs/local-reminders-audit.md`.

- [~] **Local reminders — slice 1 built (owner, 2026-12-15).** `syncAll` arms
  before it cancels and `cancelAll()` is gone: reminders are cancelled by the
  app's own `(group, slot)` ids, so a kill mid-sync can no longer leave the phone
  with no reminders at all, and nothing that is not ours is swept. The day-end
  warning now reads «أنهِ وردك قبل أن ينتهي اليوم» with a 21:30–23:00 band, and a
  reserved-id test notification can prove the channel. Open: the non-repeating
  2–3-day planner, user-level scheduling, permission status rows, the settings
  screen, and the tests. See `docs/local-reminders-audit.md`.

- [x] **Reports & penalties — schema, RPCs and effects (owner, 2026-12-15).**
  `20261215050000_reports_penalties.sql`: `reports.category` + `resolution`, the
  `penalties` table (scope, type, params, required reason, window, lift,
  report_id), `admin_report_list` / `admin_report_resolve` /
  `admin_penalty_apply` / `admin_penalty_list` / `admin_penalty_lift`, the
  `is_muted` question, the `penalty` notice (a kind no switch owns) and three new
  audit actions. Every RPC opens with `assert_may_reset`, so the permission
  matrix is stated once. The reporter's identity goes to the group's own admins
  and app admins, never to the target.
  `supabase/tests/batch_8_reports_penalties.sql` — **25 checks green live**.
  The **UI** is now built (2026-12-15): the Supervision tab opens
  `ReportsPenaltiesScreen`, the report form stores the reporter's category, and
  the member sheet carries the sanctions history.
- [x] **The sanction ladder (owner's decisions, 2026-12-15).**
  `20261215100000_sanction_ladder.sql`: length is a **preset** the server turns
  into a window (`mute` 24h/7d, `group_ban` 7d/30d, `app_ban`/`suspend` 7d/30d)
  and a client-supplied `p_ends_at` is refused (`preset_required`), so no caller
  sets an arbitrary window while a shipped call that names none still works;
  **no automatic escalation**; a `suspend` is enforced server-side by one
  BEFORE-trigger `refuse_suspended` on every table a member-facing write lands
  in (finishing, bidding, nudging, reporting, suggestions, redeeming,
  creating/joining) plus a `profiles` UPDATE guard, all raising the one code
  `account_suspended` while reading stays open; expired sanctions stay recorded;
  and every sanction read carries `server_now` for a countdown measured against
  the server's clock — never the device. `my_sanction_state()` feeds the app's
  kind notice on اليوم.
  `supabase/tests/batch_12_sanction_ladder.sql` — **48 checks, green in the
  isolated harness.**
  Enforcement wired earlier for **mute** in `20261215060000_nudge_respects_mute.sql`
  (`nudge_member` refuses `you_are_muted`); batch 8 is **27 checks green
  live**.

- [x] **Wird pointer integrity (owner's reports, 2026-12-15).**
  `20261215110000_wird_pointer_integrity.sql`: two production reports, one
  defect — the schema recorded where a group's reading had *reached*
  (`current_group_page`) but never where its khatmah *begins*, and
  `create_group` parked the creator's pointer at `0` while the join path parked
  a joiner at the group's page. So a group starting at page 22 offered its
  creator **1→26** (a backlog from page 1 that was never part of the khatmah),
  and an edit back to 20 moved the front line but left every pointer above it,
  so a member sat at 22→26 and the app said «متقدم» for ever.
  Fixed with `groups.khatmah_start_page` (backfilled from the earliest
  `due_start_page` of the current khatmah), a defaulted `p_start_page` on
  `create_group`, an `update_group` that re-bases parked pointers and locks the
  row, `refresh_today_assignments` also rewriting `start_pointer`, a floor in
  `distribute_daily_wird`, `restart_khatmah` returning the start to 1, and
  `repair_khatmah_start_pointers()` as the one-time, idempotent repair that only
  lifts a pointer below the khatmah or parks one with no reading behind it.
  `supabase/tests/batch_13_wird_pointer_integrity.sql` — **39 checks, green in
  the isolated harness**, starting from the two reports reproduced red.
  Same change: the Today header's avatar carries a **gear badge** (the avatar
  always opened Settings; nothing said so), and «إرسال الاقتراح» now answers
  every tap instead of silently ignoring a title under eight characters.

- [x] **Member profile summary + shared groups (owner, 2026-12-15).**
  `20261215070000_member_profile_summary.sql`:
  `member_profile_summary(p_group_id NULL, p_user_id)` — group-scoped facts
  (role, personal streak, joined date, the seven-day week) only when the caller
  is a member of that group; app-wide public-safe totals otherwise; `capabilities`
  (`is_self`/`can_nudge`/`can_report`); `shared_groups` (≤5 groups both are in,
  carrying cover/icon/picture/member_count), never about oneself and never a
  group only one belongs to; **no email, phone, FID, IP or token in the shape**.
  `supabase/tests/batch_8_member_profile_summary.sql` — **16 checks green live**.

- [x] **Notification inbox routing — all types (owner, 2026-12-15).**
  A tapped inbox row now marks read and travels the value road a push uses:
  suggestion notices open «رأيك مسموع» (`OpenSuggestion.requestBoard`), every
  group event opens **that group's** Today. The decision is the pure
  `notificationTarget` (`lib/ui/models/notification_target.dart`), tested in
  `test/ui/notification_target_test.dart`; `UiNotification` now carries the
  server's own `type`.
- [~] **Master Batch UI** (partly built, 2026-12-15): the admin
  reports/penalties screen over the new RPCs and the member sheet's sanctions
  history are live (`20261215090000_reports_penalties_ui.sql`, `batch_11`), and
  the old inline reports list in Admin Settings is removed. Still open: the
  global `AppImageViewer` and the shared-group selector (`MemberProfileSheet` v2's
  `onSelectGroup`, which ships with PR #16).
- [x] **Reports admin-only + penalty fixes + profile group + create-group privacy**
  (owner device-test round, 2026-12-28).
  `20261228050000_reports_admin_redesign.sql` + `20261228060000_admin_profile_group_and_join_order.sql`
  (applied live): reports queue/settle/delete app-admin only; every group/global
  report notifies all app admins (`report_received`); group admins lose the
  reports entry/notices; report form removes category and names «إدارة التطبيق»;
  redesigned reports desk and penalty dialog with varied sanctions and report
  deletion (`report_deleted` audit, penalty unlink, notices removed); penalty
  fixes (`pages_reset` resets pages, partial `points_deduction` amount via
  `admin_adjust_user_totals`, `streak_reset` all tables, richer `penalty`
  payload); `member_profile_summary.member_group` for app-admin profile group
  only (`20261228070000`: withheld from the member's own profile);
  `admin_users_list` orders by auth account join date (never last sign-in) and
  shows «انضم في …». Create Group screen has no default privacy and requires an
  explicit choice; icon grid spacing matches the colour row (`GridView` padding
  zero). Report phone notifications are explicitly push-enabled for app admins
  only and a phone tap opens the reports desk; Groups green card adds a centered
  group icon and the clear hint «إن كنت تبحث عن مجموعة ولم تجدها، اضغط على
  الرمز وأدخل الكود، أو أنشئ مجموعة.» plus a compact search-to-section gap.
  `send-notifications` v30 deployed with `verify_jwt: false`;
  `reports_admin_redesign.sql` + updated batch 8/11/14 and `render_test.mjs`
  green.
- [ ] **Reading-log validation** (not started): ordered pages + dwell in
  `complete_wird` / `record_mazayada_session`, legacy build-11 accepted with caps.

- [x] **2026-12-31 audit + full offline mode.** Mazayada uncapped points/pages,
  25s single-timer dwell (completion window rules), state-aware guarded bid
  sheet, realtime/pull refresh fixes, increase/new-session notifications,
  admin adjust safe pointer/optional reason/result UI, kick wording already
  done, full ordered offline queue + background WorkManager sync + server
  late-action window. Offline keeps the same screen/design with saved data and
  only a centred «بيانات محفوظة» label on Today's wird card (no offline card,
  strip or announcement; deleted permanently). Mushaf tab shows today's wird
  card with «اقرأ الآن»; Group screen (all tabs) and the remaining dynamic
  screens gained pull-to-refresh with a clear failure toast and old data kept.
  Migrations `20261231100000_mazayada_pages_admin_audit.sql`,
  `20261231110000_offline_sync_server.sql` and
  `20261231120000_pointer_sync_and_session_refresh.sql`; tests
  `mazayada_audit.sql`, `offline_sync.sql`, `offline_sync_test.dart`,
  `offline_saved_label_test.dart`, updated dwell/admin/render tests; docs
  `docs/offline-mode.md`, `docs/loading-and-caching.md`,
  `docs/mushaf-reader.md`.

- 2026-12-31 (addendum): offline card deleted permanently (skeleton first, then
  same screen with saved data and centred offline label), Mushaf screen reverted
  to pre-card state, Wajed Shaker mazayada corrected to +3 with pointer 120
  (next start 121), large-bid audit, mazayada session auto-close on reader/app
  exit/kill with 25s last-page rule, group-size finish/bid push rules, nudge
  limits, removal of daily-winner and weekly-summary notifications, weekly/
  monthly top-three season announcement popup, 7-day notification retention,
  unified reading position for every reader entry with immediate exit save and
  offline upload, and exact owner share message.
