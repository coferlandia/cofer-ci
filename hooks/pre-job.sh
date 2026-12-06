#!/usr/bin/env bash
# Cada runner tiene su propio Docker daemon. El lease por runner coordina la
# limpieza; el lease de capacidad coordina jobs pesados durante toda su vida.
set -uo pipefail
# shellcheck source=cache-pressure.sh
source "/opt/runner-hooks/cache-pressure.sh"
# shellcheck source=runner-lease.sh
source "/opt/runner-hooks/runner-lease.sh"
# shellcheck source=job-capacity-lease.sh
source "/opt/runner-hooks/job-capacity-lease.sh"

log() {
  printf '[pre-job] %s\n' "$*"
}

pre_job_main() {
  clear_runner_tmp "pre-job"
  reclaim_runner_cache_if_needed "pre-job"

  if [[ -z "${DOCKER_HOST:-}" ]]; then
    log "Runner sin Docker-in-Docker: limpieza de storage completada"
    return 0
  fi

  if ! docker info >/dev/null 2>&1; then
    log "ERROR: Docker CI no responde"
    return 1
  fi

  log "Eliminando residuos del job anterior en este Docker CI aislado"
  docker ps -aq | xargs -r docker rm -f >/dev/null 2>&1 || true
  docker network prune -f >/dev/null 2>&1 || true
  docker volume prune -f >/dev/null 2>&1 || true

  reclaim_dind_cache_if_needed "pre-job"
  ensure_heavy_job_headroom || return 1

  docker system df || true
}

capacity_started=false
if [[ -n "${DOCKER_HOST:-}" ]]; then
  start_job_capacity_lease
  rc=$?
  if [[ "$rc" -ne 0 ]]; then
    log "ERROR: no se obtuvo el lease global de capacidad (rc=$rc)"
    exit "$rc"
  fi
  capacity_started=true
fi

if with_runner_cleanup_lease pre_job_main; then
  exit 0
fi

rc=$?
if [[ "$capacity_started" == true ]]; then
  stop_job_capacity_lease >/dev/null 2>&1 || true
fi

if [[ "$rc" -eq 75 ]]; then
  log "ERROR: no se obtuvo el lease de almacenamiento; se evita iniciar el job durante una limpieza"
else
  log "ERROR: falló la preparación del runner (rc=$rc)"
fi
exit 1
