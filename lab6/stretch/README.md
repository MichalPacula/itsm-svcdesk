<!-- ai-generated: 100% - Claude Code (Opus 5.5) wrote and tested these recipes from the course's Lab 6 design; the lecturer reviews them -->
# Lab 6 Stretch - four options, any two

Each option lifts the grade band equally; any two of the four earn Stretch (R-34). The rules are RELEASE-SPEC.md
section 9; this folder has a starting point for each. The recipes were tested on 30 September 2026 with the pinned
images; the timings, the thresholds and the gate are still yours.

| option | rule | what you add | starting point |
|---|---|---|---|
| 1 `shadow` | R-29 | a mirroring proxy in the stack; `shadow:` in `deploy.config.yaml`; a shadow phase in `deploy.sh` | [shadow/compose-shadow.yml](shadow/compose-shadow.yml) |
| 2 `feature-flag` | R-31 | `flagd` in the stack; `flag:` in `deploy.config.yaml`; a flag path in `deploy.sh` | [flagd/compose-flagd.yml](flagd/compose-flagd.yml), [flagd/set-flag.sh](flagd/set-flag.sh) |
| 3 `argo-rollouts` | R-32 | `k8s/rollouts/`: the kind configuration, a Rollout, an AnalysisTemplate, two evidence files | [k8s/](k8s/) |
| 4 `postmortem-action` | R-33 | front matter and `## Postmortem action` in `BLAST-RADIUS.md`, and the commit it names | below |

## 1. Shadow traffic (R-29)

Caddy 2.11.4 cannot mirror (issue #4211), so another proxy does: this recipe uses nginx 1.30.5's `mirror`. It puts
nginx **behind** Caddy, as a third upstream called `shadow` that proxies every request to `svcdesk-stable` and a
copy of it to `svcdesk-canary`, discarding the copy's answer. Caddy's weights then switch the shadow on and off
through the admin API your script already uses, and `edge` stays the entry and the admin API (R-13):

| weights (stable, canary, shadow) | what the users get | what the candidate gets |
|---|---|---|
| `100 0 0` | 2.0.0 | nothing |
| `0 0 100` | 2.0.0, through nginx | a copy of every search, answers thrown away |
| `90 10 0` | 2.0.0 and, for 10 %, the candidate | its 10 % |
| `0 100 0` | the candidate | everything |

`edge` stays Caddy (R-02): the runner's traffic enters there and your script's weights live there, so the mirror is
a third upstream behind it, as in the table (Envoy's `request_mirror_policies` or Traefik's mirroring service would
take nginx's place the same way). `deploy.config.yaml` declares it: `shadow: {tool: nginx, min_requests: 150}`.
R-29 checks that the canary track counted at least 20 searches before the candidate answered a user - that is the
evidence, not a safe length: a hang answers up to 120 searches before it stops, so a shadow that ends before its
121st mirrored search can let a hang through to your users.

The comments in the recipe explain its four details: `$$` for every nginx variable inside a Compose `content:`
block; a `resolver` and variables in `proxy_pass`, because your script recreates `svcdesk-canary` and nginx would
otherwise mirror to the old container's address for ever; `keepalive_timeout 0`, because nginx holds a connection
until its mirror subrequest ends and a slow or hanging candidate would delay the next user's request on it; and
short timeouts on the mirror. Measured: behind the slow, the errors and the hanging candidate, users saw only
2.0.0's answers, no failure beyond `kb-index`'s own, and a p99 of about 0.22 s.

The bad candidates must be caught in the shadow: R-29 wants no user answered by a bad candidate's build and a blast
radius of at most 5. Two facts decide how long the shadow must run. The hang's counter counts mirrored searches too,
so at 40 a second it stops answering within 3 s of the mirror starting - and from then on its searches simply stop
arriving in your Prometheus. Wait for more than 120 of them before you trust the shadow. And a mirrored copy is observed like any search, so a shadow of 20 s gives the gate
about 800 canary searches: more than any weighted step.

## 2. A feature flag (R-31)

In flag mode every `svcdesk-v2-seeded` build asks flagd, on every search, whether `svcdesk-2-1` is on for it (RELEASE-SPEC.md
section 2.2). The candidate with the flag off is 2.0.0; with the flag on it is itself. A flag run therefore goes:
the candidate into `svcdesk-canary` and the weights to `0 100` while the flag is off for everyone (dark: every user
gets 2.0.0's path); then the flag on for a few per cent of searches, gated on the series with
`feature_flag_variant="on"`; then promoted (flag on for 100 %, the candidate serving everything) or rolled back (flag
off, whichever build serves).

[flagd/compose-flagd.yml](flagd/compose-flagd.yml) adds flagd v0.17.0 with the flag off and `SVCDESK_V2_FLAGS_URL`
on both svcdesk services (through `x-svcdesk`, so R-03 still holds). [flagd/set-flag.sh](flagd/set-flag.sh) is one
function, `set_flag_percent <0-100>`, to paste into `deploy.sh`: it writes a flag file with flagd's `fractional`
(`["on", p], ["off", 100 - p]`) and copies it into the container with `docker compose cp`; flagd notices within about a
second. Its comment explains the one trap measured: a file flagd cannot read makes it stop watching for good, and
every later change is silently ignored.

The flag file starts with the flag **on** for everyone, because the four Core runs are canary runs: with the flag
off every candidate behaves as 2.0.0, and a gate would promote the three bad ones. A flag run therefore begins by
turning it off. flagd reloads only a file that is world-readable and newer than the last (set-flag.sh does both).

`deploy.config.yaml` declares `flag: {name: svcdesk-2-1, steps: [{percent: 10, min_duration: 30s}, ...]}`. The
runner then adds two runs with `RELEASE_STRATEGY=flag`: the honest candidate and one bad one. Your script reads
`RELEASE_STRATEGY` and takes the flag path; the skeleton's `finish` skips its weight check in a flag run, because
there the flag, not the weights, decides who gets the candidate. In the honest flag run R-31 wants a ramp, as R-22
does for weights: at least three consecutive 5 s buckets with 1 to 60 % of the candidate's answers `on`.

## 3. Argo Rollouts on kind (R-32)

The Kubernetes track: optional, never required, and the least machine-checkable option - what is checked is that
the files agree with each other and with `deploy.config.yaml`, not that the cluster existed. The whole cluster -
kind's node with Argo Rollouts, Prometheus, `kb-index`, ten `svcdesk` pods and the traffic - peaked at about 1.5 GB
(measured); keep 2 GB free. The tools: kind v0.33.0, kubectl 1.35 and the `kubectl-argo-rollouts` plugin v1.10.0.

| from `k8s/` | to your repository |
|---|---|
| [kind-config.yaml](k8s/kind-config.yaml) | `k8s/rollouts/kind-config.yaml`, the node image line unchanged |
| [rollout.yaml](k8s/rollout.yaml) | `k8s/rollouts/rollout.yaml`: a canary of at least two `setWeight` steps and a background analysis |
| [analysistemplate.yaml](k8s/analysistemplate.yaml) | `k8s/rollouts/analysistemplate.yaml`: one Prometheus metric per SLI, your gate's thresholds, and a throughput floor |

    kind create cluster --config k8s/rollouts/kind-config.yaml
    kubectl create namespace argo-rollouts
    kubectl apply --server-side -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/download/v1.10.0/install.yaml

`--server-side` is needed: without it two of the CRDs fail with `metadata.annotations: Too long`. The node pulls the
published images itself. `kind load docker-image --name itsm-lab6 <image>` is only for an image you built, and on
Docker's containerd image store it fails on a multi-platform image with `content digest ... not found`; then
`docker save --platform linux/amd64 <image> -o image.tar` and `kind load image-archive --name itsm-lab6 image.tar`.

The rest of the cluster is yours: `kb-index` (a Deployment and a Service with your login), a Service `svcdesk` over
the pods labelled `app: svcdesk`, and a Prometheus (`prom/prometheus:v3.15.0`, with a ServiceAccount that may
`list` and `watch` pods) that scrapes every svcdesk pod every 5 s and keeps the two pod labels the template selects
by:

    scrape_configs:
      - job_name: svcdesk
        scrape_interval: 5s
        kubernetes_sd_configs: [{role: pod, namespaces: {names: [default]}}]
        relabel_configs:
          - {source_labels: [__meta_kubernetes_pod_label_app, __meta_kubernetes_pod_container_port_name], regex: svcdesk;http, action: keep}
          - {source_labels: [__meta_kubernetes_pod_label_rollouts_pod_template_hash], target_label: rollouts_pod_template_hash}
          - {source_labels: [__meta_kubernetes_pod_name], target_label: pod}

Then the users: 40 searches a second from inside the cluster, **one connection per request**. A kept-alive
connection stays on the pod it first reached, so a canary created later would see almost nothing, and
`kubectl port-forward` reaches one pod. oha does it:

    kubectl run traffic --image=ghcr.io/hatoo/oha:1.16.0 --restart=Never -- -z 30m -q 40 --latency-correction \
      --disable-keepalive -t 1s --no-tui 'http://svcdesk:8080/kb/search?q=itsmlab'

Release the honest candidate and the **hang** (`kubectl argo rollouts set image svcdesk svcdesk=<image>`; the
published tags carry the seed `practice`, so `itsmlab release 6` tells you which is which). The bad release must be the
hang (R-32): a template that watches only the error and slow shares aborts the other two and promotes the hang, whose
searches are never observed. After each release:

    kubectl get rollout,analysisrun -o json > k8s/rollouts/evidence/honest.json     # then bad.json

The honest file must show an `AnalysisRun` `Successful` and the Rollout healthy on the candidate's image (about 70 s:
the two pauses and the promotion); the bad one - the hang - an `AnalysisRun` `Failed` and the Rollout aborted. To start each
release from 2.0.0, `kubectl delete rollout svcdesk` and apply `rollout.yaml` again (its AnalysisRuns go with it).
Measured with the recipe and the checkpoint's thresholds: the errors and the slow candidate aborted about 21 s after
`set image`, at the first measurement; the hang 30-36 s after, about 10 s after it stopped answering.

The template's comments explain three traps, each measured: a first measurement at once reads an empty result and
aborts an honest release (hence `initialDelay`); the SLIs alone promote the hang, whose searches are never observed
(hence the throughput floor); and `rate()` of a pod a few seconds old reads far below its true rate (hence
`irate()`). No data - an empty result or NaN - is a failed measurement, never a pass.

## 4. The postmortem action (R-33)

Lab 4's postmortem ended with action items. Implement one of them in this release process and show it by commit.
The Action Items table of your declared Lab 4 baseline - your accepted Lab 4 submission's `postmortem.md`
(`baselines: {lab4: student}`) or the course's [../checkpoint/postmortem.md](../checkpoint/postmortem.md)
(`{lab4: checkpoint}`) - has a Bug column; pick a row your release process can honestly implement.

1. Make the change in its own commit - it must change `deploy.sh`, `deploy.config.yaml` or a file under `release/`
   - and push it; it must be an ancestor of the commit you submit.
2. Put the front matter at the very top of `BLAST-RADIUS.md` (the template has it commented out):

       ---
       lab6_blast_radius:
         postmortem_action: {bug: <the row's Bug, as written>, commit: <the full 40-character sha, from git rev-parse>}
       ---

   and your AI-disclosure line on the line after the closing `---`. The row's Action Item text, quoted in full, names
   it too (any row, RELEASE-SPEC R-33), and it is the way to name a row whose Bug cell has no id (`none`, `-`,
   empty): `bug: "Keep a runbook step for checkout pages"`. A placeholder such as `none` names no row and fails; so
   does an id or text that more than one row has.
3. Write `## Postmortem action`, at least 400 characters: what the postmortem found, what the action item asked for,
   what your commit does about it, and how a run of your `deploy.sh` shows it working - or where it stops short.

The row is your choice, and the section is read by the lecturer.
