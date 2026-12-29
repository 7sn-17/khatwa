# Streak freeze system and 70% group streak

Owner decisions, 2026-12-29.

## Group streak — 70% threshold

- A group day succeeds when at least 70% of the expected members completed
  their wird that day: `completed * 100 >= participants * 70`.
- Fewer than 70% breaks the group streak immediately. It is no longer tied to
  one member, a two-day rule or a personal freeze.
- Server migration: `supabase/migrations/20261229140000_group_streak_70_percent.sql`;
  test: `supabase/tests/group_streak_threshold.sql`.

## Personal freeze — commitment-day system

- Freezes are earned by actual commitment days, not bought with points.
- Required days per freeze: 7, 14, 21, 28; after the fourth the requirement
  grows by 1.5× (42, 63, 95, 142, 213, 320, …). Cumulative: 7, 21, 42, 70,
  112, 175, 270, 412, 625, 945, …
- Per member state on `user_progress`: available stock, lifetime earned total,
  cycle earned index, commitment days (the live personal streak) and
  `streak_frozen`. Using a freeze lowers stock only; earned total/difficulty
  and progress do not retreat.
- At midnight `settle_pending_absences` turns a pending wird into `frozen` when
  a freeze is available (one consumed) or `missed` otherwise. Both deduct 10
  points from the available balance, floored at zero, booked as durable
  `member_adjustments` rows (`reason = 'absence_penalty'`). A freeze day earns
  no daily points and does not increase commitment days.
- Unprotected absence resets the personal streak and the cycle's difficulty
  index/progress; lifetime earned total stays. Late completion removes the
  absence penalty.
- Push notices: `freeze_earned` when a freeze is earned and `freeze_used` when
  it is consumed automatically; both ride the «السلسلة» switch and are pushed
  by `send-notifications`.
- Server migration: `supabase/migrations/20261229150000_new_freeze_system.sql`;
  test: `supabase/tests/new_freeze_system.sql`.

## Client UI

- **Statistics:** new `FreezeCard` (`lib/ui/widgets/design/freeze_card.dart`)
  with gentle snowflake/sparkle motion (reduce-motion respected), available
  stock, total earned, commitment-day progress to the next freeze, remaining
  days and automatic-use/10-point note. Old manual freeze purchase sheet and
  Today/Group freeze buttons are removed; profile keeps the available count.
- **Frozen visual:** wherever a member's personal streak is drawn, a
  `streak_frozen` member shows a snowflake (ice) instead of the flame: Today
  stat card, Statistics hero/consistency panel, profile chip, member profile,
  group ranking chips, app-admin group members and ranking board rows.
- **Settings:** the per-group freeze switch is removed from Group Settings.
- Old points-based `buy_freeze`/`use_freeze` and `freezes` table remain for
  older installed builds and existing SQL suites; the new client never calls
  them.
