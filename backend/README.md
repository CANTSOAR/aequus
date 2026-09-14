# Aequus Backend

FastAPI backend for the Aequus synthetic-markets platform: SIWE auth, a
chain indexer (Base Sepolia, `eth_getLogs` polling into Postgres), and a
read-only API for the frontend and validator portal.

Validator commit/reveal transactions are signed client-side by the
validator's own wallet — the backend never holds keys or proxies
transactions.

## Setup

Requires Python 3.12, Docker (for local Postgres/Redis).

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

docker-compose up -d          # postgres:16 on 5432, redis:7 on 6379

uvicorn app.main:app --reload --port 8000
```

Run tests (no chain, Postgres, or Redis needed):

```bash
python -m pytest
```

Database schema is created with SQLAlchemy `create_all` on startup
(Alembic migrations come later). The app starts and serves `/healthz`
even when Postgres/Redis are down and while the contracts are not yet
deployed — the indexer idles until `deployments/base-sepolia.json` flips
`"deployed": true` (the manifest is re-read every poll, no restart needed).

## Environment variables

| Variable | Default | Description |
|---|---|---|
| `DATABASE_URL` | `postgresql+asyncpg://aequus:aequus@localhost:5432/aequus` | Async SQLAlchemy DSN (matches docker-compose). |
| `REDIS_URL` | `redis://localhost:6379/0` | Redis for SIWE nonces (5-min TTL, single-use). |
| `RPC_URL` | `https://sepolia.base.org` | Base Sepolia JSON-RPC endpoint. |
| `DEPLOYMENTS_FILE` | `../deployments/base-sepolia.json` | Deployment manifest; addresses + `deployed` flag are read from here. ABIs are loaded from `<dir>/abis/`. |
| `SESSION_SECRET` | `dev-secret-change-me` | HS256 secret for session JWTs. Set a real one. |
| `SIWE_DOMAIN` | `localhost:3000` | Expected `domain` in SIWE messages. |
| `FRONTEND_ORIGIN` | `http://localhost:3000` | CORS allowed origin (credentials enabled). |
| `CHAIN_ID` | `84532` | Expected SIWE chain id (Base Sepolia). |
| `POLL_INTERVAL` | `5` | Indexer poll interval, seconds. |
| `START_BLOCK` | *(unset)* | First block to index on a fresh cursor; defaults to the current head at first run. |
| `SESSION_TTL_SECONDS` | `86400` | Session JWT / cookie lifetime. |
| `PRICE_REFRESH_INTERVAL` | `30` | How often `markPrice()`/`tvl()` view calls refresh the markets table, seconds. |
| `MAX_BLOCK_RANGE` | `1000` | Max blocks per `eth_getLogs` request. |

A `.env` file in `backend/` is loaded automatically (see `.env.example`).

## API

| Endpoint | Description |
|---|---|
| `GET /healthz` | `{ok, indexer_block, deployed}` — never 500s, even fully degraded. |
| `GET /auth/nonce` | Issue a SIWE nonce (Redis, 5-min TTL). |
| `POST /auth/verify` | `{message, signature}` → verifies SIWE, sets httpOnly session cookie, returns `{token, address}`. |
| `GET /auth/me` | `{address}` from the JWT (cookie or `Authorization: Bearer`), else 401. |
| `GET /markets` | Markets with mark price, TVL, and open-challenge summary. |
| `GET /markets/{address}` | Market detail incl. current challenge phase and dispute pool. |
| `GET /markets/{address}/trades` | Recent trades, paginated via `?limit=&before=`. |
| `GET /challenges?status=open\|disputed\|resolved` | Challenges across markets. |
| `GET /validator/pending` | Unfinalized vote rounds with phase (`committing`/`revealing`/`finalizable`) and challenge context. |

All on-chain amounts are serialized as **strings**: USDC values are
6-decimal integers, prices/notionals are 18-decimal wads.
