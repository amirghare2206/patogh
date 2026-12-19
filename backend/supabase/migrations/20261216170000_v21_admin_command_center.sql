-- PATOQ V21: unified admin command center read models and auditable review events.
-- Additive only. Apply on Staging after V20; never replay an applied migration.
begin;

create index if not exists audit_logs_created_at_v21_idx on public.audit_logs(created_at desc);
create index if not exists audit_logs_entity_v21_idx on public.audit_logs(entity_type,created_at desc);
create index if not exists role_requests_admin_queue_v21_idx on public.role_requests(status,created_at desc);
create index if not exists moderation_reports_admin_queue_v21_idx on public.moderation_reports(status,created_at desc);
create index if not exists payment_intents_admin_queue_v21_idx on public.payment_intents_v14(status,created_at desc);
create index if not exists push_delivery_admin_queue_v21_idx on public.push_delivery_queue(status,next_attempt_at,created_at desc);

create or replace function public.get_admin_command_center_v21()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v_uid uuid:=auth.uid(); v_flags jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('feature_key',f.feature_key,'enabled',f.enabled,'updated_at',f.updated_at) order by f.feature_key),'[]'::jsonb)
    into v_flags from public.patogh_feature_flags_v14 f;
  return jsonb_build_object(
    'generated_at',now(),
    'users',jsonb_build_object(
      'total',(select count(*)::bigint from public.profiles),
      'active_participant_roles',(select count(*)::bigint from public.user_roles where role='participant' and status='active'),
      'active_organizer_roles',(select count(*)::bigint from public.user_roles where role='organizer' and status='active'),
      'active_venue_roles',(select count(*)::bigint from public.user_roles where role='venue' and status='active'),
      'active_coordinator_roles',(select count(*)::bigint from public.user_roles where role='coordinator' and status='active'),
      'suspended_roles',(select count(*)::bigint from public.user_roles where status='suspended')
    ),
    'approvals',jsonb_build_object(
      'role_requests',(select count(*)::bigint from public.role_requests where status in ('pending','needs_changes')),
      'event_reviews',(select count(*)::bigint from public.patogh_events where lifecycle_status='submitted'),
      'venue_booking_requests',(select count(*)::bigint from public.venue_booking_requests_v15 where status='pending'),
      'role_review_flags',(select count(*)::bigint from public.role_review_flags_v16 where status='open'),
      'role_review_appeals',(select count(*)::bigint from public.role_review_appeals_v17 where status='open')
    ),
    'events',jsonb_build_object(
      'published',(select count(*)::bigint from public.patogh_events where published=true and lifecycle_status in ('published','booking_open','full','in_progress')),
      'in_review',(select count(*)::bigint from public.patogh_events where lifecycle_status='submitted'),
      'active_reservations',(select count(*)::bigint from public.reservations where status in ('reserved','confirmed')),
      'waitlist',(select count(*)::bigint from public.reservations where status='waitlist'),
      'conference_registrations',(select count(*)::bigint from public.conference_registrations where registration_status='active'),
      'active_conferences',(select count(*)::bigint from public.patogh_events where event_mode='conference' and lifecycle_status in ('published','booking_open','full','in_progress'))
    ),
    'community',jsonb_build_object(
      'open_reports',(select count(*)::bigint from public.moderation_reports where status in ('open','reviewing')),
      'posts',(select count(*)::bigint from public.timeline_posts where deleted_at is null),
      'stories',(select count(*)::bigint from public.stories where deleted_at is null and expires_at>now()),
      'communities',(select count(*)::bigint from public.communities),
      'memberships',(select count(*)::bigint from public.community_members)
    ),
    'finance',jsonb_build_object(
      'pending_intents',(select count(*)::bigint from public.payment_intents_v14 where status='pending'),
      'paid_intents_today',(select count(*)::bigint from public.payment_intents_v14 where status='paid' and verified_at>=date_trunc('day',now())),
      'failed_intents_24h',(select count(*)::bigint from public.payment_intents_v14 where status='failed' and updated_at>=now()-interval '24 hours'),
      'ledger_entries',(select count(*)::bigint from public.payment_ledger_v14)
    ),
    'infrastructure',jsonb_build_object(
      'push_pending',(select count(*)::bigint from public.push_delivery_queue where status='pending'),
      'push_processing',(select count(*)::bigint from public.push_delivery_queue where status='processing'),
      'push_failed',(select count(*)::bigint from public.push_delivery_queue where status='failed'),
      'push_sent_24h',(select count(*)::bigint from public.push_delivery_queue where status='sent' and sent_at>=now()-interval '24 hours'),
      'audit_events_24h',(select count(*)::bigint from public.audit_logs where created_at>=now()-interval '24 hours')
    ),
    'ecosystem',jsonb_build_object(
      'active_clubs',(select count(*)::bigint from public.membership_clubs where active=true),
      'pending_memberships',(select count(*)::bigint from public.club_memberships where status='pending'),
      'active_memberships',(select count(*)::bigint from public.club_memberships where status='active'),
      'pending_memorial_reviews',(select count(*)::bigint from public.memorials_v14 where status='pending'),
      'enabled_calendar_sources',(select count(*)::bigint from public.calendar_sources where enabled=true),
      'failed_calendar_reminders',(select count(*)::bigint from public.occasion_reminders where status='failed'),
      'assistant_requests_today',(select coalesce(sum(request_count),0)::bigint from public.patogh_assistant_usage_v14 where usage_date=current_date),
      'open_game_rooms',(select count(*)::bigint from public.game_rooms where status='open'),
      'active_surprises',(select count(*)::bigint from public.surprise_plans where status in ('planning','inviting','ready')),
      'pending_golrizon_campaigns',(select count(*)::bigint from public.golrizon_campaigns where status='pending_approval'),
      'requested_golrizon_settlements',(select count(*)::bigint from public.golrizon_settlements_v14 where status='requested'),
      'pending_golrizon_contributions',(select count(*)::bigint from public.golrizon_contributions where payment_status='pending'),
      'verified_organizations',(select count(*)::bigint from public.organizations where verified=true),
      'open_corporate_requests',(select count(*)::bigint from public.corporate_requests where status in ('open','collecting')),
      'issued_organization_invoices',(select count(*)::bigint from public.organization_invoices where status='issued'),
      'active_sponsorships',(select count(*)::bigint from public.event_sponsorships where active=true),
      'pending_sponsored_invitations',(select count(*)::bigint from public.sponsored_invitations where status='sent')
    ),
    'feature_flags',v_flags
  );
end; $$;
revoke all on function public.get_admin_command_center_v21() from public,anon;
grant execute on function public.get_admin_command_center_v21() to authenticated;

create or replace function public.list_admin_work_queue_v21(p_limit integer default 40)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  with queue_rows as (
    select 'role_request'::text kind,rr.id::text item_id,coalesce(p.name,'کاربر') title,
      'درخواست نقش: '||rr.requested_role subtitle,rr.status,rr.created_at
    from public.role_requests rr left join public.profiles p on p.id=rr.user_id
    where rr.status in ('pending','needs_changes')
    union all
    select 'event_review',e.id,e.title,'بررسی رویداد · '||coalesce(e.area,''),e.lifecycle_status,e.created_at
    from public.patogh_events e where e.lifecycle_status='submitted'
    union all
    select 'venue_booking',vbr.id::text,coalesce(e.title,'درخواست رزرو مکان'),
      'درخواست میزبان · '||coalesce(v.name,'مکان'),vbr.status,vbr.created_at
    from public.venue_booking_requests_v15 vbr
      left join public.patogh_events e on e.id=vbr.event_id
      left join public.venues v on v.id=vbr.venue_id
    where vbr.status='pending'
    union all
    select 'moderation_report',mr.id::text,'گزارش تخلف · '||mr.target_type,
      coalesce(mr.reason,'بدون عنوان'),mr.status,mr.created_at
    from public.moderation_reports mr where mr.status in ('open','reviewing')
    union all
    select 'role_review_flag',f.id::text,coalesce(tp.name,'بازخورد حرفه‌ای'),
      'گزارش بازخورد: '||left(f.reason,160),f.status,f.created_at
    from public.role_review_flags_v16 f
      join public.role_reviews_v16 rr on rr.id=f.review_id
      left join public.profiles tp on tp.id=rr.target_user_id
    where f.status='open'
    union all
    select 'role_review_appeal',a.id::text,'اعتراض به بازخورد حرفه‌ای',left(a.reason,180),a.status,a.created_at
    from public.role_review_appeals_v17 a where a.status='open'
    union all
    select 'memorial_review',m.id::text,m.person_name,'یادمان در انتظار تأیید',m.status,m.created_at
    from public.memorials_v14 m where m.status='pending'
    union all
    select 'golrizon_campaign',g.id::text,g.title,'گل‌ریزون در انتظار تأیید',g.status,g.created_at
    from public.golrizon_campaigns g where g.status='pending_approval'
    union all
    select 'golrizon_settlement',s.id::text,coalesce(g.title,'درخواست تسویه گل‌ریزون'),
      'درخواست تسویه برای بررسی',s.status,s.created_at
    from public.golrizon_settlements_v14 s
      left join public.golrizon_campaigns g on g.id=s.campaign_id
    where s.status='requested'
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind',q.kind,'item_id',q.item_id,'title',q.title,
    'subtitle',q.subtitle,'status',q.status,'created_at',q.created_at) order by q.created_at asc),'[]'::jsonb)
  into v_rows
  from (select * from queue_rows order by created_at asc limit greatest(1,least(coalesce(p_limit,40),100))) q;
  return v_rows;
end; $$;
revoke all on function public.list_admin_work_queue_v21(integer) from public,anon;
grant execute on function public.list_admin_work_queue_v21(integer) to authenticated;

create or replace function public.list_admin_audit_trail_v21(p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  with audit_rows as (
    select a.created_at,a.actor_id,a.action,a.entity_type,a.entity_id,a.payload from public.audit_logs a
    union all
    select e.created_at,e.actor_id,e.action,'event_operation'::text,e.event_id,
      coalesce(e.payload,'{}'::jsonb)||jsonb_build_object('from_status',e.from_status,'to_status',e.to_status)
    from public.event_operations_audit_v14 e
    union all
    select h.created_at,h.actor_user_id,'role_review_'||h.decision,'role_review'::text,h.review_id::text,
      jsonb_build_object('note',h.note,'previous_visibility',h.previous_visibility,'new_visibility',h.new_visibility)
    from public.role_review_moderation_history_v17 h
  )
  select coalesce(jsonb_agg(jsonb_build_object('created_at',q.created_at,'actor_id',q.actor_id,
    'actor_name',coalesce(p.name,'مدیر/کاربر سیستمی'),'action',q.action,'entity_type',q.entity_type,
    'entity_id',q.entity_id,'payload',q.payload) order by q.created_at desc),'[]'::jsonb)
  into v_rows
  from (select * from audit_rows order by created_at desc limit greatest(1,least(coalesce(p_limit,50),200))) q
  left join public.profiles p on p.id=q.actor_id;
  return v_rows;
end; $$;
revoke all on function public.list_admin_audit_trail_v21(integer) from public,anon;
grant execute on function public.list_admin_audit_trail_v21(integer) to authenticated;

-- Audit coverage for role-application and moderation decisions made by the
-- existing server-side admin RPCs. The trigger trusts only server-written reviewer ids.
create or replace function public.audit_admin_role_request_change_v21()
returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if new.status is distinct from old.status and new.reviewed_by is not null then
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(new.reviewed_by,'review_professional_role_application','role_request',new.id::text,
      jsonb_build_object('user_id',new.user_id,'role',new.requested_role,'from_status',old.status,
        'to_status',new.status,'reviewer_note',coalesce(new.reviewer_note,'')));
  end if;
  return new;
end; $$;
drop trigger if exists trg_audit_admin_role_request_change_v21 on public.role_requests;
create trigger trg_audit_admin_role_request_change_v21 after update of status on public.role_requests
for each row execute function public.audit_admin_role_request_change_v21();
revoke all on function public.audit_admin_role_request_change_v21() from public,anon,authenticated;


commit;
