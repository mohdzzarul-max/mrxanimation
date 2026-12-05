// Drains notification_outbox -> FCM HTTP v1. Secrets are server-only. If FCM is not configured, rows stay queued and the
// in-app inbox (notification_inbox) remains the delivery path. NOT TESTED against Firebase (needs owner's Firebase project).
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { timingSafeEqual } from '../_shared/billplz.ts';

const b64 = (b: ArrayBuffer | string) => btoa(typeof b === 'string' ? b : String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

async function fcmToken(sa: { client_email: string; private_key: string }) {
  const now = Math.floor(Date.now() / 1000);
  const head = b64(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }));
  const pem = sa.private_key.replace(/-----[^-]+-----|\s/g, '');
  const key = await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = b64(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${head}.${claim}`)));
  const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${claim}.${sig}` }) });
  return (await r.json()).access_token as string;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get('CRON_SECRET') ?? '';
  if (!secret || !timingSafeEqual(req.headers.get('x-cron-secret') ?? '', secret)) return new Response('forbidden', { status: 403 });
  const saRaw = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  if (!saRaw) return new Response(JSON.stringify({ skipped: 'fcm_not_configured' }), { status: 200 });
  const sa = JSON.parse(saRaw);
  const svc = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const token = await fcmToken(sa);
  const { data: rows } = await svc.from('notification_outbox').select('id,user_id,kind,payload').eq('state', 'queued').not('user_id', 'is', null).limit(50);
  let sent = 0;
  for (const r of rows ?? []) {
    const { data: prefs } = await svc.from('profiles').select('order_notifications,marketing_opt_in').eq('user_id', r.user_id).single();
    const marketing = r.kind.startsWith('marketing');
    if ((marketing && !prefs?.marketing_opt_in) || (!marketing && prefs?.order_notifications === false)) { await svc.from('notification_outbox').update({ state: 'sent' }).eq('id', r.id); continue; }
    const { data: toks } = await svc.from('device_tokens').select('token').eq('user_id', r.user_id).is('revoked_at', null);
    for (const t of toks ?? []) {
      // Generic lock-screen text only: no order contents.
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, { method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: { token: t.token, notification: { title: 'REWIND', body: 'Ada kemas kini pesanan / Order update' }, data: { kind: r.kind }, android: { notification: { visibility: 'PRIVATE' } } } }) });
      if (res.status === 404 || res.status === 400) await svc.from('device_tokens').update({ revoked_at: new Date().toISOString() }).eq('token', t.token);
    }
    await svc.from('notification_outbox').update({ state: 'sent' }).eq('id', r.id); sent++;
  }
  return new Response(JSON.stringify({ sent }), { headers: { 'Content-Type': 'application/json' } });
});
