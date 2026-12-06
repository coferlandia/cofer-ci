#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

# shellcheck source=../scripts/storage-recovery.sh
source "$ROOT/scripts/storage-recovery.sh"
# shellcheck source=../scripts/cleanup-guards.sh
source "$ROOT/scripts/cleanup-guards.sh"

MOCK_LISTENER_STATE=running
MOCK_LISTENER_HEALTH=healthy
MOCK_RESTARTS=0
MOCK_WORKER=false
MOCK_DIND_RUNNING=false
MOCK_DIND_AVAILABLE=true
MOCK_REMOTE_STATE=unavailable

github_runner_emergency_state() {
  printf '%s\n' "$MOCK_REMOTE_STATE"
}

compose() {
  if [[ "${1:-}" == "ps" && "${2:-}" == "-q" ]]; then
    printf 'mock-cid\n'
    return 0
  fi
  if [[ "${1:-}" == "exec" && "${2:-}" == "-T" && "${4:-}" == "docker" && "${5:-}" == "ps" ]]; then
    [[ "$MOCK_DIND_AVAILABLE" == true ]] || return 125
    [[ "$MOCK_DIND_RUNNING" == true ]] && printf 'running-container\n'
    return 0
  fi
  return 2
}

docker() {
  case "${1:-}" in
    inspect)
      case "${3:-}" in
        '{{.State.Status}}') printf '%s\n' "$MOCK_LISTENER_STATE" ;;
        '{{.State.Running}}')
          [[ "$MOCK_LISTENER_STATE" == running ]] && printf 'true\n' || printf 'false\n'
          ;;
        '{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}') printf '%s\n' "$MOCK_LISTENER_HEALTH" ;;
        '{{.RestartCount}}') printf '%s\n' "$MOCK_RESTARTS" ;;
        *) return 2 ;;
      esac
      ;;
    top)
      printf 'COMMAND\n'
      if [[ "$MOCK_WORKER" == true ]]; then
        printf 'Runner.Worker\n'
      fi
      return 0
      ;;
    *)
      return 2
      ;;
  esac
}

storage_emergency_recovery_eligible runner-01 100 &&
  fail "healthy listener was eligible for emergency exception"
[[ "$(runner_emergency_job_state runner-01)" == safe ]] ||
  fail "healthy idle fixture should prove no active job"
pass "healthy idle state stays on normal cleanup path"

MOCK_WORKER=true
[[ "$(runner_emergency_job_state runner-01)" == busy ]] ||
  fail "Runner.Worker was not treated as busy"
pass "busy runner blocks emergency-destructive cleanup"

MOCK_WORKER=false
MOCK_LISTENER_STATE=restarting
MOCK_LISTENER_HEALTH=unhealthy
MOCK_RESTARTS=20
[[ "$(runner_activity runner-01)" == unknown ]] ||
  fail "restart-loop did not reproduce runner_activity=unknown"
if [[ "$(runner_activity runner-01)" == idle ]]; then
  fail "normal cleanup would treat restart-loop unknown as idle"
fi
grep -Fq 'if [[ "$activity" != idle ]]; then' "$ROOT/scripts/cleanup.sh" ||
  fail "normal cleanup no longer gates destructive work on exact idle state"
pass "ENOSPC-style restart-loop reproduces unknown and normal cleanup remains fail-closed"

storage_emergency_recovery_eligible runner-01 89 &&
  fail "degraded listener below emergency threshold was accepted"
pass "arbitrary unknown/degraded state outside emergency remains blocked"

MOCK_LISTENER_STATE=exited
storage_emergency_recovery_eligible runner-01 100 &&
  fail "intentionally stopped listener was treated as emergency-degraded"
pass "stopped listener is not auto-recovered as an ENOSPC restart-loop"

MOCK_LISTENER_STATE=restarting
storage_emergency_recovery_eligible runner-01 90 ||
  fail "restart-loop listener at emergency pressure was not eligible"
[[ "$(runner_emergency_job_state runner-01)" == safe ]] ||
  fail "restart-loop with no worker or DinD containers should prove safe"
pass "verified emergency plus restart-loop can prove a safe recovery exception"

MOCK_DIND_RUNNING=true
[[ "$(runner_emergency_job_state runner-01)" == busy ]] ||
  fail "running DinD workload did not block emergency workspace cleanup"
pass "unhealthy listener cannot authorize workspace cleanup while workload may be active"

MOCK_DIND_RUNNING=false
MOCK_DIND_AVAILABLE=false
[[ "$(runner_emergency_job_state runner-01)" == unknown ]] ||
  fail "unavailable independent DinD evidence did not fail closed"
pass "unhealthy listener with incomplete job evidence remains unknown"

MOCK_DIND_AVAILABLE=true
MOCK_REMOTE_STATE=busy
[[ "$(runner_emergency_job_state runner-01)" == busy ]] ||
  fail "GitHub busy evidence did not block emergency workspace cleanup"
pass "remote GitHub busy state participates in the emergency safety proof"

MOCK_REMOTE_STATE=unknown
[[ "$(runner_emergency_job_state runner-01)" == unknown ]] ||
  fail "configured but unavailable GitHub evidence did not fail closed"
pass "failed configured remote evidence keeps emergency state unknown"

MOCK_REMOTE_STATE=unavailable

# shellcheck source=../scripts/recover-storage.sh
source "$ROOT/scripts/recover-storage.sh"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
CI_STORAGE_ROOT="$TMP_ROOT/ci"
mkdir -p "$CI_STORAGE_ROOT/cache-01" "$CI_STORAGE_ROOT/work-01"
CLEANUP_DRY_RUN=false
ACTION_LOG="$TMP_ROOT/actions"
: > "$ACTION_LOG"

storage_recovery_prune_dind() {
  printf 'prune:%s\n' "$1" >> "$ACTION_LOG"
}
storage_recovery_clear_runner_data() {
  printf 'clear:%s\n' "$1" >> "$ACTION_LOG"
}
runner_emergency_job_state() {
  printf '%s\n' "$MOCK_JOB_STATE"
}
compose() {
  if [[ "${1:-}" == "stop" ]]; then
    printf 'stop:%s\n' "${2:-}" >> "$ACTION_LOG"
    return 0
  fi
  return 0
}

touch() {
  return 1
}
if pause_storage_listener runner-01; then
  fail "listener was stopped even though an ENOSPC-safe pause marker could not be reserved"
fi
! grep -q '^stop:runner-01grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "busy emergency did not allow Docker-safe reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "busy emergency cleared runner data"
! grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "busy emergency stopped the listener"
pass "busy emergency only reclaims Docker-safe unreferenced state"

: > "$ACTION_LOG"
MOCK_JOB_STATE=unknown
emergency_reclaim_runner_locked runner-01 01
grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "unknown emergency did not run safe DinD reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "unknown emergency cleared runner data"
pass "unknown emergency preserves workspace/cache while allowing Docker-safe reclaim"

: > "$ACTION_LOG"
MOCK_JOB_STATE=safe
emergency_reclaim_runner_locked runner-01 01
grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "safe emergency did not pause listener before destructive reclaim"
grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "safe emergency did not reclaim regenerable runner data"
[[ -f "$(storage_pause_marker runner-01)" ]] ||
  fail "safe emergency did not leave a recovery marker"
pass "safe emergency pauses, revalidates and reclaims regenerable runner state"

: > "$ACTION_LOG"
ACTIVITY_COUNT_FILE="$TMP_ROOT/activity-count"
printf '0\n' > "$ACTIVITY_COUNT_FILE"
runner_activity() {
  local count
  count="$(cat "$ACTIVITY_COUNT_FILE")"
  count=$((count + 1))
  printf '%s\n' "$count" > "$ACTIVITY_COUNT_FILE"
  if (( count == 1 )); then
    printf 'idle\n'
  else
    printf 'busy\n'
  fi
}
recovery_clear_regenerable_caches() {
  printf 'cache:%s:%s\n' "$1" "${2:-false}" >> "$ACTION_LOG"
}
storage_reserve_breached() {
  return 0
}
pressure_reclaim_runner_locked runner-01
grep -q '^prune:docker-ci-01storage_reserve_satisfied() { return 0; }
wait_runner_healthy() { return 0; }
compose() {
  if [[ "${1:-}" == "up" || "${1:-}" == "stop" ]]; then
    return 0
  fi
  return 0
}
recover_storage_paused_runner_if_possible runner-01 ||
  fail "recovered listener was rejected"
[[ ! -f "$(storage_pause_marker runner-01)" ]] ||
  fail "healthy recovered listener kept its pause marker"
pass "recovery below DISK_RECOVERY_PERCENT re-enables only a marked listener after health"

watchdog_calls="$(
  grep -Fc '"${SCRIPT_DIR}/recover-storage.sh" "--${mode}"' "$ROOT/scripts/watchdog.sh" || true
)"
[[ "$watchdog_calls" -eq 1 ]] ||
  fail "watchdog must invoke the storage coordinator exactly once per cycle (found $watchdog_calls)"
grep -q 'with_cleanup_lock run_emergency_recovery_locked' "$ROOT/scripts/recover-storage.sh" ||
  fail "emergency coordinator does not reuse the global cleanup lock"
grep -q 'storage_recovery_prune_dind' "$ROOT/scripts/cleanup.sh" ||
  fail "periodic aggressive cleanup does not reuse recent-image/build-cache reclaim"
pass "watchdog and cleanup use the serialized storage-recovery path"

grep -q "^STORAGE_RECOVERY_COOLDOWN_SECONDS=900$" "$ROOT/monitoring.env.example" ||
  fail "watchdog storage recovery cooldown default missing"
grep -q 'storage_recovery_last_attempt_at > 0 && elapsed < STORAGE_RECOVERY_COOLDOWN_SECONDS' "$ROOT/scripts/watchdog.sh" ||
  fail "watchdog does not suppress repeated insufficient recovery attempts"
grep -q 'offline y ${service} permanece pausado por almacenamiento; no se reinicia' "$ROOT/scripts/watchdog.sh" ||
  fail "remote self-healing can restart a storage-paused listener"
pass "insufficient recovery is protected from restart/reclaim storms"

printf '\nstorage emergency recovery tests passed\n'
 "$ACTION_LOG" ||
  fail "pause marker failure still stopped the listener"
unset -f touch
pass "marker allocation failure leaves the listener untouched"

MOCK_JOB_STATE=busy
emergency_reclaim_runner_locked runner-01 01
grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "busy emergency did not allow Docker-safe reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "busy emergency cleared runner data"
! grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "busy emergency stopped the listener"
pass "busy emergency only reclaims Docker-safe unreferenced state"

: > "$ACTION_LOG"
MOCK_JOB_STATE=unknown
emergency_reclaim_runner_locked runner-01 01
grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "unknown emergency did not run safe DinD reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "unknown emergency cleared runner data"
pass "unknown emergency preserves workspace/cache while allowing Docker-safe reclaim"

: > "$ACTION_LOG"
MOCK_JOB_STATE=safe
emergency_reclaim_runner_locked runner-01 01
grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "safe emergency did not pause listener before destructive reclaim"
grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "safe emergency did not reclaim regenerable runner data"
[[ -f "$(storage_pause_marker runner-01)" ]] ||
  fail "safe emergency did not leave a recovery marker"
pass "safe emergency pauses, revalidates and reclaims regenerable runner state"

storage_usage_percent() { printf '69\n'; }
storage_reserve_satisfied() { return 0; }
wait_runner_healthy() { return 0; }
compose() {
  if [[ "${1:-}" == "up" || "${1:-}" == "stop" ]]; then
    return 0
  fi
  return 0
}
recover_storage_paused_runner_if_possible runner-01 ||
  fail "recovered listener was rejected"
[[ ! -f "$(storage_pause_marker runner-01)" ]] ||
  fail "healthy recovered listener kept its pause marker"
pass "recovery below DISK_RECOVERY_PERCENT re-enables only a marked listener after health"

watchdog_calls="$(
  grep -Fc '"${SCRIPT_DIR}/recover-storage.sh" "--${mode}"' "$ROOT/scripts/watchdog.sh" || true
)"
[[ "$watchdog_calls" -eq 1 ]] ||
  fail "watchdog must invoke the storage coordinator exactly once per cycle (found $watchdog_calls)"
grep -q 'with_cleanup_lock run_emergency_recovery_locked' "$ROOT/scripts/recover-storage.sh" ||
  fail "emergency coordinator does not reuse the global cleanup lock"
grep -q 'storage_recovery_prune_dind' "$ROOT/scripts/cleanup.sh" ||
  fail "periodic aggressive cleanup does not reuse recent-image/build-cache reclaim"
pass "watchdog and cleanup use the serialized storage-recovery path"

grep -q "^STORAGE_RECOVERY_COOLDOWN_SECONDS=900$" "$ROOT/monitoring.env.example" ||
  fail "watchdog storage recovery cooldown default missing"
grep -q 'storage_recovery_last_attempt_at > 0 && elapsed < STORAGE_RECOVERY_COOLDOWN_SECONDS' "$ROOT/scripts/watchdog.sh" ||
  fail "watchdog does not suppress repeated insufficient recovery attempts"
grep -q 'offline y ${service} permanece pausado por almacenamiento; no se reinicia' "$ROOT/scripts/watchdog.sh" ||
  fail "remote self-healing can restart a storage-paused listener"
pass "insufficient recovery is protected from restart/reclaim storms"

printf '\nstorage emergency recovery tests passed\n'
 "$ACTION_LOG" ||
  fail "pressure reclaim did not execute Docker-safe prune after initial idle proof"
! grep -q '^cache:' "$ACTION_LOG" ||
  fail "pressure reclaim deleted runner cache after activity changed while waiting on the lease"
pass "pressure reclaim revalidates idle before destructive cache/workspace cleanup"

storage_usage_percent() { printf '69\n'; }
storage_reserve_satisfied() { return 0; }
wait_runner_healthy() { return 0; }
compose() {
  if [[ "${1:-}" == "up" || "${1:-}" == "stop" ]]; then
    return 0
  fi
  return 0
}
recover_storage_paused_runner_if_possible runner-01 ||
  fail "recovered listener was rejected"
[[ ! -f "$(storage_pause_marker runner-01)" ]] ||
  fail "healthy recovered listener kept its pause marker"
pass "recovery below DISK_RECOVERY_PERCENT re-enables only a marked listener after health"

watchdog_calls="$(
  grep -Fc '"${SCRIPT_DIR}/recover-storage.sh" "--${mode}"' "$ROOT/scripts/watchdog.sh" || true
)"
[[ "$watchdog_calls" -eq 1 ]] ||
  fail "watchdog must invoke the storage coordinator exactly once per cycle (found $watchdog_calls)"
grep -q 'with_cleanup_lock run_emergency_recovery_locked' "$ROOT/scripts/recover-storage.sh" ||
  fail "emergency coordinator does not reuse the global cleanup lock"
grep -q 'storage_recovery_prune_dind' "$ROOT/scripts/cleanup.sh" ||
  fail "periodic aggressive cleanup does not reuse recent-image/build-cache reclaim"
pass "watchdog and cleanup use the serialized storage-recovery path"

grep -q "^STORAGE_RECOVERY_COOLDOWN_SECONDS=900$" "$ROOT/monitoring.env.example" ||
  fail "watchdog storage recovery cooldown default missing"
grep -q 'storage_recovery_last_attempt_at > 0 && elapsed < STORAGE_RECOVERY_COOLDOWN_SECONDS' "$ROOT/scripts/watchdog.sh" ||
  fail "watchdog does not suppress repeated insufficient recovery attempts"
grep -q 'offline y ${service} permanece pausado por almacenamiento; no se reinicia' "$ROOT/scripts/watchdog.sh" ||
  fail "remote self-healing can restart a storage-paused listener"
pass "insufficient recovery is protected from restart/reclaim storms"

printf '\nstorage emergency recovery tests passed\n'
 "$ACTION_LOG" ||
  fail "pause marker failure still stopped the listener"
unset -f touch
pass "marker allocation failure leaves the listener untouched"

MOCK_JOB_STATE=busy
emergency_reclaim_runner_locked runner-01 01
grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "busy emergency did not allow Docker-safe reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "busy emergency cleared runner data"
! grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "busy emergency stopped the listener"
pass "busy emergency only reclaims Docker-safe unreferenced state"

: > "$ACTION_LOG"
MOCK_JOB_STATE=unknown
emergency_reclaim_runner_locked runner-01 01
grep -q '^prune:docker-ci-01$' "$ACTION_LOG" ||
  fail "unknown emergency did not run safe DinD reclaim"
! grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "unknown emergency cleared runner data"
pass "unknown emergency preserves workspace/cache while allowing Docker-safe reclaim"

: > "$ACTION_LOG"
MOCK_JOB_STATE=safe
emergency_reclaim_runner_locked runner-01 01
grep -q '^stop:runner-01$' "$ACTION_LOG" ||
  fail "safe emergency did not pause listener before destructive reclaim"
grep -q '^clear:01$' "$ACTION_LOG" ||
  fail "safe emergency did not reclaim regenerable runner data"
[[ -f "$(storage_pause_marker runner-01)" ]] ||
  fail "safe emergency did not leave a recovery marker"
pass "safe emergency pauses, revalidates and reclaims regenerable runner state"

storage_usage_percent() { printf '69\n'; }
storage_reserve_satisfied() { return 0; }
wait_runner_healthy() { return 0; }
compose() {
  if [[ "${1:-}" == "up" || "${1:-}" == "stop" ]]; then
    return 0
  fi
  return 0
}
recover_storage_paused_runner_if_possible runner-01 ||
  fail "recovered listener was rejected"
[[ ! -f "$(storage_pause_marker runner-01)" ]] ||
  fail "healthy recovered listener kept its pause marker"
pass "recovery below DISK_RECOVERY_PERCENT re-enables only a marked listener after health"

watchdog_calls="$(
  grep -Fc '"${SCRIPT_DIR}/recover-storage.sh" "--${mode}"' "$ROOT/scripts/watchdog.sh" || true
)"
[[ "$watchdog_calls" -eq 1 ]] ||
  fail "watchdog must invoke the storage coordinator exactly once per cycle (found $watchdog_calls)"
grep -q 'with_cleanup_lock run_emergency_recovery_locked' "$ROOT/scripts/recover-storage.sh" ||
  fail "emergency coordinator does not reuse the global cleanup lock"
grep -q 'storage_recovery_prune_dind' "$ROOT/scripts/cleanup.sh" ||
  fail "periodic aggressive cleanup does not reuse recent-image/build-cache reclaim"
pass "watchdog and cleanup use the serialized storage-recovery path"

grep -q "^STORAGE_RECOVERY_COOLDOWN_SECONDS=900$" "$ROOT/monitoring.env.example" ||
  fail "watchdog storage recovery cooldown default missing"
grep -q 'storage_recovery_last_attempt_at > 0 && elapsed < STORAGE_RECOVERY_COOLDOWN_SECONDS' "$ROOT/scripts/watchdog.sh" ||
  fail "watchdog does not suppress repeated insufficient recovery attempts"
grep -q 'offline y ${service} permanece pausado por almacenamiento; no se reinicia' "$ROOT/scripts/watchdog.sh" ||
  fail "remote self-healing can restart a storage-paused listener"
pass "insufficient recovery is protected from restart/reclaim storms"

printf '\nstorage emergency recovery tests passed\n'
