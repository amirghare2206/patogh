# معماری هدف پاتوق V14 — سند اجرایی

## وضعیت و مبنا

این سند بر پایه Snapshot `patogh-14-unified-qa.zip` تهیه شده است. SHA256 بسته: `5ee85ddb38f560dfafb17eb2dd379d193f039a8db903a227dc6b0b044767270a`. مانیفست داخل بسته می‌گوید پایه سورس `f508dff` به‌علاوه تغییرات یکپارچه Snapshot مورخ 2026-10-21 است. این بسته با Commit گزارش‌شده `d92dcf5` یکسان فرض نمی‌شود؛ پیش از ادغام باید diff شود.

**اصل محصولی قطعی:** رویداد و تجربه نقطه شروع است و پیدا کردن آدم‌های مناسب یکی از نتایج حضور در پاتوق است.

**اصل ناوبری قطعی:** محتوای سرویس‌ها و اجتماع برای همه نقش‌ها یکسان است. نقش‌ها مسئولیت و مجوز عملیات را تغییر می‌دهند، نه ماهیت یا فهرست محتوای سرویس‌ها و اجتماع را.

**اصل طراحی:** هویت بصری، چیدمان و معماری فعلی حفظ می‌شود. بازنویسی معماری به معنی بازطراحی ظاهری نیست.

## ۱. موتورهای دامنه

1. Identity & Access: حساب پایه، OTP، پروفایل پایه، چندنقشی، مجوزها و نشست.
2. Professional Verification: پرونده اختصاصی نقش، اسناد خصوصی، بررسی ادمین، اصلاح مدارک و وضعیت صلاحیت.
3. Experience: کشف، تقویم، درخواست، رویداد، رزرو، پرداخت، حضور و بازخورد.
4. Supply & Operations: مکان میزبان، تخصص هماهنگ‌کننده، آژانس/برگزارکننده، ظرفیت، خدمات و تخصیص عوامل.
5. Community: استوری، تایم‌لاین، چت، گروه، کانال، حلقه، خاطرات و اعلان.
6. Governance: ادمین، نظارت، رسیدگی، مالی، گزارش و حسابرسی.

## ۲. نقش‌ها

| نقش | مسئولیت | داده/مدرک اختصاصی |
|---|---|---|
| participant | کشف، رزرو، حضور و مشارکت | پروفایل پایه و علایق |
| venue | ارائه مکان/کسب‌وکار و خدمات | نوع مکان، نام، آدرس/مختصات، تصاویر عمومی، ظرفیت، امکانات، خدمات و مجوز |
| coordinator | هماهنگی و اجرای تخصصی | تخصص‌ها، سوابق، گواهی‌ها، نمونه‌کار و محدوده خدمت |
| organizer | طراحی و مدیریت رویداد/تیم | نوع مجموعه، مشخصات حقوقی، مجوز، سوابق، نمونه‌پروژه و تیم |
| admin | نظارت و حکمرانی | تخصیص مدیریتی امن و audit trail |

یک حساب می‌تواند چند نقش داشته باشد. `profiles.role` فقط برای سازگاری قدیمی است و نباید مرجع مجوزدهی چندنقشی باشد. مرجع مجوز، `user_roles` به‌علاوه مالکیت/تخصیص منبع و وضعیت آن است.

**حفظ ساختار عنوان‌ها و دسته‌ها:** هماهنگ‌کننده و لیدر دو عنوان/مسئولیت هم‌پوشان در همان پرونده حرفه‌ای `coordinator` هستند؛ لیدر نقش مستقل و mutually-exclusive در `user_roles` نیست و یک فرد می‌تواند هر دو عنوان را بر عهده بگیرد. برگزارکننده یک نقش اصلی (`organizer`) است و نوع مجموعه در `organizer_profiles.entity_type` ثبت می‌شود؛ `agency` یکی از دسته‌های برگزارکننده در کنار `individual`، `company` و `nonprofit` است، نه نقش مستقل.

## ۳. پروفایل حرفه‌ای و مدارک

- `venue_profiles`, `coordinator_profiles`, `organizer_profiles`: داده حرفه‌ای مختص هر نقش.
- `role_requests`: پرونده بررسی و وضعیت درخواست.
- `professional_role_documents`: metadata اسناد خصوصی.
- Storage bucket `professional-verification`: خصوصی؛ مسیر فایل باید با UUID مالک آغاز شود.
- وضعیت‌های درخواست: `pending`, `needs_changes`, `approved`, `rejected`, `withdrawn`.
- ادمین می‌تواند approve/reject/needs_changes انجام دهد؛ کاربر مدارک را در پاسخ به درخواست اصلاح تکمیل می‌کند.
- تأیید هر نقش مستقل است؛ فعال‌شدن یک نقش نباید نقش دیگر را فعال کند.
- فایل‌های عمومی مکان/نمونه‌کار از مدارک هویتی و مجوزهای محرمانه جدا هستند.

Migration پایه: `backend/supabase/migrations/20261212120000_v14_professional_role_architecture.sql`.

## ۴. رویداد به‌عنوان موجودیت مشترک

یک رویداد واحد، با مسئولیت‌های مستقل:
- organizer: ایجاد، بودجه/محتوا، انتشار و مدیریت تیم.
- venue: تأیید فضا، ظرفیت، امکانات و خدمات.
- coordinator: برنامه اجرا، تخصیص وظایف، حضور و گزارش.
- participant: کشف، رزرو، پرداخت، حضور و بازخورد.
- admin: بررسی، نظارت، رسیدگی و audit.

چرخه هدف: draft → submitted → approved → published → booking_open → full/waitlist → in_progress → completed → archived/cancelled. این چرخه باید با وضعیت‌های موجود DB تطبیق داده شود و قبل از migration نهایی، state machine واحد تعریف گردد.

## ۵. سرویس‌ها و اجتماع

هر دو بخش محتوای مشترک دارند. یک قابلیت نباید به چند نسخه موازی تبدیل شود. نقطه ورود می‌تواند از خانه، پروفایل یا داشبورد نقش باشد، اما داده و سرویس دامنه مشترک است. عملیات حساس با permission و ownership کنترل می‌شود.

## ۶. قرارداد هر صفحه

برای هر route/page باید ثبت شود: هدف، ورودی/خروجی، اجزای UI، همه callbackها، State، مدل، repository/service، جداول/RPC، سیاست RLS، رفتار پنج نقش، loading/empty/error/success، navigation، analytics/audit، تست widget/unit/integration و regression.

صفحه تنها وقتی complete است که همه کنترل‌ها عمل کنند، داده واقعی به منبع صحیح وصل باشد، مجوز در سرور enforce شود و شواهد تست ثبت شده باشد.

## ۷. نقشه اجرای کلان

0. تثبیت Snapshot و تطبیق با GitHub branch/commit.
1. Identity, profile, role application, professional verification.
2. Root navigation, home, profile, shared services/community entry points.
3. Participant journey.
4. Venue journey.
5. Coordinator journey.
6. Organizer journey.
7. Services and Community full verticals.
8. Admin and governance.
9. Cross-role event lifecycle.
10. Security, multi-user tests, Staging, release.

## ۸. گیت‌های ایمنی

- Production project ref در بسته: `dzbslxoquiwgabdtwjbv` — ممنوع برای migration آزمایشی.
- Staging project ref در بسته: `sxglkafhprigkeqdtanr` — تنها محیط مجاز برای آزمون DB طبق manifest؛ پیش از استفاده مجدد، وجود و صحت آن را از تنظیمات پروژه تأیید کنید.
- Flutter/Dart analyze/test/build و Migration/RLS تست نشده‌اند مگر با لاگ اجرای واقعی.
- هیچ Secret، کلید امضا یا فایل keystore به بسته خروجی افزوده نشود.
- هر فاز روی branch مستقل، با backup، diff، test report و rollback plan تحویل شود.

## ۹. وضعیت این تحویل

این بسته یک گام واقعی در معماری نقش‌های حرفه‌ای ایجاد می‌کند: مدل Dart، متدهای RPC، migration پایه و سند معماری. این هنوز بازنویسی کامل همه 84 صفحه یا اثبات عملکرد کل محصول نیست. UI فرم‌های حرفه‌ای، اتصال upload، admin review UI، تطبیق state machine رویداد، سایر سرویس‌ها/اجتماع و تست Flutter/Staging در فازهای بعدی باقی‌اند.
