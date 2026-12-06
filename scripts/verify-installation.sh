#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=cleanup-guards.sh
source "${SCRIPT_DIR}/cleanup-guards.sh"
load_env
load_monitor_env

failures=0

check() {
  local description="$1"
  shift

  if "$@"; then
    printf 'OK    %s\n' "$description"
  else
    printf 'ERROR %s\n' "$description"
    failures=$((failures + 1))
  fi
}

container_is_healthy() {
  local service="$1" cid
  cid="$(compose ps -q "$service")"
  [[ -n "$cid" ]] || return 1
  [[ "$(docker inspect -f '{{.State.Health.Status}}' "$cid")" == "healthy" ]]
}

github_runners_response=""
if [[ -n "${GITHUB_MONITOR_TOKEN:-}" ]]; then
  if [[ "${GITHUB_SCOPE_TYPE:-org}" == "repo" ]]; then
    github_runners_api="https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPOSITORY}/actions/runners?per_page=100"
  else
    github_runners_api="https://api.github.com/orgs/${GITHUB_OWNER}/actions/runners?per_page=100"
  fi

  github_runners_response="$(
    curl -fsS --max-time 15       -H 'Accept: application/vnd.github+json'       -H "Authorization: Bearer ${GITHUB_MONITOR_TOKEN}"       -H "X-GitHub-Api-Version: ${GITHUB_API_VERSION:-2026-03-10}"       "$github_runners_api" 2>/dev/null || true
  )"
fi

github_runner_is_online() {
  local name="$1"
  [[ -n "$github_runners_response" ]] || return 1
  [[ "$(
    jq -r --arg name "$name"       '.runners[]? | select(.name == $name) | .status'       <<<"$github_runners_response" |
      head -n1
  )" == "online" ]]
}

check "Docker host responde" docker info
check "Filesystem CI montado" mountpoint -q "$CI_STORAGE_ROOT"
check "Filesystem CI usa la imagen loop esperada" ci_storage_verified
check "Lock global de cleanup precreado" test -f "$CI_STORAGE_ROOT/.cleanup.lock"
check "fstrim disponible en el host" command -v fstrim
check "Lease global de jobs pesados disponible" test -r "$CI_STORAGE_ROOT/coordination/heavy-jobs.lock"

for index in 01 02 03; do
  runner="runner-${index}"
  dind="docker-ci-${index}"
  name="$(runner_name "$runner")"
  storage="$(runner_storage_dir "$runner")"

  check "${name} registrado localmente" test -f "$storage/.runner"
  check "Contenedor ${runner} healthy" container_is_healthy "$runner"
  check "Temp persistente ${runner}" test -d "$CI_STORAGE_ROOT/cache-${index}/tmp"
  check "flock disponible en ${runner}" compose exec -T "$runner" sh -lc 'command -v flock >/dev/null'
  check "TMPDIR acotado en ${runner}" compose exec -T "$runner" sh -c 'test "$TMPDIR" = /cache/tmp'
  check "Hook pre-job ejecutable en ${runner}" compose exec -T "$runner" test -x /opt/runner-hooks/pre-job.sh
  check "Hook post-job ejecutable en ${runner}" compose exec -T "$runner" test -x /opt/runner-hooks/post-job.sh
  check "Hook capacity lease ejecutable en ${runner}" compose exec -T "$runner" test -x /opt/runner-hooks/job-capacity-lease.sh
  check "Lease global montado en ${runner}" compose exec -T "$runner" test -r /ci-coordination/heavy-jobs.lock
  check "${dind} responde" compose exec -T "$dind" docker info
  check "Docker Compose dentro de ${runner}" compose exec -T "$runner" docker compose version
  check "Salida HTTPS de ${runner} hacia GitHub"     compose exec -T "$runner" curl -fsS --max-time 15 https://api.github.com/zen
  check "Broker de GitHub Actions accesible desde ${runner}"     compose exec -T "$runner" curl -fsS --max-time 15 https://broker.actions.githubusercontent.com/health
done

gate_runner="runner-04"
gate_name="$(runner_name "$gate_runner")"
gate_storage="$(runner_storage_dir "$gate_runner")"
check "${gate_name} registrado localmente" test -f "$gate_storage/.runner"
check "Contenedor ${gate_runner} healthy" container_is_healthy "$gate_runner"
check "Temp persistente ${gate_runner}" test -d "$CI_STORAGE_ROOT/cache-04/tmp"
check "flock disponible en ${gate_runner}" compose exec -T "$gate_runner" sh -lc 'command -v flock >/dev/null'
check "TMPDIR acotado en ${gate_runner}" compose exec -T "$gate_runner" sh -c 'test "$TMPDIR" = /cache/tmp'
check "Hook pre-job ejecutable en ${gate_runner}" compose exec -T "$gate_runner" test -x /opt/runner-hooks/pre-job.sh
check "Hook post-job ejecutable en ${gate_runner}" compose exec -T "$gate_runner" test -x /opt/runner-hooks/post-job.sh
check "Salida HTTPS de ${gate_runner} hacia GitHub" compose exec -T "$gate_runner" curl -fsS --max-time 15 https://api.github.com/zen
check "Broker de GitHub Actions accesible desde ${gate_runner}" compose exec -T "$gate_runner" curl -fsS --max-time 15 https://broker.actions.githubusercontent.com/health

check "Timer watchdog habilitado" systemctl is-enabled --quiet coferlandia-ci-watchdog.timer
check "Timer cleanup habilitado" systemctl is-enabled --quiet coferlandia-ci-cleanup.timer

if [[ -n "${GITHUB_MONITOR_TOKEN:-}" ]]; then
  if jq -e '.runners | arrays' <<<"$github_runners_response" >/dev/null 2>&1; then
    for service in "${RUNNER_SERVICES[@]}"; do
      name="$(runner_name "$service")"
      check "GitHub reporta ${name} online" github_runner_is_online "$name"
    done
  else
    printf 'ERROR No se pudo consultar la API de runners de GitHub\n'
    failures=$((failures + 1))
  fi
else
  printf 'SKIP  Estado remoto en GitHub: GITHUB_MONITOR_TOKEN no disponible\n'
fi

check "Salida HTTPS del host hacia Telegram"   curl -sS -o /dev/null --max-time 15 https://api.telegram.org

if (( failures > 0 )); then
  printf '\nFallaron %s comprobaciones.\n' "$failures"
  exit 1
fi

printf '\nInstalación de tres runners pesados + un runner Gate verificada localmente y en los controles remotos disponibles.\n'
