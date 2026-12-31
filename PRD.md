# PRD — Group Quran Wird App
## Product Requirements Document — Back End Only

> **Important note about the scope of this document:**
> This document is a PRD, not a BRD.
> This document is for the **Back End only**. It contains no mention of screen design, user interfaces, or visual user experience, because the product owner has not agreed on the design yet and has not discussed it. The Back End is finished first, and then the screen and interface design phase starts in a separate document.

- **Product:** A daily group Quran wird app, online, with a group and personal streak.
- **First platform:** Android only.
- **First language:** Arabic only, with infrastructure for English in the future (i18n from the start, without actual translation now).
- **Price:** Free, free, free, completely free, for the sake of God, as charity and reward. No ads, no subscription, no in-app purchases, no payment methods.
- **Mushaf reference:** the Madinah mushaf as **text**, in the QCF v2 (1421H) print — `code_v2`/`line_v2`, 604 pages, 15 lines each (8 on the two openings) — as decided 2026-12-16 (replacing the Stage E printed page images). The **layout pack and the two tafsir books are bundled** in the APK; the app downloads only the **page fonts**, one small font per page, the first time a page is needed, and keeps them on the phone for the life of the install. **Nothing of the Quran ever comes from our server.**
- **Date:** 2026-12-07
- **Product owner and app admin:** Hassan Al-Muhammad

---

## 1. Vision and Goal

### 1.1 The Problem
Many people want to read the Quran every day, but they stop after a few days because they are alone, and there is no one to remind them, hold them accountable, or encourage them.

### 1.2 The Solution
A group wird app: a group of friends chooses a daily number of pages, and the app sends them the required pages every day. Each member presses "I finished my wird" when they finish. Those who read are shown as having read, and those who did not read are shown as not having read, and the group and personal streak motivates everyone to continue. The intention is the reading itself, not only the streak.

### 1.3 Product Goals
1. The user reads their wird every day without interruption.
2. The group is a motivation, not a collective punishment because of one person's mistake.
3. The app works fast and without problems, on the free plan only, and without reaching its limits quickly.
4. The Back End is very, very strong, without any failure, taking into account all scenarios, edge cases, and weak internet.

### 1.4 Out of Scope in This Document
- Screen and interface design (a later, separate phase).
- iOS and Apple Login (the app will not be published on Apple).
- Building or buying a website or Domain (no Domain will be bought, Cloudflare will not be used, and no infrastructure will be prepared for it). The static public landing page `https://7sn-17.github.io` is linked only from share copy and QR codes.
- Making money in any form.
- Audio and translation inside the reader (advanced phases, if any, in a later document). **Tafsir is no longer out of scope:** since 2026-12-16 the reader carries two bundled tafsir books (الميسر and المختصر), read offline from the selection — see `docs/mushaf-reader.md`.
- Details of the khatmah certificate (left for the end).

---

## 2. Users and Roles

### 2.1 Regular User
- Logs in with Google only.
- Joins groups, reads their daily wird, presses "I finished my wird", bids extra pages, sends "Keep it up" to friends, earns points and freezes.

### 2.2 Group Admin
- The person who created the group.
- Can: kick an inactive or disruptive member, change the daily number of pages, regenerate the invite code, convert the group from private to public and vice versa, appoint a successor as admin, end or delete the group, restart a new khatmah after a khatmah finishes. Reports are handled by the application administration only (owner, 2026-12-28); group admins have no report queue or report notifications.
- Admin features are not in the first version (MVP), but in advanced phases, except for basic creation and kicking as needed.

### 2.3 App Admin (Super Admin — Hassan)
- The owner of the app.
- Can: ban a violating user's account, ban their IP from the app, review every group and global report, apply penalties (warning, mute, points deduction, pages/streak reset, group/app ban, temporary suspension), delete reports from the log, and manage violating public groups. In the app-admin user profile the current group of the member is shown, and the users list is ordered by application joining date (not last login).
- These features are in advanced phases, and expand when needed to protect and improve the app.

### 2.4 General Role Rules
- A user cannot mark another person as finished. Each person marks only themselves.
- An admin cannot mark a member as finished.
- The app admin does not manually edit any user's reading or points, except in a proven report case.

---

## 3. The Core Constraint: Free Plan Only

This is a binding design constraint, not a preference.

### 3.1 Principle
- All services used are free only.
- The free plan limits must not be reached quickly.
- The design is simple, and does not consume without need.
- No sending many messages to the server, and no many queries without need.
- There is cache everywhere possible, to reduce requests.

### 3.2 How This Is Achieved
1. **The mushaf never touches our server:** every page is a printed image the app downloads straight from its public source and caches permanently on the device, so the server never sends mushaf data and the app carries no Quran payload (`docs/mushaf-reader.md`).
2. **No Edge Function call for every press:** The "I finished my wird" button writes directly to a table in the database. A trigger inside the database updates the streak and points, without an extra call.
3. **Only two scheduled jobs per day:**
   - A job at 6:00 AM Syria time: distributes the day's wird to all groups in one batch.
   - A job at 12:00 AM Syria time: calculates streaks and winners and points for all groups in one batch.
   - No job per group and per user.
4. **Notifications in one batch:** One notification per group, not one notification per person in a separate loop.
5. **Realtime only on events:** One channel per group, and an event only when something happens (finish, bid, nudge). No polling, no repeated question every second.
6. **Leaderboard precomputed:** The daily, weekly, and monthly leaderboard is calculated once a day and saved in a ready table, and is not calculated with a heavy query every time a user opens the leaderboard.
7. **Images:** In the first version no image is stored at all. The image is only the Google profile picture URL, stored as text. Cost is zero.
8. **Queries:** No `SELECT *`, and no fetching all members and all days every time. Fetch only what is needed, with pagination for leaderboards and long lists.
9. **Usage monitoring:** Daily usage is recorded (number of writes, number of Edge Function calls, database size). At 70% of any limit, the product owner is alerted. At 90%, non-essential features are paused temporarily (such as non-essential notifications) until action is taken.

### 3.3 What If the Free Limit Ends? — Exit and Migration Plan
This question must have a ready answer before it happens, not after.

**The backup — what is it for?**
- A weekly manual backup of the database (`pg_dump`), saved outside Supabase.
- Its purpose: if the free project stops, or is deleted by mistake, or exceeds the limit, user, group, streak, and points data are not lost. Without it, everything is lost.
- At least the last 4 weekly backups are kept.

**Migration plan when the limit ends:**
1. The data is in standard Postgres, and is not locked into Supabase. Any other Postgres accepts it without changing the tables.
2. Options, in order:
   - a. Upgrade Supabase to a paid plan temporarily (only when really needed, and by the product owner's decision).
   - b. Move to another free Postgres (such as Neon on the free plan) with the same tables, changing only the connection URL.
   - c. Self-host Supabase on a cheap server, with the same code.
3. FCM notifications stay as they are, because they are Firebase and not Supabase, and are not affected by the migration.
4. Custom images (in advanced phases) are in ImageKit, not in Supabase Storage, so they are not affected by the migration.
5. No migration step is taken until the backup has been tested by restoring it in a test environment, and confirming that all data is correct.

---

## 4. Technologies — Distribution by Speciality

The principle: **Distribute tasks, do not distribute data. There is one single source of truth.**

| Service | Task | What it does NOT do |
|---|---|---|
| **Supabase** | The only source of truth: Postgres, Google Auth, Realtime, Edge Functions, scheduled jobs `pg_cron` | Does not store images, does not send notifications directly |
| **Firebase** | FCM for notifications only, Firebase Analytics for statistics, Crashlytics for crashes | No Firestore, no Firebase Auth, no second database |
| **ImageKit** | Storage and optimisation of custom images (resize 200×200, convert to WebP) — **in advanced phases only** | Not used in the first version |
| **Cloudflare** | **Not used at all.** No Domain, no infrastructure for it, no preparation for it | — |
| **GitHub Actions** | Automatic testing of the code before publishing | — |

### 4.1 Why This Distribution Is the Best
- Each service does the thing it is strongest at.
- There is no sync between two databases, no conflict, and no double cost.
- If one service fails, the rest work, and the core data is not lost.
- Each service carries only a small part of the load, so no service reaches its limit quickly.

### 4.2 The API Gateway
- There is no external paid API Gateway (such as AWS API Gateway).
- The built-in Supabase gateway **PostgREST** is the gateway: it receives all app requests, and protects them with Row Level Security (RLS), and each user sees only their own data and groups.
- Edge Functions are behind the same gateway, for scheduled jobs and notifications only.
- No other gateway is needed in the first version.

### 4.3 Statistics
- **Internal statistics:** From the database itself, with one query per day: number of users, number of groups, number of people who finished their wird today, number of broken streaks, number of bids. Saved in a daily statistics table, and not calculated every time.
- **Usage statistics:** Free Firebase Analytics, because it is already with FCM and Google, and almost without limits. It sends nothing about a specific person's reading, only general events (app opened, group created, wird finished).
- There is no external statistics service that sends every event, because that would consume the free limit.

---

## 5. Login, Account, and Profile

### 5.1 Login
- **Google only.** No Apple, no email and password, no phone number.
- Reason: the app will not be published on Apple.
- The name and picture are taken from Google on first login.

### 5.2 Profile
- The user can edit their name, and the new name is saved in the database, and remains even if they log out and return.
- The user can change their picture:
  - In the first version: choose from Google pictures only, or keep their current picture. No file upload.
  - In advanced phases: upload a custom picture to ImageKit, with a maximum of one picture, and small in size after optimisation.
- Fields: `id` (from Auth), `google_id`, `display_name`, `avatar_url` (text URL only), `created_at`, `last_seen_at`.

### 5.3 Account Deletion
- There is account deletion, as Google Play requires.
- On deletion: their personal data is deleted, their membership is removed from all groups, and group streaks do not break because of their deletion.
- If they are a group admin, the admin is transferred before deletion, according to the admin transfer rule in Section 6.5.

---

## 6. Groups

### 6.1 Creation and Limits
- Minimum number in a group: **2**.
- Maximum number in a group: **10**. Reason: each extra member increases the risk of breaking the streak, and increases notifications and sync. 10 is a reasonable number and does not cause problems.
- A user belongs to **exactly one active group** at any time (or none before the first join). Pages read, points, streak, completed khatmas and the personal pointer are personal property and are never deleted/reset/reduced by leaving, joining, migration or group deletion.
- Joining or creating another group while in one asks for a concise confirmation and then leaves the current group atomically (admin passes to the oldest remaining member; a sole member's group is deleted). A user ahead of every member/bid of the target group is refused (`ahead_of_group`) with a bidder exception.
- When creating a group, its creator sets: the name, its type (private or public), the daily number of pages, and it always starts from page 1.

### 6.2 Invite and Joining
- **Invite by code only.** A 6-digit code.
- **No direct invite link.** An invitation carries the group code and the public website link (`https://7sn-17.github.io`), never a link that joins automatically.
- With the code the person **asks** to join, and the admin approves or refuses (owner's decision, 2026-12-09; before this the code joined immediately). The admin can still kick afterwards.
- The admin can regenerate the code with one press, and the old code stops working immediately.
- Joining a public group: from the list of public groups, without a code, and joining is immediate, with no approval.
- A request is one per person per group and can be withdrawn. The pending list exists only for a private group that asks for approval.

### 6.3 Private and Public Groups
- **Private:** By code only, does not appear in search.
- **Public:** Appears in the list of public groups, and anyone can join it. This is for people who have no friends and want to read with people.
- Anyone can create a public group.
- The admin can convert their group from private to public and vice versa.
- Converting from public to private does not remove current members, but prevents new members from joining without a code.
- The switch is one setting (`groups.join_policy`): `open` = public and direct, `approval` = private with the code then the admin's decision (the default), and `code` = private with the code joining at once and no approval. The owner confirmed these three group types (2026-12-09).

### 6.4 Joining in the Middle of a Khatmah
- A person who joins a group that is ahead of their personal page owes the full contiguous backlog from their personal pointer to the group's current wird end (no daily cap or splitting); it stays displayed until done. Their personal streak carries over, never reset by joining.
- If their pointer is ahead of every member/bid of the target group the join is refused; a bidder reaching their page allows joining and their already-read pages count as bidding without new points for those pages.
- Today shows the backlog as `من الصفحة X إلى الصفحة Y` with the remaining count; in-app reading moves the displayed start to the reader's current page live in both directions (backturning moves it back), while the personal furthest pointer never regresses on sync, migration or group edits. The next day's assignment starts from the last page the member actually stopped on (`current_page`; an unopened missed day carries its start), never from a furthest pointer advanced by a page that was merely opened, so the backlog stays until done. Opening a wird from the app uses the server's page, not the account-wide saved Mushaf position. Backlog/late pages count in the pages total/ranking and earn 1 point per two backlog pages completed per day (an odd page waits for a second backlog page the same day); «أنهيت وردي» credits the whole assignment (trust rule).

### 6.5 Admin — Transfer, Kick, and Ending
- **Kick:** The admin can kick an inactive, disruptive, or always streak-breaking member. A kicked member cannot return with the same code if it was regenerated, and cannot return to a public group if they were banned from it.
- **Admin transfer:** If the admin wants to leave the group, they can choose a person to be admin instead of them. And if they leave without choosing, the **oldest member in the group becomes admin automatically**, so the group is not lost.
- **No temporary pause:** There is no temporary pause for a group. If the admin pauses the group, this means they ended it, and the group goes to the "finished" state, and does not return.
- **Ending and deletion:** The admin can end or delete the group, and restart a new khatmah from page 1 after a khatmah finishes.

### 6.6 A Member Leaving
- Leaving never touches the member's personal pages, points, streak, completed khatmas or reading pointer.
- If the departing member is the admin, admin transfers automatically to the oldest remaining member (earliest join date), who is notified. If they are the sole member, the group is deleted. These rules apply to manual leave, join-elsewhere, create-new and migration.
- If the member left after finishing their wird on that day, their achievement on that day remains counted for the group on that day only, and is not counted on the following days.

---

## 7. Daily Wird

### 7.1 Start and Sequence
- The start is always from **page 1**, in sequence, page after page until page 604.
- The user does not choose a start page.
- After finishing 604 pages: a celebration and a khatmah certificate. The admin can then: restart a new khatmah from page 1, or end the group, or delete it.
- **A missed day is a backlog, not a permanent lag.** The day's wird ends where the group's portion for that day ends, so whatever the member still owes is prepended to it as one contiguous range: with 20 pages a day, a member who missed yesterday reads 40 pages today (yesterday's 20 + today's 20) and catches up completely. One finish clears it.
- **Everyone finishes on the group's last day.** A member who never catches up is simply marked as not completed on the certificate; the khatmah still closes for the group. Once the group pointer reaches 604, the group hands out no more wirds until it is restarted.
- **Reading ahead does not break the rule**: a member who bid (Section 10) keeps receiving their own next pages each day until they finish or the group catches up.
- The one exception to the daily rhythm: a member who has read all 604 pages has nothing left, so they receive no wird until the khatmah restarts. A restart is a genuine new reading cycle: total pages read stays cumulative forever (604 + 5 = 609), pages of the new cycle earn points again, and the no-double-points rule applies only within the same reading cycle (transfer/bidder exception), never to a new khatmah cycle.

### 7.2 Number of Pages Per Day
- A free number chosen by the group creator on creation, with no upper limit imposed by the app, with quick options to press: 1, 2, 5, 10, half a Juz (10 pages), a Juz (20 pages).
- Changing the number of pages in the middle of a khatmah: the admin can change it, but the change applies **from the next day**, not from the same day, so the wird sent in the morning is not confused.

- **The member's wird = the unread pages up to the end of the day's portion.** If the member is behind, it starts at their unread page and ends at the end of the group's portion (backlog + today). If they are up to date, it is exactly the portion. If they are ahead, it is their own next batch.
- **A bid never changes anyone else's portion**: it only moves the bidder's own pointer forward (Section 10.2).

### 7.3 Timing — A Binding Rule
- **Syria time is the only judge:** `Asia/Damascus`.
- **Server time is the judge, not the user's phone time.** This prevents cheating by changing the clock.
- **Sending the wird:** At **6:00 AM** Syria time, every day.
- **End of the day:** At **12:00 AM** Syria time.
- **No grace period after midnight.** The user has the whole day, so there is no need for a grace period.

### 7.4 The "I Finished My Wird" Button
- One press and it is done. No forcing to stay on the page, no minimum time, no scroll tracking. Trust is the basis in the first version.
- **Undoing a mistake:** If they pressed by mistake, they can cancel that they finished, **before 12:00 AM on the same day**. After midnight there is no undo.
- **Preventing duplication:** Each finish operation has a unique number (Idempotency Key). If they press twice quickly, or the internet disconnects and returns, it is counted only once.
- **Without internet:** If they finish without internet, the finish is saved locally in the app, and syncs as soon as the internet returns, with the real finish time. If the real finish time was before midnight, it counts, even if it reached the server a few minutes after midnight because of weak internet. If it was after midnight, it does not count.

---

## 8. Streak — The New Logic

This section is the most important change in this document, based on the product owner's note: if the streak is the main thing and it breaks because of one person, users' intention becomes the streak and not the reading. Therefore the streak was split into two streaks, and the group's punishment was softened.

### 8.1 Personal Streak
- Each user has a personal streak.
- It increases by +1 every day they finish their wird.
- **It breaks and returns to zero immediately** if they do not read for one day, without any tolerance, unless they use a freeze (Section 9).
- This streak is the responsibility of the person themselves only.

### 8.2 Group Streak
- The streak of days on which the group as a whole succeeded.
- **70% threshold (owner, 2026-12-29):** a day succeeds when **at least 70% of the expected members completed their wird** that day (`completed * 100 >= participants * 70`), and the group streak grows by one. It is not tied to one member and does not require 100%.
- **When fewer than 70% complete:** the group streak breaks and returns to zero immediately.
- Personal freezes do not rescue or block the group streak; the group result is purely the 70% threshold.

### 8.3 What Members See
- It shows who finished and who did not finish each day, by name and picture.
- It shows the number of days of the personal and group streak.
- The group streak shows its live length; a frozen personal streak shows the ice/snowflake mark instead of the flame wherever the streak is displayed.

---

## 9. Freeze (new system, owner 2026-12-29)

### 9.1 Rules
- Freezes are **earned by actual commitment days**, never bought with points.
- Required days per freeze: 7, 14, 21, 28, then ×1.5 after the fourth (42, 63, 95, 142, 213, 320 …); cumulative days: 7, 21, 42, 70, 112, 175, 270, 412, 625, 945 …
- A member has a stock of available freezes, a total earned count and a current streak-cycle difficulty/progress. Using a freeze reduces the stock only; it never resets earned count, difficulty or progress.
- A freeze day is not a commitment day and earns no daily points.
- **Automatic use on absence:** at midnight, a pending wird with an available freeze consumes one freeze automatically, protects the personal streak and marks the day frozen. With no available freeze, the streak resets to zero and the streak-cycle difficulty/progress resets (lifetime earned freezes are kept).
- **Absence penalty:** every missed or frozen day deducts 10 points from the available balance, down to zero (never debt). The deduction is booked as a durable absence-penalty adjustment.
- Freeze earning and automatic use send phone push notifications (riding the «السلسلة» switch).

### 9.2 UI
- Manual freeze buying/activation is removed from Today and Group screens; the old per-group freeze switch is removed from Group Settings.
- The Statistics screen carries the freeze card: available stock, total earned, commitment days, next freeze and animated progress, plus automatic-use explanation.
- A user whose latest settled day is frozen shows a snowflake instead of the flame anywhere their streak is displayed.

---

## 10. Bidding — Extra Reading

### 10.1 The Idea
- After the user sees today's wird, they can press "Bid" and choose extra pages: +1, +2, +5, +10, or a free number. The bid may be placed **before or after** finishing the day's wird: bidding is extra reading, and having read the day's pages does not close the door to committing to more of them.
- The extra pages are **future pages**, i.e. the pages that come after the group's wird on the same day.
- The bid cannot be *completed* before the wird is: finishing the extra pages while the day's own pages are still owed is refused (`complete_bid`), because the wird comes first.

### 10.2 Extra Pages Do Not Give Days Off — A Binding Rule
- Example: the group's wird today is page 10, and the wird is one page per day. If the user bids +10, they read today from page 10 to 20, i.e. 11 pages.
- On the next day, the group's wird will be page 11, and they have already read it. **They are not told that they finished, and they are not given a day off.**
- Instead, they are sent alone a new page they have not read: page 21. And on the day after that page 22, and so on, until the group catches up with them after 10 days, and they return to being in sync with it.
- In this way: every day they must read, and bidding is a way to advance and read more, not a way to escape reading.
- Technically: each user has a personal page pointer (`personal_page_pointer`), independent of the group pointer (`group_page_pointer`). The user's daily wird = the new pages after their personal pointer, with the same number of pages as the group on that day.

### 10.3 If They Fail the Bid
- If they bid and do not complete the extra pages, but they complete the group's wird, their group wird counts, their personal streak remains, and the bid only goes away, without any punishment.
- If they do not complete the group's wird at all, their personal streak breaks as usual, and the bid has no value.

### 10.3.1 Changing a Bid (owner, 2026-12-12)
- A bid is the member's own commitment, so it is **editable all day, as many
  times as they like**: raise it, lower it, cancel it — before it is completed.
  Real life changes: someone commits to 10 pages at noon and can only read 4 by
  the evening.
- It is never past the end of the khatmah (page 604), and the server clamps the
  number itself.
- **A bid that already counts is a fact.** Once it is completed, its pages, its
  points and the pointer are recorded, so it can no longer be raised or lowered
  — otherwise the ledger would stop describing what was read. The way back is
  «تراجع عن إنهاء الورد» (undo the wird), which takes the completion back,
  returns the bid to being editable, and recomputes the day.
- One **open** commitment per member per day: raising it is the same commitment
  growing, not a second bid, so the `friend_bid` notice, the points and the
  pointer keep a single source. A day may still hold several sessions once one is
  completed (Section 10.3.2).

### 10.3.2 Mazayada Sessions, and the Reader's Flow (owner, 2026-12-13)
- A mazayada is extra reading after the day's wird, and a day holds **one row per
  session**: the sheet's pledge, and each session the reader records. A completed
  session is never rewritten — the next one is a new row — so what was read stays
  described exactly.
- **The reader completes the wird.** When every page of today's wird has been on
  screen (seeded with the position the reader opened on, so a wird read across
  two openings still completes) and the day is still open, a completion card
  appears — once — with the owner's words, the pages done, and exactly two
  actions: «إنهاء الورد» ends the reading, «مزايدة» finishes the wird and opens a
  session. The member never presses a completion button to *reach* the card, and
  the card cannot be dismissed: an outside tap and a back press leave it open.
- **A session is measured, not pledged.** While it is open the reader shows a
  persistent bar — «مزايدة جارية», the pages read, «إنهاء مزايدة» — and the page
  is inset by it, never covered. «إنهاء مزايدة» records the session with the
  pages really shown.
- **Nothing is counted twice.** A session may only count pages above the
  member's own pointer, which every completed session advances; a page already
  counted, or the wird's own, can never be counted again. A measured session also
  shrinks an open pledge past what was read, and a retry (the same idempotency
  key) is the same session, never a second one.
- **A mazayada pays 1 point for every page, with no daily cap** (owner,
  2026-12-31): every extra page read is recorded and paid, and counted pages
  have no daily ceiling. A page is counted once per user/day across all groups
  and is credited the moment the wird or the bid is completed — however the
  member read. Notifications announce a first bid with its pages, an increase
  with only the added amount, and a new session after a completed one as an
  addition; decreasing/cancelling sends no notice.
- The wird still comes first (`finish_wird_first`), a session cannot cross
  midnight (Damascus), and undoing the wird cancels a measured session while
  returning a commitment to open. See `docs/mazayada-sessions.md`.

### 10.4 The Day's Points — Ranking V2/V3 (2026-12-25/26)
The Ranking V2 economy replaces the earlier attendance/early/first-three formula
for days from 2026-12-25 forward. Ranking V3 (2026-12-26) removes the 30-second
page-display rule and credits pages on completion; blocked past days are
backfilled. The +10 daily-wird completion bonus was removed the same day (base
without mazayada is 65; mazayada became uncapped on 2026-12-31) and launch-day
rows were recomputed; past days are not otherwise re-scored.

```
Daily points (per member, once per day across all groups):
  Wird      2 points per assignment page, up to 20 pages (cap 40; no completion bonus)
  Extra     1 point per counted page (mazayada), NO daily cap
  Adhkar    morning 10 (Fajr–noon; half 5)
            evening 10 (Asr–midnight; half 5)
            sleep or prayer group 5, once daily (cap 25)
  Streak    unlimited, sublinear: ceil(sqrt(streak days)) on wird-completion day
  Rewards   +15 full week (7/7, Friday); +100 completed khatmah (604 pages)
  Base      wird 40 + adhkar 25 (65) + unlimited mazayada + streak + rewards
  Pages     counted wird + extra pages, no daily cap
```

- **No completion bonus:** finishing the daily wird does not add a separate 10
  points; the daily portion pays only its 2 points per due page (up to 20).
- **Live page progress (25-second continuous dwell):** every page — opening, turn or jump — counts as read only after staying on screen for **25 continuous seconds** using one cancellable timer per page (no periodic ticker, no per-second rebuild). Leaving earlier cancels the credit; returning starts the 25 seconds over. The page behind the completion window never counts while the dialog is open; choosing «إنهاء الورد» does not count it, while «مزايدة» starts its 25-second timer from that press. The page is credited at most once per reading cycle and the displayed current page follows the reader both ways. Completion still credits the full assignment range, unlocks extra/streak points, and is the only route to weekly/khatmah progress.
- **Finishing/marking the wird and completing a bid credit their pages
  immediately**, however the member read (own mushaf or in-app). A completed
  wird credits its entire assignment range: all pages count on the pages board
  with no daily cap; **backlog/late pages earn 1 point per two pages per day**
  while due points use today's due portion (or the member's own next pages when
  ahead). Pages are
  credited once per reading cycle (one credit per page per cycle, claimed
  before page_reads, never twice across a transfer, bidder exception, re-read
  or re-sync; a new khatmah cycle earns again); offline completion is accepted
  within the existing window. There is no page-display timer;
  `record_page_display` is a legacy no-op.
- **A dhikr counts on counter completion** (`record_adhkar_item`) inside its
  agreed time window, anchored to the day the window started so sleep/Isha/
  evening cross midnight until Fajr without resetting; waking Fajr–09:00,
  morning Fajr–18:00, evening 18:00–Fajr, sleep Isha–Fajr, after-prayer each
  prayer→next prayer (Fajr→Dhuhr→Asr→Maghrib→Isha→next Fajr; five prayers max,
  pre-prayer readings never count). Half/full state is derived server-side from
  canonical category totals, inhumanly fast taps are refused, replays are
  idempotent, and local/offline sync resolves the real completion window.
- **No before-noon bonus and no first-three bonus.** Only same-day completion
  matters. Backlog pages count in the pages total and earn 1 point per two backlog
  pages per day; due pages (or the member's own next pages when ahead) earn 2
  points per page up to 20 pages/40 points per day. Streak points are unlimited but sublinear
  (`ceil(sqrt(days))`), never a flat 1/day. Full-week bonus is 15 points. A
  freeze day earns no daily points.
- **Worked examples:** 5-page wird completed + morning/evening adhkar + streak
  day 3 (ceil sqrt 3 = 2) = 5×2 + 10 + 10 + 2 = **32**; 20-page wird
  completed, no adhkar, streak day 10 (ceil sqrt 10 = 4) = 40 + 4 = **44**;
  10-page wird + 15 extra + half morning + sleep group + streak 1 = 20 + 15 +
  5 + 5 + 1 = **46**; base without mazayada = 40 + 25 = **65**, plus unlimited
  mazayada (1/page), unlimited streak and weekly (15) / khatmah (100) rewards.

**Billable pages (for points):** today's due portion (or the member's own next
pages when ahead), capped at 20 pages/40 points per day, plus any extra pages
of a completed bid. Backlog/late pages count on the pages board and earn 1 point per two backlog
pages per day; each distinct page is credited once per reading cycle (never twice
across a transfer/bidder exception/re-read; a new khatmah cycle is new
reading) and pages have no daily cap.

**Display:**
- The winner appears first in the day's ranking, with how many pages they read today, when they finished, and how much they bid.

---

## 11. Points and Ranking

### 11.1 Points
- The points of Section 10.4 (Ranking V2/V3): wird, uncapped mazayada, adhkar,
  streak and rewards; wird+adhkar base is 65/day, mazayada is unlimited, plus
  unlimited sublinear streak points, weekly (15) and khatmah (100) rewards.
- Points are used for ranking, and for buying a freeze (100 points, under
  review against the new scale).
- In the future points will have another benefit, to be decided later. Now their benefit is ranking and freeze only.

### 11.2 Ranking — Fixed Seasons and Five Classifications
- **Classifications, in order:** النقاط (default), الصفحات, الختمات, السلسلة,
  الدعوات.
- **Periods:** أسبوعي (Saturday–Friday, Asia/Damascus), شهري (calendar month),
  كل الأوقات; السلسلة has no period. Seasons are fixed, not rolling windows.
- **Ties are never decided by chance.** Primary metric, then more active days,
  then more pages; still equal, members share the place (`rank()`), never split
  by a UUID.
- **Movement arrows** compare the current live place with the previous day's
  snapshot (`ranking_places`) on every day, including the first day of a new
  week/month (a season boundary never forces 0); a late write for yesterday
  refreshes yesterday's snapshot, and a new member with no prior snapshot is
  stable. Last-day countdowns use the server's clock.
- **Badges (16, server-awarded):** repeatable season badges (champions,
  top-three, top-ten, perfect week), the transferable all-time leader badge, and
  one-time achievements (khatmahs, pages, extra pages, adhkar days, invitations,
  streak milestones). Celebrations are queued and marked shown server-side.
- **Invitations confirm on the invitee's first completed wird**, not after
  multiple days.

---

## 12. Notifications (FCM)

All notifications mentioned from the start of the project until now, collected here.

### 12.1 Wird and Reminder Notifications
1. **Today's wird:** At 6:00 AM Syria time. "Today's wird: from page X to page Y".
2. **Afternoon reminder:** If the user has not finished their wird, a reminder in the afternoon.
3. **Last warning:** At 10:00 PM (two hours before the end of the day). "Two hours left, you have not finished your wird yet".
4. ~~Weekly summary~~ **removed 2026-12-31** (no row generated or shown; replaced by the weekly top-three in-app announcement).

### 12.2 Group Notifications
5. **A friend finished:** "X finished their wird today". Push rule by current group size: ≤10 members every finisher; 11–15 first five finishers; ≥16 first finisher only; the rest inbox-only (`push_enabled=false`). Finisher never receives self; undo removes unsent rows and sent rows stay deduped.
6. **A friend bid:** "X bid +5 pages". Same group-size rule/ranks (≤10 all bidders; 11–15 first five bidders; ≥16 first bidder), ranked by each person's first bid that day; increase keeps rank and announces delta only; decrease/cancel silent; retries/replays deduped.
7. ~~Today's winner~~ **removed 2026-12-31** (never generated/sent/shown). Instead an in-app `season_announcement` popup on first entry after a week (Sat–Fri) and/or month ends announces the top three points, monthly section first when both end together, idempotent once per period/user, stays in inbox, uses the ranking podium/tie sheet; «عرض التصنيف» opens the live all-time points ranking. Copy names the month/year (`أوائل شهر ديسمبر 2026`) and the week's two dates with standard Gregorian Arabic month names (يناير…ديسمبر), never «الشهر المنتهي» or Levantine names.
8. **Joining or leaving:** "X joined the group" / "X left the group" / "X was kicked".
9. **Khatmah approaching:** When 10 pages remain, and when the khatmah finishes.

### 12.3 Streak and Points Notifications
10. **Streak at risk (before it breaks):** the device's evening reminder at
    the member's chosen time (default 22:00, band 21:30–23:00) becomes
    streak-aware while today's wird is unfinished and a personal or group
    streak is live: «سلسلتك في خطر» with the streak length, or «سلسلة المجموعة
    في خطر» with the group's name when only the group streak is live. Still one
    device-wide warning, never one per group.
11. **Personal streak broken:** at the midnight settlement, one `streak_broken`
    notice per member per group whose personal streak broke, carrying the group
    name and the streak length.
12. **Freeze earned / used:** one push notification when a freeze is earned by commitment days and one when a freeze is consumed automatically on an absence (with the 10-point deduction when any).
12b. **Points deduction:** any negative points adjustment queues one immediate, deduped notice (`points_deduction` for absence/freeze on the «السلسلة» switch; `points_deduction_admin` always delivered) titled «تم خصم من نقاطك» and stating the amount and cause plainly, also in inbox; tapping opens Statistics → «مصدر النقاط» on the deductions detail. Partial report deductions produce only this notice, never a duplicate penalty row; clearing the deduction removes its notice.
13. **Group streak broken:** when a group's streak breaks above zero, one
    `group_broken` notice per member carrying the group name and the old streak
    length.
14. **Achievement:** When reaching 7, 30, and 100 days of streak
    (`achievement`).
15. **Legacy freeze available:** `freeze_available` stays readable for old rows; new freeze earning uses `freeze_earned`. All streak-related notices above ride the member's «السلسلة» switch; a member who turns it off receives none of them.

### 12.4 The "Keep It Up" (Nudge) Button
- In the members list, any member can press "Keep it up" on a friend who has not finished their wird yet.
- The friend receives a notification: "X says to you: Keep it up, and finish your wird".
- **Limit to prevent annoyance:** One nudge per sender/recipient/Damascus day. Recipient limit: ≤10 members unlimited received per day; >10 members first five senders/day (later senders get `recipient_daily_limit`). A recipient who muted encouragement gets nothing and the sender is told.
- "Keep it up" does not affect the streak or points. It is encouragement only.

### 12.5 General Notification Rules
- No one is annoyed by an app that reminds them of the Quran, but no notifications after midnight.
- Each notification is sent only once, and is not repeated if the user has already finished.
- The user can turn off certain types of notifications from settings (in a later phase), except for today's wird and the last warning.
- Every app alert (server push and local reminder/prayer/adhkar notification) must be delivered as a heads-up pop-up on a fresh max-importance channel; existing installs receive new channel identities because Android freezes channel importance. The foreground in-app banner remains for messages the system does not display while the app is open.

### 12.6 Local Adhkar Reminders
- Three device-local daily reminders: morning adhkar (07:00), evening adhkar (17:00) and sleep adhkar (21:30) in Damascus wall-clock time.
- One persisted «تذكير الأذكار» switch in Settings → الإشعارات turns all three on or off together; there are no custom times or per-category switches. It works offline and uses the existing notification permission flow.
- Tapping each reminder opens the matching adhkar reading section (morning, evening or sleep).
- The Statistics screen shows adhkar consistency for every dhikr category except du'a (morning, evening, sleep, after prayer, waking): current consecutive completed windows (anchored to the window start date; sleep/Isha before Fajr stay on yesterday's anchor; a window counts only when every canonical item was recorded) and total completed windows, read from `my_adhkar_stats()` in one compact table; today flags follow the active window.

### 12.7 Local Return Reminder
- One device-local «تذكير بالعودة» channel (`return_reminders_v1`, system settings only — no app switch or settings mention).
- First reminder two days after the last app open at 6:00 PM device local time, then every three days forever while the app stays unopened; every app open cancels the scheduled series, resets the rotation and arms a fresh 30-reminder batch (≈3 months) from the first message.
- Three fixed reminder texts cycle in order: «وينك؟ من زمان ما شفناك» / «افتح خطوة وكمل وردك من مطرح ما وقفت.»، «لسا وردك ناطرك، وينك؟» / «لا تخليه يتراكم عليك أكثر.»، «طولت الغيبة علينا» / «افتح خطوة وكمل وردك.».
- Tapping it opens the app on Today; it uses the existing notification icon, default sound, existing reboot receivers and existing permission (no new prompt).

---

## 13. Public Groups — Reporting and Banning

These features are in advanced phases, not in the first version, but their rules are fixed here.

### 13.1 Reporting
- Any member can report another member, if their name is violating, or they annoyed a member, or they broke the group's rules.
- The report contains details: who reported, about whom, what is the reason, when, and in which group. The form asks only for a reason and optional details (no classification); its copy names «إدارة التطبيق» for both group and global reports.
- Reports go only to the application administration: every new report notifies all app admins (inbox + push), while group admins have no report queue and receive no report notices. The app admin sees the reason and details, may apply a penalty, settle, or delete the report from the log.
- The report does not delete the member automatically. The app admin reviews and decides.
- **Creating a group requires an explicit privacy choice:** public, private by invite code, or private by admin approval. No privacy option is preselected and creation is refused in the form until one is chosen. The icon and colour sections keep the same spacing from their labels to their options.

### 13.2 Banning Inside a Group
- The group admin can ban a member from their group. A banned person cannot return to it with the same code or from the public list.

### 13.3 App Admin Ban
- The app admin (Hassan) can ban a violating user's account completely from the app, and ban their IP.
- When the violation repeats, the measures expand to protect and improve the app, as the app admin decides at that time.
- The app admin can also send one **written warning** to a single user: one text field, sanitised server-side (1–300 characters), delivered to that user alone as an in-app notification and a push. A warning is not the user's to silence (no switch owns it), and the app admin cannot warn themselves or another app admin. Every warning is appended to the app-admin trail (`app_admin_actions`), and the sender's own words are what the user reads — nothing is templated around them beyond the title «تحذير من إدارة التطبيق».
- The app admin can also **delete an account** (permanently), behind a confirmation that says exactly what it does. The deletion leaves every group the account was in the way leaving a group does: a group the deleted person owned passes to its oldest remaining member, and a group nobody is left in is removed — never a group left without an owner. The decision is appended to the trail (`user_deleted`), the app admin cannot delete themselves or another app admin from the panel, and the account's auth record is removed by the same server step that removes the data.

---

## 14. Data Model (Core Tables)

This is a logical schema, not final SQL code. Table and field names may change slightly on implementation, but the relationships are fixed.

### 14.1 `profiles`
- `id` (UUID, from Auth)
- `display_name` (text, editable)
- `avatar_url` (text, Google or ImageKit URL later)
- `total_points_lifetime` (number, for the future only)
- `created_at`, `updated_at`

### 14.2 `groups`
- `id`
- `name`
- `type`: `private` or `public`
- `invite_code` (4 characters, uppercase letters and digits, regenerable — owner,
  2026-12-13; the column's CHECK is the rule, and the join trims and uppercases
  what it is given)
- `pages_per_day` (number)
- `current_group_page` (from 1 to 604): the **last page already handed out**, so
  the page the next wird starts from is `current_group_page + 1`. The group
  admin edits it through `update_group(p_start_page)`, which stores
  `p_start_page - 1` — never a second column, never a client-side guess.
- `khatmah_start_page` (from 1 to 604): the page this khatmah **begins** at.
  `current_group_page` says where it has reached; this says where it started,
  and it is what keeps a member's pointer from being measured against pages the
  khatmah never contained. `create_group(p_start_page)` sets it (default 1),
  `update_group(p_start_page)` moves it with the front line, and
  `restart_khatmah` returns it to 1 — a new khatmah always begins at page 1.
- `admin_id`
- `status`: `active` or `finished` or `deleted`
- `created_at`

### 14.3 `group_members`
- `group_id`, `user_id`
- `role`: `admin` or `member`
- `joined_at`
- `personal_page_pointer` (the last page this user read)
- `personal_streak` (number)
- `is_banned` (true/false)

### 14.4 `daily_assignments`
- `id`
- `group_id`, `user_id`
- `date` (Syria time)
- `start_page`, `end_page` (what this user must read that day: the backlog + today's portion, or their own next pages if they are ahead)
- `due_start_page`, `due_end_page` (the group's portion for that day, so the app can show "وِرد اليوم" separately from "متأخرات" or "متقدّم")
- `status`: `pending` or `completed` or `missed` or `frozen`
- `completed_at` (server time)

### 14.5 `completions`
- `id`
- `assignment_id`
- `user_id`
- `idempotency_key` (unique, to prevent duplication)
- `completed_at_server` (server time)
- `completed_at_client` (phone time, for reference only)

### 14.6 `bids`
- `id`
- `assignment_id`, `user_id`
- `extra_pages` (number)
- `bid_start_page`, `bid_end_page`
- `status`: `active` or `completed` or `failed`
- `completed_at`

### 14.7 `points_ledger`
- `id`
- `user_id`, `group_id`
- `date`
- `pages_points`, `speed_points`, `total_points`
- `source`: `daily` or `bid` or `freeze_purchase`

### 14.8 `streaks`
- `user_id`, `group_id`
- `personal_streak`
- `group_streak`
- `last_personal_completed_date`
- `last_group_success_date`

### 14.9 `freezes`
- `id`
- `user_id`
- `date`
- `points_spent` (70)
- `status`: `active` or `used`

### 14.10 `notifications_log`
- `id`
- `user_id`, `group_id`
- `type` (from Section 12)
- `sent_at`
- `status`: `sent` or `failed`

### 14.11 `reports`
- `id`
- `reporter_id`, `reported_id`, `group_id`
- `reason` (text)
- `details` (text)
- `status`: `open` or `reviewed` or `actioned`
- `created_at`

### 14.12 `daily_stats`
- `date`
- `total_users`, `total_groups`, `total_completions`, `total_bids`, `total_streaks_broken`
- Calculated once a day, and not calculated every time.

### 14.13 As implemented (Phase 5)
- `reports.status`: `open`, `reviewed`, `actioned`, `dismissed`; reports
  (group and global) are read, settled and deleted by the app administration
  only. Group admins no longer have a report queue (owner, 2026-12-28).
- `code_attempts` (user, time): the wrong invite codes behind the ten-an-hour
  pause of §15.5.
- `blocked_users` and `blocked_ips`: the app-wide account ban and the IP ban
  of §13.3. The app admin flag itself is `profiles.is_app_admin`.
- `groups.join_policy` and `join_requests` (Phase 5b): the three joining
  modes of §6.2–§6.3 and the moderator's pending queue.
- The daily wird batch is recorded in `job_state(job = 'wird_notifications')`
  so that a missing row can never re-broadcast the reminder to everyone.
- `groups.khatmah_number` and `khatmahs` (Phase 6): the khatmah closes the
  night `current_group_page` reaches 604, and the archive keeps the day, the
  members and a certificate payload the app renders.
- `notifications_log` keeps **seven days** (2026-12-31; was ten), pruned in
  bounded batches — the one table that would otherwise grow without bound.
- `groups.khatmah_started_at` and the `khatmahs.certificate` payload (Phase 6):
  the khatmah's date range, the pages per day, and every reader with the pages
  they read, so the app can draw the certificate without a migration.

---

## 15. Back End Logic

### 15.1 Scheduled Jobs (Edge Functions + pg_cron)
1. **Job at 6:00 AM:** Creates `daily_assignments` for all active members in all active groups, in one batch. For each member: `start_page` = `greatest(personal_page_pointer + 1, khatmah_start_page)` (the floor can never fire on a healthy row — after a start-page edit no pointer sits below the khatmah), and `end_page` = `least(greatest(personal_page_pointer, current_group_page) + pages_per_day, 604)`. Then sends today's wird notification in one batch per group.
2. **Job at 12:00 AM:** For each group: calculates who finished and who did not, updates personal and group streaks according to Section 8, calculates today's points and winner according to Section 10.4, and moves `current_group_page` to **the day's own `due_end_page`** (not by what bidders read — the group pointer is independent — and not by `pages_per_day`: if an admin changed the count mid-day, "pointer + today's pages" would skip every page in between), then sends result notifications.

#### 15.1.1 Editing a group's wird settings

The group admin's two fields are a real write, and they say when they land:

- **`pages_per_day` and the start page** are saved by `update_group`; the start
  page moves `current_group_page` to `start - 1` **and** `khatmah_start_page` to
  `start`, and it re-bases the members in the same transaction: a member parked
  at the old beginning (a creator, a joiner, anyone who has not read past it)
  is parked at the new one, and anyone who has read past it keeps their reading
  but is never left behind a forward move. Without that, moving the start
  backwards left every pointer above the new front line and the app called the
  member «متقدم» for ever (owner's report, 2026-12-15).
- **Today's unread range follows in the same transaction** when it is still
  open: every **pending** row of the current Damascus day is recomputed from the
  new pointer and count (the same range the 06:00 pass writes: backlog + the
  day's due portion), and its `start_pointer` follows, so an undo restores the
  repaired pointer and not the old one. A **completed, missed or frozen** row is
  the day's history and is never rewritten.
- `group_wird_effect(group)` reports which of the two happened
  (`applied_today`), and the app says it: «طُبِّق على ورد اليوم» or «سيُطبَّق من
  الغد». The screen never guesses it, because the answer is about every member's
  day, not the admin's.
- A member's own page is theirs: a bid moves the bidder's pointer only, and the
  recompute uses each member's own pointer for `start_page`, so nothing is
  assigned twice and nothing is skipped.

### 15.2 Triggers Inside the Database
- On inserting `completions`: Check that the user is the owner of the assignment, that the assignment is for the same day, and that they have not completed it before (via `idempotency_key`), then update the assignment status to `completed`.
- On inserting `bids`: Check that the bid is the caller's own assignment for today, that the khatmah is not complete, and that the extra pages are the pages directly after that day's portion. Finishing the wird is **not** required to place a bid (Section 10.1); it is required only to complete one.
- No trigger sends notifications directly. Notifications are sent from a scheduled Edge Function or from a Realtime event, to reduce consumption.

### 15.3 Realtime
- One channel per group: `group:{group_id}`.
- Events sent (Broadcast): `member_completed`, `member_bid`, `member_nudged`, `streak_updated`, `leaderboard_updated`.
- **Presence:** Who is online now and reading, without sending every second. Update on entry and exit only.
- No polling. The app does not ask the server "is there anything new?" every period. The server pushes the event when it happens.

### 15.4 Cache
- **Local cache in the app:** Today's wird, member status, and today's leaderboard are saved locally, and update only when a Realtime event arrives or when the app is opened. No new request without need.
- **Leaderboard cache:** The leaderboard is calculated once a day and saved in a ready table. Opening the leaderboard page reads the ready table, and does not recalculate.
- **Image cache:** Google images are saved locally after the first download, and are not downloaded every time.
- **The policy is hybrid, and the split is binding (2026-12-11; offline correction 2026-12-31).** Dynamic reads — today's wird and the group's day view, the leaderboards, the member's groups — read the server first; a fresh answer replaces saved data immediately (a mutation invalidates immediately, Realtime updates in place). First entry shows the loading skeleton while that read runs; if it succeeds real data paints directly; if it fails (offline/weak) the saved data paints the same real screen with no offline card, empty state or loading skeleton. Saved rows are never left stale when online. The member's own facts — their profile name and photo, their mushaf reading position and downloaded pages, their appearance and reading direction, their reminder times — are **cache-first**: they draw from the device on the first frame and refresh silently behind it. The locally saved wird is an **offline fallback**, used only when the read fails and only when the saved row is *today's*; a saved range from yesterday is never shown as today's. Offline, the only marker is a centred label at the top of the wird card: «وضع عدم اتصال بالإنترنت (آخر بيانات محفوظة تُعرض الآن)»; all main screens support pull-to-refresh that awaits fresh data and reports failure without blanking old data.
- **Waiting is honest and invisible.** No loading UI appears for the first 300 ms of a read (a quick read shows nothing at all); a longer wait shows a skeleton drawn at the size of the content it replaces; a failed first read shows one sentence and «إعادة المحاولة» rather than a spinner that never ends. See `docs/loading-and-caching.md`.
- **An action that cannot reach the server says so.** A create, a join, a bid or an admin save that fails because there is no connection (a socket failure, a timeout, a dropped connection) is refused with «لا يوجد اتصال بالإنترنت. يرجى المحاولة لاحقاً.» — never «حدث خطأ», and never a spinner. Finishing the wird is the one exception: it is queued locally and shows «سيُزامَن».

### 15.5 Security and Anti-Cheat
- All times are from the server, not from the phone.
- RLS: Each user sees only their groups, and cannot read or edit data of a group they are not in.
- The user writes only their own finish, and not about others.
- `idempotency_key` prevents duplication.
- Rate limits: More than 10 wrong code attempts in an hour pauses attempts temporarily. The "Keep it up" button is limited as in Section 12.4.
- No number coming from the phone is trusted (such as number of pages or time). The server recalculates everything.

---

## 16. Scenarios and Edge Cases — All Must Be Taken Into Account

This list is binding. No scenario is left without handling.

1. **Weak or no internet:** The finish is saved locally and syncs later with the real finish time (Section 7.4).
2. **Pressing the finish button twice:** Counted once (Idempotency).
3. **Changing the phone clock:** Does not affect anything, because server time is the judge.
4. **Finishing one minute after midnight:** Does not count for the previous day, and counts as not having read that day, even if they read after midnight.
5. **Activating a freeze after midnight:** Rejected. It must be activated before midnight.
6. **A user bids and then leaves the group:** Their bid is cancelled, and does not affect the group.
7. **A member is kicked after finishing their wird on that day:** Their achievement on that day remains counted for that day only.
8. **Admin leaves without appointing a successor:** The oldest member becomes admin automatically (Section 6.5).
9. **Admin deletes their account:** Admin is transferred first, then deletion (Section 5.3).
10. **A group has only one member left:** It continues to work, but the minimum for creation is 2. If only one member remains, they can invite others, or end the group. The group streak practically becomes their personal streak.
11. **Changing the number of pages in the middle of the day:** Does not apply until the next day (Section 7.2).
12. **Regenerating the invite code:** The old code stops immediately, and anyone on the way to join with it is rejected.
13. **Converting a public group to private:** Current members remain, and new members need a code.
14. **A user in one group joins another:** a concise confirmation warns that the current group will be left automatically while pages, points and streak stay; confirming leaves the old group atomically (admin transfer/sole deletion) and joins the new one. Being ahead of every member/bid is refused with a distinct popup; a bidder reaching their page allows joining with no new points for already-credited pages.
15. **A user read the bid pages and then the internet disconnected before pressing finish:** When the internet returns, if the real finish time was before midnight, it counts. If it was after, it does not count. The queue is drained on the next load, and the server accepts a claimed finish for **today or yesterday** only — anything older is refused, so a changed phone clock can never reopen a closed day (Section 15.5).
16. **A scheduled job failed once (for example the server did not run at 6 AM):** On the next run, the job checks what it missed and completes it, and sends the reminder late with the normal wording — no scheduling note ever reaches the user (owner's decision, 2026-12-09). A whole day is not lost because of one failed job.
17. **A large number of users at the same second:** Atomic transactions and row locks prevent duplication and confusion in the ranking.
18. **A violating name or picture:** It can be reported (Section 13), and the app admin can ban it.
19. **A user deletes the app and reinstalls it:** Their data on the server remains, and they log in with Google and recover their groups and streak.
21. **A member misses a day (or several):** the next day's wird is their unread pages up to the end of that day's portion — one contiguous range — so a single finish catches them up. They are never permanently behind, and every page of the completed assignment (backlog + today's portion) counts in pages and points under the usual caps. Joining a group ahead similarly owes the full backlog from the personal pointer with no cap.
22. **A member reads ahead with a bid:** they keep receiving their own next pages each day, so they never get a day off; they may reach page 604 before the group, after which they have no wird until the khatmah restarts.
23. **A member is behind when the khatmah closes:** the khatmah closes for the group on schedule, they are marked as not completed, and the admin's restart returns everyone to page 1.

20. **A khatmah ends in the middle of a bid:** If the remaining pages are less than the bid, the bid is limited to the remaining pages only, and does not exceed page 604.

---

## 17. Phases

### Phase 1 — MVP (First Version)
- Google login, profile (name and picture from Google).
- Creating a private group, invite by code, immediate joining.
- Daily wird from page 1, "I finished my wird" button with undo before midnight.
- Personal and group streak with the new logic (Section 8).
- Basic notifications: today's wird at 6 AM, afternoon reminder, 10 PM warning, friend finished.
- Basic Realtime: who finished appears immediately.
- No bidding, no points, no freeze, no public groups, no advanced admin.

### Phase 2
- Bidding, points, and daily ranking.
- Freeze with points (70 points).
- "Keep it up" button with its limits.
- Public groups, reporting and banning inside a group.
- Admin features: kick, change pages, regenerate code, convert private/public, appoint successor.
- Weekly and monthly ranking.
- ImageKit for custom pictures.

### Phase 3
- Khatmah celebration and khatmah certificate (details decided at the end of the project).
- Restarting a new khatmah, and archiving finished groups.
- App admin banning of accounts and IPs.
- Advanced statistics, and group challenges if the product owner decides so.
- Any other feature the product owner decides after trying Phases 1 and 2.

---

## 18. Acceptance Criteria

The Back End is considered ready when all of the following points are met, without exception:

1. A new user logs in with Google in less than 10 seconds, and their name and picture appear correctly.
2. Creating a group of 2 to 10 members works, the 6-digit code works, and joining with it is immediate without approval.
3. Today's wird arrives at 6:00 AM Syria time, and the pages are correct and sequential from page 1.
4. The "I finished my wird" button works with one press, and appears to other members immediately (less than 3 seconds on a good connection), and is not counted twice when pressed twice.
5. Undoing the finish works before midnight, and does not work after it.
6. The personal streak is protected automatically by an earned freeze when available (otherwise breaks on absence), and the group streak succeeds when at least 70% of members completed their wird and breaks below that.
7. Bidding works: future pages, the personal pointer advances, the user does not get days off, and the winner's points are calculated according to the formula in Section 10.4.
8. Freeze works: earned by commitment days (7/14/21/28 then ×1.5), auto-consumed at absence, and each absence deducts 10 points down to zero.
9. Notifications arrive at their times: 6 AM, afternoon, 10 PM, and do not arrive after midnight.
10. The "Keep it up" button is limited to twice a day, and does not send more than that.
11. When the internet disconnects, the finish is saved and syncs later, without loss and without duplication.
12. Free plan usage after a week of trial use is less than 30% of any limit, with a daily usage report.
13. The weekly backup works, and its restore has been tested successfully at least once.
14. There is no server call without need, no polling, and no heavy query when opening the leaderboard.
15. Account deletion works, and admin transfer works (manually and automatically to the oldest member).

---

## Appendix B: Optional Future Ideas — Not Part of the Core Product

These are additional ideas, suggested earlier, saved here so the product owner does not need to search for them or remember them later. **They are NOT part of the core product, and NOT in the MVP, and NOT committed.** If the product owner wants to add any of them in an advanced phase, it is already here. If he does not want them, they stay here and do not affect the product.

1. **Share the page as an image, share an ayah, and copy an ayah — long-press ayah options:** Verified in Skoon, see Appendix A.8. Long-press on an ayah gives: Share, Favourite/Star, Play audio. Copy is our addition if we add it (not in Skoon's Quran options). Share the whole page as an image, share an ayah as an image or as text, and copy an ayah as normal text (using the `content` field, never the QCF glyphs). These are local-only features, with no Back End cost, and are useful for spreading the app. If added later, they are in an advanced phase, not in the MVP.
2. **Audio reading of the page:** Listen to the page's recitation while reading it. Reader data already exists in the modified `quran-1.2.2` package (many reciters), but playback is not built in the tutorial. If added later: choose a reciter, play the current page, highlight the current ayah (opacity 0.28, as in Skoon).
3. **Short tafsir on long-press:** Long-press an ayah to highlight it and show a short tafsir for it. Skoon has many tafsirs (Al-Baghawi, Ibn Kathir, Al-Qurtubi, and others) and many translations in its Quran section. If added later: short tafsir only, on long-press, with the ayah highlighted.
4. **Family mode:** A group mode for a family, with the same wird and streak logic, but with family roles and simpler rules. Details to be decided if and when it is added.

These four ideas are recorded only as future options. They do not change the Back End in Phases 0–3, and they are not in the acceptance criteria.

---

## 19. Deferred Questions (Decided Later, Not Part of This Document)

1. ~~Details of the khatmah certificate~~ — **decided 2026-12-09**: the full certificate (title, group, khatmah number, Hijri and Gregorian date range, a du'a, and every reader with their pages), drawn and shared as an image by the app; the server only stores the data.
2. The future benefit of points beyond ranking and freeze — decided after trying the app.
3. ~~Any tafsir feature~~ — **decided 2026-12-16**: two books ship **bundled** and offline, التفسير الميسر (default) and المختصر في تفسير القرآن الكريم, both from QuranEnc, unmodified, with the publisher and the edition shown; the rest (ابن كثير، الطبري، السعدي) arrive later as on-demand downloads. Audio and translation remain deferred, for a later document.
4. Screen and interface design — a separate document and phase after finishing the Back End.

---

## Appendix A: Technical Foundation — Mushaf Rendering (QCF) — partially current again

> **Stage E superseded this appendix; 2026-12-16 brought the text approach
> back, built our own way.** The reader draws the printed mushaf from **text**
> again — one bundled layout pack (a glyph stream per word, generated and
> validated by `tool/build_qcf_pack.mjs` from the public Quran.com v4 API) plus
> one downloaded font per page — but **not** through the `qcf_quran` package or
> the vendored `third_party/quran_data`, which are gone for good. So the analysis
> below is current in its *approach* (per-page fonts over a per-word glyph
> stream) and historical in its *implementation*: read it for the reasoning, and
> `docs/mushaf-reader.md` plus
> `docs/superpowers/specs/2026-12-16-qcf-text-mushaf-design.md` for what is
> actually built.

This appendix is the practical technical foundation of the app. It is written so that any developer reading this PRD understands exactly how the mushaf is rendered, what to reuse, what to fix, and what to improve — without needing any other source. It is based on a full analysis of the three reference repositories and the 31:47 tutorial by their author, Mahmoud Atef.

### A.1 Reference Projects (Links)

- **Starter project — `flutter-quran-app`:** https://github.com/Epic-Apps-Hub/flutter-quran-app
  - The starting point of this product. It contains the QCF packages and the basic mushaf reader.
- **End project — `quran-app`:** https://github.com/Epic-Apps-Hub/quran-app
  - The finished version of the same tutorial. It redirects to https://github.com/m4hmoud-atef/quran-app . Same author, Mahmoud Atef, author of the `qcf_quran` Flutter package.
- **Full reference app — `Skoon-Flutter-Islamic-App`:** https://github.com/Epic-Apps-Hub/Skoon-Flutter-Islamic-App
  - **Skoon is the end and the complete reference app.** It is the full Islamic app used as a live preview in the tutorial, on Google Play as "Skoon". Everything in this product relies on Skoon as the final reference, and improves on it to make the best thing. Skoon itself is for inspiration and as a technical reference; this product does not build all of Skoon.
- **Tutorial video (source of the analysis, 31:47, 2024-05-23):** https://www.youtube.com/watch?v=s_6cvcFVP54
  - Title: "How to create a Quran app using Flutter — Uthmani script".
- **Base data package — `quran` on pub.dev (aqeelshamz/quran):** https://pub.dev/packages/quran
  - The original package. The reference projects use a modified local copy, `quran-1.2.2`, with `path: ./quran-1.2.2`, not the pub.dev version directly.

### A.2 How QCF Works — The Core Mechanism

1. **The mushaf is NOT normal Arabic text.** A normal Uthmani font (such as Uthmanic Hafs) is a set of ligature characters: "يا أيها" can be one character, "الذين آمنوا" can be one character. If you copy that text and paste it, it appears as stuck symbols, not Arabic letters. It cannot be aligned correctly, and the system Arabic shaper must not be used for it.
2. **The solution is `qcfData`.** In `quran-1.2.2/lib/quran_text.dart`, each of the 6236 ayahs is an entry `{surah_number, verse_number, qcfData, content}`. `content` is normal Arabic text (used for search only). `qcfData` is a string of private-use glyph codes, one glyph per word. Example 1:1: `qcfData: "ﱁ ﱂ ﱃ ﱄ ﱅ"`, `content: "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ"`.
3. **One font per page.** There are 604 fonts, `QCF_P001` to `QCF_P604`, one family per mushaf page, from the King Fahd Complex (KFGQPC). In `flutter-quran-app` they are `assets/fonts/QCF2BSMLfonts/QCF2001.TTF` … `QCF2604.TTF`. In Skoon they are `assets/fonts/v2woff/p1.woff` … `p604.woff`. The calligraphy, diacritics, and spacing live in the font, not in the text.
4. **Wrong or missing page font = tofu / disconnected letters.** This is exactly the failure that was seen in the early web prototype: if the wrong page font is used, or the font does not load, the letters appear broken and unreadable. The fix is never to use a system font for mushaf pages, and to always load the exact `QCF_P{page}` font before rendering that page.
5. **Page data:** In `quran-1.2.2/lib/page_data.dart`, each of the 604 pages is an entry `{surah, start, end}`. `getPageData(pageNumber)` returns the surahs and ayah ranges on that page. `totalPagesCount = 604`, `totalVerseCount = 6236`.
6. **Ayah end symbol:** `getVerseEndSymbol(...)` returns `\u06dd` + Arabic-Indic digits, embedded in the QCF glyph string, not as a separate widget.

### A.3 How a Page Is Rendered (What We Reuse)

- **`PageView.builder`, horizontal, reversed, RTL,** with `itemCount = totalPagesCount + 1 = 605`. Index 0 is the cover (image `assets/images/quran.jpg`, full screen, like a paper mushaf). Pages 1–604 follow it.
- **One `RichText` per page,** RTL, `TextAlign.center`, `locale: Locale("ar")`, built from `getPageData(index)`: for each surah range, loop ayahs from `start` to `end`.
- **One `TextSpan` per ayah,** with `getVerseQCF(surah, verse).replaceAll(' ', '')` — removing spaces is required for correct alignment.
- **Font selection:** `fontFamily: "QCF_P${index.toString().padLeft(3, "0")}"` — page 1 uses `QCF_P001`, page 3 uses `QCF_P003`, and so on.
- **Surah header:** Image `assets/images/888-02.png`, height 50, with surah number and name in the `arsura` font, plus ayah count and order.
- **Basmala:** Image `assets/images/Basmala.png`, coloured, width 40% of the screen. **Exceptions:** page 1 (the Basmala is an ayah of Al-Fatiha itself) and page 187 (Surah At-Tawbah has no Basmala).
- **Highlight:** The selected ayah has a background colour on its `TextSpan`. **In Skoon this exists and works:** selected/highlighted ayah background opacity 0.25, audio current ayah opacity 0.28, long-press opens ayah options, bookmarks stored in Hive. Skoon also lets the user choose the colour and the background from its 17 palettes. In `flutter-quran-app` (the starter) highlight is effectively dead (`backgroundColor: Colors.transparent` hardcoded, long-press only prints) — do not copy the starter on this point, copy Skoon.
- **Light/dark:** In Skoon it is NOT `ThemeData`, and it **does exist in Skoon**. It is 17 parallel colour palettes indexed in Hive: `backgroundColors`, `primaryColors`, `secondaryColors`, `highlightColors` in `lib/GlobalHelpers/constants.dart`, index key `quranPageolorsIndex`. The user can choose the colour and background from these palettes. Light index 0: background `0xFFFFF8F0`, text black, secondary gold `0xff946735`. Dark examples: index 5 background `0xff22303C`, index 6 `0xff213440`, index 10 `0xFF262626`, white text. In `flutter-quran-app` (the starter) there is no dark mode at all: a single colour `quranPagesColor = Color(0xffF1EEE5)`, black text hardcoded. This product requires both light and dark, like the Ayah app reference, using the Skoon palette system.
- **Reading aids:** `wakelock` so the phone does not lock during reading, and `SystemUiMode.immersiveSticky` to hide the top and bottom bars during reading and restore them on exit (`dispose`).

### A.4 Search (What We Reuse)

- **Surah list:** Loaded from `assets/json/surahs.json` via `rootBundle.loadString` + `jsonDecode` in `initState`. Each surah shows: number (`index + 1`), Arabic name, English name, translation, and ayah count via `getVerseCount`.
- **Search rule — never search with less than 3 characters,** unless the text contains a space (two words, such as "لا إله"). Reason: writing "أ" alone matches the whole Quran, makes the app heavy, and can crash it.
- **Search by page number:** If the input is an integer between 1 and 604, show a "Page" section, and on press go to that page, fetching the first surah name on it via `getPageData`.
- **Search by ayah (`searchWords`):** Searches the unvocalised normal text (`quranTextNormal`, a field added in the modified package, not in the original pub.dev package), so the user can type "إن الله وملائكته" without diacritics. Results are limited to the **first 10 results only** — never show 100 results.
- **On pressing a search result:** Go to the ayah and highlight it.

### A.5 Known Defects in the Reference Projects — What We Fix and Improve

These are not opinions. They are defects found in the code and admitted by the author in the tutorial.

1. **Font size is not responsive.** The reference uses 24.9 for normal pages, 28 for pages 1–2, and 22.4 / 22.5 for pages 145, 201, 532, 533. The author warns at 28:00 that 24.9 fits his phone but may differ on another phone depending on screen size, and promises a future video about responsive / `ScreenUtil`. **Our fix:** Use `flutter_screenutil` with a fixed design size (approx. `392.73 × 800.73` in the reference), calculate the font size per screen width, and test on at least 3 different Android screen sizes. A page must look the same on any phone. Line breaks come from `RichText` wrapping + QCF glyph widths, with no explicit 15-line layout, so this is fragile across screen sizes and must be tested, not assumed.
2. **First-word sticking bug.** The first glyph of an ayah sticks to the next word. The author's temporary fix is to separate the first glyph with a hair space: `substring(0, 1) + '\u200A'`. He says explicitly "this is a defect in the font, I don't know why". **Our fix:** Keep this workaround, and verify it on pages 1, 2, and 255 and 562 (the Ayah reference screenshots), before launch.
3. **Dead features in `flutter-quran-app` — do not copy:** Broken page-0 cover image, dead settings button, Windows backslash font paths, mixed `.TTF` / `.ttf`, old SDK `>=2.18.2 <3.0.0`, undeclared font families referenced in code.
4. **No dark mode in `flutter-quran-app` (the starter):** Single light colour hardcoded. **Skoon does have it** — see Section A.3. **Our improvement:** Use the Skoon palette-index system (17 palettes in Hive), with light and dark and user colour/background choice, like the Ayah app.
5. **No highlight in `flutter-quran-app` (the starter):** Transparent background hardcoded. **Skoon does have it** — see Section A.3. **Our improvement:** Use the Skoon highlight system (opacity 0.25 for selected, 0.28 for current audio ayah, if audio is added later).
6. **No vertical view in the tutorial:** The author promises a future vertical view like Skoon, and a verse-by-verse view with translation/tafsir per ayah. These are not in this PRD, and are future phases if the product owner decides so.

### A.8 Sharing and Copying — Verified in Skoon (Not in the Tutorial Project)

- **Yes, it is correct: Skoon can share a page as an image.** Verified in the Skoon code: `lib/features/QuranPages/views/screenshot_preview.dart` uses `ScreenshotController` from the `screenshot` package, captures the page, and shares it with `share_plus` via `lib/features/QuranPages/helpers/share_image.dart` (`shareImage`, saves to a temp file, shares it, then deletes it). The shared image is marked "Shared with skoon". It can also be saved/downloaded as an image.
- **Yes, Skoon can share an ayah.** Long-press an ayah opens `ayah_options_sheet.dart`, with a Share button that opens `share_ayah_dialog.dart`. Two types: (1) as an image — a screenshot preview of the ayah, (2) as text — the ayah text + `[Surah name: first verse : last verse]`, optionally with tafsir, plus "Shared with Skoon", shared with `Share.share`.
- **In Skoon, long-press on an ayah opens:** Share, Favourite/Star (bookmark), and Play audio. Copy is **not** in Skoon's Quran ayah options (copy exists in Skoon for Azkar and Hadith only). **If we add copy, it is our addition, not a copy of Skoon:** copy must use the normal `content` text field, never the QCF glyphs — copying QCF glyphs gives stuck symbols, not Arabic letters.
- **In the tutorial video and the tutorial project (`flutter-quran-app` / `quran-app`), sharing is only promised, not built.** At 02:00–03:00 the author promises sharing an ayah as a screenshot like Ayah and Golden Quran, and at 29:00–31:47 he says sharing, ayah options, and Bookmark are future steps, only if viewers ask for them in the comments. The tutorial project does not implement them.
- **Do we need them in this app?** Recommendation in this PRD: they are useful, but they are **not core** to the group wird idea, and they are **not in the MVP**. They are local-only (no server, no free-plan cost), and they help spread the app, because a shared page image carries the app's name. They are therefore saved in Appendix B as optional advanced ideas (item 4), to be added only if the product owner wants them.

### A.6 What the Tutorial Does NOT Cover — The Online Layer We Build

The video teaches **only the local layer**: how to draw a Madani mushaf page with QCF in Flutter. It covers no Back End at all.

- No Supabase, no Firebase, no API, no cloud database. Everything is local (Dart constants + JSON).
- No login, no Google Auth, no accounts, no personal files.
- No notifications (Skoon has notifications, but the video does not build a notification system).
- No streaks, no groups, no group wird — the whole idea of this product is outside the video.
- No audio playback in the code (reader data exists in the modified package only, and is not played).
- No tafsir and no translation inside the mushaf reader in this video — promised only as a future vertical view.
- No ready dark mode — only a promise to change background and text colour.
- No real ayah sharing and no Bookmark/star — mentioned only as future steps if viewers ask in the comments.

**Conclusion for this product:** The local mushaf layer (Sections A.2–A.5) is reused from the reference projects, with the fixes in A.5. Everything about the group wird — accounts, groups, streaks, notifications, daily page distribution, the "I finished my wird" button, bidding, points, freeze — is **not in the video**, and must be built as an online layer on top of this foundation (Supabase / FCM, as in the main sections of this PRD).

### A.7 Licensing Note

- QCF fonts belong to the King Fahd Complex. Do not modify them.
- The `qcf_quran` package (by the same author, Mahmoud Atef) bundles the 604 QCF fonts and states it is NOT for commercial use, code MIT. This product is free and non-commercial, which is consistent with that.
- Tanzil text, if used for search only, must be verbatim and credited with a link to tanzil.net.

---

## 20. Summary

- The app is completely free, for the sake of God, on the free plan only.
- The only source of truth is Supabase, Firebase is for notifications and analytics only, ImageKit later for images, and no Cloudflare and no Domain ever.
- Reading is the basis, not the streak. The group streak does not break because of one person.
- Bidding is future reading, and does not give days off, and the winner is calculated by proportion between pages and speed.
- Points are for daily, weekly, and monthly ranking, not for the lifetime total.
- The Back End must be very strong, with cache, and Realtime only on events, and without extra consumption, and taking into account all scenarios, edge cases, and weak internet.

## 21. «رأيك مسموع» — the suggestions board

A public, in-app board where any signed-in member proposes an idea, everyone
votes by liking, and the app admin moves a suggestion between «قيد التنفيذ» and
«تم تنفيذها» — or deletes it, with an undo. The screen is specified in
`docs/suggestions-board.md`; these are the rules the back end owns.

### 21.1 No sender, no clock
- A suggestion carries **no author**: `suggestions` has no `author_id`, no
  `user_id` and no `is_anonymous`, and no read returns a name, a photo or an
  «مجهول» label. There is therefore no «اقتراحك» badge and no member-side delete.
- Likes **do** know their member — one row per member per suggestion, enforced by
  the composite primary key — because a vote is not an authorship.
- A card shows **no date and no relative time**. `created_at` and
  `completed_at` exist for ordering only and are never returned by a read.
- The creation counter stores no identity either: it is keyed by
  `md5(member || Damascus day)` and pruned daily, so yesterday's key can never be
  matched to today's.

### 21.2 States
| State | Badge | Placement |
| --- | --- | --- |
| `open` | none | active list |
| `in_progress` | gold «قيد التنفيذ» + a calm 6.5 s bar | active list |
| `done` | soft green «تم تنفيذها» | «تم تنفيذها», at the bottom |

### 21.3 The server
Two tables (`suggestions`, `suggestion_likes`), three partial indexes, and RPCs
only: both tables are revoked from `anon`/`authenticated`, so the server is the
guard and not a hidden button. `likes_count` is moved by a trigger, never by the
app. A delete is soft, so the undo returns the row with its state and its likes;
both the delete and the undo append a row to the insert-only
`app_admin_actions`.

### 21.4 Rules the server owns
- A title of 8..60 characters after trimming, a body of at most 300, and one of
  four categories (`new_feature`, `improvement`, `problem`, `other`).
- At most **ten** suggestions per member per Damascus day.
- Only the app admin (`is_app_admin`) may change a state, delete or restore.
- Moving to `done` sets `completed_at`; leaving `done` clears it.

### 21.5 The reading position (owner, 2026-12-13; unified 2026-12-31)
One position per member, and it is the page they were **last shown** — from the
daily wird, a mazayada session, a pledged bid, a surah jump or plain navigation,
backward turns included. Every exit from the reader saves the current page
locally immediately and uploads it to the account; read-now/continue buttons
open this page (falling back to today's wird start only when no position exists),
while explicit surah/juz/search navigation still opens the page it names. It is
held against the authenticated account in `reading_positions`, a private table
the two RPCs `my_reading_position` and `set_reading_position` are the only way
into. A write is kept only when it is newer than what is stored, so the newest
device wins and nothing moves the position backwards; the answer is the row that
won. Offline positions stay local pending and upload on reconnect/next launch.
On a new day, a saved page before today's wird start (from yesterday) opens at
today's start instead of re-showing a finished page; a same-day backward page is
kept for re-reading without changing the wird pointer/points. Reading
*statistics* are untouched.

### 21.6 Invitations and referrals (owner, 2026-12-13)

**Every account has its own code** — four characters, uppercase, from an alphabet
with no confusables (`generate_referral_code()`, assigned by a trigger on
`profiles`, and the column's `CHECK` is the rule) — and a group's invite code is
four characters too (`generate_invite_code()`
is the one generator, and the column's `CHECK` is the rule). Both are normalised
on both sides: the field uppercases and strips as the member types, and the
server does `upper(btrim(...))` before it validates, so `abc1`, `ABC1` and
` abc1 ` are one code.

**A member is referred once, and the table is what says so.** `referrals` is
keyed by `invitee_id`: a second link is not merely refused, it is impossible.
Self-referral is refused twice — the RPC answers `own_code` and the table carries
`inviter <> invitee` — and the RPC's refusals keep their own names
(`invalid_code`, `own_code`, `already_referred`) so the app answers each with one
clean sentence.

**The app can see that it happened, and nothing more can.** Every profile carries
`has_redeemed_invite` (owner, 2026-12-13): true once, monotonic, written by
`enter_referral_code` in the same transaction as the link, and returned by
`my_referral_stats()` — so Settings draws the invitation as a gold gift before
and a checkmark for ever after, and never opens a form the server would refuse. It
is a **second witness, not the guard**: the RPC asks the flag *and* the row, and
the key is the third lock, so a wrong flag could never pay a member twice. A
client cannot write it (a `before update of has_redeemed_invite` trigger plus the
table's grants), so clearing it to redeem again is not a path.

**Both sides are paid five points, once, at linking.** The credit is a
`points_ledger` row of its own source (`referral`), **recomputed from the
referrals table** rather than incremented, so a replay, a retry or a repair lands
on the same number instead of paying again. It is its own part of the day
(`referral_points`), so the breakdown card still adds up to the day's total, and
it reaches the lifetime total and the periodic board through the day's global
row. Each side is told in its own notification (`referral_joined`), the inviter's
sentence naming the friend.

**The invitations board counts readers, not codes.** A referral stays `pending`
until the invitee **completes their first wird** — a trigger on
`completions` confirms it via `referral_qualifies` — and only confirmed referrals
move `global_totals.invitations`, so a farm of empty Google accounts moves
nothing.

**Nothing new is scanned.** `streak` (the member's best current personal streak
across their groups) and `invitations` are indexed columns on `global_totals`,
moved live by triggers on the events that change them and reconciled nightly by
`refresh_global_totals()`. `get_global_leaderboard` and `my_global_rank` accept
`streak` and `invitations` beside the three sorts they had, so all five boards
are an indexed read.

**Deleting an inviter breaks nothing for the invitee**: the link keeps its row
and loses its inviter (`on delete set null`), and the counter sync is a quiet
no-op for a member who is no longer there — the path an account deletion takes.

