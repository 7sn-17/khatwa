# CONTINUE — where to pick this up (branch `audit-batch-2`, PR #12)

**Release hold stands:** no version bump, no `main` merge, no APK/OTA, no catalog
change. Everything below is pushed and `./tool/preflight.sh` is clean.

## Start from

CI on the branch: the last several commits pass `verify`; earlier red runs were
the `detect` job publishing on a `pull_request` run (fixed in
`.github/workflows/ci.yml`) and a run of analyzer lints in the new reminder code
(all fixed). **Confirm the newest run is green before adding code.**

## Done in this session (all pushed)

| Area | Where |
| --- | --- |
| **Day-end warning never fires on a finished day** | `lib/logic/services/reminder_plan.dart` (new, pure), `reminder_service.dart` (dated one-shots, `reconcile`), `wird_provider.dart` (reconcile on every read of today) |
| Reminders: per-slot switches, day-end named, permissions rows, test notification | `reminder_prefs_store.dart`, `reminders_screen.dart`, ARB (AR + EN mirror) |
| Reminder tap opens its group's Today | `reminder_service.dart` (`onReminderTapped`), `reminder_provider.dart` |
| **CI: a PR run must never publish** | `.github/workflows/ci.yml` (`detect`) |
| Reports & penalties: schema, RPCs, effects, mute enforcement | `supabase/migrations/20261215050000_*`, `20261215060000_*` — **27 checks green live** |
| `member_profile_summary` + shared groups | `supabase/migrations/20261215070000_*` — **16 checks green live** |
| Inbox rows route (all types) | `lib/ui/models/notification_target.dart` (new, pure), `notifications_screen.dart`, `ui_models.dart`, `open_suggestion_provider.dart` |

## Next item, in order

1. **E) Master Batch UI** (nothing started):
   * global `AppImageViewer` (Hero, `InteractiveViewer` 1–4×, double-tap, close
     by X / backdrop / swipe-down at scale 1 / back) — **everything except mushaf
     pages**;
   * the unified `MemberProfileSheet` v2 over `member_profile_summary`
     (`docs/reports-penalties.md` §UI has the shape; ranking + group + admin);
   * the admin **Reports & penalties** screen over `admin_report_list` /
     `admin_report_resolve` / `admin_penalty_apply` / `admin_penalty_list` /
     `admin_penalty_lift` — filters, the reporter shown to the group admin, the
     penalty dialog with a double confirm, active penalties + lift.
2. **F) Reading-log validation** — ordered pages + dwell in `complete_wird` /
   `record_mazayada_session`, with legacy build-11 clients accepted
   conservatively (caps), SQL + Flutter tests.
3. **Reminders A3 leftover** — user-level scheduling that does not wait for the
   «التذكيرات» screen (the store's known-groups list still decides on a launch
   that cannot read the groups).

## Traps this session paid for (do not re-learn)

* `flutter_local_notifications`: **never** `matchDateTimeComponents` — a repeat
  matches the next *time-of-day*, so an alarm armed "for tomorrow" fires tonight.
  `test/logic/reminder_plan_test.dart` guards it by reading the source.
* Never `_plugin.cancelAll()`: cancel by the app's own dated ids.
* The analyzer is strict: `@immutable` on value classes, `cascade_invocations`,
  `avoid_escaping_inner_quotes`, `prefer_const_declarations`,
  `prefer_const_constructors`, and **80 columns hard** (`./tool/preflight.sh`).
* A user may administer **3** groups at most (`too_many_admin_groups`), so a
  test needing six groups must use factory owners.
* The `detect` job: only a tag push, a `workflow_dispatch` or a `main` push may
  publish.
