-- PATOGH V24: five-role integration and cross-service integrity hardening.
-- Apply after V23 on Staging only. Additive/replace-only; no Production execution.

begin;



-- Serialize the admin hold against proposal submission and proposal decisions.
create or replace function public.guard_admin_corporate_request_hold_v23()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if tg_op='UPDATE' then
    perform cr.id
    from public.corporate_requests cr
    where cr.id in (new.request_id,old.request_id)
    order by cr.id
    for update;
  else
    perform cr.id
    from public.corporate_requests cr
    where cr.id=new.request_id
    for update;
  end if;

  if not exists(select 1 from public.corporate_requests cr where cr.id=new.request_id) then
    raise exception 'CORPORATE_REQUEST_NOT_FOUND';
  end if;

  if tg_op='INSERT' then
    if exists(select 1 from public.admin_enterprise_holds_v23 h
      where h.corporate_request_id=new.request_id and h.status='open') then
      raise exception 'CORPORATE_REQUEST_ADMIN_HOLD';
    end if;
    if not exists(select 1 from public.corporate_requests cr
      join public.organizations o on o.id=cr.organization_id
      where cr.id=new.request_id and o.verified=true) then
      raise exception 'ORGANIZATION_VERIFICATION_REQUIRED';
    end if;
  elsif new.request_id is distinct from old.request_id
     or new.status is distinct from old.status then
    if exists(select 1 from public.admin_enterprise_holds_v23 h
      where h.corporate_request_id in (old.request_id,new.request_id) and h.status='open') then
      raise exception 'CORPORATE_REQUEST_ADMIN_HOLD';
    end if;
    if not exists(select 1 from public.corporate_requests cr
      join public.organizations o on o.id=cr.organization_id
      where cr.id=new.request_id and o.verified=true) then
      raise exception 'ORGANIZATION_VERIFICATION_REQUIRED';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.guard_admin_corporate_request_hold_v23() from public,anon,authenticated;
drop trigger if exists trg_guard_admin_corporate_request_hold_v23 on public.corporate_proposals;
create trigger trg_guard_admin_corporate_request_hold_v23
before insert or update on public.corporate_proposals
for each row execute function public.guard_admin_corporate_request_hold_v23();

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

  perform 1 from public.corporate_requests
  where id=p_request_id for update;
  if not found then raise exception 'CORPORATE_REQUEST_NOT_FOUND'; end if;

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

create or replace function public.create_corporate_proposal_v14(
  p_request_id uuid,
  p_proposer_type text,
  p_proposer_ref uuid,
  p_total_price bigint,
  p_proposal jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_id uuid;
  v_request public.corporate_requests%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_total_price is null or p_total_price<0 then raise exception 'INVALID_PROPOSAL_PRICE'; end if;
  if p_proposal is not null and jsonb_typeof(p_proposal)<>'object' then
    raise exception 'INVALID_PROPOSAL';
  end if;

  if p_proposer_type='venue' then
    if not exists(select 1 from public.venues v
      where v.id=p_proposer_ref and v.owner_id=v_uid and v.approved=true) then
      raise exception 'APPROVED_OWNED_VENUE_REQUIRED';
    end if;
    if not exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='venue' and ur.status='active') then
      raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
    end if;
  elsif p_proposer_type='organizer' then
    if not exists(select 1 from public.organizers o
      where o.id=p_proposer_ref and o.owner_id=v_uid and o.approved=true) then
      raise exception 'APPROVED_OWNED_ORGANIZER_REQUIRED';
    end if;
    if not exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='organizer' and ur.status='active') then
      raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
    end if;
  else
    raise exception 'INVALID_PROPOSER_TYPE';
  end if;

  select * into v_request from public.corporate_requests
  where id=p_request_id for update;
  if not found then raise exception 'CORPORATE_REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('open','collecting') then
    raise exception 'CORPORATE_REQUEST_NOT_OPEN';
  end if;
  if not exists(select 1 from public.organizations o
    where o.id=v_request.organization_id and o.verified=true) then
    raise exception 'VERIFIED_ORGANIZATION_REQUIRED';
  end if;

  insert into public.corporate_proposals(
    request_id,proposer_type,proposer_ref,proposer_user_id,total_price,
    proposal,status,updated_at
  ) values(
    p_request_id,p_proposer_type,p_proposer_ref,v_uid,p_total_price,
    coalesce(p_proposal,'{}'::jsonb),'submitted',now()
  ) returning id into v_id;

  update public.corporate_requests
  set status='collecting'
  where id=p_request_id and status='open';

  insert into public.notifications(user_id,title,body,data)
  select recipients.user_id,'پیشنهاد جدید برای درخواست سازمانی',
    'برای درخواست «'||v_request.title||'» یک پیشنهاد جدید ثبت شده است.',
    jsonb_build_object('type','corporate_proposal_submitted',
      'request_id',p_request_id,'proposal_id',v_id,'organization_id',v_request.organization_id)
  from (
    select m.user_id from public.organization_members m
    where m.organization_id=v_request.organization_id and m.active=true
      and m.role in ('owner','hr','manager')
    union
    select o.owner_user_id from public.organizations o
    where o.id=v_request.organization_id and o.owner_user_id is not null
  ) recipients
  where recipients.user_id<>v_uid;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'corporate_proposal_submitted','corporate_proposal',v_id::text,
    jsonb_build_object('request_id',p_request_id,'proposer_type',p_proposer_type,
      'proposer_ref',p_proposer_ref,'total_price',p_total_price));

  return v_id;
end;
$$;
revoke all on function public.create_corporate_proposal_v14(uuid,text,uuid,bigint,jsonb) from public,anon;
grant execute on function public.create_corporate_proposal_v14(uuid,text,uuid,bigint,jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- A. Corporate decisions belong to an authorized organization member.
--    Admin retains read/oversight access, but admin status alone is not consent.
-- ---------------------------------------------------------------------------

create or replace function public.list_corporate_requests_v14(p_organization_id uuid default null)
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_provider boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select exists(
    select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active'
  ) into v_provider;

  if p_organization_id is not null and not (
    public.is_admin() or exists(
      select 1 from public.organization_members m
      where m.organization_id=p_organization_id and m.user_id=v_uid and m.active=true
    )
  ) then raise exception 'ORGANIZATION_ACCESS_DENIED'; end if;

  return query
  select jsonb_build_object(
    'id',r.id,'organization_id',r.organization_id,'organization_name',o.name,
    'title',r.title,'event_type',r.event_type,'city',r.city,
    'people_count',r.people_count,
    'budget',case when public.is_admin() or exists(
      select 1 from public.organization_members m
      where m.organization_id=r.organization_id and m.user_id=v_uid and m.active=true
    ) then r.budget else null end,
    'preferred_date',r.preferred_date,'catering_required',r.catering_required,
    'private_space',r.private_space,'requirements',r.requirements,
    'status',r.status,
    'can_decide',exists(
      select 1 from public.organization_members m
      where m.organization_id=r.organization_id and m.user_id=v_uid
        and m.active=true and m.role in ('owner','hr','manager')
    ),
    'proposal_count',(select count(*)::integer from public.corporate_proposals p where p.request_id=r.id),
    'created_at',r.created_at
  )
  from public.corporate_requests r
  join public.organizations o on o.id=r.organization_id
  where
    (p_organization_id is not null and r.organization_id=p_organization_id)
    or (p_organization_id is null and (
      public.is_admin()
      or exists(select 1 from public.organization_members m
        where m.organization_id=r.organization_id and m.user_id=v_uid and m.active=true)
      or (v_provider and r.status in ('open','collecting'))
    ))
  order by r.created_at desc;
end;
$$;
revoke all on function public.list_corporate_requests_v14(uuid) from public,anon;
grant execute on function public.list_corporate_requests_v14(uuid) to authenticated;

create or replace function public.decide_corporate_proposal_v14(
  p_proposal_id uuid,
  p_decision text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_proposal public.corporate_proposals%rowtype;
  v_request public.corporate_requests%rowtype;
  v_org public.organizations%rowtype;
  v_invoice uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_decision is null or p_decision not in ('shortlisted','accepted','rejected') then
    raise exception 'INVALID_PROPOSAL_DECISION';
  end if;

  select * into v_proposal
  from public.corporate_proposals
  where id=p_proposal_id
  for update;
  if not found then raise exception 'PROPOSAL_NOT_FOUND'; end if;

  select * into v_request
  from public.corporate_requests
  where id=v_proposal.request_id
  for update;
  if not found then raise exception 'CORPORATE_REQUEST_NOT_FOUND'; end if;

  -- Being a platform administrator is not a substitute for organizational consent.
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=v_request.organization_id and m.user_id=v_uid
      and m.active=true and m.role in ('owner','hr','manager')
  ) then
    raise exception 'PROPOSAL_DECISION_FORBIDDEN';
  end if;

  select * into v_org from public.organizations where id=v_request.organization_id;
  if not found or v_org.verified is not true then
    raise exception 'VERIFIED_ORGANIZATION_REQUIRED';
  end if;

  if v_request.status not in ('open','collecting') then
    raise exception 'CORPORATE_REQUEST_CLOSED';
  end if;
  if v_proposal.status not in ('submitted','shortlisted') then
    raise exception 'CORPORATE_PROPOSAL_ALREADY_FINALIZED';
  end if;
  if p_decision='accepted' and exists(
    select 1 from public.corporate_proposals p
    where p.request_id=v_request.id and p.status='accepted' and p.id<>p_proposal_id
  ) then
    raise exception 'ANOTHER_PROPOSAL_ALREADY_ACCEPTED';
  end if;

  update public.corporate_proposals
  set status=p_decision,updated_at=now()
  where id=p_proposal_id;

  if p_decision='accepted' then
    update public.corporate_requests set status='selected' where id=v_request.id;
    select id into v_invoice
    from public.organization_invoices
    where corporate_request_id=v_request.id
      and invoice_data->>'proposal_id'=v_proposal.id::text
    order by created_at desc limit 1;

    if v_invoice is null then
      insert into public.organization_invoices(
        organization_id,corporate_request_id,amount,status,invoice_data
      ) values(
        v_request.organization_id,v_request.id,v_proposal.total_price,'draft',
        jsonb_build_object(
          'proposal_id',v_proposal.id,
          'note','پیش‌فاکتور؛ پرداخت هنوز جداگانه تأیید نشده است.'
        )
      ) returning id into v_invoice;
    end if;
  else
    update public.corporate_requests
    set status=case
      when exists(select 1 from public.corporate_proposals p
        where p.request_id=v_request.id and p.status in ('submitted','shortlisted'))
      then 'collecting' else 'open' end
    where id=v_request.id;
  end if;

  if v_proposal.proposer_user_id is not null then
    insert into public.notifications(user_id,title,body,data)
    values(
      v_proposal.proposer_user_id,
      case p_decision
        when 'accepted' then 'پیشنهاد شما پذیرفته شد'
        when 'shortlisted' then 'پیشنهاد شما در فهرست نهایی قرار گرفت'
        else 'پیشنهاد شما رد شد'
      end,
      'وضعیت پیشنهاد شما برای درخواست «'||v_request.title||'» تغییر کرد.',
      jsonb_build_object('type','corporate_proposal_decision',
        'request_id',v_request.id,'proposal_id',v_proposal.id,
        'decision',p_decision,'invoice_id',v_invoice)
    );
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'corporate_proposal_decided','corporate_proposal',v_proposal.id::text,
    jsonb_build_object(
      'request_id',v_request.id,'organization_id',v_request.organization_id,
      'decision',p_decision,'invoice_id',v_invoice
    ));

  return jsonb_build_object('status',p_decision,'invoice_id',v_invoice);
end;
$$;
revoke all on function public.decide_corporate_proposal_v14(uuid,text) from public,anon;
grant execute on function public.decide_corporate_proposal_v14(uuid,text) to authenticated;


-- ---------------------------------------------------------------------------
-- B. Sponsorship: owner consent, sponsor verification, event state and invites.
-- ---------------------------------------------------------------------------

alter table public.sponsored_invitations
  drop constraint if exists sponsored_invitations_status_check;
alter table public.sponsored_invitations
  drop constraint if exists sponsored_invitations_status_v24_check;
alter table public.sponsored_invitations
  add constraint sponsored_invitations_status_v24_check
  check (status in (
    'sent','viewed','accepted','declined','expired','stopped_capacity_full','cancelled'
  ));

create or replace function public.guard_event_sponsorship_activation_v24()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_sponsor public.sponsors%rowtype;
  v_event public.patogh_events%rowtype;
  v_org_verified boolean:=true;
begin
  if new.active is not true then return new; end if;

  select * into v_sponsor from public.sponsors where id=new.sponsor_id;
  if not found or v_sponsor.verified is not true then
    raise exception 'VERIFIED_SPONSOR_REQUIRED';
  end if;

  if v_sponsor.organization_id is not null then
    select verified into v_org_verified
    from public.organizations where id=v_sponsor.organization_id;
    if not found or v_org_verified is not true then
      raise exception 'VERIFIED_SPONSOR_ORGANIZATION_REQUIRED';
    end if;
  end if;

  select * into v_event from public.patogh_events where id=new.event_id;
  if not found or v_event.published is not true
     or v_event.lifecycle_status not in ('published','booking_open','full') then
    raise exception 'SPONSORSHIP_EVENT_NOT_OPEN';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_event_sponsorship_activation_v24() from public,anon,authenticated;

drop trigger if exists trg_guard_event_sponsorship_activation_v24 on public.event_sponsorships;
create trigger trg_guard_event_sponsorship_activation_v24
before insert or update of active,sponsor_id,event_id on public.event_sponsorships
for each row execute function public.guard_event_sponsorship_activation_v24();

create or replace function public.cancel_sponsored_invitations_on_pause_v24()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  r record;
begin
  if old.active is true and new.active is false then
    for r in
      update public.sponsored_invitations
      set status='cancelled',responded_at=now()
      where sponsorship_id=new.id and status in ('sent','viewed','accepted')
      returning id,user_id
    loop
      insert into public.notifications(user_id,title,body,data)
      values(
        r.user_id,'دعوت حمایت‌شده لغو شد',
        'حمایت مالی مربوط به این دعوت متوقف شده است؛ این دعوت دیگر قابل پذیرش یا استفاده نیست.',
        jsonb_build_object('type','sponsored_invitation_cancelled',
          'invitation_id',r.id,'sponsorship_id',new.id,'status','cancelled')
      );
    end loop;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'sponsored_invitations_cancelled_on_pause',
      'event_sponsorship',new.id::text,
      jsonb_build_object('sponsorship_id',new.id,'reason','sponsorship_inactive'));
  end if;
  return new;
end;
$$;
revoke all on function public.cancel_sponsored_invitations_on_pause_v24() from public,anon,authenticated;

drop trigger if exists trg_cancel_sponsored_invitations_on_pause_v24 on public.event_sponsorships;
create trigger trg_cancel_sponsored_invitations_on_pause_v24
after update of active on public.event_sponsorships
for each row execute function public.cancel_sponsored_invitations_on_pause_v24();

create or replace function public.deactivate_unverified_sponsor_sponsorships_v24()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if (old.verified is true and new.verified is false)
     or (new.organization_id is distinct from old.organization_id
       and new.organization_id is not null
       and not exists(select 1 from public.organizations o
         where o.id=new.organization_id and o.verified=true)) then
    with paused as (
      update public.event_sponsorships
      set active=false,updated_at=now()
      where sponsor_id=new.id and active=true
      returning id
    )
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    select auth.uid(),'admin_sponsorship_auto_paused_due_to_sponsor_review',
      'event_sponsorship',paused.id::text,
      jsonb_build_object('sponsor_id',new.id,'reason','sponsor_or_organization_verification_revoked')
    from paused;
  end if;
  return new;
end;
$$;
revoke all on function public.deactivate_unverified_sponsor_sponsorships_v24() from public,anon,authenticated;

drop trigger if exists trg_deactivate_unverified_sponsor_sponsorships_v24 on public.sponsors;
create trigger trg_deactivate_unverified_sponsor_sponsorships_v24
after update of verified,organization_id on public.sponsors
for each row execute function public.deactivate_unverified_sponsor_sponsorships_v24();

create or replace function public.deactivate_unverified_org_sponsorships_v24()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if old.verified is true and new.verified is false then
    with paused as (
      update public.event_sponsorships es
      set active=false,updated_at=now()
      where es.active=true and es.sponsor_id in (
        select s.id from public.sponsors s where s.organization_id=new.id
      )
      returning es.id
    )
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    select auth.uid(),'admin_sponsorship_auto_paused_due_to_organization_review',
      'event_sponsorship',paused.id::text,
      jsonb_build_object('organization_id',new.id,'reason','organization_verification_revoked')
    from paused;
  end if;
  return new;
end;
$$;
revoke all on function public.deactivate_unverified_org_sponsorships_v24() from public,anon,authenticated;

drop trigger if exists trg_deactivate_unverified_org_sponsorships_v24 on public.organizations;
create trigger trg_deactivate_unverified_org_sponsorships_v24
after update of verified on public.organizations
for each row execute function public.deactivate_unverified_org_sponsorships_v24();

create or replace function public.pause_event_sponsorships_on_event_close_v24()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if (new.lifecycle_status not in ('published','booking_open','full') or new.published is not true)
     and (old.lifecycle_status is distinct from new.lifecycle_status
       or old.published is distinct from new.published) then
    with paused as (
      update public.event_sponsorships
      set active=false,updated_at=now()
      where event_id=new.id and active=true
      returning id
    )
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    select auth.uid(),'sponsorship_auto_paused_by_event_lifecycle',
      'event_sponsorship',paused.id::text,
      jsonb_build_object('event_id',new.id,'new_lifecycle_status',new.lifecycle_status)
    from paused;
  end if;
  return new;
end;
$$;
revoke all on function public.pause_event_sponsorships_on_event_close_v24() from public,anon,authenticated;

drop trigger if exists trg_pause_event_sponsorships_on_event_close_v24 on public.patogh_events;
create trigger trg_pause_event_sponsorships_on_event_close_v24
after update of lifecycle_status,published on public.patogh_events
for each row execute function public.pause_event_sponsorships_on_event_close_v24();

-- Existing active records are reconciled before the new guard is relied upon.
update public.event_sponsorships es
set active=false,updated_at=now()
from public.sponsors s, public.patogh_events e
where e.id=es.event_id and s.id=es.sponsor_id and es.active=true
  and (
    s.verified is not true
    or (s.organization_id is not null and not exists(
      select 1 from public.organizations o
      where o.id=s.organization_id and o.verified=true
    ))
    or e.published is not true
    or e.lifecycle_status not in ('published','booking_open','full')
  );


create or replace function public.list_my_sponsorships_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',es.id,'event_id',e.id,'event_title',e.title,
    'sponsor_id',s.id,'sponsor_name',s.display_name,'sponsor_type',s.sponsor_type,
    'organization_id',s.organization_id,'purpose',es.purpose,
    'coverage_type',es.coverage_type,'sponsored_amount',es.sponsored_amount,
    'seat_unit_cost',es.seat_unit_cost,'disclosure_text',es.disclosure_text,
    'active',es.active,'sponsor_verified',s.verified,
    'organization_verified',case when s.organization_id is null then true else coalesce(o.verified,false) end,
    'can_invite',(
      v_uid=es.created_by or v_uid=s.owner_user_id or v_uid=e.host_id
      or (s.organization_id is not null and exists(
        select 1 from public.organization_members m
        where m.organization_id=s.organization_id and m.user_id=v_uid
          and m.active=true and m.role in ('owner','finance','manager')
      ))
    ),
    'invited_count',(select count(*)::integer from public.sponsored_invitations si where si.sponsorship_id=es.id),
    'accepted_count',(select count(*)::integer from public.sponsored_invitations si where si.sponsorship_id=es.id and si.status='accepted'),
    'created_at',es.created_at
  )
  from public.event_sponsorships es
  join public.sponsors s on s.id=es.sponsor_id
  join public.patogh_events e on e.id=es.event_id
  left join public.organizations o on o.id=s.organization_id
  where s.owner_user_id=v_uid or es.created_by=v_uid or e.host_id=v_uid
    or public.is_admin()
    or (s.organization_id is not null and exists(
      select 1 from public.organization_members m
      where m.organization_id=s.organization_id and m.user_id=v_uid and m.active=true
    ))
  order by es.created_at desc;
end;
$$;
revoke all on function public.list_my_sponsorships_v14() from public,anon;
grant execute on function public.list_my_sponsorships_v14() to authenticated;

create or replace function public.list_sponsorship_eligible_events_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    return;
  end if;
  return query
  select jsonb_build_object(
    'id',e.id,'title',e.title,'date_label',e.date_label,
    'city',e.area,'capacity',e.capacity
  )
  from public.patogh_events e
  where e.published=true and e.lifecycle_status in ('published','booking_open','full')
    and e.host_id=v_uid
  order by e.created_at desc;
end;
$$;
revoke all on function public.list_sponsorship_eligible_events_v14() from public,anon;
grant execute on function public.list_sponsorship_eligible_events_v14() to authenticated;

create or replace function public.create_event_sponsorship_v14(
  p_event_id text,
  p_sponsor_name text,
  p_sponsor_type text,
  p_organization_id uuid,
  p_purpose text,
  p_coverage_type text,
  p_sponsored_amount bigint,
  p_seat_unit_cost bigint,
  p_disclosure_text text
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_sponsor_id uuid;
  v_id uuid;
  v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events
  where id=p_event_id and host_id=v_uid for update;
  if not found then raise exception 'EVENT_SPONSORSHIP_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if length(trim(coalesce(p_sponsor_name,''))) not between 2 and 160 then
    raise exception 'INVALID_SPONSOR_NAME';
  end if;
  if p_sponsor_type is null or p_sponsor_type not in
    ('person','company','organization','factory','brand','charity') then
    raise exception 'INVALID_SPONSOR_TYPE';
  end if;
  if p_coverage_type is null or p_coverage_type not in
    ('full','partial','seat_based','catering_only') then
    raise exception 'INVALID_COVERAGE_TYPE';
  end if;
  if coalesce(p_sponsored_amount,0)<0 or coalesce(p_seat_unit_cost,0)<0 then
    raise exception 'INVALID_SPONSOR_AMOUNT';
  end if;
  if p_organization_id is not null and not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid
      and m.active=true and m.role in ('owner','finance','manager')
  ) then raise exception 'SPONSOR_ORGANIZATION_ACCESS_DENIED'; end if;

  insert into public.sponsors(owner_user_id,organization_id,sponsor_type,display_name,verified)
  values(v_uid,p_organization_id,p_sponsor_type,trim(p_sponsor_name),false)
  returning id into v_sponsor_id;

  -- New sponsorships are pending until the sponsor and, where applicable,
  -- its organization are verified by the platform admin.
  insert into public.event_sponsorships(
    event_id,sponsor_id,purpose,coverage_type,sponsored_amount,seat_unit_cost,
    disclosure_text,active,created_by,updated_at
  ) values(
    p_event_id,v_sponsor_id,trim(coalesce(p_purpose,'')),p_coverage_type,
    nullif(p_sponsored_amount,0),nullif(p_seat_unit_cost,0),
    nullif(trim(coalesce(p_disclosure_text,'')),''),false,v_uid,now()
  ) returning id into v_id;

  return v_id;
end;
$$;
revoke all on function public.create_event_sponsorship_v14(text,text,text,uuid,text,text,bigint,bigint,text) from public,anon;
grant execute on function public.create_event_sponsorship_v14(text,text,text,uuid,text,text,bigint,bigint,text) to authenticated;

create or replace function public.invite_sponsored_user_v14(
  p_sponsorship_id uuid,
  p_user_id uuid,
  p_score integer default null
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_s public.event_sponsorships%rowtype;
  v_sponsor public.sponsors%rowtype;
  v_event public.patogh_events%rowtype;
  v_registered integer;
  v_pending integer;
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  -- Lock order is event -> sponsor -> sponsorship -> invitation. Event
  -- lifecycle and verification triggers use the same order to avoid deadlocks.
  select * into v_s from public.event_sponsorships where id=p_sponsorship_id;
  if not found or v_s.active is not true then raise exception 'SPONSORSHIP_NOT_ACTIVE'; end if;

  select * into v_event from public.patogh_events
  where id=v_s.event_id for update;
  if not found or v_event.published is not true
     or v_event.lifecycle_status not in ('published','booking_open','full') then
    raise exception 'SPONSORSHIP_EVENT_NOT_OPEN';
  end if;

  select * into v_sponsor from public.sponsors where id=v_s.sponsor_id for update;
  if not found or v_sponsor.verified is not true then raise exception 'VERIFIED_SPONSOR_REQUIRED'; end if;
  if v_sponsor.organization_id is not null and not exists(
    select 1 from public.organizations o
    where o.id=v_sponsor.organization_id and o.verified=true
  ) then raise exception 'VERIFIED_SPONSOR_ORGANIZATION_REQUIRED'; end if;

  select * into v_s from public.event_sponsorships
  where id=p_sponsorship_id for update;
  if not found or v_s.active is not true then raise exception 'SPONSORSHIP_NOT_ACTIVE'; end if;

  if not (
    v_uid=v_s.created_by
    or v_uid=v_sponsor.owner_user_id
    or v_uid=v_event.host_id
    or (v_sponsor.organization_id is not null and exists(
      select 1 from public.organization_members m
      where m.organization_id=v_sponsor.organization_id and m.user_id=v_uid
        and m.active=true and m.role in ('owner','finance','manager')
    ))
  ) then raise exception 'SPONSOR_INVITE_FORBIDDEN'; end if;

  if p_user_id is null or not exists(select 1 from auth.users u where u.id=p_user_id) then
    raise exception 'SPONSORED_USER_NOT_FOUND';
  end if;

  select coalesce(sum(coalesce(r.seat_count,1)),0)::integer into v_registered
  from public.reservations r
  where r.event_id=v_event.id and r.status in ('reserved','confirmed');
  v_registered:=v_registered+(
    select count(*)::integer from public.conference_registrations cr
    where cr.event_id=v_event.id and cr.registration_status='active'
  );

  select count(distinct i.user_id)::integer into v_pending
  from public.sponsored_invitations i
  join public.event_sponsorships es on es.id=i.sponsorship_id
  where es.event_id=v_event.id and i.status in ('sent','viewed');

  if v_registered+v_pending>=v_event.capacity then raise exception 'SPONSORED_CAPACITY_REACHED'; end if;

  insert into public.sponsored_invitations(sponsorship_id,user_id,score,status)
  values(p_sponsorship_id,p_user_id,p_score,'sent')
  on conflict(sponsorship_id,user_id) do update
    set score=excluded.score,status='sent',sent_at=now(),responded_at=null
  returning id into v_id;

  insert into public.notifications(user_id,title,body,data)
  values(
    p_user_id,'دعوت رویداد حمایت‌شده',
    'برای شرکت در رویداد «'||coalesce(v_event.title,'پاتوق')||'» دعوت شده‌ای.',
    jsonb_build_object('type','sponsored_invitation','invitation_id',v_id,'event_id',v_event.id)
  );
  return v_id;
end;
$$;
revoke all on function public.invite_sponsored_user_v14(uuid,uuid,integer) from public,anon;
grant execute on function public.invite_sponsored_user_v14(uuid,uuid,integer) to authenticated;

create or replace function public.respond_sponsored_invitation_v14(
  p_invitation_id uuid,
  p_response text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_i public.sponsored_invitations%rowtype;
  v_s public.event_sponsorships%rowtype;
  v_sponsor public.sponsors%rowtype;
  v_e public.patogh_events%rowtype;
  v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_response is null or p_response not in ('accepted','declined') then
    raise exception 'INVALID_INVITATION_RESPONSE';
  end if;

  select * into v_i from public.sponsored_invitations
  where id=p_invitation_id and user_id=v_uid;
  if not found then raise exception 'SPONSORED_INVITATION_NOT_FOUND'; end if;
  select * into v_s from public.event_sponsorships where id=v_i.sponsorship_id;
  if not found then raise exception 'SPONSORSHIP_NOT_FOUND'; end if;

  -- Same lock order as invite and event-close/deverification paths.
  select * into v_e from public.patogh_events where id=v_s.event_id for update;
  if not found then raise exception 'SPONSORSHIP_EVENT_NOT_FOUND'; end if;
  select * into v_sponsor from public.sponsors where id=v_s.sponsor_id for update;
  if not found then raise exception 'SPONSOR_NOT_FOUND'; end if;
  select * into v_s from public.event_sponsorships where id=v_i.sponsorship_id for update;
  if not found then raise exception 'SPONSORSHIP_NOT_FOUND'; end if;
  select * into v_i from public.sponsored_invitations
  where id=p_invitation_id and user_id=v_uid for update;
  if not found then raise exception 'SPONSORED_INVITATION_NOT_FOUND'; end if;
  if v_i.status not in ('sent','viewed') then raise exception 'SPONSORED_INVITATION_ALREADY_PROCESSED'; end if;

  if p_response='accepted' then
    if v_s.active is not true or v_sponsor.verified is not true
       or (v_sponsor.organization_id is not null and not exists(
         select 1 from public.organizations o
         where o.id=v_sponsor.organization_id and o.verified=true
       ))
       or v_e.published is not true
       or v_e.lifecycle_status not in ('published','booking_open','full') then
      update public.sponsored_invitations
      set status='cancelled',responded_at=now()
      where id=v_i.id;
      insert into public.notifications(user_id,title,body,data)
      values(v_uid,'دعوت حمایت‌شده دیگر معتبر نیست',
        'به دلیل توقف یا تغییر وضعیت حمایت/رویداد، این دعوت قابل پذیرش نیست.',
        jsonb_build_object('type','sponsored_invitation_cancelled',
          'invitation_id',v_i.id,'sponsorship_id',v_s.id,'status','cancelled'));
      return jsonb_build_object('status','cancelled','reservation_created',false);
    end if;

    select coalesce(sum(coalesce(r.seat_count,1)),0)::integer into v_count
    from public.reservations r
    where r.event_id=v_e.id and r.status in ('reserved','confirmed');
    v_count:=v_count+(
      select count(*)::integer from public.conference_registrations cr
      where cr.event_id=v_e.id and cr.registration_status='active'
    );
    -- Accepting an invitation does not reserve a seat. Only a confirmed
    -- reservation/conference registration consumes capacity.
    if v_count>=v_e.capacity then
      update public.sponsored_invitations
      set status='stopped_capacity_full',responded_at=now()
      where id=v_i.id;
      return jsonb_build_object('status','stopped_capacity_full','reservation_created',false);
    end if;
  end if;

  update public.sponsored_invitations
  set status=p_response,responded_at=now()
  where id=v_i.id;

  insert into public.notifications(user_id,title,body,data)
  select distinct recipients.user_id,
    case p_response when 'accepted' then 'دعوت حمایت‌شده پذیرفته شد' else 'دعوت حمایت‌شده رد شد' end,
    'دعوت رویداد «'||v_e.title||'» توسط یک شرکت‌کننده پاسخ داده شد.',
    jsonb_build_object('type','sponsored_invitation_response',
      'invitation_id',v_i.id,'sponsorship_id',v_s.id,'event_id',v_e.id,
      'response',p_response)
  from (
    select v_sponsor.owner_user_id as user_id
    union select v_s.created_by
    union select v_e.host_id
  ) recipients
  where recipients.user_id is not null and recipients.user_id<>v_uid;

  return jsonb_build_object(
    'status',p_response,'reservation_created',false,
    'message','پذیرش دعوت به‌تنهایی رزرو صندلی نیست؛ رزرو رویداد باید جداگانه انجام شود.'
  );
end;
$$;
revoke all on function public.respond_sponsored_invitation_v14(uuid,text) from public,anon;
grant execute on function public.respond_sponsored_invitation_v14(uuid,text) to authenticated;

-- V23's admin toggle now also requires a verified sponsor organization and
-- a genuinely bookable event lifecycle. Owner consent remains separate.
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
  v_org_verified boolean:=true;
  v_event_published boolean;
  v_event_status text;
  v_sponsor_id uuid;
  v_org_id uuid;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_active is null then raise exception 'SPONSORSHIP_STATE_REQUIRED'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'ADMIN_REASON_REQUIRED'; end if;

  select es.active,s.verified,s.id,s.organization_id,e.published,e.lifecycle_status
  into v_old,v_sponsor_verified,v_sponsor_id,v_org_id,v_event_published,v_event_status
  from public.event_sponsorships es
  join public.sponsors s on s.id=es.sponsor_id
  join public.patogh_events e on e.id=es.event_id
  where es.id=p_sponsorship_id
  for update of es;
  if not found then raise exception 'SPONSORSHIP_NOT_FOUND'; end if;

  if v_org_id is not null then
    select verified into v_org_verified from public.organizations where id=v_org_id;
    if not found then v_org_verified:=false; end if;
  end if;

  if p_active and not v_sponsor_verified then raise exception 'VERIFIED_SPONSOR_REQUIRED'; end if;
  if p_active and not v_org_verified then raise exception 'VERIFIED_SPONSOR_ORGANIZATION_REQUIRED'; end if;
  if p_active and (v_event_published is not true or v_event_status not in ('published','booking_open','full')) then
    raise exception 'SPONSORSHIP_EVENT_NOT_OPEN';
  end if;

  if v_old is distinct from p_active then
    update public.event_sponsorships
    set active=p_active,updated_at=now()
    where id=p_sponsorship_id;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(v_uid,'admin_sponsorship_state_changed','event_sponsorship',p_sponsorship_id::text,
      jsonb_build_object('previous_active',v_old,'active',p_active,'reason',v_reason));
  end if;

  return jsonb_build_object(
    'id',p_sponsorship_id,'previous_active',v_old,
    'active',p_active,'changed',v_old is distinct from p_active
  );
end;
$$;
revoke all on function public.set_admin_sponsorship_active_v23(uuid,boolean,text) from public,anon;
grant execute on function public.set_admin_sponsorship_active_v23(uuid,boolean,text) to authenticated;


-- ---------------------------------------------------------------------------
-- C. Per-attendee check-in for group reservations (self + dependents).
-- ---------------------------------------------------------------------------

create table if not exists public.event_attendee_checkins_v24 (
  id uuid primary key default gen_random_uuid(),
  reservation_id uuid not null references public.reservations(id) on delete cascade,
  event_id text not null references public.patogh_events(id) on delete cascade,
  attendee_user_id uuid references auth.users(id) on delete cascade,
  dependent_id uuid references public.dependents(id) on delete cascade,
  checked_in boolean not null default true,
  checked_by uuid not null references auth.users(id) on delete restrict,
  checked_at timestamptz not null default now(),
  note text not null default '',
  constraint event_attendee_checkins_v24_exactly_one_attendee
    check ((attendee_user_id is not null) <> (dependent_id is not null)),
  unique(reservation_id,attendee_user_id),
  unique(reservation_id,dependent_id)
);
create index if not exists event_attendee_checkins_v24_event_idx
  on public.event_attendee_checkins_v24(event_id,checked_at desc);
alter table public.event_attendee_checkins_v24 enable row level security;
drop policy if exists event_attendee_checkins_v24_deny_client on public.event_attendee_checkins_v24;
create policy event_attendee_checkins_v24_deny_client
  on public.event_attendee_checkins_v24 for all to anon,authenticated
  using(false) with check(false);
revoke all on public.event_attendee_checkins_v24 from public,anon,authenticated;

create or replace function public.record_event_attendee_checkin_v24(
  p_event_id text,
  p_reservation_id uuid,
  p_attendee_user_id uuid default null,
  p_dependent_id uuid default null,
  p_checked_in boolean default true,
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_res public.reservations%rowtype;
  v_event public.patogh_events%rowtype;
  v_allowed boolean:=false;
  v_previous boolean;
  v_attendee_name text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if (p_attendee_user_id is null)=(p_dependent_id is null) then
    raise exception 'EXACTLY_ONE_ATTENDEE_REQUIRED';
  end if;
  if p_checked_in is null then raise exception 'CHECKIN_STATE_REQUIRED'; end if;

  -- Event first, reservation second: this matches booking/cancellation lock
  -- order and avoids deadlocks with event lifecycle transitions.
  select * into v_res from public.reservations
  where id=p_reservation_id and event_id=p_event_id;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  select * into v_res from public.reservations
  where id=p_reservation_id and event_id=p_event_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  if v_res.status not in ('reserved','confirmed') then raise exception 'RESERVATION_NOT_CHECKIN_ELIGIBLE'; end if;
  if p_checked_in and v_res.payment_status not in ('not_required','paid') then
    raise exception 'RESERVATION_PAYMENT_NOT_SETTLED';
  end if;
  if v_event.lifecycle_status not in ('booking_open','full','in_progress') then
    raise exception 'EVENT_CHECKIN_CLOSED';
  end if;

  select public.is_admin()
    or (exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_uid or exists(select 1 from public.venues v
        where v.id=v_event.venue_id and v.owner_id=v_uid)))
    or (exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_uid or exists(select 1 from public.organizers o
        where o.id=v_event.organizer_id and o.owner_id=v_uid)))
    or (exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
      and (exists(select 1 from public.coordinators c
        where c.id=v_event.coordinator_id and c.user_id=v_uid)
        or exists(select 1 from public.event_staff st
          where st.event_id=p_event_id and st.user_id=v_uid
            and st.staff_role in ('manager','coordinator','checkin_only'))))
  into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'EVENT_ACCESS_DENIED'; end if;


  -- Preserve historical all-reservation check-ins when the first per-attendee
  -- action arrives. Once V24 rows exist, each attendee has an independent state.
  if exists(select 1 from public.event_checkins_v14 ci
    where ci.reservation_id=v_res.id and ci.event_id=p_event_id and ci.checked_in=true)
    and not exists(select 1 from public.event_attendee_checkins_v24 ai
      where ai.reservation_id=v_res.id) then

    insert into public.event_attendee_checkins_v24(
      reservation_id,event_id,attendee_user_id,checked_in,checked_by,checked_at,note
    )
    select v_res.id,p_event_id,coalesce(v_res.participant_user_id,v_res.user_id),
      true,ci.checked_by,ci.checked_at,ci.note
    from public.event_checkins_v14 ci
    where ci.reservation_id=v_res.id and ci.event_id=p_event_id
      and (v_res.participant_user_id is not null or (
        v_res.dependent_id is null and not exists(
          select 1 from public.reservation_dependents_v17 rd where rd.reservation_id=v_res.id
        )
      ));

    insert into public.event_attendee_checkins_v24(
      reservation_id,event_id,dependent_id,checked_in,checked_by,checked_at,note
    )
    select v_res.id,p_event_id,d.id,true,ci.checked_by,ci.checked_at,ci.note
    from public.event_checkins_v14 ci
    join public.dependents d on d.guardian_user_id=v_res.user_id
      and (
        d.id=v_res.dependent_id
        or exists(select 1 from public.reservation_dependents_v17 rd
          where rd.reservation_id=v_res.id and rd.dependent_id=d.id
            and rd.guardian_user_id=v_res.user_id)
      )
    where ci.reservation_id=v_res.id and ci.event_id=p_event_id;
  end if;

  if p_dependent_id is not null then
    if not exists(
      select 1 from public.dependents d
      where d.id=p_dependent_id and d.guardian_user_id=v_res.user_id
        and (
          v_res.dependent_id=d.id
          or exists(select 1 from public.reservation_dependents_v17 rd
            where rd.reservation_id=v_res.id and rd.dependent_id=d.id
              and rd.guardian_user_id=v_res.user_id)
        )
    ) then raise exception 'RESERVATION_ATTENDEE_NOT_FOUND'; end if;
    select d.name into v_attendee_name from public.dependents d where d.id=p_dependent_id;
    select checked_in into v_previous from public.event_attendee_checkins_v24
    where reservation_id=v_res.id and dependent_id=p_dependent_id for update;
    insert into public.event_attendee_checkins_v24(
      reservation_id,event_id,dependent_id,checked_in,checked_by,checked_at,note
    ) values(
      v_res.id,p_event_id,p_dependent_id,p_checked_in,v_uid,now(),left(coalesce(p_note,''),500)
    )
    on conflict(reservation_id,dependent_id) do update
      set checked_in=excluded.checked_in,checked_by=excluded.checked_by,
          checked_at=excluded.checked_at,note=excluded.note;
  else
    if not (
      (v_res.participant_user_id is not null and v_res.participant_user_id=p_attendee_user_id)
      or (v_res.participant_user_id is null and v_res.dependent_id is null
          and not exists(select 1 from public.reservation_dependents_v17 rd where rd.reservation_id=v_res.id)
          and v_res.user_id=p_attendee_user_id)
    ) then raise exception 'RESERVATION_ATTENDEE_NOT_FOUND'; end if;
    select coalesce(p.name,'شرکت‌کننده') into v_attendee_name
    from public.profiles p where p.id=p_attendee_user_id;
    select checked_in into v_previous from public.event_attendee_checkins_v24
    where reservation_id=v_res.id and attendee_user_id=p_attendee_user_id for update;
    insert into public.event_attendee_checkins_v24(
      reservation_id,event_id,attendee_user_id,checked_in,checked_by,checked_at,note
    ) values(
      v_res.id,p_event_id,p_attendee_user_id,p_checked_in,v_uid,now(),left(coalesce(p_note,''),500)
    )
    on conflict(reservation_id,attendee_user_id) do update
      set checked_in=excluded.checked_in,checked_by=excluded.checked_by,
          checked_at=excluded.checked_at,note=excluded.note;

    -- Keep legacy reputation/feedback semantics tied to the account holder's
    -- own attendance, never to a dependent's attendance.
    insert into public.event_checkins_v14(
      reservation_id,event_id,checked_in,checked_by,checked_at,note
    ) values(v_res.id,p_event_id,p_checked_in,v_uid,now(),left(coalesce(p_note,''),500))
    on conflict(reservation_id) do update
      set checked_in=excluded.checked_in,checked_by=excluded.checked_by,
          checked_at=excluded.checked_at,note=excluded.note;
  end if;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,payload)
  values(v_uid,p_event_id,'attendee_checkin_updated_v24',
    jsonb_build_object(
      'reservation_id',v_res.id,'attendee_user_id',p_attendee_user_id,
      'dependent_id',p_dependent_id,'checked_in',p_checked_in,
      'previous_checked_in',v_previous
    ));

  if v_previous is distinct from p_checked_in then
    insert into public.notifications(user_id,title,body,data)
    values(
      v_res.user_id,
      case when p_checked_in then 'حضور یکی از افراد رزرو شما ثبت شد' else 'وضعیت حضور یکی از افراد رزرو شما اصلاح شد' end,
      'وضعیت حضور «'||coalesce(v_attendee_name,'شرکت‌کننده')||'» برای رویداد «'||v_event.title||'» به‌روزرسانی شد.',
      jsonb_build_object('type','event_attendee_checkin','event_id',p_event_id,
        'reservation_id',v_res.id,'attendee_user_id',p_attendee_user_id,
        'dependent_id',p_dependent_id,'checked_in',p_checked_in)
    );
  end if;

  return jsonb_build_object(
    'reservation_id',v_res.id,'attendee_user_id',p_attendee_user_id,
    'dependent_id',p_dependent_id,'checked_in',p_checked_in,
    'attendee_name',v_attendee_name
  );
end;
$$;
revoke all on function public.record_event_attendee_checkin_v24(text,uuid,uuid,uuid,boolean,text) from public,anon;
grant execute on function public.record_event_attendee_checkin_v24(text,uuid,uuid,uuid,boolean,text) to authenticated;

drop trigger if exists trg_sync_event_attendee_checkins_v24 on public.event_attendee_checkins_v24;
create trigger trg_sync_event_attendee_checkins_v24
after insert or update or delete on public.event_attendee_checkins_v24
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');



-- Compatibility adapter for older clients that only send a reservation ID.
-- It intentionally preserves their old all-seats-at-once behavior by writing
-- one V24 attendee record per person; the current UI uses the V24 RPC directly.
create or replace function public.record_event_checkin_v14(
  p_event_id text,
  p_reservation_id uuid,
  p_checked_in boolean default true,
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_res public.reservations%rowtype;
  r record;
  v_count integer:=0;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_res from public.reservations
  where id=p_reservation_id and event_id=p_event_id;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;

  if v_res.participant_user_id is not null then
    perform public.record_event_attendee_checkin_v24(
      p_event_id,p_reservation_id,v_res.participant_user_id,null,p_checked_in,p_note
    );
    v_count:=v_count+1;
  elsif v_res.dependent_id is null and not exists(
    select 1 from public.reservation_dependents_v17 rd where rd.reservation_id=v_res.id
  ) then
    perform public.record_event_attendee_checkin_v24(
      p_event_id,p_reservation_id,v_res.user_id,null,p_checked_in,p_note
    );
    v_count:=v_count+1;
  end if;

  for r in
    select v_res.dependent_id as dependent_id
    where v_res.dependent_id is not null
    union
    select rd.dependent_id
    from public.reservation_dependents_v17 rd
    where rd.reservation_id=v_res.id and rd.guardian_user_id=v_res.user_id
  loop
    perform public.record_event_attendee_checkin_v24(
      p_event_id,p_reservation_id,null,r.dependent_id,p_checked_in,p_note
    );
    v_count:=v_count+1;
  end loop;

  if v_count=0 then raise exception 'RESERVATION_ATTENDEE_NOT_FOUND'; end if;
  return jsonb_build_object(
    'reservation_id',p_reservation_id,'checked_in',p_checked_in,
    'attendee_count_updated',v_count
  );
end;
$$;
revoke all on function public.record_event_checkin_v14(text,uuid,boolean,text) from public,anon;
grant execute on function public.record_event_checkin_v14(text,uuid,boolean,text) to authenticated;


-- Conference check-in and cancellation now use event -> registration lock order.
-- Event-close triggers already lock the event before updating registrations.
create or replace function public.checkin_conference_registration_v14(p_registration_code text)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reg public.conference_registrations%rowtype;
  v_event public.patogh_events%rowtype;
  v_allowed boolean:=false;
  v_now timestamptz:=now();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into v_reg
  from public.conference_registrations
  where upper(registration_code)=upper(trim(p_registration_code))
    and registration_status='active';
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  select * into v_event from public.patogh_events where id=v_reg.event_id for update;
  if not found or v_event.event_mode<>'conference' then
    raise exception 'CONFERENCE_EVENT_NOT_FOUND';
  end if;

  select * into v_reg from public.conference_registrations
  where id=v_reg.id and registration_status='active' for update;
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  if v_event.lifecycle_status not in ('booking_open','full','in_progress') then
    raise exception 'EVENT_CHECKIN_CLOSED';
  end if;

  select
    public.is_admin()
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_uid or exists(
        select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_uid
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_uid or exists(
        select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_uid
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
      and (
        exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_uid)
        or exists(select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_uid
          and s.staff_role in ('manager','coordinator','checkin_only'))
      )
    )
  into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'CONFERENCE_CHECKIN_FORBIDDEN'; end if;

  if v_reg.checked_in_at is not null then
    return jsonb_build_object(
      'status','already_checked_in','event_id',v_event.id,
      'registration_id',v_reg.id,'registration_code',v_reg.registration_code,
      'checked_in_at',v_reg.checked_in_at
    );
  end if;

  update public.conference_registrations
  set checked_in_at=v_now,updated_at=v_now
  where id=v_reg.id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_event.id,'conference_checkin_updated',null,'checked_in',
    jsonb_build_object('registration_id',v_reg.id,'registration_code',v_reg.registration_code,
      'attendee_user_id',v_reg.user_id));

  if v_reg.user_id is not null then
    insert into public.notifications(user_id,title,body,data)
    values(v_reg.user_id,'ورود شما به همایش ثبت شد',
      'حضور شما برای همایش «'||v_event.title||'» ثبت شد.',
      jsonb_build_object('type','conference_checkin','event_id',v_event.id,
        'registration_id',v_reg.id,'checked_in',true));
  end if;

  return jsonb_build_object(
    'status','checked_in','event_id',v_event.id,
    'registration_id',v_reg.id,'registration_code',v_reg.registration_code,
    'checked_in_at',v_now
  );
end;
$$;
revoke all on function public.checkin_conference_registration_v14(text) from public,anon;
grant execute on function public.checkin_conference_registration_v14(text) to authenticated;

create or replace function public.cancel_my_conference_registration_v14(p_registration_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reg public.conference_registrations%rowtype;
  v_event public.patogh_events%rowtype;
  v_ticket_price bigint;
  v_now timestamptz:=now();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into v_reg from public.conference_registrations
  where id=p_registration_id and user_id=v_uid
    and registration_status in ('active','waitlisted');
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  select * into v_event from public.patogh_events where id=v_reg.event_id for update;
  if not found or v_event.event_mode<>'conference' then
    raise exception 'CONFERENCE_EVENT_NOT_FOUND';
  end if;

  select * into v_reg from public.conference_registrations
  where id=p_registration_id and user_id=v_uid
    and registration_status in ('active','waitlisted')
  for update;
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  if v_event.lifecycle_status not in ('booking_open','full') then
    raise exception 'CONFERENCE_CANCELLATION_CLOSED';
  end if;
  if v_reg.checked_in_at is not null then
    raise exception 'CONFERENCE_ALREADY_CHECKED_IN';
  end if;

  select coalesce(t.price,0) into v_ticket_price
  from public.conference_ticket_tiers t where t.id=v_reg.ticket_tier_id;
  v_ticket_price:=coalesce(v_ticket_price,0);
  if v_ticket_price>0 then
    raise exception 'CONFERENCE_PAID_TICKET_CANCELLATION_NOT_ENABLED';
  end if;

  update public.conference_registrations
  set registration_status='cancelled',updated_at=v_now
  where id=v_reg.id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_event.id,'conference_registration_cancelled',v_reg.registration_status,'cancelled',
    jsonb_build_object('registration_id',v_reg.id,'registration_code',v_reg.registration_code));

  insert into public.notifications(user_id,title,body,data)
  values(v_uid,'ثبت‌نام همایش لغو شد',
    'ثبت‌نام رایگان شما برای همایش «'||v_event.title||'» لغو شد و ظرفیت آزاد شد.',
    jsonb_build_object('type','conference_registration_cancelled','event_id',v_event.id,
      'registration_id',v_reg.id,'status','cancelled'));

  if v_event.host_id is not null and v_event.host_id<>v_uid then
    insert into public.notifications(user_id,title,body,data)
    values(v_event.host_id,'یک ثبت‌نام همایش لغو شد',
      'یکی از شرکت‌کنندگان ثبت‌نام خود را لغو کرد؛ ظرفیت همایش به‌روزرسانی شد.',
      jsonb_build_object('type','conference_registration_cancelled','event_id',v_event.id,
        'registration_id',v_reg.id,'status','cancelled'));
  end if;

  return jsonb_build_object('status','cancelled','event_id',v_event.id,
    'registration_id',v_reg.id,'released_capacity',true);
end;
$$;
revoke all on function public.cancel_my_conference_registration_v14(uuid) from public,anon;
grant execute on function public.cancel_my_conference_registration_v14(uuid) to authenticated;

create or replace function public.get_my_role_operations_v24(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_user uuid:=auth.uid();
  v_events jsonb;
  v_event_count integer;
  v_reservation_count integer;
  v_waitlist_count integer;
  v_checked_in_count integer;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role is null or p_role not in ('venue','coordinator','organizer','admin') then
    raise exception 'INVALID_ROLE';
  end if;
  if p_role='admin' then
    if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  elsif not exists(select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active') then
    raise exception 'ACTIVE_ROLE_REQUIRED';
  end if;

  with owned_events as (
    select e.* from public.patogh_events e
    where (p_role='admin' and public.is_admin())
      or (p_role='venue' and (
        e.host_id=v_user or exists(select 1 from public.venues v
          where v.id=e.venue_id and v.owner_id=v_user)
      ))
      or (p_role='organizer' and (
        e.host_id=v_user or exists(select 1 from public.organizers o
          where o.id=e.organizer_id and o.owner_id=v_user)
      ))
      or (p_role='coordinator' and (
        exists(select 1 from public.coordinators c
          where c.id=e.coordinator_id and c.user_id=v_user)
        or exists(select 1 from public.event_staff s
          where s.event_id=e.id and s.user_id=v_user
            and s.staff_role in ('manager','coordinator','checkin_only'))
      ))
  ), event_rows as (
    select
      e.id,e.title,e.date_label,e.time_label,e.area,e.capacity,
      e.lifecycle_status,e.approval_status,e.published,e.event_mode,
      case when p_role='coordinator' then coalesce((
        select jsonb_agg(distinct st.staff_role)
        from public.event_staff st where st.event_id=e.id and st.user_id=v_user
      ),'[]'::jsonb) else '[]'::jsonb end as my_staff_roles,
      (p_role='coordinator' and exists(
        select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_user
      )) as direct_coordinator,
      coalesce(a.reservation_count,0) as reservation_count,
      coalesce(a.waitlist_count,0) as waitlist_count,
      coalesce(a.checked_in_count,0) as checked_in_count,
      coalesce(a.attendees,'[]'::jsonb) as attendees
    from owned_events e
    left join lateral (
      with reservation_rows as (
        select r.*,coalesce(p.name,'سرپرست') as guardian_name,
          coalesce(ci.checked_in,false) as legacy_checked_in,ci.checked_at as legacy_checked_at,
          exists(select 1 from public.event_attendee_checkins_v24 x
            where x.reservation_id=r.id) as has_v24_checkins
        from public.reservations r
        left join public.profiles p on p.id=r.user_id
        left join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
        where r.event_id=e.id and r.status in ('reserved','confirmed','waitlist')
      ), attendees as (
        select
          'reservation'::text as registration_type,
          rr.id as reservation_id,
          null::uuid as registration_id,
          null::text as registration_code,
          coalesce(rr.participant_user_id,rr.user_id) as attendee_user_id,
          null::uuid as dependent_id,
          rr.guardian_name as attendee_name,
          'self'::text as participant_kind,
          null::text as guardian_name,
          '[]'::jsonb as pickup_contacts,
          rr.status,rr.payment_status,
          case when rr.has_v24_checkins then coalesce(ai.checked_in,false)
               else rr.legacy_checked_in end as checked_in,
          case when rr.has_v24_checkins then ai.checked_at else rr.legacy_checked_at end as checked_at,
          null::text as ticket_title,rr.created_at,1::integer as seat_units
        from reservation_rows rr
        left join public.event_attendee_checkins_v24 ai
          on ai.reservation_id=rr.id
         and ai.attendee_user_id=coalesce(rr.participant_user_id,rr.user_id)
        where rr.participant_user_id is not null
          or (rr.dependent_id is null and not exists(
            select 1 from public.reservation_dependents_v17 rd
            where rd.reservation_id=rr.id
          ))

        union all

        select
          'reservation'::text,rr.id,null::uuid,null::text,
          null::uuid,d.id,d.name,'dependent'::text,rr.guardian_name,
          (select coalesce(jsonb_agg(jsonb_build_object(
            'name',pp.name,'relation',pp.relation,'phone',pp.phone
          ) order by pp.created_at),'[]'::jsonb)
           from public.dependent_pickup_people pp
           where pp.dependent_id=d.id and pp.guardian_user_id=rr.user_id and pp.active=true),
          rr.status,rr.payment_status,
          case when rr.has_v24_checkins then coalesce(ai.checked_in,false)
               else rr.legacy_checked_in end,
          case when rr.has_v24_checkins then ai.checked_at else rr.legacy_checked_at end,null::text,
          rr.created_at,1::integer
        from reservation_rows rr
        join public.dependents d on d.id=rr.dependent_id
        left join public.event_attendee_checkins_v24 ai
          on ai.reservation_id=rr.id and ai.dependent_id=d.id
        where not exists(
          select 1 from public.reservation_dependents_v17 rd
          where rd.reservation_id=rr.id and rd.dependent_id=rr.dependent_id
        )

        union all

        select
          'reservation'::text,rr.id,null::uuid,null::text,
          null::uuid,d.id,d.name,'dependent'::text,rr.guardian_name,
          (select coalesce(jsonb_agg(jsonb_build_object(
            'name',pp.name,'relation',pp.relation,'phone',pp.phone
          ) order by pp.created_at),'[]'::jsonb)
           from public.dependent_pickup_people pp
           where pp.dependent_id=d.id and pp.guardian_user_id=rr.user_id and pp.active=true),
          rr.status,rr.payment_status,
          case when rr.has_v24_checkins then coalesce(ai.checked_in,false)
               else rr.legacy_checked_in end,
          case when rr.has_v24_checkins then ai.checked_at else rr.legacy_checked_at end,null::text,
          rr.created_at,1::integer
        from reservation_rows rr
        join public.reservation_dependents_v17 rd
          on rd.reservation_id=rr.id and rd.guardian_user_id=rr.user_id
        join public.dependents d on d.id=rd.dependent_id
        left join public.event_attendee_checkins_v24 ai
          on ai.reservation_id=rr.id and ai.dependent_id=d.id

        union all

        select
          'conference'::text,null::uuid,cr.id,cr.registration_code,
          cr.user_id,null::uuid,coalesce(p.name,'شرکت‌کننده'),
          'conference'::text,null::text,'[]'::jsonb,
          cr.registration_status,
          case when coalesce(t.price,0)=0 then 'not_required' else 'pending' end,
          (cr.checked_in_at is not null),cr.checked_in_at,t.title,cr.created_at,1::integer
        from public.conference_registrations cr
        left join public.profiles p on p.id=cr.user_id
        left join public.conference_ticket_tiers t on t.id=cr.ticket_tier_id
        where cr.event_id=e.id and cr.registration_status in ('active','waitlisted')
      )
      select
        coalesce(sum(seat_units) filter(where status in ('reserved','confirmed','active')),0)::integer as reservation_count,
        coalesce(sum(seat_units) filter(where status in ('waitlist','waitlisted')),0)::integer as waitlist_count,
        coalesce(sum(seat_units) filter(where checked_in),0)::integer as checked_in_count,
        coalesce(jsonb_agg(jsonb_build_object(
          'registration_type',registration_type,
          'reservation_id',reservation_id,
          'registration_id',registration_id,
          'registration_code',registration_code,
          'attendee_user_id',attendee_user_id,
          'dependent_id',dependent_id,
          'attendee_name',attendee_name,
          'participant_kind',participant_kind,
          'guardian_name',guardian_name,
          'pickup_contacts',case when p_role='admin' then '[]'::jsonb else pickup_contacts end,
          'status',status,
          'payment_status',payment_status,
          'checked_in',checked_in,
          'checked_in_at',checked_at,
          'ticket_title',ticket_title
        ) order by created_at),'[]'::jsonb) as attendees
      from attendees
    ) a on true
  )
  select
    coalesce(jsonb_agg(to_jsonb(event_rows) order by date_label desc),'[]'::jsonb),
    count(*)::integer,
    coalesce(sum(reservation_count),0)::integer,
    coalesce(sum(waitlist_count),0)::integer,
    coalesce(sum(checked_in_count),0)::integer
  into v_events,v_event_count,v_reservation_count,v_waitlist_count,v_checked_in_count
  from event_rows;

  return jsonb_build_object(
    'role',p_role,'events',v_events,
    'metrics',jsonb_build_object(
      'event_count',v_event_count,
      'reservation_count',v_reservation_count,
      'waitlist_count',v_waitlist_count,
      'checked_in_count',v_checked_in_count
    ),
    'generated_at',now()
  );
end;
$$;
revoke all on function public.get_my_role_operations_v24(text) from public,anon;
grant execute on function public.get_my_role_operations_v24(text) to authenticated;




-- Defense in depth: no admin-only exception in the conference-table write trigger.
create or replace function public.guard_conference_management_active_role_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event_id text;
begin
  if tg_op='DELETE' then v_event_id:=old.event_id; else v_event_id:=new.event_id; end if;
  if tg_op='UPDATE' and new.event_id is distinct from old.event_id then
    raise exception 'CONFERENCE_EVENT_REASSIGNMENT_NOT_ALLOWED';
  end if;
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.patogh_events e
    join public.user_roles ur on ur.user_id=e.host_id
      and ur.role in ('venue','organizer') and ur.status='active'
    where e.id=v_event_id and e.event_mode='conference' and e.host_id=v_uid
  ) then
    raise exception 'ACTIVE_CONFERENCE_OWNER_REQUIRED';
  end if;
  if tg_op='DELETE' then return old; else return new; end if;
end;
$$;
revoke all on function public.guard_conference_management_active_role_v14() from public,anon,authenticated;

-- Owner-consent hardening for lifecycle transitions.
create or replace function public.transition_event_lifecycle_v14(
  p_event_id text,
  p_role text,
  p_next_status text,
  p_note text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_allowed boolean := false;
  v_admin boolean := false;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('venue','coordinator','organizer','admin') then raise exception 'INVALID_ROLE'; end if;
  if p_next_status not in ('submitted','approved','rejected','published','booking_open','full','in_progress','completed','archived','cancelled') then
    raise exception 'INVALID_EVENT_STATUS';
  end if;
  v_admin := public.is_admin();
  if p_role='admin' and not v_admin then raise exception 'ADMIN_REQUIRED'; end if;
  if p_role<>'admin' and not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active'
  ) then raise exception 'ACTIVE_ROLE_REQUIRED'; end if;
  if p_role='admin' and p_next_status in ('rejected','cancelled')
     and char_length(btrim(coalesce(p_note,''))) not between 10 and 500 then
    raise exception 'ADMIN_REASON_REQUIRED';
  end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if p_role='admin' and v_admin then
    v_allowed := true;
  elsif p_role='venue' then
    v_allowed := v_event.host_id=v_user or exists(
      select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user
    );
  elsif p_role='organizer' then
    v_allowed := v_event.host_id=v_user or exists(
      select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user
    );
  elsif p_role='coordinator' then
    v_allowed := exists(
      select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_user
    ) or exists(
      select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_user
        and s.staff_role in ('manager','coordinator')
    );
  end if;
  if not v_allowed then raise exception 'EVENT_ACCESS_DENIED'; end if;

  if v_event.lifecycle_status='draft' and p_next_status='submitted'
     and p_role in ('venue','organizer') then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted' and p_next_status='approved' and p_role='admin' and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted' and p_next_status='rejected' and p_role='admin' and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='approved' and p_next_status='published'
     and p_role in ('venue','organizer') then
    v_allowed := true;
  elsif v_event.lifecycle_status='published' and p_next_status='booking_open'
     and p_role in ('venue','organizer') then
    v_allowed := true;
  elsif v_event.lifecycle_status in ('booking_open','full') and p_next_status='in_progress'
     and p_role in ('venue','coordinator','organizer') then
    v_allowed := true;
  elsif v_event.lifecycle_status='in_progress' and p_next_status='completed'
     and p_role in ('coordinator','organizer') then
    v_allowed := true;
  elsif v_event.lifecycle_status='completed' and p_next_status='archived'
     and p_role='organizer' then
    v_allowed := true;
  elsif p_next_status='cancelled'
     and v_event.lifecycle_status not in ('completed','archived','cancelled')
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='full' and p_next_status='booking_open'
     and p_role in ('venue','organizer') then
    v_allowed := true;
  else
    v_allowed := false;
  end if;
  if not v_allowed then raise exception 'INVALID_EVENT_TRANSITION'; end if;

  update public.patogh_events
  set lifecycle_status=p_next_status,
      published=case
        when p_next_status in ('published','booking_open','full','in_progress','completed','archived') then true
        when p_next_status in ('draft','submitted','rejected','cancelled') then false
        else published end,
      approval_status=case
        when p_next_status='approved' then 'approved'
        when p_next_status='submitted' then 'pending'
        when p_next_status='rejected' then 'rejected'
        when p_next_status='cancelled' then 'cancelled'
        else approval_status end
  where id=p_event_id;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,from_status,to_status,payload
  )
  values(
    v_user,p_event_id,'lifecycle_transition',v_event.lifecycle_status,p_next_status,
    jsonb_build_object('role',p_role,'note',left(coalesce(p_note,''),1000))
  );

  insert into public.notifications(user_id,title,body,data)
  select distinct r.user_id,
    'به‌روزرسانی وضعیت رویداد',
    'وضعیت رویداد «'||v_event.title||'» به «'||p_next_status||'» تغییر کرد.',
    jsonb_build_object('type','event_lifecycle','event_id',p_event_id,'status',p_next_status)
  from public.reservations r
  where r.event_id=p_event_id
    and r.status in ('reserved','confirmed','waitlist')
    and r.user_id<>v_user;

  return jsonb_build_object(
    'event_id',p_event_id,'from',v_event.lifecycle_status,'to',p_next_status
  );
end;
$$;
revoke all on function public.transition_event_lifecycle_v14(text,text,text,text) from public,anon;
grant execute on function public.transition_event_lifecycle_v14(text,text,text,text) to authenticated;

-- Conference content, agenda, ticket tiers and registration controls are
-- commercial/owner decisions. Admin may moderate/check-in, but admin-only
-- status is not permission to edit another owner's conference.
create or replace function public.list_conferences_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_set(
    item.row_data,
    '{can_manage}',
    to_jsonb(
      e.host_id=v_uid and exists(
        select 1 from public.user_roles ur
        where ur.user_id=v_uid and ur.role in ('venue','organizer') and ur.status='active'
      )
    ),true
  )
  from public.list_conferences_v14_legacy_r9() item(row_data)
  join public.patogh_events e on e.id=item.row_data->>'event_id';
end;
$$;
revoke all on function public.list_conferences_v14() from public,anon;
grant execute on function public.list_conferences_v14() to authenticated;

create or replace function public.configure_conference_event_v14(p_event_id text)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events
  where id=p_event_id and host_id=v_uid for update;
  if not found then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if coalesce(v_event.price,0)>0 then
    raise exception 'CONFERENCE_EVENT_PRICE_NOT_SUPPORTED_UNTIL_PAYMENT_FLOW';
  end if;
  update public.patogh_events set event_mode='conference' where id=p_event_id;
  insert into public.conference_details(event_id,registration_open,certificate_enabled,sponsor_booths_enabled,agenda_public)
  values(p_event_id,true,false,false,true)
  on conflict(event_id) do nothing;
  if not exists(select 1 from public.conference_ticket_tiers where event_id=p_event_id and active=true) then
    insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
    values(p_event_id,'بلیت عادی',0,v_event.capacity,'[]'::jsonb,true);
  end if;
  return jsonb_build_object('event_id',p_event_id,'event_mode','conference','registration_open',true);
end;
$$;
revoke all on function public.configure_conference_event_v14(text) from public,anon;
grant execute on function public.configure_conference_event_v14(text) to authenticated;

create or replace function public.add_conference_ticket_tier_v14(
  p_event_id text,p_title text,p_capacity integer,p_benefits jsonb default '[]'::jsonb
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_capacity integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select capacity into v_capacity from public.patogh_events
  where id=p_event_id and host_id=v_uid and event_mode='conference' for update;
  if not found then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 80 then raise exception 'INVALID_TICKET_TITLE'; end if;
  if p_capacity is not null and p_capacity not between 1 and 100000 then raise exception 'INVALID_TICKET_CAPACITY'; end if;
  if p_benefits is not null and jsonb_typeof(p_benefits)<>'array' then raise exception 'INVALID_TICKET_BENEFITS'; end if;
  insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
  values(p_event_id,trim(p_title),0,p_capacity,coalesce(p_benefits,'[]'::jsonb),true)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_conference_ticket_tier_v14(text,text,integer,jsonb) from public,anon;
grant execute on function public.add_conference_ticket_tier_v14(text,text,integer,jsonb) to authenticated;

create or replace function public.add_conference_speaker_v14(
  p_event_id text,p_name text,p_title text,p_bio text
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e
    where e.id=p_event_id and e.event_mode='conference' and e.host_id=v_uid) then
    raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED';
  end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 120 then raise exception 'INVALID_SPEAKER_NAME'; end if;
  insert into public.conference_speakers(event_id,name,title,bio)
  values(p_event_id,trim(p_name),nullif(trim(coalesce(p_title,'')),''),nullif(trim(coalesce(p_bio,'')),''))
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_conference_speaker_v14(text,text,text,text) from public,anon;
grant execute on function public.add_conference_speaker_v14(text,text,text,text) to authenticated;

create or replace function public.add_conference_session_v14(
  p_event_id text,p_title text,p_starts_at timestamptz,p_ends_at timestamptz,
  p_room_label text,p_description text
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e
    where e.id=p_event_id and e.event_mode='conference' and e.host_id=v_uid) then
    raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED';
  end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 160 then raise exception 'INVALID_SESSION_TITLE'; end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at<=p_starts_at then
    raise exception 'INVALID_SESSION_TIME_RANGE';
  end if;
  insert into public.conference_sessions(event_id,title,starts_at,ends_at,room_label,description)
  values(p_event_id,trim(p_title),p_starts_at,p_ends_at,
    nullif(trim(coalesce(p_room_label,'')),''),nullif(trim(coalesce(p_description,'')),''))
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_conference_session_v14(text,text,timestamptz,timestamptz,text,text) from public,anon;
grant execute on function public.add_conference_session_v14(text,text,timestamptz,timestamptz,text,text) to authenticated;

create or replace function public.set_conference_registration_open_v14(
  p_event_id text,p_open boolean
) returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e
    where e.id=p_event_id and e.event_mode='conference' and e.host_id=v_uid) then
    raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED';
  end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  update public.conference_details
  set registration_open=coalesce(p_open,false)
  where event_id=p_event_id;
  if not found then raise exception 'CONFERENCE_DETAILS_NOT_FOUND'; end if;
end;
$$;
revoke all on function public.set_conference_registration_open_v14(text,boolean) from public,anon;
grant execute on function public.set_conference_registration_open_v14(text,boolean) to authenticated;

create or replace function public.add_conference_ticket_tier_priced_v15(
  p_event_id text,p_title text,p_price bigint default 0,
  p_capacity integer default null,p_benefits jsonb default '[]'::jsonb
) returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_id uuid; v_role text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events e
  where e.id=p_event_id and e.event_mode='conference' and e.host_id=v_uid for update;
  if not found then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.role in ('venue','organizer') and ur.status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 80 then raise exception 'INVALID_TICKET_TITLE'; end if;
  if coalesce(p_price,-1)<0 or p_price>1000000000000 then raise exception 'INVALID_TICKET_PRICE'; end if;
  if p_capacity is not null and p_capacity not between 1 and 100000 then raise exception 'INVALID_TICKET_CAPACITY'; end if;
  if p_benefits is not null and jsonb_typeof(p_benefits)<>'array' then raise exception 'INVALID_TICKET_BENEFITS'; end if;
  insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
  values(p_event_id,trim(p_title),p_price,p_capacity,coalesce(p_benefits,'[]'::jsonb),true)
  returning id into v_id;
  select role into v_role from public.user_roles
  where user_id=v_event.host_id and role in ('organizer','venue') and status='active'
  order by case role when 'organizer' then 1 else 2 end limit 1;
  if v_role is not null then
    insert into public.pricing_offers_v15(
      owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
      price_amount,participant_visible,status,public_note
    ) values(
      v_event.host_id,v_role,'conference_ticket',v_id::text,'بلیت همایش',trim(p_title),
      case when p_price=0 then 'free' else 'self_set' end,'per_person',p_price,true,'active',
      case when p_price>0 then 'قیمت بلیت اعلام شده است؛ پرداخت تا اتصال درگاه غیرفعال است.' else 'بلیت رایگان' end
    ) on conflict(owner_user_id,owner_role,subject_type,subject_id) do update set
      title=excluded.title,price_basis=excluded.price_basis,price_amount=excluded.price_amount,
      status='active',participant_visible=true,updated_at=now();
  end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update
    set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return v_id;
end;
$$;
revoke all on function public.add_conference_ticket_tier_priced_v15(text,text,bigint,integer,jsonb) from public,anon;
grant execute on function public.add_conference_ticket_tier_priced_v15(text,text,bigint,integer,jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Owner-consent hardening for pricing, discounts, compensation, policies and event staff.
create or replace function public.upsert_pricing_offer_v15(p_offer jsonb)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_id uuid; v_role text; v_subject text; v_subject_id text;
  v_basis text; v_unit text; v_amount bigint; v_min bigint; v_max bigint;
  v_status text; v_visible boolean; v_title text; v_category text; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_offer is null or jsonb_typeof(p_offer)<>'object' then raise exception 'INVALID_PRICING_OFFER'; end if;
  v_role:=coalesce(p_offer->>'owner_role',''); v_subject:=coalesce(p_offer->>'subject_type','');
  v_subject_id:=nullif(trim(coalesce(p_offer->>'subject_id','')),'');
  v_basis:=coalesce(p_offer->>'price_basis','self_set'); v_unit:=coalesce(p_offer->>'price_unit','per_event');
  v_amount:=coalesce(nullif(p_offer->>'price_amount','')::bigint,0);
  v_min:=nullif(p_offer->>'min_price','')::bigint; v_max:=nullif(p_offer->>'max_price','')::bigint;
  v_status:=coalesce(p_offer->>'status','draft'); v_visible:=coalesce((p_offer->>'participant_visible')::boolean,true);
  v_title:=trim(coalesce(p_offer->>'title','')); v_category:=trim(coalesce(p_offer->>'service_category',''));
  if v_role not in ('venue','organizer','coordinator') or v_subject_id is null then raise exception 'INVALID_PRICING_SUBJECT'; end if;
  if v_role='organizer' and v_subject not in ('event','conference_ticket','club_membership','organizer_service') then raise exception 'ORGANIZER_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_role='venue' and v_subject not in ('event','venue_booking','conference_ticket','venue_menu_item','venue_service') then raise exception 'VENUE_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_role='coordinator' and v_subject<>'coordinator_service' then raise exception 'COORDINATOR_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_subject in ('venue_menu_item','conference_ticket') then raise exception 'PRICING_SUBJECT_MANAGED_BY_SOURCE_RECORD'; end if;
  if v_subject='club_membership' and v_amount>0 and v_status='active' then raise exception 'PAID_CLUB_CHECKOUT_NOT_ENABLED'; end if;
  if v_basis not in ('official_tariff','self_set','free','sponsored','cost_recovery','negotiable','in_kind') then raise exception 'INVALID_PRICE_BASIS'; end if;
  if v_unit not in ('per_person','per_event','per_hour','per_session','per_month','per_item','per_order','per_group') then raise exception 'INVALID_PRICE_UNIT'; end if;
  if v_amount<0 or v_amount>1000000000000 then raise exception 'INVALID_PRICE_AMOUNT'; end if;
  if v_min is not null and v_min<0 or v_max is not null and v_max<0 or v_min is not null and v_max is not null and v_min>v_max then raise exception 'INVALID_PRICE_RANGE'; end if;
  if v_basis='negotiable' and (v_min is null or v_max is null or v_amount=0 or v_amount<v_min or v_amount>v_max) then raise exception 'NEGOTIABLE_PRICE_REQUIRES_REFERENCE_AMOUNT_WITHIN_MIN_MAX'; end if;
  if v_status not in ('draft','active','paused') then raise exception 'INVALID_PRICING_STATUS'; end if;
  if v_subject='event' and v_status<>'active' then raise exception 'EVENT_PRICING_OFFER_MUST_BE_ACTIVE'; end if;
  if v_subject='event' and exists(select 1 from public.patogh_events e where e.id=v_subject_id and e.event_mode='conference') then raise exception 'CONFERENCE_USE_TICKET_TIER_PRICING'; end if;
  if length(v_title) not between 2 and 120 or length(v_category) not between 2 and 100 then raise exception 'PRICING_TITLE_AND_CATEGORY_REQUIRED'; end if;
  if not public.can_manage_pricing_subject_v15(v_uid,v_role,v_subject,v_subject_id) then raise exception 'PRICING_SUBJECT_ACCESS_DENIED'; end if;
  if v_basis='official_tariff' and (length(trim(coalesce(p_offer->>'official_tariff_issuer','')))=0 or length(trim(coalesce(p_offer->>'official_tariff_reference','')))=0) then raise exception 'OFFICIAL_TARIFF_REFERENCE_REQUIRED'; end if;
  if v_basis='in_kind' and (v_role<>'coordinator' or length(trim(coalesce(p_offer->>'in_kind_description','')))=0) then raise exception 'IN_KIND_DESCRIPTION_REQUIRED_FOR_COORDINATOR_ONLY'; end if;
  if v_basis='free' and v_amount<>0 then raise exception 'FREE_PRICE_MUST_BE_ZERO'; end if;
  if v_basis='sponsored' and v_amount<>0 then raise exception 'SPONSORED_PARTICIPANT_PRICE_MUST_BE_ZERO'; end if;
  if v_subject='event' and not v_visible then raise exception 'EVENT_PRICE_MUST_BE_DISCLOSED_TO_PARTICIPANT'; end if;
  if v_role='coordinator' and (v_subject<>'coordinator_service' or v_visible) then
    raise exception 'COORDINATOR_COMPENSATION_MUST_REMAIN_NON_PUBLIC';
  end if;
  if v_subject in ('venue_booking','venue_service') and v_visible then
    raise exception 'VENUE_RENTAL_IS_NOT_PARTICIPANT_TICKET_PRICE';
  end if;
  if jsonb_typeof(coalesce(p_offer->'included_items','[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_offer->'mandatory_fees','[]'::jsonb))<>'array' then raise exception 'INVALID_PRICING_DISCLOSURE'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_offer->'mandatory_fees','[]'::jsonb)) f(value)
    where jsonb_typeof(f.value)<>'object' or length(trim(coalesce(f.value->>'title','')))=0
      or length(trim(coalesce(f.value->>'amount','')))=0) then raise exception 'INVALID_MANDATORY_FEE_ITEM'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_offer->'mandatory_fees','[]'::jsonb)) f(value)
    where coalesce(f.value->>'amount','')<>'متغیر' and coalesce(f.value->>'amount','') !~ '^[0-9]+$') then raise exception 'INVALID_MANDATORY_FEE_AMOUNT'; end if;

  v_id:=nullif(p_offer->>'id','')::uuid;
  if v_id is null then
    insert into public.pricing_offers_v15(
      owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
      price_amount,min_price,max_price,official_tariff_issuer,official_tariff_reference,official_tariff_effective_at,
      in_kind_description,included_items,mandatory_fees,public_note,participant_visible,status,updated_at
    ) values (
      v_uid,v_role,v_subject,v_subject_id,v_category,v_title,v_basis,v_unit,v_amount,v_min,v_max,
      coalesce(p_offer->>'official_tariff_issuer',''),coalesce(p_offer->>'official_tariff_reference',''),
      nullif(p_offer->>'official_tariff_effective_at','')::date,coalesce(p_offer->>'in_kind_description',''),
      coalesce(p_offer->'included_items','[]'::jsonb),coalesce(p_offer->'mandatory_fees','[]'::jsonb),
      left(coalesce(p_offer->>'public_note',''),1200),v_visible,v_status,now()
    ) returning id into v_id;
  else
    update public.pricing_offers_v15 set
      service_category=v_category,title=v_title,price_basis=v_basis,price_unit=v_unit,price_amount=v_amount,
      min_price=v_min,max_price=v_max,official_tariff_issuer=coalesce(p_offer->>'official_tariff_issuer',''),
      official_tariff_reference=coalesce(p_offer->>'official_tariff_reference',''),
      official_tariff_effective_at=nullif(p_offer->>'official_tariff_effective_at','')::date,
      in_kind_description=coalesce(p_offer->>'in_kind_description',''),included_items=coalesce(p_offer->'included_items','[]'::jsonb),
      mandatory_fees=coalesce(p_offer->'mandatory_fees','[]'::jsonb),public_note=left(coalesce(p_offer->>'public_note',''),1200),
      participant_visible=v_visible,status=v_status,updated_at=now()
    where id=v_id and owner_user_id=v_uid and owner_role=v_role and subject_type=v_subject and subject_id=v_subject_id
    returning id into v_id;
    if v_id is null then raise exception 'PRICING_OFFER_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  if v_subject='event' then
    update public.patogh_events set price=0,discounted=false,discount_percent=0 where id=v_subject_id;
  end if;
  update public.pricing_assessments_v15 set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now() where offer_id=v_id;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  select jsonb_build_object('id',id,'status',status,'subject_type',subject_type,'subject_id',subject_id)
    into v_result from public.pricing_offers_v15 where id=v_id;
  return v_result;
end;
$$;
revoke all on function public.upsert_pricing_offer_v15(jsonb) from public,anon;
grant execute on function public.upsert_pricing_offer_v15(jsonb) to authenticated;

create or replace function public.upsert_pricing_discount_v15(p_offer_id uuid,p_rule jsonb)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_offer public.pricing_offers_v15%rowtype; v_id uuid; v_code text; v_type text; v_value bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_offer from public.pricing_offers_v15 where id=p_offer_id for update;
  if not found then raise exception 'PRICING_OFFER_NOT_FOUND'; end if;
  if v_offer.owner_user_id<>v_uid or not public.can_manage_pricing_subject_v15(v_uid,v_offer.owner_role,v_offer.subject_type,v_offer.subject_id) then raise exception 'PRICING_OFFER_ACCESS_DENIED'; end if;
  v_code:=nullif(upper(regexp_replace(trim(coalesce(p_rule->>'code','')),'[^A-Z0-9_-]','','g')),'');
  v_type:=coalesce(p_rule->>'discount_type','percent'); v_value:=coalesce(nullif(p_rule->>'discount_value','')::bigint,0);
  if v_type not in ('percent','fixed') or v_value<=0 or (v_type='percent' and v_value>100) then raise exception 'INVALID_DISCOUNT'; end if;
  if v_offer.price_amount=0 then raise exception 'DISCOUNT_REQUIRES_NONZERO_BASE_PRICE'; end if;
  v_id:=nullif(p_rule->>'id','')::uuid;
  if v_id is null then
    insert into public.pricing_discount_rules_v15(
      offer_id,code,discount_type,discount_value,max_discount,min_purchase,min_quantity,starts_at,ends_at,
      max_redemptions,per_user_limit,audience_rules,public_code,active
    ) values (
      p_offer_id,v_code,v_type,v_value,nullif(p_rule->>'max_discount','')::bigint,
      coalesce(nullif(p_rule->>'min_purchase','')::bigint,0),greatest(1,coalesce(nullif(p_rule->>'min_quantity','')::integer,1)),
      nullif(p_rule->>'starts_at','')::timestamptz,nullif(p_rule->>'ends_at','')::timestamptz,
      nullif(p_rule->>'max_redemptions','')::integer,greatest(1,coalesce(nullif(p_rule->>'per_user_limit','')::integer,1)),
      coalesce(p_rule->'audience_rules','{}'::jsonb),coalesce((p_rule->>'public_code')::boolean,false),coalesce((p_rule->>'active')::boolean,true)
    ) returning id into v_id;
  else
    update public.pricing_discount_rules_v15 set code=v_code,discount_type=v_type,discount_value=v_value,
      max_discount=nullif(p_rule->>'max_discount','')::bigint,min_purchase=coalesce(nullif(p_rule->>'min_purchase','')::bigint,0),
      min_quantity=greatest(1,coalesce(nullif(p_rule->>'min_quantity','')::integer,1)),
      starts_at=nullif(p_rule->>'starts_at','')::timestamptz,ends_at=nullif(p_rule->>'ends_at','')::timestamptz,
      max_redemptions=nullif(p_rule->>'max_redemptions','')::integer,
      per_user_limit=greatest(1,coalesce(nullif(p_rule->>'per_user_limit','')::integer,1)),
      audience_rules=coalesce(p_rule->'audience_rules','{}'::jsonb),
      public_code=coalesce((p_rule->>'public_code')::boolean,false),active=coalesce((p_rule->>'active')::boolean,true)
    where id=v_id and offer_id=p_offer_id returning id into v_id;
    if v_id is null then raise exception 'DISCOUNT_RULE_NOT_FOUND'; end if;
  end if;
  return v_id;
end;
$$;
revoke all on function public.upsert_pricing_discount_v15(uuid,jsonb) from public,anon;
grant execute on function public.upsert_pricing_discount_v15(uuid,jsonb) to authenticated;

create or replace function public.propose_coordinator_compensation_v15(
  p_event_id text,p_coordinator_user_id uuid,p_terms jsonb
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_type text; v_cash bigint; v_value bigint; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_terms is null or jsonb_typeof(p_terms)<>'object' then raise exception 'INVALID_COMPENSATION_TERMS'; end if;
  select * into v_event from public.patogh_events e where e.id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if not (
    v_event.host_id=v_uid
    or exists(select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_uid)
    or exists(select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_uid)
  ) then raise exception 'EVENT_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role in ('venue','organizer') and ur.status='active') then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=p_coordinator_user_id and ur.role='coordinator' and ur.status='active') then
    raise exception 'ACTIVE_COORDINATOR_REQUIRED';
  end if;
  if not (
    exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=p_coordinator_user_id)
    or exists(select 1 from public.event_staff s where s.event_id=p_event_id and s.user_id=p_coordinator_user_id and s.staff_role in ('manager','coordinator'))
  ) then raise exception 'COORDINATOR_NOT_ASSIGNED_TO_EVENT'; end if;
  v_type:=coalesce(p_terms->>'compensation_type','');
  v_cash:=coalesce(nullif(p_terms->>'cash_amount','')::bigint,0);
  v_value:=coalesce(nullif(p_terms->>'estimated_in_kind_value','')::bigint,0);
  if v_type not in ('cash','in_kind','mixed','volunteer') or v_cash<0 or v_value<0 then raise exception 'INVALID_COMPENSATION_VALUES'; end if;
  if v_type='cash' and v_cash=0 then raise exception 'CASH_COMPENSATION_AMOUNT_REQUIRED'; end if;
  if v_type='in_kind' and (length(trim(coalesce(p_terms->>'in_kind_description','')))=0 or v_value<=0 or v_cash<>0) then raise exception 'IN_KIND_COMPENSATION_DETAILS_REQUIRED'; end if;
  if v_type='mixed' and (v_cash=0 or v_value<=0 or length(trim(coalesce(p_terms->>'in_kind_description','')))=0) then raise exception 'MIXED_COMPENSATION_DETAILS_REQUIRED'; end if;
  if v_type='cash' and v_value<>0 then raise exception 'CASH_COMPENSATION_CANNOT_INCLUDE_IN_KIND_VALUE'; end if;
  if v_type='volunteer' and (v_cash<>0 or v_value<>0) then raise exception 'VOLUNTEER_COMPENSATION_MUST_BE_ZERO'; end if;
  insert into public.coordinator_compensations_v15(
    event_id,coordinator_user_id,proposer_user_id,compensation_type,cash_amount,
    in_kind_description,estimated_in_kind_value,participant_disclosure,status,updated_at
  ) values (
    p_event_id,p_coordinator_user_id,v_uid,v_type,v_cash,
    left(coalesce(p_terms->>'in_kind_description',''),1000),v_value,
    left(coalesce(p_terms->>'participant_disclosure','هزینه هماهنگی جداگانه‌ای از شرکت‌کننده دریافت نمی‌شود.'),500),'proposed',now()
  ) returning id into v_id;
  insert into public.notifications(user_id,title,body,data)
  values(p_coordinator_user_id,'پیشنهاد شرایط همکاری','برای هماهنگی یک رویداد، پیشنهاد مالی یا غیرنقدی دریافت کرده‌ای.',
    jsonb_build_object('type','coordinator_compensation_proposed','compensation_id',v_id,'event_id',p_event_id));
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'propose_coordinator_compensation','coordinator_compensation',v_id::text,
    jsonb_build_object('event_id',p_event_id,'coordinator_user_id',p_coordinator_user_id,'compensation_type',v_type));
  return v_id;
end;
$$;
revoke all on function public.propose_coordinator_compensation_v15(text,uuid,jsonb) from public,anon;
grant execute on function public.propose_coordinator_compensation_v15(text,uuid,jsonb) to authenticated;

create or replace function public.upsert_event_policy_v14(
  p_event_id text,
  p_policy jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_min_age integer;
  v_max_age integer;
  v_level text;
  v_gender text;
  v_penalty bigint;
  v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(trim(p_event_id),'') = '' then raise exception 'EVENT_REQUIRED'; end if;
  if p_policy is null or jsonb_typeof(p_policy) <> 'object' then
    raise exception 'INVALID_EVENT_POLICY';
  end if;

  select host_id into v_owner
  from public.patogh_events
  where id = p_event_id
  for update;

  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_owner is distinct from v_uid then
    raise exception 'EVENT_POLICY_ACCESS_DENIED';
  end if;
  if not exists (
    select 1 from public.user_roles
    where user_id = v_uid
      and role in ('venue','organizer')
      and status = 'active'
  ) then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;

  v_level := coalesce(p_policy->>'geographic_level','شهری');
  v_gender := coalesce(p_policy->>'gender_policy','عمومی');
  v_min_age := coalesce(nullif(p_policy->>'min_age','')::integer,18);
  v_max_age := coalesce(nullif(p_policy->>'max_age','')::integer,65);
  v_penalty := coalesce(nullif(p_policy->>'no_show_penalty','')::bigint,0);

  if v_level not in ('محلی','شهری','منطقه‌ای','کشوری') then
    raise exception 'INVALID_GEOGRAPHIC_LEVEL';
  end if;
  if v_gender not in ('عمومی','ویژه بانوان','ویژه آقایان','خانوادگی') then
    raise exception 'INVALID_GENDER_POLICY';
  end if;
  if v_gender <> 'عمومی' then
    raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED';
  end if;
  if coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال')
     not in ('بزرگسال','کودک با والد','کودک بدون والد با تحویل امن','خانوادگی','نوجوان و بزرگسال','حرفه‌ای') then
    raise exception 'INVALID_ATTENDANCE_MODE';
  end if;
  if coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال') <> 'بزرگسال' then
    raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED';
  end if;
  if v_min_age < 18 or v_max_age > 120 or v_min_age > v_max_age then
    raise exception 'INVALID_AGE_RANGE';
  end if;
  if v_penalty < 0 then raise exception 'INVALID_NO_SHOW_PENALTY'; end if;
  if v_penalty > 0 then
    raise exception 'NO_SHOW_PENALTY_DISABLED_UNTIL_CONSENT_FLOW';
  end if;

  insert into public.event_policies_v14(
    event_id,owner_id,geographic_level,geographic_label,min_age,max_age,
    gender_policy,attendance_mode,sponsored,sponsor_name,no_show_penalty,updated_at
  ) values (
    p_event_id,coalesce(v_owner,v_uid),v_level,coalesce(p_policy->>'geographic_label',''),
    v_min_age,v_max_age,v_gender,
    coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال'),
    coalesce((p_policy->>'sponsored')::boolean,false),
    coalesce(p_policy->>'sponsor_name',''),v_penalty,now()
  )
  on conflict(event_id) do update set
    geographic_level=excluded.geographic_level,
    geographic_label=excluded.geographic_label,
    min_age=excluded.min_age,
    max_age=excluded.max_age,
    gender_policy=excluded.gender_policy,
    attendance_mode=excluded.attendance_mode,
    sponsored=excluded.sponsored,
    sponsor_name=excluded.sponsor_name,
    no_show_penalty=excluded.no_show_penalty,
    updated_at=now()
  where event_policies_v14.owner_id = v_uid;

  select jsonb_build_object(
    'event_id',event_id,
    'geographic_level',geographic_level,
    'geographic_label',geographic_label,
    'min_age',min_age,
    'max_age',max_age,
    'gender_policy',gender_policy,
    'attendance_mode',attendance_mode,
    'sponsored',sponsored,
    'sponsor_name',sponsor_name,
    'no_show_penalty',no_show_penalty
  ) into v_result
  from public.event_policies_v14
  where event_id=p_event_id;

  if v_result is null then raise exception 'EVENT_POLICY_UPDATE_DENIED'; end if;
  return v_result;
end;
$$;
revoke all on function public.upsert_event_policy_v14(text,jsonb) from public,anon;
grant execute on function public.upsert_event_policy_v14(text,jsonb) to authenticated;

create or replace function public.set_event_staff_v14(
  p_event_id text,
  p_user_id uuid,
  p_staff_role text,
  p_assigned boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_inserted integer := 0;
  v_deleted integer := 0;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_user_id is null then raise exception 'STAFF_USER_REQUIRED'; end if;
  if p_assigned is null then raise exception 'ASSIGNMENT_STATE_REQUIRED'; end if;
  if p_staff_role is null then raise exception 'EVENT_STAFF_ROLE_REQUIRED'; end if;
  if (p_assigned and p_staff_role not in ('manager','coordinator','checkin_only'))
     or (not p_assigned and p_staff_role not in ('manager','coordinator','checkin_only','finance','support')) then
    raise exception 'INVALID_EVENT_STAFF_ROLE';
  end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if not (
    (
      exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_user or exists(
        select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user and o.approved=true
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_user or exists(
        select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user and v.approved=true
      ))
    )
  ) then raise exception 'EVENT_STAFF_MANAGEMENT_FORBIDDEN'; end if;

  if p_assigned then
    if v_event.lifecycle_status in ('completed','archived','cancelled') then
      raise exception 'EVENT_STAFF_ASSIGNMENT_CLOSED';
    end if;
    if not exists (
      select 1 from public.user_roles ur
      join public.coordinator_profiles cp on cp.user_id=ur.user_id
      where ur.user_id=p_user_id and ur.role='coordinator' and ur.status='active'
    ) then raise exception 'ACTIVE_COORDINATOR_REQUIRED'; end if;

    insert into public.event_staff(event_id,user_id,staff_role)
    values(p_event_id,p_user_id,p_staff_role)
    on conflict(event_id,user_id,staff_role) do nothing;
    get diagnostics v_inserted = row_count;

    if v_inserted>0 then
      insert into public.notifications(user_id,title,body,data)
      values(
        p_user_id,'مسئولیت اجرایی جدید',
        'برای همکاری در رویداد «'||v_event.title||'» به‌عنوان نیروی اجرایی تخصیص داده شدی.',
        jsonb_build_object('type','event_staff_assignment','event_id',p_event_id,'staff_role',p_staff_role)
      );
    end if;
  else
    delete from public.event_staff
    where event_id=p_event_id and user_id=p_user_id and staff_role=p_staff_role;
    get diagnostics v_deleted = row_count;
    if v_deleted>0 then
      insert into public.notifications(user_id,title,body,data)
      values(
        p_user_id,'مسئولیت اجرایی پایان یافت',
        'تخصیص شما برای رویداد «'||v_event.title||'» برداشته شد.',
        jsonb_build_object('type','event_staff_removed','event_id',p_event_id,'staff_role',p_staff_role)
      );
    end if;
  end if;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,payload)
  values(
    v_user,p_event_id,
    case when p_assigned then 'event_staff_assigned' else 'event_staff_removed' end,
    jsonb_build_object('user_id',p_user_id,'staff_role',p_staff_role)
  );

  return jsonb_build_object(
    'event_id',p_event_id,'user_id',p_user_id,
    'staff_role',p_staff_role,'assigned',p_assigned
  );
end;
$$;
revoke all on function public.set_event_staff_v14(text,uuid,text,boolean) from public,anon;
grant execute on function public.set_event_staff_v14(text,uuid,text,boolean) to authenticated;

-- D. Participant history now distinguishes full and partial group attendance.
-- ---------------------------------------------------------------------------

create or replace function public.list_my_event_history_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reservations jsonb;
  v_favorites jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id,'venue_id',e.venue_id,'category_id',e.category_id,'title',e.title,'subtitle',e.subtitle,
    'date_label',e.date_label,'time_label',e.time_label,'area',e.area,
    'exact_location_note',case
      when r.status in ('reserved','confirmed')
       and r.payment_status in ('not_required','paid')
       and e.lifecycle_status in ('booking_open','full','in_progress','completed','archived')
       and (e.address_reveal_at is null or e.address_reveal_at<=now())
      then coalesce(nullif(btrim(e.exact_address),''),e.exact_location_note)
      else 'نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود'
    end,
    'price',e.price,'capacity',e.capacity,'reserved_count',e.reserved_count,
    'women_only',e.women_only,'discounted',e.discounted,
    'discount_percent',e.discount_percent,'description',e.description,
    'tags',e.tags,'published',e.published,'lifecycle_status',e.lifecycle_status,
    'reservation_id',r.id,'reservation_status',r.status,
    'payment_status',r.payment_status,'amount',r.amount,
    'checked_in',coalesce(a.checked_in,false),
    'checked_in_count',coalesce(a.checked_in_count,0),
    'attendee_count',coalesce(a.attendee_count,1),
    'self_checked_in',coalesce(a.self_checked_in,false),
    'my_rating_score',er.score,'my_rating_comment',er.comment,
    'my_rating_updated_at',er.updated_at,'reserved_at',r.created_at
  ) order by r.created_at desc),'[]'::jsonb)
  into v_reservations
  from public.reservations r
  join public.patogh_events e on e.id=r.event_id
  left join public.event_ratings_v14 er on er.event_id=r.event_id and er.author_id=v_uid
  left join lateral (
    with roster as (
      select coalesce(r.participant_user_id,r.user_id) as attendee_user_id,null::uuid as dependent_id
      where r.participant_user_id is not null
        or (r.dependent_id is null and not exists(
          select 1 from public.reservation_dependents_v17 rd where rd.reservation_id=r.id
        ))
      union all
      select null::uuid,d.id
      from public.dependents d
      where r.dependent_id=d.id
        and not exists(select 1 from public.reservation_dependents_v17 rd
          where rd.reservation_id=r.id and rd.dependent_id=r.dependent_id)
      union all
      select null::uuid,d.id
      from public.reservation_dependents_v17 rd
      join public.dependents d on d.id=rd.dependent_id
      where rd.reservation_id=r.id and rd.guardian_user_id=r.user_id
    )
    select
      count(*)::integer as attendee_count,
      count(*) filter(where case when exists(
        select 1 from public.event_attendee_checkins_v24 any_ai where any_ai.reservation_id=r.id
      ) then coalesce(ai.checked_in,false) else coalesce(ci.checked_in,false) end)::integer as checked_in_count,
      (count(*)>0 and count(*) filter(where case when exists(
        select 1 from public.event_attendee_checkins_v24 any_ai where any_ai.reservation_id=r.id
      ) then coalesce(ai.checked_in,false) else coalesce(ci.checked_in,false) end)=count(*)) as checked_in,
      coalesce(bool_or(
        roster.attendee_user_id=v_uid and case when exists(
          select 1 from public.event_attendee_checkins_v24 any_ai where any_ai.reservation_id=r.id
        ) then coalesce(ai.checked_in,false) else coalesce(ci.checked_in,false) end
      ),false) as self_checked_in
    from roster
    left join public.event_attendee_checkins_v24 ai
      on ai.reservation_id=r.id
     and (
       (roster.attendee_user_id is not null and ai.attendee_user_id=roster.attendee_user_id)
       or (roster.dependent_id is not null and ai.dependent_id=roster.dependent_id)
     )
    left join public.event_checkins_v14 ci
      on ci.reservation_id=r.id and ci.event_id=r.event_id
  ) a on true
  where r.user_id=v_uid;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id,'category_id',e.category_id,'title',e.title,'subtitle',e.subtitle,
    'date_label',e.date_label,'time_label',e.time_label,'area',e.area,
    'exact_location_note','نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود',
    'price',e.price,'capacity',e.capacity,'reserved_count',e.reserved_count,
    'women_only',e.women_only,'discounted',e.discounted,
    'discount_percent',e.discount_percent,'description',e.description,
    'tags',e.tags,'published',e.published,'lifecycle_status',e.lifecycle_status
  ) order by f.created_at desc),'[]'::jsonb)
  into v_favorites
  from public.favorites f
  join public.patogh_events e on e.id=f.event_id
  where f.user_id=v_uid and e.published=true
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community')<>'private_family';

  return jsonb_build_object('reservations',v_reservations,'favorites',v_favorites);
end;
$$;
revoke all on function public.list_my_event_history_v14() from public,anon;
grant execute on function public.list_my_event_history_v14() to authenticated;

commit;
