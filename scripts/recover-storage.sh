#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=cleanup-guards.sh
source "${SCRIPT_DIR}/cleanup-guards.sh"
# shellcheck source=storage-policy.sh
source "${SCRIPT_DIR}/storage-policy.sh"
# shellcheck source=storage-recovery.sh
source "${SCRIPT_DIR}/storage-recovery.sh"

RECOVERY_MODE=""
CLEANUP_DRY_RUN=false

recovery_usage_requires_pressure() {
  local usage="${1:-}" aggressive="${DISK_AGGRESSIVE_PERCENT:-82}"
  [[ "$usage" =~ ^[0-9]+$ && "$aggressive" =~ ^[0-9]+$ ]] || return 1
  (( usage >= aggressive )) || storage_reserve_breached
}

recovery_pressure_satisfied() {
  local usage aggressive="${DISK_AGGRESSIVE_PERCENT:-82}"
  local recovery="${DISK_RECOVERY_PERCENT:-70}"

  usage="$(storage_usage_percent)"
  [[ "$usage" =~ ^[0-9]+$ && "$aggressive" =~ ^[0-9]+$ && "$recovery" =~ ^[0-9]+$ ]] || return 1
  storage_reserve_satisfied || return 1

  # Si existe un listener pausado por storage, no alcanza con salir del umbral
  # agresivo: hay que recuperar hasta el mismo nivel que permite reabrirlo.
  if storage_any_pause_marker; then
    (( usage <= recovery ))
  else
    (( usage < aggressive ))
  fi
}

recovery_log_snapshot() {
  local label="$1" usage free reserve physical dind

  usage="$(storage_usage_percent 2>/dev/null || printf 'unknown')"
  free="$(storage_free_bytes 2>/dev/null || printf 'unknown')"
  reserve="$(storage_reserve_bytes 2>/dev/null || printf 'unknown')"
  physical="$(storage_image_physical_bytes 2>/dev/null || printf 'unknown')"
  log "Storage recovery ${label}: usage=${usage}% free_bytes=${free} reserve_bytes=${reserve} image_physical_bytes=${physical}"

  for dind in "${DIND_SERVICES[@]}"; do
    printf '\n[storage-recovery] %s %s:\n' "$label" "$dind"
    compose exec -T "$dind" docker system df 2>/dev/null || true
  done
}

recovery_clear_regenerable_caches() {
  local index="$1" include_toolcache="${2:-false}" cache dir
  cache="${CI_STORAGE_ROOT}/cache-${index}"

  for dir in "$cache/tmp" "$cache/npm" "$cache/pip" "$cache/nuget"; do
    storage_recovery_clean_dir "$dir" || return 1
  done
  if [[ "$include_toolcache" == true ]]; then
    storage_recovery_clean_dir "$cache/toolcache" || return 1
  fi
}

pressure_reclaim_runner_locked() {
  local service="$1" index activity dind state
  index="${service##*-}"

  if [[ -f "$(storage_pause_marker "$service")" ]]; then
    if [[ "$index" != "04" ]]; then
      dind="docker-ci-${index}"
      storage_recovery_prune_dind "$dind" || true
    fi

    state="$(runner_emergency_job_state "$service")"
    if [[ "$state" != safe ]]; then
      log "${service}: marker de pausa presente pero job_state=${state}; workspace/cache preservados"
      return 0
    fi

    log "${service}: marker de pausa + job_state=safe; reclamando estado regenerable"
    storage_recovery_clear_runner_data "$index" ||
      warn "${service}: reclaim de estado regenerable pausado quedó incompleto"
    return 0
  fi

  activity="$(runner_activity "$service")"
  if [[ "$activity" != idle ]]; then
    log "${service}: presión global con actividad=${activity}; reclaim destructivo omitido"
    return 0
  fi

  if [[ "$index" != "04" ]]; then
    dind="docker-ci-${index}"
    storage_recovery_prune_dind "$dind" || true
  fi

  # El lease impide que el pre-job avance, pero GitHub puede haber creado
  # Runner.Worker mientras esperaba ese mismo lease. Revalidar después del
  # prune evita borrar cache/workspace usando una observación idle obsoleta.
  activity="$(runner_activity "$service")"
  if [[ "$activity" != idle ]]; then
    log "${service}: actividad cambió a ${activity} durante pressure reclaim; cache/workspace preservados"
    return 0
  fi

  recovery_clear_regenerable_caches "$index" false || true

  if storage_reserve_breached; then
    activity="$(runner_activity "$service")"
    if [[ "$activity" != idle ]]; then
      log "${service}: actividad cambió a ${activity} antes del reclaim completo; toolcache/workspace preservados"
      return 0
    fi

    log "${service}: la reserva global sigue comprometida; reclaim completo de estado regenerable idle"
    recovery_clear_regenerable_caches "$index" true || true

    activity="$(runner_activity "$service")"
    if [[ "$activity" != idle ]]; then
      log "${service}: actividad cambió a ${activity} antes del workspace reclaim; workspace preservado"
      return 0
    fi

    if [[ -d "${CI_STORAGE_ROOT}/work-${index}" ]]; then
      cleanup_idle_workspaces "${CI_STORAGE_ROOT}/work-${index}" 0 0 true || true
    fi
  fi
}

pressure_reclaim_runner() {
  local service="$1" rc

  if with_runner_lease "$service" pressure_reclaim_runner_locked "$service"; then
    return 0
  fi
  rc=$?
  if [[ "$rc" -eq 75 ]]; then
    log "${service}: lease ocupado; presión global se reintentará sin interferir con el job"
    return 0
  fi
  warn "${service}: pressure reclaim falló bajo lease (rc=${rc})"
  return "$rc"
}

EMERGENCY_UNSAFE_COUNT=0
EMERGENCY_AFFECTED_COUNT=0

emergency_reclaim_runner_locked() {
  local service="$1" index="$2" state dind
  if [[ "$index" != "04" ]]; then
    dind="docker-ci-${index}"
    storage_recovery_prune_dind "$dind" || true
  fi

  state="$(runner_emergency_job_state "$service")"
  if [[ "$state" != safe ]]; then
    warn "${service}: emergencia de storage con job_state=${state}; workspace/cache y listener no se tocan"
    EMERGENCY_UNSAFE_COUNT=$((EMERGENCY_UNSAFE_COUNT + 1))
    return 0
  fi

  if [[ "$CLEANUP_DRY_RUN" == true ]]; then
    log "dry-run: ${service} sería pausado y su estado regenerable sería reclamado tras volver a probar job_state=safe"
    recovery_clear_regenerable_caches "$index" true || true
    [[ -d "${CI_STORAGE_ROOT}/work-${index}" ]] &&
      cleanup_idle_workspaces "${CI_STORAGE_ROOT}/work-${index}" 0 0 true || true
    return 0
  fi

  if ! pause_storage_listener "$service"; then
    warn "${service}: no se pudo pausar el listener degradado con marker seguro"
    EMERGENCY_UNSAFE_COUNT=$((EMERGENCY_UNSAFE_COUNT + 1))
    return 0
  fi

  state="$(runner_emergency_job_state "$service")"
  if [[ "$state" != safe ]]; then
    warn "${service}: job_state=${state} después de pausar; se preserva workspace/cache"
    EMERGENCY_UNSAFE_COUNT=$((EMERGENCY_UNSAFE_COUNT + 1))
    return 0
  fi

  storage_recovery_clear_runner_data "$index" ||
    warn "${service}: reclaim de estado regenerable quedó incompleto"
}

emergency_reclaim_runner() {
  local service="$1" index rc
  index="${service##*-}"

  if with_runner_lease "$service" emergency_reclaim_runner_locked "$service" "$index"; then
    return 0
  fi
  rc=$?
  warn "${service}: no se pudo ejecutar emergency reclaim bajo lease (rc=${rc})"
  EMERGENCY_UNSAFE_COUNT=$((EMERGENCY_UNSAFE_COUNT + 1))
  return 0
}

recover_marked_runners() {
  local service
  for service in "${RUNNER_SERVICES[@]}"; do
    [[ -f "$(storage_pause_marker "$service")" ]] || continue
    if with_runner_lease "$service" recover_storage_paused_runner_if_possible "$service"; then
      continue
    fi
    warn "${service}: no se pudo evaluar recuperación del listener pausado"
  done
}

run_pressure_recovery_locked() {
  local service

  recover_marked_runners
  for service in "${RUNNER_SERVICES[@]}"; do
    recovery_pressure_satisfied && break
    pressure_reclaim_runner "$service"
  done
  recover_marked_runners

  if recovery_pressure_satisfied && ! storage_any_pause_marker; then
    return 0
  fi
  return 76
}

run_emergency_recovery_locked() {
  local usage service
  local -a affected=()

  usage="$(storage_usage_percent)"
  for service in "${RUNNER_SERVICES[@]}"; do
    if storage_emergency_recovery_eligible "$service" "$usage"; then
      affected+=("$service")
    fi
  done

  if (( ${#affected[@]} == 0 )); then
    warn "No hay listener local degradado elegible para la excepción de emergencia"
    return 76
  fi

  EMERGENCY_AFFECTED_COUNT="${#affected[@]}"
  EMERGENCY_UNSAFE_COUNT=0
  for service in "${affected[@]}"; do
    emergency_reclaim_runner "$service"
  done

  recover_marked_runners

  usage="$(storage_usage_percent)"
  if (( usage > ${DISK_RECOVERY_PERCENT:-70} )); then
    warn "Emergency reclaim insuficiente: uso=${usage}% > recovery=${DISK_RECOVERY_PERCENT:-70}%"
    return 76
  fi
  if ! storage_reserve_satisfied; then
    warn "Emergency reclaim insuficiente: no se pudo probar la reserva global recuperada"
    return 76
  fi
  if (( EMERGENCY_UNSAFE_COUNT > 0 )); then
    warn "Emergency reclaim no pudo probar seguridad/recuperación para ${EMERGENCY_UNSAFE_COUNT} listener(s)"
    return 76
  fi

  for service in "${affected[@]}"; do
    if [[ -f "$(storage_pause_marker "$service")" ]]; then
      warn "${service}: permanece pausado después del intento de recuperación"
      return 76
    fi
    if ! wait_runner_healthy "$service"; then
      warn "${service}: no quedó healthy después de la recuperación"
      return 76
    fi
  done

  return 0
}

storage_recovery_main() {
  local rc=0

  case "${1:-}" in
    --pressure)
      RECOVERY_MODE=pressure
      ;;
    --emergency)
      RECOVERY_MODE=emergency
      ;;
    *)
      printf 'Uso: %s --pressure|--emergency [--dry-run]\n' "$0" >&2
      return 64
      ;;
  esac
  shift

  if [[ "${1:-}" == "--dry-run" ]]; then
    CLEANUP_DRY_RUN=true
    shift
  fi
  [[ "$#" -eq 0 ]] || {
    printf 'Uso: %s --pressure|--emergency [--dry-run]\n' "$0" >&2
    return 64
  }
  export CLEANUP_DRY_RUN

  load_env
  load_monitor_env
  for command in docker mountpoint findmnt losetup flock readlink df du date sleep; do
    require_command "$command"
  done

  ci_storage_verified ||
    fatal "CI storage no coincide con la imagen loop esperada: ${CI_STORAGE_ROOT} <- ${CI_STORAGE_IMAGE}"

  recovery_log_snapshot before

  if [[ "$RECOVERY_MODE" == emergency ]]; then
    if with_cleanup_lock run_emergency_recovery_locked; then
      rc=0
    else
      rc=$?
    fi
  else
    if with_cleanup_lock run_pressure_recovery_locked; then
      rc=0
    else
      rc=$?
    fi
  fi

  recovery_log_snapshot after

  if [[ "$rc" -eq 75 ]]; then
    warn "Otro cleanup/recovery posee el lock global"
  elif [[ "$rc" -eq 76 ]]; then
    warn "Storage recovery intentado pero insuficiente"
  elif [[ "$rc" -ne 0 ]]; then
    warn "Storage recovery falló (rc=${rc})"
  fi
  return "$rc"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  storage_recovery_main "$@"
fi
