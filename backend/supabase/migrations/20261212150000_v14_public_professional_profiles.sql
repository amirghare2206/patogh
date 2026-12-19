-- Patogh V14 Phase 4: public professional profile presentation.
-- This RPC exposes an explicit allow-list only after the professional role is active.
-- It does not expose private evidence, legal identifiers, direct contact phone,
-- or the full venue address. Apply to Staging only after backup/schema review.

begin;

create or replace function public.get_public_professional_profile_v14(
  p_user_id uuid,
  p_role text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_profile jsonb;
begin
  if p_user_id is null or p_role not in ('venue','coordinator','organizer') then
    return null;
  end if;

  if not exists (
    select 1
    from public.user_roles ur
    where ur.user_id = p_user_id
      and ur.role = p_role
      and ur.status = 'active'
  ) then
    return null;
  end if;

  if p_role = 'venue' then
    select jsonb_build_object(
      'role', 'venue',
      'business_type', vp.business_type,
      'business_name', vp.business_name,
      'description', vp.description,
      'province', vp.province,
      'city', vp.city,
      'capacity', vp.capacity,
      'amenities', to_jsonb(vp.amenities),
      'service_tags', to_jsonb(vp.service_tags),
      'public_image_paths', to_jsonb(vp.public_image_paths),
      'website', vp.website
    ) into v_profile
    from public.venue_profiles vp
    where vp.user_id = p_user_id;
  elsif p_role = 'coordinator' then
    select jsonb_build_object(
      'role', 'coordinator',
      'display_name', cp.display_name,
      'bio', cp.bio,
      'specialties', to_jsonb(cp.specialties),
      'experience_years', cp.experience_years,
      'portfolio_urls', to_jsonb(cp.portfolio_urls),
      'service_areas', to_jsonb(cp.service_areas),
      'languages', to_jsonb(cp.languages)
    ) into v_profile
    from public.coordinator_profiles cp
    where cp.user_id = p_user_id;
  else
    select jsonb_build_object(
      'role', 'organizer',
      'entity_type', op.entity_type,
      'display_name', op.display_name,
      'description', op.description,
      'experience_years', op.experience_years,
      'portfolio_urls', to_jsonb(op.portfolio_urls),
      'team_size', op.team_size,
      'service_areas', to_jsonb(op.service_areas)
    ) into v_profile
    from public.organizer_profiles op
    where op.user_id = p_user_id;
  end if;

  return v_profile;
end;
$$;

revoke all on function public.get_public_professional_profile_v14(uuid,text)
  from public;
grant execute on function public.get_public_professional_profile_v14(uuid,text)
  to anon, authenticated;

comment on function public.get_public_professional_profile_v14(uuid,text) is
  'Returns an allow-listed public profile only for an active professional role; excludes private documents, legal identifiers, phone and exact venue address.';

commit;
