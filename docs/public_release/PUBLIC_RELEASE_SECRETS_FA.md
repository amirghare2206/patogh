# Secrets لازم برای نسخه عمومی

## مشترک

- `PROD_SUPABASE_URL`
- `PROD_SUPABASE_ANON_KEY` — فقط کلید Publishable/Anon؛ Service Role هرگز داخل اپ قرار نگیرد.
- `PAYMENT_API_BASE_URL` — اگر رویداد پولی فعال است.
- `FIREBASE_API_KEY`
- `FIREBASE_MESSAGING_SENDER_ID`
- `FIREBASE_PROJECT_ID`
- `FIREBASE_AUTH_DOMAIN`
- `FIREBASE_STORAGE_BUCKET`

## Android

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_STORE_PASSWORD`
- `ANDROID_KEY_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `FIREBASE_APP_ID`

## iOS

- `IOS_CERTIFICATE_P12_BASE64`
- `IOS_CERTIFICATE_PASSWORD`
- `IOS_PROVISION_PROFILE_BASE64`
- `IOS_KEYCHAIN_PASSWORD`
- `APPLE_TEAM_ID`
- `FIREBASE_IOS_APP_ID`

برای Upload خودکار به App Store Connect در مرحله بعد می‌توان API Key اپل را هم اضافه کرد؛ Workflow فعلی IPA امضاشده تولید می‌کند و آن را به‌عنوان Artifact تحویل می‌دهد.


## دروازه فعال‌سازی پرداخت Production

- `PATOGH_PAYMENT_FLOW_VERIFIED`: فقط پس از پیاده‌سازی آداپتور اختصاصی درگاه در سمت سرور، callback، verify سمت سرور، جلوگیری از callback تکراری و ثبت اتمیک رزرو و سپس اجرای موفق تمام سناریوها روی Staging مقدار آن دقیقاً `true` شود.
- در سورس فعلی هنوز آداپتور اختصاصی و چرخه callback/verify کامل نشده است؛ بنابراین فعلاً این مقدار را `true` نکن. صرف تنظیم `PAYMENT_API_BASE_URL` کافی نیست.
- تا پیش از تکمیل این بخش، پرداخت و انتشار رویدادهای دارای مبلغ مثبت در Production غیرفعال می‌مانند.


## دروازه‌های پذیرش واقعی Staging

این مقادیر فقط پس از اجرای تست واقعی تنظیم شوند؛ قرار دادن `true` بدون مدرک تست، تأیید محسوب نمی‌شود:

- `PATOGH_SMS_FLOW_VERIFIED`: ثبت‌نام/ورود OTP با شماره واقعی و دریافت پیامک در Staging.
- `PATOGH_PUSH_FLOW_VERIFIED`: ثبت توکن و دریافت Push واقعی روی دستگاه Android/iOS.
- `PATOGH_FIVE_ROLE_STAGING_VERIFIED`: تست انتهابه‌انتهای پنج نقش اصلی participant، venue، coordinator، organizer و admin با حساب‌های جداگانه، شامل RLS و مجوزها. coordinator و leader در یک پرونده حرفه‌ای مشترک‌اند؛ agency دسته organizer است.
- `PATOGH_PHASE9_10_STAGING_VERIFIED`: فقط پس از قبولی کامل Realtime، همگام‌سازی Stateها، خروج/پاک‌سازی داده حساب، ناوبری پنج نقش و آزمون‌های منفی مرحله ۹/۱۰.
- `PATOGH_BATCH4_STAGING_VERIFIED`: فقط پس از قبولی واقعی کشف، دستیار با رضایت، موتور شطرنج/تخته‌نرد، RLS و Feature Flag سروری Batch 4.
- هر دو مقدار جدید باید دقیقاً `true` باشند؛ Workflow انتشار عمومی در نبود هرکدام Build را متوقف می‌کند.


## گیت پذیرش نقش برگزارکننده

- `PATOGH_ORGANIZER_STAGING_VERIFIED`: فقط پس از اجرای Migration `20261215130000_v14_organizer_workflow_hardening.sql` در Staging و قبولی واقعی همگام‌سازی موجودیت organizer، ساخت اتمیک رویداد/همایش، B2B provider، اصلاح رویداد ردشده، تخصیص و حذف coordinator/leader، اعلان‌ها، Realtime، مالکیت و check-in تنظیم شود.
- این Secret باید دقیقاً `true` باشد؛ نتیجه کنترل ایستای سورس به‌تنهایی مجوز فعال‌سازی آن نیست.
