# گزارش کنترل کیفیت پاتوق V14 — مراحل ۹ و ۱۰

تاریخ: ۱۵ دسامبر ۲۰۲۶  
مبنای بررسی: سورس Batch 4 ارسالی کاربر + اصلاحات مرحله ۹/۱۰ در همین تحویل  
وضعیت: **کنترل‌های ایستای سورس موفق؛ آزمون Runtime/Staging هنوز انجام نشده است.**

## کنترل‌های ایستای اجراشده

| کنترل | نتیجه |
|---|---:|
| `preflight_v14_working.py` | موفق؛ کنترل‌های اصلی Snapshot |
| `preflight_v14_phase5_10.py` | 73/73 |
| `preflight_v14_batch1.py` | 100/100 |
| `preflight_v14_batch2.py` | 74/74 |
| `preflight_v14_batch3.py` | 179/179 |
| `preflight_v14_batch4.py` | 129/129 |
| `preflight_v14_phase9_10.py` | 121/121 |
| `preflight_v14_participant.py` | 45/45 |

کنترل تکمیلی این مرحله، تطابق کلیدهای ماژول بین Triggerها، محدودیت جدول pulse، تابع Trigger و نگاشت refresh در AppState را نیز بررسی می‌کند؛ کلیدهای `event_operations`، `event_feed` و `event_engagement` در Trigger، constraint، تابع pulse و نگاشت AppState ثبت شده‌اند.
| `preflight_market_readiness_v14.py` | 28/28 |
| `preflight_calendar_v14.py` | 33/33 |
| `preflight_memorial_v14.py` | 28/28 |
| `audit_v14_security.py` | صفر یافته مسدودکننده |

نتیجه ممیزی امنیتی ایستا: ۲۳۲ تعریف `SECURITY DEFINER` با `search_path` ثابت، ۱۳۸ نام RPC منطبق با تعریف SQL، ۱۴۸ جدول دارای RLS و ۳۲ جدول بدون Policy صریح که deny-by-default هستند. قصد طراحی این ۳۲ جدول باید در Staging بازبینی شود.

## موارد اصلاح‌شده در مرحله ۹

- همگام‌سازی Realtime از subscription مستقیم روی جداول RPC-only به جدول سیگنال کم‌اطلاعات `module_sync_pulses_v14` منتقل شد؛ ۱۷ حوزه شامل check-in، audit عملیات رویداد، فید عمومی و تعاملات رویداد pulse دارند.
- ۲۰ جدول مجاز و ثبت‌شده در `supabase_realtime` مستقیماً subscribe می‌شوند؛ سایر حوزه‌های خصوصی از pulse استفاده می‌کنند.
- AppState کلیدهای ماژول را به حوزه‌های refresh تبدیل می‌کند و Stateهای V9/V10/V11 و جزئیات بازشده را تازه‌سازی می‌کند.
- صفحات باشگاه، همایش، اسپانسری، سازمانی، کشف، حلقه، اعلان و پنل عملیات نقش به رویدادهای مشترک گوش می‌دهند.
- پنل ادمین عملیات سراسری دارد و صفحه بازی‌ها در ناوبری ادمین نیز قرار گرفت.
- جزئیات رویداد از State سروری refresh می‌شود؛ گفت‌وگو و امتیازدهی رویداد در Patch شرکت‌کننده با RPC سروری و شرط حضور تأییدشده انجام می‌شوند.
- Game room هنگام بازگشت اپ از پس‌زمینه reconnect می‌کند و برای خطای شبکه از backoff افزایشی استفاده می‌کند.
- خروج از حساب منتظر refreshهای در حال اجرا می‌ماند و کش‌های حسابی V9/V10/V11، شناسه، پروفایل و نقش فعال را پاک می‌کند.
- ساختار نقش‌ها مطابق تصمیم کاربر حفظ شد: coordinator/leader یک پرونده حرفه‌ای مشترک است؛ agency دسته‌ای از organizer است. هیچ نقش مستقل تازه‌ای ساخته نشده است.

## موارد اصلاح‌شده در مرحله ۱۰

- شطرنج، تخته‌نرد، کشف و دستیار فقط در Staging و پشت فلگ‌های مربوط فعال می‌شوند.
- Workflow APK آزمایشی به Debug APK تغییر کرد و دیگر از keystore انتشار Production استفاده نمی‌کند.
- Firebase `google-services.json` مخصوص Staging از Secret دریافت و project ID، App ID، API key، sender ID و storage bucket آن اعتبارسنجی می‌شود.
- Workflowهای Staging ورودی دستی Batch 3/4 دارند و پیش‌فرض هر دو خاموش است.
- Workflow وب Staging اعتبارسنجی مقصد، `flutter analyze` و `flutter test` را اجرا می‌کند.
- انتشار عمومی به دو Secret تأیید واقعی Staging نیاز دارد: `PATOGH_PHASE9_10_STAGING_VERIFIED` و `PATOGH_BATCH4_STAGING_VERIFIED`؛ مقدار هر دو باید دقیقاً `true` باشد.

## محدودیت‌های تأیید

در محیط ساخت این تحویل، Flutter/Dart CLI، PostgreSQL/`psql` و اتصال زنده به Supabase/Firebase Staging در دسترس نبودند. بنابراین موارد زیر اجرا نشده‌اند:

- `dart format`, `flutter analyze`, `flutter test` و Android/Web build واقعی؛
- اجرای Migrationهای Batch 1 تا 4، مرحله ۹ و Patch شرکت‌کننده `20261215110000_v14_participant_access_and_engagement.sql` روی PostgreSQL؛
- بررسی واقعی RLS، Realtime، Auth و RPCها در Supabase؛
- آزمون پنج حساب مستقل و آزمون‌های منفی مجوز/مالکیت، به‌ویژه جلوگیری از دستکاری رزرو و افشای نشانی دقیق؛
- اجرای واقعی قوانین شطرنج/تخته‌نرد و هم‌زمانی حرکت‌ها روی PostgreSQL؛
- Push واقعی، پرداخت درگاه، callback و تسویه؛
- استقرار Edge Function دستیار و آزمون OpenAI با رضایت کاربر.

بنابراین این گزارش فقط موفقیت کنترل‌های ایستای سورس را ثبت می‌کند؛ Release عمومی یا تأیید Runtime اعلام نمی‌شود. ابتدا Migrationها روی Staging اجرا و ماتریس پذیرش `docs/PHASE9_10_STAGING_CHECKLIST_FA.md` تکمیل شود.


## الحاقیه ممیزی برگزارکننده — ۱۵ دسامبر ۲۰۲۶

- `preflight_v14_organizer.py`: **45/45 کنترل ایستا موفق**.
- `preflight_v14_participant.py`: **45/45 کنترل ایستا موفق**.
- `preflight_v14_batch3.py`: پس از به‌روزرسانی انتظار تست از زنجیره چند RPC به `create_professional_event_v14` اتمیک، **179/179**.
- Batch 1: 100/100؛ Batch 2: 74/74؛ Batch 4: 129/129؛ کنترل‌های مرحله ۹/۱۰ و امنیت نیز دوباره اجرا شدند.
- اصلاحات سورس شامل همگام‌سازی provider organizer، ساخت اتمیک رویداد/همایش، اصلاح و ارسال مجدد رویداد ردشده، مدیریت تخصیص نیروی اجرایی و gating ثبت حضور است.

محدودیت: این نتایج کنترل ایستای سورس هستند. اجرای واقعی Flutter/Dart، PostgreSQL Migration، Supabase RPC/RLS، B2B، Realtime و آزمون چندحسابی هنوز انجام نشده است. هیچ تأیید Runtime یا Release عمومی از این گزارش استنباط نمی‌شود.
