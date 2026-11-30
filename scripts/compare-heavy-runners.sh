#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

HEAVY_RUNNERS=(runner-01 runner-02 runner-03)
HEAVY_DINDS=(docker-ci-01 docker-ci-02 docker-ci-03)
SAMPLES=3
MAX_RELATIVE_RATIO=1.50
POSTGRES_IMAGE="pgvector/pgvector:pg16"
POSTGRES_ENABLED=true
CPU_BYTES=$((64 * 1024 * 1024))
IO_MIB=32
POSTGRES_ROWS=100000
POSTGRES_QUERY_ROUNDS=5

usage() {
  cat <<'USAGE'
Uso:
  sudo ./scripts/compare-heavy-runners.sh [opciones]

Compara los tres runners pesados cuando están idle y bajo lease compartido.

Opciones:
  --samples N             muestras intercaladas por runner (default: 3)
  --max-ratio R           máximo relativo contra el runner más rápido (default: 1.50)
  --postgres-image IMAGE  imagen ya cacheada a usar (default: pgvector/pgvector:pg16)
  --skip-postgres         omitir el microprobe PostgreSQL
  -h, --help              mostrar esta ayuda

Códigos de salida:
  0  paridad dentro del umbral
  2  deriva de configuración o runner materialmente más lento
  3  comparación no ejecutable de forma segura/completa
USAGE
}

median_ms() {
  (( $# > 0 )) || return 1
  printf '%s\n' "$@" |
    sort -n |
    awk '
      { values[NR] = $1 }
      END {
        if (NR == 0) exit 1
        if (NR % 2 == 1) {
          print values[(NR + 1) / 2]
        } else {
          printf "%.0f\n", (values[NR / 2] + values[NR / 2 + 1]) / 2
        }
      }
    '
}

relative_status() {
  local baseline="$1" observed="$2" ratio="$3"
  awk -v baseline="$baseline" -v observed="$observed" -v ratio="$ratio" '
    BEGIN {
      if (baseline <= 0 || observed < 0 || ratio <= 1) {
        print "UNKNOWN"
      } else if (observed > baseline * ratio) {
        print "SLOW"
      } else {
        print "OK"
      }
    }
  '
}

relative_ratio() {
  local baseline="$1" observed="$2"
  awk -v baseline="$baseline" -v observed="$observed" '
    BEGIN {
      if (baseline <= 0) {
        print "n/a"
      } else {
        printf "%.2f", observed / baseline
      }
    }
  '
}

validate_positive_int() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

validate_ratio() {
  awk -v ratio="$1" 'BEGIN { exit !(ratio > 1.0) }'
}

parse_args() {
  while (( $# > 0 )); do
    case "$1" in
      --samples)
        (( $# >= 2 )) || { printf 'Falta valor para --samples\n' >&2; return 1; }
        validate_positive_int "$2" || { printf 'Valor inválido para --samples: %s\n' "$2" >&2; return 1; }
        SAMPLES="$2"
        shift 2
        ;;
      --max-ratio)
        (( $# >= 2 )) || { printf 'Falta valor para --max-ratio\n' >&2; return 1; }
        validate_ratio "$2" || { printf 'Valor inválido para --max-ratio: %s\n' "$2" >&2; return 1; }
        MAX_RELATIVE_RATIO="$2"
        shift 2
        ;;
      --postgres-image)
        (( $# >= 2 )) || { printf 'Falta valor para --postgres-image\n' >&2; return 1; }
        [[ -n "$2" ]] || { printf 'Imagen PostgreSQL vacía\n' >&2; return 1; }
        POSTGRES_IMAGE="$2"
        shift 2
        ;;
      --skip-postgres)
        POSTGRES_ENABLED=false
        shift
        ;;
      -h|--help)
        usage
        return 2
        ;;
      *)
        printf 'Opción desconocida: %s\n' "$1" >&2
        return 1
        ;;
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

container_signature() {
  local service="$1" cid
  cid="$(compose ps -q "$service" 2>/dev/null || true)"
  [[ -n "$cid" ]] || return 1
  docker inspect -f '{{.HostConfig.NanoCpus}}|{{.HostConfig.Memory}}|{{.HostConfig.MemoryReservation}}|{{.HostConfig.PidsLimit}}|{{.HostConfig.ShmSize}}' "$cid"
}

container_health_ready() {
  local service="$1" cid running health
  cid="$(compose ps -q "$service" 2>/dev/null || true)"
  [[ -n "$cid" ]] || return 1
  running="$(docker inspect -f '{{.State.Running}}' "$cid" 2>/dev/null || true)"
  health="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}' "$cid" 2>/dev/null || true)"
  [[ "$running" == true && "$health" == healthy ]]
}

cgroup_cpu_value() {
  local service="$1" key="$2"
  compose exec -T "$service" sh -lc "awk '\\$1 == \"$key\" { print \\$2 }' /sys/fs/cgroup/cpu.stat" 2>/dev/null |
    tail -n1
}

cgroup_summary() {
  local service="$1"
  compose exec -T "$service" sh -lc '
    printf "cpu.max="; cat /sys/fs/cgroup/cpu.max
    printf "memory.current="; cat /sys/fs/cgroup/memory.current
    printf "memory.max="; cat /sys/fs/cgroup/memory.max
    printf "memory.events="; tr "\n" " " < /sys/fs/cgroup/memory.events; printf "\n"
  ' 2>/dev/null
}

runner_cpu_probe_ms() {
  local runner="$1"
  compose exec -T "$runner" sh -lc "
    start=\$(date +%s%N)
    head -c $CPU_BYTES /dev/zero | sha256sum >/dev/null
    finish=\$(date +%s%N)
    echo \$(((finish - start) / 1000000))
  "
}

runner_io_probe_ms() {
  local runner="$1"
  compose exec -T "$runner" sh -lc "
    probe=/cache/tmp/.coferlandia-heavy-runner-probe-\$$
    trap 'rm -f \"\$probe\"' EXIT
    start=\$(date +%s%N)
    dd if=/dev/zero of=\$probe bs=1M count=$IO_MIB conv=fsync status=none
    finish=\$(date +%s%N)
    echo \$(((finish - start) / 1000000))
  "
}

docker_probe_ms() {
  local runner="$1"
  compose exec -T "$runner" sh -lc '
    start=$(date +%s%N)
    docker info --format "{{.ServerVersion}}" >/dev/null
    finish=$(date +%s%N)
    echo $(((finish - start) / 1000000))
  '
}

postgres_image_id() {
  local runner="$1"
  compose exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" --format '{{.Id}}' 2>/dev/null |
    tail -n1
}

postgres_image_available() {
  local runner="$1"
  compose exec -T "$runner" docker image inspect "$POSTGRES_IMAGE" >/dev/null 2>&1
}

postgres_probe_ms() {
  local runner="$1" index name
  index="${runner##*-}"
  name="coferlandia-heavy-runner-pg-${index}-$$"

  compose exec -T "$runner" sh -s -- "$name" "$POSTGRES_IMAGE" "$POSTGRES_ROWS" "$POSTGRES_QUERY_ROUNDS" <<'PROBE'
set -Eeuo pipefail
name="$1"
image="$2"
rows="$3"
rounds="$4"

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker rm -f "$name" >/dev/null 2>&1 || true
docker run -d --rm --name "$name" \
  -e POSTGRES_DB=coferlandia_probe \
  -e POSTGRES_USER=coferlandia \
  -e POSTGRES_PASSWORD=coferlandia \
  "$image" >/dev/null

ready=false
for _ in $(seq 1 60); do
  if docker exec "$name" pg_isready -U coferlandia -d coferlandia_probe >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 0.25
done
[[ "$ready" == true ]] || { docker logs "$name" >&2 || true; exit 1; }

docker exec "$name" psql -v ON_ERROR_STOP=1 -U coferlandia -d coferlandia_probe -q <<SQL
CREATE TABLE probe_data AS
SELECT g AS id, md5(g::text) AS payload
FROM generate_series(1, 100000) AS g;
CREATE INDEX probe_data_id_idx ON probe_data(id);
ANALYZE probe_data;
SQL

start=$(date +%s%N)
for _ in $(seq 1 "$rounds"); do
  docker exec "$name" psql -v ON_ERROR_STOP=1 -U coferlandia -d coferlandia_probe -Atq \
    -c "SELECT count(*), min(payload), max(payload) FROM probe_data WHERE id BETWEEN 10000 AND $rows;" \
    >/dev/null
done
finish=$(date +%s%N)
echo $(((finish - start) / 1000000))
PROBE
}

fastest_value() {
  local value fastest=""
  for value in "$@"; do
    if [[ -z "$fastest" ]] || (( value < fastest )); then
      fastest="$value"
    fi
  done
  printf '%s\n' "$fastest"
}

print_host_context() {
  printf '\n========== HOST CONTEXT =========='
  printf '\nloadavg='
  cat /proc/loadavg 2>/dev/null || printf 'n/a\n'
  free -h 2>/dev/null || true
  df -h "$CI_STORAGE_ROOT" 2>/dev/null || true
}

verify_static_parity() {
  local index service signature expected="" drift=0

  printf '\n========== DECLARED/RUNTIME LIMIT PARITY =========='
  printf '\n'
  for index in 0 1 2; do
    service="${HEAVY_RUNNERS[$index]}"
    signature="$(container_signature "$service")" || return 3
    printf '%-12s limits=%s\n' "$service" "$signature"
    if [[ -z "$expected" ]]; then
      expected="$signature"
    elif [[ "$signature" != "$expected" ]]; then
      drift=1
    fi
  done

  expected=""
  for index in 0 1 2; do
    service="${HEAVY_DINDS[$index]}"
    signature="$(container_signature "$service")" || return 3
    printf '%-12s limits=%s\n' "$service" "$signature"
    if [[ -z "$expected" ]]; then
      expected="$signature"
    elif [[ "$signature" != "$expected" ]]; then
      drift=1
    fi
  done

  if (( drift > 0 )); then
    printf 'RESULT static_parity=CONFIG_DRIFT\n' >&2
    return 2
  fi
  printf 'RESULT static_parity=OK\n'
}

verify_services_ready() {
  local service
  for service in "${HEAVY_RUNNERS[@]}" "${HEAVY_DINDS[@]}"; do
    if ! container_health_ready "$service"; then
      printf 'ERROR %s no está running+healthy\n' "$service" >&2
      return 3
    fi
  done
  for service in "${HEAVY_DINDS[@]}"; do
    compose exec -T "$service" docker info >/dev/null 2>&1 || {
      printf 'ERROR %s no responde a docker info\n' "$service" >&2
      return 3
    }
  done
}

verify_postgres_image_parity() {
  local runner id expected=""
  [[ "$POSTGRES_ENABLED" == true ]] || return 0

  for runner in "${HEAVY_RUNNERS[@]}"; do
    if ! postgres_image_available "$runner"; then
      printf 'ERROR %s no tiene cacheada %s; no se hará pull durante el probe\n' "$runner" "$POSTGRES_IMAGE" >&2
      return 3
    fi
    id="$(postgres_image_id "$runner")"
    printf '%-12s postgres_image=%s id=%s\n' "$runner" "$POSTGRES_IMAGE" "$id"
    if [[ -z "$expected" ]]; then
      expected="$id"
    elif [[ "$id" != "$expected" ]]; then
      printf 'RESULT postgres_image=IMAGE_DRIFT\n' >&2
      return 2
    fi
  done
  printf 'RESULT postgres_image=OK\n'
}

print_cgroup_evidence() {
  local service
  printf '\n========== CGROUP SNAPSHOT =========='
  printf '\n'
  for service in "${HEAVY_RUNNERS[@]}" "${HEAVY_DINDS[@]}"; do
    printf -- '--- %s ---\n' "$service"
    cgroup_summary "$service" || true
  done
}

print_throttle_deltas() {
  local service key index before after delta
  local -n before_ref=$1
  printf '\n========== CPU THROTTLING DELTA =========='
  printf '\n'
  index=0
  for service in "${HEAVY_RUNNERS[@]}" "${HEAVY_DINDS[@]}"; do
    for key in nr_throttled throttled_usec; do
      before="${before_ref["$service:$key"]:-0}"
      after="$(cgroup_cpu_value "$service" "$key")"
      after="${after:-0}"
      delta=$((after - before))
      printf '%-12s %-15s before=%s after=%s delta=%s\n' "$service" "$key" "$before" "$after" "$delta"
    done
    index=$((index + 1))
  done
}

run_comparison() {
  local runner service key round offset slot ms
  local static_rc image_rc
  local -A before_cpu=()
  local -A cpu_samples=()
  local -A io_samples=()
  local -A docker_samples=()
  local -A pg_samples=()
  local -A cpu_median=()
  local -A io_median=()
  local -A docker_median=()
  local -A pg_median=()
  local cpu_fast io_fast docker_fast pg_fast
  local status ratio failures=0

  all_heavy_runners_idle || {
    printf 'ERROR todos los runners pesados deben estar idle durante la comparación\n' >&2
    return 3
  }

  verify_services_ready || return $?

  set +e
  verify_static_parity
  static_rc=$?
  set -e
  (( static_rc == 0 )) || return "$static_rc"

  set +e
  verify_postgres_image_parity
  image_rc=$?
  set -e
  (( image_rc == 0 )) || return "$image_rc"

  print_host_context
  print_cgroup_evidence

  for service in "${HEAVY_RUNNERS[@]}" "${HEAVY_DINDS[@]}"; do
    for key in nr_throttled throttled_usec; do
      before_cpu["$service:$key"]="$(cgroup_cpu_value "$service" "$key")"
      before_cpu["$service:$key"]="${before_cpu["$service:$key"]:-0}"
    done
  done

  printf '\n========== INTERLEAVED PROBES =========='
  printf '\n'
  for ((round=0; round<SAMPLES; round++)); do
    for offset in 0 1 2; do
      slot=$(((round + offset) % 3))
      runner="${HEAVY_RUNNERS[$slot]}"

      ms="$(runner_cpu_probe_ms "$runner")"
      cpu_samples["$runner"]+=" $ms"

      ms="$(runner_io_probe_ms "$runner")"
      io_samples["$runner"]+=" $ms"

      ms="$(docker_probe_ms "$runner")"
      docker_samples["$runner"]+=" $ms"

      if [[ "$POSTGRES_ENABLED" == true ]]; then
        ms="$(postgres_probe_ms "$runner")"
        pg_samples["$runner"]+=" $ms"
      fi

      printf 'sample=%d runner=%s cpu_ms=%s io_ms=%s docker_ms=%s' \
        "$((round + 1))" "$runner" \
        "${cpu_samples["$runner"]##* }" "${io_samples["$runner"]##* }" "${docker_samples["$runner"]##* }"
      if [[ "$POSTGRES_ENABLED" == true ]]; then
        printf ' postgres_ms=%s' "${pg_samples["$runner"]##* }"
      fi
      printf '\n'
    done
  done

  for runner in "${HEAVY_RUNNERS[@]}"; do
    read -r -a values <<< "${cpu_samples["$runner"]}"
    cpu_median["$runner"]="$(median_ms "${values[@]}")"
    read -r -a values <<< "${io_samples["$runner"]}"
    io_median["$runner"]="$(median_ms "${values[@]}")"
    read -r -a values <<< "${docker_samples["$runner"]}"
    docker_median["$runner"]="$(median_ms "${values[@]}")"
    if [[ "$POSTGRES_ENABLED" == true ]]; then
      read -r -a values <<< "${pg_samples["$runner"]}"
      pg_median["$runner"]="$(median_ms "${values[@]}")"
    fi
  done

  cpu_fast="$(fastest_value "${cpu_median[runner-01]}" "${cpu_median[runner-02]}" "${cpu_median[runner-03]}")"
  io_fast="$(fastest_value "${io_median[runner-01]}" "${io_median[runner-02]}" "${io_median[runner-03]}")"
  docker_fast="$(fastest_value "${docker_median[runner-01]}" "${docker_median[runner-02]}" "${docker_median[runner-03]}")"
  if [[ "$POSTGRES_ENABLED" == true ]]; then
    pg_fast="$(fastest_value "${pg_median[runner-01]}" "${pg_median[runner-02]}" "${pg_median[runner-03]}")"
  fi

  printf '\n========== RELATIVE PARITY =========='
  printf '\nthreshold=%sx fastest peer\n' "$MAX_RELATIVE_RATIO"
  for runner in "${HEAVY_RUNNERS[@]}"; do
    for key in cpu io docker; do
      case "$key" in
        cpu) ms="${cpu_median[$runner]}"; baseline="$cpu_fast" ;;
        io) ms="${io_median[$runner]}"; baseline="$io_fast" ;;
        docker) ms="${docker_median[$runner]}"; baseline="$docker_fast" ;;
      esac
      status="$(relative_status "$baseline" "$ms" "$MAX_RELATIVE_RATIO")"
      ratio="$(relative_ratio "$baseline" "$ms")"
      printf 'metric=%-8s runner=%-9s median_ms=%-7s fastest_ms=%-7s ratio=%-5s status=%s\n' \
        "$key" "$runner" "$ms" "$baseline" "$ratio" "$status"
      [[ "$status" == OK ]] || failures=$((failures + 1))
    done

    if [[ "$POSTGRES_ENABLED" == true ]]; then
      ms="${pg_median[$runner]}"
      status="$(relative_status "$pg_fast" "$ms" "$MAX_RELATIVE_RATIO")"
      ratio="$(relative_ratio "$pg_fast" "$ms")"
      printf 'metric=%-8s runner=%-9s median_ms=%-7s fastest_ms=%-7s ratio=%-5s status=%s\n' \
        postgres "$runner" "$ms" "$pg_fast" "$ratio" "$status"
      [[ "$status" == OK ]] || failures=$((failures + 1))
    fi
  done

  print_throttle_deltas before_cpu
  print_cgroup_evidence

  if (( failures > 0 )); then
    printf '\nRESULT heavy_runner_parity=SLOW failures=%s\n' "$failures" >&2
    return 2
  fi

  if [[ "$POSTGRES_ENABLED" == true ]]; then
    printf '\nRESULT heavy_runner_parity=OK postgres=%s\n' "$POSTGRES_IMAGE"
  else
    printf '\nRESULT heavy_runner_parity=OK postgres=SKIPPED\n'
  fi
}

main() {
  local parse_rc rc
  set +e
  parse_args "$@"
  parse_rc=$?
  set -e
  if (( parse_rc == 2 )); then
    return 0
  elif (( parse_rc != 0 )); then
    usage >&2
    return 3
  fi

  load_runtime
  require_command docker
  require_command awk
  require_command sort
  require_command flock
  require_command free

  if ! docker info >/dev/null 2>&1; then
    printf 'ERROR Docker host no responde\n' >&2
    return 3
  fi

  printf 'Coferlandia CI heavy-runner parity check\n'
  printf 'samples=%s max_ratio=%s postgres=%s\n' \
    "$SAMPLES" "$MAX_RELATIVE_RATIO" "$([[ "$POSTGRES_ENABLED" == true ]] && printf '%s' "$POSTGRES_IMAGE" || printf 'SKIP')"

  if ! all_heavy_runners_idle; then
    printf 'ERROR comparación cancelada: al menos un runner está busy/unknown\n' >&2
    return 3
  fi

  set +e
  with_all_heavy_runner_leases run_comparison
  rc=$?
  set -e

  case "$rc" in
    0|2|3) return "$rc" ;;
    74) printf 'ERROR filesystem CI no verificado; comparación cancelada\n' >&2; return 3 ;;
    75) printf 'ERROR no se pudo adquirir un lease de runner; hay actividad concurrente\n' >&2; return 3 ;;
    *) printf 'ERROR comparación falló con rc=%s\n' "$rc" >&2; return 3 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
