"""Aequus backend — FastAPI app wiring.

Startup degrades gracefully: Postgres/Redis being down or the contracts not
being deployed never prevents the app from starting, and /healthz never 500s.
"""

from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager

import redis.asyncio as aioredis
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from . import db
from .api.challenges import router as challenges_router
from .api.markets import router as markets_router
from .api.validator import router as validator_router
from .auth import router as auth_router
from .config import get_settings, load_manifest
from .indexer import Indexer

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
log = logging.getLogger("aequus.main")


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()

    db.setup(settings)
    app.state.db_ready = await db.try_create_all()  # False (not fatal) if PG is down

    # redis-py connects lazily, so this succeeds even with Redis down;
    # auth endpoints answer 503 until it comes back.
    app.state.redis = aioredis.from_url(settings.redis_url, decode_responses=True)

    app.state.indexer = Indexer(settings)
    app.state.indexer_task = asyncio.create_task(app.state.indexer.run())

    if not settings.auth_secure:
        log.warning(
            "SESSION_SECRET is unset/placeholder — SIWE auth is DISABLED (endpoints 503). "
            "Set a strong SESSION_SECRET (>=32 chars) to enable it."
        )

    yield

    app.state.indexer_task.cancel()
    try:
        await app.state.indexer_task
    except (asyncio.CancelledError, Exception):  # noqa: B902
        pass
    try:
        await app.state.redis.aclose()
    except Exception:
        pass


settings = get_settings()
app = FastAPI(title="Aequus Backend", version="0.1.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[settings.frontend_origin],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth_router)
app.include_router(markets_router)
app.include_router(challenges_router)
app.include_router(validator_router)


@app.get("/healthz")
async def healthz():
    indexer = getattr(app.state, "indexer", None)
    manifest = load_manifest(get_settings().deployments_file)
    return {
        "ok": True,
        "indexer_block": indexer.last_block if indexer else None,
        "deployed": manifest.deployed,
        "auth_enabled": get_settings().auth_secure,
    }
