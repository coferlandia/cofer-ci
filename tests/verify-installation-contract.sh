#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT/scripts/verify-installation.sh"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

test -f "$TARGET" || fail "missing verify-installation.sh"
bash -n "$TARGET"

grep -Fq 'sh -lc' "$TARGET" ||
  fail "runner flock checks must execute through a shell"

if grep -Fq 'compose exec -T "$runner" command -v flock' "$TARGET"; then
  fail "heavy runner flock check still execs shell builtin directly"
fi

if grep -Fq 'compose exec -T "$gate_runner" command -v flock' "$TARGET"; then
  fail "gate runner flock check still execs shell builtin directly"
fi

grep -Fq 'compose exec -T "$runner" test -x /opt/runner-hooks/pre-job.sh' "$TARGET" ||
  fail "heavy runner live verification must prove pre-job hook exists and is executable"
grep -Fq 'compose exec -T "$runner" test -x /opt/runner-hooks/post-job.sh' "$TARGET" ||
  fail "heavy runner live verification must prove post-job hook exists and is executable"
grep -Fq 'test -r "$CI_STORAGE_ROOT/coordination/heavy-jobs.lock"' "$TARGET" ||
  fail "live verification must prove host-wide heavy-job lock exists"
grep -Fq 'compose exec -T "$runner" test -r /ci-coordination/heavy-jobs.lock' "$TARGET" ||
  fail "heavy runner live verification must prove capacity lock is mounted"
grep -Fq 'compose exec -T "$runner" test -x /opt/runner-hooks/job-capacity-lease.sh' "$TARGET" ||
  fail "heavy runner live verification must prove capacity lease hook exists"
grep -Fq 'compose exec -T "$gate_runner" test -x /opt/runner-hooks/pre-job.sh' "$TARGET" ||
  fail "Gate live verification must prove pre-job hook exists and is executable"
grep -Fq 'compose exec -T "$gate_runner" test -x /opt/runner-hooks/post-job.sh' "$TARGET" ||
  fail "Gate live verification must prove post-job hook exists and is executable"

echo "result=VERIFY_INSTALLATION_HOOK_CONTRACT_READY"
