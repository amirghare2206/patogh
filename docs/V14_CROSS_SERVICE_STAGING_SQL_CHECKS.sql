-- PATOQ V14/R9 cross-service consistency smoke checks.
-- Run ONLY on the dedicated Supabase STAGING project after all migrations
-- through 20261215230000 have been applied.
-- This validates schema/privileges; it does not replace multi-account behavior tests.

do $$
declare
  v_proc regprocedure;
  v_name text;
  v_triggers text[] := array[
    'trg_sync_conference_registration_capacity_v14',
    'trg_cancel_conference_registrations_on_event_cancel_v14',
    'trg_cancel_free_reservations_on_event_cancel_v14',
    'trg_guard_conference_details_owner_v14',
    'trg_guard_conference_tiers_owner_v14',
    'trg_guard_conference_speakers_owner_v14',
    'trg_guard_conference_sessions_owner_v14'
  ];
  v_required text[] := array[
    'get_my_role_operations_v14(text)',
    'checkin_conference_registration_v14(text)',
    'register_conference_v14(text,uuid)',
    'list_conferences_v14()',
    'list_my_conference_registrations_v14()',
    'cancel_my_conference_registration_v14(uuid)',
    'discover_experiences_v14(text,text,bigint,integer)',
    'record_discovery_interaction_v14(text,text,text)'
  ];
begin
  if to_regclass('public.venue_booking_requests_v15') is null then
    raise exception 'R9_STAGING_FAIL: venue booking table missing; apply R7/R8 first';
  end if;
  if to_regclass('public.social_links') is null then
    raise exception 'R9_STAGING_FAIL: social_links table missing';
  end if;
  if to_regclass('public.visible_social_links_v14') is null then
    raise exception 'R9_STAGING_FAIL: visible_social_links_v14 view missing';
  end if;

  if not (select relrowsecurity from pg_class where oid='public.social_links'::regclass) then
    raise exception 'R9_STAGING_FAIL: social_links RLS is not enabled';
  end if;
  if not exists(select 1 from pg_policies where schemaname='public'
    and tablename='social_links' and policyname='social_links_owner_all_v14') then
    raise exception 'R9_STAGING_FAIL: owner-only social_links policy missing';
  end if;
  if has_table_privilege('anon','public.social_links','SELECT')
     or has_table_privilege('anon','public.social_links','INSERT') then
    raise exception 'R9_STAGING_FAIL: anon has social_links table access';
  end if;
  if not exists(select 1 from pg_class c where c.oid='public.visible_social_links_v14'::regclass
    and coalesce(c.reloptions,'{}') @> array['security_barrier=true']) then
    raise exception 'R9_STAGING_FAIL: social-link visibility view must be security_barrier';
  end if;
  if not has_table_privilege('authenticated','public.visible_social_links_v14','SELECT') then
    raise exception 'R9_STAGING_FAIL: authenticated cannot read visible social links view';
  end if;

  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='social_links') then
    raise exception 'R9_STAGING_FAIL: social_links is not in supabase_realtime publication';
  end if;

  foreach v_name in array v_triggers loop
    if not exists(select 1 from pg_trigger t
      where t.tgname=v_name and t.tgenabled<>'D') then
      raise exception 'R9_STAGING_FAIL: cross-service trigger missing or disabled: %',v_name;
    end if;
  end loop;
  if not exists(select 1 from pg_trigger t
    where t.tgname='trg_sync_conference_registration_capacity_v14'
      and t.tgrelid='public.conference_registrations'::regclass
      and pg_get_triggerdef(t.oid) ilike '%registration_status%') then
    raise exception 'R9_STAGING_FAIL: conference capacity trigger must watch registration_status';
  end if;
  if to_regprocedure('public.sync_event_reservation_capacity_v14()') is null
     or has_function_privilege('authenticated',to_regprocedure('public.sync_event_reservation_capacity_v14()'),'EXECUTE') then
    raise exception 'R9_STAGING_FAIL: capacity trigger function missing or directly executable';
  end if;
  if to_regprocedure('public.guard_conference_management_active_role_v14()') is null
     or has_function_privilege('authenticated',to_regprocedure('public.guard_conference_management_active_role_v14()'),'EXECUTE') then
    raise exception 'R9_STAGING_FAIL: conference management guard missing or directly executable';
  end if;
  if to_regprocedure('public.cancel_conference_registrations_on_event_cancel_v14()') is null
     or has_function_privilege('authenticated',to_regprocedure('public.cancel_conference_registrations_on_event_cancel_v14()'),'EXECUTE') then
    raise exception 'R9_STAGING_FAIL: conference cancellation trigger function missing or directly executable';
  end if;
  if to_regprocedure('public.cancel_free_reservations_on_event_cancel_v14()') is null
     or has_function_privilege('authenticated',to_regprocedure('public.cancel_free_reservations_on_event_cancel_v14()'),'EXECUTE') then
    raise exception 'R9_STAGING_FAIL: free reservation cancellation trigger function missing or directly executable';
  end if;

  if exists(
    select 1 from public.reservations r
    join public.patogh_events e on e.id=r.event_id
    where e.event_mode='conference' and r.status in ('reserved','confirmed','waitlist')
  ) then
    raise exception 'R9_STAGING_FAIL: normal reservations exist on conference events; reconcile before acceptance';
  end if;

  foreach v_name in array v_required loop
    v_proc:=to_regprocedure('public.'||v_name);
    if v_proc is null then
      raise exception 'R9_STAGING_FAIL: required cross-service RPC/function missing: %',v_name;
    end if;
    if not has_function_privilege('authenticated',v_proc,'EXECUTE') then
      raise exception 'R9_STAGING_FAIL: authenticated EXECUTE missing: %',v_name;
    end if;
    if has_function_privilege('anon',v_proc,'EXECUTE') then
      raise exception 'R9_STAGING_FAIL: anon EXECUTE unexpectedly granted: %',v_name;
    end if;
    if not exists(select 1 from pg_proc p where p.oid=v_proc and p.prosecdef=true
      and replace(coalesce(array_to_string(p.proconfig,','),''),' ','')
        ilike '%search_path=pg_catalog,public%') then
      raise exception 'R9_STAGING_FAIL: SECURITY DEFINER/search_path check failed: %',v_name;
    end if;
  end loop;

  if has_function_privilege('authenticated',
    to_regprocedure('public.register_conference_v14_legacy_r9(text,uuid)'),'EXECUTE') then
    raise exception 'R9_STAGING_FAIL: legacy unguarded conference registration RPC is still executable';
  end if;

  raise notice 'R9_STAGING_SCHEMA_OK: conference capacity/check-in/management, role operations, discovery and social-link privacy verified';
end $$;
