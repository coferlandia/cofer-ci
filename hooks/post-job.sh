#!/usr/bin/env bash
# Limpieza liviana del Docker CI asignado exclusivamente a este runner.
# El post-job comparte lease con el mantenimiento del host y libera al final
# el lease global de capacidad que cubrió toda la ejecución del job.
set -uo pipefail
# shellcheck source=cache-pressure.sh
source "/opt/runner-hooks/cache-pressure.sh"
# shellcheck source=runner-lease.sh
source "/opt/runner-hooks/runner-lease.sh"
# shellcheck source=job-capacity-lease.sh
source "/opt/runner-hooks/job-capacity-lease.sh"

log() {
  printf '[post-job] %s\n' "$*"
}

post_job_main() {
  reclaim_runner_cache_if_needed "post-job"
  clear_runner_tmp "post-job"

  if [[ -z "${DOCKER_HOST:-}" ]]; then
    log "Runner sin Docker-in-Docker: limpieza de storage completada"
    return 0
  fi

  if ! docker info >/dev/null 2>&1; then
    log "ADVERTENCIA: Docker CI no responde; el watchdog realizará el diagnóstico"
    return 0
  fi

  log "Eliminando contenedores, redes y volúmenes temporales de este runner"
  docker ps -aq | xargs -r docker rm -f >/dev/null 2>&1 || true
  docker network prune -f >/dev/null 2>&1 || true
  docker volume prune -f >/dev/null 2>&1 || true

  log "Se conservan imágenes y build cache reutilizables"
  docker system df || true
}

rc=0
with_runner_cleanup_lease post_job_main || rc=$?

if [[ -n "${DOCKER_HOST:-}" ]]; then
  stop_job_capacity_lease || true
fi

if [[ "$rc" -eq 0 ]]; then
  exit 0
elif [[ "$rc" -eq 75 ]]; then
  log "ADVERTENCIA: mantenimiento del host en curso; se difiere la limpieza post-job"
else
  log "ADVERTENCIA: limpieza post-job falló (rc=$rc); el timer la reintentará"
fi
exit 0
