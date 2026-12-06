#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

# shellcheck source=../scripts/storage-recovery.sh
source "$ROOT/scripts/storage-recovery.sh"

CI_STORAGE_ROOT=/mock-ci
CI_STORAGE_MIN_FREE_GIB=16
MOCK_FREE_BYTES=$((20 * 1024 * 1024 * 1024))
MOCK_USAGE=75

df() {
  printf 'Filesystem 1B-blocks Used Available Capacity Mounted on\n'
  printf '/dev/loop7 85899345920 0 %s %s%% /mock-ci\n' "$MOCK_FREE_BYTES" "$MOCK_USAGE"
}

reserve="$(storage_reserve_bytes)"
[[ "$reserve" -eq $((16 * 1024 * 1024 * 1024)) ]] ||
  fail "global reserve did not resolve to 16 GiB"

storage_reserve_breached && fail "healthy headroom was classified as pressure"
storage_reserve_satisfied || fail "healthy headroom could not be proven"
pass "global reserve accepts sufficient free space"

MOCK_FREE_BYTES=$((15 * 1024 * 1024 * 1024))
storage_reserve_breached || fail "reserve breach was not detected"
storage_reserve_satisfied && fail "low headroom was incorrectly proven sufficient"
pass "global reserve detects low headroom before ENOSPC"

PACKAGE_CACHE_MAX_GIB_PER_RUNNER=100
TOOLCACHE_MAX_GIB_PER_RUNNER=100
DIND_MAX_GIB_PER_RUNNER=100
WORKSPACE_MAX_GIB_PER_RUNNER=100
storage_reserve_breached ||
  fail "per-runner soft budgets incorrectly overrode global headroom"
pass "global headroom is independent of aggregate per-runner soft budgets"

# shellcheck source=../hooks/cache-pressure.sh
source "$ROOT/hooks/cache-pressure.sh"
DOCKER_HOST=tcp://docker:2376
DOCKER_LOG="$(mktemp)"
trap 'rm -f "$DOCKER_LOG"' EXIT

docker() {
  printf '%s\n' "$*" >> "$DOCKER_LOG"
}

MOCK_USAGE=80
MOCK_FREE_BYTES=$((15 * 1024 * 1024 * 1024))
reclaim_dind_cache_if_needed "test-reserve"
grep -q '^image prune -af$' "$DOCKER_LOG" ||
  fail "reserve breach did not reclaim recent unreferenced DinD images"
grep -q '^builder prune -af --keep-storage 1GB$' "$DOCKER_LOG" ||
  fail "reserve breach did not reclaim BuildKit cache"
pass "DinD images/build cache alone participate in global headroom recovery"

: > "$DOCKER_LOG"
MOCK_USAGE=70
MOCK_FREE_BYTES=$((20 * 1024 * 1024 * 1024))
reclaim_dind_cache_if_needed "test-healthy"
[[ ! -s "$DOCKER_LOG" ]] ||
  fail "healthy headroom pruned warm Docker state"
pass "warm DinD state is preserved when global headroom is healthy"

MOCK_USAGE=70
MOCK_FREE_BYTES=$((20 * 1024 * 1024 * 1024))
DOCKER_HOST=tcp://docker:2376
for service in runner-01 runner-02 runner-03; do
  ensure_heavy_job_headroom ||
    fail "$service was blocked despite proven global reserve"
done
pass "all three heavy runners can pass admission while global reserve is intact"

MOCK_FREE_BYTES=$((15 * 1024 * 1024 * 1024))
if ensure_heavy_job_headroom; then
  fail "heavy admission allowed a new workload below the global reserve"
fi
pass "new heavy workload is blocked below the global reserve"

unset DOCKER_HOST
MOCK_FREE_BYTES=$((1 * 1024 * 1024 * 1024))
ensure_heavy_job_headroom ||
  fail "Gate runner was incorrectly subjected to heavy DinD headroom admission"
pass "Gate runner remains outside heavy-job storage admission"

grep -q '^CI_STORAGE_MIN_FREE_GIB=16
  fail "CI_STORAGE_MIN_FREE_GIB default missing"
grep -q 'CI_STORAGE_MIN_FREE_GIB' "$ROOT/compose.yml" ||
  fail "global reserve is not exposed to runner hooks"
grep -q 'ensure_heavy_job_headroom' "$ROOT/hooks/pre-job.sh" ||
  fail "heavy pre-job hook does not enforce admission headroom"
pass "global headroom is wired into heavy-job admission"

printf '\nstorage headroom tests passed\n'
 "$ROOT/.env.example" ||
  fail "CI_STORAGE_MIN_FREE_GIB default missing"
grep -q 'CI_STORAGE_MIN_FREE_GIB' "$ROOT/compose.yml" ||
  fail "global reserve is not exposed to runner hooks"
grep -q 'ensure_heavy_job_headroom' "$ROOT/hooks/pre-job.sh" ||
  fail "heavy pre-job hook does not enforce admission headroom"
pass "global headroom is wired into heavy-job admission"

printf '\nstorage headroom tests passed\n'
