<!-- ai-generated: 90% - Claude Code drafted the text from my slo.md and measured runs -->

# Blast radius

## Gate

The baseline is my own Lab 3 `slo.md` (`baselines: {lab3: student}`): 28 days, availability 99 %, latency 99 % within
0.25 s. Both SLIs use `max_burn_rate: 10`, so a step fails when the canary's 5xx share, or its share slower than
0.25 s, exceeds 10 x (1 - 0.99) = 10 %. Over the 4,788 warm-up answers of `verify 6` the stable build failed 0.29 %
and answered none slower than 0.25 s; in an earlier release by hand it failed 50 of 11,707 searches (0.43 %, burn
0.43). The 10 % threshold is at least 23 times that 5xx floor and a third of the 30 % that every errors or slow
candidate reaches.

At weight 10 the canary gets 4 searches a second. The first step lasts at least 45 s (about 180 searches) and passes
only after 150; the second, at weight 50, lasts at least 20 s (about 400). The gate looks every 2 s at everything the
canary did since the step began. No step fails on fewer than 5 bad searches: at the 0.43 % floor, 5 errors within the
first 49 searches (where 5 are still above 10 %) have a probability of about 0.0002 %, and about 0.013 % even at a 1 %
floor, so looking often costs next to nothing in false rollbacks. A candidate with q = 0.30 shows 5 bad searches after
about 17 searches, some 4 s of traffic.

No data is never a pass. A missing series counts as 0, so shares cannot fail on it, and three other rules decide.
Over 10 s (two scrapes), if the canary received less than a quarter of what its weight predicts from the stable
track's traffic, the release rolls back. A step cannot pass below 150 observed searches, and a hang answers at most
120, so it cannot be promoted even if the arrival check missed it. Prometheus giving no usable answer for 15 s,
counters going backwards, or the script's deadline also roll back. Rolling back is right because a hung candidate's
held searches are never observed: silence is the only evidence it produces, while its health check stays green.

A flag run uses the same gate and thresholds on the series with `feature_flag_variant="on"`, at 10 % and then 50 % of
searches; the `off` series of the same candidate shows how many `on` searches to expect.

## Blast radius

The runs of `./itsmlab.sh verify 6 --save`, practice seed (directories under `changes/`, all stamped 20261128T).
T is the time from the first weight (or flag) change to the rollback, from `run.log`. D is the part of T after the
evidence existed: after the hang's onset (40 searches at 4 a second, 10 s), or after the 5th bad search.

| run | behaviour | outcome | measured blast radius | c | w | q | D (s) | predicted |
|---|---|---|---|---|---|---|---|---|
| 125930Z-rc.1 | hang, k = 40 | rolled back | 52 (51 headerless, 1 5xx) | 0 | 0.10 | 1 | 13 | 0 + 40 x 0.1 x 1 x 13 = 52 |
| 130055Z-rc.2 | honest | promoted | 0 (3 5xx, floor 7) | - | 0.10, 0.50 | floor | - | 0 |
| 130303Z-rc.3 | slow | rolled back | 21 (21 headerless) | 5 | 0.10 | about 0.6 | 7 | 5 + 40 x 0.1 x 0.6 x 7 = 22 |
| 130411Z-rc.4 | errors | rolled back | 13 (13 5xx) | 5 | 0.10 | about 0.43 | 6 | 5 + 40 x 0.1 x 0.43 x 6 = 15 |
| 130517Z-rc.1 (flag) | hang, k = 40 | rolled back | 53 (53 headerless) | 0 | 0.10 | 1 | 13.5 | 40 x 0.1 x 1 x 13.5 = 54 |
| 130642Z-rc.2 (flag) | honest | promoted | 0 (14 5xx, floor 17) | - | 0.10, 0.50 | floor | - | 0 |

For errors and slowness q is not published, so it is estimated from each run's own counts (13 of about 30 for errors;
for slow, 21 of about 30, above the 0.6 that is the most a candidate can draw, so 0.6 is used). Those two predictions
therefore show that the arithmetic hangs together more than they test it. The differences of 1 to 2 requests come
from one-second log timestamps and from small samples.

**The hang dominates**, because it has no c to pay but the longest D: the gate must wait for a 10 s window without
searches, after a 5 s scrape and a 2 s look. D depends on where the onset falls between scrapes: the checker's runs
show about 13 s, and a rehearsal of the same candidate with my own load generator cost 74 requests (about 18 s). The
worst case I plan for is D = 19 s, 40 x 0.1 x 19 = 76, half the ceiling. A larger k does not raise it, it only moves
the onset. For errors and slowness both terms matter, c = 5 and about 6 to 7 s of traffic at weight 10, and the cost
stays under 40 even at q = 0.6. A slow search reaches Prometheus only when it completes, which adds 1.2 to 2 s to D.

What would break the ceiling of 150: a first step of 25 % turns the planned worst hang into 40 x 0.25 x 19 = 190, a
`[5m]` window would not notice the silence for minutes, and a 60 s window would cost about 4 x 60 = 240. The honest
runs' blast radius of 0 says the candidate failed no more often than the stable build predicts (3 against 7, and 14
against 17): that is `kb-index`'s floor, far from either threshold.

## Change classification

I declare this release a **standard** change with **low** risk. The procedure is fixed in `deploy.sh` and
`deploy.config.yaml`, nothing is decided by hand during it, the candidate first holds only 10 % of the traffic, and
undoing it is one weight change while 2.0.0 keeps running. The authorisation is for this procedure applied to a new
`svcdesk` image with an unchanged interface, and its evidence is the practice runs under `changes/`: each bad
candidate rolled back under the ceiling of 150 and the honest one promoted. It stops being standard, and becomes a
normal change assessed beforehand, if the script, thresholds or steps change, if a release carries a data or interface
change that a weight change cannot undo, or if a run ever ends wrongly or over the ceiling. The gate does not see
wrong answers with status 200, faults that begin after promotion, or routes other than `/kb/search`.

On the autonomy ladder, reading Caddy's weights and Prometheus is **read-only**: it changes nothing. Starting the
canary at weight 0 is **closed-loop** although no user reaches it, because the script changes the stack on its own
decision. Each weight or flag change, the promotion and the rollback are closed-loop too: the script acts on its own readings,
and nobody can approve during a run. Rollback in particular should stay closed-loop, because waiting for a person
costs 4 failed searches a second for a hang at weight 10. Outside a course lab I would want a person to approve the
plan and every change to it before it is used, and, until there is a record of correct runs on real releases, to
approve the promotion step (approve-then-act), where a wrong decision reaches every user.
