#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

HEAVY_RUNNERS=(runner-01 runner-02 runner-03)
HEAVY_DINDS=(docker-ci-01 docker-ci-02 docker-ci-03)
SAMPLES=1
MAX_RELATIVE_RATIO=1.50
CONTROL_TIMEOUT_SECONDS=10
IO_PROBE_TIMEOUT_SECONDS=5
POSTGRES_PROBE_TIMEOUT_SECONDS=20
POSTGRES_IMAGE="pgvector/pgvector:pg16"
POSTGRES_ENABLED=true

usage() {
  cat <<'USAGE'
Uso:
  sudo bash scripts/compare-heavy-runners.sh [opciones]

Compara los tres heavy runners sólo cuando están idle y bajo sus leases.

Opciones:
  --samples N             muestras por runner (default: 3)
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

median_ms() {
  (( $# > 0 )) || return 1
  printf '%s\n' "$@" | sort -n | awk '
    { value[NR] = $1 }
    END {
      if (NR % 2) print value[(NR + 1) / 2]
      else printf "%.0f\n", (value[NR / 2] + value[NR / 2 + 1]) / 2
    }'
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
      --samples)
        [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || return 3
        SAMPLES="$2"; shift 2 ;;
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
    timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$dind" docker info >/dev/null 2>&1 || {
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
    timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$service" sh -lc '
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
  file="/cache/tmp/.coferlandia-parity-${index}-$"

  if timeout "$IO_PROBE_TIMEOUT_SECONDS" compose exec -T "$runner" sh -s -- "$file" <<'PROBE'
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

  timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$runner" rm -f "$file" >/dev/null 2>&1 || true
  return 1
}

postgres_image_id() {
  local runner="$1"
  timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" --format '{{.Id}}' 2>/dev/null |
    tail -n1
}

check_postgres_image() {
  local runner id expected=""
  [[ "$POSTGRES_ENABLED" == true ]] || return 0
  for runner in "${HEAVY_RUNNERS[@]}"; do
    timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" >/dev/null 2>&1 || {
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

postgres_probe_ms() {
  local runner="$1" index="${1##*-}" name
  name="coferlandia-parity-pg-${index}-$"

  if timeout "$POSTGRES_PROBE_TIMEOUT_SECONDS" compose exec -T "$runner" sh -s -- "$POSTGRES_IMAGE" "$name" <<'PROBE'
set -Eeuo pipefail
image="$1"
name="$2"
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --rm --name "$name" \
  -e POSTGRES_DB=probe \
  -e POSTGRES_USER=probe \
  -e POSTGRES_PASSWORD=probe \
  "$image" >/dev/null

ready=false
for _ in $(seq 1 60); do
  if docker exec "$name" pg_isready -U probe -d probe >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 0.25
done
[[ "$ready" == true ]]

start=$(date +%s%N)
docker exec "$name" psql -v ON_ERROR_STOP=1 -U probe -d probe -q <<'SQL'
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
  then
    return 0
  fi

  timeout "$CONTROL_TIMEOUT_SECONDS" compose exec -T "$runner" docker rm -f "$name" >/dev/null 2>&1 || true
  return 1
}

fastest() {
  printf '%s\n' "$@" | sort -n | head -n1
}

compare_metric() {
  local metric="$1" baseline="$2" runner observed status
  shift 2
  for runner in "${HEAVY_RUNNERS[@]}"; do
    observed="$1"; shift
    status="$(relative_status "$baseline" "$observed" "$MAX_RELATIVE_RATIO")"
    printf 'metric=%-10s runner=%-9s median_ms=%-6s fastest_ms=%-6s ratio=%-5s status=%s\n' \
      "$metric" "$runner" "$observed" "$baseline" "$(relative_ratio "$baseline" "$observed")" "$status"
    [[ "$status" == OK ]] || return 2
  done
}

run_comparison() {
  local round offset slot runner ms failures=0
  local -A io_samples=() pg_samples=() io_median=() pg_median=()
  local -a values
  local io_fast pg_fast

  all_heavy_runners_idle || return 3
  check_peer_config || return $?
  check_dind || return $?
  check_postgres_image || return $?
  print_context

  printf '\n========== PROBES =========='
  printf '\n'
  for ((round=0; round<SAMPLES; round++)); do
    for offset in 0 1 2; do
      slot=$(((round + offset) % 3))
      runner="${HEAVY_RUNNERS[$slot]}"

      if ! ms="$(io_probe_ms "$runner")"; then
        printf 'ERROR %s: storage probe excedió/falló dentro del límite\n' "$runner" >&2
        return 3
      fi
      io_samples["$runner"]+=" $ms"

      if [[ "$POSTGRES_ENABLED" == true ]]; then
        if ! ms="$(postgres_probe_ms "$runner")"; then
          printf 'ERROR %s: PostgreSQL probe excedió/falló dentro del límite\n' "$runner" >&2
          return 3
        fi
        pg_samples["$runner"]+=" $ms"
      fi
      printf 'sample=%s runner=%s io_ms=%s' "$((round + 1))" "$runner" "${io_samples["$runner"]##* }"
      [[ "$POSTGRES_ENABLED" == true ]] && printf ' postgres_ms=%s' "${pg_samples["$runner"]##* }"
      printf '\n'
    done
  done

  for runner in "${HEAVY_RUNNERS[@]}"; do
    read -r -a values <<< "${io_samples["$runner"]}"
    io_median["$runner"]="$(median_ms "${values[@]}")"
    if [[ "$POSTGRES_ENABLED" == true ]]; then
      read -r -a values <<< "${pg_samples["$runner"]}"
      pg_median["$runner"]="$(median_ms "${values[@]}")"
    fi
  done

  printf '\n========== RELATIVE PARITY =========='
  printf '\nmax_ratio=%s\n' "$MAX_RELATIVE_RATIO"
  io_fast="$(fastest "${io_median[runner-01]}" "${io_median[runner-02]}" "${io_median[runner-03]}")"
  compare_metric io "$io_fast" "${io_median[runner-01]}" "${io_median[runner-02]}" "${io_median[runner-03]}" || failures=1

  if [[ "$POSTGRES_ENABLED" == true ]]; then
    pg_fast="$(fastest "${pg_median[runner-01]}" "${pg_median[runner-02]}" "${pg_median[runner-03]}")"
    compare_metric postgres "$pg_fast" "${pg_median[runner-01]}" "${pg_median[runner-02]}" "${pg_median[runner-03]}" || failures=1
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
  printf 'samples=%s max_ratio=%s postgres=%s\n' "$SAMPLES" "$MAX_RELATIVE_RATIO" \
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
