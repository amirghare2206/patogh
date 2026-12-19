-- PATOQ V20 private direct-messaging Staging smoke checks.
-- Run only after V19 and V20 on the Staging database.
do $$
declare v_oid regprocedure;
begin
  if to_regclass('public.direct_conversations') is null then raise exception 'V20_STAGING_FAIL: direct_conversations missing'; end if;
  if not (select relrowsecurity from pg_class where oid='public.direct_conversations'::regclass) then
    raise exception 'V20_STAGING_FAIL: direct_conversations RLS disabled';
  end if;
  if has_table_privilege('anon','public.direct_conversations','SELECT')
     or has_table_privilege('authenticated','public.direct_conversations','SELECT')
     or has_table_privilege('authenticated','public.direct_conversations','INSERT')
     or has_table_privilege('authenticated','public.direct_conversations','UPDATE')
     or has_table_privilege('authenticated','public.direct_conversations','DELETE') then
    raise exception 'V20_STAGING_FAIL: direct_conversations must remain RPC-only';
  end if;
  v_oid:=to_regprocedure('public.open_direct_conversation_v20(uuid)');
  if v_oid is null or not has_function_privilege('authenticated',v_oid,'EXECUTE')
     or has_function_privilege('anon',v_oid,'EXECUTE') then
    raise exception 'V20_STAGING_FAIL: open_direct_conversation RPC grant mismatch';
  end if;
  if not exists(select 1 from pg_proc p where p.oid=v_oid and p.prosecdef=true
    and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%') then
    raise exception 'V20_STAGING_FAIL: SECURITY DEFINER/search_path mismatch';
  end if;
  if to_regprocedure('public.can_access_chat_room_v12(text,uuid)') is null then
    raise exception 'V20_STAGING_FAIL: shared chat authorization RPC missing';
  end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='user_blocks') then
    raise exception 'V20_STAGING_FAIL: user_blocks Realtime publication missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_notify_direct_message_v20' and tgenabled<>'D') then
    raise exception 'V20_STAGING_FAIL: direct message notification trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='trg_sync_pulse_social_v20_direct_conversations' and tgenabled<>'D') then
    raise exception 'V20_STAGING_FAIL: direct conversation social pulse trigger missing';
  end if;

  if not (select relrowsecurity from pg_class where oid='public.user_blocks'::regclass) then
    raise exception 'V20_STAGING_FAIL: user_blocks RLS disabled';
  end if;
  if has_table_privilege('authenticated','public.user_blocks','INSERT')
     or has_table_privilege('authenticated','public.user_blocks','UPDATE')
     or has_table_privilege('authenticated','public.user_blocks','DELETE') then
    raise exception 'V20_STAGING_FAIL: user_blocks direct writes must remain revoked';
  end if;
  foreach v_oid in array array[
    to_regprocedure('public.block_user_v20(uuid)'),
    to_regprocedure('public.unblock_user_v20(uuid)'),
    to_regprocedure('public.list_my_blocked_users_v20()')
  ] loop
    if v_oid is null or not has_function_privilege('authenticated',v_oid,'EXECUTE')
       or has_function_privilege('anon',v_oid,'EXECUTE') then
      raise exception 'V20_STAGING_FAIL: block management RPC grant mismatch';
    end if;
  end loop;
  raise notice 'V20_STAGING_SCHEMA_OK: RPC-only direct conversation, grants, shared room authorization and social pulse verified';
end $$;
