# گزارش پیاده‌سازی فازهای ۵، ۶ و ۸ — V14

## مبنای کار
سورس ورودی `PATOGH_V14_PHASE4_INTEGRATED_WORKING_SOURCE_20261212.zip` بود. این گزارش فقط تغییرات موجود در همین بسته کاری را ثبت می‌کند؛ اجرای Supabase یا Flutter در این محیط ادعا نمی‌شود.

## فاز ۵ — داشبورد عملیاتی و مالکیت منابع

### تغییرات سورس
- RPC `get_my_role_operations_v14(p_role)` اضافه شد.
- RPC فقط برای نقش فعال موجود در `user_roles` داده برمی‌گرداند؛ نقش admin از `is_admin()` عبور می‌کند.
- رویدادها بر اساس مالکیت میزبان/venue/organizer یا تخصیص coordinator از `event_staff` محدود می‌شوند.
- داده عملیاتی شامل شمار رویدادها، رزروها، انتظار، حضور و فهرست شرکت‌کنندگان همان رویدادهای مجاز است.
- داشبوردهای venue، coordinator و organizer به `RoleOperationsPanel` متصل شدند و آمار ثابت نمونه حذف شد.
- ثبت حضور از RPC اختصاصی انجام می‌شود و در `event_operations_audit_v14` سابقه می‌گیرد.

### محدودیت
- پیام هماهنگی گروهی و عملیات مالی/تسویه هنوز در این فاز پیاده نشده‌اند.
- تخصیص event_staff باید در Staging با حساب‌های مجزا آزموده شود.

## فاز ۶ — چرخه واحد رویداد و رزرو

### تغییرات سورس
- ستون `lifecycle_status` با وضعیت‌های draft, submitted, approved, published, booking_open, full, in_progress, completed, archived, cancelled اضافه شد.
- RPC `transition_event_lifecycle_v14` انتقال وضعیت را با کنترل نقش فعال، مالکیت/تخصیص و جدول انتقال مجاز enforce می‌کند.
- تغییر وضعیت در `event_operations_audit_v14` ثبت می‌شود.
- Trigger ظرفیت، `reserved_count` را با رزروهای reserved/confirmed همگام می‌کند و وضعیت booking_open/full را با ظرفیت تغییر می‌دهد.
- تغییر وضعیت رویداد برای رزروکنندگان و ثبت حضور برای شرکت‌کننده اعلان پایدار ایجاد می‌کند.

### محدودیت
- قرارداد بازپرداخت و اتصال درگاه پرداخت تغییر داده نشده است.
- صف انتظار فعلی همچنان از RPC موجود `reserve_event` استفاده می‌کند؛ ارتقای الگوریتم promotion خودکار صف انتظار به‌صورت مستقل نیازمند طراحی و تست رقابتی است.
- وضعیت‌های قدیمی `approval_status` و `published` برای سازگاری حفظ شده‌اند؛ مهاجرت کامل همه مصرف‌کننده‌های قدیمی به state machine باید با تست regression انجام شود.

## فاز ۸ — اعلان‌های پایدار

### تغییرات سورس
- خواندن اعلان‌ها از جدول `notifications` با فیلتر مالکیت کاربر.
- RPCهای `mark_notification_read_v14` و `mark_all_notifications_read_v14` برای ثبت خوانده‌شدن بدون اعطای UPDATE مستقیم به کلاینت.
- صفحه اعلان‌ها دیگر محتوای نمونه/ساختگی تولید نمی‌کند و حالت خالی/خطا/بارگذاری دارد.
- تغییر وضعیت رویداد و ثبت حضور، اعلان درون‌برنامه‌ای پایدار می‌سازد.

### محدودیت
- تحویل Push واقعی به دستگاه، FCM، retry و گزارش delivery در این patch پیاده نشده است.
- مدیریت کامل گزارش/مسدودسازی/مدیران گروه و کانال در این فاز تغییر نکرده است.

## فایل‌های اصلی تغییرکرده
- `backend/supabase/migrations/20261213100000_v14_operational_lifecycle_and_notifications.sql`
- `lib/services/platform_services.dart`
- `lib/widgets/role_operations_panel.dart`
- `lib/pages/venue_dashboard_page.dart`
- `lib/pages/coordinator_dashboard_page.dart`
- `lib/pages/organizer_dashboard_page.dart`
- `lib/pages/host_dashboard_page.dart`
- `lib/pages/notifications_page.dart`
- `lib/pages/game_page.dart`

## وضعیت آزمون
- کنترل‌های متنی/ساختاری و preflight محلی در بسته اجرا می‌شوند.
- اجرای Migration، تست RLS/RPC با حساب‌های واقعی، `dart format`, `flutter analyze`, `flutter test` و Build در این محیط انجام نشده‌اند.
- این migration فقط برای Staging است و نباید روی Production اجرا شود.
