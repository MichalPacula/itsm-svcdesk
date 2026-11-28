# ai-generated: ??% - TODO one line on how (this helper is the course's; say what you changed)
# set-flag.sh - a helper for Stretch 2 (RELEASE-SPEC.md R-31). Paste it into deploy.sh, below the skeleton's helpers
# (it uses log, and docker compose with the stack's COMPOSE_FILE). Tested on 30 September 2026 against flagd v0.17.0
# with the recipe in compose-flagd.yml.
#
#   set_flag_percent 0      # dark: the candidate serves 2.0.0's path on every search
#   set_flag_percent 10     # about 10 % of searches take the candidate's path
#   set_flag_percent 100    # promoted: every search
#
# The chmod is not decoration. mktemp creates the file readable by its owner only, `docker compose cp` keeps the mode
# and the owner, and flagd runs as user 65532: it cannot open such a file, keeps the old flag, and - measured with
# v0.17.0 - stops watching the file after that one failed read, until flagd is restarted. Every later change is then
# ignored while your script believes it applied. A second trap, also measured: flagd reloads only when the file's
# modification time moves forward, and `docker compose cp` keeps the source's time - so copy a freshly written file
# (as below), never one you prepared earlier.
set_flag_percent() {
  local p=$1 f
  [[ $p =~ ^[0-9]+$ ]] && (( p <= 100 )) || die "set_flag_percent: '$p' is not a whole number from 0 to 100"
  f=$(mktemp)
  jq -n --argjson p "$p" '{flags: {"svcdesk-2-1": {state: "ENABLED", variants: {on: true, off: false},
    defaultVariant: "off", targeting: {fractional: [["on", $p], ["off", (100 - $p)]]}}}}' >"$f"
  chmod 644 "$f"
  if ! docker compose cp "$f" flagd:/etc/flagd/flags.json >/dev/null 2>&1; then
    rm -f "$f"
    log "set_flag_percent $p: docker compose cp into flagd failed"
    return 1
  fi
  rm -f "$f"
  log "flag svcdesk-2-1 on for $p % of searches"
}
