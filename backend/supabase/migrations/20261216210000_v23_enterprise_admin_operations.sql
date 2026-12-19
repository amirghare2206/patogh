-- PATOGH V23: Admin operations for organizations, sponsors and corporate requests.
-- Additive, Staging-first. Admin oversight never substitutes for an organization owner's decision.
begin;

create table if not exists public.admin_enterprise_reviews_v23 (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in ('organization','sponsor')),
  entity_id uuid not null,
  status text not null check (status in ('verified','rejected','needs_changes')),
  reviewer_id uuid not null references auth.users(id) on delete restrict,
  reason text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(entity_type,entity_id)
);

create table if not exists public.admin_enterprise_holds_v23 (
  id uuid primary key default gen_random_uuid(),
  corporate_request_id uuid not null references public.corporate_requests(id) on delete cascade,
  status text not null default 'open' check (status in ('open','released')),
  reason text not null,
  created_by uuid not null references auth.users(id) on delete restrict,
  released_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  released_at timestamptz
);

create unique index if not exists admin_enterprise_one_open_hold_v23_idx
  on public.admin_enterprise_holds_v23(corporate_request_id) where status='open';
create index if not exists admin_enterprise_reviews_entity_v23_idx
  on public.admin_enterprise_reviews_v23(entity_type,entity_id,updated_at desc);
create index if not exists admin_enterprise_holds_request_v23_idx
  on public.admin_enterprise_holds_v23(corporate_request_id,status,created_at desc);

alter table public.admin_enterprise_reviews_v23 enable row level security;
alter table public.admin_enterprise_holds_v23 enable row level security;
drop policy if exists admin_enterprise_reviews_v23_deny_client on public.admin_enterprise_reviews_v23;
create policy admin_enterprise_reviews_v23_deny_client
  on public.admin_enterprise_reviews_v23 for all to anon,authenticated
  using (false) with check (false);
drop policy if exists admin_enterprise_holds_v23_deny_client on public.admin_enterprise_holds_v23;
create policy admin_enterprise_holds_v23_deny_client
  on public.admin_enterprise_holds_v23 for all to anon,authenticated
  using (false) with check (false);
revoke all on public.admin_enterprise_reviews_v23,public.admin_enterprise_holds_v23
  from public,anon,authenticated;

create or replace function public.list_admin_enterprise_operations_v23(p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_limit integer:=greatest(1,least(coalesce(p_limit,100),200));
  v_result jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;

  select jsonb_build_object(
    'generated_at',now(),
    'summary',jsonb_build_object(
      'organizations_total',(select count(*)::bigint from public.organizations),
      'organizations_unverified',(select count(*)::bigint from public.organizations where verified=false),
      'corporate_requests_open',(select count(*)::bigint from public.corporate_requests where status in ('open','collecting')),
      'corporate_requests_on_hold',(select count(*)::bigint from public.admin_enterprise_holds_v23 where status='open'),
      'sponsors_total',(select count(*)::bigint from public.sponsors),
      'sponsors_unverified',(select count(*)::bigint from public.sponsors where verified=false),
      'active_sponsorships',(select count(*)::bigint from public.event_sponsorships where active=true),
      'issued_invoices',(select count(*)::bigint from public.organization_invoices where status='issued')
    ),
    'organizations',coalesce((
      select jsonb_agg(x.row_data order by x.created_at desc)
      from (
        select jsonb_build_object(
          'id',o.id,'name',o.name,'organization_type',o.organization_type,
          'registration_no',o.registration_no,'city',o.city,'verified',o.verified,
          'owner_user_id',o.owner_user_id,
          'review_status',coalesce(r.status,case when o.verified then 'verified' else 'pending' end),
          'review_reason',r.reason,
          'member_count',(select count(*)::bigint from public.organization_members m where m.organization_id=o.id and m.active=true),
          'open_request_count',(select count(*)::bigint from public.corporate_requests cr where cr.organization_id=o.id and cr.status in ('open','collecting')),
          'created_at',o.created_at
        ) as row_data,o.created_at
        from public.organizations o
        left join public.admin_enterprise_reviews_v23 r
          on r.entity_type='organization' and r.entity_id=o.id
        order by o.created_at desc limit v_limit
      ) x
    ),'[]'::jsonb),
    'corporate_requests',coalesce((
      select jsonb_agg(x.row_data order by x.created_at desc)
      from (
        select jsonb_build_object(
          'id',cr.id,'organization_id',cr.organization_id,'organization_name',o.name,
          'title',cr.title,'event_type',cr.event_type,'city',cr.city,
          'people_count',cr.people_count,'budget',cr.budget,
          'preferred_date',cr.preferred_date,'catering_required',cr.catering_required,
          'private_space',cr.private_space,'requirements',cr.requirements,
          'status',cr.status,'created_by',cr.created_by,'created_at',cr.created_at,
          'proposal_count',(select count(*)::bigint from public.corporate_proposals cp where cp.request_id=cr.id),
          'accepted_proposal_count',(select count(*)::bigint from public.corporate_proposals cp where cp.request_id=cr.id and cp.status='accepted'),
          'on_hold',exists(select 1 from public.admin_enterprise_holds_v23 h where h.corporate_request_id=cr.id and h.status='open'),
          'hold_reason',(select h.reason from public.admin_enterprise_holds_v23 h where h.corporate_request_id=cr.id and h.status='open' order by h.created_at desc limit 1)
        ) as row_data,cr.created_at
        from public.corporate_requests cr
        join public.organizations o on o.id=cr.organization_id
        order by cr.created_at desc limit v_limit
      ) x
    ),'[]'::jsonb),
    'sponsors',coalesce((
      select jsonb_agg(x.row_data order by x.created_at desc)
      from (
        select jsonb_build_object(
          'id',s.id,'display_name',s.display_name,'sponsor_type',s.sponsor_type,
          'organization_id',s.organization_id,'organization_name',o.name,
          'owner_user_id',s.owner_user_id,'verified',s.verified,
          'review_status',coalesce(r.status,case when s.verified then 'verified' else 'pending' end),
          'review_reason',r.reason,
          'sponsorship_count',(select count(*)::bigint from public.event_sponsorships es where es.sponsor_id=s.id),
          'created_at',s.created_at
        ) as row_data,s.created_at
        from public.sponsors s
        left join public.organizations o on o.id=s.organization_id
        left join public.admin_enterprise_reviews_v23 r
          on r.entity_type='sponsor' and r.entity_id=s.id
        order by s.created_at desc limit v_limit
      ) x
    ),'[]'::jsonb),
    'sponsorships',coalesce((
      select jsonb_agg(x.row_data order by x.created_at desc)
      from (
        select jsonb_build_object(
          'id',es.id,'event_id',es.event_id,'event_title',e.title,
          'sponsor_id',s.id,'sponsor_name',s.display_name,'sponsor_verified',s.verified,
          'purpose',es.purpose,'coverage_type',es.coverage_type,
          'sponsored_amount',es.sponsored_amount,'seat_unit_cost',es.seat_unit_cost,
          'disclosure_text',es.disclosure_text,'active',es.active,
          'invitation_count',(select count(*)::bigint from public.sponsored_invitations si where si.sponsorship_id=es.id),
          'accepted_invitation_count',(select count(*)::bigint from public.sponsored_invitations si where si.sponsorship_id=es.id and si.status='accepted'),
          'created_at',es.created_at
        ) as row_data,es.created_at
        from public.event_sponsorships es
        join public.sponsors s on s.id=es.sponsor_id
        join public.patogh_events e on e.id=es.event_id
        order by es.created_at desc limit v_limit
      ) x
    ),'[]'::jsonb),
    'invoices',coalesce((
      select jsonb_agg(x.row_data order by x.created_at desc)
      from (
        select jsonb_build_object(
          'id',i.id,'organization_id',i.organization_id,'organization_name',o.name,
          'corporate_request_id',i.corporate_request_id,'amount',i.amount,
          'status',i.status,'invoice_data',i.invoice_data,'created_at',i.created_at
        ) as row_data,i.created_at
        from public.organization_invoices i
        join public.organizations o on o.id=i.organization_id
        order by i.created_at desc limit v_limit
      ) x
    ),'[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$$;
revoke all on function public.list_admin_enterprise_operations_v23(integer) from public,anon;
grant execute on function public.list_admin_enterprise_operations_v23(integer) to authenticated;

create or replace function public.review_admin_enterprise_entity_v23(
  p_entity_type text,
  p_entity_id uuid,
  p_decision text,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reason text:=btrim(coalesce(p_reason,''));
  v_verified boolean;
  v_entity_name text;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_entity_type is null or p_entity_type not in ('organization','sponsor') then raise exception 'INVALID_ENTERPRISE_ENTITY_TYPE'; end if;
  if p_decision is null or p_decision not in ('verified','rejected','needs_changes') then raise exception 'INVALID_ENTERPRISE_REVIEW_DECISION'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'ADMIN_REASON_REQUIRED'; end if;
  v_verified := p_decision='verified';

  if p_entity_type='organization' then
    update public.organizations set verified=v_verified,updated_at=now()
      where id=p_entity_id returning name into v_entity_name;
  else
    update public.sponsors set verified=v_verified
      where id=p_entity_id returning display_name into v_entity_name;
  end if;
  if v_entity_name is null then raise exception 'ENTERPRISE_ENTITY_NOT_FOUND'; end if;

  -- A sponsor that loses verification must not keep active public sponsorships.
  if p_entity_type='sponsor' and not v_verified then
    with paused as (
      update public.event_sponsorships
        set active=false,updated_at=now()
        where sponsor_id=p_entity_id and active=true
        returning id
    )
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    select v_uid,'admin_sponsorship_auto_paused_due_to_sponsor_review',
      'event_sponsorship',paused.id::text,
      jsonb_build_object('sponsor_id',p_entity_id,'reason',v_reason)
    from paused;
  elsif p_entity_type='organization' and not v_verified then
    with paused as (
      update public.event_sponsorships es
        set active=false,updated_at=now()
        where es.active=true
          and es.sponsor_id in (
            select s.id from public.sponsors s where s.organization_id=p_entity_id
          )
        returning es.id
    )
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    select v_uid,'admin_sponsorship_auto_paused_due_to_organization_review',
      'event_sponsorship',paused.id::text,
      jsonb_build_object('organization_id',p_entity_id,'reason',v_reason)
    from paused;
  end if;

  insert into public.admin_enterprise_reviews_v23(
    entity_type,entity_id,status,reviewer_id,reason,updated_at
  ) values(p_entity_type,p_entity_id,p_decision,v_uid,v_reason,now())
  on conflict(entity_type,entity_id) do update
    set status=excluded.status,reviewer_id=excluded.reviewer_id,
        reason=excluded.reason,updated_at=now();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'admin_enterprise_entity_reviewed',p_entity_type,p_entity_id::text,
    jsonb_build_object('name',v_entity_name,'decision',p_decision,'verified',v_verified,'reason',v_reason));

  return jsonb_build_object('entity_type',p_entity_type,'entity_id',p_entity_id,
    'decision',p_decision,'verified',v_verified,'reviewed_at',now());
end;
$$;
revoke all on function public.review_admin_enterprise_entity_v23(text,uuid,text,text) from public,anon;
grant execute on function public.review_admin_enterprise_entity_v23(text,uuid,text,text) to authenticated;

create or replace function public.set_admin_sponsorship_active_v23(
  p_sponsorship_id uuid,
  p_active boolean,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reason text:=btrim(coalesce(p_reason,''));
  v_old boolean;
  v_sponsor_verified boolean;
  v_event_published boolean;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_active is null then raise exception 'SPONSORSHIP_STATE_REQUIRED'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'ADMIN_REASON_REQUIRED'; end if;

  select es.active,s.verified,e.published
    into v_old,v_sponsor_verified,v_event_published
  from public.event_sponsorships es
  join public.sponsors s on s.id=es.sponsor_id
  join public.patogh_events e on e.id=es.event_id
  where es.id=p_sponsorship_id
  for update of es;
  if not found then raise exception 'SPONSORSHIP_NOT_FOUND'; end if;
  if p_active and not v_sponsor_verified then raise exception 'VERIFIED_SPONSOR_REQUIRED'; end if;
  if p_active and not v_event_published then raise exception 'PUBLISHED_EVENT_REQUIRED'; end if;

  if v_old is distinct from p_active then
    update public.event_sponsorships set active=p_active,updated_at=now()
      where id=p_sponsorship_id;
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(v_uid,'admin_sponsorship_state_changed','event_sponsorship',p_sponsorship_id::text,
      jsonb_build_object('previous_active',v_old,'active',p_active,'reason',v_reason));
  end if;

  return jsonb_build_object('id',p_sponsorship_id,'previous_active',v_old,
    'active',p_active,'changed',v_old is distinct from p_active);
end;
$$;
revoke all on function public.set_admin_sponsorship_active_v23(uuid,boolean,text) from public,anon;
grant execute on function public.set_admin_sponsorship_active_v23(uuid,boolean,text) to authenticated;

create or replace function public.set_admin_corporate_request_hold_v23(
  p_request_id uuid,
  p_action text,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reason text:=btrim(coalesce(p_reason,''));
  v_hold_id uuid;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_action is null or p_action not in ('hold','release') then raise exception 'INVALID_HOLD_ACTION'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'ADMIN_REASON_REQUIRED'; end if;
  if not exists(select 1 from public.corporate_requests where id=p_request_id) then
    raise exception 'CORPORATE_REQUEST_NOT_FOUND';
  end if;

  if p_action='hold' then
    insert into public.admin_enterprise_holds_v23(
      corporate_request_id,status,reason,created_by
    ) values(p_request_id,'open',v_reason,v_uid)
    on conflict do nothing
    returning id into v_hold_id;

    if v_hold_id is null then
      select id into v_hold_id from public.admin_enterprise_holds_v23
        where corporate_request_id=p_request_id and status='open' for update;
      update public.admin_enterprise_holds_v23
        set reason=v_reason,created_by=v_uid,created_at=now()
        where id=v_hold_id;
    end if;
  else
    update public.admin_enterprise_holds_v23
      set status='released',released_by=v_uid,released_at=now(),reason=v_reason
      where corporate_request_id=p_request_id and status='open'
      returning id into v_hold_id;
    if v_hold_id is null then raise exception 'CORPORATE_REQUEST_NOT_ON_HOLD'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'admin_corporate_request_'||p_action,'corporate_request',p_request_id::text,
    jsonb_build_object('hold_id',v_hold_id,'reason',v_reason));

  return jsonb_build_object('request_id',p_request_id,'action',p_action,'hold_id',v_hold_id);
end;
$$;
revoke all on function public.set_admin_corporate_request_hold_v23(uuid,text,text) from public,anon;
grant execute on function public.set_admin_corporate_request_hold_v23(uuid,text,text) to authenticated;

create or replace function public.guard_admin_corporate_request_hold_v23()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if tg_op='INSERT' then
    if exists(
      select 1 from public.admin_enterprise_holds_v23 h
      where h.corporate_request_id=new.request_id and h.status='open'
    ) then
      raise exception 'CORPORATE_REQUEST_ADMIN_HOLD';
    end if;
    if not exists(
      select 1 from public.corporate_requests cr
      join public.organizations o on o.id=cr.organization_id
      where cr.id=new.request_id and o.verified=true
    ) then
      raise exception 'ORGANIZATION_VERIFICATION_REQUIRED';
    end if;
  elsif new.status is distinct from old.status then
    if exists(
      select 1 from public.admin_enterprise_holds_v23 h
      where h.corporate_request_id=new.request_id and h.status='open'
    ) then
      raise exception 'CORPORATE_REQUEST_ADMIN_HOLD';
    end if;
    if not exists(
      select 1 from public.corporate_requests cr
      join public.organizations o on o.id=cr.organization_id
      where cr.id=new.request_id and o.verified=true
    ) then
      raise exception 'ORGANIZATION_VERIFICATION_REQUIRED';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists trg_guard_admin_corporate_request_hold_v23 on public.corporate_proposals;
create trigger trg_guard_admin_corporate_request_hold_v23
before insert or update on public.corporate_proposals
for each row execute function public.guard_admin_corporate_request_hold_v23();
revoke all on function public.guard_admin_corporate_request_hold_v23() from public,anon,authenticated;

commit;
