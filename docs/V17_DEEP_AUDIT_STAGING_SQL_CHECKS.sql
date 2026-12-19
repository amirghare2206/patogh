-- V17 Staging-only schema and permission acceptance checks.
-- Run only after applying all V16 migrations and the V17 migration on Staging.
do $$
declare
  v_def text;
  v_trigger text;
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles' and column_name='province'
  ) then raise exception 'V17_FAIL: profiles.province missing'; end if;

  select pg_get_functiondef('public.is_admin()'::regprocedure) into v_def;
  if v_def not ilike '%user_roles%' or v_def ilike '%profiles%' then
    raise exception 'V17_FAIL: is_admin still trusts profiles.role';
  end if;
  if exists(select 1 from pg_policies where schemaname='public'
    and tablename='profiles' and policyname='profiles_self_write') then
    raise exception 'V17_FAIL: profiles_self_write remains';
  end if;
  if has_table_privilege('authenticated','public.profiles','INSERT')
     or has_table_privilege('authenticated','public.profiles','UPDATE')
     or has_table_privilege('authenticated','public.profiles','DELETE') then
    raise exception 'V17_FAIL: direct profile DML remains';
  end if;
  if not has_function_privilege('authenticated','public.save_my_profile_v17(jsonb,boolean)','EXECUTE')
     or has_function_privilege('anon','public.save_my_profile_v17(jsonb,boolean)','EXECUTE') then
    raise exception 'V17_FAIL: profile RPC grants incorrect';
  end if;

  select pg_get_constraintdef(oid) into v_def
  from pg_constraint
  where conrelid='public.event_policies_v14'::regclass
    and conname='event_policies_v14_min_age_v17_check';
  if v_def is null or v_def not ilike '%min_age%0%120%' then
    raise exception 'V17_FAIL: child age bands remain blocked';
  end if;

  if not exists(select 1 from information_schema.tables
    where table_schema='public' and table_name='reservation_dependents_v17') then
    raise exception 'V17_FAIL: reservation_dependents_v17 missing';
  end if;
  if not exists(select 1 from pg_class where oid='public.reservation_dependents_v17'::regclass and relrowsecurity)
     or not exists(select 1 from pg_class where oid='public.dependents'::regclass and relrowsecurity)
     or not exists(select 1 from pg_class where oid='public.dependent_pickup_people'::regclass and relrowsecurity) then
    raise exception 'V17_FAIL: dependent RLS is not enabled';
  end if;
  if not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='reservations' and column_name='seat_count') then
    raise exception 'V17_FAIL: reservations.seat_count missing';
  end if;
  if has_table_privilege('authenticated','public.dependents','INSERT')
     or has_table_privilege('authenticated','public.dependents','UPDATE')
     or has_table_privilege('authenticated','public.dependents','DELETE')
     or has_table_privilege('authenticated','public.dependent_pickup_people','INSERT')
     or has_table_privilege('authenticated','public.dependent_pickup_people','UPDATE')
     or has_table_privilege('authenticated','public.dependent_pickup_people','DELETE')
     or has_table_privilege('authenticated','public.reservation_dependents_v17','SELECT') then
    raise exception 'V17_FAIL: direct dependent data access remains';
  end if;
  if not exists(select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='dependents')
     or not exists(select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='dependent_pickup_people') then
    raise exception 'V17_FAIL: dependent realtime publication missing';
  end if;
  if not has_function_privilege('authenticated','public.list_my_dependents_v17()','EXECUTE')
     or not has_function_privilege('authenticated','public.save_my_dependent_v17(text,integer,text,uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.reserve_event_with_dependents_v17(text,boolean,uuid[],boolean)','EXECUTE') then
    raise exception 'V17_FAIL: dependent RPC grants incorrect';
  end if;
  select pg_get_triggerdef(t.oid) into v_trigger
  from pg_trigger t where t.tgname='trg_sync_event_reservation_capacity_v14'
    and t.tgrelid='public.reservations'::regclass and not t.tgisinternal;
  if v_trigger is null or v_trigger not ilike '%seat_count%' then
    raise exception 'V17_FAIL: reservation capacity trigger ignores seat_count';
  end if;

  select pg_get_functiondef('public.create_professional_event_v14(jsonb,jsonb,text,text)'::regprocedure) into v_def;
  if v_def not ilike '%کودک با والد%' or v_def not ilike '%v_min_age<0%' then
    raise exception 'V17_FAIL: event creation still blocks dependent-safe age policies';
  end if;

  select pg_get_functiondef('public.reserve_event_with_dependents_v17(text,boolean,uuid[],boolean)'::regprocedure) into v_def;
  if v_def not ilike '%pricing_offers_v15%' or v_def not ilike '%PAYMENT_REQUIRED%' then
    raise exception 'V17_FAIL: paid pricing offer can bypass reservation guard';
  end if;

  select pg_get_functiondef('public.list_public_event_pricing_v15(text)'::regprocedure) into v_def;
  if v_def not ilike '%access_type%' or v_def not ilike '%visibility%'
     or v_def not ilike '%private_family%' then
    raise exception 'V17_FAIL: public event pricing privacy filter missing';
  end if;
  select pg_get_functiondef('public.list_public_event_venue_menu_pricing_v15(text)'::regprocedure) into v_def;
  if v_def not ilike '%access_type%' or v_def not ilike '%visibility%'
     or v_def not ilike '%private_family%' then
    raise exception 'V17_FAIL: public menu pricing privacy filter missing';
  end if;
  select pg_get_functiondef('public.list_public_conference_ticket_pricing_v15(text)'::regprocedure) into v_def;
  if v_def not ilike '%access_type%' or v_def not ilike '%visibility%' then
    raise exception 'V17_FAIL: public conference pricing privacy filter missing';
  end if;

  select pg_get_functiondef('public.create_event_preorder_v14(text,uuid,jsonb,uuid,text)'::regprocedure) into v_def;
  if v_def not ilike '%lifecycle_status%' or v_def not ilike '%booking_open%'
     or v_def not ilike '%EVENT_NOT_OPEN_FOR_PREORDER%' then
    raise exception 'V17_FAIL: preorder lifecycle guard missing';
  end if;
  select pg_get_functiondef('public.register_conference_v14(text,uuid)'::regprocedure) into v_def;
  if v_def not ilike '%registration_open%' or v_def not ilike '%CONFERENCE_REGISTRATION_CLOSED%'
     or v_def not ilike '%booking_open%' then
    raise exception 'V17_FAIL: conference registration guard missing';
  end if;

  if not exists(select 1 from information_schema.tables
    where table_schema='public' and table_name='role_review_moderation_history_v17')
     or not exists(select 1 from information_schema.tables
    where table_schema='public' and table_name='role_review_appeals_v17') then
    raise exception 'V17_FAIL: review moderation or appeal tables missing';
  end if;
  if not has_function_privilege('authenticated','public.get_admin_role_review_queue_v17(text,integer)','EXECUTE')
     or not has_function_privilege('authenticated','public.moderate_role_review_v17(uuid,text,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.submit_role_review_appeal_v17(uuid,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.resolve_role_review_appeal_v17(uuid,text,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.get_role_review_moderation_history_v17(uuid)','EXECUTE') then
    raise exception 'V17_FAIL: review moderation grants incorrect';
  end if;
  if has_table_privilege('authenticated','public.role_review_moderation_history_v17','SELECT')
     or has_table_privilege('authenticated','public.role_review_appeals_v17','SELECT') then
    raise exception 'V17_FAIL: private moderation tables are directly readable';
  end if;

  if has_table_privilege('authenticated','public.coordinator_profiles','INSERT')
     or has_table_privilege('authenticated','public.coordinator_profiles','UPDATE')
     or has_table_privilege('authenticated','public.coordinator_profiles','DELETE')
     or has_table_privilege('authenticated','public.organizer_profiles','INSERT')
     or has_table_privilege('authenticated','public.organizer_profiles','UPDATE')
     or has_table_privilege('authenticated','public.organizer_profiles','DELETE')
     or has_table_privilege('authenticated','public.venue_profiles','INSERT')
     or has_table_privilege('authenticated','public.venue_profiles','UPDATE')
     or has_table_privilege('authenticated','public.venue_profiles','DELETE') then
    raise exception 'V17_FAIL: direct professional profile DML remains';
  end if;
  if not has_function_privilege('authenticated','public.update_my_professional_profile_v17(text,jsonb)','EXECUTE') then
    raise exception 'V17_FAIL: professional profile RPC unavailable';
  end if;

  select pg_get_functiondef('public.get_my_role_operations_v14(text)'::regprocedure) into v_def;
  if v_def not ilike '%reservation_dependents_v17%' or v_def not ilike '%pickup_contacts%'
     or v_def not ilike '%dependent_pickup_people%' then
    raise exception 'V17_FAIL: event operations roster omits dependent/pickup data';
  end if;

  select pg_get_functiondef('public.can_access_chat_room_v12(text,uuid)'::regprocedure) into v_def;
  if v_def not ilike '%user_roles%' or v_def not ilike '%manager%'
     or v_def not ilike '%coordinator%' then
    raise exception 'V17_FAIL: event chat role/assignment guard missing';
  end if;

  raise notice 'V17_SCHEMA_OK: profile authority/persistence, dependent reservations, pricing privacy, lifecycle guards, professional profiles and review moderation verified';
end $$;
