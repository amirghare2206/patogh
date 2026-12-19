# پاتوق V14 — بسته دوم

این ZIP روی `PATOGH_V14_BATCH1_20261214.zip` ساخته شده و شامل موارد ۳ و ۴ نقشه تکمیل است:

3. سورپرایز و مدیریت همراهان.
4. زیرساخت پرداخت امن، پرداخت انتشار صفحه دعوت خصوصی، مشارکت گل‌ریزون و workflow تسویه.

ابتدا این فایل‌ها را بخوان:
- `docs/V14_BATCH2_SURPRISE_PAYMENTS_GOLRIZON_FA.md`
- `docs/PAYMENT_PROVIDER_CONTRACT_BATCH2_FA.md`
- `docs/QA_RESULTS_BATCH2_FA.md`
- `docs/PATCH_MANIFEST_BATCH2_FA.md`

کنترل ایستای Batch 2:

```bash
python3 tool/preflight_v14_batch2.py
```

Migration جدید فقط روی Staging و پس از Migrationهای قبلی اجرا شود. Flutter Build، اجرای واقعی SQL، تست درگاه و تست پنج نقش هنوز باید روی محیط واقعی Staging انجام شوند. Production را تغییر ندهید.


## ادامه توسعه — V14 Batch 3

Batch 3 روی خروجی Batch 2 ساخته شده و موارد ۵ و ۶ نقشه تکمیل را پوشش می‌دهد: باشگاه/همایش و اسپانسری/سازمانی.

- `docs/V14_BATCH3_CLUBS_CONFERENCES_SPONSORSHIP_ENTERPRISE_FA.md`
- `docs/QA_RESULTS_BATCH3_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH3_FA.md`
- Migrationها: `20261214180000_v14_clubs_conferences.sql` و `20261214190000_v14_sponsorship_enterprise.sql`
- کنترل ایستا: `python3 tool/preflight_v14_batch3.py`

قابلیت‌ها تا پایان تست Staging پشت feature gate خاموش‌اند. این ZIP Release عمومی نیست؛ Production را تغییر ندهید.
