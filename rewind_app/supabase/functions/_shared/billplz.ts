// Billplz helpers. Pure functions (no Deno-only APIs) so they can be unit-tested in Node.
// ASSUMPTION TO VERIFY IN SANDBOX BEFORE LIVE: X-Signature canonicalization below follows Billplz's documented
// scheme (every callback parameter except x_signature -> "key"+"value", sorted ascending case-insensitively,
// joined with "|", HMAC-SHA256 hex with the X-Signature key). The Billplz docs host was not reachable from the build
// environment, so this has NOT been verified against a real Billplz sandbox callback. See docs/QA_REPORT.md.

const enc = new TextEncoder();

export function canonicalSource(params: Record<string, string>): string {
  return Object.entries(params)
    .filter(([k]) => k !== 'x_signature')
    .map(([k, v]) => `${k}${v}`)
    .sort((a, b) => {
      const x = a.toLowerCase(), y = b.toLowerCase();
      return x < y ? -1 : x > y ? 1 : 0;
    })
    .join('|');
}

function toHex(buf: ArrayBuffer): string {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function hmacSha256Hex(key: string, data: string): Promise<string> {
  const k = await crypto.subtle.importKey('raw', enc.encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return toHex(await crypto.subtle.sign('HMAC', k, enc.encode(data)));
}

/** Constant-time string comparison. */
export function timingSafeEqual(a: string, b: string): boolean {
  const x = enc.encode(a), y = enc.encode(b);
  let diff = x.length ^ y.length;
  const n = Math.max(x.length, y.length);
  for (let i = 0; i < n; i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

export async function verifySignature(params: Record<string, string>, xSignatureKey: string): Promise<boolean> {
  const given = (params['x_signature'] ?? '').toLowerCase();
  if (!given || !xSignatureKey) return false;
  const expected = await hmacSha256Hex(xSignatureKey, canonicalSource(params));
  return timingSafeEqual(given, expected);
}

export interface BillplzConfig {
  baseUrl: string;       // https://www.billplz-sandbox.com for sandbox
  apiKey: string;        // secret: edge-function env only
  collectionId: string;
  xSignatureKey: string; // secret: edge-function env only
}

export function configFromEnv(env: (k: string) => string | undefined): BillplzConfig {
  const need = (k: string) => {
    const v = env(k);
    if (!v) throw new Error(`missing_env_${k}`);
    return v;
  };
  const mode = env('BILLPLZ_ENV') ?? 'sandbox';
  if (mode !== 'sandbox' && mode !== 'live') throw new Error('invalid_BILLPLZ_ENV');
  return {
    baseUrl: mode === 'live' ? 'https://www.billplz.com' : 'https://www.billplz-sandbox.com',
    apiKey: need('BILLPLZ_API_KEY'),
    collectionId: need('BILLPLZ_COLLECTION_ID'),
    xSignatureKey: need('BILLPLZ_X_SIGNATURE_KEY'),
  };
}

const basic = (key: string) => 'Basic ' + btoa(`${key}:`);

export async function createBill(cfg: BillplzConfig, b: { email: string; name: string; amountSen: number; callbackUrl: string; redirectUrl: string; description: string; reference: string }, timeoutMs = 15000) {
  const body = new URLSearchParams({
    collection_id: cfg.collectionId, email: b.email, name: b.name.slice(0, 100), amount: String(b.amountSen),
    callback_url: b.callbackUrl, redirect_url: b.redirectUrl, description: b.description.slice(0, 200),
    reference_1_label: 'Order', reference_1: b.reference,
  });
  const r = await fetch(`${cfg.baseUrl}/api/v3/bills`, { method: 'POST', headers: { Authorization: basic(cfg.apiKey), 'Content-Type': 'application/x-www-form-urlencoded' }, body, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw new Error(`billplz_${r.status}`);
  const j = await r.json();
  if (!j.id || !j.url) throw new Error('billplz_bad_response');
  return { id: String(j.id), url: String(j.url) };
}

export async function getBill(cfg: BillplzConfig, id: string, timeoutMs = 15000): Promise<{ id: string; paid: boolean; amount: number; paidAmount: number; state: string; collectionId: string }> {
  const r = await fetch(`${cfg.baseUrl}/api/v3/bills/${encodeURIComponent(id)}`, { headers: { Authorization: basic(cfg.apiKey) }, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw new Error(`billplz_${r.status}`);
  const j = await r.json();
  return { id: String(j.id), paid: j.paid === true || j.paid === 'true', amount: Number(j.amount), paidAmount: Number(j.paid_amount ?? 0), state: String(j.state ?? ''), collectionId: String(j.collection_id ?? '') };
}

export async function cancelBill(cfg: BillplzConfig, id: string): Promise<boolean> {
  const r = await fetch(`${cfg.baseUrl}/api/v3/bills/${encodeURIComponent(id)}`, { method: 'DELETE', headers: { Authorization: basic(cfg.apiKey) }, signal: AbortSignal.timeout(15000) });
  return r.ok;
}
