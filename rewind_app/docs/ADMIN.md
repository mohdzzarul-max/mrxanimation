# Admin: bootstrap, revoke, recovery

Authority lives **only** in the `admin_roles` table (server side). It is never read from JWT claims or user metadata (tested: metadata escalation attempts fail). There is no default password and no hard-coded admin.

## Bootstrap the first admin (owner, once)
1. In the **new REWIND** Supabase project (not the investor project), sign up normally via the app or Auth dashboard with the owner's email and verify it.
2. In the SQL editor (runs as the project owner, not reachable from the app):
```sql
insert into public.admin_roles (user_id, role)
select id, 'owner' from auth.users where email = 'OWNER_EMAIL_HERE' and email_confirmed_at is not null;
```
3. Enable MFA for the owner account in Supabase Auth settings (recommended before live).

## Add / revoke
```sql
-- add staff
insert into public.admin_roles (user_id, role) select id, 'staff' from auth.users where email = 'STAFF_EMAIL';
-- revoke immediately (takes effect on the next request; RLS and every admin RPC re-check is_admin())
update public.admin_roles set active = false where user_id = (select id from auth.users where email = 'STAFF_EMAIL');
-- then, optionally, sign the user out everywhere
delete from auth.sessions where user_id = (select id from auth.users where email = 'STAFF_EMAIL');
```
Every admin mutation (stock, fulfilment, refund, points, export, deletion processing) writes an `audit_log` row with actor, action and detail.

## Recovery if the owner loses access
Use the Supabase dashboard (project owner login) → Auth → reset the password / re-send the magic link, or run the bootstrap SQL for a new account. Keep the Supabase account itself on 2FA; it is the root of trust.

## Daily operation
Admin web (`flutter build web -t lib/admin_main.dart`, host on any static host over HTTPS; restrict origin in Supabase Auth URL settings): dashboard → orders (set packing/shipped + courier + tracking) → stock adjust (reason required) → Club points adjust (reason required) → CSV export (order number, date, status, state, total only — no names, phones or addresses).
Not yet built in the UI (use SQL/dashboard meanwhile): product create/edit/image upload, voucher/banner/shipping editors. Tables and admin write policies exist and are tested.
