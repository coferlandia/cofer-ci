#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=cleanup-guards.sh
source "${SCRIPT_DIR}/cleanup-guards.sh"

HEAVY_RUNNERS=(runner-01 runner-02 runner-03)

usage() {
  cat <<'EOF'
Usage:
  sudo bash scripts/profile-trusted-build-capacity.sh [--runner runner-01|runner-02|runner-03]

Read-only capacity snapshot for the trusted heavyweight image-build profile.
All heavy runners must be idle. The command never pulls, prunes, recreates,
stops or restarts Docker/Compose services.
EOF
}

selected_runner=""

while (( $# )); do
  case "$1" in
    --runner)
      selected_runner="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

load_env

if [[ -n "$selected_runner" ]]; then
  case "$selected_runner" in
    runner-01|runner-02|runner-03) ;;
    *) printf 'Invalid heavy runner: %s\n' "$selected_runner" >&2; exit 2 ;;
  esac
fi

for runner in "${HEAVY_RUNNERS[@]}"; do
  state="$(runner_activity "$runner")"
  printf 'runner_activity service=%s state=%s\n' "$runner" "$state"
  [[ "$state" == idle ]] || {
    printf 'ERROR capacity profile requires every heavy runner idle; %s=%s\n' "$runner" "$state" >&2
    exit 3
  }
done

printf 'profile=trusted-heavy-image-build\n'
printf 'host_arch=%s\n' "$(uname -m)"
printf 'host_cpus=%s\n' "$(nproc)"
awk '/MemTotal:/ {print "host_mem_total_kib=" $2} /MemAvailable:/ {print "host_mem_available_kib=" $2} /SwapTotal:/ {print "host_swap_total_kib=" $2} /SwapFree:/ {print "host_swap_free_kib=" $2}' /proc/meminfo
printf 'host_loadavg='
cat /proc/loadavg
printf 'ci_storage='
df -B1 --output=size,used,avail,pcent "$CI_STORAGE_ROOT" | tail -n1 | xargs

services=()
if [[ -n "$selected_runner" ]]; then
  services=("$selected_runner" "docker-ci-${selected_runner##*-}")
else
  for runner in "${HEAVY_RUNNERS[@]}"; do
    services+=("$runner" "docker-ci-${runner##*-}")
  done
fi

for service in "${services[@]}"; do
  cid="$(compose ps -q "$service" 2>/dev/null || true)"
  [[ -n "$cid" ]] || {
    printf 'ERROR missing service=%s\n' "$service" >&2
    exit 3
  }

  docker inspect -f 'service={{.Name}} memory={{.HostConfig.Memory}} memory_reservation={{.HostConfig.MemoryReservation}} nano_cpus={{.HostConfig.NanoCpus}} pids={{.HostConfig.PidsLimit}} shm={{.HostConfig.ShmSize}}' "$cid"

  printf '%s\n' "--- cgroup $service ---"
  compose exec -T "$service" sh -lc '
    printf "cpu.max="; cat /sys/fs/cgroup/cpu.max
    printf "cpu.stat="; tr "\n" " " < /sys/fs/cgroup/cpu.stat; printf "\n"
    printf "memory.current="; cat /sys/fs/cgroup/memory.current
    printf "memory.peak="; cat /sys/fs/cgroup/memory.peak
    printf "memory.max="; cat /sys/fs/cgroup/memory.max
    printf "memory.events="; tr "\n" " " < /sys/fs/cgroup/memory.events; printf "\n"
    printf "pids.current="; cat /sys/fs/cgroup/pids.current
    printf "pids.max="; cat /sys/fs/cgroup/pids.max
  '

  if [[ "$service" == docker-ci-* ]]; then
    printf '%s\n' "--- docker storage $service ---"
    compose exec -T "$service" docker system df
    printf '%s\n' "--- buildx workers $service ---"
    compose exec -T "$service" docker buildx ls
    printf '%s\n' "--- buildx cache $service ---"
    compose exec -T "$service" docker buildx du
  fi
done

printf 'result=TRUSTED_BUILD_CAPACITY_PROFILE_READY\n'
