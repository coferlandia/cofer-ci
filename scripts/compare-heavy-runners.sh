#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

HEAVY_RUNNERS=(runner-01 runner-02 runner-03)
HEAVY_DINDS=(docker-ci-01 docker-ci-02 docker-ci-03)
MAX_RELATIVE_RATIO=1.50
CONTROL_TIMEOUT_SECONDS=10
IO_PROBE_TIMEOUT_SECONDS=5
POSTGRES_READY_TIMEOUT_SECONDS=20
POSTGRES_PROBE_TIMEOUT_SECONDS=20
POSTGRES_IMAGE="pgvector/pgvector:pg16"
POSTGRES_ENABLED=true

usage() {
  cat <<'USAGE'
Uso:
  sudo bash scripts/compare-heavy-runners.sh [opciones]

Compara los tres heavy runners sólo cuando están idle y bajo sus leases.

Opciones:
  --max-ratio R           ratio máximo contra el peer más rápido (default: 1.50)
  --postgres-image IMAGE  imagen ya cacheada (default: pgvector/pgvector:pg16)
  --skip-postgres         omitir el microprobe PostgreSQL
  -h, --help              ayuda

Salida:
  0 = paridad OK
  2 = config drift o runner materialmente más lento
  3 = comparación incompleta/no segura (busy, unhealthy, imagen ausente, etc.)
USAGE
}

relative_status() {
  awk -v baseline="$1" -v observed="$2" -v ratio="$3" '
    BEGIN {
      if (baseline <= 0 || ratio <= 1) print "UNKNOWN"
      else if (observed > baseline * ratio) print "SLOW"
      else print "OK"
    }'
}

relative_ratio() {
  awk -v baseline="$1" -v observed="$2" '
    BEGIN { if (baseline <= 0) print "n/a"; else printf "%.2f", observed / baseline }'
}

parse_args() {
  while (( $# )); do
    case "$1" in
      --max-ratio)
        awk -v ratio="${2:-0}" 'BEGIN { exit !(ratio > 1) }' || return 3
        MAX_RELATIVE_RATIO="$2"; shift 2 ;;
      --postgres-image)
        [[ -n "${2:-}" ]] || return 3
        POSTGRES_IMAGE="$2"; shift 2 ;;
      --skip-postgres)
        POSTGRES_ENABLED=false; shift ;;
      -h|--help)
        usage; return 10 ;;
      *)
        printf 'Opción desconocida: %s\n' "$1" >&2
        return 3 ;;
    esac
  done
}

load_runtime() {
  # shellcheck source=common.sh
  source "${SCRIPT_DIR}/common.sh"
  # shellcheck source=cleanup-guards.sh
  source "${SCRIPT_DIR}/cleanup-guards.sh"
  load_env
}

compose_timeout() {
  local seconds="$1"
  shift
  timeout "$seconds" docker compose --project-directory "$PROJECT_DIR" --env-file "$ENV_FILE" "$@"
}

all_heavy_runners_idle() {
  local runner state
  for runner in "${HEAVY_RUNNERS[@]}"; do
    state="$(runner_activity "$runner")"
    printf '%-12s activity=%s\n' "$runner" "$state"
    [[ "$state" == idle ]] || return 1
  done
}

with_all_heavy_runner_leases() {
  with_runner_lease runner-01 \
    with_runner_lease runner-02 \
    with_runner_lease runner-03 \
    "$@"
}

service_signature() {
  local cid
  cid="$(compose ps -q "$1" 2>/dev/null || true)"
  [[ -n "$cid" ]] || return 1
  docker inspect -f '{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}|{{.HostConfig.NanoCpus}}|{{.HostConfig.Memory}}|{{.HostConfig.MemoryReservation}}|{{.HostConfig.PidsLimit}}|{{.HostConfig.ShmSize}}' "$cid"
}

check_peer_config() {
  local group service signature expected="" drift=0
  local -a services=()
  for group in runner dind; do
    expected=""
    if [[ "$group" == runner ]]; then
      services=("${HEAVY_RUNNERS[@]}")
    else
      services=("${HEAVY_DINDS[@]}")
    fi
    for service in "${services[@]}"; do
      signature="$(service_signature "$service")" || return 3
      printf '%-12s signature=%s\n' "$service" "$signature"
      [[ "$signature" == running\|healthy\|* ]] || return 3
      if [[ -z "$expected" ]]; then
        expected="$signature"
      elif [[ "$signature" != "$expected" ]]; then
        drift=1
      fi
    done
  done
  (( drift == 0 )) || {
    printf 'RESULT static_parity=CONFIG_DRIFT\n' >&2
    return 2
  }
  printf 'RESULT static_parity=OK\n'
}

check_dind() {
  local dind
  for dind in "${HEAVY_DINDS[@]}"; do
    compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$dind" docker info >/dev/null 2>&1 || {
      printf 'ERROR %s: Docker CI no responde\n' "$dind" >&2
      return 3
    }
  done
}

print_context() {
  local service
  printf '\n========== HOST =========='
  printf '\nloadavg='; cat /proc/loadavg
  free -h || true
  df -h "$CI_STORAGE_ROOT" || true

  printf '\n========== CGROUPS =========='
  printf '\n'
  for service in "${HEAVY_RUNNERS[@]}" "${HEAVY_DINDS[@]}"; do
    printf -- '--- %s ---\n' "$service"
    compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$service" sh -lc '
      printf "cpu.max="; cat /sys/fs/cgroup/cpu.max
      cat /sys/fs/cgroup/cpu.stat
      printf "memory.current="; cat /sys/fs/cgroup/memory.current
      printf "memory.max="; cat /sys/fs/cgroup/memory.max
      printf "memory.events="; tr "\n" " " < /sys/fs/cgroup/memory.events; printf "\n"
    ' || true
  done
}

io_probe_ms() {
  local runner="$1" index="${1##*-}" file
  file="/cache/tmp/.coferlandia-parity-${index}-$$"

  if compose_timeout "$IO_PROBE_TIMEOUT_SECONDS" exec -T "$runner" bash -s -- "$file" <<'PROBE'
set -Eeuo pipefail
file="$1"
trap 'rm -f "$file"' EXIT
start=$(date +%s%N)
dd if=/dev/zero of="$file" bs=1M count=32 conv=fsync status=none
finish=$(date +%s%N)
echo $(((finish - start) / 1000000))
PROBE
  then
    return 0
  fi

  compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" rm -f "$file" >/dev/null 2>&1 || true
  return 1
}

postgres_image_id() {
  local runner="$1"
  compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" --format '{{.Id}}' 2>/dev/null |
    tail -n1
}

check_postgres_image() {
  local runner id expected=""
  [[ "$POSTGRES_ENABLED" == true ]] || return 0
  for runner in "${HEAVY_RUNNERS[@]}"; do
    compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" >/dev/null 2>&1 || {
      printf 'ERROR %s no tiene cacheada %s; el probe no descarga imágenes durante la medición\n' "$runner" "$POSTGRES_IMAGE" >&2
      return 3
    }
    id="$(postgres_image_id "$runner")"
    printf '%-12s postgres_image_id=%s\n' "$runner" "$id"
    if [[ -z "$expected" ]]; then
      expected="$id"
    elif [[ "$id" != "$expected" ]]; then
      printf 'RESULT postgres_image=IMAGE_DRIFT\n' >&2
      return 2
    fi
  done
}

postgres_probe_cleanup() {
  local runner="$1" name="$2"
  compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" docker rm -f "$name" >/dev/null 2>&1 || true
}

postgres_probe_ms() {
  local runner="$1" index="${1##*-}" name ms
  name="coferlandia-parity-pg-${index}-$$"

  if ! compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" \
    docker run -d --rm --name "$name" \
      -e POSTGRES_DB=probe \
      -e POSTGRES_USER=probe \
      -e POSTGRES_PASSWORD=probe \
      "$POSTGRES_IMAGE" >/dev/null; then
    postgres_probe_cleanup "$runner" "$name"
    return 1
  fi

  if ! compose_timeout "$POSTGRES_READY_TIMEOUT_SECONDS" exec -T "$runner" bash -s -- "$name" <<'READY'
set -Eeuo pipefail
name="$1"
marker='PostgreSQL init process complete; ready for start up.'

for _ in $(seq 1 80); do
  if docker logs "$name" 2>&1 | grep -F "$marker" >/dev/null; then
    break
  fi
  sleep 0.25
done

docker logs "$name" 2>&1 | grep -F "$marker" >/dev/null

stable=0
for _ in $(seq 1 20); do
  if docker exec "$name" pg_isready -U probe -d probe >/dev/null 2>&1; then
    stable=$((stable + 1))
    if (( stable >= 2 )); then
      exit 0
    fi
  else
    stable=0
  fi
  sleep 0.25
done

exit 1
READY
  then
    postgres_probe_cleanup "$runner" "$name"
    return 1
  fi

  if ms="$(compose_timeout "$POSTGRES_PROBE_TIMEOUT_SECONDS" exec -T "$runner" bash -s -- "$name" <<'PROBE'
set -Eeuo pipefail
name="$1"

start=$(date +%s%N)
docker exec -i "$name" psql -v ON_ERROR_STOP=1 -U probe -d probe -q <<'SQL'
CREATE TABLE probe_data AS
SELECT g AS id, md5(g::text) AS payload
FROM generate_series(1, 100000) AS g;
CREATE INDEX probe_data_id_idx ON probe_data(id);
ANALYZE probe_data;
SQL

for _ in 1 2 3 4 5; do
  docker exec "$name" psql -v ON_ERROR_STOP=1 -U probe -d probe -Atq \
    -c "SELECT count(*), min(payload), max(payload) FROM probe_data WHERE id BETWEEN 10000 AND 90000" \
    >/dev/null
done
finish=$(date +%s%N)
echo $(((finish - start) / 1000000))
PROBE
)"; then
    postgres_probe_cleanup "$runner" "$name"
    printf '%s\n' "$ms"
    return 0
  fi

  postgres_probe_cleanup "$runner" "$name"
  return 1
}

fastest() {
  printf '%s\n' "$@" | sort -n | head -n1
}

compare_metric() {
  local metric="$1" baseline="$2" runner observed status failures=0
  shift 2
  for runner in "${HEAVY_RUNNERS[@]}"; do
    observed="$1"; shift
    status="$(relative_status "$baseline" "$observed" "$MAX_RELATIVE_RATIO")"
    printf 'metric=%-10s runner=%-9s observed_ms=%-6s fastest_ms=%-6s ratio=%-5s status=%s\n' \
      "$metric" "$runner" "$observed" "$baseline" "$(relative_ratio "$baseline" "$observed")" "$status"
    [[ "$status" == OK ]] || failures=1
  done
  (( failures == 0 ))
}

run_comparison() {
  local runner ms failures=0
  local -A io_result=() pg_result=()
  local io_fast pg_fast

  all_heavy_runners_idle || return 3
  check_peer_config || return $?
  check_dind || return $?
  check_postgres_image || return $?
  print_context

  printf '\n========== PROBES =========='
  printf '\n'
  for runner in "${HEAVY_RUNNERS[@]}"; do
    if ! ms="$(io_probe_ms "$runner")"; then
      printf 'ERROR %s: storage probe excedió/falló dentro del límite\n' "$runner" >&2
      return 3
    fi
    io_result["$runner"]="$ms"

    if [[ "$POSTGRES_ENABLED" == true ]]; then
      if ! ms="$(postgres_probe_ms "$runner")"; then
        printf 'ERROR %s: PostgreSQL probe excedió/falló dentro del límite\n' "$runner" >&2
        return 3
      fi
      pg_result["$runner"]="$ms"
    fi

    printf 'runner=%s io_ms=%s' "$runner" "${io_result["$runner"]}"
    [[ "$POSTGRES_ENABLED" == true ]] && printf ' postgres_ms=%s' "${pg_result["$runner"]}"
    printf '\n'
  done

  printf '\n========== RELATIVE PARITY =========='
  printf '\nmax_ratio=%s\n' "$MAX_RELATIVE_RATIO"
  io_fast="$(fastest "${io_result[runner-01]}" "${io_result[runner-02]}" "${io_result[runner-03]}")"
  compare_metric io "$io_fast" "${io_result[runner-01]}" "${io_result[runner-02]}" "${io_result[runner-03]}" || failures=1

  if [[ "$POSTGRES_ENABLED" == true ]]; then
    pg_fast="$(fastest "${pg_result[runner-01]}" "${pg_result[runner-02]}" "${pg_result[runner-03]}")"
    compare_metric postgres "$pg_fast" "${pg_result[runner-01]}" "${pg_result[runner-02]}" "${pg_result[runner-03]}" || failures=1
  fi

  print_context

  if (( failures )); then
    printf '\nRESULT heavy_runner_parity=SLOW\n' >&2
    return 2
  fi
  printf '\nRESULT heavy_runner_parity=OK\n'
}

main() {
  local rc
  parse_args "$@" || {
    rc=$?
    [[ "$rc" -eq 10 ]] && return 0
    usage >&2
    return 3
  }

  load_runtime
  require_command docker
  require_command awk
  require_command sort
  require_command flock
  require_command timeout

  docker info >/dev/null 2>&1 || {
    printf 'ERROR Docker host no responde\n' >&2
    return 3
  }

  printf 'Coferlandia CI heavy-runner parity check\n'
  printf 'max_ratio=%s postgres=%s\n' "$MAX_RELATIVE_RATIO" \
    "$([[ "$POSTGRES_ENABLED" == true ]] && printf '%s' "$POSTGRES_IMAGE" || printf 'SKIP')"

  all_heavy_runners_idle || {
    printf 'ERROR comparación cancelada: runner busy/unknown\n' >&2
    return 3
  }

  set +e
  with_all_heavy_runner_leases run_comparison
  rc=$?
  set -e

  case "$rc" in
    0|2|3) return "$rc" ;;
    74) printf 'ERROR filesystem CI no verificado\n' >&2; return 3 ;;
    75) printf 'ERROR lease ocupado; hay actividad concurrente\n' >&2; return 3 ;;
    *) printf 'ERROR comparación falló rc=%s\n' "$rc" >&2; return 3 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
