# docs/dogfood

## Overview
Dogfood fixtures: `bootstrap-dogfood.sh` clones this repo into a scratch checkout and stages tickets from `tickets/` there. No docs generator targets this directory.

## Interface
- `bootstrap-dogfood.sh [DOGFOOD_DIR]` [bootstrap-dogfood.sh]: default `$HOME/Fun/stampede-dogfood`; env `DOGFOOD_GH_REPO` (default `HinchK/stampede`), `DOGFOOD_FORCE=1` to replace an existing target

## Invariants
- Dies if the target equals the source, if python3 lacks `tomllib`, or if the target exists without `DOGFOOD_FORCE=1`
- A red `make check` in the clone only warns; the script still exits 0

## Side Effects
- `rm -rf` of the target when forced; `git clone`; rewrites `origin`; writes `.herdr-swarm/profile.env`; moves tickets between `maps/` dirs and commits in the clone only; writes `/tmp/dogfood-gate.log`

## Verification
- Run: `make test`
