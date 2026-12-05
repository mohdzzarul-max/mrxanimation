# Decision log

| # | Decision | Why |
|---|---|---|
| 1 | Flutter + Riverpod + go_router; Repository interface with Demo and Live adapters | One UI codebase for Android now / iOS later; demo can never leak into live and vice-versa |
| 2 | Default = demo mode; live only via `--dart-define=REWIND_MODE=live` and a missing config shows an error screen | Pack rule: demo first, labelled, no silent fallback |
| 3 | Money = integer sen; one formatter; Asia/Kuala_Lumpur for display | No float rounding; consistent totals |
| 4 | Server-authoritative checkout (`create_order` recomputes price/stock/shipping/voucher; client sends `confirmed_total_sen`) | UI-bypass safe; price-change reconfirmation |
| 5 | Stock reserved under row locks in a stable order; reservations expire only after asking Billplz | No oversell, no deadlocks, no expiring a paid order |
| 6 | Payment applied only by `apply_payment_event` from a signature-verified callback + provider re-check; duplicates idempotent, no downgrade, late payment → `needs_review`, amount mismatch rejected | Never trust client redirect |
| 7 | Provider call is outside the DB transaction; timeouts mark the attempt ambiguous and block a second attempt until reconciled | Avoid double-charge / orphan bills |
| 8 | Admin authority = `admin_roles` row only | JWT/user metadata is user-influenced |
| 9 | Club QR encodes `REWIND:M:<opaque token>` only | No personal data in a screenshot-able QR |
| 10 | Rewards disabled by default; ledger idempotent via `source_key` | Owner hasn't approved rules |
| 11 | Locale `ms` default, `en` toggle; every UI string through `Strings` (key parity test) | Pack requirement |
| 12 | Bottles are original vector illustrations labelled "ILLUSTRATION"; fonts are OFL | No third-party/brand imagery; no fake product photos |
| 13 | Debug-key fallback for release builds when no `key.properties` — labelled TEST build | Lets QA install; real signing key is the owner's |
| 14 | Admin = Flutter Web second entrypoint (shares theme/models) | One toolchain; hosted statically |
| 15 | Hero tags unique per card instance; wordmark ignores system text scale | Found by the layout matrix test |
| 16 | Display type tracking reduced after seeing W/I collide in screenshots | Visual QA |
| 17 | Investor app/DB untouched: separate folder, separate Supabase project, no shared keys | Explicit user requirement |
| 18 | Opening stock 3 per variant; "inspired by" names shown on product page behind `showInspiredBy` (lib/state.dart) | Owner instruction. Risk noted: naming other brands while selling commercially can attract trademark/comparative-advertising claims; flag is a one-line off switch, data stays in `products.inspired_by` |
