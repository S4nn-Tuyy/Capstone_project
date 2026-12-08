create table public.tiket_push_attempts (
  riwayat_id uuid primary key
    references public.tiket_riwayat(id) on delete cascade,
  attempted_at timestamptz not null default now()
);

comment on table public.tiket_push_attempts is
  'Idempotency ledger for best-effort push notifications tied to ticket history events.';

alter table public.tiket_push_attempts enable row level security;
revoke all on public.tiket_push_attempts from public, anon, authenticated;
grant select, insert on public.tiket_push_attempts to service_role;
