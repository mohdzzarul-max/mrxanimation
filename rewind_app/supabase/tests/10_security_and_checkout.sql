-- Run with: psql -v ON_ERROR_STOP=1 -d <db> -f 10_security_and_checkout.sql   (after stub + migrations)
\set ON_ERROR_STOP on
\set QUIET on
set client_min_messages = notice;

create or replace function pg_temp.ok(cond boolean, name text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL: %', name; end if; raise notice 'PASS: %', name; end $$;

-- run sql as a role/user and assert it raises (message contains expected text) -----------------
create or replace function pg_temp.throws(sql text, expect text, name text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then
    if position(lower(expect) in lower(sqlerrm)) > 0 then raise notice 'PASS: %  [%]', name, sqlerrm; return; end if;
    raise exception 'FAIL: % (wrong error: %)', name, sqlerrm;
  end;
  raise exception 'FAIL: % (no error raised)', name;
end $$;


create or replace function pg_temp.affected(sql text) returns int language plpgsql as $$
declare n int; begin execute sql; get diagnostics n = row_count; return n; end $$;

-- ================= fixtures (as superuser) =================
reset role;
insert into auth.users(id,email,email_confirmed_at) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a@t.test',now()),
 ('bbbbbbbb-0000-0000-0000-000000000002','b@t.test',now()),
 ('cccccccc-0000-0000-0000-000000000003','c@t.test',null),
 ('dddddddd-0000-0000-0000-000000000004','admin@t.test',now()),
 ('eeeeeeee-0000-0000-0000-000000000005','evil@t.test',now());
update auth.users set raw_user_meta_data = '{"role":"admin","is_admin":true}' where email='evil@t.test';
insert into public.admin_roles(user_id, role) values ('dddddddd-0000-0000-0000-000000000004','owner');

insert into public.products(id,slug,name,active) values
 ('11111111-1111-1111-1111-111111111111','p-live','LIVE',true),
 ('22222222-2222-2222-2222-222222222222','p-draft','DRAFT',false);
insert into public.variants(id,product_id,size_ml,price_sen,active) values
 ('10000000-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111',50,5900,true),
 ('10000000-0000-0000-0000-000000000002','11111111-1111-1111-1111-111111111111',10,1900,true),
 ('20000000-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222',50,5900,true);
update public.inventory set on_hand=3 where variant_id='10000000-0000-0000-0000-000000000001';
update public.inventory set on_hand=0 where variant_id='10000000-0000-0000-0000-000000000002';
update public.inventory set on_hand=9 where variant_id='20000000-0000-0000-0000-000000000001';
insert into public.shipping_rules(region,fee_sen,threshold_sen,active) values ('west',800,15000,true),('sabah',1500,15000,true);
insert into public.app_settings(key,value,is_public) values ('payments_enabled','true',false),('whatsapp','"60123456789"',true);
insert into public.vouchers(code,kind,value,min_spend_sen,max_uses,per_user_limit,active) values ('SAVE10','fixed',1000,8000,1,1,true),('OFF','fixed',500,0,5,1,false);
insert into public.addresses(id,user_id,recipient,phone,line1,city,postcode,state) values
 ('a1a1a1a1-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','A','0123456789','1 Jln','KL','50000','Kuala Lumpur'),
 ('b1b1b1b1-0000-0000-0000-000000000002','bbbbbbbb-0000-0000-0000-000000000002','B','0123456780','2 Jln','KK','88000','Sabah'),
 ('c1c1c1c1-0000-0000-0000-000000000003','cccccccc-0000-0000-0000-000000000003','C','0123456781','3 Jln','KL','50000','Kuala Lumpur');

-- ================= schema hygiene =================
select pg_temp.ok((select count(*)=0 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r' and not c.relrowsecurity), 'RLS enabled on every public table');
select pg_temp.ok((select count(*)=0 from information_schema.role_table_grants where table_schema='public' and grantee in ('anon') and privilege_type in ('INSERT','UPDATE','DELETE')), 'anon has no write grants');
select pg_temp.ok((select count(*)=0 from information_schema.role_table_grants where table_schema='public' and grantee='authenticated' and privilege_type in ('INSERT','UPDATE','DELETE') and table_name in ('orders','order_items','payment_attempts','payment_events','inventory','inventory_movements','stock_reservations','points_ledger','members','shipments','audit_log','admin_roles','voucher_redemptions')), 'clients cannot write orders/payments/stock/points/members/audit/admin_roles');
select pg_temp.ok((select count(*)=0 from information_schema.routine_privileges where routine_schema='public' and grantee in ('anon','PUBLIC') and routine_name in ('create_order','apply_payment_event','admin_adjust_stock','admin_set_fulfillment','register_payment_attempt','expire_order','check_rate_limit','_compute_quote')), 'sensitive functions not executable by anon/PUBLIC');
select pg_temp.ok((select count(*)=0 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prosecdef and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')), 'all SECURITY DEFINER functions pin search_path');

-- ================= anonymous =================
set role anon;
select pg_temp.ok((select count(*)=1 from public.products), 'anon sees only published products');
select pg_temp.ok((select count(*)=2 from public.variants), 'anon sees only published variants');
select pg_temp.throws('select * from public.orders','permission denied','anon cannot read orders');
select pg_temp.throws('select * from public.inventory','permission denied','anon cannot read raw inventory');
select pg_temp.throws('select * from public.members','permission denied','anon cannot read members (no public QR lookup)');
select pg_temp.throws('select * from public.vouchers','permission denied','anon cannot list vouchers');
select pg_temp.throws($$insert into public.products(slug,name) values ('x','X')$$,'permission denied','anon cannot insert products');
select pg_temp.throws($$select public.create_order(null,'{}','k',0)$$,'permission denied','anon cannot call create_order');
select pg_temp.throws($$select public.apply_payment_event('e','b',true,1)$$,'permission denied','anon cannot call apply_payment_event');
select pg_temp.throws($$select public.admin_dashboard(current_date,current_date)$$,'permission denied','anon cannot call admin RPC');
select pg_temp.ok((select (public.public_config()->>'payments_enabled')::boolean), 'public_config readable');
select pg_temp.ok((select public.public_config()->>'whatsapp')='60123456789', 'public setting exposed');
select pg_temp.ok((select (public.quote_order('{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}]}'))->>'subtotal_sen')::int=5900, 'guest can quote (no login for cart)');
select pg_temp.ok((select (public.quote_order('{"lines":[{"variant_id":"20000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}]}'))->'lines'->0->>'issue')='inactive', 'unpublished product is inactive in quote');
reset role;

-- ================= user separation + privilege escalation =================
-- create an order for A and B via service role first
set role service_role;
select pg_temp.ok((public.create_order('aaaaaaaa-0000-0000-0000-000000000001', '{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}', 'idem-a-0001', 6700)->>'existing')='false', 'service creates order for A (total 5900+800)');
reset role;
select pg_temp.ok((select payment_status='pending' and total_sen=6700 and subtotal_sen=5900 and shipping_sen=800 from public.orders), 'order stored pending with server-computed total in sen');
select pg_temp.ok((select reserved=1 and on_hand=3 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'stock reserved, on_hand untouched until paid');

set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.ok((select count(*)=1 from public.orders), 'user A sees own order');
select pg_temp.ok((select count(*)=1 from public.order_items), 'user A sees own order items');
select pg_temp.ok((select count(*)=1 from public.addresses), 'user A sees only own addresses');
select pg_temp.throws($$insert into public.orders(public_order_no,user_id,idempotency_key,address_snapshot,subtotal_sen,shipping_sen,discount_sen,total_sen,expires_at) values ('X','aaaaaaaa-0000-0000-0000-000000000001','k','{}',1,0,0,1,now())$$,'permission denied','user cannot insert orders directly');
select pg_temp.throws($$update public.orders set payment_status='paid'$$,'permission denied','user cannot mark own order paid');
select pg_temp.throws($$update public.inventory set on_hand=999$$,'permission denied','user cannot change stock');
select pg_temp.ok(pg_temp.affected($$update public.variants set price_sen=1$$)=0, 'user cannot change prices (RLS: 0 rows updated)');
select pg_temp.ok(pg_temp.affected($$update public.products set name='HACK'$$)=0, 'user cannot edit products (RLS: 0 rows updated)');
select pg_temp.ok(pg_temp.affected($$update public.shipping_rules set fee_sen=0$$)=0, 'user cannot edit shipping rules');
select pg_temp.ok(pg_temp.affected($$update public.vouchers set active=true$$)=0, 'user cannot edit vouchers');
select pg_temp.throws($$insert into public.variants(product_id,size_ml,price_sen) values ('11111111-1111-1111-1111-111111111111',100,1)$$,'row-level security','user cannot insert variants');
select pg_temp.throws($$insert into public.points_ledger(member_user_id,delta,reason,source_key) values ('aaaaaaaa-0000-0000-0000-000000000001',999,'x','k')$$,'permission denied','user cannot award themselves points');
select pg_temp.throws($$insert into public.admin_roles(user_id,role) values ('aaaaaaaa-0000-0000-0000-000000000001','owner')$$,'permission denied','user cannot grant themselves admin');
select pg_temp.throws($$update public.profiles set user_id='bbbbbbbb-0000-0000-0000-000000000002'$$,'permission denied','user cannot rewrite profile ownership');
select pg_temp.ok((select not public.is_admin()), 'user A is not admin');
select pg_temp.throws($$select public.admin_adjust_stock('10000000-0000-0000-0000-000000000001', 5, 'cheating')$$,'forbidden','user cannot call admin_adjust_stock');
select pg_temp.throws($$select public.admin_export_orders_csv(current_date-30,current_date)$$,'forbidden','user cannot export orders');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{}','kkkkkkkk',1)$$,'permission denied','user cannot call create_order directly');
select pg_temp.ok((select count(*)=0 from public.audit_log), 'user cannot read audit log (RLS)');
select pg_temp.ok((select count(*)=0 from public.payment_attempts), 'user cannot read payment attempts');
-- quote cannot be abused to read another user's address (state from someone else's address id is ignored)
select pg_temp.ok((select (public.quote_order('{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002"}')->>'shipping_known')::boolean is not true), 'quote ignores another user''s address');
reset role;

set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*)=0 from public.orders), 'user B cannot see A''s orders');
select pg_temp.ok((select count(*)=0 from public.order_items), 'user B cannot see A''s order items');
select pg_temp.ok((select count(*)=1 from public.addresses), 'user B sees only own address');
reset role;

-- metadata escalation attempt
set role authenticated; set request.jwt.claim.sub = 'eeeeeeee-0000-0000-0000-000000000005';
select pg_temp.ok((select not public.is_admin()), 'user_metadata role=admin does NOT grant admin');
select pg_temp.throws($$select public.admin_dashboard(current_date,current_date)$$,'forbidden','metadata-escalated user blocked from admin RPC');
select pg_temp.ok((select count(*)=0 from public.inventory), 'metadata-escalated user cannot read inventory');
reset role;

-- unverified email cannot create orders / get member id
set role authenticated; set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-000000000003';
select pg_temp.ok((public.ensure_member()) is null, 'unverified user gets no member ID');
reset role;
set role service_role;
select pg_temp.throws($$select public.create_order('cccccccc-0000-0000-0000-000000000003','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"c1c1c1c1-0000-0000-0000-000000000003"}','idem-c-00001',6700)$$,'email_not_verified','unverified email cannot place order');
reset role;

-- ================= checkout validation (server authority) =================
set role service_role;
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-0002',100)$$,'price_changed','tampered total rejected (client price never trusted)');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000002","qty":1,"seen_price_sen":1900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-0003',2700)$$,'stock_changed','out-of-stock variant blocked');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"20000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-0004',6700)$$,'stock_changed','unpublished product cannot be ordered');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":-1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-0005',100)$$,'invalid_quantity','negative quantity rejected');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002"}','idem-a-0006',6700)$$,'address_required','cannot use another user''s address');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001","voucher":"NOPE"}','idem-a-0007',6700)$$,'voucher_invalid','invalid voucher blocked');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001","voucher":"SAVE10"}','idem-a-0008',6700)$$,'voucher_invalid','voucher min spend enforced');
-- idempotency
select pg_temp.ok((public.create_order('aaaaaaaa-0000-0000-0000-000000000001', '{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}', 'idem-a-0001', 6700)->>'existing')='true', 'same idempotency key returns same order');
reset role;
select pg_temp.ok((select count(*)=1 from public.orders), 'only one order despite repeated key');
select pg_temp.ok((select reserved=1 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'repeated key did not double-reserve');

-- last-stock contention: 3 on hand, A holds 1, B asks 3 -> must fail; B asks 2 -> ok; then A asks 1 -> fail
set role service_role;
select pg_temp.throws($$select public.create_order('bbbbbbbb-0000-0000-0000-000000000002','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":3,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002"}','idem-b-0001',19200)$$,'stock_changed','cannot reserve more than available (3 on hand, 1 reserved)');
select pg_temp.ok((public.create_order('bbbbbbbb-0000-0000-0000-000000000002','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":2,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002"}','idem-b-0002',13300)->>'existing')='false', 'B reserves the remaining 2 (11800+1500)');
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-0009',6700)$$,'stock_changed','nothing left: reserved==on_hand blocks oversell');
reset role;
select pg_temp.ok((select reserved=3 and on_hand=3 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'reserved never exceeds on_hand');

-- ================= payment state machine =================
set role service_role;
select public.register_payment_attempt(o.id,'att-a-1') from public.orders o where o.public_order_no is not null and user_id='aaaaaaaa-0000-0000-0000-000000000001';
select public.set_attempt_bill(a.id,'BILL-A-1','https://pay.example/BILL-A-1') from public.payment_attempts a where idempotency_key='att-a-1';
select public.register_payment_attempt(o.id,'att-b-1') from public.orders o where user_id='bbbbbbbb-0000-0000-0000-000000000002';
select public.set_attempt_bill(a.id,'BILL-B-1','https://pay.example/BILL-B-1') from public.payment_attempts a where idempotency_key='att-b-1';

select pg_temp.ok(public.apply_payment_event('ev-unknown','BILL-NOPE',true,6700)='unknown_bill', 'unknown bill rejected');
select pg_temp.ok(public.apply_payment_event('ev-amt','BILL-A-1',true,100)='rejected_amount', 'mismatched amount rejected');
reset role;
select pg_temp.ok((select payment_status='pending' and review_flag='amount_mismatch' from public.orders where user_id='aaaaaaaa-0000-0000-0000-000000000001'), 'amount mismatch leaves order unpaid + flagged');
set role service_role;
select pg_temp.ok(public.apply_payment_event('ev-a-paid','BILL-A-1',true,6700)='applied', 'valid paid event applied');
select pg_temp.ok(public.apply_payment_event('ev-a-paid','BILL-A-1',true,6700)='duplicate', 'duplicate callback harmless');
select pg_temp.ok(public.apply_payment_event('ev-a-paid-2','BILL-A-1',true,6700)='ignored', 'second paid event (new key) does not re-apply');
select pg_temp.ok(public.apply_payment_event('ev-a-late-fail','BILL-A-1',false,6700)='ignored', 'stale unpaid event cannot downgrade paid order');
reset role;
select pg_temp.ok((select payment_status='paid' and paid_at is not null from public.orders where user_id='aaaaaaaa-0000-0000-0000-000000000001'), 'order is paid');
select pg_temp.ok((select on_hand=2 and reserved=2 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'stock committed exactly once (on_hand 3->2, reserved 3->2)');
select pg_temp.ok((select count(*)=1 from public.inventory_movements where reason='sale'), 'exactly one sale movement');
select pg_temp.ok((select count(*)=1 from public.notification_outbox where dedupe_key like 'order_paid:%'), 'notification enqueued exactly once');
select pg_temp.ok((select count(*)=0 from public.points_ledger), 'no points awarded while reward rules are disabled');

-- user B: failed payment releases reservation; user cannot revive via later paid callback without review
set role service_role;
select pg_temp.ok(public.apply_payment_event('ev-b-fail','BILL-B-1',false,13300)='applied', 'failed payment applied');
reset role;
select pg_temp.ok((select payment_status='failed' from public.orders where user_id='bbbbbbbb-0000-0000-0000-000000000002'), 'order marked failed');
select pg_temp.ok((select on_hand=2 and reserved=0 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'failed payment released reservation (reserved 2->... A committed, B released)');
set role service_role;
select pg_temp.ok(public.apply_payment_event('ev-b-late','BILL-B-1',true,13300)='late_payment', 'late payment after release is parked for review');
reset role;
select pg_temp.ok((select payment_status='needs_review' and review_flag='late_payment' from public.orders where user_id='bbbbbbbb-0000-0000-0000-000000000002'), 'late payment -> needs_review (no oversell)');
select pg_temp.ok((select on_hand=2 and reserved=0 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'late payment did not touch stock');
select pg_temp.ok((select count(*)>=1 from public.notification_outbox where kind='owner_alert'), 'owner alert enqueued');

-- expiry
set role service_role;
select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-exp1',6700);
select pg_temp.ok(not public.expire_order((select id from public.orders where idempotency_key='idem-a-exp1')), 'unexpired order is not expired');
reset role;
update public.orders set expires_at = now() - interval '1 minute' where idempotency_key='idem-a-exp1';
set role service_role;
select pg_temp.ok(public.expire_order((select id from public.orders where idempotency_key='idem-a-exp1')), 'expired order released');
reset role;
select pg_temp.ok((select on_hand=2 and reserved=0 from public.inventory where variant_id='10000000-0000-0000-0000-000000000001'), 'expiry released stock');
select pg_temp.ok((select payment_status='expired' from public.orders where idempotency_key='idem-a-exp1'), 'order marked expired');

-- ambiguous create must be reconciled before another attempt (no duplicate charge)
set role service_role;
select public.create_order('bbbbbbbb-0000-0000-0000-000000000002','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002"}','idem-b-amb01',7400);
select public.register_payment_attempt((select id from public.orders where idempotency_key='idem-b-amb01'),'att-amb-1');
select public.mark_attempt_ambiguous((select id from public.payment_attempts where idempotency_key='att-amb-1'));
select pg_temp.throws($$select public.register_payment_attempt((select id from public.orders where idempotency_key='idem-b-amb01'),'att-amb-2')$$,'reconcile_required','ambiguous attempt blocks a second attempt until reconciled');
reset role;

-- ================= club / points idempotency =================
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.ok((public.ensure_member()->>'member_code') = (public.ensure_member()->>'member_code'), 'member code stable across calls');
select pg_temp.ok(length(public.ensure_member()->>'qr_token') >= 32 and (public.ensure_member()->>'qr_token') !~ '@', 'qr token opaque (no personal data)');
select pg_temp.throws($$select * from public.members where user_id <> auth.uid() limit 1 for update$$, 'permission denied', 'cannot lock/modify other members');
reset role;
select pg_temp.ok((select count(*)=1 from public.members), 'one member row');

-- ================= admin =================
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
select pg_temp.ok(public.is_admin(), 'admin recognised from admin_roles');
select pg_temp.ok((select count(*)>=3 from public.orders), 'admin can read all orders');
select pg_temp.throws($$select public.admin_adjust_stock('10000000-0000-0000-0000-000000000001', 5, '')$$,'reason_required','stock adjustment requires a reason');
select public.admin_adjust_stock('10000000-0000-0000-0000-000000000001', 5, 'Restock batch 1');
select pg_temp.throws($$select public.admin_adjust_stock('10000000-0000-0000-0000-000000000001', -999, 'oops')$$,'check','cannot adjust below reserved/zero');
select pg_temp.throws($$select public.admin_set_fulfillment((select id from public.orders where idempotency_key='idem-a-0001'),'shipped','J&T','12345678')$$,'invalid_transition','cannot skip fulfilment steps');
select public.admin_set_fulfillment((select id from public.orders where idempotency_key='idem-a-0001'),'packing');
select pg_temp.throws($$select public.admin_set_fulfillment((select id from public.orders where idempotency_key='idem-a-0001'),'shipped','J&T','')$$,'tracking_required','shipping needs courier + tracking');
select public.admin_set_fulfillment((select id from public.orders where idempotency_key='idem-a-0001'),'shipped','J&T','JT1234567890');
select pg_temp.throws($$select public.admin_set_fulfillment((select id from public.orders where idempotency_key='idem-b-0002'),'packing')$$,'not_paid','unpaid order cannot be fulfilled');
select pg_temp.ok((select count(*)>=3 from public.audit_log), 'admin actions audited');
select pg_temp.ok((select (public.admin_dashboard(current_date-1,current_date+1)->>'paid_orders')::int=1), 'dashboard counts paid orders only');
select pg_temp.ok((select (public.admin_dashboard(current_date-1,current_date+1)->'top_sellers'->0->>'qty')::int=1), 'top sellers by paid quantity');
select pg_temp.ok((select position('RW-' in public.admin_export_orders_csv(current_date-1,current_date+1))>0), 'CSV export works for admin');
select pg_temp.ok((select position('"60123' in public.admin_export_orders_csv(current_date-1,current_date+1))=0 and position('0123456789' in public.admin_export_orders_csv(current_date-1,current_date+1))=0), 'CSV export omits phone/address PII');
reset role;
select pg_temp.ok((select count(*)=1 from public.shipments where tracking_no='JT1234567890'), 'shipment stored');
select pg_temp.ok(public.csv_safe('=HYPERLINK("http://x")')='"''=HYPERLINK(""http://x"")"', 'CSV formula injection neutralised (=)');
select pg_temp.ok(public.csv_safe('@SUM(1)')='"''@SUM(1)"' and public.csv_safe('+1')='"''+1"' and public.csv_safe('-1')='"''-1"', 'CSV injection neutralised (@ + -)');
select pg_temp.ok(public.csv_safe('Ali, "Bob"')='"Ali, ""Bob"""', 'CSV quoting');

-- revoked admin loses access immediately
update public.admin_roles set active=false where user_id='dddddddd-0000-0000-0000-000000000004';
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
select pg_temp.throws($$select public.admin_dashboard(current_date,current_date)$$,'forbidden','revoked admin blocked at once');
reset role;
update public.admin_roles set active=true where user_id='dddddddd-0000-0000-0000-000000000004';

-- rewards enabled: award once; refund reverses once; restock only on approved return
update public.reward_rules set enabled=true, points_per_rm=2 where id=1;
set role service_role;
select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":1,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001"}','idem-a-pts01',6700);
select public.register_payment_attempt((select id from public.orders where idempotency_key='idem-a-pts01'),'att-pts');
select public.set_attempt_bill((select id from public.payment_attempts where idempotency_key='att-pts'),'BILL-PTS','https://pay.example/p');
select public.apply_payment_event('ev-pts','BILL-PTS',true,6700);
select public.apply_payment_event('ev-pts-2','BILL-PTS',true,6700);
reset role;
select pg_temp.ok((select sum(delta)=118 from public.points_ledger), 'points awarded once: floor(RM59.00)*2 = 118 (shipping excluded)');
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
select public.admin_mark_refunded((select id from public.orders where idempotency_key='idem-a-pts01'), true, 'customer return approved');
reset role;
select pg_temp.ok((select sum(delta)=0 from public.points_ledger), 'refund reverses points');
select pg_temp.ok((select count(*)=2 from public.points_ledger), 'ledger append-only: earn + reverse');
select pg_temp.ok((select payment_status='refunded' from public.orders where idempotency_key='idem-a-pts01'), 'order refunded');
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
select pg_temp.throws($$select public.admin_mark_refunded((select id from public.orders where idempotency_key='idem-a-pts01'), false, 'again')$$,'invalid_transition','double refund blocked');
select public.admin_adjust_points('aaaaaaaa-0000-0000-0000-000000000001', 50, 'goodwill');
reset role;
select pg_temp.ok((select sum(delta)=50 from public.points_ledger), 'manual adjustment recorded with reason');

-- voucher: single use consumed once
set role service_role;
select pg_temp.ok((public.create_order('bbbbbbbb-0000-0000-0000-000000000002','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":2,"seen_price_sen":5900}],"address_id":"b1b1b1b1-0000-0000-0000-000000000002","voucher":"save10"}','idem-b-vch01',12300)->>'existing')='false', 'voucher applied (11800-1000+1500=12300)');
reset role;
select pg_temp.ok((select state='reserved' from public.voucher_redemptions), 'voucher usage reserved');
set role service_role;
select pg_temp.throws($$select public.create_order('aaaaaaaa-0000-0000-0000-000000000001','{"lines":[{"variant_id":"10000000-0000-0000-0000-000000000001","qty":2,"seen_price_sen":5900}],"address_id":"a1a1a1a1-0000-0000-0000-000000000001","voucher":"SAVE10"}','idem-a-vch01',11800)$$,'voucher_invalid','max_uses=1 voucher cannot be reused while reserved');
reset role;

-- account deletion request + deletion keeps order records
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.request_account_deletion(); select public.request_account_deletion();
select pg_temp.ok((select count(*)=1 from public.deletion_requests), 'deletion request recorded once');
reset role;
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
select public.admin_process_deletion((select id from public.deletion_requests limit 1));
reset role;
select pg_temp.ok((select count(*)=0 from auth.users where email='a@t.test') and (select count(*)=0 from public.addresses where user_id='aaaaaaaa-0000-0000-0000-000000000001'), 'deletion removes profile data');
select pg_temp.ok((select count(*)>=1 from public.orders where user_id is null), 'order records retained, detached from the deleted user');
\echo ALL SQL TESTS PASSED
