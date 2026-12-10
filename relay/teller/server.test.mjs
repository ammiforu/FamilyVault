// Run: node --test relay/teller/
import assert from 'node:assert/strict';
import http from 'node:http';
import { test } from 'node:test';
import { createRelay } from './server.mjs';

function listen(server) {
  return new Promise((r) => server.listen(0, '127.0.0.1', () => r(`http://127.0.0.1:${server.address().port}`)));
}

test('forwards only read-only account calls, with the caller token', async () => {
  const seen = [];
  const upstream = http.createServer((req, res) => {
    seen.push({ url: req.url, auth: req.headers.authorization });
    res.setHeader('Content-Type', 'application/json');
    res.end(req.url === '/accounts' ? '[{"id":"acc_1"}]' : '{"ledger":"12.00"}');
  });
  const up = await listen(upstream);
  const relay = createRelay({ TELLER_APP_ID: 'app_x', TELLER_API_BASE: up, ALLOWED_ORIGINS: 'http://localhost:7357' });
  const base = await listen(relay);
  const auth = 'Basic ' + Buffer.from('tok_abc:').toString('base64');
  try {
    let r = await fetch(`${base}/v1/accounts`, { headers: { Authorization: auth, Origin: 'http://localhost:7357' } });
    assert.equal(r.status, 200);
    assert.equal(r.headers.get('access-control-allow-origin'), 'http://localhost:7357');
    assert.deepEqual(await r.json(), [{ id: 'acc_1' }]);

    r = await fetch(`${base}/v1/accounts/acc_1/balances`, { headers: { Authorization: auth } });
    assert.deepEqual(await r.json(), { ledger: '12.00' });
    assert.deepEqual(seen, [
      { url: '/accounts', auth },
      { url: '/accounts/acc_1/balances', auth },
    ]);

    // Other origins get no CORS header; no token is refused; writes are refused; paths are allow-listed.
    r = await fetch(`${base}/v1/accounts`, { headers: { Authorization: auth, Origin: 'https://evil.example' } });
    assert.equal(r.headers.get('access-control-allow-origin'), null);
    assert.equal((await fetch(`${base}/v1/accounts`)).status, 401);
    assert.equal((await fetch(`${base}/v1/accounts`, { method: 'DELETE', headers: { Authorization: auth } })).status, 405);
    assert.equal((await fetch(`${base}/v1/accounts/acc_1/transactions`, { headers: { Authorization: auth } })).status, 404);
    assert.equal((await fetch(`${base}/v1/accounts/..%2Fpayments/balances`, { headers: { Authorization: auth } })).status, 404);
    assert.equal(seen.length, 3); // the other-origin call is answered; browsers just can't read it
  } finally {
    relay.close();
    upstream.close();
  }
});

test('connect page carries the app id and environment', async () => {
  const relay = createRelay({ TELLER_APP_ID: 'app_123', TELLER_ENV: 'sandbox', TELLER_API_BASE: 'http://127.0.0.1:1' });
  const base = await listen(relay);
  try {
    const html = await (await fetch(`${base}/connect`)).text();
    assert.match(html, /"applicationId":"app_123"/);
    assert.match(html, /"environment":"sandbox"/);
    assert.match(html, /products: \['balance'\]/);
    assert.deepEqual(await (await fetch(`${base}/health`)).json(), { ok: true, env: 'sandbox' });
  } finally {
    relay.close();
  }
});
