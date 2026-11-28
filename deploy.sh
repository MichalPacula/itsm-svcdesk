#!/usr/bin/env bash
# ai-generated: 40% - the course's skeleton (plumbing); Claude Code wrote the gate, the flag path, the safety trap and the record prose
#
# deploy.sh - releases a svcdesk candidate as a weighted canary (or, with RELEASE_STRATEGY=flag, dark behind a
# feature flag) and decides by itself: promote or roll back.
#
#   ./deploy.sh <candidate image reference>          # e.g. ghcr.io/swasik/svcdesk-v2-seeded:2.1.0-rc.1
#
# Exit status (R-15): 0 = promoted, 3 = rolled back; 1 = the script failed (a run without an outcome).
# Plan and thresholds: deploy.config.yaml. Run by hand against `docker compose -f release/compose.yml up -d --wait`
# it needs bash 4+, curl, jq, yq v4 and Compose v2. It never reads stdin: nobody is there to answer (R-12).
set -euo pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "deploy.sh: needs bash 4 or newer (macOS ships 3.2: brew install bash, or run it with itsmlab release 6)" >&2
  exit 1
fi

# --- arguments ----------------------------------------------------------------------------------------------------
if [[ $# -ne 1 || -z ${1:-} || $1 == -* ]]; then
  echo "usage: ./deploy.sh <candidate image reference>" >&2
  exit 1
fi
CANDIDATE=$1                               # the reference exactly as given: it goes into CHANGE.md verbatim (R-25)

# --- environment (R-13); the defaults are for running by hand -----------------------------------------------------
# COMPOSE_FILE: the course sets your stack plus its override; use `docker compose` without -f and -p.
export COMPOSE_FILE=${COMPOSE_FILE:-release/compose.yml}
# COMPOSE_PROJECT_NAME: the course sets it. Unset, Compose takes `name:` from release/compose.yml (svcdesk-release
# in the template), which is the project `docker compose -f release/compose.yml up` started. Leave it unset by hand
# unless you started the stack with -p.
# PROMETHEUS_URL: the course sets http://prometheus:9090. By hand: the port release/compose.yml publishes.
PROMETHEUS_URL=${PROMETHEUS_URL:-http://127.0.0.1:${PROMETHEUS_PORT:-9090}}
# CADDY_ADMIN_URL: the course sets http://edge:2019. By hand it is unset, because the template does not publish the
# admin API on your machine (and should not: it can reconfigure the proxy). Unset, every admin call runs curl
# INSIDE the edge container, `docker compose exec -T edge curl http://127.0.0.1:2019/...`: the same API, reached
# from where it listens. Set it yourself only if you publish the port on loopback and point it there.
CADDY_ADMIN_URL=${CADDY_ADMIN_URL:-}
CADDY_SERVICE=${CADDY_SERVICE:-edge}       # the compose service that runs caddy:2.11.4 (exec mode only)
# RELEASE_RECORD_DIR: the course gives an empty directory per run. By hand: a new temporary directory, printed at
# the end (never under changes/: that is for the four runs `itsmlab verify 6 --save` records, R-26).
if [[ -z ${RELEASE_RECORD_DIR:-} ]]; then
  RELEASE_RECORD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/lab6-change.XXXXXX")
fi
RELEASE_STRATEGY=${RELEASE_STRATEGY:-canary}   # canary, or flag in Stretch 2's runs (R-31)
CONFIG_FILE=${CONFIG_FILE:-deploy.config.yaml}

# --- logging and time -----------------------------------------------------------------------------------------------
# Everything the script says goes to stderr, so that helpers can print values on stdout for $(...). The course keeps
# both streams as run.log (R-26): say what you read and what you decided, with the numbers.
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }        # ISO 8601 UTC with Z (R-23)
now_s() { date -u +%s; }
STARTED=$(now_utc)
STARTED_S=$(now_s)
elapsed_s() { echo $(( $(now_s) - STARTED_S )); }

# calc <expression>: floating-point arithmetic, which bash does not have.   calc '10 * (1 - 0.995)'  ->  0.05
calc() { awk "BEGIN { printf \"%.10g\n\", ($1) }"; }
# check <condition>: true when the awk condition holds.                     if check "$share > $threshold"; then ...
check() { awk "BEGIN { exit !($1) }"; }

# dur_seconds <Prometheus duration>: 45s -> 45, 1m30s -> 90, 500ms -> 0.5 (R-07: durations are Prometheus durations)
dur_seconds() {
  local d=$1 total=0 n u
  [[ $d =~ ^([0-9]+(ms|s|m|h|d|w|y))+$ ]] || die "not a Prometheus duration: '$d'"
  while [[ $d =~ ^([0-9]+)(ms|s|m|h|d|w|y)(.*)$ ]]; do
    n=${BASH_REMATCH[1]}; u=${BASH_REMATCH[2]}; d=${BASH_REMATCH[3]}
    case $u in
      ms) total=$(calc "$total + $n / 1000") ;;
      s) total=$(calc "$total + $n") ;;
      m) total=$(calc "$total + $n * 60") ;;
      h) total=$(calc "$total + $n * 3600") ;;
      d) total=$(calc "$total + $n * 86400") ;;
      w) total=$(calc "$total + $n * 604800") ;;
      y) total=$(calc "$total + $n * 31536000") ;;
    esac
  done
  echo "$total"
}

# --- tools ------------------------------------------------------------------------------------------------------------
for tool in curl jq yq docker awk; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is missing (R-12 lists what the checker image has; by hand, install it or use itsmlab release 6)"
done
yq --version 2>&1 | grep -q 'mikefarah' || die "yq is not mikefarah's yq v4 (https://github.com/mikefarah/yq): $(yq --version 2>&1 | head -n 1)"
docker compose version >/dev/null 2>&1 || die "docker compose (Compose v2) is missing"

# --- deploy.config.yaml (R-07, R-11) ----------------------------------------------------------------------------------
[[ -f $CONFIG_FILE ]] || die "$CONFIG_FILE not found: copy deploy.config.example.yaml to deploy.config.yaml and fill it in"

# cfg <path below lab6_deploy>: one value of the file, or an error when it is missing or null.
cfg() {
  local v
  v=$(yq -e ".lab6_deploy.$1" "$CONFIG_FILE" 2>/dev/null) || die "$CONFIG_FILE: lab6_deploy.$1 is missing or null (R-07)"
  printf '%s\n' "$v"
}

SLO_WINDOW=$(cfg slo.window)
AVAILABILITY_OBJECTIVE=$(cfg slo.availability.objective)
LATENCY_OBJECTIVE=$(cfg slo.latency.objective)
LATENCY_THRESHOLD_S=$(cfg slo.latency.threshold_seconds)
AVAILABILITY_MAX_BURN=$(cfg gate.availability.max_burn_rate)
LATENCY_MAX_BURN=$(cfg gate.latency.max_burn_rate)
MIN_REQUESTS=$(cfg gate.min_requests)
interval=$(cfg gate.interval)
INTERVAL_S=$(dur_seconds "$interval")
timeout=$(cfg timeout)
TIMEOUT_S=$(dur_seconds "$timeout")
mapfile -t STEP_WEIGHTS < <(yq '.lab6_deploy.steps[].weight' "$CONFIG_FILE")
mapfile -t step_durations < <(yq '.lab6_deploy.steps[].min_duration' "$CONFIG_FILE")
(( ${#STEP_WEIGHTS[@]} > 0 )) || die "$CONFIG_FILE: lab6_deploy.steps is empty (R-10)"
STEP_MIN_S=()                              # STEP_WEIGHTS[i] per cent for at least STEP_MIN_S[i] seconds
for d in "${step_durations[@]}"; do
  STEP_MIN_S+=("$(dur_seconds "$d")")
done

# time_left_s: seconds until your own deadline (lab6_deploy.timeout). The course kills the script at 180 s, and a
# killed run has no outcome (R-15): leave yourself the time to roll back and write the record.
time_left_s() { calc "$TIMEOUT_S - $(elapsed_s)"; }

# --- the stack ----------------------------------------------------------------------------------------------------------
# stack_curl <curl arguments...>: curl as seen from inside the stack's network. Run by the course the script is on
# that network already; by hand (CADDY_ADMIN_URL unset) it runs inside the edge container, which has curl.
stack_curl() {
  if [[ -n $CADDY_ADMIN_URL ]]; then
    curl "$@"
  else
    docker compose exec -T "$CADDY_SERVICE" curl "$@"
  fi
}

# caddy_admin <METHOD> <path> [<content type> <body>]: one call of Caddy's admin API; prints the answer.
caddy_admin() {
  local method=$1 path=$2 base=${CADDY_ADMIN_URL:-http://127.0.0.1:2019}
  local args=(-sS --fail-with-body --max-time 10 -X "$method")
  if [[ $# -ge 4 ]]; then
    args+=(-H "Content-Type: $3" --data-binary "$4")
  fi
  stack_curl "${args[@]}" "${base%/}$path"
}

# The stack as Compose resolves it (with the course's override, when the course runs the script).
STACK_JSON=$(docker compose config --format json) || die "docker compose config failed for COMPOSE_FILE=$COMPOSE_FILE"

# The Caddyfile is the one in release/compose.yml (the config named $CADDYFILE_CONFIG, as `docker compose config`
# resolves it); set_weights changes the numbers after weighted_round_robin and nothing else, so the stack's file
# and what the script loads never drift apart. Keep `admin 0.0.0.0:2019` in it: POST /load replaces the WHOLE
# configuration, the admin listener included, and without that line the admin API moves to the container's own
# localhost, where the course's runner no longer reaches it.
CADDYFILE_CONFIG=${CADDYFILE_CONFIG:-caddyfile}
CADDYFILE_TEMPLATE=$(jq -er --arg c "$CADDYFILE_CONFIG" '.configs[$c].content' <<<"$STACK_JSON") \
  || die "no config '$CADDYFILE_CONFIG' with inline content in the stack (R-01: configuration goes in through configs: content:)"
n=$(grep -cE 'weighted_round_robin([[:space:]]+[0-9]+)+' <<<"$CADDYFILE_TEMPLATE" || true)
[[ $n == 1 ]] || die "the Caddyfile must have exactly one 'lb_policy weighted_round_robin <weights>' line (it has $n)"

# caddyfile_with_weights <w1> <w2> ...: the stack's Caddyfile with these weights.
caddyfile_with_weights() {
  sed -E "s/weighted_round_robin([[:space:]]+[0-9]+)+/weighted_round_robin $*/" <<<"$CADDYFILE_TEMPLATE"
}

# get_weights: the weights Caddy runs now, space-separated in upstream order, e.g. "90 10".
# weights_by_upstream: the same as lines "<upstream> <weight>", e.g. "svcdesk-canary:8080 10".
WRR='[.. | objects | select(.handler? == "reverse_proxy" and .load_balancing.selection_policy.policy? == "weighted_round_robin")] | first // empty'
get_weights() {
  caddy_admin GET /config/ | jq -r "$WRR"' | .load_balancing.selection_policy.weights | map(tostring) | join(" ")'
}
weights_by_upstream() {
  caddy_admin GET /config/ \
    | jq -r "$WRR"' | [.upstreams, .load_balancing.selection_policy.weights] | transpose[] | "\(.[0].dial) \(.[1])"'
}

# set_weights <stable> <canary>: load the Caddyfile with these weights (whole numbers, in upstream order; a stack
# with a third upstream, such as Stretch 1's recipe, passes three). Refuses all-zero weights (R-06: Caddy 2.11.4
# then answers no request at all), then reads the weights back and fails unless Caddy runs exactly these.
set_weights() {
  local w sum=0 got body
  (( $# >= 2 )) || die "set_weights needs one weight per upstream, e.g. set_weights 90 10"
  for w in "$@"; do
    [[ $w =~ ^[0-9]+$ ]] || die "set_weights: '$w' is not a whole number"
    sum=$(( sum + w ))
  done
  (( sum > 0 )) || die "set_weights $*: refused - with every weight at 0 Caddy 2.11.4 answers no request at all (R-06)"
  body=$(caddyfile_with_weights "$@")
  [[ -n $body ]] || die "set_weights: empty Caddyfile"
  caddy_admin POST /load text/caddyfile "$body" >/dev/null \
    || { log "set_weights $*: Caddy refused the configuration"; return 1; }
  got=$(get_weights) || { log "set_weights $*: could not read the weights back"; return 1; }
  [[ $got == "$*" ]] || { log "set_weights $*: Caddy runs '$got'"; return 1; }
  log "weights now $*"
}

# start_canary <image>: put an image into svcdesk-canary, the one command R-14 allows for it. Only svcdesk-canary is
# recreated; it keeps whatever weight Caddy gives it (put it at 0 first). Waits until the new container answers
# /health. Your own requests to svcdesk-canary are not the users' (R-14), but a search you send counts towards the
# hang's onset like any other (RELEASE-SPEC.md R-30).
start_canary() {
  local image=$1 i
  CANARY_IMAGE=$image docker compose up -d --no-deps --wait svcdesk-canary >&2 \
    || { log "start_canary: compose could not start svcdesk-canary with $image"; return 1; }
  for i in $(seq 1 30); do
    if stack_curl -fsS --max-time 2 http://svcdesk-canary:8080/health >/dev/null 2>&1; then
      log "svcdesk-canary runs $image"
      return 0
    fi
    sleep 1
  done
  log "start_canary: svcdesk-canary did not answer /health within 30 s"
  return 1
}

# --- the feature flag (R-31; from the course's stretch/flagd/set-flag.sh) -------------------------------------------
HAS_FLAGD=$(jq -r '.services | has("flagd")' <<<"$STACK_JSON")
FLAG_NAME=$(yq '.lab6_deploy.flag.name // "svcdesk-2-1"' "$CONFIG_FILE")

# set_flag_percent <0-100>: the flag on for that share of searches. flagd reads the file as another user and stops
# watching after one failed read, and reloads only a newer file: so a fresh, world-readable one every time.
set_flag_percent() {
  local p=$1 f
  [[ $p =~ ^[0-9]+$ ]] && (( p <= 100 )) || die "set_flag_percent: '$p' is not a whole number from 0 to 100"
  f=$(mktemp)
  jq -n --arg name "$FLAG_NAME" --argjson p "$p" '{flags: {($name): {state: "ENABLED",
    variants: {on: true, off: false}, defaultVariant: "off",
    targeting: {fractional: [["on", $p], ["off", (100 - $p)]]}}}}' >"$f"
  chmod 644 "$f"
  if ! docker compose cp "$f" flagd:/etc/flagd/flags.json >/dev/null 2>&1; then
    rm -f "$f"
    log "set_flag_percent $p: docker compose cp into flagd failed"
    return 1
  fi
  rm -f "$f"
  log "flag $FLAG_NAME on for $p % of searches"
}

# flag_is <true|false>: waits until flagd answers that for each of a few targeting keys (it reloads within about 1 s).
flag_is() {
  local want=$1 try key got ok
  for try in $(seq 1 10); do
    ok=1
    for key in check-a check-b check-c; do
      got=$(stack_curl -sS --max-time 2 -X POST -H "Content-Type: application/json" \
        -d "{\"context\":{\"targetingKey\":\"$key-$try\"}}" \
        "http://flagd:8016/ofrep/v1/evaluate/flags/$FLAG_NAME" 2>/dev/null | jq -r '.value' 2>/dev/null) || got=""
      [[ $got == "$want" ]] || { ok=0; break; }
    done
    (( ok )) && return 0
    sleep 1
  done
  return 1
}

# --- Prometheus -----------------------------------------------------------------------------------------------------
# prom_query <PromQL> [<time>]: one instant query against your Prometheus, evaluated now or at <time> (Unix seconds).
# The query must return exactly one number (use sum(...) around a vector). Prints it and returns:
#   0  a number (possibly +Inf);
#   1  Prometheus did not answer, refused the query, or returned more than one series;
#   2  NO DATA: an empty result, or NaN (0 divided by 0: nothing to count yet).
# 2 is not a pass and not a failure: what it means for your gate is your decision (the empty-data case, R-28).
# Under set -e, call it inside `if` or with `||`, never bare:
#   if share=$(prom_query "$q"); then ...; else rc=$?; ...; fi
# Two numbers that belong together - a count and its 5xx or its le bucket - must come from the same scrape: read them
# in one query, or give every query of one look the same <time>, a second or two in the past (trap 4):
#   at=$(( $(now_s) - 2 )); n=$(prom_query "$q_all" "$at") && bad=$(prom_query "$q_5xx" "$at") || ...
prom_query() {
  local body n value
  local -a at=()
  [[ -n ${2:-} ]] && at=(--data-urlencode "time=$2")
  body=$(curl -sS --fail-with-body --max-time 5 "${PROMETHEUS_URL%/}/api/v1/query" --data-urlencode "query=$1" \
    ${at[@]+"${at[@]}"} 2>&1) \
    || { log "prom_query: no answer from $PROMETHEUS_URL, or an error: ${body:0:300}"; return 1; }
  [[ $(jq -r '.status' <<<"$body" 2>/dev/null) == success ]] \
    || { log "prom_query: ${body:0:300}"; return 1; }
  case $(jq -r '.data.resultType' <<<"$body") in
    scalar) value=$(jq -r '.data.result[1]' <<<"$body") ;;
    vector)
      n=$(jq '.data.result | length' <<<"$body")
      (( n == 0 )) && return 2
      (( n == 1 )) || { log "prom_query: $n series, expected one (aggregate with sum): $1"; return 1; }
      value=$(jq -r '.data.result[0].value[1]' <<<"$body") ;;
    *) log "prom_query: a range or string result, expected one number: $1"; return 1 ;;
  esac
  [[ $value == NaN ]] && return 2
  printf '%s\n' "$value"
}

# --- the change record (R-23, R-24, R-27) ---------------------------------------------------------------------------
# The classification of this change, the same for every run (record_body argues it).
CHANGE_TYPE=standard             # standard | normal | emergency
RISK=low                         # low | medium | high
ROLLBACK_PLAN="Caddy weights back to 100/0 (stable/canary) in one admin API call; svcdesk 2.0.0 keeps running throughout and is never recreated"
if [[ $RELEASE_STRATEGY == flag ]]; then
  ROLLBACK_PLAN="Flag svcdesk-2-1 off for every search, then Caddy weights back to 100/0 (stable/canary); svcdesk 2.0.0 keeps running throughout"
fi

STABLE_IMAGE=$(jq -r '.services["svcdesk-stable"].image // empty' <<<"$STACK_JSON")
[[ -n $STABLE_IMAGE ]] || die "the stack has no service svcdesk-stable (R-01)"

ACTIONS=()
RECORD_WRITTEN=0

# yaml_str <text>: a quoted YAML string (a JSON string is one).
yaml_str() { jq -Rn --arg s "$1" '$s'; }

# record_action <autonomy> <what the script did> [<approval>]: one entry of `actions`, stamped now. The autonomy
# ladder of Lecture 6: read-only, suggest, approve-then-act, closed-loop. approve-then-act needs the approval that
# existed before the run (a change ticket, a CAB decision): nobody can approve during it (R-24).
record_action() {
  local autonomy=$1 text=$2 approval=${3:-} entry
  case $autonomy in
    read-only|suggest|approve-then-act|closed-loop) ;;
    *) die "record_action: autonomy '$autonomy' is not one of read-only, suggest, approve-then-act, closed-loop" ;;
  esac
  entry="{at: $(now_utc), action: $(yaml_str "$text"), autonomy: $autonomy"
  if [[ $autonomy == approve-then-act ]]; then
    [[ ${#approval} -ge 5 ]] || die "record_action: approve-then-act needs the approval it acts on (R-24)"
    entry+=", approval: $(yaml_str "$approval")"
  fi
  ACTIONS+=("$entry}")
  log "action [$autonomy] $text"
}

# record_body: the prose below the front matter (R-27): the same reasoning for every run, then what this run saw.
record_body() {
  cat <<'EOF'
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
EOF
  printf '\n## This run\n\n%s\n' "$RUN_SUMMARY"
}

# write_record <promoted|rolled-back> <reason>: $RELEASE_RECORD_DIR/CHANGE.md with R-23's front matter.
write_record() {
  local outcome=$1 reason=$2 finished a
  finished=$(now_utc)
  case $CHANGE_TYPE in standard|normal|emergency) ;; *) log "WARNING: change_type '$CHANGE_TYPE' is not standard, normal or emergency" ;; esac
  case $RISK in low|medium|high) ;; *) log "WARNING: risk '$RISK' is not low, medium or high" ;; esac
  (( ${#ROLLBACK_PLAN} >= 20 )) || log "WARNING: rollback_plan is shorter than 20 characters"
  (( ${#reason} >= 10 )) || log "WARNING: reason is shorter than 10 characters"
  (( ${#ACTIONS[@]} >= 3 )) || log "WARNING: ${#ACTIONS[@]} actions recorded; R-24 wants at least three"
  mkdir -p "$RELEASE_RECORD_DIR"
  {
    echo "---"
    echo "lab6_change:"
    echo "  id: CHG-${STARTED//[-:]/}"
    echo "  candidate: $(yaml_str "$CANDIDATE")"
    echo "  stable: $(yaml_str "$STABLE_IMAGE")"
    echo "  strategy: $RELEASE_STRATEGY"
    echo "  change_type: $CHANGE_TYPE"
    echo "  risk: $RISK"
    echo "  rollback_plan: $(yaml_str "$ROLLBACK_PLAN")"
    echo "  started: $STARTED"
    echo "  finished: $finished"
    echo "  outcome: $outcome"
    echo "  reason: $(yaml_str "$reason")"
    echo "  actions:"
    for a in "${ACTIONS[@]}"; do
      echo "    - $a"
    done
    echo "---"
    record_body
  } >"$RELEASE_RECORD_DIR/CHANGE.md"
  RECORD_WRITTEN=1
  log "record: $RELEASE_RECORD_DIR/CHANGE.md"
}

# finish <promoted|rolled-back> <reason>: write the record and exit 0 or 3 (R-15). Call it only once the routing it
# reports is in place. In a canary run it checks Caddy first - promoted: every upstream but svcdesk-canary at 0;
# rolled back: svcdesk-canary at 0 - and exits 1, a run without an outcome, when the weights disagree.
finish() {
  local outcome=$1 reason=$2 weights canary others
  case $outcome in promoted|rolled-back) ;; *) die "finish: the outcome is promoted or rolled-back, not '$outcome'" ;; esac
  if [[ $RELEASE_STRATEGY == canary ]]; then
    weights=$(weights_by_upstream) || die "finish: could not read Caddy's weights"
    canary=$(awk '$1 == "svcdesk-canary:8080" { print $2 }' <<<"$weights")
    others=$(awk '$1 != "svcdesk-canary:8080" { s += $2 } END { print s + 0 }' <<<"$weights")
    if [[ $outcome == promoted ]] && ! (( ${canary:-0} > 0 && others == 0 )); then
      die "finish promoted, but Caddy's weights are: $(tr '\n' ' ' <<<"$weights")- the stable build still takes requests"
    fi
    if [[ $outcome == rolled-back ]] && (( ${canary:-0} != 0 )); then
      die "finish rolled-back, but Caddy's weights are: $(tr '\n' ' ' <<<"$weights")- the candidate still takes requests"
    fi
  fi
  if [[ $RELEASE_STRATEGY == flag ]]; then
    weights=$(weights_by_upstream) || die "finish: could not read Caddy's weights"
    canary=$(awk '$1 == "svcdesk-canary:8080" { print $2 }' <<<"$weights")
    others=$(awk '$1 != "svcdesk-canary:8080" { s += $2 } END { print s + 0 }' <<<"$weights")
    if [[ $outcome == promoted ]]; then
      (( ${canary:-0} > 0 && others == 0 )) || die "finish promoted, but the stable build still takes requests"
      flag_is true || die "finish promoted, but the flag is not on"
    else
      (( ${canary:-0} == 0 )) || flag_is false || die "finish rolled-back, but the candidate serves with the flag on"
    fi
  fi
  RUN_SUMMARY="Candidate $CANDIDATE was $outcome after $(elapsed_s) s: $reason."
  write_record "$outcome" "$reason"
  log "outcome: $outcome - $reason ($(elapsed_s) s)"
  if [[ $outcome == promoted ]]; then exit 0; else exit 3; fi
}

# A script that dies while the candidate holds traffic must not leave it there: whatever ends the script before
# finish, the weights go back to the stable build. The exit status stays what it was (not 3: this is no decision).
SHIFTED=0
on_exit() {
  local rc=$?
  if (( RECORD_WRITTEN == 0 )); then
    log "exited with status $rc before finish: no record, no outcome (R-15, R-23)"
    if (( SHIFTED == 1 )); then
      log "safety net: weights back to 100/0"
      if [[ $RELEASE_STRATEGY == flag ]]; then
        set_flag_percent 0 || log "safety net: could not turn the flag off"
      fi
      set_weights 100 0 || log "safety net: could not set the weights"
    fi
  fi
}
trap on_exit EXIT
trap 'exit 1' INT TERM HUP

log "candidate $CANDIDATE, stable $STABLE_IMAGE, strategy $RELEASE_STRATEGY"
log "config: SLO window $SLO_WINDOW; availability $AVAILABILITY_OBJECTIVE (max burn $AVAILABILITY_MAX_BURN);" \
    "latency $LATENCY_OBJECTIVE under ${LATENCY_THRESHOLD_S}s (max burn $LATENCY_MAX_BURN);" \
    "min_requests $MIN_REQUESTS; interval ${INTERVAL_S}s; timeout ${TIMEOUT_S}s;" \
    "steps ${STEP_WEIGHTS[*]} % for ${STEP_MIN_S[*]} s"
log "Prometheus $PROMETHEUS_URL; Caddy admin ${CADDY_ADMIN_URL:-via docker compose exec $CADDY_SERVICE}"

# =====================================================================================================================
# The gate
# =====================================================================================================================
# A step gives the candidate a share of the searches: a Caddy weight in a canary run; in a flag run the percentage of
# the flag, with the candidate serving everything and dark for the rest. Every interval the gate looks at what that
# share did since the step began.
#   fail  - 5xx share or slow share above max_burn_rate x (1 - objective), on at least min_bad_requests bad searches;
#         - the share's searches stopped arriving (a hung candidate is never observed: silence is a failure);
#         - its counters went backwards (it restarted), Prometheus stayed unusable, or time ran out.
#   pass  - min_duration over, min_requests searches seen, both shares within threshold, arrivals checked.
#   else  - keep waiting.
# After the last step passes: promote. Any failure: roll back.

case $RELEASE_STRATEGY in
  canary) ;;
  flag)
    [[ $HAS_FLAGD == true ]] || die "a flag run needs the service flagd in the stack"
    mapfile -t STEP_WEIGHTS < <(yq '.lab6_deploy.flag.steps[].percent' "$CONFIG_FILE")
    mapfile -t step_durations < <(yq '.lab6_deploy.flag.steps[].min_duration' "$CONFIG_FILE")
    (( ${#STEP_WEIGHTS[@]} > 0 )) || die "$CONFIG_FILE: lab6_deploy.flag.steps is empty"
    STEP_MIN_S=()
    for d in "${step_durations[@]}"; do STEP_MIN_S+=("$(dur_seconds "$d")"); done
    log "flag run: flag steps ${STEP_WEIGHTS[*]} % for ${STEP_MIN_S[*]} s"
    ;;
  *) die "RELEASE_STRATEGY=$RELEASE_STRATEGY: not canary or flag" ;;
esac
for p in "${STEP_WEIGHTS[@]}"; do
  [[ $p =~ ^[0-9]+$ ]] && (( p >= 1 && p <= 99 )) || die "$CONFIG_FILE: a step's share must be from 1 to 99, not '$p'"
done

MIN_BAD=$(cfg gate.min_bad_requests)
stall_window=$(cfg gate.stall_window)
STALL_WINDOW_S=$(printf '%.0f' "$(dur_seconds "$stall_window")")
STALL_MIN_RATIO=$(cfg gate.stall_min_ratio)
STALL_MIN_EXPECTED=$(cfg gate.stall_min_expected)
max_blind=$(cfg gate.max_blind)
MAX_BLIND_S=$(printf '%.0f' "$(dur_seconds "$max_blind")")

AVAILABILITY_THRESHOLD=$(calc "$AVAILABILITY_MAX_BURN * (1 - $AVAILABILITY_OBJECTIVE)")
LATENCY_THRESHOLD_SHARE=$(calc "$LATENCY_MAX_BURN * (1 - $LATENCY_OBJECTIVE)")

QUERY_LAG_S=2          # every number of one look is read at the same instant, this far in the past (one scrape each)
SCRAPE_S=5             # the stack's scrape interval: a window must start this far into a step to lie inside it
DEADLINE_RESERVE_S=10  # time kept for the rollback and the record before the script's own timeout

# Prometheus writes a whole-number boundary with ".0" (le="1.0").
LE=$(awk -v t="$LATENCY_THRESHOLD_S" 'BEGIN { s = sprintf("%.10g", t); if (s !~ /\./) s = s ".0"; print s }')
SEL_CANARY='job="svcdesk", track="canary", http_route="/kb/search"'
# The gated searches, and the reference that shows how much traffic there is beside them.
if [[ $RELEASE_STRATEGY == canary ]]; then
  SEL_GATED=$SEL_CANARY
  SEL_REF='job="svcdesk", track="stable", http_route="/kb/search"'
else
  SEL_GATED="$SEL_CANARY, feature_flag_variant=\"on\""
  SEL_REF="$SEL_CANARY, feature_flag_variant=\"off\""
fi
M=http_server_request_duration_seconds
# "or vector(0)": no series means none were counted. Silence is judged by the arrival check, not by the shares.
Q_N="sum(${M}_count{$SEL_GATED}) or vector(0)"
Q_ERR="sum(${M}_count{$SEL_GATED, http_response_status_code=~\"5..\"}) or vector(0)"
Q_SLOW="(sum(${M}_count{$SEL_GATED}) or vector(0)) - (sum(${M}_bucket{$SEL_GATED, le=\"$LE\"}) or vector(0))"
Q_REF_N="sum(${M}_count{$SEL_REF}) or vector(0)"
Q_LADDER="count(${M}_bucket{job=\"svcdesk\", track=\"stable\", le=\"$LE\"})"
Q_CANARY_SCRAPED='timestamp(up{job="svcdesk", track="canary"}) and (up{job="svcdesk", track="canary"} == 1)'

log "gate: 5xx share <= $AVAILABILITY_THRESHOLD, share over ${LE}s <= $LATENCY_THRESHOLD_SHARE, at least $MIN_BAD bad" \
    "to fail, $MIN_REQUESTS searches to pass; arrivals over ${STALL_WINDOW_S}s >= $STALL_MIN_RATIO of expected"

percent() { awk -v b="$1" -v n="$2" 'BEGIN { if (n > 0) printf "%.1f %%", 100 * b / n; else printf "no data" }'; }

# set_share <step> <percent>: give the candidate that share of the searches.
set_share() {
  if [[ $RELEASE_STRATEGY == canary ]]; then
    set_weights $(( 100 - $2 )) "$2" || return 1
    record_action closed-loop "set weights $(( 100 - $2 ))/$2 (step $1)"
  else
    set_flag_percent "$2" || return 1
    record_action closed-loop "set the flag $FLAG_NAME on for $2 % of searches (step $1)"
  fi
}

# roll_back <reason>: the stable build takes every request again (in a flag run the flag goes off first), then the
# record and exit 3.
roll_back() {
  local reason=$1 i
  log "ROLL BACK: $reason"
  if [[ $RELEASE_STRATEGY == flag ]]; then
    if set_flag_percent 0; then
      record_action closed-loop "set the flag $FLAG_NAME off for every search (roll back)"
    else
      log "could not turn the flag off: the weights alone take the candidate out"
    fi
  fi
  for i in 1 2 3 4 5; do
    if set_weights 100 0; then
      SHIFTED=0
      record_action closed-loop "set weights 100/0 (roll back): $reason"
      finish rolled-back "$reason"
    fi
    sleep 1
  done
  die "could not set the weights back to 100/0"
}

# read_counts <unix time>: C_N, C_ERR, C_SLOW (the gated searches, their 5xx and slow ones) and R_N (the reference's
# searches) at that instant.
read_counts() {
  C_N=$(prom_query "$Q_N" "$1") \
    && C_ERR=$(prom_query "$Q_ERR" "$1") \
    && C_SLOW=$(prom_query "$Q_SLOW" "$1") \
    && R_N=$(prom_query "$Q_REF_N" "$1")
}

# run_step <number> <percent> <min seconds>: returns when the step passed; rolls back (and exits) when it failed.
run_step() {
  local step=$1 share=$2 min_s=$3
  local start at now last_good base_n base_err base_slow n err slow cur_n cur_ref arrived expected arrivals_ok
  local where="at weight $share (step $step)"
  [[ $RELEASE_STRATEGY == flag ]] && where="with the flag at $share % (step $step)"

  read_counts "$(now_s)" || roll_back "no baseline from Prometheus before step $step"
  base_n=$C_N; base_err=$C_ERR; base_slow=$C_SLOW
  record_action read-only "read the candidate's counters before step $step: $base_n searches"

  SHIFTED=1
  set_share "$step" "$share" || roll_back "the share could not be set $where"
  start=$(now_s); last_good=$start

  while true; do
    sleep "$INTERVAL_S"
    now=$(now_s)
    check "$(time_left_s) > $DEADLINE_RESERVE_S" || roll_back "deadline: the gate had not passed every step in time, $where"
    at=$(( now - QUERY_LAG_S ))
    (( at > start )) || continue

    if ! read_counts "$at"; then
      (( now - last_good < MAX_BLIND_S )) || roll_back "no usable answer from Prometheus for $(( now - last_good )) s $where"
      continue
    fi
    last_good=$now
    cur_n=$C_N; cur_ref=$R_N
    check "$C_N >= $base_n" || roll_back "the candidate's counters went backwards (it restarted) $where"
    n=$(calc "$C_N - $base_n"); err=$(calc "$C_ERR - $base_err"); slow=$(calc "$C_SLOW - $base_slow")
    record_action read-only "read the candidate's SLIs $where: $n searches, $err 5xx ($(percent "$err" "$n")), $slow over ${LE}s ($(percent "$slow" "$n"))"

    if check "$err >= $MIN_BAD && $err > $AVAILABILITY_THRESHOLD * $n"; then
      roll_back "availability: $err of $n candidate searches failed ($(percent "$err" "$n")) against a threshold of $(percent "$AVAILABILITY_THRESHOLD" 1) $where"
    fi
    if check "$slow >= $MIN_BAD && $slow > $LATENCY_THRESHOLD_SHARE * $n"; then
      roll_back "latency: $slow of $n candidate searches took over ${LE}s ($(percent "$slow" "$n")) against a threshold of $(percent "$LATENCY_THRESHOLD_SHARE" 1) $where"
    fi

    # Are the candidate's searches still arriving? The reference shows how much traffic there is.
    arrivals_ok=0
    if (( at - STALL_WINDOW_S >= start + SCRAPE_S )); then
      if read_counts $(( at - STALL_WINDOW_S )); then
        arrived=$(calc "$cur_n - $C_N")
        expected=$(calc "($cur_ref - $R_N) * $share / (100 - $share)")
        if check "$expected >= $STALL_MIN_EXPECTED"; then
          if check "$arrived < $STALL_MIN_RATIO * $expected"; then
            roll_back "no data: $arrived candidate searches in ${STALL_WINDOW_S}s where about $(printf '%.0f' "$expected") were expected $where"
          fi
          arrivals_ok=1
        else
          log "arrivals: too little traffic to judge ($expected candidate searches expected in ${STALL_WINDOW_S}s)"
        fi
      fi
    fi

    if (( arrivals_ok == 1 && now - start >= min_s )) \
      && check "$n >= $MIN_REQUESTS && $err <= $AVAILABILITY_THRESHOLD * $n && $slow <= $LATENCY_THRESHOLD_SHARE * $n"; then
      PASSED="step $step $where passed with $n searches, $(percent "$err" "$n") 5xx and $(percent "$slow" "$n") over ${LE}s"
      PASSED=${PASSED/ (step $step) passed/ passed}
      log "$PASSED"
      return 0
    fi
  done
}

# 1. Nobody must see the candidate before the first step: the stable build holds every request.
weights=$(get_weights) || die "could not read Caddy's weights"
record_action read-only "read Caddy's weights: $weights"
if [[ $weights != "100 0" ]]; then
  set_weights 100 0 || die "could not set the weights"
  record_action closed-loop "set weights 100/0 before starting the candidate"
fi
# The flag decides what the candidate runs. A canary run needs it on (else a bad candidate behaves as 2.0.0 and
# passes); a flag run needs it off before the candidate sees a user.
if [[ $RELEASE_STRATEGY == flag ]]; then
  set_flag_percent 0 || roll_back "the flag could not be turned off before the release"
  record_action closed-loop "set the flag $FLAG_NAME off for every search (dark)"
  flag_is false || roll_back "flagd did not confirm that the flag is off"
  record_action read-only "read the flag from flagd: off"
elif [[ $HAS_FLAGD == true ]]; then
  if ! flag_is true; then
    set_flag_percent 100 || roll_back "the flag could not be turned on: the candidate would run dark"
    record_action closed-loop "set the flag $FLAG_NAME on for every search (canary run)"
    flag_is true || roll_back "flagd did not confirm the flag is on: the candidate would run dark"
  fi
  record_action read-only "read the flag from flagd: on"
fi

# 2. The candidate starts beside the stable build at weight 0.
record_action closed-loop "start svcdesk-canary with the candidate at weight 0"
start_canary "$CANDIDATE" || roll_back "the candidate did not start or did not answer /health"
STARTED_CANARY_S=$(now_s)

# 3. The gate must be able to see: a scrape of the new canary, and the latency threshold in the ladder.
seen=0
for _ in $(seq 1 20); do
  if scraped=$(prom_query "$Q_CANARY_SCRAPED") && check "$scraped > $STARTED_CANARY_S"; then seen=1; break; fi
  sleep 1
done
record_action read-only "read from Prometheus whether it has scraped the new canary: $( (( seen )) && echo yes || echo no )"
(( seen )) || roll_back "Prometheus did not scrape the new canary within 20 s"
prom_query "$Q_LADDER" >/dev/null || roll_back "no le=\"$LE\" bucket in Prometheus: the latency SLI cannot be read"
record_action read-only "read the le=\"$LE\" bucket of the stable track from Prometheus"

# 4. In a flag run the candidate now takes every request, dark.
if [[ $RELEASE_STRATEGY == flag ]]; then
  SHIFTED=1
  set_weights 0 100 || roll_back "Caddy did not accept the weights for the dark candidate"
  record_action closed-loop "set weights 0/100 (the candidate serves every request with the flag off)"
fi

# 5. The steps, then promotion.
PASSED=""
for i in "${!STEP_WEIGHTS[@]}"; do
  run_step $(( i + 1 )) "${STEP_WEIGHTS[$i]}" "$(printf '%.0f' "${STEP_MIN_S[$i]}")"
done

if [[ $RELEASE_STRATEGY == canary ]]; then
  set_weights 0 100 || roll_back "Caddy did not accept the promotion's weights"
  record_action closed-loop "set weights 0/100 (promote)"
else
  set_flag_percent 100 || roll_back "the flag could not be set for the promotion"
  record_action closed-loop "set the flag $FLAG_NAME on for every search (promote)"
  flag_is true || roll_back "flagd did not confirm the promotion"
  record_action read-only "read the flag from flagd: on"
fi
SHIFTED=0
finish promoted "every step passed; the last: $PASSED"
