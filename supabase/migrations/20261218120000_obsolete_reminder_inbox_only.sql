-- Stage C moved the afternoon and 22:00 reminders to the member's device.
-- The server dispatcher no longer enqueues them, but a legacy pending row could
-- still be delivered by an older drain beside the local notification (owner's
-- report, 2026-12-18: two 10 PM alerts, different wording, same concept).
--
-- Keep any such row in the inbox, but never push it. Newer sends also treat
-- these two types as in-app only at delivery time, so this is a second lock.

update public.notifications_log
set push_enabled = false
where type in ('afternoon', 'warning')
  and status = 'pending'
  and push_enabled is distinct from false;
