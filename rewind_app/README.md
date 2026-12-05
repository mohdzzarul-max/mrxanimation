# REWIND® Official — Android app (Flutter) + Supabase backend + Admin

Edition 01. Flutter app (Android first, iOS-portable: no platform channels, no Android-only APIs), a **new, separate** Supabase backend, and a web admin (second Flutter entrypoint). Nothing here touches the investor application or its database.

| Part | Where | State |
|---|---|---|
| Customer app | `lib/` | Demo mode complete; live adapter written, **not exercised against a real Supabase project** |
| Admin web | `lib/admin/`, `lib/admin_main.dart` | Demo complete; live adapter written, untested live |
| Database | `supabase/migrations/`, `seed/` | Tested on local Postgres 16 (122 assertions + concurrency) |
| Edge functions | `supabase/functions/` | Signature logic unit-tested; **not deployed or run against Billplz** |

See `docs/QA_REPORT.md` for honest PASS / FAIL / BLOCKED / NOT RUN per item, `docs/DECISIONS.md` for choices, `docs/OWNER_SETUP.md` for what only the owner can provide, `docs/ADMIN.md` for admin bootstrap/revoke/recovery.

## Run it (demo mode — default)
```
flutter pub get
flutter run                                   # customer app, demo data (clearly labelled)
flutter run -t lib/admin_main.dart -d chrome  # admin, demo data
flutter analyze && flutter test
```
Demo mode uses an in-memory/local-storage repository and **never** contacts a server or a payment provider. Every demo price/stock/product is labelled and replaced by live data only when `REWIND_MODE=live`.

## Build
```
flutter build apk --release --split-per-abi --dart-define=REWIND_MODE=demo   # arm64 ≈19 MB
flutter build appbundle --release --dart-define=REWIND_MODE=demo
flutter build web -t lib/admin_main.dart -o build/admin --release            # admin
```
**Signing:** copy `android/key.properties.example` → `android/key.properties` with the owner's keystore (never committed). Without it, release builds are signed with the *debug* key = **test build only, do not distribute publicly**.

## Live mode
```
flutter build apk --release --split-per-abi --dart-define=REWIND_MODE=live \
  --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```
A live build without these shows a "not configured" screen — it never silently falls back to demo. Apply `supabase/migrations/*.sql` to **staging first**, then follow `docs/OWNER_SETUP.md`.

## Architecture
* `lib/core` design system (tokens, type, motion, vector bottle art), i18n (BM default, EN; identical key sets enforced by test), money (integer sen, MYR, Asia/Kuala_Lumpur).
* `lib/data` `Repository` interface → `DemoRepository` | `LiveRepository` (Supabase). UI never imports an adapter.
* Checkout is **server-authoritative**: prices, stock, shipping and voucher are recomputed on the server; payment is confirmed only by a signature-verified provider callback (never a client redirect).
* Security model: RLS default-deny; admin authority only from `admin_roles`; SECURITY DEFINER functions pin `search_path`; audited admin RPCs; opaque QR token.

## Licenses
Fonts: Space Grotesk and Manrope (SIL OFL 1.1) — `assets/licenses/OFL.txt`, also shown in the app's license page. Product bottles are original vector illustrations labelled "ILLUSTRATION". No third-party brand assets are used.
