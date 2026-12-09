# Khatwa — Design Handoff for Flutter

> **Purpose of this document:** implement the final approved design of the Khatwa app in Flutter, natively, screen by screen.
> **Visual reference (authoritative):** `khtw-shsh-lywm.html` — the exported interactive prototype. Open it in a browser, click every tab, button and sheet. It is the design. This document is the specification that explains it.
> **Instruction for the implementer:** rebuild the design natively in Flutter. Do NOT copy the HTML/CSS/JS, do NOT wrap the prototype in a WebView, do NOT invent new screens, colours, icons or behaviours. If this document and the prototype disagree, the prototype wins visually and this document wins on behaviour.
> **Package name:** `com.hasan.khatwa` — do not change it.
> **Repository:** https://github.com/7sn-17/khatwa
> **Latest release — direct download (one tap starts the download, no Release page in between):** https://github.com/7sn-17/khatwa/releases/latest/download/Khatwa.apk
> **App name:** خطوة (Step) — tagline: "خطوة نحو رضا الله" / "Step towards Allah's pleasure".
> **Platform / language:** Android first. Arabic first, with i18n infrastructure (all strings in `lib/l10n/app_ar.arb`, no hardcoded strings).

---

## 1. Architecture — non-negotiable rules

- Strict layering: `ui → logic → data`.
  - `lib/ui/` — screens and widgets only. Never import `data/` or `supabase_flutter`.
  - `lib/logic/` — Riverpod providers and services.
  - `lib/data/` — models, repositories, the only place that touches Supabase.
  - `lib/core/` — config, constants, theme, router.
- Existing simple screens already in the repo: `lib/ui/screens/wird/wird_screen.dart`, `groups/groups_screen.dart`, `group/group_screen.dart`, `profile/profile_screen.dart`, `login/login_screen.dart`. Replace each of them in place with the designed version, keeping the same logic calls, so the backend does not change.
- New screens to create: Ranking, Mushaf shell (see §7), Settings, Statistics, Privacy, About/Contact, Create Group, Admin Group Settings, Group Log, Notifications.
- Navigation: 4 bottom tabs (see §3). Tab state is preserved — switching tabs must NOT redraw the tab, lose scroll position, or flash/fade/slide to a blank screen. The new screen appears complete immediately; only the navigation indicator moves, smoothly and directly.
- Use Flutter's own animations, not CSS behaviour. Keep motion calm: no pop/bounce on the bottom bar, no flash on tab switch.
- Icons: Lucide, same icon names as in the prototype. Do not use emoji as icons anywhere.
- Dummy data in the prototype (names, groups, pages, points, streaks) is for testing only. Every value must be bound to the real Riverpod provider / Supabase data when implemented. Never ship dummy data.

## 2. Design system

### 2.1 Colours (from the approved reference)

Light mode:
- Primary / emerald: `#0E5A4F`
- Hero / deep emerald: `#0E4F45`
- Gold accent: `#C08A2E`
- Background: `#F1F5F3`
- Card: white

Dark mode:
- Background: `#0B1513`
- Card: `#142520`
- Same emerald/gold family as light mode — one unified green family, not several different colours. Text on dark: white / soft white; secondary text: muted green-grey.

### 2.2 Typography
- UI font: **IBM Plex Sans Arabic** (Google Fonts, weights 400/500/600/700, with `preconnect` and `display=swap`). Amiri is used only for surah names / mushaf headings in the prototype. The exported HTML must carry the explicit Google Fonts links, so the Arabic fonts work in the standalone file exactly as in the Space.
- Quran/mushaf font: NOT in this handoff. The mushaf reader is a separate session (see §7). Do not use Amiri Quran for the mushaf.

### 2.3 General rules
- No status bar inside the phone prototype — in the real app, use the normal Android system status bar.
- Touch targets: at least 48 dp.
- Confirmations: only where actually needed (delete, leave, kick, end group, freeze use, etc.). A confirmation is a **square popup in the centre of the screen**, with an icon by action type — never a bottom sheet rising from below.
- Toasts: appear at the **top** of the screen. Beautiful, professional, strong design, no emoji. Icon colour by type: success green, info blue, warning orange, error red, gold for special. Title + detail + progress + close X. Swipe to dismiss in **three directions only: right, left, up — never down**. Do NOT show a toast where a confirmation animation already exists (finish, undo, encourage, create, etc.).
- Connectivity: the app is offline-first; things that do not need internet keep working from cache. **No weak-internet indication may appear anywhere** — no toast, no phrase above the name, no text in cached sections, nothing indicating weak internet. Show something only on an actual complete loss of internet, and return silently on reconnection. No skeleton/loading screens, no artificial delay, no simulation buttons. Every section appears immediately.
- Press effect on a group row: light fade only — no long rectangle with borders.

## 3. Bottom navigation

- 4 tabs, in this order (RTL): **اليوم** (Today), **المصحف** (Mushaf), **مجموعاتي** (My Groups), **الترتيب** (Ranking).
- Profile is NOT a bottom tab. It is the avatar icon at the top of the screen, opening the profile/settings screen. Notifications icon is beside it, with an unread badge.
- Style: floating, simple, flat, iOS-like. Tabs distributed full width, edge-to-edge, no side margins. The Today tab touches the right edge, the last tab touches the left edge.
- Icons are outline when inactive and **fill** when selected. **Instagram rule: one single icon per tab, same shape, same size (24px), never swapped for a different icon.** Inactive = the same path stroked (outline); active = the same path filled. No size change, no shrink, no different shape. This applies to all four tabs.
- In Flutter this is easy and must be done the same way: use the outlined/filled pair of the same Material icon (same geometry), e.g. `home_outlined` / `home`, `book_outlined` / `book`, `group_outlined` / `group`, `emoji_events_outlined` / `emoji_events` — or one custom SVG path whose fill is toggled. Do NOT use Lucide for the bottom bar, because Lucide has no filled variants and swapping Lucide icons changes the shape.
- No dots, no yellow/gold dots under the bar.
- Calm movement, no pop. The indicator/pill slides directly to the tapped tab and follows the finger on drag.
- Tapping the current tab scrolls that tab to the top.
- Today icon: home with an arched door. Mushaf icon: open mushaf on a stand.
- The bottom navigation bar itself is not to be redesigned in this handoff — implement it exactly as in the prototype.

## 4. Top bar

- Profile avatar at the top right (RTL), notifications bell beside it.
- Notifications badge: red circle with the number **above** the bell, fully visible, not clipped, number centred.
- Notifications list: reformatted, clean rows with icon, title, detail and time. Tapping a notification opens the relevant screen.

## 5. Today screen (اليوم)

The most important screen. It must not be crowded.

### 5.1 Wird card
- One rich wird card, like the approved reference screenshot.
- Top of the card: a group pill (group name + member count). Tapping it opens a group chooser and switches the whole card: wird pages, surah, group streak, this-week strip and bidding all change to the chosen group. **Personal streak stays the same** when switching groups.
- Card content: today's pages (e.g. "41 ← 45", "5 صفحات"), surah name, khatmah progress, countdown to end of day (Syria time, Asia/Damascus), and three stats:
  - Personal streak (سلسلة — use the word "سلسلة", never "تتابع")
  - Group streak
  - **"لم يُنهوا بعد"** (who has not finished yet) — tapping it shows their names with a "شجّعه" button for each. This replaces the old freeze-points display.
- Buttons on the card: gold **"أنهيت وردي"** (I finished my wird), **"اقرأ الآن"** (opens the assigned wird page directly — in the real app this opens the real mushaf pages; in the prototype the reader is blank), and **"زايد"** (bid).
- Freeze icon: small, in the top-left corner of the wird card, with a counter. It switches with the group. Freeze details are in collapsible accordion sections with arrows (how to earn it / how to use it / this group's details), not all shown at once.
  - Freeze rules: one per month, personal, protects personal and group streak, must be activated before midnight, not after a break. Earned by points: each completed day +10 points, a freeze costs 70 points (a full week), max one stored at a time.
- Success on finishing: drawn success animation with confetti. Undo button after finishing, with a clear animation, available before midnight the same day only.
- This-week strip: Sunday to today, with checkmarks for completed days and a freeze day marked. It changes when switching groups, because completion is per-group.

### 5.2 Groups list below the card
- Simple list of the user's groups: names only, no page number, no surah, no read button. Tapping a group opens the group screen. Press effect: light fade only.
- The list sits in a scrollable area with bottom padding so the last row is reachable above the floating bottom bar.

### 5.3 Empty state (user in no group)
- Designed welcome/empty state: create a group, join by code, discover public groups.
- The **general ranking is still visible** to a user with no group.

## 6. Groups and group screens

### 6.1 My Groups / Discovery (مجموعاتي)
- Clean public-group cards with a join button. No "مجموعاتي" heading on this tab (it is on the Today screen). No two big create/join buttons duplicated here.
- Create (+) and join-by-code (key) actions at the top.
- A group can have a picture. The picture appears **instead of the group icon/letter** in group lists, not as a cover/background. If the user does not upload a picture, many icons are provided to choose from (prototype: 24 icons and 8 colours).

### 6.2 Create Group
- Live preview of the group as it is built. Clear sections, no duplication, no background picture at the top.
- Group picture or icon choice (24 icons, 8 colours) beside the name.
- Privacy: **three clear, always-visible options** — عامة (public), خاصة بالدعوة بالكود (private by invite code), خاصة بموافقة المشرف (private by admin approval). No morphing card, no hidden option.
- Privacy checkmark must be clearly visible: white check on a green circle, not green on green.
- Pages per day: free number chosen by the group, plus quick options 1, 2, 5, 10, half Juz (10), Juz (20).
- Invite is by a 6-digit code only. Anyone with the code joins immediately without approval; the admin can kick them afterwards. Regenerating the code invalidates the old code immediately. Public groups join without a code, immediately.

### 6.3 Group screen
- Header like the other tabs: **group name only**, back button beside it, two buttons on the left (share / options). No first container/box for the title and share buttons, no small group picture in the header, no extra info, no Facebook-style cover image + profile picture.
- Tabs inside the group screen: الورد (Wird) / الأعضاء (Members) / الترتيب (Ranking).
- No "فائز اليوم" (winner of the day) card on the wird tab.
- Khatmah progress: percentage ring with numbers and a Juz bar. No repeated khatmah progress text.
- Three-dots menu (⋯): keep it. One settings option plus Group Log. No two options going to the same place. Group settings/info is shown **only to the admin** — a normal member does not see it at all.
- Share: shows the invite code, a copy button, and the native device share button only. No long messages, no WhatsApp/Facebook buttons.
- Members list: clear completion state per member (finished / not finished), points, streak, wird status. Tapping a member shows their info, with encourage and report options.
- **"شجّعه" (Encourage)**: a button on a friend who has not finished. The friend gets a notification that X encouraged them. Limit: max 2 per day from the same sender to the same recipient. No effect on streak or points. Never use the old wording "شد حيلك" and never use a lightning emoji — use a heart-style icon.
- **Bidding (المزايدة)**: a member can bid extra future pages beyond the day's wird (+1 / +2 / +5 / +10 / free number). Extra pages are future pages after the group's wird that day. The bidder's personal pointer advances past the bid pages, so the following days they are sent new unread pages alone — they do not get days off for pre-reading.
  - Bidding must **not** count merely because a large bid number was entered. The bidder must finish the bid pages for them to count.
  - Show bidding both ways, always visible (no settings toggle to hide it): a gold badge next to the bidder's name (+N pages), and a "مزايدو اليوم" (today's bidders) row under the wird.
  - Two different badges: "bid and finished" (gold) and "bid but not yet finished" (dashed), with a finish-bid button. Bidders are a ranked list, collapsing after the first three.
  - **No progress bar in the bidders list.** The progress bar was removed because it has no meaning here. Do not add a bar under a bidder.
  - Bidding sheet: one counter + one summary line + one confirm button. No chips, no calculation table.
  - If the bid fails but the group wird is completed: group completion counts, personal streak stays, the bid just goes away, no penalty. If the group wird is not completed: personal streak breaks as usual.

### 6.4 Admin Group Settings (admin only)
- Full professional settings screen with tabs (not one very long page).
- Tabs include: general settings (group name, add group picture instead of icon, pages per day — changes apply from the next day only), privacy (the three options from §6.2), members management, supervision.
- **Delete group completely**: a button in the supervision tab, with confirmation. All members are notified "تم حذف مجموعة كذا من قبل المشرف". Deletion must **not** erase members' read pages — pages read stay recorded in each member's personal record; personal streak, points and freeze stay. Only group membership and group streak go.
- Admin transfer: if the admin wants to leave, they can choose a successor; if they leave without choosing, the oldest member becomes admin automatically.
- No temporary pause: pausing a group means ending it; it goes to a finished state and does not return.

### 6.5 Group Log (سجل المجموعة)
- In the three-dots menu. Documented events with date/time and who did it: who joined, who left, who was removed, group name change, pages change, privacy change, invite code regeneration, admin transfer, freeze used, streak broken, bidding, etc.
- Search, filter by type in one compact icon bar (not several container cards), grouping by day, "load more" instead of showing everything at once, clear event phrases with time and event type.

## 7. Mushaf tab — shell only

- The mushaf tab and reader shell exist in the prototype (surah list, grid/list toggle, Ajza button showing the current Juz, search, bookmarks, go-to-page, navigation inside the reader), but the reader page opens **blank, with no Quran words/data**. This is deliberate: the prototype has no Quran text data in it, to keep its size down.
- **Do not implement the real mushaf from this handoff.** The real mushaf (QCF pages, correct font and writing, dark/light mode) is a separate session. In this handoff, keep the mushaf tab/reader shell as-is, opening blank, and make sure "اقرأ الآن" on the Today screen opens the assigned wird page (blank reader for now, real pages later).
- Do not use the Amiri Quran font for the mushaf.

## 8. Ranking (الترتيب)

- One **single unified, comprehensive ranking** combining all criteria into one measure. No many separate criteria/filters, no explanation text, no "how it is calculated" text anywhere — the user only sees the ranking. Delete any ranking explanation, "الأعلى ترتيباً", tie-break or how-it-works text wherever it appears.
- Ranking filter: **no long "فلتر الترتيب" rectangle**. Only a filter icon, top-left in the corner opposite the "الترتيب" title, like the (+) icon in Groups. Tapping it opens the filter sheet.
- Daily ranking is by points earned that day only, not lifetime total. Weekly ranking is the sum of that week's daily points; monthly ranking is the sum of that month's daily points.
- Points: daily points = (pages read today × 10) + speed points (first finisher 40, second 30, third 20, others 10, plus +20 if finished before 12:00 PM). Lifetime total is saved for future benefit, not used for ranking now.
- Ranking types: general ranking and group ranking. General ranking is visible to everyone, including a new user with no group.
- Group ranking design: a distinctive emerald card for first place with a gold crown, gold/silver/bronze medals for the top three, clear chips for finish time and streak, an "أنت" (you) marker on your own row, and a trophy icon beside the ranking title. **No progress bar in group ranking** — it was removed because it has no meaning here.
- Podium for the top three, then rows with points. The winner is displayed first with pages read, finish time and bid amount.

## 9. Streaks

- Personal streak: +1 each completed day, breaks to 0 immediately on one missed day, unless a freeze is used.
- Group streak: freezes (does not increase or decrease, with a notice that the day was incomplete) if only one person missed that day; breaks to 0 immediately only if 2+ missed the same day, or the same person missed 2 consecutive days.
- Timing: Syria time (Asia/Damascus) is the only judge — server time, not phone time. Wird is sent at 6:00 AM Syria time. The day ends at 12:00 AM Syria time. No grace period after midnight.
- Finish button: one press only, no forced staying on the page, no minimum time/scroll tracking, trust-based. Undo if pressed by mistake, before midnight the same day only. Idempotency prevents double counting. An offline finish is saved locally and syncs later with the real finish time; it counts if the real time was before midnight even if the server receives it minutes after, and does not count if it was after midnight.

## 10. Profile, Settings, Statistics, Privacy

### 10.1 Profile / Settings (full screen, opened by tapping the profile picture)
- Calm, uncrowded design: compact profile on one line, a light numbers strip, small (34px) icons, one-line rows with the setting value beside it.
- Day/night mode switch: a **switch toggle with a sun in light mode and a moon/stars in dark mode**. The knob slides smoothly while the theme changes instantly, in the same moment. No fill/circle-expand animation, no lag, no segmented نهاري/ليلي sliding thumb.
- Profile: name/picture from Google login; the user can edit the name and change the picture, saved and persistent after logout/login. (MVP pictures: Google avatar URL only, stored as text, zero storage cost, no file upload.)
- Settings sections: app (updates check, About, share app), notifications, privacy, account deletion (exists, as Google Play requires; on deletion personal data is deleted, membership removed, group streaks do not break; transfer admin first if admin).

### 10.2 Statistics
- Pages read, streak, a bar chart, a 28-day consistency heatmap, group progress, badges.

### 10.3 Privacy
- Only "من يرى تقدّمي؟" (who sees my progress) and data actions. There is **no** fine-grained "what shows to others" control and **no** "تنزيل بياناتي" (download my data) option — both were deleted and must not be re-added.
- Members see each other's name, picture, progress, and who finished / did not.

## 11. Updates, share, About, contact

### 11.1 Update
- Update popup for a new version, and in Settings a press to check the latest version.
- Pressing check must **not** show an intermediate window first. The button itself becomes a loading indicator, then the update window appears.
- The update window must not repeat "إصدار جديد / تحديث جديد". Show: current version number → arrow → new version. Better Arabic phrases, no English phrases.
- "ما الجديد" (what's new) must be scrollable inside the window, because it is fetched from the GitHub Release.

### 11.2 Share app
- Pressing share must **not** show an intermediate sheet. It opens the phone's native share directly, with a beautiful description integrated with the direct download link, to send to WhatsApp etc.
- Download button label must be "تحميل التطبيق" only, direct link to https://github.com/7sn-17/khatwa/releases/latest/download/Khatwa.apk, without mentioning GitHub in the button text. **One tap starts the download immediately** — no intermediate GitHub Release page to look through. Use this direct download link for app share, the "حدّث الآن" (update now) button, and the download button.

### 11.3 About app
- Simple, beautiful, professional info. **No** share button in About (it exists elsewhere — repetition). **No** "معلومات التطبيق" section (developer, current version, latest version, repo). **No** developer name. **No** bottom phrase "بارك الله فيك وفي رفقتك…".
- Contact section, with WhatsApp and Telegram icons:
  - WhatsApp: +963 984 623 461 — https://wa.me/963984623461
  - Telegram: DOVx3 (@DOVx3) — https://t.me/DOVx3

## 12. Notifications

- Today's wird at 6:00 AM with the page range; afternoon reminder if not finished; last warning at 10:00 PM; weekly summary; friend finished; friend bid; today's winner; join/leave/kick; khatmah approaching (10 pages left) and khatmah complete; personal streak broken; group streak frozen; group streak broken; achievements at 7/30/100 days; freeze available.
- No notifications after midnight. Each is sent once, not repeated if already finished.

## 13. Groups — rules summary

- Group size: min 2, max 10. A user can be in more than one group. Creation limit: 3 groups as admin, 5 groups as member.
- Always start at page 1, sequential to 604. No choosing a start page. After page 604: celebration + khatmah certificate (certificate details are for the end). The admin can restart a new khatmah from page 1, end the group, or delete the group.
- Joining mid-khatmah: starts from the current day's wird, not required to read all past pages. May read past pages personally/optionally. Personal streak starts on the joining day.
- Leaving: the streak stays as is, not affected by the leaver. If the leaver finished that day, that day's achievement counts for that day only.
- Changing pages mid-khatmah: the admin can change them, applying from the next day only, not the same day.
- Report/block (advanced): any member can report another (violating name, annoying a member, breaking rules). The report has reporter, reported, group, reason, details, time. The admin sees the reason/details and monitors; a report does not auto-delete. The group admin can ban from the group; a banned member cannot return with the same code or public list.

## 14. What NOT to do

- Do not copy the prototype HTML/CSS/JS into Flutter, and do not use a WebView.
- Do not redesign the bottom navigation bar — implement it exactly as in the prototype.
- Do not add a weak-internet indication, skeleton, artificial delay or simulation anywhere.
- Do not add ranking explanations, "how it is calculated" text, or criteria filters.
- Do not add a fine-grained privacy control or a "download my data" option.
- Do not add a share button to About, an "app info" section, a developer name, or the bottom blessing phrase.
- Do not use the Amiri Quran font, and do not implement the real mushaf from this handoff.
- Do not use emoji as icons. Do not use the old wording "شد حيلك" or a lightning emoji for encouragement.
- Do not change the package name `com.hasan.khatwa`.
- Do not ship the prototype's dummy data as real data.

## 15. Implementation order

1. Theme (`lib/core/theme/app_theme.dart`) and shared widgets (`lib/ui/widgets/`) from §2.
2. Navigation shell (`lib/core/router/app_router.dart`): 4 tabs, state preservation, no redraw (§3).
3. Today screen first, wired to the existing Riverpod providers (§5).
4. Groups / discovery, Create Group, Group screen, Admin Group Settings, Group Log (§6).
5. Ranking (§8).
6. Settings, Statistics, Privacy, Notifications (§10, §12).
7. About / contact, Updates, Share (§11).
8. Mushaf shell only, blank reader (§7) — real mushaf is a separate session.

## 16. Acceptance checklist

- [ ] Every screen in the prototype exists in Flutter and looks like the prototype (light and dark).
- [ ] Switching tabs never flashes, never shows a blank screen, never loses scroll position.
- [ ] Switching groups on the Today card changes wird pages, group streak, this-week strip and bidding, while the personal streak stays the same.
- [ ] The bottom bar is floating, full-width, fixed icon size, no dots, calm movement.
- [ ] The day/night switch changes the theme instantly, sun in light, moon/stars in dark.
- [ ] Toasts appear at the top, swipe right/left/up only, never down.
- [ ] No weak-internet indication anywhere; no skeleton; sections appear immediately.
- [ ] Confirmations are centred square popups, only where needed.
- [ ] Share opens the native share sheet directly; update check loads in place and shows current → new version with scrollable "what's new".
- [ ] "اقرأ الآن" opens the assigned wird page.
- [ ] All strings are in `lib/l10n/app_ar.arb`; no hardcoded Arabic strings in UI code.
- [ ] No dummy data is shipped; every value comes from the real providers.
- [ ] Tested on at least 3 Android screen sizes.
