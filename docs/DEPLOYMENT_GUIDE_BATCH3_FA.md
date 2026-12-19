# راهنمای استقرار Staging — Batch 3

## ترتیب Migration

پس از Migrationهای قبلی V14 تا Batch 2، این دو فایل را به ترتیب اجرا کنید:

1. `20261214180000_v14_clubs_conferences.sql`
2. `20261214190000_v14_sponsorship_enterprise.sql`

قبل از اجرا:
- از دیتابیس Staging backup بگیرید.
- وجود جداول پایه `membership_clubs`, `club_memberships`, `conference_details`, `conference_ticket_tiers`, `conference_sessions`, `conference_speakers`, `conference_registrations`, `organizations`, `organization_members`, `organization_budgets`, `employee_credits`, `corporate_requests`, `corporate_proposals`, `organization_invoices`, `sponsors`, `event_sponsorships`, `sponsored_invitations` را بررسی کنید.
- مطمئن شوید migrationهای پایه V6 تا V9 و Batch 1/2 قبلاً اجرا شده‌اند.
- ابتدا Migration اول و سپس دوم را روی Staging اجرا کنید؛ Production ممنوع است.

## Flutter build آزمایشی

بعد از اعمال Migrationها:

```bash
flutter pub get
dart format --set-exit-if-changed lib
flutter analyze
flutter test
flutter build apk --debug --dart-define=PATOGH_MODE=staging --dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true
```

برای Web:

```bash
flutter build web --release --dart-define=PATOGH_MODE=staging --dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true
```

## نقش‌ها

حساب‌های مستقل لازم:
- participant
- venue
- coordinator
- organizer
- admin

نقش‌های venue و organizer برای ارسال پیشنهاد B2B باید در `user_roles` دارای status=`active` باشند و پروفایل حرفه‌ای متعلق به همان حساب، approved=true باشد.

## آزمون‌های اصلی

- participant: فهرست و عضویت رایگان باشگاه، ثبت‌نام رایگان همایش، مشاهده دعوت سازمانی و پاسخ.
- venue: ایجاد/مدیریت همایش در صورت مالکیت رویداد، پیشنهاد B2B از پروفایل تأییدشده خود.
- coordinator: دسترسی فقط به مواردی که در مجوزهای موجود برای او تعریف شده؛ نباید به‌طور ضمنی به مالکیت سازمان یا تصمیم مالی دسترسی بگیرد.
- organizer: ساخت باشگاه، ساخت همایش و ارسال پیشنهاد از پروفایل تأییدشده خود.
- admin: بررسی گزارش‌ها، کنترل ورود و مدیریت تصمیم‌ها طبق RPCهای موجود.

## فلگ سرویس‌ها

`PATOGH_V14_BATCH3_SERVICES_ENABLED=true` فقط پس از موفقیت Migration و تست Staging برای build آزمایشی استفاده شود. این فلگ، مجوز سرور را دور نمی‌زند. در Production تا پایان release gate خاموش بماند.

## محدودیت‌های مالی و QR

- عضویت پولی باشگاه و بلیت پولی همایش در این بسته پرداخت‌پذیر نیستند و فعال نمی‌شوند.
- پیش‌فاکتور سازمانی draft است؛ پرداخت آن متصل نشده.
- اعتبار B2E تخصیص داده می‌شود، اما مصرف آن در checkout هنوز متصل نیست.
- حمایت اسپانسر مبلغ تعهد را ثبت می‌کند؛ انتقال/تسویه وجه در این بخش انجام نمی‌شود.
- check-in با کد ثبت‌نام متنی انجام می‌شود؛ QR تصویری/اسکن دوربین در این بسته وجود ندارد.
