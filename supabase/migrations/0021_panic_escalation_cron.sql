-- Durable fallback for Panic escalation if the Edge Runtime task is interrupted.
create index if not exists insiden_panic_escalation_due_idx
  on public.insiden (created_at)
  where status = 'aktif' and eskalasi_at is null and not is_latihan;

create or replace function public.escalate_pending_insiden()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_escalated integer;
begin
  update public.insiden as i
  set eskalasi_at = pg_catalog.now()
  where i.status = 'aktif'
    and i.eskalasi_at is null
    and not i.is_latihan
    and i.created_at <= pg_catalog.now() - interval '60 seconds'
    and not exists (
      select 1
      from public.insiden_penerima as ip
      where ip.insiden_id = i.id
        and ip.respons = 'menuju'
    );

  get diagnostics v_escalated = row_count;
  return v_escalated;
end;
$$;

alter function public.escalate_pending_insiden() owner to postgres;
revoke all on function public.escalate_pending_insiden()
  from public, anon, authenticated, service_role;
grant execute on function public.escalate_pending_insiden() to postgres;

-- Keep exactly one job; it complements the faster best-effort Edge task.
do $$
declare
  v_job_id bigint;
begin
  for v_job_id in
    select jobid
    from cron.job
    where jobname = 'wesbar-panic-auto-escalation'
  loop
    perform cron.unschedule(v_job_id);
  end loop;

  perform cron.schedule(
    'wesbar-panic-auto-escalation',
    '* * * * *',
    'select public.escalate_pending_insiden();'
  );
end;
$$;
