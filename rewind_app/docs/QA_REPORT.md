# QA report — REWIND Official (build 1.0.0+1, demo mode)

Statuses: PASS / FAIL / BLOCKED (cannot be done in the build container) / NOT RUN (not attempted). Demo and production are separate: **nothing here has been tested against real Supabase, Billplz, Firebase, a physical device or an emulator.**
Toolchain: Flutter 3.50.2 / Dart 3.14.2, Android SDK 36 / Build-Tools 36, JDK 17, Postgres 16 (local), Chromium (Playwright) for web renders.

## Build
| Item | Status | Evidence |
|---|---|---|
| `flutter analyze` | PASS | "No issues found" |
| Unit + widget tests | PASS | 39 tests (i18n parity, demo repo state machine incl. concurrency, shop smoke, admin API, layout matrix) |
| Release APK per ABI | PASS | arm64 19.3 MB, armv7 17.1 MB, x86_64 20.6 MB; universal 55.1 MB; `dist/apk/SHA256SUMS.txt` |
| AAB | PASS (built) | 54.2 MB `dist/app-release.aab`; not uploaded anywhere |
| Package ID / label / permissions | PASS | `com.rewind.perfumery`, label REWIND, INTERNET + VIBRATE only (aapt2 badging) |
| No secrets in APK | PASS | grep for service_role / BILLPLZ_API_KEY / JWT prefix: none; app only ever holds the public anon key |
| **Release signing** | **FAIL (by design, owner action)** | Signed with the Android **debug** certificate → TEST BUILD ONLY. No owner key exists. |
| Update-install with same signature | NOT RUN | needs a device and the owner's key |
| Launch on emulator / real device | **BLOCKED** | no emulator/device in container. Web (Chromium) renders of the same Dart code were inspected instead |
| Dependency/security audit | PARTIAL | `pub get` reports 5 newer-but-incompatible packages; no automated CVE scan run |

## UI
| Item | Status | Evidence |
|---|---|---|
| Primary screens implemented | PASS | splash, home, shop (search/sort/filter), product, cart, auth, checkout, payment result, orders, club, account, addresses, inbox; screenshots in `dist/screenshots` (web render) |
| 360 / 412 widths × text scale 1.0/1.3/2.0 × ms/en | PASS | `test/layout_matrix_test.dart` (12 cases, all four tabs + product open, no overflow). Found/fixed: splash wordmark, club card, section header |
| Landscape | NOT RUN |
| TalkBack, contrast audit, keyboard traversal | NOT RUN (labels/48dp targets implemented, not verified with a screen reader) |
| Reduced motion | PARTIAL: code honours `disableAnimations`; not exercised on device |
| Slow network / airplane mode | PARTIAL: demo `simulateOffline` covered by unit test; real device NOT RUN |
| Performance on hardware | BLOCKED |

## Guest / auth / cart / checkout (demo repository)
| Item | Status |
|---|---|
| Guest browse/search/filter, login gate on checkout (render-verified) | PASS |
| Sign-up/verify/login/reset/logout, session restore | PASS (demo; unit tests). Live Supabase Auth: BLOCKED |
| Cart persistence, qty limits, OOS blocked, price-change reconfirm | PASS (unit tests) |
| Region shipping, voucher rules, free-shipping threshold | PASS (demo rates are placeholders, not owner data) |
| Last-item concurrency (one winner) | PASS (demo repo test + real Postgres multi-session test) |

## Backend (local Postgres 16, Supabase auth/storage stubbed by `tests/00_supabase_stub.sql`)
| Item | Status | Evidence |
|---|---|---|
| Migrations apply cleanly | PASS | 0001–0003 |
| Anon / user A / user B / admin separation, RLS on all tables | PASS | 122 assertions (`supabase/tests/run.sh`) |
| Metadata role-escalation attempts | PASS | |
| Server validation with UI bypassed (tampered price, qty, total) | PASS | |
| Payment state machine: duplicate, out-of-order, no-downgrade, late payment→needs_review, amount mismatch, unknown bill, ambiguous attempt blocks retry | PASS | |
| Idempotent stock / voucher / points / outbox | PASS | |
| Refund, admin adjust w/ reason, audit log, CSV injection + least-PII export, account deletion | PASS | |
| Concurrent checkout / callback sessions | PASS | `20_concurrency.sh` |
| Storage bucket policies | PARTIAL: policies written; real Storage service NOT RUN |
| Real Supabase project (staging) | **BLOCKED** (needs owner project) |

## Payments / edge functions
| Item | Status |
|---|---|
| Signature module (valid, tampered amount/flag, injected param, wrong key, missing, case, constant-time compare, env guards) | PASS (11 Node tests) |
| **Billplz X-Signature canonicalization correctness** | **BLOCKED / UNVERIFIED** — written from the documented scheme; docs host unreachable here. Confirm with one sandbox callback before enabling payments |
| create-order / callback / reconcile / return / notifications functions | Written; **never deployed or executed** (no Deno runtime/Supabase here) |
| Sandbox success/failure/cancel/timeout, redirect-lost, callback-without-client | BLOCKED |
| Real money | Not attempted, by rule |
| FCM push | BLOCKED (no Firebase project); inbox fallback implemented |

## Admin
| Item | Status |
|---|---|
| Role-gated login, dashboard, orders + fulfilment, stock adjust, club points, marketing view, settings view, CSV export | PASS in demo (renders + 4 unit tests); live RPC mapping NOT RUN |
| Product create/edit/publish, image upload, voucher/banner/shipping **editors** | **NOT BUILT** in UI (DB tables, RLS and bucket exist) — use SQL/dashboard for now |
| Server-side role enforcement | PASS (SQL tests) |

## Production gate (not met — distribute as test build only)
Missing owner inputs: real products/photos/prices/stock, shipping rates, policies/support contacts, Billplz activation, Supabase project, signing key. Demo data is visibly labelled throughout. See `docs/OWNER_SETUP.md`.

## Known gaps / risks
1. Never run on an Android runtime; web render ≠ device (fonts, safe areas, haptics, back gesture untested on device).
2. Billplz signature scheme unverified; edge functions undeployed.
3. Admin lacks product/image/voucher editors.
4. Fat 55 MB universal APK; use per-ABI split (19 MB arm64) for phones.
