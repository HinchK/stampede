---
id: FLAKE-ARB-1
title: "tests/test_arbiter.sh fails on ubuntu CI: temp repo vanishes (fatal: cannot change to /tmp/test-arb-*/repo)"
type: wayfinder:defect
status: backlog
assignee: arch
owns: tests/test_arbiter.sh
---

# FLAKE-ARB-1: arbiter suite tmp-dir race

Seen once, PR #250 run `49988120067` (ubuntu-latest failed, macos-latest passed): `fatal: cannot change to '/tmp/test-arb-2673-Lz0f/repo': No such file or directory`, then `FAILED: tests/test_arbiter.sh`. Cause unreproduced. First step: rerun the job. If it recurs, find which cleanup trap removes `$T` while a background drain still uses it.

## Done-Criteria

1. Reproduced or ruled out with a rerun count recorded here.
2. If real, fixed with the cleanup waiting on its children.
3. `make check` green.

## Verification Step

```bash
for i in 1 2 3 4 5; do /bin/bash tests/test_arbiter.sh >/dev/null 2>&1 || echo "run $i failed"; done
```
