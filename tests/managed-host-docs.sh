#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
README="$ROOT/README.md"
UPGRADE="$ROOT/docs/UPGRADE.md"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

test -f "$README" || fail "missing README.md"
test -f "$UPGRADE" || fail "missing docs/UPGRADE.md"

grep -Fq 'CoferlandiaOne es un host administrado' "$README" ||
  fail "README must identify CoferlandiaOne as a managed host"
grep -Fq 'coferlandia/coferlandia_data/blob/main/docs/CI_RUNBOOK.md' "$README" ||
  fail "README must link the canonical host runbook"
grep -Fq 'no use `git pull`' "$README" ||
  fail "README must reject direct git pull deployment on CoferlandiaOne"

grep -Fq 'La VM **CoferlandiaOne no se actualiza con este procedimiento**' "$UPGRADE" ||
  fail "UPGRADE must scope the generic procedure away from CoferlandiaOne"
grep -Fq 'coferlandia/coferlandia_data/blob/main/docs/CI_RUNBOOK.md' "$UPGRADE" ||
  fail "UPGRADE must link the canonical host runbook"
grep -Fq 'no use `scripts/update.sh` como mecanismo de rollout' "$UPGRADE" ||
  fail "UPGRADE must reject scripts/update.sh for managed rollout"

echo "result=MANAGED_HOST_DOCUMENTATION_READY"
