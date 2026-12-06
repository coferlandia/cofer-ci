#!/usr/bin/env bash
# Host-wide shared/exclusive lease for heavy GitHub Actions jobs.
# Ordinary heavy jobs share the lease. One exact trusted workflow may take it
# exclusively so a heavyweight image build cannot overlap another heavy job.
# shellcheck shell=bash

readonly CANONICAL_TRUSTED_BUILD_WORKFLOW_REF='coferlandia/flow/.github/workflows/trusted-sim-image-build.yml@refs/heads/main'

capacity_lease_mode() {
  local current="${GITHUB_WORKFLOW_REF:-}"

  if [[ "$current" == "$CANONICAL_TRUSTED_BUILD_WORKFLOW_REF" ]]; then
    printf 'exclusive\n'
  else
    printf 'shared\n'
  fi
}

_capacity_lease_holder() {
  local mode="${1:-}" lock_file="${2:-}" state_file="${3:-}" timeout="${4:-7200}"
  local flag fd tmp

  [[ "$mode" == shared || "$mode" == exclusive ]] || return 78
  [[ -n "$lock_file" && -n "$state_file" ]] || return 78
  [[ "$timeout" =~ ^[0-9]+$ ]] || return 78

  mkdir -p "$(dirname -- "$lock_file")" "$(dirname -- "$state_file")"
  if [[ ! -e "$lock_file" ]]; then
    : > "$lock_file" || return 73
  fi

  exec {fd}<"$lock_file"
  if [[ "$mode" == exclusive ]]; then
    flag=-x
  else
    flag=-s
  fi

  flock "$flag" -w "$timeout" "$fd" || return 75

  tmp="${state_file}.$$"
  printf '%s\n' "$$" > "$tmp"
  mv -f -- "$tmp" "$state_file"

  child_pid=""
  terminating=false

  terminate_capacity_holder() {
    terminating=true
    if [[ -n "$child_pid" ]]; then
      kill -TERM "$child_pid" 2>/dev/null || true
    fi
  }

  cleanup_capacity_holder() {
    rm -f -- "$state_file" "$tmp"
    flock -u "$fd" || true
    exec {fd}>&-
  }

  trap terminate_capacity_holder TERM INT HUP
  trap cleanup_capacity_holder EXIT

  while [[ "$terminating" == false ]]; do
    sleep 86400 &
    child_pid=$!
    wait "$child_pid" 2>/dev/null || true
    child_pid=""
  done
}

start_job_capacity_lease() {
  local lock_file="${RUNNER_CAPACITY_LOCK_FILE:-/ci-coordination/heavy-jobs.lock}"
  local state_file="${RUNNER_CAPACITY_STATE_FILE:-/cache/.capacity-lease.pid}"
  local timeout="${RUNNER_CAPACITY_LEASE_WAIT_SECONDS:-7200}"
  local mode pid existing deadline

  [[ "$timeout" =~ ^[0-9]+$ ]] || return 78

  if [[ -s "$state_file" ]]; then
    existing="$(tr -dc '0-9' < "$state_file")"
    if [[ -n "$existing" ]] && kill -0 "$existing" 2>/dev/null; then
      return 76
    fi
    rm -f -- "$state_file"
  fi

  mode="$(capacity_lease_mode)"
  mkdir -p "$(dirname -- "$lock_file")" "$(dirname -- "$state_file")"

  nohup bash "${BASH_SOURCE[0]}" __hold "$mode" "$lock_file" "$state_file" "$timeout" \
    >/dev/null 2>&1 &
  pid=$!

  deadline=$((SECONDS + timeout + 2))
  while (( SECONDS <= deadline )); do
    if [[ -s "$state_file" ]]; then
      existing="$(tr -dc '0-9' < "$state_file")"
      if [[ "$existing" == "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        printf '[capacity-lease] mode=%s workflow_ref=%s pid=%s\n' \
          "$mode" "${GITHUB_WORKFLOW_REF:-unknown}" "$pid"
        return 0
      fi
    fi

    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid"
      return $?
    fi
    sleep 0.05
  done

  kill -TERM "$pid" 2>/dev/null || true
  return 75
}

stop_job_capacity_lease() {
  local state_file="${RUNNER_CAPACITY_STATE_FILE:-/cache/.capacity-lease.pid}"
  local pid

  [[ -e "$state_file" ]] || return 0
  pid="$(tr -dc '0-9' < "$state_file")"

  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    for _ in $(seq 1 100); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.05
    done
  fi

  rm -f -- "$state_file"
  printf '[capacity-lease] released\n'
}

if [[ "${BASH_SOURCE[0]}" == "$0" && "${1:-}" == "__hold" ]]; then
  shift
  _capacity_lease_holder "$@"
fi
