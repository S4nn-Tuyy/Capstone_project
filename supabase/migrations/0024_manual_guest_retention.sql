-- Delete complete manual guest records after the approved 90-day retention.
create index if not exists log_gerbang_manual_retention_idx
  on public.log_gerbang(created_at)
  where metode_pencatatan = 'manual';

create or replace function public.purge_expired_manual_gate_logs()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted bigint;
begin
  delete from public.log_gerbang l
  where l.metode_pencatatan = 'manual'
    and l.created_at < pg_catalog.clock_timestamp() - interval '90 days';

  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

alter function public.purge_expired_manual_gate_logs() owner to postgres;
revoke all on function public.purge_expired_manual_gate_logs()
  from public, anon, authenticated, service_role;
grant execute on function public.purge_expired_manual_gate_logs() to postgres;

do $$
declare
  v_job_id bigint;
begin
  for v_job_id in
    select jobid
    from cron.job
    where jobname = 'wesbar-manual-guest-retention'
  loop
    perform cron.unschedule(v_job_id);
  end loop;

  perform cron.schedule(
    'wesbar-manual-guest-retention',
    '0 2 * * *',
    'select public.purge_expired_manual_gate_logs();'
  );
end;
$$;
