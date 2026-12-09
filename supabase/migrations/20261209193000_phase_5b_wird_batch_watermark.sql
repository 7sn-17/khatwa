-- Phase 5b follow-up — the daily wird batch gets its own watermark.
--
-- Reported by the owner: after the 06:00 notification they received the same
-- reminder again in the afternoon, twice. The dispatcher decided whether the
-- day's wird had gone out by asking whether any `wird` row existed for that
-- day — a global question. Once such a row went missing, every following run
-- re-broadcast it to all members. A `job_state('wird_notifications')` marker
-- records the day the batch actually ran, so a missing row can never cause a
-- second broadcast.

-- ===========================================================================
-- 6. The dispatcher: catch up a missed distribution, queue what is due, and
-- apply the 90% pause AFTER queueing so a paused type can never slip out.
-- ===========================================================================
create or replace function public.dispatch_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  damascus timestamp := (coalesce(p_now, now()) at time zone 'Asia/Damascus');
  today date := damascus::date;
  hh integer := extract(hour from damascus)::integer;
  paused boolean;
  created integer := 0;
  pending integer;
begin
  perform public.prune_notifications(p_now);

  select coalesce(f.enabled, false) into paused
  from public.feature_flags f where f.key = 'notifications_paused';
  paused := coalesce(paused, false);

  -- Catch up a missed 06:00 distribution (PRD §16.16): without it there are no
  -- assignments, so the day would be lost. `distribute_daily_wird` is idempotent
  -- and records its watermark.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s where s.job = 'distribute'),
       '0001-01-01'::date
     ) < today then
    perform public.distribute_daily_wird();
  end if;

  -- Today's wird: due at 06:00, once a day, and still catch-up-able later the
  -- same day if the 06:00 run was missed.
  --
  -- The watermark is what makes this safe. The old guard asked "does any
  -- wird row exist for today?" — a global question: if a row ever went
  -- missing (a prune, a manual delete, a bug) the next run treated the whole
  -- day as un-sent and pushed the wird to every member a second time.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s
         where s.job = 'wird_notifications'),
       '0001-01-01'::date
     ) < today then
    created := created + public.enqueue_wird_notifications(today, hh >= 7);
    insert into public.job_state (job, last_day, updated_at)
    values ('wird_notifications', today, now())
    on conflict (job) do update
      set last_day = excluded.last_day, updated_at = now();
  end if;

  if hh >= 16 and hh < 22 then
    created := created + public.enqueue_reminder_notifications(today, 'afternoon');
  end if;

  -- Two hours before the end of the day, and never after midnight.
  if hh >= 22 then
    created := created + public.enqueue_reminder_notifications(today, 'warning');
  end if;

  -- Apply the pause only after queueing, so this run cannot enqueue a reminder
  -- that the pause is meant to stop. Essential types stay (today's wird and the
  -- last warning, PRD §12.5).
  if paused then
    update public.notifications_log
      set status = 'skipped', error = 'paused'
      where status = 'pending' and type in ('afternoon', 'friend_finished');
  end if;

  select count(*) into pending
  from public.notifications_log where status = 'pending';
  if pending > 0 then
    perform public.poke_notifier();
  end if;

  insert into public.job_state (job, last_day, updated_at)
  values ('notifications', today, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;
