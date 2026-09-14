import os

# Must be set before app.config.get_settings() is first called.
os.environ.setdefault("SESSION_SECRET", "test-secret-0123456789abcdef0123456789abcdef")
os.environ.setdefault("SIWE_DOMAIN", "localhost:3000")
os.environ.setdefault("SESSION_TTL_SECONDS", "3600")

import fakeredis.aioredis  # noqa: E402
import pytest  # noqa: E402
from httpx import ASGITransport, AsyncClient  # noqa: E402

from app.auth import get_redis  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture
def fake_redis():
    return fakeredis.aioredis.FakeRedis(decode_responses=True)


@pytest.fixture
async def client(fake_redis):
    # ASGITransport does not run the lifespan, so no Postgres/Redis/chain is
    # needed; the redis dependency is overridden with fakeredis.
    app.dependency_overrides[get_redis] = lambda: fake_redis
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as c:
        yield c
    app.dependency_overrides.clear()
