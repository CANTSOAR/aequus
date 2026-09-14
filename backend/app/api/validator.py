"""Validator portal (read-only).

Surfaces pending vote rounds with everything a validator needs to research
and vote. Commit/reveal transactions are signed client-side by the
validator's own wallet — they are NEVER proxied through this backend.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Challenge, Market, VoteAction, VoteRound
from .markets import now_ts, num, round_phase

router = APIRouter(prefix="/validator", tags=["validator"])


@router.get("/pending")
async def pending_rounds(session: AsyncSession = Depends(get_db)):
    """Vote rounds that are not yet finalized (committing, revealing, or
    awaiting finalization), enriched with market/challenge context."""
    now = now_ts()
    rounds = (
        await session.scalars(
            select(VoteRound)
            .where(VoteRound.finalized.is_(False))
            .order_by(VoteRound.round_id.asc())
        )
    ).all()

    markets: dict[str, Market] = {}
    challenges: dict[tuple[str, int], Challenge] = {}
    actions: dict[int, list[VoteAction]] = {}
    if rounds:
        market_rows = (
            await session.scalars(
                select(Market).where(Market.address.in_({r.market for r in rounds}))
            )
        ).all()
        markets = {m.address: m for m in market_rows}
        challenge_rows = (
            await session.scalars(
                select(Challenge).where(Challenge.market.in_({r.market for r in rounds}))
            )
        ).all()
        challenges = {(c.market, c.challenge_id): c for c in challenge_rows}
        action_rows = (
            await session.scalars(
                select(VoteAction).where(
                    VoteAction.round_id.in_({r.round_id for r in rounds})
                )
            )
        ).all()
        for act in action_rows:
            actions.setdefault(act.round_id, []).append(act)

    out = []
    for rnd in rounds:
        market = markets.get(rnd.market)
        challenge = challenges.get((rnd.market, rnd.challenge_id))
        round_actions = actions.get(rnd.round_id, [])
        out.append(
            {
                "round_id": rnd.round_id,
                "market": rnd.market,
                "asset_name": market.asset_name if market else None,
                "dispute_pool": market.dispute_pool if market else None,
                "challenge_id": rnd.challenge_id,
                "claim_wad": num(rnd.claim_wad),
                # challenge-time reference data for the validator's research
                "price_at_file_wad": num(challenge.price_at_file_wad) if challenge else None,
                "bond": num(challenge.bond) if challenge else None,
                "is_genesis": challenge.is_genesis if challenge else None,
                "challenger": challenge.challenger if challenge else None,
                "filed_at": rnd.filed_at,
                "commit_deadline": rnd.commit_deadline,
                "reveal_deadline": rnd.reveal_deadline,
                "phase": round_phase(rnd, now),
                "commits": sorted(
                    {a.validator for a in round_actions if a.action == "commit"}
                ),
                "reveals": [
                    {
                        "validator": a.validator,
                        "price_wad": num(a.price_wad),
                        "stake": num(a.stake),
                    }
                    for a in round_actions
                    if a.action == "reveal"
                ],
            }
        )
    return {"now": now, "rounds": out}
