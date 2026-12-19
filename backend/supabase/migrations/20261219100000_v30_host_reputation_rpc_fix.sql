-- V30: resolve the current host's reputation through an owner-scoped RPC.
-- The venues table is intentionally RPC-only; clients must not SELECT it directly.
begin;

create or replace function public.get_my_venue_reputation_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_venue_id uuid;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select v.id
    into v_venue_id
  from public.venues v
  where v.owner_id = v_uid
    and v.approved = true
  order by v.created_at
  limit 1;

  if v_venue_id is null then
    raise exception 'APPROVED_VENUE_REQUIRED';
  end if;

  return public.get_venue_reputation_v14(v_venue_id);
end;
$$;

revoke all on function public.get_my_venue_reputation_v14() from public, anon;
grant execute on function public.get_my_venue_reputation_v14() to authenticated;

commit;
