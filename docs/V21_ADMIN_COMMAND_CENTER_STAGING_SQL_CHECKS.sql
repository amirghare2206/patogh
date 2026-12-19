-- Run on STAGING only, after V21 migration.
do $$
declare
  v_name text;
  v_proc regprocedure;
  v_required text[] := array[
    'get_admin_command_center_v21()',
    'list_admin_work_queue_v21(integer)',
    'list_admin_audit_trail_v21(integer)'
  ];
  v_triggers text[] := array[
    'trg_audit_admin_role_request_change_v21'
  ];
begin
  foreach v_name in array v_required loop
    v_proc := to_regprocedure('public.'||v_name);
    if v_proc is null then raise exception 'V21_STAGING_FAIL: RPC missing: %',v_name; end if;
    if not has_function_privilege('authenticated',v_proc,'EXECUTE') then
      raise exception 'V21_STAGING_FAIL: authenticated EXECUTE missing: %',v_name;
    end if;
    if has_function_privilege('anon',v_proc,'EXECUTE') then
      raise exception 'V21_STAGING_FAIL: anon EXECUTE unexpectedly granted: %',v_name;
    end if;
    if not exists(select 1 from pg_proc p where p.oid=v_proc and p.prosecdef=true
      and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%') then
      raise exception 'V21_STAGING_FAIL: SECURITY DEFINER/search_path check failed: %',v_name;
    end if;
  end loop;
  foreach v_name in array v_triggers loop
    if not exists(select 1 from pg_trigger t where t.tgname=v_name and t.tgenabled<>'D'
      and t.tgrelid='public.role_requests'::regclass) then
      raise exception 'V21_STAGING_FAIL: trigger missing/disabled: %',v_name;
    end if;
  end loop;
  if not exists(select 1 from pg_indexes where schemaname='public' and indexname='audit_logs_created_at_v21_idx') then
    raise exception 'V21_STAGING_FAIL: audit index missing';
  end if;
  raise notice 'V21_STAGING_SCHEMA_OK: 3 admin RPCs, security grants, audit trigger and index verified';
end $$;
