-- PATOGH V26: close pre-Staging gaps in cross-role realtime and legacy proposal notifications.
-- Apply after V25. This migration does not enable any payment or demo-only module.
begin;

-- Keep sensitive tables RPC-only; publish only a non-sensitive module pulse.
-- Existing V25 touch_module_sync_pulse_v14 already accepts these module keys.
do $$
declare v_row record;
begin
  for v_row in
    select * from (values
      ('moderation_reports','social'),
      ('corporate_requests','enterprise'),
      ('corporate_proposals','enterprise'),
      ('organizations','enterprise'),
      ('organization_members','enterprise'),
      ('sponsors','sponsorship'),
      ('event_sponsorships','sponsorship'),
      ('sponsored_invitations','sponsorship'),
      ('organization_invoices','enterprise'),
      ('admin_enterprise_holds_v23','enterprise'),
      ('admin_enterprise_reviews_v23','enterprise')
    ) as module_tables(table_name,module_key)
  loop
    if to_regclass(format('public.%I',v_row.table_name)) is not null then
      execute format('drop trigger if exists %I on public.%I',
        'trg_sync_pulse_v26_'||v_row.table_name,v_row.table_name);
      execute format(
        'create trigger %I after insert or update or delete on public.%I for each statement execute function public.touch_module_sync_pulse_v14(%L)',
        'trg_sync_pulse_v26_'||v_row.table_name,v_row.table_name,v_row.module_key
      );
    end if;
  end loop;
end $$;

-- Legacy proposals may predate proposer_user_id. Resolve the original entity owner
-- on status change so the proposal's owner still receives the decision notification.
create or replace function public.notify_legacy_corporate_proposal_owner_v26()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_recipient uuid;
  v_request_title text;
begin
  if old.status is not distinct from new.status or new.proposer_user_id is not null then
    return new;
  end if;

  if new.proposer_type='venue' then
    select v.owner_id into v_recipient
    from public.venues v where v.id=new.proposer_ref;
  elsif new.proposer_type='organizer' then
    select o.owner_id into v_recipient
    from public.organizers o where o.id=new.proposer_ref;
  end if;

  if v_recipient is null then return new; end if;

  select cr.title into v_request_title
  from public.corporate_requests cr where cr.id=new.request_id;

  insert into public.notifications(user_id,title,body,data)
  values(
    v_recipient,
    case new.status
      when 'accepted' then 'پیشنهاد شما پذیرفته شد'
      when 'shortlisted' then 'پیشنهاد شما در فهرست نهایی قرار گرفت'
      when 'rejected' then 'پیشنهاد شما رد شد'
      else 'وضعیت پیشنهاد شما تغییر کرد'
    end,
    'وضعیت پیشنهاد شما برای درخواست «'||coalesce(v_request_title,'درخواست سازمانی')||'» تغییر کرد.',
    jsonb_build_object(
      'type','corporate_proposal_decision',
      'request_id',new.request_id,
      'proposal_id',new.id,
      'decision',new.status,
      'legacy_owner_resolution',true
    )
  );
  return new;
end;
$$;
revoke all on function public.notify_legacy_corporate_proposal_owner_v26() from public,anon,authenticated;
drop trigger if exists trg_notify_legacy_corporate_proposal_owner_v26 on public.corporate_proposals;
create trigger trg_notify_legacy_corporate_proposal_owner_v26
after update of status on public.corporate_proposals
for each row execute function public.notify_legacy_corporate_proposal_owner_v26();

commit;
