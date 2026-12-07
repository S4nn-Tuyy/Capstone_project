-- Publish emergency-contact changes for RLS-scoped in-app refreshes.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    raise exception 'Publication supabase_realtime tidak ditemukan';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'kontak_darurat'
  ) then
    alter publication supabase_realtime add table public.kontak_darurat;
  end if;
end;
$$;
