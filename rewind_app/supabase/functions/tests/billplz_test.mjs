// node --experimental-strip-types supabase/functions/tests/billplz_test.mjs
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { canonicalSource, hmacSha256Hex, timingSafeEqual, verifySignature, configFromEnv } from '../_shared/billplz.ts';

const KEY = 'test-x-signature-key';
const base = { id: 'abc123', collection_id: 'col1', paid: 'true', state: 'paid', amount: '12600', paid_amount: '12600', due_at: '2026-12-06', email: 'a@example.com', mobile: '', name: 'Test', url: 'https://x/bills/abc123', paid_at: '2026-12-05 10:00:00 +0800' };
const sign = (p) => createHmac('sha256', KEY).update(canonicalSource(p)).digest('hex');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('PASS:', name); };

await t('canonical source sorts key+value strings case-insensitively and excludes x_signature', () => {
  const s = canonicalSource({ ...base, x_signature: 'zzz' });
  assert.ok(!s.includes('zzz'));
  const parts = s.split('|'); const sorted = [...parts].sort((a, b) => a.toLowerCase() < b.toLowerCase() ? -1 : 1);
  assert.deepEqual(parts, sorted);
  assert.ok(s.indexOf('paid_amount12600') < s.indexOf('paidtrue'));   // '_' sorts before letters, as in Billplz's example ordering
});
await t('valid signature accepted', async () => assert.equal(await verifySignature({ ...base, x_signature: sign(base) }, KEY), true));
await t('WebCrypto HMAC equals node HMAC', async () => assert.equal(await hmacSha256Hex(KEY, 'abc|def'), createHmac('sha256', KEY).update('abc|def').digest('hex')));
await t('tampered amount rejected', async () => assert.equal(await verifySignature({ ...base, amount: '100', x_signature: sign(base) }, KEY), false));
await t('tampered paid flag rejected', async () => assert.equal(await verifySignature({ ...base, paid: 'false', x_signature: sign(base) }, KEY), false));
await t('extra injected param rejected', async () => assert.equal(await verifySignature({ ...base, evil: '1', x_signature: sign(base) }, KEY), false));
await t('wrong key rejected', async () => assert.equal(await verifySignature({ ...base, x_signature: sign(base) }, 'other'), false));
await t('missing/empty signature rejected', async () => { assert.equal(await verifySignature({ ...base }, KEY), false); assert.equal(await verifySignature({ ...base, x_signature: '' }, KEY), false); });
await t('uppercase hex signature accepted', async () => assert.equal(await verifySignature({ ...base, x_signature: sign(base).toUpperCase() }, KEY), true));
await t('timingSafeEqual', () => { assert.equal(timingSafeEqual('abc', 'abc'), true); assert.equal(timingSafeEqual('abc', 'abd'), false); assert.equal(timingSafeEqual('abc', 'abcd'), false); });
await t('config: sandbox by default, live only when explicit, rejects unknown', () => {
  const env = { BILLPLZ_API_KEY: 'k', BILLPLZ_COLLECTION_ID: 'c', BILLPLZ_X_SIGNATURE_KEY: 's' };
  assert.match(configFromEnv((k) => env[k]).baseUrl, /sandbox/);
  assert.doesNotMatch(configFromEnv((k) => ({ ...env, BILLPLZ_ENV: 'live' })[k]).baseUrl, /sandbox/);
  assert.throws(() => configFromEnv((k) => ({ ...env, BILLPLZ_ENV: 'prod' })[k]));
  assert.throws(() => configFromEnv((k) => ({ BILLPLZ_API_KEY: 'k' })[k]));
});
console.log(`${n} billplz tests passed`);
