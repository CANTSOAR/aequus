"""Nonce issuance + full SIWE verify flow against fakeredis (no chain needed)."""

from datetime import datetime, timezone

from eth_account import Account
from eth_account.messages import encode_defunct
from siwe import SiweMessage

from app.auth import NONCE_PREFIX


def _build_message(address: str, nonce: str, chain_id: int = 84532, domain: str = "localhost:3000") -> str:
    message = SiweMessage(
        domain=domain,
        address=address,
        statement="Sign in to Aequus",
        uri=f"http://{domain}",
        version="1",
        chain_id=chain_id,
        nonce=nonce,
        issued_at=datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    )
    return message.prepare_message()


def _sign(account, message: str) -> str:
    signed = account.sign_message(encode_defunct(text=message))
    return "0x" + signed.signature.hex().removeprefix("0x")


async def test_nonce_issued_and_stored_with_ttl(client, fake_redis):
    response = await client.get("/auth/nonce")
    assert response.status_code == 200
    nonce = response.json()["nonce"]
    assert nonce
    assert await fake_redis.get(NONCE_PREFIX + nonce) is not None
    ttl = await fake_redis.ttl(NONCE_PREFIX + nonce)
    assert 0 < ttl <= 300


async def test_verify_happy_path_and_replay_protection(client, fake_redis):
    account = Account.create()
    nonce = (await client.get("/auth/nonce")).json()["nonce"]
    message = _build_message(account.address, nonce)
    signature = _sign(account, message)

    response = await client.post("/auth/verify", json={"message": message, "signature": signature})
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["address"] == account.address
    assert body["token"]
    # session cookie was set
    assert "aequus_session" in response.cookies

    # the JWT works against /auth/me
    me = await client.get("/auth/me", headers={"Authorization": f"Bearer {body['token']}"})
    assert me.status_code == 200
    assert me.json() == {"address": account.address}

    # nonce was consumed — replaying the same signed message must fail
    assert await fake_redis.get(NONCE_PREFIX + nonce) is None
    replay = await client.post("/auth/verify", json={"message": message, "signature": signature})
    assert replay.status_code == 401


async def test_verify_rejects_unknown_nonce(client):
    account = Account.create()
    message = _build_message(account.address, "deadbeefdeadbeef")
    signature = _sign(account, message)
    response = await client.post("/auth/verify", json={"message": message, "signature": signature})
    assert response.status_code == 401


async def test_verify_rejects_wrong_chain_id(client):
    account = Account.create()
    nonce = (await client.get("/auth/nonce")).json()["nonce"]
    message = _build_message(account.address, nonce, chain_id=1)
    signature = _sign(account, message)
    response = await client.post("/auth/verify", json={"message": message, "signature": signature})
    assert response.status_code == 401


async def test_verify_rejects_bad_signature(client):
    account = Account.create()
    other = Account.create()
    nonce = (await client.get("/auth/nonce")).json()["nonce"]
    message = _build_message(account.address, nonce)
    signature = _sign(other, message)  # signed by the wrong key
    response = await client.post("/auth/verify", json={"message": message, "signature": signature})
    assert response.status_code == 401
