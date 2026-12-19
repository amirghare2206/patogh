-- PATOQ V14/R7 — database-side Staging smoke checks.
-- Run AFTER migrations through 20261215210000 on STAGING only.
-- This verifies schema, RLS, RPC grants, SECURITY DEFINER and trigger installation.
-- It does not replace the four-account behavioral test plan.

do $$
declare
  v_table regclass := to_regclass('public.venue_booking_requests_v15');
  v_proc regprocedure;
  v_name text;
  v_required text[] := array[
    'list_public_bookable_venues_v15(text,text,integer)',
    'list_public_bookable_venue_spaces_v15(uuid)',
    'create_venue_event_with_duration_v15(jsonb,jsonb,text,uuid,uuid,integer)',
    'create_venue_booking_request_v15(text,uuid,uuid,integer,text)',
    'create_organizer_event_with_venue_request_v15(jsonb,jsonb,text,uuid,uuid,integer,text)',
    'list_my_events_eligible_for_venue_request_v15()',
    'list_my_incoming_venue_booking_requests_v15()',
    'list_my_outgoing_venue_booking_requests_v15()',
    'respond_venue_booking_request_v15(uuid,text,text)',
    'cancel_my_venue_booking_request_v15(uuid,text)',
    'withdraw_my_venue_booking_request_v15(uuid,text)'
  ];
  v_triggers text[] := array[
    'trg_guard_event_publication_pending_venue_request_v15',
    'trg_cancel_pending_venue_requests_on_venue_unavailable_v15',
    'trg_cancel_pending_venue_requests_on_type_unavailable_v15',
    'trg_guard_booked_venue_capacity_v15',
    'trg_guard_booked_space_capacity_v15',
    'trg_guard_venue_event_schedule_conflict_v15',
    'trg_sync_accepted_venue_request_schedule_v15',
    'trg_cancel_pending_venue_requests_on_event_cancel_v15',
    'trg_sync_pulse_venue_booking_requests_v15',
    'trg_guard_pending_venue_request_schedule_v15',
    'trg_guard_venue_space_delete_v15',
    'trg_guard_venue_space_move_v15'
  ];
begin
  if v_table is null then
    raise exception 'R7_STAGING_FAIL: venue_booking_requests_v15 table missing';
  end if;

  if not (select c.relrowsecurity from pg_class c where c.oid=v_table) then
    raise exception 'R7_STAGING_FAIL: RLS is not enabled on venue_booking_requests_v15';
  end if;

  if has_table_privilege('anon', v_table, 'SELECT')
     or has_table_privilege('anon', v_table, 'INSERT')
     or has_table_privilege('authenticated', v_table, 'SELECT')
     or has_table_privilege('authenticated', v_table, 'INSERT')
     or has_table_privilege('authenticated', v_table, 'UPDATE')
     or has_table_privilege('authenticated', v_table, 'DELETE') then
    raise exception 'R7_STAGING_FAIL: direct client table privileges must remain revoked';
  end if;

  foreach v_name in array v_required loop
    v_proc := to_regprocedure('public.'||v_name);
    if v_proc is null then
      raise exception 'R7_STAGING_FAIL: required RPC missing: %',v_name;
    end if;
    if not has_function_privilege('authenticated',v_proc,'EXECUTE') then
      raise exception 'R7_STAGING_FAIL: authenticated EXECUTE missing: %',v_name;
    end if;
    if has_function_privilege('anon',v_proc,'EXECUTE') then
      raise exception 'R7_STAGING_FAIL: anon EXECUTE unexpectedly granted: %',v_name;
    end if;
    if not exists(
      select 1 from pg_proc p
      where p.oid=v_proc and p.prosecdef=true
        and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%'
    ) then
      raise exception 'R7_STAGING_FAIL: SECURITY DEFINER/search_path check failed: %',v_name;
    end if;
  end loop;

  foreach v_name in array v_triggers loop
    if not exists(
      select 1 from pg_trigger t
      where t.tgname=v_name and t.tgenabled<>'D'
        and t.tgrelid in (
          'public.patogh_events'::regclass,
          'public.venues'::regclass,
          'public.venue_types'::regclass,
          'public.venue_spaces'::regclass,
          v_table
        )
    ) then
      raise exception 'R7_STAGING_FAIL: trigger missing or disabled: %',v_name;
    end if;
  end loop;

  if not exists(
    select 1 from pg_indexes
    where schemaname='public' and indexname='venue_booking_requests_one_active_per_event_v15'
  ) then
    raise exception 'R7_STAGING_FAIL: active-request uniqueness index missing';
  end if;

  if not exists(
    select 1 from information_schema.columns
    where table_schema='public' and table_name='patogh_events'
      and column_name='duration_minutes'
  ) then
    raise exception 'R7_STAGING_FAIL: patogh_events.duration_minutes missing';
  end if;

  if to_regprocedure('public.guard_pending_venue_request_schedule_v15()') is null then
    raise exception 'R7_STAGING_FAIL: pending schedule guard function missing';
  end if;
  if to_regprocedure('public.guard_venue_space_identity_v15()') is null then
    raise exception 'R8_STAGING_FAIL: venue-space identity guard function missing';
  end if;
  raise notice 'R7/R8_STAGING_SCHEMA_OK: table, RLS, 11 RPCs, 12 triggers, grants and indexes verified';
end $$;
