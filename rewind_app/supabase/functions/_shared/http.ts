export const json = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...extra } });

export const cors = (origin: string | null, allowed: string[]) => {
  // Mobile app requests carry no Origin. Browser origins must be explicitly allow-listed.
  const ok = origin && allowed.includes(origin);
  return { 'Access-Control-Allow-Origin': ok ? origin! : 'null', 'Access-Control-Allow-Headers': 'authorization, content-type, x-client-info, apikey', 'Vary': 'Origin' };
};

/** Never log secrets, tokens, emails or signatures. */
export const redact = (s: unknown) => String(s).replace(/(key|token|secret|signature|authorization)[^\s,;]*/gi, '$1=[redacted]').slice(0, 300);
