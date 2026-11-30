#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT/scripts/compare-heavy-runners.sh"

fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

[[ -f "$TARGET" ]] || fail "missing comparator"

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    fail "Docker must be available in GitHub Actions"
  fi
  printf 'SKIP  real PostgreSQL probe: Docker unavailable\n'
  exit 0
fi

# shellcheck source=../scripts/compare-heavy-runners.sh
source "$TARGET"

docker pull "$POSTGRES_IMAGE" >/dev/null

PROJECT_DIR=/tmp/cofer-ci-integration-project
ENV_FILE=/tmp/cofer-ci-integration.env

compose_timeout() {
  local seconds="$1"
  shift

  [[ "${1:-}" == exec && "${2:-}" == -T ]] ||
    fail "unexpected compose shim invocation: $*"

  shift 3
  timeout "$seconds" "$@"
}

cleanup_leftovers() {
  docker ps -a --format '{{.Names}}' |
    grep -E '^coferlandia-parity-pg-01-' |
    xargs -r docker rm -f >/dev/null 2>&1 || true
}
trap cleanup_leftovers EXIT

assert_no_leftover() {
  if docker ps -a --format '{{.Names}}' | grep -Eq '^coferlandia-parity-pg-01-'; then
    docker ps -a --format '{{.Names}}' | grep -E '^coferlandia-parity-pg-01-' >&2 || true
    fail "disposable PostgreSQL probe container leaked"
  fi
}

run_real_probe() {
  local label="$1" ms

  ms="$(postgres_probe_ms runner-01)" ||
    fail "$label real PostgreSQL probe failed"

  [[ "$ms" =~ ^[0-9]+$ ]] ||
    fail "$label probe did not return numeric milliseconds: $ms"

  (( ms < POSTGRES_PROBE_TIMEOUT_SECONDS * 1000 )) ||
    fail "$label probe result exceeds workload timeout: ${ms}ms"

  assert_no_leftover
  printf '%s postgres_ms=%s\n' "$label" "$ms"
}

run_real_probe first
run_real_probe second

pass "real PostgreSQL comparator probe passes twice with cleanup"
