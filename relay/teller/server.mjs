// FamilyVault Teller relay.
//
// Teller requires its client certificate on every API call, so the
// certificate can't ship inside the app. This tiny server holds it and
// forwards a small, read-only set of requests:
//
//   GET /connect                      page that runs Teller Connect and shows a
//                                     code to paste into the app
//   GET /v1/accounts                  -> api.teller.io/accounts
//   GET /v1/accounts/:id/balances     -> api.teller.io/accounts/:id/balances
//   GET /health
//
// It stores nothing and logs no tokens, balances or account names. Each
// person's Teller access token stays in their own encrypted vault and is
// sent with each request in the Authorization header.
//
// No dependencies; Node 18+.
//
// Environment:
//   TELLER_APP_ID        app_... from the Teller dashboard (required)
//   TELLER_ENV           development (default), sandbox or production
//   TELLER_CERT          path to certificate.pem (required unless TELLER_API_BASE is http)
//   TELLER_KEY           path to private_key.pem
//   PORT                 default 8010
//   HOST                 default 127.0.0.1
//   ALLOWED_ORIGINS      comma-separated web origins allowed to call /v1 (default http://localhost:7357)
//   TELLER_API_BASE      default https://api.teller.io (tests point this elsewhere)

import { readFileSync } from 'node:fs';
import http from 'node:http';
import https from 'node:https';

export function createRelay(env = process.env) {
  const appId = env.TELLER_APP_ID || '';
  const tellerEnv = ['sandbox', 'development', 'production'].includes(env.TELLER_ENV) ? env.TELLER_ENV : 'development';
  const apiBase = new URL(env.TELLER_API_BASE || 'https://api.teller.io');
  const origins = new Set((env.ALLOWED_ORIGINS || 'http://localhost:7357').split(',').map((s) => s.trim()).filter(Boolean));
  const agent =
    apiBase.protocol === 'https:'
      ? new https.Agent({ cert: readFileSync(env.TELLER_CERT), key: readFileSync(env.TELLER_KEY), keepAlive: true })
      : undefined;

  // Simple per-IP rate limit: 120 requests a minute.
  const hits = new Map();
  setInterval(() => hits.clear(), 60_000).unref();

  function cors(req, res) {
    const o = req.headers.origin;
    if (o && origins.has(o)) {
      res.setHeader('Access-Control-Allow-Origin', o);
      res.setHeader('Vary', 'Origin');
      res.setHeader('Access-Control-Allow-Headers', 'Authorization');
      res.setHeader('Access-Control-Allow-Methods', 'GET');
      res.setHeader('Access-Control-Max-Age', '600');
    }
  }

  function send(res, status, body, type = 'application/json') {
    res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
    res.end(typeof body === 'string' ? body : JSON.stringify(body));
  }

  function forward(path, auth, res) {
    const url = new URL(path, apiBase);
    const lib = url.protocol === 'https:' ? https : http;
    const up = lib.request(
      url,
      { method: 'GET', agent, headers: { Authorization: auth, Accept: 'application/json' }, timeout: 20_000 },
      (r) => {
        res.writeHead(r.statusCode || 502, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        r.pipe(res);
      },
    );
    up.on('timeout', () => up.destroy(new Error('timeout')));
    up.on('error', () => {
      if (!res.headersSent) send(res, 502, { error: 'teller_unreachable' });
      else res.end();
    });
    up.end();
  }

  return http.createServer((req, res) => {
    const ip = req.headers['cf-connecting-ip'] || req.socket.remoteAddress || '';
    const n = (hits.get(ip) || 0) + 1;
    hits.set(ip, n);
    if (n > 120) return send(res, 429, { error: 'slow_down' });

    cors(req, res);
    const { pathname } = new URL(req.url, 'http://relay');
    if (req.method === 'OPTIONS') return send(res, 204, '');
    if (req.method !== 'GET') return send(res, 405, { error: 'read_only' });

    if (pathname === '/health') return send(res, 200, { ok: true, env: tellerEnv });
    if (pathname === '/connect') {
      if (!appId) return send(res, 500, 'TELLER_APP_ID is not set', 'text/plain');
      return send(res, 200, connectPage(appId, tellerEnv), 'text/html; charset=utf-8');
    }

    const auth = req.headers.authorization || '';
    if (!/^Basic [A-Za-z0-9+/=]{8,}$/.test(auth)) return send(res, 401, { error: 'missing_token' });
    if (pathname === '/v1/accounts') return forward('/accounts', auth, res);
    const m = /^\/v1\/accounts\/([A-Za-z0-9_]{4,64})\/balances$/.exec(pathname);
    if (m) return forward(`/accounts/${m[1]}/balances`, auth, res);
    return send(res, 404, { error: 'not_found' });
  });
}

export function connectPage(appId, env) {
  const cfg = JSON.stringify({ applicationId: appId, environment: env });
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>Connect your bank · FamilyVault</title>
<style>
body{font-family:Georgia,serif;background:#F4EFE6;color:#1C1B19;margin:0;padding:32px 20px;max-width:560px;margin:auto;line-height:1.5}
h1{font-weight:400;font-size:28px;margin:0 0 8px}p{color:#5d584f}
button{font:inherit;font-family:system-ui,sans-serif;background:#1C1B19;color:#F4EFE6;border:0;padding:12px 20px;border-radius:6px;cursor:pointer}
#code{display:none;margin-top:20px}textarea{width:100%;font-family:ui-monospace,monospace;font-size:14px;padding:10px;border:1px solid #DDD5C7;border-radius:6px;background:#FBF8F2;box-sizing:border-box}
.ok{color:#3F5B45}
</style></head><body>
<h1>Connect your bank</h1>
<p>You'll sign in to your bank inside Teller's secure window. FamilyVault only gets read-only access to balances, and never sees your bank password.</p>
<button id="go">Choose my bank</button>
<div id="code">
<p class="ok" id="done"></p>
<p>Copy this code and paste it into FamilyVault, under Money &rarr; Link banks. Don't share it with anyone else.</p>
<textarea id="token" rows="3" readonly></textarea>
<p><button id="copy">Copy code</button></p>
</div>
<script src="https://cdn.teller.io/connect/connect.js"></script>
<script>
const cfg = ${cfg};
const tc = TellerConnect.setup(Object.assign(cfg, {
  products: ['balance'],
  selectAccount: 'disabled',
  onSuccess: function (e) {
    const bank = (e.enrollment && e.enrollment.institution && e.enrollment.institution.name) || 'your bank';
    document.getElementById('done').textContent = 'Connected to ' + bank + '.';
    document.getElementById('token').value = 'teller:' + btoa(JSON.stringify({t: e.accessToken, b: bank, e: e.enrollment && e.enrollment.id}));
    document.getElementById('code').style.display = 'block';
    document.getElementById('go').textContent = 'Connect another bank';
  }
}));
document.getElementById('go').onclick = function () { tc.open(); };
document.getElementById('copy').onclick = function () {
  const t = document.getElementById('token'); t.select();
  navigator.clipboard.writeText(t.value).then(() => { this.textContent = 'Copied'; });
};
</script></body></html>`;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.PORT || 8010);
  const host = process.env.HOST || '127.0.0.1';
  createRelay().listen(port, host, () => console.log(`teller relay on ${host}:${port}`));
}
