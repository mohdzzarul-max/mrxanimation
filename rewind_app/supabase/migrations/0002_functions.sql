-- Business logic lives server-side. Clients cannot write prices, stock, payment, points or order status.

-- ---------- helpers ----------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.admin_roles r where r.user_id = auth.uid() and r.active);
$$;

create or replace function public._audit(p_action text, p_target text, p_meta jsonb default '{}') returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.audit_log(actor, action, target, meta) values (auth.uid(), p_action, p_target, coalesce(p_meta,'{}'));
$$;

create or replace function public._region_for_state(p_state text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case
    when p_state in ('Johor','Kedah','Kelantan','Melaka','Negeri Sembilan','Pahang','Perak','Perlis','Pulau Pinang','Selangor','Terengganu','Kuala Lumpur','Putrajaya') then 'west'
    when p_state = 'Sabah' then 'sabah'
    when p_state = 'Sarawak' then 'sarawak'
    when p_state = 'Labuan' then 'labuan'
    else null end;
$$;

create or replace function public.csv_safe(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  -- CSV/formula injection protection: neutralise leading = + - @ TAB CR; quote and escape.
  select '"' || replace(case when p ~ '^[=+\-@\t\r]' then '''' || p else coalesce(p,'') end, '"', '""') || '"';
$$;

-- ---------- new user bootstrap ----------
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.profiles(user_id, display_name, policy_accepted_at)
  values (new.id, left(coalesce(new.raw_user_meta_data->>'name',''), 120),
          case when (new.raw_user_meta_data->>'policy_accepted') = 'true' then now() end)
  on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
create trigger products_touch before update on public.products for each row execute function public.touch_updated_at();

create or replace function public.ensure_inventory_row() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin insert into public.inventory(variant_id) values (new.id) on conflict do nothing; return new; end $$;
create trigger variants_inventory after insert on public.variants for each row execute function public.ensure_inventory_row();

-- Generic audit for admin-managed config tables (ids only, no secrets).
create or replace function public._audit_trigger() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.audit_log(actor, action, target, meta)
  values (auth.uid(), lower(tg_op) || ':' || tg_table_name, coalesce((to_jsonb(case when tg_op='DELETE' then old else new end)->>'id'), (to_jsonb(case when tg_op='DELETE' then old else new end)->>'key'), (to_jsonb(case when tg_op='DELETE' then old else new end)->>'region')), '{}');
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['products','variants','banners','vouchers','shipping_rules','app_settings','admin_roles','rewards','reward_rules','product_images'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public._audit_trigger()', t || '_audit', t);
  end loop;
end $$;

-- ---------- public views / config ----------
create view public.variant_availability as
  select v.id as variant_id, greatest(i.on_hand - i.reserved, 0) as available
  from public.variants v join public.products p on p.id = v.product_id and p.active
  join public.inventory i on i.variant_id = v.id
  where v.active;

create view public.product_sales as
  select v.product_id, sum(oi.quantity)::int as paid_qty
  from public.order_items oi
  join public.orders o on o.id = oi.order_id and o.payment_status = 'paid'   -- refunded/cancelled/expired excluded
  join public.variants v on v.id = oi.variant_id
  join public.products p on p.id = v.product_id and p.active
  group by v.product_id;

create or replace function public.public_config() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'shipping', coalesce((select jsonb_agg(jsonb_build_object('region', region, 'fee_sen', fee_sen, 'threshold_sen', threshold_sen, 'active', active)) from public.shipping_rules where active), '[]'::jsonb),
    'payments_enabled', coalesce((select (value)::text = 'true' from public.app_settings where key = 'payments_enabled'), false),
    'rewards_enabled', coalesce((select enabled from public.reward_rules where id = 1), false)
  ) || coalesce((select jsonb_object_agg(key, value) from public.app_settings where is_public and key not in ('payments_enabled')), '{}'::jsonb);
$$;

-- ---------- quote (server is the only price authority) ----------
create or replace function public._compute_quote(p_lines jsonb, p_state text, p_voucher text, p_uid uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  l jsonb; v record; out_lines jsonb := '[]'; subtotal int := 0; price_changed boolean := false;
  disc int := 0; ship int := 0; known boolean := false; free boolean := false; blocked text;
  vstate text := 'none'; vmin int; vr record; v_region text; rule record; issue text; qty int; vid uuid; used int; used_user int;
begin
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 or jsonb_array_length(p_lines) > 20 then
    raise exception 'empty_cart';
  end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    begin qty := (l->>'qty')::int; exception when others then qty := null; end;
    if qty is null or qty < 1 or qty > 10 then raise exception 'invalid_quantity'; end if;
    issue := 'none';
    if (l->>'variant_id') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      vid := (l->>'variant_id')::uuid;
      select va.id, va.size_ml, va.price_sen, va.active as v_active, p.name, p.active as p_active, coalesce(i.on_hand - i.reserved, 0) as avail
        into v from public.variants va join public.products p on p.id = va.product_id left join public.inventory i on i.variant_id = va.id where va.id = vid;
    else select null::uuid as id, 0 as size_ml, 0 as price_sen, false as v_active, null::text as name, false as p_active, 0 as avail into v; end if;
    if v.id is null or not v.v_active or not v.p_active then
      out_lines := out_lines || jsonb_build_object('variant_id', l->>'variant_id', 'name', '—', 'size_ml', 0, 'qty', qty, 'unit_price_sen', 0, 'max_qty', 0, 'issue', 'inactive');
      continue;
    end if;
    if v.avail <= 0 then issue := 'out_of_stock';
    elsif qty > v.avail then issue := 'insufficient_stock';
    elsif coalesce((l->>'seen_price_sen')::int, -1) <> v.price_sen then issue := 'price_changed'; price_changed := true;
    end if;
    out_lines := out_lines || jsonb_build_object('variant_id', v.id, 'name', v.name, 'size_ml', v.size_ml, 'qty', qty, 'unit_price_sen', v.price_sen, 'max_qty', greatest(v.avail, 0), 'issue', issue);
    if issue in ('none','price_changed') then subtotal := subtotal + v.price_sen * qty; end if;
  end loop;

  if nullif(trim(coalesce(p_voucher,'')), '') is not null then
    select * into vr from public.vouchers where code = upper(trim(p_voucher)) and active;
    if not found then vstate := 'invalid';
    elsif (vr.starts_at is not null and vr.starts_at > now()) or (vr.ends_at is not null and vr.ends_at <= now()) then vstate := 'expired';
    else
      vmin := vr.min_spend_sen;
      select count(*) into used from public.voucher_redemptions where voucher_id = vr.id and state <> 'released';
      select count(*) into used_user from public.voucher_redemptions where voucher_id = vr.id and user_id = p_uid and state <> 'released';
      if subtotal < vr.min_spend_sen then vstate := 'min_spend';
      elsif (vr.max_uses is not null and used >= vr.max_uses) or (p_uid is not null and used_user >= vr.per_user_limit) then vstate := 'exhausted';
      else
        vstate := 'applied';
        disc := case vr.kind when 'fixed' then least(vr.value, subtotal) else (subtotal * vr.value) / 100 end;
      end if;
    end if;
  end if;

  if not exists (select 1 from public.shipping_rules where active) then
    blocked := 'shipping_unconfigured';
  elsif p_state is not null then
    v_region := public._region_for_state(p_state);
    select * into rule from public.shipping_rules sr where sr.region = v_region and sr.active;
    if v_region is null or not found then blocked := 'unsupported_destination';
    else
      known := true;
      if rule.threshold_sen is not null and (subtotal - disc) >= rule.threshold_sen then free := true; else ship := rule.fee_sen; end if;
    end if;
  end if;

  return jsonb_build_object('lines', out_lines, 'subtotal_sen', subtotal, 'shipping_sen', ship, 'discount_sen', disc,
    'total_sen', greatest(subtotal - disc, 0) + ship, 'shipping_known', known, 'free_shipping', free, 'voucher', vstate,
    'voucher_min_spend_sen', vmin, 'price_changed', price_changed, 'blocked_reason', blocked);
end $$;

create or replace function public.quote_order(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare st text := p->>'state'; uid uuid := auth.uid();
begin
  if uid is not null and (p->>'address_id') ~* '^[0-9a-f-]{36}$' then
    select state into st from public.addresses where id = (p->>'address_id')::uuid and user_id = uid;   -- own address only
  end if;
  return public._compute_quote(p->'lines', st, p->>'voucher', uid);
end $$;

-- ---------- order creation (service role only; called by the create-order edge function) ----------
create or replace function public.create_order(p_uid uuid, p jsonb, p_idem text, p_confirmed int) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  addr record; q jsonb; oid uuid; ln jsonb; inv record; vid uuid; qty int; v_code text; v_id uuid; no text;
  minutes int := coalesce((select (value)::text::int from public.app_settings where key = 'reservation_minutes'), 30);
begin
  if p_uid is null then raise exception 'auth_required'; end if;
  if p_idem is null or char_length(p_idem) < 8 or char_length(p_idem) > 200 then raise exception 'invalid_idempotency_key'; end if;
  if not exists (select 1 from auth.users where id = p_uid and email_confirmed_at is not null) then raise exception 'email_not_verified'; end if;
  if not coalesce((select (value)::text = 'true' from public.app_settings where key = 'payments_enabled'), false) then raise exception 'payments_disabled'; end if;

  select id into oid from public.orders where user_id = p_uid and idempotency_key = p_idem;
  if oid is not null then
    return (select jsonb_build_object('order_id', o.id, 'order_no', o.public_order_no, 'total_sen', o.total_sen, 'existing', true) from public.orders o where o.id = oid);
  end if;

  select * into addr from public.addresses where id = (p->>'address_id')::uuid and user_id = p_uid;
  if not found then raise exception 'address_required'; end if;

  q := public._compute_quote(p->'lines', addr.state, p->>'voucher', p_uid);
  if q->>'blocked_reason' is not null then raise exception '%', q->>'blocked_reason'; end if;
  if exists (select 1 from jsonb_array_elements(q->'lines') x where x->>'issue' not in ('none','price_changed')) then raise exception 'stock_changed'; end if;
  if q->>'voucher' in ('invalid','expired','min_spend','exhausted') then raise exception 'voucher_invalid'; end if;
  if (q->>'total_sen')::int <> p_confirmed then raise exception 'price_changed'; end if;

  -- Lock inventory rows in a stable order (deadlock-safe), then re-check availability under lock.
  for inv in select i.variant_id, i.on_hand, i.reserved from public.inventory i
      where i.variant_id in (select (x->>'variant_id')::uuid from jsonb_array_elements(q->'lines') x)
      order by i.variant_id for update loop
    select (x->>'qty')::int into qty from jsonb_array_elements(q->'lines') x where (x->>'variant_id')::uuid = inv.variant_id;
    if inv.on_hand - inv.reserved < qty then raise exception 'stock_changed'; end if;
  end loop;

  select id into v_id from public.vouchers where code = upper(trim(coalesce(p->>'voucher',''))) and (q->>'voucher') = 'applied';
  no := 'RW-' || to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYMM') || '-' || lpad(nextval('public.order_seq')::text, 5, '0');

  begin
    insert into public.orders(public_order_no, user_id, idempotency_key, address_snapshot, subtotal_sen, shipping_sen, discount_sen, total_sen, voucher_id, expires_at)
    values (no, p_uid, p_idem,
            jsonb_build_object('recipient', addr.recipient, 'phone', addr.phone, 'line1', addr.line1, 'line2', addr.line2, 'city', addr.city, 'postcode', addr.postcode, 'state', addr.state),
            (q->>'subtotal_sen')::int, (q->>'shipping_sen')::int, (q->>'discount_sen')::int, (q->>'total_sen')::int, v_id, now() + make_interval(mins => minutes))
    returning id into oid;
  exception when unique_violation then
    select id into oid from public.orders where user_id = p_uid and idempotency_key = p_idem;
    return (select jsonb_build_object('order_id', o.id, 'order_no', o.public_order_no, 'total_sen', o.total_sen, 'existing', true) from public.orders o where o.id = oid);
  end;

  for ln in select * from jsonb_array_elements(q->'lines') loop
    vid := (ln->>'variant_id')::uuid; qty := (ln->>'qty')::int;
    insert into public.order_items(order_id, variant_id, name_snapshot, size_ml, quantity, unit_price_sen) values (oid, vid, ln->>'name', (ln->>'size_ml')::int, qty, (ln->>'unit_price_sen')::int);
    insert into public.stock_reservations(order_id, variant_id, qty, expires_at) values (oid, vid, qty, now() + make_interval(mins => minutes));
    update public.inventory set reserved = reserved + qty where variant_id = vid;
  end loop;
  if v_id is not null then insert into public.voucher_redemptions(voucher_id, user_id, order_id) values (v_id, p_uid, oid); end if;

  return jsonb_build_object('order_id', oid, 'order_no', no, 'total_sen', (q->>'total_sen')::int, 'existing', false);
end $$;

-- ---------- payment attempts ----------
create or replace function public.register_payment_attempt(p_order uuid, p_idem text) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare o record; aid uuid;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.payment_status <> 'pending' then raise exception 'order_not_payable'; end if;
  -- An earlier create that may have succeeded at the provider must be reconciled first (avoid duplicate charges).
  if exists (select 1 from public.payment_attempts where order_id = p_order and state = 'ambiguous') then raise exception 'reconcile_required'; end if;
  select id into aid from public.payment_attempts where idempotency_key = p_idem;
  if aid is not null then return aid; end if;
  insert into public.payment_attempts(order_id, amount_sen, idempotency_key) values (p_order, o.total_sen, p_idem) returning id into aid;
  return aid;
end $$;

create or replace function public.set_attempt_bill(p_attempt uuid, p_bill text, p_url text) returns void
language sql security definer set search_path = public, pg_temp as $$
  update public.payment_attempts set provider_bill_id = p_bill, payment_url = p_url, state = 'created' where id = p_attempt and state in ('creating','ambiguous');
$$;
create or replace function public.get_attempt(p_attempt uuid) returns table(state text, payment_url text, provider_bill_id text)
language sql stable security definer set search_path = public, pg_temp as $$
  select state, payment_url, provider_bill_id from public.payment_attempts where id = p_attempt;
$$;
create or replace function public.mark_attempt_ambiguous(p_attempt uuid) returns void
language sql security definer set search_path = public, pg_temp as $$
  update public.payment_attempts set state = 'ambiguous' where id = p_attempt and state = 'creating';
$$;

-- ---------- reservation release ----------
create or replace function public._release_order(p_order uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare r record;
begin
  for r in select * from public.stock_reservations where order_id = p_order and state = 'held' order by variant_id loop
    update public.inventory set reserved = reserved - r.qty where variant_id = r.variant_id;
    update public.stock_reservations set state = 'released' where order_id = p_order and variant_id = r.variant_id;
  end loop;
  update public.voucher_redemptions set state = 'released' where order_id = p_order and state = 'reserved';
end $$;

-- Called only after the provider has been asked (reconcile) and the bill is not paid.
create or replace function public.expire_order(p_order uuid) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare o record;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.payment_status <> 'pending' or o.expires_at > now() then return false; end if;
  update public.orders set payment_status = 'expired', fulfillment_status = 'cancelled' where id = p_order;
  perform public._release_order(p_order);
  update public.payment_attempts set state = 'cancelled' where order_id = p_order and state in ('creating','created','ambiguous');
  return true;
end $$;

create or replace function public.list_expirable_orders() returns table(order_id uuid, bill_ids text[])
language sql stable security definer set search_path = public, pg_temp as $$
  select o.id, coalesce(array_agg(a.provider_bill_id) filter (where a.provider_bill_id is not null), '{}')
  from public.orders o left join public.payment_attempts a on a.order_id = o.id
  where o.payment_status = 'pending' and o.expires_at <= now() group by o.id;
$$;

-- ---------- verified provider event -> state transition (service role only) ----------
create or replace function public.apply_payment_event(p_event_key text, p_bill_id text, p_paid boolean, p_amount_sen int) returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare a record; o record; r record; n int; pts int; rr record; evid bigint;
begin
  insert into public.payment_events(provider_event_key, processing_state) values (p_event_key, 'received') on conflict do nothing returning id into evid;
  if evid is null then return 'duplicate'; end if;     -- duplicate callbacks are harmless

  select * into a from public.payment_attempts where provider_bill_id = p_bill_id for update;
  if not found then
    update public.payment_events set processing_state = 'rejected', outcome = 'unknown_bill' where id = evid;
    insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (null, 'owner_alert', jsonb_build_object('reason', 'unknown_bill'), 'unknown:' || p_event_key) on conflict do nothing;
    return 'unknown_bill';
  end if;
  select * into o from public.orders where id = a.order_id for update;
  update public.payment_events set attempt_id = a.id where id = evid;

  if p_amount_sen is distinct from a.amount_sen or a.amount_sen <> o.total_sen then
    update public.payment_events set processing_state = 'rejected', outcome = 'amount_mismatch' where id = evid;
    update public.orders set review_flag = 'amount_mismatch' where id = o.id and review_flag is null;
    insert into public.audit_log(actor, action, target, meta) values (null, 'payment.amount_mismatch', o.id::text, jsonb_build_object('attempt', a.id));
    return 'rejected_amount';
  end if;

  if p_paid then
    if o.payment_status = 'paid' then
      update public.payment_attempts set state = 'paid' where id = a.id;
      if a.state <> 'paid' and exists (select 1 from public.payment_attempts where order_id = o.id and state = 'paid' and id <> a.id) then
        update public.orders set review_flag = 'double_payment' where id = o.id;
        insert into public.audit_log(actor, action, target) values (null, 'payment.double_payment', o.id::text);
        insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (null, 'owner_alert', jsonb_build_object('order', o.public_order_no, 'reason', 'double_payment'), 'double:' || a.id) on conflict do nothing;
        update public.payment_events set processing_state = 'applied', outcome = 'double_payment' where id = evid;
        return 'double_payment';
      end if;
      update public.payment_events set processing_state = 'ignored', outcome = 'already_paid' where id = evid;
      return 'ignored';
    elsif o.payment_status = 'pending' then
      for r in select * from public.stock_reservations where order_id = o.id and state = 'held' order by variant_id loop
        update public.inventory set on_hand = on_hand - r.qty, reserved = reserved - r.qty where variant_id = r.variant_id;
        insert into public.inventory_movements(variant_id, delta, reason, order_id) values (r.variant_id, -r.qty, 'sale', o.id);
        update public.stock_reservations set state = 'committed' where order_id = o.id and variant_id = r.variant_id;
      end loop;
      update public.voucher_redemptions set state = 'consumed' where order_id = o.id and state = 'reserved';
      update public.orders set payment_status = 'paid', paid_at = now() where id = o.id;
      update public.payment_attempts set state = 'paid' where id = a.id;
      -- points only when the owner enabled approved rules; one award per order (unique source key)
      select * into rr from public.reward_rules where id = 1;
      if rr.enabled and rr.points_per_rm > 0 and exists (select 1 from public.members where user_id = o.user_id) then
        pts := ((o.subtotal_sen - o.discount_sen) / 100) * rr.points_per_rm;
        if pts > 0 then insert into public.points_ledger(member_user_id, order_id, delta, reason, source_key) values (o.user_id, o.id, pts, 'Order ' || o.public_order_no, 'order:' || o.id || ':earn') on conflict do nothing; end if;
      end if;
      if o.user_id is not null then
        insert into public.notification_inbox(user_id, type, payload) values (o.user_id, 'order_paid', jsonb_build_object('title', 'Payment received', 'body', o.public_order_no, 'order_id', o.id));
        insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (o.user_id, 'order_paid', jsonb_build_object('order_id', o.id), 'order_paid:' || o.id) on conflict do nothing;
      end if;
      insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (null, 'owner_new_order', jsonb_build_object('order', o.public_order_no), 'owner_new:' || o.id) on conflict do nothing;
      update public.payment_events set processing_state = 'applied', outcome = 'paid' where id = evid;
      return 'applied';
    elsif o.payment_status in ('expired','cancelled','failed') then
      -- Late payment after release: never oversell. Park for the owner to fulfil or refund.
      update public.orders set payment_status = 'needs_review', review_flag = 'late_payment' where id = o.id;
      update public.payment_attempts set state = 'paid' where id = a.id;
      insert into public.audit_log(actor, action, target) values (null, 'payment.late_payment', o.id::text);
      insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (null, 'owner_alert', jsonb_build_object('order', o.public_order_no, 'reason', 'late_payment'), 'late:' || o.id) on conflict do nothing;
      update public.payment_events set processing_state = 'applied', outcome = 'late_payment' where id = evid;
      return 'late_payment';
    end if;
    update public.payment_events set processing_state = 'ignored', outcome = 'state_' || o.payment_status where id = evid;
    return 'ignored';
  else
    -- not paid: can never downgrade a paid order
    if o.payment_status = 'pending' then
      update public.orders set payment_status = 'failed', fulfillment_status = 'cancelled' where id = o.id;
      perform public._release_order(o.id);
      update public.payment_attempts set state = 'failed' where id = a.id;
      update public.payment_events set processing_state = 'applied', outcome = 'failed' where id = evid;
      return 'applied';
    end if;
    update public.payment_events set processing_state = 'ignored', outcome = 'stale_unpaid' where id = evid;
    return 'ignored';
  end if;
end $$;

-- ---------- club ----------
create or replace function public.ensure_member() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid(); m record;
begin
  if uid is null then raise exception 'auth_required'; end if;
  if not exists (select 1 from auth.users where id = uid and email_confirmed_at is not null) then return null; end if;
  insert into public.members(user_id, member_code, qr_token)
  values (uid, 'RW-' || lpad(nextval('public.member_seq')::text, 6, '0'), replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
  on conflict (user_id) do nothing;
  select * into m from public.members where user_id = uid;
  return jsonb_build_object('member_code', m.member_code, 'qr_token', m.qr_token, 'joined_at', m.joined_at,
    'points', coalesce((select sum(delta) from public.points_ledger where member_user_id = uid), 0), 'tier', null);
end $$;

-- ---------- privacy ----------
create or replace function public.request_account_deletion() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'auth_required'; end if;
  insert into public.deletion_requests(user_id) select auth.uid() where not exists (select 1 from public.deletion_requests where user_id = auth.uid() and status in ('requested','processing'));
  perform public._audit('privacy.deletion_requested', auth.uid()::text);
end $$;

-- ---------- rate limiting (service role) ----------
create or replace function public.check_rate_limit(p_key text, p_max int, p_window_s int) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int;
begin
  delete from public.rate_limit_hits where at < now() - interval '1 hour';
  select count(*) into n from public.rate_limit_hits where key = p_key and at > now() - make_interval(secs => p_window_s);
  if n >= p_max then return false; end if;
  insert into public.rate_limit_hits(key) values (p_key);
  return true;
end $$;

-- ---------- admin RPCs (authorisation from admin_roles; every write audited) ----------
create or replace function public._require_admin() returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if; end $$;

create or replace function public.admin_adjust_stock(p_variant uuid, p_delta int, p_reason text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public._require_admin();
  if p_delta = 0 or abs(p_delta) > 100000 then raise exception 'invalid_delta'; end if;
  if char_length(coalesce(trim(p_reason),'')) < 3 then raise exception 'reason_required'; end if;
  insert into public.inventory(variant_id) values (p_variant) on conflict do nothing;
  perform 1 from public.inventory where variant_id = p_variant for update;
  update public.inventory set on_hand = on_hand + p_delta where variant_id = p_variant;   -- check constraints block negative / below reserved
  insert into public.inventory_movements(variant_id, delta, reason, actor) values (p_variant, p_delta, trim(p_reason), auth.uid());
  perform public._audit('stock.adjust', p_variant::text, jsonb_build_object('delta', p_delta, 'reason', p_reason));
end $$;

create or replace function public.admin_set_fulfillment(p_order uuid, p_status public.fulfillment_status, p_courier text default null, p_tracking text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare o record; ok boolean;
begin
  perform public._require_admin();
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'not_found'; end if;
  if o.payment_status <> 'paid' then raise exception 'not_paid'; end if;
  ok := (o.fulfillment_status = 'unfulfilled' and p_status in ('packing','cancelled'))
     or (o.fulfillment_status = 'packing' and p_status in ('shipped','cancelled'))
     or (o.fulfillment_status = 'shipped' and p_status = 'delivered');
  if not ok then raise exception 'invalid_transition'; end if;
  if p_status = 'shipped' then
    if char_length(coalesce(trim(p_courier),'')) < 2 or char_length(coalesce(trim(p_tracking),'')) < 4 then raise exception 'tracking_required'; end if;
    insert into public.shipments(order_id, courier, tracking_no) values (p_order, trim(p_courier), trim(p_tracking))
      on conflict (order_id) do update set courier = excluded.courier, tracking_no = excluded.tracking_no;
  end if;
  update public.orders set fulfillment_status = p_status where id = p_order;
  if o.user_id is not null then
    insert into public.notification_inbox(user_id, type, payload) values (o.user_id, 'order_' || p_status, jsonb_build_object('title', 'Order ' || p_status, 'body', o.public_order_no, 'order_id', o.id));
    insert into public.notification_outbox(user_id, kind, payload, dedupe_key) values (o.user_id, 'order_' || p_status, jsonb_build_object('order_id', o.id), 'order_' || p_status || ':' || o.id) on conflict do nothing;
  end if;
  perform public._audit('order.fulfillment', p_order::text, jsonb_build_object('to', p_status));
end $$;

-- Refund reconciliation: points reversal is idempotent; restock only after an approved physical return.
create or replace function public.admin_mark_refunded(p_order uuid, p_restock boolean, p_reason text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare o record; it record; earned int;
begin
  perform public._require_admin();
  if char_length(coalesce(trim(p_reason),'')) < 3 then raise exception 'reason_required'; end if;
  select * into o from public.orders where id = p_order for update;
  if not found or o.payment_status not in ('paid','needs_review') then raise exception 'invalid_transition'; end if;
  update public.orders set payment_status = 'refunded', fulfillment_status = case when fulfillment_status in ('unfulfilled','packing') then 'cancelled' else fulfillment_status end where id = p_order;
  select coalesce(sum(delta),0) into earned from public.points_ledger where order_id = p_order and delta > 0;
  if earned > 0 then insert into public.points_ledger(member_user_id, order_id, delta, reason, source_key) values (o.user_id, p_order, -earned, 'Refund ' || o.public_order_no, 'order:' || p_order || ':reverse') on conflict do nothing; end if;
  if p_restock then
    for it in select * from public.order_items where order_id = p_order and variant_id is not null loop
      update public.inventory set on_hand = on_hand + it.quantity where variant_id = it.variant_id;
      insert into public.inventory_movements(variant_id, delta, reason, actor, order_id) values (it.variant_id, it.quantity, 'approved return restock', auth.uid(), p_order);
    end loop;
  end if;
  perform public._audit('order.refund', p_order::text, jsonb_build_object('restock', p_restock, 'reason', p_reason));
end $$;

create or replace function public.admin_adjust_points(p_user uuid, p_delta int, p_reason text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public._require_admin();
  if p_delta = 0 or abs(p_delta) > 1000000 then raise exception 'invalid_delta'; end if;
  if char_length(coalesce(trim(p_reason),'')) < 3 then raise exception 'reason_required'; end if;
  if not exists (select 1 from public.members where user_id = p_user) then raise exception 'not_found'; end if;
  insert into public.points_ledger(member_user_id, delta, reason, source_key) values (p_user, p_delta, trim(p_reason), 'admin:' || gen_random_uuid());
  perform public._audit('points.adjust', p_user::text, jsonb_build_object('delta', p_delta, 'reason', p_reason));
end $$;

create or replace function public.admin_dashboard(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare tz text := 'Asia/Kuala_Lumpur';
begin
  perform public._require_admin();
  return jsonb_build_object(
    'paid_sales_sen', coalesce((select sum(total_sen) from public.orders where payment_status = 'paid' and (paid_at at time zone tz)::date between p_from and p_to), 0),
    'paid_orders', (select count(*) from public.orders where payment_status = 'paid' and (paid_at at time zone tz)::date between p_from and p_to),
    'to_fulfil', (select count(*) from public.orders where payment_status = 'paid' and fulfillment_status in ('unfulfilled','packing')),
    'needs_review', (select count(*) from public.orders where payment_status = 'needs_review' or review_flag is not null),
    'members', (select count(*) from public.members),
    'top_sellers', coalesce((select jsonb_agg(t) from (
        select oi.name_snapshot as name, sum(oi.quantity)::int as qty from public.order_items oi join public.orders o on o.id = oi.order_id
        where o.payment_status = 'paid' and (o.paid_at at time zone tz)::date between p_from and p_to group by oi.name_snapshot order by 2 desc limit 5) t), '[]'::jsonb));
end $$;

create or replace function public.admin_export_orders_csv(p_from date, p_to date) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare out text := 'order_no,created_at_myt,payment_status,fulfillment_status,state,total_rm' || E'\n'; r record;
begin
  perform public._require_admin();
  for r in select * from public.orders where (created_at at time zone 'Asia/Kuala_Lumpur')::date between p_from and p_to order by created_at loop
    -- least necessary PII: no name, phone, street address or email
    out := out || public.csv_safe(r.public_order_no) || ',' || public.csv_safe(to_char(r.created_at at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD HH24:MI')) || ','
      || public.csv_safe(r.payment_status::text) || ',' || public.csv_safe(r.fulfillment_status::text) || ',' || public.csv_safe(r.address_snapshot->>'state') || ','
      || public.csv_safe(to_char(r.total_sen / 100.0, 'FM999999990.00')) || E'\n';
  end loop;
  perform public._audit('orders.export', p_from || '..' || p_to);
  return out;
end $$;

create or replace function public.admin_process_deletion(p_request uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare r record;
begin
  perform public._require_admin();
  select * into r from public.deletion_requests where id = p_request and status in ('requested','processing') for update;
  if not found then raise exception 'not_found'; end if;
  -- Orders are retained (lawful retention) with user_id nulled by FK; personal profile data cascades away.
  update public.deletion_requests set status = 'done' where id = p_request;
  perform public._audit('privacy.deletion_processed', r.user_id::text);
  delete from auth.users where id = r.user_id;
end $$;
