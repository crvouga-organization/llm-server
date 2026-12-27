# LLM Proxy

Transparent HTTP proxy that forwards all requests to a configurable backend while logging raw request/response data to PostgreSQL. Runs as a Bun server in Docker at `llm-proxy.chrisvouga.dev`.

Railway probes `GET /ready` before releasing an image. This reads the current PostgreSQL configuration and checks the configured upstream's model list. Only a nonempty, valid list returns HTTP 200. Failures return 503. The response contains only a readiness boolean. The public hostname remains on the original service until the private replacement passes its migration checks.

## Architecture

```
Client → llm-proxy.chrisvouga.dev → Docker/Bun on Railway → backend (from config table)
                                              ↓
                                         PostgreSQL (config + raw JSONB logs)
```

The upstream backend URL and optional auth headers are stored in `llm_proxy.config` — not in environment variables or app code. Until that row exists, proxied requests return **503 Proxy not configured**.

## Prerequisites

Install Bun, Docker and the PostgreSQL client. Export `DATABASE_URL` for
your own development database. Production uses the role created by the
[OpenTofu root](../infra/) in a dedicated PlanetScale database.
The automated tests run against a disposable local database. The smoke
tests use the repository's optional `OPENAI_API_KEY` secret only for the
default proxy URL on the default branch. Other endpoints use the local
test key.

## Setup

1. **Create the database tables**:
   ```bash
   # Ensure DATABASE_URL is set in your environment
   ./proxy/database/setup.sh
   ```

2. **Configure the backend** (required before the proxy will forward traffic):
   ```sql
   INSERT INTO llm_proxy.config (backend_url, backend_headers)
   VALUES (
     'https://your-llm-api.example',
     '{"Authorization":"Bearer sk-..."}'::jsonb
   );
   ```

   Or use the **Backend** card in the UI at `/ui` to set the URL and upstream headers.

3. **Install dependencies**:
   ```bash
   bun install
   ```

4. **Run locally**:
   ```bash
   bun run dev
   ```

   Server listens on `http://localhost:8080` by default (`PORT` env overrides).

## Deployment

[Deploy](../.github/workflows/deploy.yml) builds the image from
[`proxy/Dockerfile`](Dockerfile) and runs OpenTofu with a dedicated R2
state bucket. Repository secrets supply the state credentials
(`STATE_BUCKET`, `PROJECT_STATE_ACCESS_KEY_ID`, `PROJECT_STATE_SECRET_ACCESS_KEY`,
`PROJECT_STATE_PASSPHRASE`), the Railway credential (`RAILWAY_TOKEN`),
the existing project connection (`PROJECT_DATABASE_URL`) and Docker Hub
publisher (`DOCKER_USERNAME`, `DOCKER_PASSWORD`). `CLOUDFLARE_ACCOUNT_ID` identifies
the state endpoint. The [database operator](../infra/database/README.md)
manages the PostgreSQL branch and role. Releases use the application role.
Only the routing and recovery operators need Cloudflare API credentials.
The release checks public readiness and model discovery through the existing route.

The manifest omits the hostname permanently. The [routing root](../infra/routing/README.md)
owns the public binding and DNS. Verify all three tables and the singleton backend row before attaching it.
Run `make proxy-db` from the repository root with an explicit target URL for
subsequent schema updates. Redeploy via the Deploy workflow on main.

## Proxy config

| Column | Type | Description |
|--------|------|-------------|
| `id` | SMALLINT | Always `1` (singleton row) |
| `backend_url` | TEXT | Upstream origin, e.g. `https://api.openai.com` or `https://lm-studio.example.com` |
| `backend_headers` | JSONB | Upstream request headers (API keys, bearer tokens, etc.) |
| `updated_at` | TIMESTAMPTZ | Last time the backend config was changed |

## Development

```bash
bun run dev
bun run check
```

### Docker

```bash
docker build -t llm-proxy proxy/
docker run -e DATABASE_URL='...' -p 8080:8080 llm-proxy
```

## Testing

```bash
make proxy-test
# Or from proxy/
bun run test
```

## Dashboard

Open `/ui` on the proxy (e.g. `https://llm-proxy.chrisvouga.dev/ui`).

Implementation lives in [`src/dashboard/`](src/dashboard/).
