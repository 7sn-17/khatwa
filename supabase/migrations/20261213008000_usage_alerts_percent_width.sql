-- `usage_alerts.percent` has to be able to hold the percentage it is given.
--
-- `20261213007000_usage_alert_honesty.sql` removed the old `least(…, 9999.99)`
-- display cap so the alert reports what was measured, and that immediately
-- showed why the cap existed: the column is `numeric(10,2)`, whose ceiling is
-- 99,999,999.99, and a real measurement against a misconfigured limit (the phase
-- 1.5 suite's `limit_value = 1`) computes a percentage far past it — the insert
-- errors instead of lying quietly, which is the honest failure but not a useful
-- one.
--
-- A percent is a small number in every case that matters (a free-plan alert lives
-- between 70 and a few hundred), and a measurement that says "a billion per cent"
-- is a *configuration* fault the admin should still be told about, once, with the
-- measurement in it. `numeric(14,2)` holds any of it (up to 10¹²), so no cap is
-- needed anywhere: the value stored is the value computed.

alter table public.usage_alerts
  alter column percent type numeric(14, 2);

comment on column public.usage_alerts.percent is
  'The measured percentage of the metric''s limit, as computed (never capped — a wild value means the limit is wrong, and the notification carries the measurement too).';
