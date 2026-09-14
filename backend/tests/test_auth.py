"""JWT roundtrip + /auth/me behaviour (no external services needed)."""

import time

import jwt

import app.auth as auth_module
from app.auth import SESSION_COOKIE, create_session_token, decode_session_token
from app.config import DEFAULT_SESSION_SECRET, Settings, get_settings

ADDRESS = "0x9e454a6773301b1058c216510E89a9cd569131b7"


def _settings_with(secret: str, allow_insecure: bool = False) -> Settings:
    base = get_settings()
    return Settings(
        database_url=base.database_url,
        redis_url=base.redis_url,
        rpc_url=base.rpc_url,
        deployments_file=base.deployments_file,
        session_secret=secret,
        siwe_domain=base.siwe_domain,
        frontend_origin=base.frontend_origin,
        poll_interval=base.poll_interval,
        start_block=base.start_block,
        chain_id=base.chain_id,
        nonce_ttl_seconds=base.nonce_ttl_seconds,
        session_ttl_seconds=base.session_ttl_seconds,
        price_refresh_interval=base.price_refresh_interval,
        max_block_range=base.max_block_range,
        confirmations=base.confirmations,
        allow_insecure_auth=allow_insecure,
    )


def test_auth_secure_flag():
    # MEDIUM-6: the placeholder or a short secret is insecure; a strong one is ok
    assert _settings_with(DEFAULT_SESSION_SECRET).auth_secure is False
    assert _settings_with("short").auth_secure is False
    assert _settings_with("x" * 40).auth_secure is True
    # explicit opt-out for throwaway local dev
    assert _settings_with(DEFAULT_SESSION_SECRET, allow_insecure=True).auth_secure is True


async def test_auth_endpoints_fail_closed_with_default_secret(client, monkeypatch):
    # With an insecure secret, nonce/verify return 503 instead of issuing
    # forgeable sessions (audit MEDIUM-6).
    monkeypatch.setattr(auth_module, "get_settings", lambda: _settings_with(DEFAULT_SESSION_SECRET))
    assert (await client.get("/auth/nonce")).status_code == 503
    resp = await client.post("/auth/verify", json={"message": "x", "signature": "0x"})
    assert resp.status_code == 503


def test_jwt_roundtrip():
    settings = get_settings()
    token = create_session_token(ADDRESS, settings)
    assert decode_session_token(token, settings) == ADDRESS


def test_jwt_rejects_wrong_secret():
    settings = get_settings()
    forged = jwt.encode(
        {"sub": ADDRESS, "iat": int(time.time()), "exp": int(time.time()) + 3600},
        "some-other-secret",
        algorithm="HS256",
    )
    assert decode_session_token(forged, settings) is None


def test_jwt_rejects_expired():
    settings = get_settings()
    expired = jwt.encode(
        {"sub": ADDRESS, "iat": int(time.time()) - 7200, "exp": int(time.time()) - 3600},
        settings.session_secret,
        algorithm="HS256",
    )
    assert decode_session_token(expired, settings) is None


async def test_me_requires_auth(client):
    response = await client.get("/auth/me")
    assert response.status_code == 401


async def test_me_with_bearer_token(client):
    token = create_session_token(ADDRESS)
    response = await client.get("/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 200
    assert response.json() == {"address": ADDRESS}


async def test_me_with_cookie(client):
    token = create_session_token(ADDRESS)
    response = await client.get("/auth/me", cookies={SESSION_COOKIE: token})
    assert response.status_code == 200
    assert response.json() == {"address": ADDRESS}


async def test_me_with_garbage_token(client):
    response = await client.get("/auth/me", headers={"Authorization": "Bearer garbage"})
    assert response.status_code == 401
