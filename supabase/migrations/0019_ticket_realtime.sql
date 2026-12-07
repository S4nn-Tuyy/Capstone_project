-- Publish ticket changes for in-app updates; existing RLS policies scope rows.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    raise exception 'Publication supabase_realtime tidak ditemukan';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'tiket'
  ) then
    alter publication supabase_realtime add table public.tiket;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'tiket_riwayat'
  ) then
    alter publication supabase_realtime add table public.tiket_riwayat;
  end if;
end;
$$;
