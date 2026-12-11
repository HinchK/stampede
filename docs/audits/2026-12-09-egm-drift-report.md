# EGM drift report, 2026-12-09

Ticket: EGM-1 (#235). Corrected 2026-12-10 after the #230 review: the `lib/EGM.md` helper list and the closing section.

Method: every identifier in each EGM.md was grepped against its source dir (all found). Public functions defined in `lib/*.sh` and `lib/cli/*.sh` were checked for coverage in the matching contract. Behavioral claims came from scout reports and were not re-read line by line.

## EGM.md
- Supervisor internals not in the contract: `cmd_status`, `cmd_watch` (named only via subcommands), `gate_spawn`, `gate_recover`, `gate_running_count`, `gate_job_running` (async gate machinery, `GATE_CONCURRENCY`, default 2, clamp 8).
- `herdr-loop-swarm.sh` `--map/-n`, `-t`, mode `r`/`a` kickoff behavior is summarized, not specified per mode.

## bin/EGM.md
No drift detected.

## lib/EGM.md
- Undocumented helpers: `pf_hygiene_gate_tmp`, `pf_hygiene_lock`, `pf_record`; `providers_exclude_runtime`, `providers_opencode_model_matches`, `providers_opencode_tracked`, `providers_pin_untracked_model`, `providers_write_opencode_model_file`; `show_help`. None has a leading underscore, but all are internal by role; decide whether they are public. The `mirror_*` and `pf_check_*` helpers are covered as families in `lib/EGM.md`.
- Contract-vs-`docs/lib-guide.md` reconciliation was not performed beyond spot checks; any disagreement should be treated as a finding.

## lib/cli/EGM.md
No drift detected (every `stampede_cmd_*` is documented).

## scripts/EGM.md
- `--base REF` is documented; `ci-local.sh` Docker tag scheme and `CI_GNU_SIM_IMAGE` are documented. No drift found.

## docs/EGM.md, examples/EGM.md, examples/demo-repo/EGM.md
No drift detected.

## docs/dogfood/EGM.md
- `bootstrap-dogfood.sh` prints a hardcoded "origin/main on GitHub is 39 behind" string; not mentioned in the contract.

## examples/demo-repo/lib/EGM.md
No drift detected.

## Uncovered by any contract
- `briefs/`, `maps/`, `tests/`, `plans/` (no source code, intentionally skipped).
