#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
LEASE="$ROOT/hooks/job-capacity-lease.sh"
PROFILE="$ROOT/scripts/profile-trusted-build-capacity.sh"

fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

[[ -f "$LEASE" ]] || fail "missing hooks/job-capacity-lease.sh"
[[ -f "$PROFILE" ]] || fail "missing scripts/profile-trusted-build-capacity.sh"

# shellcheck source=../hooks/job-capacity-lease.sh
source "$LEASE"

declare -F capacity_lease_mode >/dev/null || fail "capacity_lease_mode helper missing"
declare -F start_job_capacity_lease >/dev/null || fail "start_job_capacity_lease helper missing"
declare -F stop_job_capacity_lease >/dev/null || fail "stop_job_capacity_lease helper missing"

CANONICAL_TRUSTED_REF='coferlandia/flow/.github/workflows/trusted-sim-image-build.yml@refs/heads/main'
TRUSTED_BUILD_WORKFLOW_REF="$CANONICAL_TRUSTED_REF"
GITHUB_WORKFLOW_REF='coferlandia/flow/.github/workflows/ordinary.yml@refs/heads/main'
[[ "$(capacity_lease_mode)" == shared ]] || fail "ordinary heavy workflow must use shared lease"
GITHUB_WORKFLOW_REF="$TRUSTED_BUILD_WORKFLOW_REF"
[[ "$(capacity_lease_mode)" == exclusive ]] || fail "trusted exact workflow must use exclusive lease"
GITHUB_WORKFLOW_REF='coferlandia/other/.github/workflows/trusted-sim-image-build.yml@refs/heads/main'
[[ "$(capacity_lease_mode)" == shared ]] || fail "same workflow name in another repo must not obtain exclusive lease"
GITHUB_WORKFLOW_REF='coferlandia/flow/.github/workflows/trusted-sim-image-build.yml@refs/pull/333/merge'
[[ "$(capacity_lease_mode)" == shared ]] || fail "unmerged workflow ref must not obtain exclusive lease"
TRUSTED_BUILD_WORKFLOW_REF="$GITHUB_WORKFLOW_REF"
[[ "$(capacity_lease_mode)" == shared ]] ||
  fail "job-controlled trusted-ref override must not grant exclusive lease"
TRUSTED_BUILD_WORKFLOW_REF="$CANONICAL_TRUSTED_REF"
pass "workflow identity selects exclusive lease exactly and cannot self-authorize"

TMP="$(mktemp -d)"
trap 'stop_job_capacity_lease >/dev/null 2>&1 || true; rm -rf "$TMP"' EXIT
RUNNER_CAPACITY_LOCK_FILE="$TMP/heavy-jobs.lock"
RUNNER_CAPACITY_STATE_FILE="$TMP/state"
RUNNER_CAPACITY_LEASE_WAIT_SECONDS=2

set +e
start_job_capacity_lease
rc=$?
set -e
[[ "$rc" -eq 73 ]] || fail "missing host-owned capacity lock returned $rc instead of 73"
: > "$RUNNER_CAPACITY_LOCK_FILE"
pass "capacity lease refuses to manufacture its coordination lock"
TRUSTED_BUILD_WORKFLOW_REF='coferlandia/flow/.github/workflows/trusted-sim-image-build.yml@refs/heads/main'

GITHUB_WORKFLOW_REF='coferlandia/flow/.github/workflows/ordinary.yml@refs/heads/main'
start_job_capacity_lease || fail "shared capacity lease did not start"
[[ -s "$RUNNER_CAPACITY_STATE_FILE" ]] || fail "capacity lease did not persist state"
stop_job_capacity_lease || fail "shared capacity lease did not stop"
[[ ! -e "$RUNNER_CAPACITY_STATE_FILE" ]] || fail "capacity lease state remained after stop"
pass "capacity lease lifecycle persists across hook boundaries"

shared_state="$TMP/shared-state"
exclusive_state="$TMP/exclusive-state"
RUNNER_CAPACITY_LEASE_WAIT_SECONDS=0
GITHUB_WORKFLOW_REF='coferlandia/flow/.github/workflows/ordinary.yml@refs/heads/main'
RUNNER_CAPACITY_STATE_FILE="$shared_state"
start_job_capacity_lease || fail "shared lease holder did not start"

GITHUB_WORKFLOW_REF="$TRUSTED_BUILD_WORKFLOW_REF"
RUNNER_CAPACITY_STATE_FILE="$exclusive_state"
set +e
start_job_capacity_lease
rc=$?
set -e
[[ "$rc" -eq 75 ]] || fail "exclusive lease under active shared job returned $rc instead of 75"

RUNNER_CAPACITY_STATE_FILE="$shared_state"
stop_job_capacity_lease || fail "shared lease holder did not stop"
GITHUB_WORKFLOW_REF="$TRUSTED_BUILD_WORKFLOW_REF"
RUNNER_CAPACITY_STATE_FILE="$exclusive_state"
RUNNER_CAPACITY_LEASE_WAIT_SECONDS=2
start_job_capacity_lease || fail "exclusive trusted lease did not start after shared jobs drained"
stop_job_capacity_lease || fail "exclusive trusted lease did not stop"
pass "trusted build waits for ordinary heavy jobs and then obtains exclusive capacity"

grep -Fq 'start_job_capacity_lease' "$ROOT/hooks/pre-job.sh" ||
  fail "pre-job does not start whole-job capacity lease"
grep -Fq 'stop_job_capacity_lease' "$ROOT/hooks/post-job.sh" ||
  fail "post-job does not release whole-job capacity lease"
for service in runner-01 runner-02 runner-03; do
  block="$(awk -v svc="$service" '
    $0 == "  " svc ":" {flag=1; next}
    /^  [a-zA-Z0-9_-]+:/ {if (flag) exit}
    flag
  ' "$ROOT/compose.yml")"
  grep -Fq '/coordination:/ci-coordination:ro' <<<"$block" ||
    fail "$service does not mount shared capacity coordination read-only"
  if grep -Fq 'TRUSTED_BUILD_WORKFLOW_REF:' <<<"$block"; then
    fail "$service must not receive trusted workflow authority through environment"
  fi
  grep -Fq 'RUNNER_CAPACITY_LEASE_WAIT_SECONDS:' <<<"$block" ||
    fail "$service does not receive capacity lease timeout"
done
if awk '/^  runner-04:/{flag=1;next}/^  [a-zA-Z0-9_-]+:/{if(flag) exit}flag' "$ROOT/compose.yml" | grep -q '/ci-coordination'; then
  fail "Gate runner must not join heavy-job capacity lease"
fi
pass "Compose exposes capacity coordination only to every heavy runner"

if grep -Fq 'if ! start_job_capacity_lease' "$ROOT/hooks/pre-job.sh"; then
  fail "pre-job must preserve the original capacity lease failure code"
fi
pass "pre-job preserves capacity lease failure status"

if grep -Fq 'TRUSTED_BUILD_WORKFLOW_REF=' "$ROOT/.env.example"; then
  fail "trusted workflow authority must not be configurable through job environment"
fi
grep -Fq "CANONICAL_TRUSTED_BUILD_WORKFLOW_REF=" "$LEASE" ||
  fail "trusted workflow authority is not product-owned"
grep -Fq '[[ -r "$lock_file" ]] || return 73' "$LEASE" ||
  fail "capacity lease must require a pre-created readable host lock"
grep -Fq 'RUNNER_CAPACITY_LEASE_WAIT_SECONDS=' "$ROOT/.env.example" ||
  fail "capacity lease wait is not configurable"
grep -Fq 'profile-trusted-build-capacity.sh' "$ROOT/docs/MAINTENANCE.md" ||
  fail "maintenance docs omit trusted build capacity profile"
grep -Fq 'trusted build' "$ROOT/docs/ARCHITECTURE.md" ||
  fail "architecture docs omit trusted build scheduling contract"
pass "trusted build profile is documented"

grep -Fq 'runner_activity' "$PROFILE" ||
  fail "capacity profile does not use canonical fail-closed runner activity"
grep -Fq 'memory.peak' "$PROFILE" ||
  fail "capacity profile omits cgroup memory peak"
grep -Fq 'memory.events' "$PROFILE" ||
  fail "capacity profile omits cgroup memory events"
grep -Fq 'cpu.stat' "$PROFILE" ||
  fail "capacity profile omits CPU throttling evidence"
grep -Fq 'docker system df' "$PROFILE" ||
  fail "capacity profile omits DinD storage evidence"
grep -Fq 'docker buildx du' "$PROFILE" ||
  fail "capacity profile omits BuildKit cache evidence"
if grep -Eq 'docker[[:space:]]+(pull|system[[:space:]]+prune|builder[[:space:]]+prune)|compose[[:space:]]+(up|down|restart|stop|rm)' "$PROFILE"; then
  fail "capacity profile contains a mutating Docker/Compose operation"
fi
pass "capacity profiler is evidence-only"

printf '\ntrusted build profile tests passed\n'
