-- Patogh V14 Batch 3 / Part B: sponsorship and enterprise operations.
-- Apply after 20261214180000_v14_clubs_conferences.sql on Staging only.
begin;

alter table public.organizations
  add column if not exists owner_user_id uuid references auth.users(id) on delete set null,
  add column if not exists updated_at timestamptz not null default now();

alter table public.organization_budgets
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.corporate_proposals
  add column if not exists proposer_user_id uuid references auth.users(id) on delete set null,
  add column if not exists updated_at timestamptz not null default now();

alter table public.event_sponsorships
  add column if not exists created_by uuid references auth.users(id) on delete set null,
  add column if not exists updated_at timestamptz not null default now();

create table if not exists public.organization_member_invites_v14 (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  invited_user_id uuid not null references auth.users(id) on delete cascade,
  invited_by uuid not null references auth.users(id) on delete restrict,
  member_role text not null default 'employee' check (member_role='employee'),
  status text not null default 'pending' check (status in ('pending','accepted','declined','revoked')),
  created_at timestamptz not null default now(),
  responded_at timestamptz
);
create unique index if not exists organization_member_invites_pending_v14_idx
  on public.organization_member_invites_v14(organization_id,invited_user_id)
  where status='pending';

create index if not exists organization_members_user_active_v14_idx
  on public.organization_members(user_id,active,organization_id);
create index if not exists organization_budgets_org_period_v14_idx
  on public.organization_budgets(organization_id,period_start,period_end);
create index if not exists corporate_requests_status_created_v14_idx
  on public.corporate_requests(status,created_at desc);
create index if not exists corporate_proposals_request_status_v14_idx
  on public.corporate_proposals(request_id,status,created_at desc);
create index if not exists event_sponsorships_event_active_v14_idx
  on public.event_sponsorships(event_id,active,created_at desc);
create index if not exists sponsored_invitations_user_status_v14_idx
  on public.sponsored_invitations(user_id,status,created_at desc);

alter table public.organizations enable row level security;
alter table public.organization_members enable row level security;
alter table public.organization_budgets enable row level security;
alter table public.employee_credits enable row level security;
alter table public.corporate_requests enable row level security;
alter table public.corporate_proposals enable row level security;
alter table public.organization_invoices enable row level security;
alter table public.sponsors enable row level security;
alter table public.event_sponsorships enable row level security;
alter table public.sponsored_invitations enable row level security;
alter table public.organization_member_invites_v14 enable row level security;

drop policy if exists sponsorship_read on public.event_sponsorships;
drop policy if exists sponsored_invites_self on public.sponsored_invitations;
drop policy if exists organizations_member_read_v14 on public.organizations;
drop policy if exists organization_members_self_read_v14 on public.organization_members;
drop policy if exists corporate_requests_member_read_v14 on public.corporate_requests;
drop policy if exists corporate_proposals_related_read_v14 on public.corporate_proposals;
drop policy if exists sponsorship_related_read_v14 on public.event_sponsorships;

revoke all on public.organizations, public.organization_members,
  public.organization_budgets, public.employee_credits,
  public.corporate_requests, public.corporate_proposals,
  public.organization_invoices, public.sponsors,
  public.event_sponsorships, public.sponsored_invitations,
  public.organization_member_invites_v14
  from public, anon, authenticated;

create or replace function public.list_my_organizations_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',o.id,'name',o.name,'organization_type',o.organization_type,
    'registration_no',o.registration_no,'city',o.city,'verified',o.verified,
    'member_role',coalesce(om.role,'owner'),
    'employee_count',(
      select count(*)::integer from public.organization_members x
      where x.organization_id=o.id and x.active=true and x.role='employee'
    ),
    'budget_total',coalesce((
      select sum(b.total_amount)::bigint from public.organization_budgets b
      where b.organization_id=o.id
        and (b.period_start is null or b.period_start<=current_date)
        and (b.period_end is null or b.period_end>=current_date)
    ),0),
    'budget_allocated',coalesce((
      select sum(b.used_amount)::bigint from public.organization_budgets b
      where b.organization_id=o.id
        and (b.period_start is null or b.period_start<=current_date)
        and (b.period_end is null or b.period_end>=current_date)
    ),0)
  )
  from public.organizations o
  left join public.organization_members om
    on om.organization_id=o.id and om.user_id=v_uid and om.active=true
  where o.owner_user_id=v_uid or om.user_id=v_uid
  order by o.created_at desc;
end;
$$;

create or replace function public.create_organization_v14(
  p_name text,
  p_organization_type text,
  p_registration_no text,
  p_city text
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 160 then raise exception 'INVALID_ORGANIZATION_NAME'; end if;
  if coalesce(p_organization_type,'company') not in ('company','factory','school','university','ngo','government','other') then
    raise exception 'INVALID_ORGANIZATION_TYPE';
  end if;
  insert into public.organizations(
    name,organization_type,registration_no,city,verified,owner_user_id,updated_at
  ) values (
    trim(p_name),coalesce(p_organization_type,'company'),
    nullif(trim(coalesce(p_registration_no,'')),''),nullif(trim(coalesce(p_city,'')),''),
    false,v_uid,now()
  ) returning id into v_id;
  insert into public.organization_members(organization_id,user_id,role,active)
    values(v_id,v_uid,'owner',true)
    on conflict(organization_id,user_id) do update set role='owner',active=true;
  return v_id;
end;
$$;

create or replace function public.create_organization_budget_v14(
  p_organization_id uuid,
  p_title text,
  p_total_amount bigint,
  p_period_start date,
  p_period_end date,
  p_rules jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid and m.active=true
      and m.role in ('owner','hr','finance')
  ) then raise exception 'ORGANIZATION_BUDGET_PERMISSION_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 120 then raise exception 'INVALID_BUDGET_TITLE'; end if;
  if p_total_amount < 0 or p_total_amount > 100000000000000 then raise exception 'INVALID_BUDGET_AMOUNT'; end if;
  if p_period_start is not null and p_period_end is not null and p_period_end<p_period_start then
    raise exception 'INVALID_BUDGET_PERIOD';
  end if;
  insert into public.organization_budgets(
    organization_id,title,period_start,period_end,total_amount,used_amount,rules
  ) values (
    p_organization_id,trim(p_title),p_period_start,p_period_end,p_total_amount,0,
    coalesce(p_rules,'{}'::jsonb)
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.create_corporate_request_v14(
  p_organization_id uuid,
  p_title text,
  p_event_type text,
  p_city text,
  p_people_count integer,
  p_budget bigint,
  p_preferred_date timestamptz,
  p_catering_required boolean,
  p_private_space boolean,
  p_requirements jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid and m.active=true
      and m.role in ('owner','hr','manager')
  ) then raise exception 'CORPORATE_REQUEST_PERMISSION_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 3 and 160 then raise exception 'INVALID_REQUEST_TITLE'; end if;
  if p_people_count not between 1 and 100000 then raise exception 'INVALID_PEOPLE_COUNT'; end if;
  if p_budget is not null and p_budget<0 then raise exception 'INVALID_CORPORATE_BUDGET'; end if;
  if p_requirements is not null and jsonb_typeof(p_requirements)<>'object' then raise exception 'INVALID_REQUIREMENTS'; end if;
  insert into public.corporate_requests(
    organization_id,created_by,title,event_type,city,people_count,budget,
    preferred_date,catering_required,private_space,requirements,status
  ) values (
    p_organization_id,v_uid,trim(p_title),nullif(trim(coalesce(p_event_type,'')),''),
    nullif(trim(coalesce(p_city,'')),''),p_people_count,p_budget,p_preferred_date,
    coalesce(p_catering_required,false),coalesce(p_private_space,false),
    coalesce(p_requirements,'{}'::jsonb),'open'
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.list_corporate_requests_v14(p_organization_id uuid default null)
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_provider boolean;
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
    'can_decide',public.is_admin() or exists(
      select 1 from public.organization_members m
      where m.organization_id=r.organization_id and m.user_id=v_uid
        and m.active=true and m.role in ('owner','hr','manager')
    ),
    'proposal_count',(
      select count(*)::integer from public.corporate_proposals p where p.request_id=r.id
    ),'created_at',r.created_at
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

create or replace function public.create_corporate_proposal_v14(
  p_request_id uuid,
  p_proposer_type text,
  p_proposer_ref uuid,
  p_total_price bigint,
  p_proposal jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_total_price<0 then raise exception 'INVALID_PROPOSAL_PRICE'; end if;
  if p_proposer_type='venue' then
    if not exists(select 1 from public.venues v where v.id=p_proposer_ref and v.owner_id=v_uid and v.approved=true) then
      raise exception 'APPROVED_OWNED_VENUE_REQUIRED';
    end if;
    if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active') then
      raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
    end if;
  elsif p_proposer_type='organizer' then
    if not exists(select 1 from public.organizers o where o.id=p_proposer_ref and o.owner_id=v_uid and o.approved=true) then
      raise exception 'APPROVED_OWNED_ORGANIZER_REQUIRED';
    end if;
    if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active') then
      raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
    end if;
  else
    raise exception 'INVALID_PROPOSER_TYPE';
  end if;
  if not exists(select 1 from public.corporate_requests r where r.id=p_request_id and r.status in ('open','collecting')) then
    raise exception 'CORPORATE_REQUEST_NOT_OPEN';
  end if;
  if p_proposal is not null and jsonb_typeof(p_proposal)<>'object' then raise exception 'INVALID_PROPOSAL'; end if;
  insert into public.corporate_proposals(
    request_id,proposer_type,proposer_ref,proposer_user_id,total_price,proposal,status,updated_at
  ) values (
    p_request_id,p_proposer_type,p_proposer_ref,v_uid,p_total_price,
    coalesce(p_proposal,'{}'::jsonb),'submitted',now()
  ) returning id into v_id;
  update public.corporate_requests set status='collecting' where id=p_request_id and status='open';
  return v_id;
end;
$$;

create or replace function public.list_corporate_proposals_v14(p_request_id uuid)
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.corporate_requests r
    where r.id=p_request_id and (
      public.is_admin()
      or exists(select 1 from public.organization_members m
        where m.organization_id=r.organization_id and m.user_id=v_uid and m.active=true)
      or exists(select 1 from public.corporate_proposals p
        where p.request_id=r.id and p.proposer_user_id=v_uid)
      or exists(select 1 from public.user_roles ur
        where ur.user_id=v_uid and ur.role in ('venue','organizer') and ur.status='active')
    )
  ) then raise exception 'PROPOSAL_ACCESS_DENIED'; end if;
  return query
  select jsonb_build_object(
    'id',p.id,'request_id',p.request_id,'proposer_type',p.proposer_type,
    'proposer_ref',p.proposer_ref,'total_price',p.total_price,
    'proposal',p.proposal,'status',p.status,'created_at',p.created_at
  )
  from public.corporate_proposals p
  where p.request_id=p_request_id
    and (
      public.is_admin()
      or exists(select 1 from public.corporate_requests r
        join public.organization_members m on m.organization_id=r.organization_id
        where r.id=p_request_id and m.user_id=v_uid and m.active=true)
      or p.proposer_user_id=v_uid
    )
  order by p.created_at desc;
end;
$$;

create or replace function public.decide_corporate_proposal_v14(
  p_proposal_id uuid,
  p_decision text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_proposal public.corporate_proposals%rowtype;
  v_request public.corporate_requests%rowtype; v_invoice uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_decision is null or p_decision not in ('shortlisted','accepted','rejected') then raise exception 'INVALID_PROPOSAL_DECISION'; end if;
  select * into v_proposal from public.corporate_proposals where id=p_proposal_id for update;
  if not found then raise exception 'PROPOSAL_NOT_FOUND'; end if;
  select * into v_request from public.corporate_requests where id=v_proposal.request_id for update;
  if not public.is_admin() and not exists(
    select 1 from public.organization_members m
    where m.organization_id=v_request.organization_id and m.user_id=v_uid
      and m.active=true and m.role in ('owner','hr','manager')
  ) then raise exception 'PROPOSAL_DECISION_FORBIDDEN'; end if;
  if v_request.status not in ('open','collecting','selected') then raise exception 'CORPORATE_REQUEST_CLOSED'; end if;
  if p_decision='accepted' and exists(
    select 1 from public.corporate_proposals p
    where p.request_id=v_request.id and p.status='accepted' and p.id<>p_proposal_id
  ) then raise exception 'ANOTHER_PROPOSAL_ALREADY_ACCEPTED'; end if;
  update public.corporate_proposals set status=p_decision,updated_at=now() where id=p_proposal_id;
  if p_decision='accepted' then
    update public.corporate_requests set status='selected' where id=v_request.id;
    select id into v_invoice from public.organization_invoices
      where corporate_request_id=v_request.id
        and invoice_data->>'proposal_id'=v_proposal.id::text
      order by created_at desc limit 1;
    if v_invoice is null then
      insert into public.organization_invoices(
        organization_id,corporate_request_id,amount,status,invoice_data
      ) values (
        v_request.organization_id,v_request.id,v_proposal.total_price,'draft',
        jsonb_build_object('proposal_id',v_proposal.id,'note','پیش‌فاکتور؛ پرداخت هنوز جداگانه تأیید نشده است.')
      ) returning id into v_invoice;
    end if;
  end if;
  return jsonb_build_object('status',p_decision,'invoice_id',v_invoice);
end;
$$;

create or replace function public.grant_employee_credit_v14(
  p_organization_id uuid,
  p_employee_user_id uuid,
  p_amount bigint,
  p_expires_at timestamptz,
  p_rules jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_budget public.organization_budgets%rowtype; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_amount<=0 or p_amount>10000000000 then raise exception 'INVALID_CREDIT_AMOUNT'; end if;
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid and m.active=true
      and m.role in ('owner','hr','finance')
  ) then raise exception 'CREDIT_GRANT_PERMISSION_REQUIRED'; end if;
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=p_employee_user_id
      and m.active=true and m.role='employee'
  ) then raise exception 'ACTIVE_ORGANIZATION_EMPLOYEE_REQUIRED'; end if;
  select * into v_budget from public.organization_budgets b
    where b.organization_id=p_organization_id
      and (b.period_start is null or b.period_start<=current_date)
      and (b.period_end is null or b.period_end>=current_date)
    order by b.period_start desc nulls last,b.created_at desc
    limit 1 for update;
  if not found then raise exception 'ACTIVE_ORGANIZATION_BUDGET_REQUIRED'; end if;
  if v_budget.used_amount+p_amount>v_budget.total_amount then raise exception 'ORGANIZATION_BUDGET_EXCEEDED'; end if;
  insert into public.employee_credits(
    organization_id,user_id,budget_id,granted_amount,used_amount,expires_at,rules
  ) values (
    p_organization_id,p_employee_user_id,v_budget.id,p_amount,0,p_expires_at,coalesce(p_rules,'{}'::jsonb)
  ) returning id into v_id;
  update public.organization_budgets set used_amount=used_amount+p_amount where id=v_budget.id;
  return v_id;
end;
$$;

create or replace function public.list_my_employee_credits_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',c.id,'organization_id',c.organization_id,'organization_name',o.name,
    'granted_amount',c.granted_amount,'used_amount',c.used_amount,
    'remaining_amount',greatest(0,c.granted_amount-c.used_amount),
    'expires_at',c.expires_at,'rules',c.rules
  )
  from public.employee_credits c
  join public.organizations o on o.id=c.organization_id
  where c.user_id=v_uid and (c.expires_at is null or c.expires_at>now())
  order by c.expires_at nulls last;
end;
$$;

create or replace function public.invite_organization_employee_v14(
  p_organization_id uuid,
  p_employee_user_id uuid
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_name text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid
      and m.active=true and m.role in ('owner','hr')
  ) then raise exception 'ORGANIZATION_INVITE_PERMISSION_REQUIRED'; end if;
  if p_employee_user_id is null or p_employee_user_id=v_uid then raise exception 'INVALID_EMPLOYEE_TARGET'; end if;
  if exists(select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=p_employee_user_id and m.active=true) then
    raise exception 'USER_ALREADY_ORGANIZATION_MEMBER';
  end if;
  select name into v_name from public.organizations where id=p_organization_id;
  insert into public.organization_member_invites_v14(
    organization_id,invited_user_id,invited_by,member_role,status
  ) values(p_organization_id,p_employee_user_id,v_uid,'employee','pending')
  on conflict (organization_id,invited_user_id) where status='pending'
  do update set invited_by=excluded.invited_by,created_at=now()
  returning id into v_id;
  insert into public.notifications(user_id,title,body,data)
  values(
    p_employee_user_id,'دعوت همکاری سازمانی',
    'برای عضویت کارمندی در سازمان «'||coalesce(v_name,'سازمان')||'» دعوت شده‌ای.',
    jsonb_build_object('type','organization_invite','invite_id',v_id,'organization_id',p_organization_id)
  );
  return v_id;
end;
$$;

create or replace function public.list_my_organization_invites_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',i.id,'organization_id',i.organization_id,'organization_name',o.name,
    'invited_by',i.invited_by,'status',i.status,'created_at',i.created_at
  )
  from public.organization_member_invites_v14 i
  join public.organizations o on o.id=i.organization_id
  where i.invited_user_id=v_uid and i.status='pending'
  order by i.created_at desc;
end;
$$;

create or replace function public.respond_organization_invite_v14(
  p_invite_id uuid,
  p_response text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_invite public.organization_member_invites_v14%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_response is null or p_response not in ('accepted','declined') then raise exception 'INVALID_ORGANIZATION_INVITE_RESPONSE'; end if;
  select * into v_invite from public.organization_member_invites_v14
    where id=p_invite_id and invited_user_id=v_uid and status='pending' for update;
  if not found then raise exception 'ORGANIZATION_INVITE_NOT_FOUND'; end if;
  update public.organization_member_invites_v14
    set status=p_response,responded_at=now() where id=p_invite_id;
  if p_response='accepted' then
    insert into public.organization_members(organization_id,user_id,role,active)
      values(v_invite.organization_id,v_uid,'employee',true)
      on conflict(organization_id,user_id) do update set role='employee',active=true;
  end if;
  return jsonb_build_object('status',p_response,'organization_id',v_invite.organization_id);
end;
$$;

create or replace function public.list_my_provider_entities_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object('id',v.id,'type','venue','name',v.name,'city',v.city)
  from public.venues v
  where v.owner_id=v_uid and v.approved=true
    and exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
  union all
  select jsonb_build_object('id',o.id,'type','organizer','name',o.name,'city',null)
  from public.organizers o
  where o.owner_id=v_uid and o.approved=true
    and exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active');
end;
$$;

create or replace function public.list_sponsorship_eligible_events_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object('id',e.id,'title',e.title,'date_label',e.date_label,'city',e.area,'capacity',e.capacity)
  from public.patogh_events e
  where e.published=true and (e.host_id=v_uid or public.is_admin())
  order by e.created_at desc;
end;
$$;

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
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_sponsor_id uuid; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and (e.host_id=v_uid or public.is_admin())) then
    raise exception 'EVENT_SPONSORSHIP_OWNER_REQUIRED';
  end if;
  if length(trim(coalesce(p_sponsor_name,''))) not between 2 and 160 then raise exception 'INVALID_SPONSOR_NAME'; end if;
  if p_sponsor_type not in ('person','company','organization','factory','brand','charity') then raise exception 'INVALID_SPONSOR_TYPE'; end if;
  if p_coverage_type not in ('full','partial','seat_based','catering_only') then raise exception 'INVALID_COVERAGE_TYPE'; end if;
  if coalesce(p_sponsored_amount,0)<0 or coalesce(p_seat_unit_cost,0)<0 then raise exception 'INVALID_SPONSOR_AMOUNT'; end if;
  if p_organization_id is not null and not exists(
    select 1 from public.organization_members m
    where m.organization_id=p_organization_id and m.user_id=v_uid and m.active=true
      and m.role in ('owner','finance','manager')
  ) then raise exception 'SPONSOR_ORGANIZATION_ACCESS_DENIED'; end if;
  insert into public.sponsors(owner_user_id,organization_id,sponsor_type,display_name,verified)
  values(v_uid,p_organization_id,p_sponsor_type,trim(p_sponsor_name),false)
  returning id into v_sponsor_id;
  insert into public.event_sponsorships(
    event_id,sponsor_id,purpose,coverage_type,sponsored_amount,seat_unit_cost,
    disclosure_text,active,created_by,updated_at
  ) values (
    p_event_id,v_sponsor_id,trim(coalesce(p_purpose,'')),p_coverage_type,
    nullif(p_sponsored_amount,0),nullif(p_seat_unit_cost,0),
    nullif(trim(coalesce(p_disclosure_text,'')),''),true,v_uid,now()
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.list_my_sponsorships_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',es.id,'event_id',es.event_id,'event_title',e.title,
    'sponsor_id',s.id,'sponsor_name',s.display_name,'sponsor_type',s.sponsor_type,
    'organization_id',s.organization_id,'purpose',es.purpose,
    'coverage_type',es.coverage_type,'sponsored_amount',es.sponsored_amount,
    'seat_unit_cost',es.seat_unit_cost,'disclosure_text',es.disclosure_text,
    'active',es.active,
    'invited_count',(select count(*)::integer from public.sponsored_invitations si where si.sponsorship_id=es.id),
    'accepted_count',(select count(*)::integer from public.sponsored_invitations si where si.sponsorship_id=es.id and si.status='accepted'),
    'created_at',es.created_at
  )
  from public.event_sponsorships es
  join public.sponsors s on s.id=es.sponsor_id
  join public.patogh_events e on e.id=es.event_id
  where s.owner_user_id=v_uid or es.created_by=v_uid or e.host_id=v_uid
    or public.is_admin()
    or (s.organization_id is not null and exists(
      select 1 from public.organization_members m
      where m.organization_id=s.organization_id and m.user_id=v_uid and m.active=true
    ))
  order by es.created_at desc;
end;
$$;

create or replace function public.invite_sponsored_user_v14(
  p_sponsorship_id uuid,
  p_user_id uuid,
  p_score integer default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_s public.event_sponsorships%rowtype;
  v_sponsor public.sponsors%rowtype; v_event public.patogh_events%rowtype;
  v_registered integer; v_pending integer; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_s from public.event_sponsorships where id=p_sponsorship_id and active=true for update;
  if not found then raise exception 'SPONSORSHIP_NOT_ACTIVE'; end if;
  select * into v_sponsor from public.sponsors where id=v_s.sponsor_id;
  select * into v_event from public.patogh_events where id=v_s.event_id;
  if not (
    public.is_admin()
    or v_uid=v_s.created_by
    or v_uid=v_sponsor.owner_user_id
    or v_uid=v_event.host_id
    or (v_sponsor.organization_id is not null and exists(
      select 1 from public.organization_members m
      where m.organization_id=v_sponsor.organization_id and m.user_id=v_uid
        and m.active=true and m.role in ('owner','finance','manager')
    ))
  ) then
    raise exception 'SPONSOR_INVITE_FORBIDDEN';
  end if;
  select count(*)::integer into v_registered from public.reservations r
    where r.event_id=v_event.id and r.status in ('reserved','confirmed');
  v_registered := v_registered + (
    select count(*)::integer from public.conference_registrations cr
    where cr.event_id=v_event.id and cr.registration_status='active'
  );
  select count(*)::integer into v_pending from public.sponsored_invitations i
    where i.sponsorship_id=p_sponsorship_id and i.status in ('sent','viewed','accepted');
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

create or replace function public.list_my_sponsored_invitations_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id',i.id,'sponsorship_id',i.sponsorship_id,'event_id',e.id,
    'event_title',e.title,'sponsor_name',s.display_name,'status',i.status,
    'sent_at',i.sent_at,'responded_at',i.responded_at
  )
  from public.sponsored_invitations i
  join public.event_sponsorships es on es.id=i.sponsorship_id
  join public.sponsors s on s.id=es.sponsor_id
  join public.patogh_events e on e.id=es.event_id
  where i.user_id=v_uid order by i.sent_at desc;
end;
$$;

create or replace function public.respond_sponsored_invitation_v14(
  p_invitation_id uuid,
  p_response text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_i public.sponsored_invitations%rowtype;
  v_s public.event_sponsorships%rowtype; v_e public.patogh_events%rowtype; v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_response is null or p_response not in ('accepted','declined') then raise exception 'INVALID_INVITATION_RESPONSE'; end if;
  select * into v_i from public.sponsored_invitations
    where id=p_invitation_id and user_id=v_uid for update;
  if not found then raise exception 'SPONSORED_INVITATION_NOT_FOUND'; end if;
  if v_i.status not in ('sent','viewed') then raise exception 'SPONSORED_INVITATION_ALREADY_PROCESSED'; end if;
  if p_response='accepted' then
    select * into v_s from public.event_sponsorships where id=v_i.sponsorship_id;
    select * into v_e from public.patogh_events where id=v_s.event_id for update;
    select count(*)::integer into v_count from public.reservations r
      where r.event_id=v_e.id and r.status in ('reserved','confirmed');
    v_count := v_count + (
      select count(*)::integer from public.conference_registrations cr
      where cr.event_id=v_e.id and cr.registration_status='active'
    );
    v_count := v_count + (
      select count(*)::integer
      from public.sponsored_invitations si
      join public.event_sponsorships es on es.id=si.sponsorship_id
      where es.event_id=v_e.id and si.status='accepted'
    );
    if v_count>=v_e.capacity then
      update public.sponsored_invitations set status='stopped_capacity_full',responded_at=now() where id=v_i.id;
      return jsonb_build_object('status','stopped_capacity_full','reservation_created',false);
    end if;
  end if;
  update public.sponsored_invitations set status=p_response,responded_at=now() where id=v_i.id;
  return jsonb_build_object('status',p_response,'reservation_created',false,
    'message','پذیرش دعوت به‌تنهایی رزرو صندلی نیست؛ رزرو رویداد باید جداگانه انجام شود.');
end;
$$;

revoke all on function public.list_my_organizations_v14() from public, anon;
revoke all on function public.invite_organization_employee_v14(uuid,uuid) from public, anon;
revoke all on function public.list_my_organization_invites_v14() from public, anon;
revoke all on function public.respond_organization_invite_v14(uuid,text) from public, anon;
revoke all on function public.create_organization_v14(text,text,text,text) from public, anon;
revoke all on function public.create_organization_budget_v14(uuid,text,bigint,date,date,jsonb) from public, anon;
revoke all on function public.create_corporate_request_v14(uuid,text,text,text,integer,bigint,timestamptz,boolean,boolean,jsonb) from public, anon;
revoke all on function public.list_corporate_requests_v14(uuid) from public, anon;
revoke all on function public.create_corporate_proposal_v14(uuid,text,uuid,bigint,jsonb) from public, anon;
revoke all on function public.list_corporate_proposals_v14(uuid) from public, anon;
revoke all on function public.decide_corporate_proposal_v14(uuid,text) from public, anon;
revoke all on function public.grant_employee_credit_v14(uuid,uuid,bigint,timestamptz,jsonb) from public, anon;
revoke all on function public.list_my_employee_credits_v14() from public, anon;
revoke all on function public.list_my_provider_entities_v14() from public, anon;
revoke all on function public.list_sponsorship_eligible_events_v14() from public, anon;
revoke all on function public.create_event_sponsorship_v14(text,text,text,uuid,text,text,bigint,bigint,text) from public, anon;
revoke all on function public.list_my_sponsorships_v14() from public, anon;
revoke all on function public.invite_sponsored_user_v14(uuid,uuid,integer) from public, anon;
revoke all on function public.list_my_sponsored_invitations_v14() from public, anon;
revoke all on function public.respond_sponsored_invitation_v14(uuid,text) from public, anon;

grant execute on function public.list_my_organizations_v14() to authenticated;
grant execute on function public.invite_organization_employee_v14(uuid,uuid) to authenticated;
grant execute on function public.list_my_organization_invites_v14() to authenticated;
grant execute on function public.respond_organization_invite_v14(uuid,text) to authenticated;
grant execute on function public.create_organization_v14(text,text,text,text) to authenticated;
grant execute on function public.create_organization_budget_v14(uuid,text,bigint,date,date,jsonb) to authenticated;
grant execute on function public.create_corporate_request_v14(uuid,text,text,text,integer,bigint,timestamptz,boolean,boolean,jsonb) to authenticated;
grant execute on function public.list_corporate_requests_v14(uuid) to authenticated;
grant execute on function public.create_corporate_proposal_v14(uuid,text,uuid,bigint,jsonb) to authenticated;
grant execute on function public.list_corporate_proposals_v14(uuid) to authenticated;
grant execute on function public.decide_corporate_proposal_v14(uuid,text) to authenticated;
grant execute on function public.grant_employee_credit_v14(uuid,uuid,bigint,timestamptz,jsonb) to authenticated;
grant execute on function public.list_my_employee_credits_v14() to authenticated;
grant execute on function public.list_my_provider_entities_v14() to authenticated;
grant execute on function public.list_sponsorship_eligible_events_v14() to authenticated;
grant execute on function public.create_event_sponsorship_v14(text,text,text,uuid,text,text,bigint,bigint,text) to authenticated;
grant execute on function public.list_my_sponsorships_v14() to authenticated;
grant execute on function public.invite_sponsored_user_v14(uuid,uuid,integer) to authenticated;
grant execute on function public.list_my_sponsored_invitations_v14() to authenticated;
grant execute on function public.respond_sponsored_invitation_v14(uuid,text) to authenticated;

commit;
