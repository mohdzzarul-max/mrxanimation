# What only the owner can provide (nothing below is assumed approved)

The app runs fully in **demo mode** without any of this. Ask-once checklist, in the order it unblocks work:

1. **New Supabase project** (not the investor one). Apply `supabase/migrations/0001..0003` to *staging* first. Give the app only the project URL + public anon key. Configure Auth: email confirmation ON, redirect URLs, SMTP provider (may cost money — your approval).
2. **Billplz sandbox**: API key, collection ID, X-Signature key → `supabase secrets set` (never in chat/git). Deploy functions: `create-order`, `billplz-callback` (callback URL must be public HTTPS; this function has no JWT: `--no-verify-jwt`), `payment-return` (`--no-verify-jwt`), `reconcile-payments` + `send-notifications` (schedule every 5 min with header `x-cron-secret`).
   **Must verify before trusting**: the X-Signature canonicalization in `_shared/billplz.ts` was written from the documented scheme but could not be checked against the live docs/sandbox from the build environment. Run one sandbox payment and confirm the callback is accepted; then flip `app_settings.payments_enabled`. Live (`BILLPLZ_ENV=live`) stays off until you approve.
3. **Brand assets**: real wordmark, photos, approved names/descriptions/notes, sizes, prices, stock. Until then every product shows an "ILLUSTRATION" vector bottle and prices/stock come from demo data only.
4. **Shipping**: real rates for Semenanjung / Sabah / Sarawak / Labuan, couriers, alcohol-fragrance shipping restrictions, free-shipping threshold. Until set, checkout is blocked with a clear message (no invented rates in live mode).
5. **Club rules** (earn/redeem/expiry/tiers). Default: membership ID + QR only, rewards disabled, no points awarded.
6. **Support & policy**: WhatsApp, email, legal seller details, privacy notice, terms, refund/shipping policy URLs. Account deletion requests are already captured server-side; define your retention period.
7. **Firebase** (optional): separate project, Android package `com.rewind.perfumery`, add `google-services.json` and the server service-account JSON as secret `FCM_SERVICE_ACCOUNT_JSON`. Without it the in-app inbox is the notification path.
8. **Android signing**: create your own keystore (`keytool -genkeypair -v -keystore rewind-release.jks -alias rewind -keyalg RSA -keysize 2048 -validity 10000`), back it up offline, copy `android/key.properties.example` → `android/key.properties`. Every update must use the same key. Confirm the package ID `com.rewind.perfumery` is yours before the first signed release. Sideloaded APKs trigger Android's "unknown source" prompt; Play Store later is optional.
9. **iOS later**: needs Apple Developer account + a Mac for builds; code has no Android-only dependencies.
