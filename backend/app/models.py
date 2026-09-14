"""SQLAlchemy ORM models.

Money/price columns: USDC amounts are 6-decimal integers and prices/notionals
are 18-decimal wads. Both are stored as NUMERIC(78, 0) (raw integer units,
enough for a full uint256) and serialized as strings — never floats.
"""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import (
    BigInteger,
    Boolean,
    DateTime,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base

# Raw uint256/int256 integer units.
UINT = Numeric(78, 0)


class IndexerCursor(Base):
    __tablename__ = "indexer_cursor"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)  # always 1
    block_number: Mapped[int] = mapped_column(BigInteger, nullable=False)
    updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Market(Base):
    __tablename__ = "markets"

    address: Mapped[str] = mapped_column(String(42), primary_key=True)  # lowercase
    creator: Mapped[str] = mapped_column(String(42), nullable=False)
    dispute_pool: Mapped[str] = mapped_column(String(42), nullable=False)
    asset_name: Mapped[str] = mapped_column(Text, nullable=False)
    initial_price_wad: Mapped[object] = mapped_column(UINT, nullable=False)
    gate_paid: Mapped[object] = mapped_column(UINT, nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="genesis")
    starting_price_wad: Mapped[object | None] = mapped_column(UINT)
    mark_price_wad: Mapped[object | None] = mapped_column(UINT)
    tvl: Mapped[object | None] = mapped_column(UINT)
    created_block: Mapped[int] = mapped_column(BigInteger, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Trade(Base):
    """One row per trader-facing market event: deposits, withdrawals,
    position opens/closes, and liquidations."""

    __tablename__ = "trades"
    __table_args__ = (UniqueConstraint("tx_hash", "log_index", name="uq_trades_tx_log"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    market: Mapped[str] = mapped_column(String(42), nullable=False, index=True)
    trader: Mapped[str] = mapped_column(String(42), nullable=False, index=True)
    kind: Mapped[str] = mapped_column(String(12), nullable=False)  # deposit|withdraw|open|close|liquidation
    is_long: Mapped[bool | None] = mapped_column(Boolean)
    amount: Mapped[object | None] = mapped_column(UINT)  # USDC 6dp (deposit/withdraw)
    margin: Mapped[object | None] = mapped_column(UINT)  # USDC 6dp
    notional_wad: Mapped[object | None] = mapped_column(UINT)
    new_base_size: Mapped[object | None] = mapped_column(UINT)  # int256, may be negative
    pnl_wad: Mapped[object | None] = mapped_column(UINT)  # int256, may be negative
    price_wad: Mapped[object | None] = mapped_column(UINT)
    liquidator: Mapped[str | None] = mapped_column(String(42))
    block_number: Mapped[int] = mapped_column(BigInteger, nullable=False)
    tx_hash: Mapped[str] = mapped_column(String(66), nullable=False)
    log_index: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)


class Challenge(Base):
    __tablename__ = "challenges"

    market: Mapped[str] = mapped_column(String(42), primary_key=True)
    challenge_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    challenger: Mapped[str] = mapped_column(String(42), nullable=False)
    claim_wad: Mapped[object] = mapped_column(UINT, nullable=False)
    price_at_file_wad: Mapped[object] = mapped_column(UINT, nullable=False)
    bond: Mapped[object] = mapped_column(UINT, nullable=False)
    dispute_cutoff: Mapped[int] = mapped_column(BigInteger, nullable=False)  # unix ts
    is_genesis: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    status: Mapped[str] = mapped_column(String(12), nullable=False, default="open")  # open|disputed|resolved
    disputer: Mapped[str | None] = mapped_column(String(42))
    vote_id: Mapped[int | None] = mapped_column(BigInteger)
    was_disputed: Mapped[bool | None] = mapped_column(Boolean)
    challenger_won: Mapped[bool | None] = mapped_column(Boolean)
    resolved_price_wad: Mapped[object | None] = mapped_column(UINT)
    payout: Mapped[object | None] = mapped_column(UINT)
    filed_block: Mapped[int] = mapped_column(BigInteger, nullable=False)
    filed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class VoteRound(Base):
    __tablename__ = "vote_rounds"

    round_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    market: Mapped[str] = mapped_column(String(42), nullable=False, index=True)
    challenge_id: Mapped[int] = mapped_column(BigInteger, nullable=False)
    claim_wad: Mapped[object] = mapped_column(UINT, nullable=False)
    filed_at: Mapped[int] = mapped_column(BigInteger, nullable=False)  # unix ts
    commit_deadline: Mapped[int] = mapped_column(BigInteger, nullable=False)  # unix ts
    reveal_deadline: Mapped[int] = mapped_column(BigInteger, nullable=False)  # unix ts
    finalized: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    median_wad: Mapped[object | None] = mapped_column(UINT)
    reveal_count: Mapped[int | None] = mapped_column(Integer)
    effective_at: Mapped[int | None] = mapped_column(BigInteger)  # unix ts
    created_block: Mapped[int] = mapped_column(BigInteger, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)


class VoteAction(Base):
    __tablename__ = "vote_actions"
    __table_args__ = (UniqueConstraint("tx_hash", "log_index", name="uq_vote_actions_tx_log"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    round_id: Mapped[int] = mapped_column(BigInteger, nullable=False, index=True)
    validator: Mapped[str] = mapped_column(String(42), nullable=False)
    action: Mapped[str] = mapped_column(String(8), nullable=False)  # commit|reveal
    price_wad: Mapped[object | None] = mapped_column(UINT)
    stake: Mapped[object | None] = mapped_column(UINT)
    block_number: Mapped[int] = mapped_column(BigInteger, nullable=False)
    tx_hash: Mapped[str] = mapped_column(String(66), nullable=False)
    log_index: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
