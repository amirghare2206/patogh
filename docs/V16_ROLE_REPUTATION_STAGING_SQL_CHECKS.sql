-- PATOQ V14/V16 role reputation Staging smoke check.
-- Run only after applying 20261215250000 on the Staging database.
do $$
declare
  v_table regclass;
  v_sig text;
  v_proc regprocedure;
  v_required text[] := array[
    'submit_role_review_v16(text,uuid,text,jsonb,text,text,text)',
    'list_my_reviewable_targets_v16()',
    'get_my_role_reputation_v16(text)',
    'get_public_role_reputation_v16(uuid,text)',
    'get_event_role_reputation_v16(text)',
    'flag_role_review_v16(uuid,text)',
    'set_my_reputation_visibility_v16(boolean)'
  ];
  v_internal text[] := array[
    'get_role_reputation_v16(uuid,text,boolean)',
    'role_review_dimension_keys_v16(text)'
  ];
begin
  v_table:=to_regclass('public.role_reviews_v16');
  if v_table is null then raise exception 'V16_FAIL: role_reviews_v16 missing'; end if;
  if not (select relrowsecurity from pg_class where oid=v_table) then
    raise exception 'V16_FAIL: role_reviews_v16 RLS disabled';
  end if;
  if has_table_privilege('anon',v_table,'SELECT')
     or has_table_privilege('authenticated',v_table,'SELECT')
     or has_table_privilege('authenticated',v_table,'INSERT')
     or has_table_privilege('authenticated',v_table,'UPDATE')
     or has_table_privilege('authenticated',v_table,'DELETE') then
    raise exception 'V16_FAIL: direct client table privileges must be revoked';
  end if;

  v_table:=to_regclass('public.role_review_flags_v16');
  if v_table is null or not (select relrowsecurity from pg_class where oid=v_table) then
    raise exception 'V16_FAIL: role_review_flags_v16 missing or RLS disabled';
  end if;

  if not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='reputation_public') then
    raise exception 'V16_FAIL: profiles.reputation_public missing';
  end if;

  foreach v_sig in array v_required loop
    v_proc:=to_regprocedure('public.'||v_sig);
    if v_proc is null then raise exception 'V16_FAIL: required RPC missing: %',v_sig; end if;
    if not has_function_privilege('authenticated',v_proc,'EXECUTE') then
      raise exception 'V16_FAIL: authenticated EXECUTE missing: %',v_sig;
    end if;
    if v_sig in ('get_public_role_reputation_v16(uuid,text)','get_event_role_reputation_v16(text)')
       and not has_function_privilege('anon',v_proc,'EXECUTE') then
      raise exception 'V16_FAIL: anon EXECUTE missing: %',v_sig;
    end if;
    if not exists(select 1 from pg_proc p where p.oid=v_proc and p.prosecdef=true
      and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%') then
      raise exception 'V16_FAIL: SECURITY DEFINER/search_path invalid: %',v_sig;
    end if;
  end loop;

  foreach v_sig in array v_internal loop
    v_proc:=to_regprocedure('public.'||v_sig);
    if v_proc is null or has_function_privilege('authenticated',v_proc,'EXECUTE')
       or has_function_privilege('anon',v_proc,'EXECUTE') then
      raise exception 'V16_FAIL: internal helper must not be API callable: %',v_sig;
    end if;
  end loop;

  if not exists(select 1 from pg_trigger where tgname='trg_sync_pulse_role_reviews_v16' and tgenabled<>'D') then
    raise exception 'V16_FAIL: reputation realtime trigger missing or disabled';
  end if;

  if not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='role_reviews_v16'
      and column_name='visible_after') then
    raise exception 'V16_FAIL: blind-review release timestamp missing';
  end if;

  if not exists(select 1 from pg_constraint
    where conrelid='public.role_reviews_v16'::regclass
      and conname='role_reviews_v16_one_per_event') then
    raise exception 'V16_FAIL: one-review-per-event constraint missing';
  end if;

  raise notice 'V16_STAGING_SCHEMA_OK: RLS, RPC grants, helpers, visibility, uniqueness and realtime trigger verified';
end $$;
