-- Run only on PATOQ Staging after migration 20261215240000.
do $$
declare
  v_table text;
  v_fn text;
  v_required_tables text[] := array[
    'pricing_offers_v15','pricing_discount_rules_v15','pricing_market_samples_v15',
    'pricing_assessments_v15','coordinator_compensations_v15'
  ];
  v_required_functions text[] := array[
    'upsert_pricing_offer_v15(jsonb)',
    'upsert_pricing_discount_v15(uuid,jsonb)',
    'add_pricing_market_sample_v15(jsonb)',
    'verify_pricing_market_sample_v15(uuid,boolean,text)',
    'pricing_market_snapshot_v15(uuid)',
    'review_pricing_offer_v15(uuid,text,text,text)',
    'get_admin_pricing_dashboard_v15()',
    'list_my_pricing_offers_v15()',
    'list_public_event_pricing_v15(text)',
    'quote_public_event_pricing_v15(text,integer,text)',
    'list_event_compensation_candidates_v15(text)',
    'propose_coordinator_compensation_v15(text,uuid,jsonb)',
    'respond_coordinator_compensation_v15(uuid,boolean,text)',
    'list_my_coordinator_compensations_v15()',
    'add_conference_ticket_tier_priced_v15(text,text,bigint,integer,jsonb)',
    'register_conference_v14(text,uuid)',
    'list_public_conference_ticket_pricing_v15(text)',
    'list_public_membership_club_pricing_v15(uuid)',
    'sync_club_membership_pricing_offer_v15()',
    'delete_club_membership_pricing_offer_v15()',
    'delete_venue_service_pricing_offer_v15()',
    'delete_event_pricing_offers_v15()',
    'list_public_event_venue_menu_pricing_v15(text)',
    'list_venue_service_pricing_for_organizer_v15(uuid)',
    'guard_priced_event_reservation_v15()',
    'sync_venue_menu_pricing_offer_v15()',
    'delete_venue_menu_pricing_offer_v15()',
    'cancel_coordinator_compensation_on_event_close_v15()'
  ];
begin
  foreach v_table in array v_required_tables loop
    if to_regclass('public.'||v_table) is null then raise exception 'PRICING_GOVERNANCE_FAIL: missing table %',v_table; end if;
    if not (select c.relrowsecurity from pg_class c where c.oid=to_regclass('public.'||v_table)) then
      raise exception 'PRICING_GOVERNANCE_FAIL: RLS disabled on %',v_table;
    end if;
    if has_table_privilege('anon',to_regclass('public.'||v_table),'SELECT')
       or has_table_privilege('authenticated',to_regclass('public.'||v_table),'SELECT')
       or has_table_privilege('authenticated',to_regclass('public.'||v_table),'INSERT')
       or has_table_privilege('authenticated',to_regclass('public.'||v_table),'UPDATE')
       or has_table_privilege('authenticated',to_regclass('public.'||v_table),'DELETE') then
      raise exception 'PRICING_GOVERNANCE_FAIL: direct table privileges are not revoked for %',v_table;
    end if;
  end loop;

  foreach v_fn in array v_required_functions loop
    if to_regprocedure('public.'||v_fn) is null then raise exception 'PRICING_GOVERNANCE_FAIL: missing function %',v_fn; end if;
    if not exists(select 1 from pg_proc p where p.oid=to_regprocedure('public.'||v_fn)
      and p.prosecdef=true
      and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%') then
      raise exception 'PRICING_GOVERNANCE_FAIL: SECURITY DEFINER/search_path check failed for %',v_fn;
    end if;
  end loop;

  if not exists(select 1 from pg_constraint where conname='module_sync_pulses_v14_module_key_check' and pg_get_constraintdef(oid) ilike '%pricing%') then
    raise exception 'PRICING_GOVERNANCE_FAIL: pricing realtime module key is not allowed';
  end if;
  if to_regclass('public.pricing_market_source_dedupe_v15_idx') is null then
    raise exception 'PRICING_GOVERNANCE_FAIL: duplicate market source protection index missing';
  end if;
  if to_regclass('public.pricing_one_public_event_offer_v15_idx') is null then
    raise exception 'PRICING_GOVERNANCE_FAIL: one public event price offer index missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_guard_priced_event_reservation_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: priced-event reservation guard trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_sync_venue_menu_pricing_offer_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: venue menu price sync trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_delete_venue_menu_pricing_offer_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: venue menu price delete trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_sync_club_membership_pricing_offer_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: membership club price sync trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_delete_club_membership_pricing_offer_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: membership club price delete trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_delete_venue_service_pricing_offer_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: venue service price delete trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_delete_event_pricing_offers_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: event price cleanup trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_cancel_coordinator_compensation_on_event_close_v15' and tgenabled<>'D') then
    raise exception 'PRICING_GOVERNANCE_FAIL: coordinator compensation close trigger missing';
  end if;
  if not has_function_privilege('authenticated',to_regprocedure('public.list_public_membership_club_pricing_v15(uuid)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: membership club pricing RPC grant missing';
  end if;
  if has_function_privilege('anon',to_regprocedure('public.list_public_membership_club_pricing_v15(uuid)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: membership club pricing RPC must be authenticated';
  end if;
  if not has_function_privilege('authenticated',to_regprocedure('public.list_venue_service_pricing_for_organizer_v15(uuid)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: organizer venue rate-card RPC grant missing';
  end if;
  if has_function_privilege('anon',to_regprocedure('public.list_venue_service_pricing_for_organizer_v15(uuid)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: venue business rate-card RPC must not be public';
  end if;
  if not has_function_privilege('anon',to_regprocedure('public.list_public_event_pricing_v15(text)'),'EXECUTE')
     or not has_function_privilege('anon',to_regprocedure('public.quote_public_event_pricing_v15(text,integer,text)'),'EXECUTE')
     or not has_function_privilege('anon',to_regprocedure('public.list_public_conference_ticket_pricing_v15(text)'),'EXECUTE')
     or not has_function_privilege('anon',to_regprocedure('public.list_public_event_venue_menu_pricing_v15(text)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: public read-only pricing RPC grants missing';
  end if;
  if has_function_privilege('anon',to_regprocedure('public.register_conference_v14(text,uuid)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: conference registration RPC must not be public';
  end if;
  if has_function_privilege('anon',to_regprocedure('public.add_pricing_market_sample_v15(jsonb)'),'EXECUTE')
     or has_function_privilege('anon',to_regprocedure('public.verify_pricing_market_sample_v15(uuid,boolean,text)'),'EXECUTE')
     or has_function_privilege('anon',to_regprocedure('public.review_pricing_offer_v15(uuid,text,text,text)'),'EXECUTE') then
    raise exception 'PRICING_GOVERNANCE_FAIL: admin-only pricing RPC leaked to anon';
  end if;
  raise notice 'PRICING_GOVERNANCE_STAGING_SCHEMA_OK';
end $$;
