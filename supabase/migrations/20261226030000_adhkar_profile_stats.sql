-- Adhkar consistency in the member's Profile/Statistics area.
--
-- Morning and evening are reported separately from the real recorded items in
-- `adhkar_item_completions`: a day counts as completed for a category only when
-- every canonical item of that category was recorded on the server's Damascus
-- day. The streak includes today when completed and otherwise runs through
-- yesterday (today is not missed yet); a missing yesterday resets it to zero.
-- No jobs, points, badges or other tables are touched.

create or replace function public.my_adhkar_stats()
returns table (
  morning_streak integer,
  morning_days integer,
  evening_streak integer,
  evening_days integer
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
  with recursive completed as (
    select c.day, c.category
    from public.adhkar_item_completions c
    where c.user_id = me
      and c.category in ('morning', 'evening')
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
    from (values ('morning'), ('evening')) as cat(category)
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
    coalesce((select t.days from totals t where t.category = 'evening'), 0);
end;
$fn$;

comment on function public.my_adhkar_stats() is
  'The caller''s own morning and evening adhkar streaks/total completed Damascus days from real recorded items.';

revoke all on function public.my_adhkar_stats() from public, anon;
grant execute on function public.my_adhkar_stats() to authenticated;
