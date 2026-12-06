#!/usr/bin/env bash
set -uo pipefail

cache_log() {
  printf '[cache-pressure] %s\n' "$*"
}

runner_cache_root() {
  printf '%s' "${RUNNER_CACHE_ROOT:-/cache}"
}

ci_storage_usage_percent() {
  local root
  root="$(runner_cache_root)"
  df -P "$root" 2>/dev/null | awk 'NR == 2 {gsub(/%/, "", $5); print $5}'
}

ci_storage_free_bytes() {
  local root free
  root="$(runner_cache_root)"
  free="$(df -P -B1 "$root" 2>/dev/null | awk 'NR == 2 {print $4}')"
  [[ "$free" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$free"
}

ci_storage_reserve_bytes() {
  local gib="${CI_STORAGE_MIN_FREE_GIB:-16}"
  [[ "$gib" =~ ^[1-9][0-9]*$ ]] || return 1
  printf '%s\n' "$((gib * 1024 * 1024 * 1024))"
}

ci_storage_reserve_breached() {
  local free reserve
  free="$(ci_storage_free_bytes)" || return 1
  reserve="$(ci_storage_reserve_bytes)" || return 1
  (( free < reserve ))
}

clear_dir_contents() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + 2>/dev/null || true
}

clear_runner_tmp() {
  local reason="${1:-job}" root
  root="$(runner_cache_root)"
  mkdir -p "$root/tmp"
  clear_dir_contents "$root/tmp"
  cache_log "${reason}: temporales regenerables limpiados en ${root}/tmp"
}

reclaim_runner_cache_if_needed() {
  local reason="${1:-job}"
  local pressure="${RUNNER_CACHE_PRESSURE_PERCENT:-78}"
  local emergency="${RUNNER_CACHE_EMERGENCY_PERCENT:-88}"
  local root usage

  root="$(runner_cache_root)"
  usage="$(ci_storage_usage_percent)"
  [[ "$usage" =~ ^[0-9]+$ ]] || {
    cache_log "No se pudo medir el filesystem de ${root}; se omite limpieza preventiva"
    return 0
  }

  if (( usage < pressure )); then
    cache_log "Uso ${usage}% (< ${pressure}%); no hace falta limpiar caches"
    return 0
  fi

  cache_log "${reason}: uso ${usage}% >= ${pressure}%; limpiando caches regenerables npm/pip/nuget"
  clear_dir_contents "$root/npm"
  clear_dir_contents "$root/pip"
  clear_dir_contents "$root/nuget"

  usage="$(ci_storage_usage_percent)"
  if [[ "$usage" =~ ^[0-9]+$ ]] && (( usage >= emergency )); then
    cache_log "${reason}: uso ${usage}% >= ${emergency}%; limpiando también toolcache regenerable"
    clear_dir_contents "$root/toolcache"
    usage="$(ci_storage_usage_percent)"
  fi

  cache_log "${reason}: uso después de limpieza ${usage:-desconocido}%"
  df -h "$root" 2>/dev/null || true
}

reclaim_dind_cache_if_needed() {
  local reason="${1:-job}" usage aggressive="${DISK_AGGRESSIVE_PERCENT:-82}"

  [[ -n "${DOCKER_HOST:-}" ]] || return 0
  usage="$(ci_storage_usage_percent)"
  [[ "$usage" =~ ^[0-9]+$ && "$aggressive" =~ ^[0-9]+$ ]] || {
    cache_log "${reason}: no se pudo evaluar presión global para Docker CI"
    return 0
  }

  if (( usage < aggressive )) && ! ci_storage_reserve_breached; then
    cache_log "${reason}: Docker CI conserva imágenes/build cache; headroom global suficiente"
    return 0
  fi

  cache_log "${reason}: presión global detectada; reclamando imágenes no referenciadas y build cache del Docker CI aislado"
  docker image prune -af >/dev/null 2>&1 || true
  docker builder prune -af     --keep-storage "${BUILDKIT_CACHE_EMERGENCY_KEEP:-1GB}" >/dev/null 2>&1 || true
  docker buildx prune -af     --max-used-space "${BUILDKIT_CACHE_EMERGENCY_KEEP:-1GB}" >/dev/null 2>&1 || true
  docker system df 2>/dev/null || true
}

ensure_heavy_job_headroom() {
  local free reserve

  [[ -n "${DOCKER_HOST:-}" ]] || return 0
  free="$(ci_storage_free_bytes)" || {
    cache_log "ERROR: no se pudo medir espacio libre; se bloquea el nuevo job pesado"
    return 1
  }
  reserve="$(ci_storage_reserve_bytes)" || {
    cache_log "ERROR: CI_STORAGE_MIN_FREE_GIB inválido; se bloquea el nuevo job pesado"
    return 1
  }

  if (( free < reserve )); then
    cache_log "ERROR: headroom insuficiente para iniciar un nuevo job pesado: free_bytes=${free} reserve_bytes=${reserve}"
    return 1
  fi

  cache_log "Headroom de admisión OK: free_bytes=${free} reserve_bytes=${reserve}"
}
