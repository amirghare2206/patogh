# قرارداد اتصال درگاه پرداخت پاتوق V14 — Batch 2

این پیاده‌سازی provider-agnostic است و یک adapter آماده برای Zarinpal دارد. هیچ Merchant ID یا Secret واقعی داخل سورس قرار داده نشده است.

## Provider نوع `zarinpal`

Environment:
- `PAYMENT_PROVIDER_KIND=zarinpal`
- `PAYMENT_MERCHANT_ID=<merchant-id>`
- `PAYMENT_ENVIRONMENT=staging` یا `production`
- `PAYMENT_ENABLED=true`
- برای Production: `PAYMENT_PRODUCTION_APPROVED=true`

مبالغ داخل پاتوق به تومان ذخیره می‌شوند؛ adapter هنگام درخواست Zarinpal مبلغ را در ۱۰ ضرب می‌کند و به ریال می‌فرستد. در Staging از sandbox و در Production از host رسمی استفاده می‌شود. callback به `payment-callback` برمی‌گردد و با endpoint verify ارائه‌دهنده بررسی می‌شود.

در صورت نیاز:
- `PAYMENT_PROVIDER_CREATE_URL`
- `PAYMENT_PROVIDER_VERIFY_URL`

را در Edge secrets تنظیم کنید.

## Provider نوع `generic`

Environment:
- `PAYMENT_PROVIDER_KIND=generic`
- `PAYMENT_PROVIDER_CREATE_URL=https://<approved-host>/payments/create`
- `PAYMENT_PROVIDER_VERIFY_URL=https://<approved-host>/payments/verify`
- `PAYMENT_MERCHANT_ID=<merchant-id>`
- `PAYMENT_PROVIDER_API_KEY=<server-secret>` (در صورت نیاز provider)
- `PAYMENT_PROVIDER_ALLOWED_HOSTS=<host1>,<host2>`

### درخواست ایجاد پرداخت

```json
{
  "merchant_id": "...",
  "amount_toman": 120000,
  "amount": 120000,
  "currency": "IRT",
  "callback_url": "https://<supabase>/functions/v1/payment-callback?intent_id=<uuid>",
  "order_id": "<intent-uuid>",
  "description": "...",
  "metadata": { "intent_id": "<intent-uuid>" }
}
```

پاسخ باید JSON و دارای این فیلدها باشد:

```json
{
  "success": true,
  "reference": "provider-reference",
  "payment_url": "https://<host-allowed-by-PAYMENT_PROVIDER_ALLOWED_HOSTS>/..."
}
```

`redirect_url` یا `url` به‌جای `payment_url` و `authority` یا `token` یا `id` به‌جای `reference` نیز پذیرفته می‌شود. آدرس پرداخت باید HTTPS باشد و host آن در allowlist باشد.

### درخواست Verify

```json
{
  "merchant_id": "...",
  "reference": "provider-reference",
  "amount_toman": 120000,
  "amount": 120000,
  "currency": "IRT",
  "order_id": "<intent-uuid>"
}
```

پاسخ موفق باید یکی از `verified: true`، `success: true` یا `status: "verified"` را داشته باشد. اگر `amount` یا `amount_toman` در پاسخ وجود داشته باشد، باید دقیقاً با مبلغ سرور برابر باشد. `transaction_id` اختیاری است.

## قواعد امنیتی غیرقابل‌چشم‌پوشی

- کلید API و Merchant Secret فقط در Edge secrets.
- کلاینت مبلغ رویداد یا مبلغ تسویه را تعیین نمی‌کند؛ مبلغ رویداد و انتشار مراسم از دیتابیس محاسبه می‌شود.
- مبلغ گل‌ریزون ورودی کاربر است، اما سقف باقی‌مانده و مبالغ pending توسط SQL قفل/کنترل می‌شود.
- callback صرفاً اعلان بازگشت است؛ وضعیت paid فقط بعد از Verify سمت سرور ثبت می‌شود.
- اگر provider پاسخ Verify مبهم یا ناموفق داد، intent paid نمی‌شود.
- `PAYMENT_PROVIDER_ALLOWED_HOSTS` را با hostهای دقیق درگاه تنظیم کنید؛ wildcard ندهید.
- در Production، `PAYMENT_PRODUCTION_APPROVED=true` را فقط پس از تست end-to-end در Staging تنظیم کنید.
