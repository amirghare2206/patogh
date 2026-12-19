# گزارش تحویل فاز اول — معماری نقش‌های حرفه‌ای

## تغییرات افزوده‌شده

1. `lib/models/professional_role_application.dart`
   - مدل درخواست حرفه‌ای و وضعیت‌های pending / needs_changes / approved / rejected / withdrawn.
   - جداسازی داده پروفایل حرفه‌ای از metadata اسناد محرمانه.
2. `lib/services/platform_services.dart`
   - متد `submitProfessionalRoleApplication` برای ثبت اتمیک پروفایل و درخواست از طریق RPC.
   - متد `reviewProfessionalRoleApplication` برای تصمیم ادمین و درخواست اصلاح مدارک.
3. `backend/supabase/migrations/20261212120000_v14_professional_role_architecture.sql`
   - جداول مجزای venue/coordinator/organizer profiles.
   - جدول metadata اسناد حرفه‌ای.
   - bucket خصوصی مدارک و policyهای مالک/ادمین.
   - RPC ثبت درخواست و پروفایل در یک تراکنش.
   - RPC بررسی ادمین با حالت needs_changes.
   - جلوگیری از تغییر profiles.role در تأیید جدید، چون فیلد تکی نمی‌تواند چندنقشی را نمایش دهد.
4. `docs/PATOGH_V14_TARGET_ARCHITECTURE_FA.md`
   - معماری هدف، نقش‌ها، رویداد مشترک، سرویس‌ها/اجتماع و گیت‌های ایمنی.

## نکته مهم سازگاری

متدهای قدیمی `requestRoleV6` و `approve_role_request` حذف نشده‌اند تا صفحات قدیمی ناگهان نشکنند. مسیر جدید باید به‌تدریج در RoleCenter/ProfileSetup و AdminApprovals متصل شود. تا زمان این اتصال، مسیرهای قدیمی همچنان فعال‌اند و دو مسیر درخواست نباید هم‌زمان برای یک درخواست استفاده شوند.

## تست‌هایی که این محیط انجام نداده

- `flutter pub get`
- `flutter analyze`
- `flutter test`
- Build APK
- اجرای Migration روی Supabase Staging
- آزمون RLS با حساب‌های جداگانه
- آپلود واقعی فایل به Storage

بنابراین این تحویل را «پیاده‌سازی پایه فاز اول» می‌نامیم، نه Production-ready یا کامل.

## گام بعدی

1. اتصال فرم‌های حرفه‌ای اختصاصی به RPC جدید.
2. افزودن upload خصوصی مدارک و درج metadata.
3. تکمیل پنل ادمین برای preview امن، approve/reject/needs_changes.
4. همگام‌سازی user_roles و RoleCenter بدون وابستگی به profiles.role.
5. اجرای Migration در Staging و تست چندنقشی/امنیت.
