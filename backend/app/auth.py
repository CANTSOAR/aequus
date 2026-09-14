"""Sign-In With Ethereum (SIWE) auth.

Flow:
  GET  /auth/nonce  -> random nonce, stored in Redis with a 5-minute TTL.
  POST /auth/verify -> verifies the signed SIWE message (domain, chain id,
                       nonce consumed atomically from Redis) and issues an
                       HS256 session JWT, both as an httpOnly cookie and in
                       the JSON body.
  GET  /auth/me     -> address from the JWT (cookie or Bearer), else 401.
"""

from __future__ import annotations

import logging
import time

import jwt
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel
from redis.exceptions import RedisError
from siwe import SiweMessage, VerificationError, generate_nonce

from .config import Settings, get_settings

log = logging.getLogger("aequus.auth")

router = APIRouter(prefix="/auth", tags=["auth"])

NONCE_PREFIX = "siwe:nonce:"
SESSION_COOKIE = "aequus_session"
JWT_ALGORITHM = "HS256"


# --------------------------------------------------------------------------
# JWT helpers
# --------------------------------------------------------------------------

def create_session_token(address: str, settings: Settings | None = None) -> str:
    settings = settings or get_settings()
    now = int(time.time())
    payload = {"sub": address, "iat": now, "exp": now + settings.session_ttl_seconds}
    return jwt.encode(payload, settings.session_secret, algorithm=JWT_ALGORITHM)


def decode_session_token(token: str, settings: Settings | None = None) -> str | None:
    settings = settings or get_settings()
    try:
        payload = jwt.decode(token, settings.session_secret, algorithms=[JWT_ALGORITHM])
    except jwt.InvalidTokenError:
        return None
    return payload.get("sub")


# --------------------------------------------------------------------------
# Dependencies
# --------------------------------------------------------------------------

async def get_redis(request: Request):
    client = getattr(request.app.state, "redis", None)
    if client is None:
        raise HTTPException(status_code=503, detail="redis unavailable")
    return client


def _require_secure_auth() -> None:
    """Fail closed if the session secret is the public placeholder — never
    issue forgeable tokens (audit MEDIUM-6). Set a strong SESSION_SECRET (or
    ALLOW_INSECURE_AUTH=true for throwaway local dev) to enable auth."""
    if not get_settings().auth_secure:
        raise HTTPException(
            status_code=503,
            detail="auth disabled: set a strong SESSION_SECRET (>=32 chars, not the default)",
        )


async def get_current_address(request: Request) -> str:
    token: str | None = None
    header = request.headers.get("Authorization")
    if header and header.lower().startswith("bearer "):
        token = header[7:].strip()
    if not token:
        token = request.cookies.get(SESSION_COOKIE)
    if not token:
        raise HTTPException(status_code=401, detail="not authenticated")
    address = decode_session_token(token)
    if not address:
        raise HTTPException(status_code=401, detail="invalid or expired session")
    return address


def _parse_siwe_message(message: str) -> SiweMessage:
    if hasattr(SiweMessage, "from_message"):  # siwe >= 4
        return SiweMessage.from_message(message)
    return SiweMessage(message=message)  # pragma: no cover — older siwe


# --------------------------------------------------------------------------
# Routes
# --------------------------------------------------------------------------

class VerifyBody(BaseModel):
    message: str
    signature: str


@router.get("/nonce")
async def issue_nonce(redis=Depends(get_redis)):
    _require_secure_auth()
    settings = get_settings()
    nonce = generate_nonce()
    try:
        await redis.set(NONCE_PREFIX + nonce, "1", ex=settings.nonce_ttl_seconds)
    except (RedisError, OSError) as exc:
        log.warning("redis unavailable issuing nonce: %s", exc)
        raise HTTPException(status_code=503, detail="redis unavailable") from exc
    return {"nonce": nonce}


@router.post("/verify")
async def verify(body: VerifyBody, response: Response, redis=Depends(get_redis)):
    _require_secure_auth()
    settings = get_settings()

    try:
        message = _parse_siwe_message(body.message)
    except (ValueError, VerificationError) as exc:
        raise HTTPException(status_code=400, detail="malformed SIWE message") from exc

    # Consume the nonce atomically (single-use: deleted even if the rest of
    # verification fails, so a captured message can never be replayed).
    try:
        consumed = await redis.getdel(NONCE_PREFIX + message.nonce)
    except (RedisError, OSError) as exc:
        log.warning("redis unavailable verifying nonce: %s", exc)
        raise HTTPException(status_code=503, detail="redis unavailable") from exc
    if consumed is None:
        raise HTTPException(status_code=401, detail="unknown or expired nonce")

    if int(message.chain_id) != settings.chain_id:
        raise HTTPException(
            status_code=401, detail=f"wrong chain id (expected {settings.chain_id})"
        )

    try:
        message.verify(body.signature, domain=settings.siwe_domain)
    except VerificationError as exc:
        raise HTTPException(status_code=401, detail="SIWE verification failed") from exc

    token = create_session_token(message.address, settings)
    response.set_cookie(
        SESSION_COOKIE,
        token,
        max_age=settings.session_ttl_seconds,
        httponly=True,
        samesite="lax",
        path="/",
    )
    return {"token": token, "address": message.address}


@router.get("/me")
async def me(address: str = Depends(get_current_address)):
    return {"address": address}
