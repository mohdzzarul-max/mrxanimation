# Live backend status (Supabase project `wngvdhcllktwqopyteug`, REWIND only)

Applied 2026-12-06 after the owner approved wiping an earlier REWIND test project (old data backed up locally in the build session only). The investor/xcapital project was never accessed.

| Item | State | Evidence |
|---|---|---|
| Migrations 0001–0004 | Applied | 29 tables, RLS enabled on all 29 |
| Anonymous access | Verified | catalogue read only; orders/profiles/inventory/admin_roles/create_order/apply_payment_event/admin_dashboard all `permission denied` |
| 8 products | Inserted **unpublished**, with `inspired_by`; **no variants/prices yet** | owner must supply sizes + prices |
| Opening stock 3 | Pending variants: run `supabase/seed/0002_inspired_and_stock3.sql` (stock part) after variants exist | |
| Admin owner | Owner account in `admin_roles` (role owner) | |
| Edge functions | Deployed + reachable: create-order (JWT), billplz-callback, payment-return, reconcile-payments, send-notifications | forged/unauthenticated calls rejected; Billplz not configured → 503 |
| Auth | Email confirmation required, min password 8, redirect → payment-return page | built-in mailer is limited (~2 emails/hour) → add SMTP before real customers |
| Payments | **Disabled** | needs Billplz sandbox key, collection id, X-Signature key (`supabase secrets`), then verify one callback |
| Shipping | **Not configured** → checkout blocked | owner rates |
| Live APK guest smoke test | PASS | `test/live_smoke_test.dart` |
| Signed-in purchase, admin screens against live DB, push | NOT RUN |

Builds: `dist/live/` (per-ABI APKs, AAB, admin web zip). Keys embedded: project URL + public publishable key only.
Region is Tokyo (ap-northeast-1); not changeable in place.
