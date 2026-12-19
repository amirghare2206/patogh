# مانیفست اصلاحات آمادگی عرضه پاتوق V14

**مبنای ورودی:** `PATOGH_V14_PHASE5_10_REPAIRED_WORKING_SOURCE_20261213.zip`

**نسخه خروجی:** `v14-market-readiness-candidate-20261213`

## خلاصه

- **۳۷ فایل موجود** اصلاح شده‌اند.
- **۴ فایل جدید** اضافه شده‌اند.
- هیچ فایل موجودی از سورس ورودی حذف نشده است.
- این بسته Candidate برای ادامه اعتبارسنجی است و هنوز Release نهایی تأییدشده نیست.

## اصلاحات اصلی

1. Fail-closed برای تنظیمات Production و جداسازی داده‌های دمو از هر دو محیط Staging و Production.
2. حفظ نقش فعال ذخیره‌شده، اما بارگذاری نقش‌های مجاز از سرور و حذف پروفایل محلی از حالت متصل به Supabase.
3. ثبت رویداد به‌صورت draft و جلوگیری از انتشار مستقیم با INSERT.
4. محدودسازی UPDATE مستقیم جدول رویداد و انتقال تغییر وضعیت به RPC.
5. امکان ارسال رویداد توسط میزبان و برگزارکننده برای بررسی و امکان تأیید/رد توسط ادمین.
6. ارسال اعلان سروری به مالک رویداد هنگام تغییر وضعیت.
7. ذخیره سیاست‌های سن، جنسیت، جغرافیا و نوع حضور در جدول سروری `event_policies_v14`.
8. محدودکردن رزرو به رویدادهای باز برای رزرو، کاربران ۱۸ سال به بالا و سیاست عمومی/بزرگسال.
9. رزرو رایگان از مسیر سرور، کنترل ظرفیت و صف انتظار؛ جلوگیری از رزرو مستقیم رویداد پولی یا منتشرنشده.
10. غیرفعال‌کردن پرداخت، رویداد پولی، جریمه عدم حضور و بدهی محلی تا تکمیل قرارداد و جریان پرداخت امن.
11. ایجاد RPCهای امن برای آمار ادمین، فهرست کاربران، نقش‌های حرفه‌ای و مدیریت گزارش تخلف.
12. ثبت گزارش تخلف، رسیدگی ادمین، یادداشت بررسی و اعلان نتیجه به گزارش‌دهنده و مدیران.
13. حذف آمار ساختگی از داشبورد و گزارش ادمین.
14. غیرفعال‌کردن سرویس‌های محلی/نمونه در حالت متصل به Supabase.
15. فعال‌کردن فقط قابلیت‌های اصلی متصل به بک‌اند برای پنج نقش و حفظ دسترسی مشترک به اجتماع و سرویس‌ها.
16. افزودن دروازه‌های انتشار برای تأیید واقعی پرداخت، پیامک، Push و تست پنج نقش در Staging.

## فایل‌های جدید

- `PATOGH_V14_MARKET_READINESS_PATCH_MANIFEST_FA.md`
- `backend/supabase/migrations/20261213120000_v14_market_readiness_core.sql`
- `backend/supabase/migrations/20261213130000_v14_memorial_core.sql`
- `docs/PATOGH_V14_MARKET_READINESS_STATUS_FA.md`
- `tool/preflight_market_readiness_v14.py`

## فایل‌های موجود اصلاح‌شده

- `.github/workflows/build-market-release.yml`
- `.github/workflows/build-public-android.yml`
- `.github/workflows/build-public-ios.yml`
- `LATEST_VERSION.txt`
- `README.md`
- `SHA256SUMS.txt`
- `docs/public_release/PUBLIC_RELEASE_SECRETS_FA.md`
- `lib/bootstrap.dart`
- `lib/config/app_config.dart`
- `lib/models/patogh_event.dart`
- `lib/pages/admin/admin_dashboard_page.dart`
- `lib/pages/admin/admin_entities_page.dart`
- `lib/pages/admin/admin_events_page.dart`
- `lib/pages/admin/admin_finance_page.dart`
- `lib/pages/admin/admin_moderation_page.dart`
- `lib/pages/admin/admin_reports_page.dart`
- `lib/pages/admin/admin_users_page.dart`
- `lib/pages/auth/login_page.dart`
- `lib/pages/auth/otp_page.dart`
- `lib/pages/booking_builder_page.dart`
- `lib/pages/create_event_page.dart`
- `lib/pages/event_detail_page.dart`
- `lib/pages/golrizon_page.dart`
- `lib/pages/home_page.dart`
- `lib/pages/organizer_dashboard_page.dart`
- `lib/pages/payment_page.dart`
- `lib/pages/private_events_page.dart`
- `lib/pages/profile_page.dart`
- `lib/pages/reservation_page.dart`
- `lib/pages/root_shell.dart`
- `lib/pages/services_hub_page.dart`
- `lib/pages/venue_dashboard_page.dart`
- `lib/services/platform_services.dart`
- `lib/state/v11_state.dart`
- `lib/pages/memorial_center_page.dart`
- `lib/pages/create_event_page.dart`
- `lib/state/app_state.dart`
- `lib/widgets/role_operations_panel.dart`
- `tool/preflight_v14_working.py`
- `tool/public_release_preflight.py`

## کنترل‌های اجراشده

| کنترل | نتیجه |
|---|---:|
| سلامت ZIP ورودی | موفق |
| `tool/preflight_v14_phase5_10.py` | ۷۳/۷۳ موفق |
| `tool/preflight_v14_working.py` | موفق |
| `tool/preflight_market_readiness_v14.py` | ۲۸/۲۸ موفق |
| `tool/audit_v14_security.py` | صفر یافته مسدودکننده |
| SECURITY DEFINER با `search_path` | ۱۰۹ تابع |
| تطبیق نام RPCهای Dart با SQL | ۴۴ نام |
| Workflow YAML | معتبر |
| `tool/public_release_preflight.py android` | به‌درستی Block؛ تنظیمات واقعی و چهار تأیید Staging موجود نیست |
| بررسی تعادل delimiter و importهای Dart | موفق برای فایل‌های اصلاح‌شده |
| بررسی ZIP خروجی | ۳۳۲ فایل؛ `testzip` بدون خطا |

## اصلاحات تکمیلی پس از Candidate

- اضافه‌شدن Migration سروری مموریال با مالکیت، سطح دسترسی، تأیید ادمین و پیام‌های یادبود.
- اتصال فهرست، ایجاد مموریال و پیام‌های یادبود به RPCهای سرور در Staging/Production.
- اصلاح دکمه «مراسم سالگرد» برای بازکردن فرم ساخت رویداد با عنوان و توضیح از پیش‌پرشده.
- داده نمونه مموریال در محیط متصل پیش از بارگذاری سرور پاک می‌شود تا در صورت خطای سرور به‌عنوان داده واقعی نمایش داده نشود.

## موارد اجرا‌نشده / مسدودکننده انتشار

- `flutter analyze` و `flutter test`؛ ابزار Flutter/Dart در محیط فعلی نصب نیست.
- Build واقعی Android و Web.
- اجرای Migration روی Supabase Staging.
- تست واقعی RLS/RPC/Storage/Realtime با پنج حساب مستقل.
- تست درگاه و callback/verify سمت سرور؛ درگاه اختصاصی هنوز پیاده‌سازی نشده است.
- تست پیامک OTP و Push واقعی.
- تست چنددستگاهی و بتای ده‌نفره.
- امضای APK/AAB با کلیدهای واقعی انتشار.

## وضعیت امنیت و RLS

ممیزی ایستا ۲۱ جدول دارای RLS بدون Policy صریح را گزارش می‌کند. این جدول‌ها به‌صورت پیش‌فرض دسترسی مستقیم ندارند؛ بخشی از آن‌ها فقط از طریق RPCهای کنترل‌شده استفاده می‌شوند و بخشی متعلق به سرویس‌هایی هستند که در حالت متصل به Supabase فعلاً غیرفعال‌اند. این وضعیت جایگزین تست عملی RLS روی Staging نیست.

## ترتیب Migration

Migration جدید:
`backend/supabase/migrations/20261213120000_v14_market_readiness_core.sql`

پس از Migrationهای عملیاتی و سخت‌سازی قبلی قرار می‌گیرد. ابتدا روی Staging اجرا شود. هیچ Migration این بسته روی Production اجرا نشده است.

گزارش کامل وضعیت در `docs/PATOGH_V14_MARKET_READINESS_STATUS_FA.md` قرار دارد.

## بازبینی مجدد — اصلاحات مموریال

- Migration جدید `20261213130000_v14_memorial_core.sql` افزوده شد.
- جداول `memorials_v14`، `memorial_members_v14` و `memorial_messages_v14` با RLS و دسترسی مستقیم بسته اضافه شدند.
- RPCهای ساخت/فهرست مموریال، افزودن/فهرست پیام و بررسی ادمین اضافه شدند.
- `PlatformServices` و `V11State` به RPCهای مموریال متصل شدند.
- دکمه مراسم سالگرد به فرم ایجاد رویداد با عنوان و توضیح از پیش پرشده متصل شد.
- وضعیت `rejected` در مدل مموریال به‌صورت صریح نمایش داده می‌شود.
- Preflight اختصاصی مموریال: ۲۸/۲۸ موفق.
