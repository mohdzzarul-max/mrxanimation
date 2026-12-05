// POST /functions/v1/billplz-callback  (no JWT: authenticity = X-Signature, verified here)
// Verify signature (HMAC-SHA256, constant-time) -> verify bill+collection with the provider API -> apply transition in ONE DB tx.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { configFromEnv, getBill, verifySignature } from '../_shared/billplz.ts';
import { redact } from '../_shared/http.ts';

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('method not allowed', { status: 405 });
  let cfg;
  try { cfg = configFromEnv((k) => Deno.env.get(k)); } catch { return new Response('not configured', { status: 503 }); }

  const form = await req.formData().catch(() => null);
  if (!form) return new Response('bad request', { status: 400 });
  const p: Record<string, string> = {};
  form.forEach((v, k) => { if (typeof v === 'string') p[k] = v; });

  if (!(await verifySignature(p, cfg.xSignatureKey))) { console.warn('callback rejected: bad signature'); return new Response('invalid signature', { status: 401 }); }
  if (p.collection_id !== cfg.collectionId) { console.warn('callback rejected: wrong collection'); return new Response('ok', { status: 200 }); }  // 200 so the provider stops retrying; nothing applied

  const paid = p.paid === 'true';
  const amount = Number(p.amount);
  if (!p.id || !Number.isInteger(amount)) return new Response('bad request', { status: 400 });
  if (paid && Number(p.paid_amount) !== amount) { console.warn('callback rejected: paid_amount != amount'); return new Response('ok', { status: 200 }); }

  // Defence in depth: confirm with the provider (never trust the callback body alone).
  try {
    const bill = await getBill(cfg, p.id);
    if (bill.collectionId !== cfg.collectionId || bill.amount !== amount || (paid && !bill.paid)) { console.warn('callback rejected: provider disagrees'); return new Response('ok', { status: 200 }); }
  } catch (e) { console.error('provider verify failed', redact(e)); return new Response('retry', { status: 503 }); }   // provider will retry the callback

  const svc = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const eventKey = `billplz:${p.id}:${p.paid}:${p.state ?? ''}`;
  const { data, error } = await svc.rpc('apply_payment_event', { p_event_key: eventKey, p_bill_id: p.id, p_paid: paid, p_amount_sen: amount });
  if (error) { console.error('apply failed', redact(error.message)); return new Response('retry', { status: 500 }); }
  console.log('callback', p.id, data);
  return new Response('ok', { status: 200 });
});
