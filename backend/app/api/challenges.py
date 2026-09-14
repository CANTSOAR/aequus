"""Cross-market challenge listing."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Challenge, Market
from .markets import challenge_json, now_ts, rounds_for

router = APIRouter(tags=["challenges"])


@router.get("/challenges")
async def list_challenges(
    status: str | None = Query(None, pattern="^(open|disputed|resolved)$"),
    limit: int = Query(100, ge=1, le=500),
    session: AsyncSession = Depends(get_db),
):
    now = now_ts()
    query = select(Challenge)
    if status:
        query = query.where(Challenge.status == status)
    challenges = (
        await session.scalars(
            query.order_by(Challenge.filed_block.desc(), Challenge.challenge_id.desc()).limit(limit)
        )
    ).all()
    rounds = await rounds_for(session, list(challenges))
    asset_names: dict[str, str] = {}
    if challenges:
        rows = (
            await session.execute(
                select(Market.address, Market.asset_name).where(
                    Market.address.in_({c.market for c in challenges})
                )
            )
        ).all()
        asset_names = {address: name for address, name in rows}
    out = []
    for ch in challenges:
        item = challenge_json(ch, rounds.get((ch.market, ch.challenge_id)), now)
        item["asset_name"] = asset_names.get(ch.market)
        out.append(item)
    return {"challenges": out}
