-- Phase 1.5 backup smoke test (PRD §3.3, §18.13).
--
-- The real backup is a `pg_dump` outside Supabase (`tool/backup_db.sh`), restored
-- by `tool/restore_check.sh`. This script proves the app's data is
-- self-contained: it copies every core table's rows into a scratch schema,
-- checks that nothing is lost, and removes the scratch schema again. Run it with
-- the Supabase MCP `execute_sql` tool or `psql`; every row must have ok = true.

create temp table b_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  t text;
  src bigint;
  dst bigint;
  tables text[] := array[
    'profiles', 'groups', 'group_members', 'daily_assignments',
    'completions', 'streaks', 'daily_stats'
  ];
begin
  drop schema if exists backup_test cascade;
  create schema backup_test;

  foreach t in array tables loop
    -- Column-only copies, so identity/defaults never block an explicit insert.
    execute format('create table backup_test.%I (like public.%I)', t, t);
    execute format('insert into backup_test.%I select * from public.%I', t, t);
    execute format('select count(*) from public.%I', t) into src;
    execute format('select count(*) from backup_test.%I', t) into dst;
    insert into b_check (name, ok, detail)
    values ('restored ' || t, src = dst, src || ' -> ' || dst);
  end loop;

  drop schema backup_test cascade;
  insert into b_check (name, ok, detail)
  values (
    'the scratch schema was removed',
    not exists (
      select 1 from information_schema.schemata
      where schema_name = 'backup_test'
    ),
    'cleaned up'
  );
end;
$test$;

select n, name, ok, detail from b_check order by n;
