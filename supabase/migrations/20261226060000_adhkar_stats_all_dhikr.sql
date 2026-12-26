-- Adhkar consistency for every dhikr category (except du'a), shown in
-- Statistics instead of Profile.
--
-- Categories: morning, evening, sleep, after_prayer and waking. Duas are
-- excluded by design. A day counts for a category only when every canonical
-- item of that category was recorded on the server's Damascus day; today
-- incomplete keeps a live streak through yesterday, and a missed yesterday
-- resets it to zero. No jobs, points, badges or other tables are touched.

drop function if exists public.my_adhkar_stats();

create function public.my_adhkar_stats()
returns table (
  morning_streak integer,
  morning_days integer,
  evening_streak integer,
  evening_days integer,
  sleep_streak integer,
  sleep_days integer,
  after_prayer_streak integer,
  after_prayer_days integer,
  waking_streak integer,
  waking_days integer
)
language plpgsql
security definer
set search_path = ''
stable
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  return query
  with recursive categories(category, ord) as (
    values
      ('morning', 1),
      ('evening', 2),
      ('sleep', 3),
      ('after_prayer', 4),
      ('waking', 5)
  ),
  completed as (
    select c.day, c.category
    from public.adhkar_item_completions c
    join categories cat on cat.category = c.category
    where c.user_id = me
    group by c.day, c.category
    having count(distinct c.item_id) >=
      public.adhkar_category_total(c.category)
  ),
  anchors as (
    select cat.category,
           case
             when exists (
               select 1 from completed cd
               where cd.category = cat.category and cd.day = today
             ) then today
             else today - 1
           end as anchor
    from categories cat
  ),
  walk as (
    select a.category, a.anchor as day, 1 as len
    from anchors a
    where exists (
      select 1 from completed cd
      where cd.category = a.category and cd.day = a.anchor
    )
    union all
    select w.category, w.day - 1, w.len + 1
    from walk w
    join completed cd
      on cd.category = w.category and cd.day = w.day - 1
  ),
  streaks as (
    select category, max(len)::integer as streak
    from walk
    group by category
  ),
  totals as (
    select category, count(*)::integer as days
    from completed
    group by category
  )
  select
    coalesce((select s.streak from streaks s where s.category = 'morning'), 0),
    coalesce((select t.days from totals t where t.category = 'morning'), 0),
    coalesce((select s.streak from streaks s where s.category = 'evening'), 0),
    coalesce((select t.days from totals t where t.category = 'evening'), 0),
    coalesce((select s.streak from streaks s where s.category = 'sleep'), 0),
    coalesce((select t.days from totals t where t.category = 'sleep'), 0),
    coalesce((select s.streak from streaks s where s.category = 'after_prayer'), 0),
    coalesce((select t.days from totals t where t.category = 'after_prayer'), 0),
    coalesce((select s.streak from streaks s where s.category = 'waking'), 0),
    coalesce((select t.days from totals t where t.category = 'waking'), 0);
end;
$fn$;

comment on function public.my_adhkar_stats() is
  'The caller''s own streaks and total completed Damascus days for every dhikr category except du''a (morning, evening, sleep, after_prayer, waking), from real recorded items.';

revoke all on function public.my_adhkar_stats() from public, anon;
grant execute on function public.my_adhkar_stats() to authenticated;
