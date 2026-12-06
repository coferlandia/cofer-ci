#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
cd "$PROJECT_DIR"

failures=0
ok() { printf 'OK    %s\n' "$1"; }
fail() { printf 'ERROR %s\n' "$1" >&2; failures=$((failures + 1)); }

for file in scripts/*.sh hooks/*.sh runner/*.sh tests/*.sh; do
  if bash -n "$file"; then
    ok "Sintaxis Bash: $file"
  else
    fail "Sintaxis Bash: $file"
  fi
done

for executable in \
  hooks/cache-pressure.sh \
  hooks/runner-lease.sh \
  runner/entrypoint.sh \
  scripts/cleanup-guards.sh \
  scripts/compare-heavy-runners.sh \
  scripts/loop-maintenance.sh \
  scripts/recover-storage.sh \
  scripts/storage-policy.sh \
  scripts/storage-recovery.sh; do
  if [[ -x "$executable" ]]; then
    ok "Modo ejecutable: $executable"
  else
    fail "Modo ejecutable: $executable"
  fi
done

if jq empty config/docker-daemon.json >/dev/null 2>&1; then
  ok "JSON Docker daemon"
else
  fail "JSON Docker daemon"
fi

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  temp_env="$(mktemp)"
  cp .env.example "$temp_env"
  if docker compose --env-file "$temp_env" config >/dev/null; then
    ok "Docker Compose config"
  else
    fail "Docker Compose config"
  fi
  rm -f "$temp_env"
else
  printf 'SKIP  Docker Compose config: Docker no disponible\n'
fi

if grep -RInE '^[[:space:]]+ports:' compose.yml >/dev/null; then
  fail "compose.yml no debe publicar puertos"
else
  ok "Sin puertos publicados"
fi

for service in runner-01 runner-02 runner-03 runner-04 docker-ci-01 docker-ci-02 docker-ci-03; do
  grep -q "^  ${service}:" compose.yml && ok "Servicio ${service}" || fail "Servicio ${service}"
done

for setting in RUNNER_OFFLINE_CHECKS_BEFORE_RESTART RUNNER_RESTART_COOLDOWN_SECONDS STORAGE_RECOVERY_COOLDOWN_SECONDS; do
  grep -q "^${setting}=" monitoring.env.example && \
    ok "Configuración watchdog ${setting}" || \
    fail "Configuración watchdog ${setting}"
done

for doc in \
  docs/CLEAN_INSTALL.md \
  docs/UPGRADE.md \
  docs/ARCHITECTURE.md \
  docs/GITHUB_CONFIGURATION.md \
  docs/MAINTENANCE.md \
  docs/MONITORING.md \
  docs/TROUBLESHOOTING.md; do
  [[ -s "$doc" ]] && ok "Documento $doc" || fail "Documento $doc"
done

grep -q 'RUNNER_LABELS: ${RUNNER_04_LABELS:-coferlandia-ci-gate}' compose.yml &&
  ok "Runner Gate usa label exclusiva" || fail "Runner Gate debe usar coferlandia-ci-gate"
if awk '/^  runner-04:/{flag=1;next}/^  [a-zA-Z0-9_-]+:/{if(flag) exit}flag' compose.yml | grep -q 'DOCKER_HOST'; then
  fail "Runner Gate no debe recibir Docker-in-Docker"
else
  ok "Runner Gate sin Docker-in-Docker"
fi


grep -q '^CI_STORAGE_SIZE=80G$' .env.example &&
  ok "Baseline de almacenamiento CI 80G" || fail "CI_STORAGE_SIZE debe ser 80G"

grep -q '^CI_STORAGE_MIN_FREE_GIB=16$' .env.example &&
  ok "Reserva global CI 16 GiB" || fail "CI_STORAGE_MIN_FREE_GIB debe ser 16"

for hook in hooks/pre-job.sh hooks/post-job.sh; do
  grep -q 'source "/opt/runner-hooks/cache-pressure.sh"' "$hook" &&
    ok "$hook usa protección de cache por presión" ||
    fail "$hook debe cargar cache-pressure.sh"
done

grep -q 'RUNNER_CACHE_PRESSURE_PERCENT' compose.yml &&
  grep -q 'RUNNER_CACHE_EMERGENCY_PERCENT' compose.yml &&
  ok "Compose expone umbrales de presión de cache" ||
  fail "Compose debe exponer los umbrales de presión de cache"

for test_script in tests/*.sh; do
  case "$test_script" in
    *-integration.sh)
      printf 'SKIP  Integration test (CI step): %s\n' "$test_script"
      continue
      ;;
  esac

  if bash "$test_script"; then
    ok "Test $test_script"
  else
    fail "Test $test_script"
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  fail "Python 3 es requerido para validar Coferlandia Skills y Archivist"
else
  if python3 .agents/vendor/vendor_manifest.py check \
      --root . \
      --manifest .agents/vendor/coferlandia-vendor-manifest.json \
      --provenance .agents/vendor/coferlandia-vendor-provenance.json; then
    ok "Integridad Coferlandia Skills"
  else
    fail "Integridad Coferlandia Skills"
  fi

  if python3 .agents/skills/project-documentation-archivist/scripts/validate_catalog.py \
      --project-root . \
      --require-github-native; then
    ok "Catálogo Archivist"
  else
    fail "Catálogo Archivist"
  fi
fi

if (( failures > 0 )); then
  printf '\nValidación fallida: %s problema(s).\n' "$failures" >&2
  exit 1
fi

printf '\nPaquete validado.\n'
 .env.example &&
  ok "Baseline de almacenamiento CI 80G" || fail "CI_STORAGE_SIZE debe ser 80G"

grep -q '^CI_STORAGE_MIN_FREE_GIB=16
for hook in hooks/pre-job.sh hooks/post-job.sh; do
  grep -q 'source "/opt/runner-hooks/cache-pressure.sh"' "$hook" &&
    ok "$hook usa protección de cache por presión" ||
    fail "$hook debe cargar cache-pressure.sh"
done

grep -q 'RUNNER_CACHE_PRESSURE_PERCENT' compose.yml &&
  grep -q 'RUNNER_CACHE_EMERGENCY_PERCENT' compose.yml &&
  ok "Compose expone umbrales de presión de cache" ||
  fail "Compose debe exponer los umbrales de presión de cache"

for test_script in tests/*.sh; do
  case "$test_script" in
    *-integration.sh)
      printf 'SKIP  Integration test (CI step): %s\n' "$test_script"
      continue
      ;;
  esac

  if bash "$test_script"; then
    ok "Test $test_script"
  else
    fail "Test $test_script"
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  fail "Python 3 es requerido para validar Coferlandia Skills y Archivist"
else
  if python3 .agents/vendor/vendor_manifest.py check \
      --root . \
      --manifest .agents/vendor/coferlandia-vendor-manifest.json \
      --provenance .agents/vendor/coferlandia-vendor-provenance.json; then
    ok "Integridad Coferlandia Skills"
  else
    fail "Integridad Coferlandia Skills"
  fi

  if python3 .agents/skills/project-documentation-archivist/scripts/validate_catalog.py \
      --project-root . \
      --require-github-native; then
    ok "Catálogo Archivist"
  else
    fail "Catálogo Archivist"
  fi
fi

if (( failures > 0 )); then
  printf '\nValidación fallida: %s problema(s).\n' "$failures" >&2
  exit 1
fi

printf '\nPaquete validado.\n'
 .env.example &&
  ok "Reserva global CI 16 GiB" || fail "CI_STORAGE_MIN_FREE_GIB debe ser 16"

for hook in hooks/pre-job.sh hooks/post-job.sh; do
  grep -q 'source "/opt/runner-hooks/cache-pressure.sh"' "$hook" &&
    ok "$hook usa protección de cache por presión" ||
    fail "$hook debe cargar cache-pressure.sh"
done

grep -q 'RUNNER_CACHE_PRESSURE_PERCENT' compose.yml &&
  grep -q 'RUNNER_CACHE_EMERGENCY_PERCENT' compose.yml &&
  ok "Compose expone umbrales de presión de cache" ||
  fail "Compose debe exponer los umbrales de presión de cache"

for test_script in tests/*.sh; do
  case "$test_script" in
    *-integration.sh)
      printf 'SKIP  Integration test (CI step): %s\n' "$test_script"
      continue
      ;;
  esac

  if bash "$test_script"; then
    ok "Test $test_script"
  else
    fail "Test $test_script"
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  fail "Python 3 es requerido para validar Coferlandia Skills y Archivist"
else
  if python3 .agents/vendor/vendor_manifest.py check \
      --root . \
      --manifest .agents/vendor/coferlandia-vendor-manifest.json \
      --provenance .agents/vendor/coferlandia-vendor-provenance.json; then
    ok "Integridad Coferlandia Skills"
  else
    fail "Integridad Coferlandia Skills"
  fi

  if python3 .agents/skills/project-documentation-archivist/scripts/validate_catalog.py \
      --project-root . \
      --require-github-native; then
    ok "Catálogo Archivist"
  else
    fail "Catálogo Archivist"
  fi
fi

if (( failures > 0 )); then
  printf '\nValidación fallida: %s problema(s).\n' "$failures" >&2
  exit 1
fi

printf '\nPaquete validado.\n'
