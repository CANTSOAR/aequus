"""Event decoding of hand-built logs using the real exported ABIs."""

from eth_abi import encode as abi_encode
from eth_utils import keccak, to_checksum_address
from hexbytes import HexBytes

from app.config import get_settings
from app.indexer import EventRegistry

MARKET = to_checksum_address("0x" + "11" * 20)
CREATOR = to_checksum_address("0x" + "22" * 20)
DISPUTE_POOL = to_checksum_address("0x" + "33" * 20)
TRADER = to_checksum_address("0x" + "44" * 20)
WAD = 10**18


def _topic_address(address: str) -> HexBytes:
    return HexBytes(b"\x00" * 12 + bytes.fromhex(address[2:]))


def _make_log(address: str, topics: list[HexBytes], data: bytes) -> dict:
    return {
        "address": address,
        "topics": topics,
        "data": HexBytes(data),
        "blockNumber": 1234,
        "blockHash": HexBytes(b"\x0b" * 32),
        "transactionHash": HexBytes(b"\x01" * 32),
        "transactionIndex": 0,
        "logIndex": 7,
        "removed": False,
    }


def _registry() -> EventRegistry:
    return EventRegistry(get_settings().abis_dir)


def test_decode_market_created():
    registry = _registry()
    topic0 = keccak(text="MarketCreated(address,address,address,string,uint256,uint256)")
    data = abi_encode(
        ["address", "string", "uint256", "uint256"],
        [DISPUTE_POOL, "AAPL", 175 * WAD, 100 * 10**6],
    )
    log = _make_log(
        "0x" + "aa" * 20,
        [HexBytes(topic0), _topic_address(MARKET), _topic_address(CREATOR)],
        data,
    )
    ev = registry.decode(log)
    assert ev is not None
    assert ev.source == "factory"
    assert ev.name == "MarketCreated"
    assert ev.args["market"].lower() == MARKET.lower()
    assert ev.args["creator"].lower() == CREATOR.lower()
    assert ev.args["disputePool"].lower() == DISPUTE_POOL.lower()
    assert ev.args["assetName"] == "AAPL"
    assert ev.args["initialPriceWad"] == 175 * WAD
    assert ev.args["gatePaid"] == 100 * 10**6
    assert ev.block_number == 1234
    assert ev.log_index == 7


def test_decode_position_opened_with_negative_base_size():
    registry = _registry()
    topic0 = keccak(text="PositionOpened(address,bool,uint256,uint256,int256,uint256)")
    data = abi_encode(
        ["bool", "uint256", "uint256", "int256", "uint256"],
        [False, 50 * 10**6, 500 * WAD, -3 * WAD, 175 * WAD],
    )
    log = _make_log(MARKET, [HexBytes(topic0), _topic_address(TRADER)], data)
    ev = registry.decode(log)
    assert ev is not None
    assert ev.source == "market"
    assert ev.name == "PositionOpened"
    assert ev.address == MARKET.lower()
    assert ev.args["trader"].lower() == TRADER.lower()
    assert ev.args["isLong"] is False
    assert ev.args["margin"] == 50 * 10**6
    assert ev.args["notionalWad"] == 500 * WAD
    assert ev.args["newBaseSize"] == -3 * WAD  # int256 decodes signed
    assert ev.args["price"] == 175 * WAD


def test_decode_round_started():
    registry = _registry()
    topic0 = keccak(
        text="RoundStarted(uint256,address,uint256,uint256,uint64,uint64,uint64)"
    )
    data = abi_encode(
        ["uint256", "uint64", "uint64", "uint64"],
        [170 * WAD, 1_752_500_000, 1_752_500_600, 1_752_501_200],
    )
    round_id_topic = HexBytes((5).to_bytes(32, "big"))
    challenge_id_topic = HexBytes((2).to_bytes(32, "big"))
    log = _make_log(
        "0x" + "bb" * 20,
        [HexBytes(topic0), round_id_topic, _topic_address(MARKET), challenge_id_topic],
        data,
    )
    ev = registry.decode(log)
    assert ev is not None
    assert ev.source == "voting"
    assert ev.name == "RoundStarted"
    assert ev.args["roundId"] == 5
    assert ev.args["market"].lower() == MARKET.lower()
    assert ev.args["challengeId"] == 2
    assert ev.args["claimWad"] == 170 * WAD
    assert ev.args["commitDeadline"] == 1_752_500_600
    assert ev.args["revealDeadline"] == 1_752_501_200


def test_unknown_topic_returns_none():
    registry = _registry()
    log = _make_log("0x" + "cc" * 20, [HexBytes(keccak(text="Unknown(uint256)"))], b"")
    assert registry.decode(log) is None


def test_topic_collision_is_skipped_not_raised():
    # A foreign contract can emit a log whose topic0 collides with one of ours
    # but with a different number of indexed params. Decoding must return None,
    # not raise (which previously halted the whole indexer).
    registry = _registry()
    # Deposited(address indexed trader, uint256 amount) — 1 indexed → 2 topics.
    topic0 = HexBytes(keccak(text="Deposited(address,uint256)"))
    # forge a log with an EXTRA indexed topic (3 total)
    bad_log = _make_log(
        MARKET,
        [topic0, _topic_address(TRADER), _topic_address(CREATOR)],
        abi_encode(["uint256"], [123]),
    )
    assert registry.decode(bad_log) is None  # skipped, no exception
