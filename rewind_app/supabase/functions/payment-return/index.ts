// Browser lands here after the hosted payment page. It NEVER changes order state; the app re-checks server status.
Deno.serve(() => new Response(`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>REWIND</title>
<body style="font-family:system-ui;background:#141413;color:#eae1cd;display:grid;place-items:center;min-height:100vh;margin:0;text-align:center;padding:24px">
<div><h1 style="letter-spacing:-1px">REWIND&reg;</h1><p>Kembali ke aplikasi REWIND untuk melihat status pesanan anda.<br>Return to the REWIND app to see your order status.</p></div>`,
  { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'" } }));
