// POST /functions/v1/create-order   (JWT required)
// 1) authenticate  2) rate-limit  3) create order + reserve stock in ONE DB transaction (server prices)
// 4) create Billplz bill OUTSIDE the DB transaction  5) return hosted payment URL. Client return never marks paid.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { configFromEnv, createBill } from '../_shared/billplz.ts';
import { json, redact } from '../_shared/http.ts';

const STATUS: Record<string, number> = { auth_required: 401, email_not_verified: 403, payments_disabled: 503, rate_limited: 429, stock_changed: 409, price_changed: 409, voucher_invalid: 409, address_required: 400, empty_cart: 400, invalid_quantity: 400, invalid_idempotency_key: 400, shipping_unconfigured: 409, unsupported_destination: 409, reconcile_required: 409 };

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const url = Deno.env.get('SUPABASE_URL')!;
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const anon = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: `Bearer ${jwt}` } } });
  const { data: u, error: ue } = await anon.auth.getUser(jwt);
  if (ue || !u.user) return json({ error: 'auth_required' }, 401);
  const uid = u.user.id;
  const svc = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });

  const { data: allowed } = await svc.rpc('check_rate_limit', { p_key: `checkout:${uid}`, p_max: 12, p_window_s: 600 });
  if (allowed === false) return json({ error: 'rate_limited' }, 429);

  let b: any;
  try { b = await req.json(); } catch { return json({ error: 'bad_request' }, 400); }
  if (!Array.isArray(b?.lines) || b.lines.length < 1 || b.lines.length > 20 || typeof b.idempotency_key !== 'string' || !Number.isInteger(b.confirmed_total_sen)) return json({ error: 'bad_request' }, 400);
  const payload = { lines: b.lines.map((l: any) => ({ variant_id: String(l.variant_id), qty: Number(l.qty), seen_price_sen: Number(l.seen_price_sen) })), address_id: b.address_id ?? null, voucher: typeof b.voucher === 'string' ? b.voucher.slice(0, 32) : null };

  // --- step 1: order + reservation (atomic, server-priced) ---
  const { data: order, error: oe } = await svc.rpc('create_order', { p_uid: uid, p: payload, p_idem: b.idempotency_key, p_confirmed: b.confirmed_total_sen });
  if (oe) { const code = String(oe.message).trim(); return json({ error: STATUS[code] ? code : 'server' }, STATUS[code] ?? 500); }

  // --- step 2: payment attempt (idempotent per order+key); reuse an existing hosted URL ---
  const attemptKey = `pay:${order.order_id}:${b.idempotency_key}`;
  const { data: attemptId, error: ae } = await svc.rpc('register_payment_attempt', { p_order: order.order_id, p_idem: attemptKey });
  if (ae) { const code = String(ae.message).trim(); return json({ error: STATUS[code] ? code : 'order_not_payable' }, STATUS[code] ?? 409); }
  const { data: existing } = await svc.rpc('get_attempt', { p_attempt: attemptId });
  if (existing?.[0]?.payment_url) return json({ order_id: order.order_id, payment_url: existing[0].payment_url });

  // --- step 3: provider call OUTSIDE any DB transaction ---
  let cfg;
  try { cfg = configFromEnv((k) => Deno.env.get(k)); } catch (e) { console.error('config', redact(e)); return json({ error: 'payments_disabled' }, 503); }
  const base = `${url}/functions/v1`;
  try {
    const bill = await createBill(cfg, {
      email: u.user.email!, name: (u.user.user_metadata?.name as string) || 'Customer', amountSen: order.total_sen,
      callbackUrl: `${base}/billplz-callback`, redirectUrl: `${base}/payment-return?order=${order.order_id}`,
      description: `REWIND order ${order.order_no}`, reference: order.order_no,
    });
    await svc.rpc('set_attempt_bill', { p_attempt: attemptId, p_bill: bill.id, p_url: bill.url });
    return json({ order_id: order.order_id, payment_url: bill.url });
  } catch (e) {
    // Timeout/network error: the bill MAY exist at the provider. Park the attempt as ambiguous; no second attempt until reconciled.
    console.error('billplz create failed', redact(e));
    await svc.rpc('mark_attempt_ambiguous', { p_attempt: attemptId });
    return json({ error: 'payment_provider_unavailable', order_id: order.order_id }, 502);
  }
});
