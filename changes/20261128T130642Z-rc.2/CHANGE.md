---
lab6_change:
  id: CHG-20261128T130642Z
  candidate: "itsmlab.local/lab6-candidate:cd33c1520421"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: flag
  change_type: standard
  risk: low
  rollback_plan: "Flag svcdesk-2-1 off for every search, then Caddy weights back to 100/0 (stable/canary); svcdesk 2.0.0 keeps running throughout"
  started: 2026-11-28T13:06:42Z
  finished: 2026-11-28T13:07:58Z
  outcome: promoted
  reason: "every step passed; the last: step 2 with the flag at 50 % passed with 266 searches, 0.0 % 5xx and 0.0 % over 0.25s"
  actions:
    - {at: 2026-11-28T13:06:42Z, action: "read Caddy's weights: 100 0", autonomy: read-only}
    - {at: 2026-11-28T13:06:43Z, action: "set the flag svcdesk-2-1 off for every search (dark)", autonomy: closed-loop}
    - {at: 2026-11-28T13:06:44Z, action: "read the flag from flagd: off", autonomy: read-only}
    - {at: 2026-11-28T13:06:44Z, action: "start svcdesk-canary with the candidate at weight 0", autonomy: closed-loop}
    - {at: 2026-11-28T13:06:49Z, action: "read from Prometheus whether it has scraped the new canary: yes", autonomy: read-only}
    - {at: 2026-11-28T13:06:49Z, action: "read the le=\"0.25\" bucket of the stable track from Prometheus", autonomy: read-only}
    - {at: 2026-11-28T13:06:49Z, action: "set weights 0/100 (the candidate serves every request with the flag off)", autonomy: closed-loop}
    - {at: 2026-11-28T13:06:49Z, action: "read the candidate's counters before step 1: 0 searches", autonomy: read-only}
    - {at: 2026-11-28T13:06:49Z, action: "set the flag svcdesk-2-1 on for 10 % of searches (step 1)", autonomy: closed-loop}
    - {at: 2026-11-28T13:06:53Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 0 searches, 0 5xx (no data), 0 over 0.25s (no data)", autonomy: read-only}
    - {at: 2026-11-28T13:06:56Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 0 searches, 0 5xx (no data), 0 over 0.25s (no data)", autonomy: read-only}
    - {at: 2026-11-28T13:06:58Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 13 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:00Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 13 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:02Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 37 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:04Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 37 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:06Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 37 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:08Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 56 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:10Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 56 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:13Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 75 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:15Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 75 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:17Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 94 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:19Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 94 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:22Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 94 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:24Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 116 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:26Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 116 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:28Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 141 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:30Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 141 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:33Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 161 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:35Z, action: "read the candidate's SLIs with the flag at 10 % (step 1): 161 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:35Z, action: "read the candidate's counters before step 2: 176 searches", autonomy: read-only}
    - {at: 2026-11-28T13:07:35Z, action: "set the flag svcdesk-2-1 on for 50 % of searches (step 2)", autonomy: closed-loop}
    - {at: 2026-11-28T13:07:39Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 0 searches, 0 5xx (no data), 0 over 0.25s (no data)", autonomy: read-only}
    - {at: 2026-11-28T13:07:41Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 0 searches, 0 5xx (no data), 0 over 0.25s (no data)", autonomy: read-only}
    - {at: 2026-11-28T13:07:43Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 70 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:46Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 70 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:48Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 162 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:50Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 162 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:52Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 266 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:54Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 266 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:56Z, action: "read the candidate's SLIs with the flag at 50 % (step 2): 266 searches, 0 5xx (0.0 %), 0 over 0.25s (0.0 %)", autonomy: read-only}
    - {at: 2026-11-28T13:07:57Z, action: "set the flag svcdesk-2-1 on for every search (promote)", autonomy: closed-loop}
    - {at: 2026-11-28T13:07:58Z, action: "read the flag from flagd: on", autonomy: read-only}
---
# Change record

## Why this change type

A standard change: the release is one fixed, written procedure (this script and deploy.config.yaml, both under
version control) with nothing decided by hand during it. The same steps run for every candidate: start it beside the
stable build at weight 0, give it a small share of the searches (a Caddy weight, or in a flag run the percentage of
the flag, with the candidate otherwise dark), judge that share against thresholds derived from the service's SLO,
then promote or roll back. Its worst case is bounded by the first step's share, and undoing it is one weight change
(in a flag run also one flag change) while the stable build keeps running. The pre-authorisation covers exactly this: a new svcdesk image behind the same
interface, released by an unchanged script and plan. It would be a normal change, assessed before the run, if the
script, the thresholds or the steps changed, if the release carried a data or interface change that a routing change
cannot undo, or if the gate had not yet been seen to roll back a bad candidate and promote a good one.

## Risk and what bounds it

While the candidate holds a share w of the searches, that share of the users' searches can fail, be slow or get no answer. The cost is
about c + R x w x q x D: c bad searches the gate needs (5), R = 40 searches a second, w = 0.10 in the first step,
q the bad share and D the reaction delay (scrape, look, window). With D up to about 12 s for errors and slowness
(q up to 0.6: about 35 failed searches) and up to about 19 s for a candidate that stops answering (q = 1: about 80),
the worst case stays well under the ceiling of 150. What stops it: a 5xx share or a slow share above its threshold, canary searches that stop arriving,
a canary that restarts, Prometheus giving no usable answer, or the script's own deadline - every one of them rolls
back. A step cannot pass on silence: it needs more observed searches than a hanging candidate can ever answer.
Not covered: wrong answers with status 200 inside the latency threshold, faults that start after promotion, and
anything on routes other than /kb/search.

## The actions and their autonomy

Reading Prometheus, Caddy's configuration and the flag changes nothing: read-only. Starting the canary at weight 0,
every weight or flag change, promotion and rollback are closed-loop: the script decides them from its own readings, with nobody
approving during the run.

## This run

Candidate itsmlab.local/lab6-candidate:cd33c1520421 was promoted after 76 s: every step passed; the last: step 2 with the flag at 50 % passed with 266 searches, 0.0 % 5xx and 0.0 % over 0.25s.
