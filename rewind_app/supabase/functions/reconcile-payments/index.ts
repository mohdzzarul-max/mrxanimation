// Scheduled (pg_cron / Supabase Scheduler). Header: x-cron-secret. Expires unpaid orders ONLY after asking the provider.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { cancelBill, configFromEnv, getBill, timingSafeEqual } from '../_shared/billplz.ts';
import { redact } from '../_shared/http.ts';

Deno.serve(async (req) => {
  const secret = Deno.env.get('CRON_SECRET') ?? '';
  if (!secret || !timingSafeEqual(req.headers.get('x-cron-secret') ?? '', secret)) return new Response('forbidden', { status: 403 });
  const cfg = configFromEnv((k) => Deno.env.get(k));
  const svc = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const { data: orders } = await svc.rpc('list_expirable_orders');
  const out = { expired: 0, paid: 0, skipped: 0 };
  for (const o of orders ?? []) {
    try {
      let anyPaid = false;
      for (const bid of o.bill_ids as string[]) {
        const b = await getBill(cfg, bid);
        if (b.paid) {
          anyPaid = true;
          await svc.rpc('apply_payment_event', { p_event_key: `reconcile:${bid}:paid`, p_bill_id: bid, p_paid: true, p_amount_sen: b.paidAmount });
        } else { await cancelBill(cfg, bid); }
      }
      if (anyPaid) { out.paid++; continue; }
      const { data: done } = await svc.rpc('expire_order', { p_order: o.order_id });
      if (done) out.expired++;
    } catch (e) { out.skipped++; console.error('reconcile skip', o.order_id, redact(e)); }   // provider unreachable: leave reserved, retry next run
  }
  return new Response(JSON.stringify(out), { headers: { 'Content-Type': 'application/json' } });
});
