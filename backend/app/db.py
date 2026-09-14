"""Async SQLAlchemy engine/session setup.

Schema is created with `Base.metadata.create_all` on startup (Alembic
migrations come later). Everything degrades gracefully when Postgres is
down: startup does not fail, and API routes answer 503 instead of 500.
"""

from __future__ import annotations

import logging
from typing import AsyncIterator

from fastapi import HTTPException
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.orm import DeclarativeBase

from .config import Settings, get_settings

log = logging.getLogger("aequus.db")


class Base(DeclarativeBase):
    pass


engine: AsyncEngine | None = None
SessionLocal: async_sessionmaker[AsyncSession] | None = None


def setup(settings: Settings | None = None) -> None:
    global engine, SessionLocal
    if engine is not None:
        return
    settings = settings or get_settings()
    engine = create_async_engine(settings.database_url, pool_pre_ping=True)
    SessionLocal = async_sessionmaker(engine, expire_on_commit=False)


async def try_create_all() -> bool:
    """Create tables; return False (never raise) if the database is down."""
    from . import models  # noqa: F401  — register tables on Base.metadata

    if engine is None:
        setup()
    try:
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
        log.info("database schema ensured")
        return True
    except (SQLAlchemyError, OSError) as exc:
        log.warning("database unavailable at startup (%s); continuing degraded", exc)
        return False


async def get_db() -> AsyncIterator[AsyncSession]:
    """FastAPI dependency: yields a session, mapping connection failures to 503."""
    if SessionLocal is None:
        setup()
    try:
        async with SessionLocal() as session:
            yield session
    except (SQLAlchemyError, OSError) as exc:
        log.warning("database error while serving request: %s", exc)
        raise HTTPException(status_code=503, detail="database unavailable") from exc
