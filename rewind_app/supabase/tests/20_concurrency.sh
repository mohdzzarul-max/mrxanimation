#!/usr/bin/env bash
# Real concurrent sessions: (1) two buyers race for the last stock; (2) the same paid callback delivered concurrently.
set -euo pipefail
cd "$(dirname "$0")/.."
DB=rw_conc
psql -q -c "drop database if exists $DB" -c "create database $DB"
for f in tests/00_supabase_stub.sql migrations/*.sql; do psql -v ON_ERROR_STOP=1 -q -d $DB -f "$f" >/dev/null; done
psql -v ON_ERROR_STOP=1 -q -d $DB <<'SQL'
insert into auth.users(id,email,email_confirmed_at) values ('aaaaaaaa-0000-0000-0000-000000000001','a@t',now()),('bbbbbbbb-0000-0000-0000-000000000002','b@t',now());
insert into public.products(id,slug,name,active) values ('11111111-1111-1111-1111-111111111111','p-conc','P',true);
insert into public.variants(id,product_id,size_ml,price_sen,active) values ('10000000-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111',50,5900,true);
update public.inventory set on_hand=3;
insert into public.shipping_rules values ('west',800,null,true);
insert into public.app_settings values ('payments_enabled','true',false);
insert into public.addresses(id,user_id,recipient,phone,line1,city,postcode,state) values
 ('a1a1a1a1-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','A','0123456789','1','KL','50000','Kuala Lumpur'),
 ('b1b1b1b1-0000-0000-0000-000000000002','bbbbbbbb-0000-0000-0000-000000000002','B','0123456789','1','KL','50000','Kuala Lumpur');
SQL
call() { # uid addr key  -> prints OK or error code
  psql -At -d $DB -c "begin; select 'OK' from (select public.create_order('$1','{\"lines\":[{\"variant_id\":\"10000000-0000-0000-0000-000000000001\",\"qty\":2,\"seen_price_sen\":5900}],\"address_id\":\"$2\"}','$3',12600)) x; select pg_sleep(1); commit;" 2>&1 | grep -E "OK|ERROR" | sed 's/.*ERROR: *//' | head -1
}
r1=$(call aaaaaaaa-0000-0000-0000-000000000001 a1a1a1a1-0000-0000-0000-000000000001 conc-key-a1 &) 
( sleep 0.3; call bbbbbbbb-0000-0000-0000-000000000002 b1b1b1b1-0000-0000-0000-000000000002 conc-key-b1 > /tmp/rw_conc_b.txt ) &
wait
ok=$(psql -At -d $DB -c "select count(*) from orders")
res=$(psql -At -d $DB -c "select on_hand||'/'||reserved from inventory")
echo "orders created: $ok (expected 1); on_hand/reserved: $res (expected 3/2)"
[ "$ok" = "1" ] && [ "$res" = "3/2" ] && echo "PASS: last-stock race -> exactly one reservation" || { echo "FAIL: last-stock race"; exit 1; }

# concurrent duplicate callbacks
oid=$(psql -At -d $DB -c "select id from orders limit 1")
psql -At -d $DB -c "select public.register_payment_attempt('$oid','att-c-1')" >/dev/null
psql -At -d $DB -c "select public.set_attempt_bill(id,'BILL-C','https://pay.example/c') from payment_attempts" >/dev/null
for i in 1 2 3 4 5 6; do psql -At -d $DB -c "select public.apply_payment_event('same-event','BILL-C',true,12600)" > /tmp/rw_cb_$i.txt & done; wait
applied=$(cat /tmp/rw_cb_*.txt | grep -c "^applied$" || true); dup=$(cat /tmp/rw_cb_*.txt | grep -c '^duplicate$' || true)
for i in 1 2 3 4 5 6; do psql -At -d $DB -c "select public.apply_payment_event('ev-'||$i,'BILL-C',true,12600)" > /tmp/rw_cb2_$i.txt & done; wait
res=$(psql -At -d $DB -c "select on_hand||'/'||reserved from inventory"); mv=$(psql -At -d $DB -c "select count(*) from inventory_movements where reason='sale'")
echo "same-key callbacks: applied=$applied duplicate=$dup; after 6 more distinct paid events on_hand/reserved=$res sale_movements=$mv"
[ "$applied" = "1" ] && [ "$dup" = "5" ] && [ "$res" = "1/0" ] && [ "$mv" = "1" ] && echo "PASS: concurrent callbacks apply stock exactly once" || { echo "FAIL: concurrent callbacks"; exit 1; }
