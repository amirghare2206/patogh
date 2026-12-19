-- PATOQ V19 social/comment Staging schema + permission smoke checks.
-- Run only AFTER all prior migrations through V18 and V19 on STAGING.
-- This is not a substitute for two-account / five-role behavioral tests.
do $$
declare
  v_table text;
  v_required text[] := array[
    'can_view_timeline_post_v18(uuid,uuid)',
    'create_timeline_post_v19(text,text,uuid[],text)',
    'create_story_v19(text,text,uuid[],text)',
    'submit_role_review_v19(text,uuid,text,text,jsonb,text,text,text)',
    'list_timeline_comments_v14(uuid)',
    'list_timeline_feed_v14()',
    'list_active_stories_v12()',
    'list_chat_messages_v12(text)',
    'list_my_chat_rooms_v14()',
    'toggle_community_membership_v12(uuid)',
    'list_community_members_v19(uuid)',
    'manage_community_member_v19(uuid,uuid,text)',
    'create_moderation_report_v14(text,text,text,text)',
    'moderate_social_content_v19(text,text,text,text)',
    'list_admin_moderation_reports_v14(text,integer)',
    'list_event_engagement_v14(text)',
    'edit_event_discussion_v19(uuid,text)',
    'delete_event_discussion_v19(uuid)'
  ];
  v_name text;
  v_oid regprocedure;
  v_tables text[] := array[
    'timeline_posts','timeline_comments','timeline_likes','stories','story_media',
    'timeline_post_media','communities','community_members','chat_messages','chat_message_media'
  ];
  v_publication text[] := array[
    'timeline_posts','timeline_post_media','timeline_comments','timeline_likes','stories',
    'story_media','communities','community_members','chat_messages','chat_message_media'
  ];
begin
  foreach v_name in array v_required loop
    v_oid:=to_regprocedure('public.'||v_name);
    if v_oid is null then raise exception 'V19_STAGING_FAIL: missing RPC %',v_name; end if;
    if not has_function_privilege('authenticated',v_oid,'EXECUTE') then
      raise exception 'V19_STAGING_FAIL: authenticated EXECUTE missing for %',v_name;
    end if;
    if has_function_privilege('anon',v_oid,'EXECUTE') then
      raise exception 'V19_STAGING_FAIL: anon EXECUTE unexpectedly granted for %',v_name;
    end if;
    if not exists(select 1 from pg_proc p where p.oid=v_oid and p.prosecdef=true
      and replace(coalesce(array_to_string(p.proconfig,','),''),' ','') ilike '%search_path=pg_catalog,public%') then
      raise exception 'V19_STAGING_FAIL: SECURITY DEFINER/search_path mismatch for %',v_name;
    end if;
  end loop;

  foreach v_table in array v_tables loop
    if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and c.relrowsecurity=true) then
      raise exception 'V19_STAGING_FAIL: RLS missing on %',v_table;
    end if;
  end loop;

  foreach v_table in array array['timeline_posts','timeline_comments','timeline_likes','stories','story_media',
    'timeline_post_media','communities','community_members','chat_messages','chat_message_media'] loop
    if has_table_privilege('anon','public.'||v_table,'SELECT') then
      raise exception 'V19_STAGING_FAIL: anon SELECT unexpectedly granted on %',v_table;
    end if;
  end loop;

  foreach v_table in array array['timeline_posts','timeline_comments','timeline_likes','stories','story_media',
    'timeline_post_media','communities','community_members','chat_messages','chat_message_media'] loop
    if has_table_privilege('authenticated','public.'||v_table,'INSERT')
       or has_table_privilege('authenticated','public.'||v_table,'UPDATE')
       or has_table_privilege('authenticated','public.'||v_table,'DELETE') then
      raise exception 'V19_STAGING_FAIL: direct client write privilege remains on %',v_table;
    end if;
  end loop;

  foreach v_table in array v_publication loop
    if not exists(select 1 from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public' and tablename=v_table) then
      raise exception 'V19_STAGING_FAIL: Realtime publication missing %',v_table;
    end if;
  end loop;

  if exists(select 1 from pg_policies where schemaname='public' and tablename='timeline_comments'
    and policyname='timeline_comments_read') then
    raise exception 'V19_STAGING_FAIL: old permissive timeline_comments_read policy still exists';
  end if;
  if exists(select 1 from pg_policies where schemaname='public' and tablename='timeline_likes'
    and policyname='timeline_like_self') then
    raise exception 'V19_STAGING_FAIL: old timeline_like_self policy still exists';
  end if;
  if exists(select 1 from pg_policies where schemaname='public' and tablename='stories'
    and policyname='stories_read_live') then
    raise exception 'V19_STAGING_FAIL: old stories_read_live policy still exists';
  end if;

  if not exists(select 1 from public.module_sync_pulses_v14 where module_key='social') then
    raise exception 'V19_STAGING_FAIL: social sync pulse missing';
  end if;
  raise notice 'V19_STAGING_SCHEMA_OK: social RPCs, RLS, write revocation, Realtime publication and policy replacement verified';
end $$;
