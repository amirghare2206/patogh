-- V27 design system and admin-managed home poster support.
-- banner_placements had RLS enabled without policies in earlier bootstrap paths.
-- This migration restores the intended admin write + active-public read model.
begin;

alter table public.banner_placements enable row level security;

drop policy if exists "banner_placements_read" on public.banner_placements;
drop policy if exists "banner_placements_admin_write" on public.banner_placements;
drop policy if exists "banner_placements_read_v27" on public.banner_placements;
create policy "banner_placements_read_v27"
on public.banner_placements for select
using (
  exists (
    select 1 from public.banners b
    where b.id = banner_id and (b.active = true or public.is_admin())
  )
);

drop policy if exists "banner_placements_admin_write_v27" on public.banner_placements;
create policy "banner_placements_admin_write_v27"
on public.banner_placements for all
using (public.is_admin())
with check (public.is_admin());

-- Built-in posters are bundled in the app. asset:// is an internal app asset
-- reference understood by the Flutter banner renderer, not an external URL.
insert into public.banners (
  id,title,subtitle,media_url,action_label,action_type,action_target,
  sponsored,audience_rules,priority,active
) values
  ('00000000-0000-0000-0000-000000000721','رویدادهای شهر همین‌جاست','کافه‌گردی، سفر، بازی، دورهمی و تجربه‌های تازه','asset://assets/banners/01_discover_events.jpg','مشاهده رویدادها','open','events',false,'{"label":"همه کاربران"}'::jsonb,100,true),
  ('00000000-0000-0000-0000-000000000722','دعوت‌نامه و رویدادهای خصوصی','تولد، دورهمی خانوادگی و برنامه‌های اختصاصی','asset://assets/banners/02_private_invites.jpg','ساخت دعوت‌نامه','open','private_events',false,'{"label":"همه کاربران"}'::jsonb,90,true),
  ('00000000-0000-0000-0000-000000000723','استوری و آلبوم خاطرات','لحظه‌های رویداد را ثبت کن و با جمع خودت به اشتراک بگذار','asset://assets/banners/03_memories.jpg','دیدن خاطرات','open','memories',false,'{"label":"همه کاربران"}'::jsonb,80,true),
  ('00000000-0000-0000-0000-000000000724','سورپرایز و گل‌ریزون','برای شادی و حمایت کنار هم باشیم','asset://assets/banners/04_surprise_golrizon.jpg','مشاهده سرویس','open','surprise',false,'{"label":"همه کاربران"}'::jsonb,70,true),
  ('00000000-0000-0000-0000-000000000725','تقویم هوشمند مناسبت‌ها','مناسبت‌های ملی، جهانی، فصلی و شخصی','asset://assets/banners/05_smart_calendar.jpg','دیدن مناسبت‌ها','open','calendar',false,'{"label":"همه کاربران"}'::jsonb,60,true)
on conflict (id) do nothing;

insert into public.banner_placements (banner_id,placement) values
  ('00000000-0000-0000-0000-000000000721','home'),
  ('00000000-0000-0000-0000-000000000722','home'),
  ('00000000-0000-0000-0000-000000000723','home'),
  ('00000000-0000-0000-0000-000000000724','home'),
  ('00000000-0000-0000-0000-000000000725','home')
on conflict do nothing;

commit;
