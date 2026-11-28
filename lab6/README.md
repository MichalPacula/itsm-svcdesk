<!-- ai-generated: 100% - Claude Code (Opus 5.5) wrote this file from the course's Lab 6 design; the lecturer reviews it -->
# Lab 6 - what is in this folder

| file | what it is |
|---|---|
| [HANDOUT.md](HANDOUT.md) | start here: before the lab, the minute budget, a release by hand, the gate step by step, the traps, specs, the grader's protocol, AI usage, deliverables, submission |
| [RELEASE-SPEC.md](RELEASE-SPEC.md) | the whole rulebook, R-01 to R-34: the stack, the five images and what a bad candidate does, `deploy.config.yaml` and the SLO match, `deploy.sh`, the run, the traffic and the blast radius, the record, `BLAST-RADIUS.md`, a worked example of the gate, the Stretch options, every number |
| [CHECKS.md](CHECKS.md) | every published Tier A check, generated from the checker itself |
| [release/compose.yml](release/compose.yml) | the template release stack: Caddy on 8080 with its Caddyfile inline (weights 100/0), svcdesk 2.0.0 as stable and canary, `kb-index`, Prometheus with two tracks |
| [deploy-skeleton.sh](deploy-skeleton.sh) | the plumbing of `deploy.sh` - arguments, the environment and its defaults by hand, `deploy.config.yaml`, Caddy's admin API, a Prometheus query, the canary, the record, the exit codes - and no gate |
| [deploy.config.example.yaml](deploy.config.example.yaml) | the shape of `deploy.config.yaml`, on the checkpoint SLO |
| [CHANGE-template.md](CHANGE-template.md) | the shape of the `CHANGE.md` your script writes: the front matter and the prose prompts |
| [BLAST-RADIUS-template.md](BLAST-RADIUS-template.md) | the shape of `BLAST-RADIUS.md`: three sections, and Stretch 4's front matter commented out |
| [checkpoint/slo.md](checkpoint/slo.md) | the course's reference SLO, the Lab 3 baseline of `baselines: {lab3: checkpoint}` |
| [checkpoint/postmortem.md](checkpoint/postmortem.md) | the course's reference postmortem, the Lab 4 baseline of `baselines: {lab4: checkpoint}` (Stretch 4) |
| [stretch/](stretch/README.md) | the four Stretch options: an nginx mirror (1), a flagd flag (2), kind with Argo Rollouts (3), the postmortem action (4) |

## What goes where

| from this folder | where it goes |
|---|---|
| `release/compose.yml` | `release/compose.yml`, with your login and your ladder |
| `deploy-skeleton.sh` | `deploy.sh` at your repository root, executable |
| `deploy.config.example.yaml` | `deploy.config.yaml` |
| `BLAST-RADIUS-template.md` | `BLAST-RADIUS.md` |
| `CHANGE-template.md` | nowhere: your `deploy.sh` writes the records, and `itsmlab verify 6 --save` puts four of them (six with Stretch 2) under `changes/` |
| `checkpoint/` | stays here: the checker and the grader carry the same files, and `baselines:` in `itsmlab.yaml` selects them |
| `stretch/shadow/`, `stretch/flagd/` | merged into `release/compose.yml` and `deploy.sh` (Stretch 1, 2) |
| `stretch/k8s/` | `k8s/rollouts/` (Stretch 3) |

Nothing here is a solution. The skeleton is plumbing with the gate left for you - unchanged, it rolls back every
candidate, a constant strategy that fails the honest run; the templates show shapes and placeholders (`TODO`, `??`),
and an unedited template fails its checks. The checkpoint files are the course's reference work for Labs 3 and 4,
published so that nobody's Lab 6 depends on how their Lab 3 or Lab 4 went.

Everything about the checker, receipts, attempts and deadlines is in the course [README](../README.md).
