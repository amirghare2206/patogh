# بررسی RLS و جدول‌های RPC-only — پاتوق V30

## نتیجه ممیزی ایستا

- جدول‌های دارای `ENABLE ROW LEVEL SECURITY`: **166**
- جدول‌های دارای Policy صریح در Migrationهای موجود: **119**
- جدول‌های RLS-enabled بدون Policy صریح: **47**
- از جدول‌های بدون Policy، موارد دارای GRANT/REVOKE صریح در SQL: **37**
- موارد بدون GRANT/REVOKE صریح قابل‌تشخیص در SQL: **10**
- جدول‌های بدون Policy که هنوز SELECT مستقیم با `.from('table')` در Dart دارند: **0**

نبود Policy روی جدول RLS-enabled به‌تنهایی به معنی آسیب‌پذیری نیست؛ رفتار پیش‌فرض RLS در نبود Policy، deny-by-default است. با این حال باید روی Supabase واقعی، RLS فعال، GRANTها، RPCها، نقش‌های anon/authenticated/service_role و bypass مالک/سرویس بررسی شوند. این سند جایگزین تست دیتابیس زنده نیست.

## جدول‌های بدون Policy صریح و وضعیت ACL

| جدول | GRANT/REVOKE صریح در Migration | SELECT مستقیم در Dart |
|---|---|---|
| `account_deletion_audit` | خیر؛ بررسی Staging لازم | یافت نشد |
| `banner_events` | خیر؛ بررسی Staging لازم | یافت نشد |
| `calendar_feed_sync_runs_v14` | بله | یافت نشد |
| `coordinator_compensations_v15` | بله | یافت نشد |
| `coordinators` | خیر؛ بررسی Staging لازم | یافت نشد |
| `corporate_packages` | خیر؛ بررسی Staging لازم | یافت نشد |
| `corporate_proposals` | بله | یافت نشد |
| `corporate_requests` | بله | یافت نشد |
| `direct_conversations` | بله | یافت نشد |
| `discovery_interactions_v14` | بله | یافت نشد |
| `employee_credits` | بله | یافت نشد |
| `event_checkins_v14` | بله | یافت نشد |
| `event_discussions_v14` | بله | یافت نشد |
| `event_operations_audit_v14` | بله | یافت نشد |
| `event_order_items` | خیر؛ بررسی Staging لازم | یافت نشد |
| `event_policies_v14` | بله | یافت نشد |
| `event_ratings_v14` | بله | یافت نشد |
| `memorial_anniversaries` | خیر؛ بررسی Staging لازم | یافت نشد |
| `memorial_members_v14` | بله | یافت نشد |
| `memorial_messages_v14` | بله | یافت نشد |
| `memorials_v14` | بله | یافت نشد |
| `organization_budgets` | بله | یافت نشد |
| `organization_invoices` | بله | یافت نشد |
| `organization_member_invites_v14` | بله | یافت نشد |
| `organization_members` | بله | یافت نشد |
| `organizations` | بله | یافت نشد |
| `organizers` | خیر؛ بررسی Staging لازم | یافت نشد |
| `patogh_assistant_usage_v14` | بله | یافت نشد |
| `patogh_feature_flags_v14` | بله | یافت نشد |
| `patogh_runtime_environment_v22` | بله | یافت نشد |
| `pricing_assessments_v15` | بله | یافت نشد |
| `pricing_discount_rules_v15` | بله | یافت نشد |
| `pricing_market_samples_v15` | بله | یافت نشد |
| `pricing_offers_v15` | بله | یافت نشد |
| `push_delivery_queue` | بله | یافت نشد |
| `reputation_snapshots` | خیر؛ بررسی Staging لازم | یافت نشد |
| `reservation_dependents_v17` | بله | یافت نشد |
| `role_review_appeals_v17` | بله | یافت نشد |
| `role_review_flags_v16` | بله | یافت نشد |
| `role_review_moderation_history_v17` | بله | یافت نشد |
| `role_reviews_v16` | بله | یافت نشد |
| `sponsors` | بله | یافت نشد |
| `venue_booking_requests_v15` | بله | یافت نشد |
| `venue_businesses` | بله | یافت نشد |
| `venue_menu_categories` | خیر؛ بررسی Staging لازم | یافت نشد |
| `venue_spaces` | بله | یافت نشد |
| `venues` | خیر؛ بررسی Staging لازم | یافت نشد |

## یافته و اصلاح V30
پیش از اصلاح، تنها SELECT مستقیم Dart روی یکی از این جدول‌ها، خواندن شناسه `venues` در `fetchMyVenueReputationV14()` بود. چون `venues` در این گروه RLS-only و بدون Policy صریح است، این مسیر در حالت متصل می‌توانست با رد دسترسی مواجه شود. V30 آن را با RPC مالک‌محور `get_my_venue_reputation_v14()` جایگزین کرده است. بعد از اصلاح، اسکن سورس Dart هیچ SELECT مستقیم از این 47 جدول پیدا نمی‌کند.

## کارهای اجباری در Staging
1. اجرای همه Migrationهای مبنا به ترتیب زمانی، شامل Migration جدید V30.
2. تأیید `relrowsecurity=true` برای همه جدول‌های این فهرست.
3. بررسی ACLهای واقعی با `information_schema.role_table_grants` و `pg_class.relacl`.
4. تست anon، authenticated کاربر A، authenticated کاربر B و service_role.
5. برای RPCهای حساس، تست مالک/غیرمالک، نقش فعال/تعلیق‌شده و شناسه متعلق به کاربر دیگر.
6. تأیید اینکه کلاینت هیچ‌گاه به جدول RPC-only دسترسی مستقیم ندارد و تمام عملیات از RPCهای محدودشده انجام می‌شود.
7. ثبت خروجی SQL و شناسه حساب‌های آزمون در گزارش پذیرش؛ Secret یا توکن را در گزارش نگذارید.
