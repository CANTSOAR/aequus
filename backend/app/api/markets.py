"""Read-only market endpoints (plus shared serialization/phase helpers)."""

from __future__ import annotations

import time

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Challenge, Market, Trade, VoteRound

router = APIRouter(tags=["markets"])


# --------------------------------------------------------------------------
# Shared helpers (also used by challenges.py / validator.py)
# --------------------------------------------------------------------------

def num(value) -> str | None:
    """Serialize NUMERIC/int chain amounts as strings (never floats)."""
    return None if value is None else str(int(value))


def now_ts() -> int:
    return int(time.time())


def round_phase(rnd: VoteRound, now: int) -> str:
    if rnd.finalized:
        return "finalized"
    if now < rnd.commit_deadline:
        return "committing"
    if now < rnd.reveal_deadline:
        return "revealing"
    return "finalizable"


def challenge_phase(ch: Challenge, rnd: VoteRound | None, now: int) -> str:
    if ch.status == "resolved":
        return "resolved"
    if ch.status == "open":
        return "dispute_window" if now < (ch.dispute_cutoff or 0) else "undisputed_resolvable"
    # disputed
    return round_phase(rnd, now) if rnd is not None else "voting"


def challenge_json(ch: Challenge, rnd: VoteRound | None, now: int) -> dict:
    return {
        "challenge_id": ch.challenge_id,
        "market": ch.market,
        "challenger": ch.challenger,
        "status": ch.status,
        "phase": challenge_phase(ch, rnd, now),
        "claim_wad": num(ch.claim_wad),
        "price_at_file_wad": num(ch.price_at_file_wad),
        "bond": num(ch.bond),
        "dispute_cutoff": ch.dispute_cutoff,
        "is_genesis": ch.is_genesis,
        "disputer": ch.disputer,
        "vote_id": ch.vote_id,
        "was_disputed": ch.was_disputed,
        "challenger_won": ch.challenger_won,
        "resolved_price_wad": num(ch.resolved_price_wad),
        "payout": num(ch.payout),
        "filed_at": ch.filed_at.isoformat() if ch.filed_at else None,
        "resolved_at": ch.resolved_at.isoformat() if ch.resolved_at else None,
        "commit_deadline": rnd.commit_deadline if rnd else None,
        "reveal_deadline": rnd.reveal_deadline if rnd else None,
    }


async def rounds_for(session: AsyncSession, challenges: list[Challenge]) -> dict[tuple[str, int], VoteRound]:
    """Map (market, challenge_id) -> VoteRound for the given challenges."""
    keys = {(c.market, c.challenge_id) for c in challenges if c.status != "open"}
    if not keys:
        return {}
    markets = {m for m, _ in keys}
    rows = (
        await session.scalars(select(VoteRound).where(VoteRound.market.in_(markets)))
    ).all()
    return {
        (r.market, r.challenge_id): r
        for r in sorted(rows, key=lambda r: r.round_id)  # keep the latest round per challenge
        if (r.market, r.challenge_id) in keys
    }


def market_json(m: Market, open_challenge: dict | None) -> dict:
    return {
        "address": m.address,
        "creator": m.creator,
        "dispute_pool": m.dispute_pool,
        "asset_name": m.asset_name,
        "status": m.status,
        "initial_price_wad": num(m.initial_price_wad),
        "starting_price_wad": num(m.starting_price_wad),
        "mark_price_wad": num(m.mark_price_wad),
        "tvl": num(m.tvl),
        "gate_paid": num(m.gate_paid),
        "created_block": m.created_block,
        "created_at": m.created_at.isoformat() if m.created_at else None,
        "updated_at": m.updated_at.isoformat() if m.updated_at else None,
        "open_challenge": open_challenge,
    }


# --------------------------------------------------------------------------
# Routes
# --------------------------------------------------------------------------

@router.get("/markets")
async def list_markets(session: AsyncSession = Depends(get_db)):
    now = now_ts()
    markets = (
        await session.scalars(select(Market).order_by(Market.created_block.desc()))
    ).all()
    open_challenges = (
        await session.scalars(
            select(Challenge).where(Challenge.status.in_(("open", "disputed")))
        )
    ).all()
    rounds = await rounds_for(session, open_challenges)
    by_market: dict[str, Challenge] = {}
    for ch in sorted(open_challenges, key=lambda c: c.challenge_id):
        by_market[ch.market] = ch  # latest unresolved challenge per market
    out = []
    for m in markets:
        ch = by_market.get(m.address)
        summary = (
            challenge_json(ch, rounds.get((ch.market, ch.challenge_id)), now) if ch else None
        )
        out.append(market_json(m, summary))
    return {"markets": out}


@router.get("/markets/{address}")
async def market_detail(address: str, session: AsyncSession = Depends(get_db)):
    now = now_ts()
    market = await session.get(Market, address.lower())
    if market is None:
        raise HTTPException(status_code=404, detail="market not found")
    challenges = (
        await session.scalars(
            select(Challenge)
            .where(Challenge.market == market.address)
            .order_by(Challenge.challenge_id.desc())
        )
    ).all()
    current = next((c for c in challenges if c.status != "resolved"), None)
    rounds = await rounds_for(session, [c for c in (current,) if c])
    detail = market_json(
        market,
        challenge_json(current, rounds.get((current.market, current.challenge_id)), now)
        if current
        else None,
    )
    detail["current_challenge"] = detail.pop("open_challenge")
    detail["challenge_count"] = len(challenges)
    return detail


@router.get("/markets/{address}/trades")
async def market_trades(
    address: str,
    limit: int = Query(50, ge=1, le=200),
    before: int | None = Query(None, description="return trades with id < before"),
    session: AsyncSession = Depends(get_db),
):
    query = select(Trade).where(Trade.market == address.lower())
    if before is not None:
        query = query.where(Trade.id < before)
    rows = (await session.scalars(query.order_by(Trade.id.desc()).limit(limit))).all()
    trades = [
        {
            "id": t.id,
            "market": t.market,
            "trader": t.trader,
            "kind": t.kind,
            "is_long": t.is_long,
            "amount": num(t.amount),
            "margin": num(t.margin),
            "notional_wad": num(t.notional_wad),
            "new_base_size": num(t.new_base_size),
            "pnl_wad": num(t.pnl_wad),
            "price_wad": num(t.price_wad),
            "liquidator": t.liquidator,
            "block_number": t.block_number,
            "tx_hash": t.tx_hash,
            "created_at": t.created_at.isoformat() if t.created_at else None,
        }
        for t in rows
    ]
    next_before = rows[-1].id if len(rows) == limit else None
    return {"trades": trades, "next_before": next_before}
