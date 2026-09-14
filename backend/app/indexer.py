"""Chain indexer.

A background asyncio task that polls eth_getLogs from a persisted block
cursor (table `indexer_cursor`), decodes events against the exported ABIs,
and writes markets / trades / challenges / vote rounds into Postgres. It
also periodically refreshes each market's mark price and TVL via view calls.

The indexer idles cleanly while the deployment manifest says
`"deployed": false` (re-reading it every cycle, so a deploy is picked up
without a restart) and survives Postgres/RPC outages by retrying.
"""

from __future__ import annotations

import asyncio
import logging
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from eth_utils import event_abi_to_log_topic
from hexbytes import HexBytes
from sqlalchemy import select, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from web3 import AsyncWeb3, Web3

from . import db
from .config import Settings, load_abi, load_manifest
from .models import Challenge, IndexerCursor, Market, Trade, VoteAction, VoteRound

log = logging.getLogger("aequus.indexer")

FACTORY_EVENTS = ("MarketCreated",)
MARKET_EVENTS = (
    "MarketWentLive",
    "Deposited",
    "Withdrawn",
    "PositionOpened",
    "PositionClosed",
    "Liquidated",
    "ChallengeFiled",
    "ChallengeDisputed",
    "ChallengeResolved",
)
VOTING_EVENTS = ("RoundStarted", "Committed", "Revealed", "Finalized")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


@dataclass(frozen=True)
class DecodedEvent:
    source: str  # "factory" | "market" | "voting"
    name: str
    args: dict[str, Any]
    address: str  # lowercase emitter address
    block_number: int
    tx_hash: str
    log_index: int


class EventRegistry:
    """topic0 -> ABI event decoder, built from the real exported ABIs."""

    def __init__(self, abis_dir: Path):
        w3 = Web3()  # codec only, no provider needed
        self._by_topic: dict[bytes, tuple[str, Any]] = {}
        for source, abi_name, names in (
            ("factory", "MarketFactory", FACTORY_EVENTS),
            ("market", "Market", MARKET_EVENTS),
            ("voting", "ValidatorVoting", VOTING_EVENTS),
        ):
            contract = w3.eth.contract(abi=load_abi(abis_dir, abi_name))
            for name in names:
                event = contract.events[name]()
                self._by_topic[event_abi_to_log_topic(event.abi)] = (source, event)
        self.topics: list[bytes] = list(self._by_topic.keys())

    def decode(self, raw_log: Any) -> DecodedEvent | None:
        topics = raw_log["topics"]
        if not topics:
            return None
        entry = self._by_topic.get(bytes(HexBytes(topics[0])))
        if entry is None:
            return None
        source, event = entry
        # Guard against topic0 collisions with unrelated contracts on the same
        # chain: a foreign event can share our signature hash but declare a
        # different number of indexed params. Decoding it raises LogTopicError
        # and would halt the whole indexer, so skip any log whose indexed-topic
        # count doesn't match this event's ABI.
        indexed = sum(1 for inp in event.abi.get("inputs", []) if inp.get("indexed"))
        if indexed != len(topics) - 1:
            return None
        try:
            data = event.process_log(raw_log)
        except Exception:  # noqa: BLE001 — never let one bad log stop indexing
            return None
        return DecodedEvent(
            source=source,
            name=data["event"],
            args=dict(data["args"]),
            address=str(data["address"]).lower(),
            block_number=int(data["blockNumber"]),
            tx_hash=HexBytes(data["transactionHash"]).to_0x_hex(),
            log_index=int(data["logIndex"]),
        )


class Indexer:
    def __init__(self, settings: Settings):
        self.settings = settings
        self.last_block: int | None = None  # exposed to /healthz
        self.deployed: bool = False
        self._registry: EventRegistry | None = None
        self._w3: AsyncWeb3 | None = None
        self._market_abi: list | None = None
        self._known_markets: set[str] | None = None
        self._block_ts: dict[int, int] = {}
        self._last_price_refresh = 0.0
        self._idle_logged = False

    # -- plumbing ----------------------------------------------------------

    def _get_w3(self) -> AsyncWeb3:
        if self._w3 is None:
            self._w3 = AsyncWeb3(AsyncWeb3.AsyncHTTPProvider(self.settings.rpc_url))
        return self._w3

    def _get_registry(self) -> EventRegistry:
        if self._registry is None:
            self._registry = EventRegistry(self.settings.abis_dir)
        return self._registry

    async def _block_time(self, w3: AsyncWeb3, number: int) -> datetime:
        ts = self._block_ts.get(number)
        if ts is None:
            block = await w3.eth.get_block(number)
            ts = int(block["timestamp"])
            if len(self._block_ts) > 512:
                self._block_ts.clear()
            self._block_ts[number] = ts
        return datetime.fromtimestamp(ts, tz=timezone.utc)

    async def _load_cursor(self, session) -> int | None:
        row = await session.get(IndexerCursor, 1)
        return None if row is None else int(row.block_number)

    async def _save_cursor(self, session, block_number: int) -> None:
        row = await session.get(IndexerCursor, 1)
        if row is None:
            session.add(IndexerCursor(id=1, block_number=block_number, updated_at=_utcnow()))
        else:
            row.block_number = block_number
            row.updated_at = _utcnow()

    # -- main loop ---------------------------------------------------------

    async def run(self) -> None:
        log.info("indexer task started (poll interval %.1fs)", self.settings.poll_interval)
        while True:
            try:
                await self._tick()
            except asyncio.CancelledError:
                raise
            except Exception:
                log.exception("indexer tick failed; retrying")
            await asyncio.sleep(self.settings.poll_interval)

    async def _tick(self) -> None:
        manifest = load_manifest(self.settings.deployments_file)
        self.deployed = manifest.deployed
        if not manifest.deployed:
            if not self._idle_logged:
                log.info(
                    "contracts not deployed yet (%s) — indexer idling",
                    self.settings.deployments_file,
                )
                self._idle_logged = True
            return
        self._idle_logged = False

        factory = manifest.contracts["MarketFactory"].lower()
        voting = (manifest.contracts.get("ValidatorVoting") or "").lower()
        registry = self._get_registry()
        w3 = self._get_w3()
        # Index only up to (head - confirmations): staying a few blocks behind
        # the tip keeps a shallow Base Sepolia reorg from leaving orphaned rows
        # in Postgres (audit MEDIUM-5). Below the confirmation depth there is
        # simply nothing to do this tick.
        head = int(await w3.eth.block_number) - self.settings.confirmations
        if head < 0:
            return

        if db.SessionLocal is None:
            db.setup(self.settings)

        async with db.SessionLocal() as session:
            cursor = await self._load_cursor(session)
            if cursor is None:
                cursor = (
                    self.settings.start_block - 1
                    if self.settings.start_block is not None
                    else head
                )
                await self._save_cursor(session, cursor)
                await session.commit()
                self.last_block = cursor
                log.info("indexer cursor initialised at block %s", cursor)

            if self._known_markets is None:
                rows = await session.scalars(select(Market.address))
                self._known_markets = {addr.lower() for addr in rows}

            frm = cursor + 1
            while frm <= head:
                to = min(frm + self.settings.max_block_range - 1, head)
                logs = await w3.eth.get_logs(
                    {
                        "fromBlock": frm,
                        "toBlock": to,
                        "topics": [[Web3.to_hex(t) for t in registry.topics]],
                    }
                )
                for raw in logs:  # already ordered by (block, logIndex)
                    event = registry.decode(raw)
                    if event is not None:
                        await self._handle(session, w3, event, factory, voting)
                await self._save_cursor(session, to)
                await session.commit()
                self.last_block = to
                frm = to + 1

            self.last_block = head

            if time.monotonic() - self._last_price_refresh >= self.settings.price_refresh_interval:
                await self._refresh_market_state(session, w3)
                await session.commit()
                self._last_price_refresh = time.monotonic()

    # -- event handlers ----------------------------------------------------

    async def _handle(
        self, session, w3: AsyncWeb3, ev: DecodedEvent, factory: str, voting: str
    ) -> None:
        if ev.source == "factory":
            if ev.address != factory:
                return
            await self._on_market_created(session, w3, ev)
        elif ev.source == "voting":
            if ev.address != voting:
                return
            await self._on_voting_event(session, w3, ev)
        else:  # market event — only from markets created by our factory
            if ev.address not in (self._known_markets or set()):
                return
            await self._on_market_event(session, w3, ev)

    async def _on_market_created(self, session, w3: AsyncWeb3, ev: DecodedEvent) -> None:
        a = ev.args
        market = str(a["market"]).lower()
        stmt = (
            pg_insert(Market)
            .values(
                address=market,
                creator=str(a["creator"]).lower(),
                dispute_pool=str(a["disputePool"]).lower(),
                asset_name=a["assetName"],
                initial_price_wad=int(a["initialPriceWad"]),
                gate_paid=int(a["gatePaid"]),
                status="genesis",
                created_block=ev.block_number,
                created_at=await self._block_time(w3, ev.block_number),
                updated_at=_utcnow(),
            )
            .on_conflict_do_nothing(index_elements=["address"])
        )
        await session.execute(stmt)
        self._known_markets = self._known_markets or set()
        self._known_markets.add(market)
        log.info("indexed MarketCreated %s (%s)", market, a["assetName"])

    async def _on_market_event(self, session, w3: AsyncWeb3, ev: DecodedEvent) -> None:
        a = ev.args
        market = ev.address
        block_time = await self._block_time(w3, ev.block_number)

        def trade_row(**fields) -> None:
            stmt = (
                pg_insert(Trade)
                .values(
                    market=market,
                    block_number=ev.block_number,
                    tx_hash=ev.tx_hash,
                    log_index=ev.log_index,
                    created_at=block_time,
                    **fields,
                )
                .on_conflict_do_nothing(constraint="uq_trades_tx_log")
            )
            return stmt

        if ev.name == "MarketWentLive":
            await session.execute(
                update(Market)
                .where(Market.address == market)
                .values(
                    status="live",
                    starting_price_wad=int(a["startingPriceWad"]),
                    updated_at=_utcnow(),
                )
            )
        elif ev.name == "Deposited":
            await session.execute(
                trade_row(trader=str(a["trader"]).lower(), kind="deposit", amount=int(a["amount"]))
            )
        elif ev.name == "Withdrawn":
            await session.execute(
                trade_row(trader=str(a["trader"]).lower(), kind="withdraw", amount=int(a["amount"]))
            )
        elif ev.name == "PositionOpened":
            await session.execute(
                trade_row(
                    trader=str(a["trader"]).lower(),
                    kind="open",
                    is_long=bool(a["isLong"]),
                    margin=int(a["margin"]),
                    notional_wad=int(a["notionalWad"]),
                    new_base_size=int(a["newBaseSize"]),
                    price_wad=int(a["price"]),
                )
            )
        elif ev.name == "PositionClosed":
            await session.execute(
                trade_row(
                    trader=str(a["trader"]).lower(),
                    kind="close",
                    pnl_wad=int(a["pnlWad"]),
                    price_wad=int(a["price"]),
                )
            )
        elif ev.name == "Liquidated":
            await session.execute(
                trade_row(
                    trader=str(a["trader"]).lower(),
                    kind="liquidation",
                    liquidator=str(a["liquidator"]).lower(),
                    pnl_wad=int(a["pnlWad"]),
                    price_wad=int(a["price"]),
                )
            )
        elif ev.name == "ChallengeFiled":
            stmt = (
                pg_insert(Challenge)
                .values(
                    market=market,
                    challenge_id=int(a["challengeId"]),
                    challenger=str(a["challenger"]).lower(),
                    claim_wad=int(a["claimWad"]),
                    price_at_file_wad=int(a["priceAtFile"]),
                    bond=int(a["bond"]),
                    dispute_cutoff=int(a["disputeCutoff"]),
                    is_genesis=bool(a["isGenesis"]),
                    status="open",
                    filed_block=ev.block_number,
                    filed_at=block_time,
                    updated_at=_utcnow(),
                )
                .on_conflict_do_nothing(index_elements=["market", "challenge_id"])
            )
            await session.execute(stmt)
        elif ev.name == "ChallengeDisputed":
            await session.execute(
                update(Challenge)
                .where(
                    Challenge.market == market,
                    Challenge.challenge_id == int(a["challengeId"]),
                )
                .values(
                    status="disputed",
                    disputer=str(a["disputer"]).lower(),
                    vote_id=int(a["voteId"]),
                    updated_at=_utcnow(),
                )
            )
        elif ev.name == "ChallengeResolved":
            await session.execute(
                update(Challenge)
                .where(
                    Challenge.market == market,
                    Challenge.challenge_id == int(a["challengeId"]),
                )
                .values(
                    status="resolved",
                    was_disputed=bool(a["wasDisputed"]),
                    challenger_won=bool(a["challengerWon"]),
                    resolved_price_wad=int(a["resolvedPriceWad"]),
                    payout=int(a["payout"]),
                    resolved_at=block_time,
                    updated_at=_utcnow(),
                )
            )

    async def _on_voting_event(self, session, w3: AsyncWeb3, ev: DecodedEvent) -> None:
        a = ev.args
        block_time = await self._block_time(w3, ev.block_number)

        if ev.name == "RoundStarted":
            stmt = (
                pg_insert(VoteRound)
                .values(
                    round_id=int(a["roundId"]),
                    market=str(a["market"]).lower(),
                    challenge_id=int(a["challengeId"]),
                    claim_wad=int(a["claimWad"]),
                    filed_at=int(a["filedAt"]),
                    commit_deadline=int(a["commitDeadline"]),
                    reveal_deadline=int(a["revealDeadline"]),
                    finalized=False,
                    created_block=ev.block_number,
                    created_at=block_time,
                )
                .on_conflict_do_nothing(index_elements=["round_id"])
            )
            await session.execute(stmt)
        elif ev.name in ("Committed", "Revealed"):
            stmt = (
                pg_insert(VoteAction)
                .values(
                    round_id=int(a["roundId"]),
                    validator=str(a["validator"]).lower(),
                    action="commit" if ev.name == "Committed" else "reveal",
                    price_wad=int(a["priceWad"]) if "priceWad" in a else None,
                    stake=int(a["stake"]) if "stake" in a else None,
                    block_number=ev.block_number,
                    tx_hash=ev.tx_hash,
                    log_index=ev.log_index,
                    created_at=block_time,
                )
                .on_conflict_do_nothing(constraint="uq_vote_actions_tx_log")
            )
            await session.execute(stmt)
        elif ev.name == "Finalized":
            await session.execute(
                update(VoteRound)
                .where(VoteRound.round_id == int(a["roundId"]))
                .values(
                    finalized=True,
                    median_wad=int(a["medianWad"]),
                    reveal_count=int(a["revealCount"]),
                    effective_at=int(a["effectiveAt"]),
                )
            )

    # -- periodic mark price / TVL refresh ----------------------------------

    async def _refresh_market_state(self, session, w3: AsyncWeb3) -> None:
        if self._market_abi is None:
            self._market_abi = load_abi(self.settings.abis_dir, "Market")
        rows = (
            await session.scalars(
                select(Market.address).where(Market.status.in_(("genesis", "live")))
            )
        ).all()
        for address in rows:
            contract = w3.eth.contract(
                address=Web3.to_checksum_address(address), abi=self._market_abi
            )
            values: dict[str, Any] = {}
            try:
                values["mark_price_wad"] = int(await contract.functions.markPrice().call())
            except Exception as exc:  # view may revert pre-genesis
                log.debug("markPrice() failed for %s: %s", address, exc)
            try:
                values["tvl"] = int(await contract.functions.tvl().call())
            except Exception as exc:
                log.debug("tvl() failed for %s: %s", address, exc)
            if values:
                values["updated_at"] = _utcnow()
                await session.execute(
                    update(Market).where(Market.address == address).values(**values)
                )
