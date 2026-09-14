"""Environment configuration and deployment-manifest loading."""

from __future__ import annotations

import json
import logging
import os
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path

log = logging.getLogger("aequus.config")

BACKEND_DIR = Path(__file__).resolve().parent.parent

# The placeholder secret shipped in .env.example. A deployment must override
# it — sessions signed with a public secret are forgeable (audit MEDIUM-6).
DEFAULT_SESSION_SECRET = "dev-secret-change-me"

try:  # optional .env support for local dev
    from dotenv import load_dotenv

    load_dotenv(BACKEND_DIR / ".env")
except ImportError:  # pragma: no cover
    pass


def _int_or_none(value: str | None) -> int | None:
    value = (value or "").strip()
    return int(value) if value else None


@dataclass(frozen=True)
class Settings:
    database_url: str
    redis_url: str
    rpc_url: str
    deployments_file: Path
    session_secret: str
    siwe_domain: str
    frontend_origin: str
    poll_interval: float
    start_block: int | None
    chain_id: int
    nonce_ttl_seconds: int
    session_ttl_seconds: int
    price_refresh_interval: float
    max_block_range: int
    confirmations: int
    allow_insecure_auth: bool

    @property
    def abis_dir(self) -> Path:
        return self.deployments_file.parent / "abis"

    @property
    def auth_secure(self) -> bool:
        """False when the session secret is unset/placeholder/too short, so the
        app can fail auth closed instead of issuing forgeable tokens."""
        if self.allow_insecure_auth:
            return True
        return self.session_secret != DEFAULT_SESSION_SECRET and len(self.session_secret) >= 32


@lru_cache
def get_settings() -> Settings:
    deployments_file = os.environ.get(
        "DEPLOYMENTS_FILE",
        str(BACKEND_DIR.parent / "deployments" / "base-sepolia.json"),
    )
    return Settings(
        database_url=os.environ.get(
            "DATABASE_URL", "postgresql+asyncpg://aequus:aequus@localhost:5432/aequus"
        ),
        redis_url=os.environ.get("REDIS_URL", "redis://localhost:6379/0"),
        rpc_url=os.environ.get("RPC_URL", "https://sepolia.base.org"),
        deployments_file=Path(deployments_file).resolve(),
        session_secret=os.environ.get("SESSION_SECRET", "dev-secret-change-me"),
        siwe_domain=os.environ.get("SIWE_DOMAIN", "localhost:3000"),
        frontend_origin=os.environ.get("FRONTEND_ORIGIN", "http://localhost:3000"),
        poll_interval=float(os.environ.get("POLL_INTERVAL", "5")),
        start_block=_int_or_none(os.environ.get("START_BLOCK")),
        chain_id=int(os.environ.get("CHAIN_ID", "84532")),
        nonce_ttl_seconds=int(os.environ.get("NONCE_TTL_SECONDS", "300")),
        session_ttl_seconds=int(os.environ.get("SESSION_TTL_SECONDS", "86400")),
        price_refresh_interval=float(os.environ.get("PRICE_REFRESH_INTERVAL", "30")),
        max_block_range=int(os.environ.get("MAX_BLOCK_RANGE", "1000")),
        # index only up to (head - confirmations) so a shallow Base Sepolia
        # reorg can't leave orphaned rows in Postgres (audit MEDIUM-5).
        confirmations=int(os.environ.get("CONFIRMATIONS", "5")),
        allow_insecure_auth=os.environ.get("ALLOW_INSECURE_AUTH", "").lower() in ("1", "true", "yes"),
    )


@dataclass(frozen=True)
class Manifest:
    """Parsed deployment manifest. `deployed` is False whenever the file is
    missing, unparsable, flagged undeployed, or missing a factory address —
    the backend then idles instead of erroring."""

    deployed: bool = False
    contracts: dict[str, str] = field(default_factory=dict)
    chain_id: int | None = None


def load_manifest(path: Path | str) -> Manifest:
    try:
        raw = json.loads(Path(path).read_text())
    except (OSError, json.JSONDecodeError, ValueError) as exc:
        log.debug("could not read deployment manifest %s: %s", path, exc)
        return Manifest()
    contracts = {
        name: addr
        for name, addr in (raw.get("contracts") or {}).items()
        if isinstance(addr, str) and addr.startswith("0x") and len(addr) == 42
    }
    deployed = bool(raw.get("deployed")) and bool(contracts.get("MarketFactory"))
    return Manifest(deployed=deployed, contracts=contracts, chain_id=raw.get("chainId"))


def load_abi(abis_dir: Path, name: str) -> list:
    return json.loads((Path(abis_dir) / f"{name}.json").read_text())
