# Teller relay

Teller needs its client certificate on every API call, so the certificate
can't ship in the app. `server.mjs` holds it and forwards three read-only
requests. It has no dependencies, stores nothing and logs no tokens or
balances. Each person's Teller access token stays in their own encrypted
vault and comes with each request.

| Route | Does |
|---|---|
| `GET /connect` | Page that opens Teller Connect (balances only) and shows a `teller:` code to paste into the app |
| `GET /v1/accounts` | `api.teller.io/accounts` |
| `GET /v1/accounts/:id/balances` | `api.teller.io/accounts/:id/balances` |
| `GET /health` | `{ok, env}` |

Anything else is refused (writes get 405, other paths 404). 120 requests a
minute per IP.

## Run

```sh
docker run -d --name teller-relay --restart unless-stopped \
  -p 127.0.0.1:8010:8010 \
  -v /opt/familyvault/teller-relay:/app:ro \
  -e HOST=0.0.0.0 -e TELLER_APP_ID=app_xxx -e TELLER_ENV=development \
  -e TELLER_CERT=/app/certs/certificate.pem -e TELLER_KEY=/app/certs/private_key.pem \
  -e ALLOWED_ORIGINS=http://localhost:7357 \
  node:20-alpine node /app/server.mjs
```

Expose it through the Cloudflare tunnel as `bank.maanyaventures.com`. The
app's default relay is that URL; override with
`--dart-define=TELLER_RELAY_URL=https://...`.

## Test

```sh
node --test relay/teller/server.test.mjs
```

## Cost

Teller's development environment is free for 100 bank connections
(enrollments). Deleting one doesn't give the slot back. Past that, Teller's
production plan is paid; SimpleFIN Bridge (paid by each user) remains as the
no-cost-to-us option in the app.
