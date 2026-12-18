---
id: FLAKE-HL-1
title: "tests/test_headless.sh [3a]/[3b] race a fixed sleep 0.5 against worker startup"
type: wayfinder:defect
status: in_progress
assignee: arch
owns: tests/test_headless.sh, maps/tickets/flake-hl-1-headless-startup-race.md
---

# FLAKE-HL-1: headless suite startup-race flake

`tests/test_headless.sh` section 3 spawns a background worker, then `sleep 0.5`, then greps the stub's record file. If the worker has not written the record within 0.5s the check fails. A spawned worker starts asynchronously, three process launches deep (wrapper → timeout(1) → stub), and how long that takes belongs to the machine, not to the test.

Inside the integration gate the suite ran to completion 124 times on 2026-12-17 and failed twice (about 1.6%), both times on exactly `[3a]` and `[3b]` — 47 passed, 2 failed — on two branches that touch nothing near it:

- #234 @ 7439287, a docs-only commit: `gate-logs/arbiter-234-7439287.log.8yUKtz`, 06:41–06:46. The same sha gated green and integrated at 17:46, unchanged.
- CFG-PATH-1 @ 32476ef, five lines in `tests/test_arbiter.sh`: `gate-logs/arbiter-CFG-PATH-1-32476ef.log.VhzyUF`, 13:39–13:43.

Each cost a whole gate pass and handed the record back to a worker whose change did not cause it.

Reproduced by delay, not by cause. With the stub's startup delayed (`HL_STUB_DELAY`), the suite before this fix fails exactly `[3a]`/`[3b]` from about +0.45s; `[2f]` and `[4a]`–`[4c]` join from +0.6s; at +1.0s section 2 dies on `cat: … stub-record.txt: No such file or directory`. `[3a]` and `[3b]` are the suite's only first execs of a freshly written file that wait just 0.5s, and a first exec measured about 115ms slower than later ones of the same file here (40 samples; medians 238ms against 123ms, including the stub's own 100ms sleep). What delays a start by half a second inside a gate is unproven: the unfixed suite passed 4 of 4 runs under a gate-like launch context (detached, under `timeout(1)`, `env -i`).

An earlier report said a +52ms delay was enough. It was not: that was a 0.52s delay, misreported as the 52ms by which it exceeds the wait.

## Done-Criteria

1. In [3a] and [3b], replace the fixed `sleep 0.5` with a bounded poll that waits for the record file to contain the `argv=` line (cap about 5s, poll about 50ms, then fall through to the existing `check` so a real failure still fails).
2. 5 consecutive runs of `/bin/bash tests/test_headless.sh` pass.
3. With the stub startup delayed, [3a]/[3b] pass in 5 of 5 runs each at +52ms, at +200ms and at +520ms; the unfixed suite passes the first two and fails the third, so only the third distinguishes the fix.
4. `make check` green.
5. Scope, optional: the same fixed-sleep pattern sits at 2f (`sleep 0.6`), at 4a–4c (`sleep 0.8`, waiting for the worker to exit) and in section 2 (`sleep 1`); 6pre and 6d wait for `timeout(1)` to be forked, one level above the stub, so a stub delay cannot reach them. Convert them only if the stub delay that reproduces the [3a]/[3b] failure also reproduces a failure there; otherwise list them as follow-ups.

## Verification Step

```bash
for i in 1 2 3 4 5; do /bin/bash tests/test_headless.sh >/dev/null 2>&1 || echo "run $i failed"; done
for i in 1 2 3 4 5; do HL_STUB_DELAY=0.052 /bin/bash tests/test_headless.sh >/dev/null 2>&1 || echo "run $i failed"; done
for i in 1 2 3 4 5; do HL_STUB_DELAY=0.2 /bin/bash tests/test_headless.sh >/dev/null 2>&1 || echo "run $i failed"; done
for i in 1 2 3 4 5; do HL_STUB_DELAY=0.52 /bin/bash tests/test_headless.sh >/dev/null 2>&1 || echo "run $i failed"; done
make check
```

## Progress

*(2026-12-17, arch-1)* `[3a]` and `[3b]` wait on the record with `wait_for_record` (about 5s, 50ms polls) and fall through to the unchanged checks; the stub gained `HL_STUB_DELAY` so the delay is an invocation, not an edited copy. Receipts, bash 3.2.57: 5/5 clean, 5/5 at +52ms, 5/5 at +200ms and 5/5 at +520ms, all 49 passed, 0 failed; single runs at +0.45s and +0.55s pass too. Teeth: a copy whose `claude` stub never records fails `[3a]` alone, 48 passed, 1 failed, in 22s against a normal 16–18s, so the wait is bounded and a real failure still fails. Bash 5.3.20: 2/2 clean, 2/2 at +520ms.

*Not converted, per criterion 5:* the +0.45–0.55s delays that reproduce the two gate failures fail only `[3a]`/`[3b]`. From +0.6s `[2f] [4a] [4b] [4c]` fail and from +1.0s section 2 dies; this fix leaves both as they were, and they are the follow-ups. `make check` green.
