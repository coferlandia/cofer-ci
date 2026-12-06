#!/usr/bin/env bash
# Global CI storage headroom and emergency-recovery helpers.
# shellcheck shell=bash

storage_recovery_log() {
  if declare -F log >/dev/null 2>&1; then
    log "$*"
  else
    printf '[storage-recovery] %s\n' "$*"
  fi
}

storage_recovery_warn() {
  if declare -F warn >/dev/null 2>&1; then
    warn "$*"
  else
    printf '[storage-recovery] WARNING: %s\n' "$*" >&2
  fi
}

storage_bytes_from_gib() {
  local gib="${1:-}"
  [[ "$gib" =~ ^[1-9][0-9]*$ ]] || return 1
  printf '%s\n' "$((gib * 1024 * 1024 * 1024))"
}

storage_free_bytes() {
  local free

  [[ -n "${CI_STORAGE_ROOT:-}" ]] || return 1
  free="$(
    df -P -B1 "$CI_STORAGE_ROOT" 2>/dev/null |
      awk 'NR == 2 {print $4}'
  )"
  [[ "$free" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$free"
}

storage_reserve_bytes() {
  storage_bytes_from_gib "${CI_STORAGE_MIN_FREE_GIB:-16}"
}

storage_reserve_breached() {
  local free reserve

  free="$(storage_free_bytes)" || return 1
  reserve="$(storage_reserve_bytes)" || return 1
  (( free < reserve ))
}

storage_reserve_satisfied() {
  local free reserve

  free="$(storage_free_bytes)" || return 1
  reserve="$(storage_reserve_bytes)" || return 1
  (( free >= reserve ))
}

storage_image_physical_bytes() {
  local physical

  [[ -n "${CI_STORAGE_IMAGE:-}" && -f "$CI_STORAGE_IMAGE" ]] || return 1
  physical="$(du -B1 "$CI_STORAGE_IMAGE" 2>/dev/null | awk 'NR == 1 {print $1}')"
  [[ "$physical" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$physical"
}

runner_container_id_any_state() {
  local service="${1:-}"
  [[ -n "$service" ]] || return 1
  compose ps -q --all "$service" 2>/dev/null | head -n1
}

runner_listener_degraded() {
  local service="${1:-}" cid state health restarts

  [[ -n "$service" ]] || return 1
  cid="$(runner_container_id_any_state "$service" || true)"
  [[ -n "$cid" ]] || return 1

  state="$(docker inspect -f '{{.State.Status}}' "$cid" 2>/dev/null || true)"
  health="$(
    docker inspect       -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}'       "$cid" 2>/dev/null || true
  )"
  restarts="$(docker inspect -f '{{.RestartCount}}' "$cid" 2>/dev/null || true)"
  [[ "$restarts" =~ ^[0-9]+$ ]] || restarts=0

  case "$state" in
    restarting|dead)
      return 0
      ;;
    running)
      [[ "$health" == "unhealthy" ]] && return 0
      [[ "$health" == "starting" && "$restarts" -gt 0 ]] && return 0
      ;;
  esac

  return 1
}

github_runner_emergency_state() {
  local service="${1:-}" name api response remote_busy

  [[ -n "$service" ]] || {
    printf 'unknown\n'
    return 0
  }

  if [[ -z "${GITHUB_MONITOR_TOKEN:-}" ]]; then
    printf 'unavailable\n'
    return 0
  fi

  if ! command -v curl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    printf 'unknown\n'
    return 0
  fi

  name="$(runner_name "$service")"
  if [[ "${GITHUB_SCOPE_TYPE:-org}" == repo ]]; then
    [[ -n "${GITHUB_OWNER:-}" && -n "${GITHUB_REPOSITORY:-}" ]] || {
      printf 'unknown\n'
      return 0
    }
    api="https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPOSITORY}/actions/runners?per_page=100"
  else
    [[ -n "${GITHUB_OWNER:-}" ]] || {
      printf 'unknown\n'
      return 0
    }
    api="https://api.github.com/orgs/${GITHUB_OWNER}/actions/runners?per_page=100"
  fi

  response="$(
    curl -fsS --max-time 15 \
      -H 'Accept: application/vnd.github+json' \
      -H "Authorization: Bearer ${GITHUB_MONITOR_TOKEN}" \
      -H "X-GitHub-Api-Version: ${GITHUB_API_VERSION:-2026-03-10}" \
      "$api" 2>/dev/null || true
  )"

  if ! jq -e '.runners | arrays' <<<"$response" >/dev/null 2>&1; then
    printf 'unknown\n'
    return 0
  fi

  remote_busy="$(
    jq -r --arg name "$name" \
      '.runners[]? | select(.name == $name) | .busy' \
      <<<"$response" |
      head -n1
  )"

  case "$remote_busy" in
    true)
      printf 'busy\n'
      ;;
    false)
      printf 'safe\n'
      ;;
    *)
      printf 'unknown\n'
      ;;
  esac
}

runner_emergency_job_state() {
  local service="${1:-}" cid state processes index dind running_containers remote_state

  if [[ -z "$service" ]]; then
    printf 'unknown\n'
    return 0
  fi

  cid="$(runner_container_id_any_state "$service" || true)"
  if [[ -z "$cid" ]]; then
    printf 'unknown\n'
    return 0
  fi

  state="$(docker inspect -f '{{.State.Status}}' "$cid" 2>/dev/null || true)"
  case "$state" in
    running)
      if ! processes="$(docker top "$cid" -eo comm 2>/dev/null)"; then
        printf 'unknown\n'
        return 0
      fi
      if grep -Eq '(^|[[:space:]])Runner\.Worker($|[[:space:]])' <<<"$processes"; then
        printf 'busy\n'
        return 0
      fi
      ;;
    restarting|exited|dead|created)
      ;;
    *)
      printf 'unknown\n'
      return 0
      ;;
  esac

  index="${service##*-}"
  if [[ "$index" != "04" ]]; then
    dind="docker-ci-${index}"
    if ! running_containers="$(compose exec -T "$dind" docker ps -q 2>/dev/null)"; then
      printf 'unknown\n'
      return 0
    fi
    if [[ -n "$running_containers" ]]; then
      printf 'busy\n'
      return 0
    fi
  fi

  remote_state="$(github_runner_emergency_state "$service")"
  case "$remote_state" in
    busy)
      printf 'busy\n'
      return 0
      ;;
    unknown)
      printf 'unknown\n'
      return 0
      ;;
    safe|unavailable)
      ;;
    *)
      printf 'unknown\n'
      return 0
      ;;
  esac

  printf 'safe\n'
}

storage_emergency_recovery_eligible() {
  local service="${1:-}" usage="${2:-}" emergency="${DISK_EMERGENCY_PERCENT:-90}"

  [[ "$usage" =~ ^[0-9]+$ && "$emergency" =~ ^[0-9]+$ ]] || return 1
  (( usage >= emergency )) || return 1
  runner_listener_degraded "$service"
}

storage_recovery_clean_dir() {
  local dir="${1:-}"

  [[ -d "$dir" ]] || return 0
  if [[ "${CLEANUP_DRY_RUN:-false}" == true ]]; then
    safe_clean_dir "$dir" --dry-run
  else
    safe_clean_dir "$dir"
  fi
}

storage_recovery_prune_dind() {
  local dind="${1:-}"

  [[ -n "$dind" ]] || return 1
  if ! compose exec -T "$dind" docker info >/dev/null 2>&1; then
    storage_recovery_warn "${dind}: Docker CI no responde; no se puede reclamar imágenes/build cache"
    return 1
  fi

  if [[ "${CLEANUP_DRY_RUN:-false}" == true ]]; then
    storage_recovery_log "dry-run: ${dind} eliminaría imágenes no referenciadas y reduciría build cache al keep de emergencia"
    return 0
  fi

  compose exec -T "$dind" docker image prune -af >/dev/null 2>&1 || true
  compose exec -T "$dind" docker builder prune -af     --keep-storage "${BUILDKIT_CACHE_EMERGENCY_KEEP:-1GB}" >/dev/null 2>&1 || true
  compose exec -T "$dind" docker buildx prune -af     --max-used-space "${BUILDKIT_CACHE_EMERGENCY_KEEP:-1GB}" >/dev/null 2>&1 || true
}

storage_recovery_clear_runner_data() {
  local index="${1:-}" cache work dir

  [[ "$index" =~ ^0[1-4]$ ]] || return 1
  cache="${CI_STORAGE_ROOT}/cache-${index}"
  work="${CI_STORAGE_ROOT}/work-${index}"

  for dir in     "$cache/tmp"     "$cache/npm"     "$cache/pip"     "$cache/nuget"     "$cache/toolcache"; do
    storage_recovery_clean_dir "$dir" || return 1
  done

  if [[ -d "$work" ]]; then
    cleanup_idle_workspaces "$work" 0 0 true
  fi
}

storage_pause_marker() {
  local service="${1:-}"
  [[ -n "$service" && -n "${CI_STORAGE_ROOT:-}" ]] || return 1
  printf '%s/.%s-paused-disk\n' "$CI_STORAGE_ROOT" "$service"
}

storage_any_pause_marker() {
  local service
  for service in runner-01 runner-02 runner-03 runner-04; do
    [[ -f "$(storage_pause_marker "$service")" ]] && return 0
  done
  return 1
}

pause_storage_listener() {
  local service="${1:-}" marker

  [[ -n "$service" ]] || return 1
  marker="$(storage_pause_marker "$service")" || return 1

  if [[ "${CLEANUP_DRY_RUN:-false}" == true ]]; then
    storage_recovery_log "dry-run: ${service} sería pausado con marker ${marker}"
    return 0
  fi

  # Reserve el inode del marker antes de detener el listener. Si el filesystem
  # está totalmente lleno y ni siquiera esto es posible, no dejamos un servicio
  # detenido sin estado recuperable.
  if ! touch "$marker"; then
    storage_recovery_warn "${service}: no se pudo reservar marker de pausa; listener intacto"
    return 1
  fi

  if compose stop "$service" >/dev/null 2>&1; then
    return 0
  fi

  rm -f -- "$marker"
  storage_recovery_warn "${service}: falló el stop; marker de pausa revertido"
  return 1
}

recover_storage_paused_runner_if_possible() {
  local service="${1:-}" marker usage

  [[ -n "$service" ]] || return 1
  marker="$(storage_pause_marker "$service")" || return 1
  [[ -f "$marker" ]] || return 0

  usage="$(storage_usage_percent)"
  [[ "$usage" =~ ^[0-9]+$ ]] || return 1
  if (( usage > ${DISK_RECOVERY_PERCENT:-70} )) || ! storage_reserve_satisfied; then
    return 0
  fi

  if [[ "${CLEANUP_DRY_RUN:-false}" == true ]]; then
    storage_recovery_log "dry-run: ${service} sería reiniciado y validado healthy al estar bajo el umbral de recuperación"
    return 0
  fi

  storage_recovery_log "${service}: almacenamiento recuperado (${usage}%). Reiniciando listener pausado."
  if ! compose up -d "$service" >/dev/null 2>&1; then
    storage_recovery_warn "${service}: no se pudo iniciar el listener pausado"
    return 1
  fi

  if wait_runner_healthy "$service"; then
    rm -f -- "$marker"
    storage_recovery_log "${service}: listener healthy; marker de pausa eliminado"
    return 0
  fi

  storage_recovery_warn "${service}: no alcanzó health después del reinicio; se vuelve a pausar"
  compose stop "$service" >/dev/null 2>&1 || true
  return 1
}

wait_runner_healthy() {
  local service="${1:-}" timeout="${RUNNER_STORAGE_RECOVERY_HEALTH_TIMEOUT_SECONDS:-120}"
  local started now cid state health

  [[ -n "$service" && "$timeout" =~ ^[1-9][0-9]*$ ]] || return 1
  started="$(date +%s)"

  while true; do
    cid="$(compose ps -q "$service" 2>/dev/null || true)"
    if [[ -n "$cid" ]]; then
      state="$(docker inspect -f '{{.State.Status}}' "$cid" 2>/dev/null || true)"
      health="$(
        docker inspect           -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}'           "$cid" 2>/dev/null || true
      )"
      if [[ "$state" == "running" && "$health" == "healthy" ]]; then
        return 0
      fi
    fi

    now="$(date +%s)"
    (( now - started < timeout )) || return 1
    sleep 2
  done
}
