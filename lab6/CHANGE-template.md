---
lab6_change:
  id: CHG-20261128T101500Z                                  # CHG- and the run's start instant, UTC
  candidate: "TODO: the reference deploy.sh was given, verbatim (R-25)"
  stable: ghcr.io/swasik/svcdesk-v2-seeded:2.0.0
  strategy: canary                                          # canary | flag (Stretch 2's runs)
  change_type: TODO                                         # standard | normal | emergency
  risk: TODO                                                # low | medium | high
  rollback_plan: "TODO: at least 20 characters - how the change is undone, and what keeps serving meanwhile"
  started: 2026-11-28T10:15:00Z                             # ISO 8601 UTC with Z; started <= finished
  finished: 2026-11-28T10:16:12Z
  outcome: TODO                                             # promoted | rolled-back - what the runner observes (R-20, R-25)
  reason: "TODO: at least 10 characters - what the gate saw that decided it, with the numbers"
  actions:                                                  # every action, in order; at least three; at least one read-only
    - {at: 2026-11-28T10:15:01Z, action: "TODO: what the script did", autonomy: closed-loop}
    - {at: 2026-11-28T10:15:09Z, action: "TODO: what it read", autonomy: read-only}
    - {at: 2026-11-28T10:16:11Z, action: "TODO", autonomy: closed-loop}
    # autonomy: read-only | suggest | approve-then-act | closed-loop (Lecture 6's ladder). An approve-then-act action
    # adds approval: "<the approval that existed before the run, at least 5 characters>" (R-24).
---
<!-- ai-generated: 100% - Claude Code (Opus 5.5) wrote this template; a CHANGE.md your deploy.sh writes is machine output and needs no such line -->

# Change record

This is the shape of `$RELEASE_RECORD_DIR/CHANGE.md`, which **your `deploy.sh` writes** at the end of every run
(RELEASE-SPEC.md R-23 to R-27) - you never write a record by hand. The skeleton's `write_record` produces the front
matter above from `CHANGE_TYPE`, `RISK`, `ROLLBACK_PLAN`, the candidate, the instants, the outcome and reason you pass
to `finish`, and every `record_action` call; its `record_body` prints the prose below. Replace the prose prompts in
`record_body` with your own text. What the checks do with a record:

- `L6-CORE-4.01`: every field is there, every value from its list, `rollback_plan` at least 20 characters, `reason`
  at least 10, `started` <= every `at` <= `finished`, at least three actions and at least one `read-only`;
- `4.02`: `candidate` is the reference the runner gave your script, and `outcome` what the runner observed (R-20) - a
  record that says `promoted` while the traffic still went to 2.0.0 fails;
- `4.03`: the four records of your practice runs, committed under `changes/`, each agreeing with its `run.json`.

Everything below the front matter is read by the lecturer (R-27). It is the same reasoning in every run, and it may
add what this run saw.

## Why this change type

TODO: is an unattended release with an automatic gate a **standard** change - pre-authorised, low risk, well
understood - and on what grounds: which part of the procedure makes it low risk, and what evidence says the procedure
is well understood (your practice runs, their blast radii)? What would make it a **normal** change instead - a
different candidate, a different plan, a gate you have not yet seen roll anything back? When, if ever, would you run
it as an **emergency** change, and what would you give up?

## Risk and what bounds it

TODO: what can go wrong for users while this runs, and how many requests it can cost at most: your ceiling from
`c + R x w x q x D` at your first step's weight, for the worst behaviour your gate can meet. What stops it - the
gate's thresholds, its minimum requests, its handling of no data, its deadline - and what is left unbounded (what
your gate cannot see).

## The actions and their autonomy

TODO (optional here, required in `BLAST-RADIUS.md`'s `## Change classification`): why each kind of action sits where
it does on the ladder - why a weight change is closed-loop, or why it is not.
