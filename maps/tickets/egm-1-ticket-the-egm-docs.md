---
id: EGM-1
title: "Own the EGM docs under a ticket and fix the #230 review findings"
type: wayfinder:doc
status: resolved
assignee: claude
owns: EGM.md, docs/audits/2026-12-09-egm-drift-report.md, maps/tickets/egm-1-ticket-the-egm-docs.md
github_issue: 235
---

# EGM-1: the EGM docs get a ticket and an accurate drift report

## Intended Outcome

The EGM docs merged in #230 have a ticket, and the review findings that #230 left open are fixed.

## Background

#230 (merge `baccbc4`) added an `EGM.md` per source directory and a drift report, with no ticket. Its review found that the report listed `mirror_*` and `pf_check_*` as undocumented although `lib/EGM.md` covers both families; called the helpers "underscore-free" although each contains an underscore; ended on a claim about one session's working tree; and that `EGM.md` cited `loop-bot-herd.sh` by line numbers that rot on any edit.

The commits already on `main` cannot carry this id without rewriting `main`. This ticket is the record instead. Reconciling `lib/EGM.md` with `docs/lib-guide.md` is #234, not this ticket.

## Done-Criteria

- The report lists only helpers that `lib/EGM.md` really omits, and describes them accurately.
- The report has no claim about one session's working tree.
- `EGM.md` names the dispatch `case` by what it is, not by line numbers.
- The report header names EGM-1.

## Verification Step

- `grep -n "lines 1535" EGM.md` prints nothing.
- `grep -n "being modified" docs/audits/2026-12-09-egm-drift-report.md` prints nothing.
- Each helper the report still lists returns 0 matches in `lib/EGM.md`.
- `make check` is green.

## Resolution

Resolved 2026-12-11 by #236 (`c7343c5`, merged as `07a0260`); #235 closed by that merge.

Receipts, run on `main` at `07a0260`:

- `grep -c "lines 1535" EGM.md` → 0
- `grep -c "being modified" docs/audits/2026-12-09-egm-drift-report.md` → 0
- The 9 helpers the report still lists (`pf_hygiene_gate_tmp`, `pf_hygiene_lock`, `pf_record`, the 5 `providers_*`, `show_help`) each return 0 matches in `lib/EGM.md`.
- `make check` on the #236 branch: 40 suites, 1455 passed, 0 failed.

Not met as ordered: #230 merged before this ticket existed, so its commits do not carry the id. This ticket is their record. #234 (reconcile `lib/EGM.md` with `docs/lib-guide.md`) stays open.
