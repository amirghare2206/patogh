-- Patogh V14 Phase 9/10: cross-role realtime coverage and RPC permission closure.
-- Apply to Staging after Batch 4. This migration does not enable any feature flag.
begin;

-- list_private_events_v14 was introduced after the global SECURITY DEFINER
-- hardening migration. Close its default PUBLIC execute grant explicitly.
-- The RPC returns private event metadata only after checking auth.uid() and
-- only for the host or a currently invited user; authenticated is the sole
-- intended caller role.
revoke all on function public.list_private_events_v14()
  from public, anon, authenticated;
grant execute on function public.list_private_events_v14()
  to authenticated;

-- A small, non-sensitive pulse table is the Realtime signal for modules whose
-- underlying rows are intentionally RPC-only. It contains no user, event,
-- payment, or private-content identifiers; each authenticated client refreshes
-- its own authorized RPC views after receiving a module pulse.
create table if not exists public.module_sync_pulses_v14 (
  module_key text primary key,
  revision bigint not null default 0,
  updated_at timestamptz not null default now(),
  constraint module_sync_pulses_v14_key_check check (module_key in (
    'event_requests', 'event_operations', 'circles', 'memorials', 'calendar', 'memories',
    'private_events', 'clubs', 'conferences', 'enterprise', 'sponsorship',
    'surprises', 'golrizon', 'discovery', 'roles'
  ))
);

alter table public.module_sync_pulses_v14 enable row level security;
revoke all on public.module_sync_pulses_v14 from public, anon, authenticated;
grant select on public.module_sync_pulses_v14 to authenticated;
drop policy if exists module_sync_pulses_authenticated_read_v14
  on public.module_sync_pulses_v14;
create policy module_sync_pulses_authenticated_read_v14
  on public.module_sync_pulses_v14
  for select to authenticated
  using (true);

insert into public.module_sync_pulses_v14(module_key)
values
  ('event_requests'), ('event_operations'), ('circles'), ('memorials'), ('calendar'), ('memories'),
  ('private_events'), ('clubs'), ('conferences'), ('enterprise'),
  ('sponsorship'), ('surprises'), ('golrizon'), ('discovery'), ('roles')
on conflict (module_key) do nothing;

create or replace function public.touch_module_sync_pulse_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_module_key text := coalesce(TG_ARGV[0], '');
begin
  if v_module_key not in (
    'event_requests', 'event_operations', 'circles', 'memorials', 'calendar', 'memories',
    'private_events', 'clubs', 'conferences', 'enterprise', 'sponsorship',
    'surprises', 'golrizon', 'discovery', 'roles'
  ) then
    raise exception 'INVALID_SYNC_MODULE';
  end if;

  insert into public.module_sync_pulses_v14(module_key, revision, updated_at)
  values (v_module_key, 1, now())
  on conflict (module_key) do update
    set revision = public.module_sync_pulses_v14.revision + 1,
        updated_at = excluded.updated_at;
  return null;
end;
$$;
revoke all on function public.touch_module_sync_pulse_v14()
  from public, anon, authenticated;

-- Trigger registration is idempotent and skips optional tables that are not
-- present in an older Staging schema. Triggers are statement-level so bulk
-- writes emit one pulse per module rather than one event per row.
do $$
declare
  v_row record;
begin
  for v_row in
    select * from (values
      ('event_requests', 'event_requests'),
      ('event_request_supporters', 'event_requests'),
      ('event_checkins_v14', 'event_operations'),
      ('event_operations_audit_v14', 'event_operations'),
      ('circles', 'circles'),
      ('circle_members', 'circles'),
      ('memorials_v14', 'memorials'),
      ('memorial_members_v14', 'memorials'),
      ('memorial_messages_v14', 'memorials'),
      ('calendar_sources', 'calendar'),
      ('calendar_occasions', 'calendar'),
      ('personal_occasions', 'calendar'),
      ('occasion_reminders', 'calendar'),
      ('event_opportunities', 'calendar'),
      ('sports_seasonal_events', 'calendar'),
      ('event_memories', 'memories'),
      ('memory_capsules', 'memories'),
      ('event_invitations', 'private_events'),
      ('private_event_details', 'private_events'),
      ('private_event_publications', 'private_events'),
      ('membership_clubs', 'clubs'),
      ('club_memberships', 'clubs'),
      ('conference_registrations', 'conferences'),
      ('conference_details', 'conferences'),
      ('conference_ticket_tiers', 'conferences'),
      ('conference_sessions', 'conferences'),
      ('conference_speakers', 'conferences'),
      ('corporate_requests', 'enterprise'),
      ('corporate_proposals', 'enterprise'),
      ('organizations', 'enterprise'),
      ('organization_members', 'enterprise'),
      ('organization_member_invites_v14', 'enterprise'),
      ('organization_budgets', 'enterprise'),
      ('employee_credits', 'enterprise'),
      ('event_sponsorships', 'sponsorship'),
      ('sponsors', 'sponsorship'),
      ('sponsored_invitations', 'sponsorship'),
      ('surprise_plans', 'surprises'),
      ('surprise_members', 'surprises'),
      ('surprise_items', 'surprises'),
      ('golrizon_campaigns', 'golrizon'),
      ('golrizon_contributions', 'golrizon'),
      ('golrizon_allocations', 'golrizon'),
      ('golrizon_settlements_v14', 'golrizon'),
      ('payment_intents_v14', 'golrizon'),
      ('payment_ledger_v14', 'golrizon'),
      ('venue_profiles', 'discovery'),
      ('coordinator_profiles', 'discovery'),
      ('organizer_profiles', 'discovery'),
      ('user_blocks', 'discovery'),
      ('user_roles', 'roles'),
      ('role_requests', 'roles')
    ) as module_tables(table_name, module_key)
  loop
    if to_regclass(format('public.%I', v_row.table_name)) is not null then
      execute format(
        'drop trigger if exists %I on public.%I',
        'trg_sync_pulse_' || v_row.table_name,
        v_row.table_name
      );
      execute format(
        'create trigger %I after insert or update or delete on public.%I for each statement execute function public.touch_module_sync_pulse_v14(%L)',
        'trg_sync_pulse_' || v_row.table_name,
        v_row.table_name,
        v_row.module_key
      );
    end if;
  end loop;
end $$;

-- Publish only the safe signal table. Private business tables remain RPC-only.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'module_sync_pulses_v14'
     ) then
    execute 'alter publication supabase_realtime add table public.module_sync_pulses_v14';
  end if;
end $$;

commit;
