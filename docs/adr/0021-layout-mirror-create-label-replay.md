# ADR 0021: The Layout Mirror Creates, Labels and Replays — It Never Moves

- **Status**: Accepted
- **Date**: 2026-12-06
- **Deciders**: HinchK (approved the design with no amendments), ZCode (`Coordinator`, recorded)
- **Consulted**: [herdr layout mirror design](../superpowers/specs/2026-12-06-herdr-layout-mirror-design.md) (§4 and §8), `CONTEXT.md` §17 *Layout Mirror*, `lib/mirror.sh`, `lib/mirror_plan.py`, ticket [MIRROR-1](../../maps/tickets/mirror-1-herdr-layout-mirror.md)

---

`herdr` and Herdr.app are two programs with two cores and two sets of sockets. A terminal started in one never appears in the other, and no terminal can move between them. A swarm seated in `herdr` is therefore invisible in Herdr.app. `stampede mirror` gives a CLI user the same structure on the other side: it copies one `herdr` workspace's layout into Herdr.app as idle shells.

We decided this because the alternatives each fail on something the operator can see. Herdr.app places several `hc run` shells as a row of shrinking columns, so labelled shells cannot make a 2×2. A fixed grid by pane count is right only for tabs shaped like stampede's own. A receipt file under `.herdr-swarm/` is a second ledger that can drift from what runs. Typing `cd` into a fresh shell races its start-up and breaks Zero Cross-Pane Evasion.

## Decisions that change behaviour

1. **A mirror creates new terminals and never moves or re-launches a process.** It reads the `herdr` workspace with four read-only calls (`workspace list`, `tab list`, `pane list`, `pane layout`) and creates one idle login shell per pane in Herdr.app, in that pane's folder. It closes nothing and writes no file.
2. **Labels are the record.** Every created terminal gets `stampede.mirror.ws=<workspace id>` and `stampede.mirror.pane=<source pane id>` from `hc label`, immediately after the command that creates it. A live label refuses a second mirror of the same workspace, and `hc ls --label` is the verification. There is no receipt file and no write to `seats.json`.
3. **Splits are replayed, not restyled.** The arrangement comes from `herdr pane layout`. `lib/mirror_plan.py` rebuilds the split tree — largest region first, and herdr's own first-child rounding, half away from zero on a 32-bit product — and the build replays it with `do pane.split`.
4. **Every check runs before the first write, and a failed build stays visible.** A refusal creates nothing. A step that fails after the space exists stops the run, exits 1, leaves the labels, and prints `herdr-app do space.close --id <space id> --confirmed true`. The mirror never runs that command: closing is the operator's act.

## Considered options

- **Labelled `hc run` shells.** Rejected: Herdr.app chooses the place, and a probe showed a row of shrinking columns.
- **A fixed grid by pane count.** Rejected: no layout read and no planner, but wrong for a three-pane tab or a hand-arranged one.
- **A receipt file under `.herdr-swarm/`.** Rejected: a second ledger, which can drift from what runs.
- **Typing `cd`, or `terminal.open --folder`.** Rejected: typing races shell start-up; `terminal.open` places relative to the focused pane. The folder travels in the program's own start-up arguments instead.

## Consequences

- At most one mirror of a workspace exists at a time. To mirror again, close the space in Herdr.app first.
- Split sizes are Herdr's even splits: `pane.split` takes no ratio.
- The copy is a separate set of idle shells. The swarm in `herdr` keeps running, untouched.
- The planner's rounding is herdr 0.9.5's rule. A herdr that changes `split_rect` needs the planner to change with it; the suite's rounding cell pins it.
- Seating stampede's own swarms on `hc` natively is a separate design, not started here.
