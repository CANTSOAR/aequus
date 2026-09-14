#!/usr/bin/env bash
# Drives one full end-to-end flow (deploy -> genesis -> trade -> challenge ->
# dispute -> commit-reveal vote -> resolution -> withdraw) through a deployed
# stack. Requires FAST_WINDOWS=true deployment (15m/10m/10m/5m windows).
#
# Usage:
#   ./script/smoke.sh anvil     # local rehearsal, time-warped, ~seconds
#   ./script/smoke.sh sepolia   # real Base Sepolia run, sleeps ~45 min total
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

MODE="${1:-anvil}"
if [ "$MODE" = "anvil" ]; then
  RPC="${ANVIL_RPC:-http://127.0.0.1:8545}"
else
  RPC="$BASE_SEPOLIA_RPC_URL"
fi

pass_time() { # seconds
  if [ "$MODE" = "anvil" ]; then
    cast rpc evm_increaseTime "$1" --rpc-url "$RPC" > /dev/null
    cast rpc evm_mine --rpc-url "$RPC" > /dev/null
  else
    echo "sleeping $1s for on-chain window..."
    sleep "$1"
  fi
}

run_stage() { # contract name
  FACTORY="$FACTORY" MARKET="${MARKET:-}" forge script script/SmokeFlow.s.sol:"$1" \
    --rpc-url "$RPC" --broadcast -vv 2>&1 | grep -E "MARKET:|voteId:|median|markPrice|withdrew|COMPLETE|live|revealed|Error|error" || true
}

echo "== deploy =="
DEPLOY_OUT=$(FAST_WINDOWS=true forge script script/Deploy.s.sol:Deploy --rpc-url "$RPC" --broadcast -vv 2>&1)
echo "$DEPLOY_OUT" | grep -E "MockUSDC|ValidatorToken|ValidatorRegistry|ValidatorVoting|MarketFactory|deployer"
export FACTORY=$(echo "$DEPLOY_OUT" | grep "MarketFactory:" | awk '{print $NF}')

echo "== stage 1: create market (genesis) =="
STAGE1_OUT=$(FACTORY="$FACTORY" forge script script/SmokeFlow.s.sol:SmokeStage1 --rpc-url "$RPC" --broadcast -vv 2>&1)
echo "$STAGE1_OUT" | grep -E "MARKET:|genesis"
export MARKET=$(echo "$STAGE1_OUT" | grep "MARKET:" | awk '{print $NF}')

echo "== waiting out genesis dispute window (15m) =="
pass_time 910

echo "== stage 2: go live, trade, challenge, dispute, commit =="
run_stage SmokeStage2

echo "== waiting out commit window (10m) =="
pass_time 610

echo "== stage 3: reveal + finalize =="
run_stage SmokeStage3

echo "== waiting out snap buffer (5m) =="
pass_time 310

echo "== stage 4: resolve, close, withdraw =="
run_stage SmokeStage4

echo "== smoke flow complete =="
echo "FACTORY=$FACTORY"
echo "MARKET=$MARKET"
