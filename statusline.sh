#!/usr/bin/env bash
# Claude Code status line. Requires Bash 3.2+, jq and (optionally) git.
set -euo pipefail

# The buffer is an estimate. For shorter windows show the full capacity.
AUTOCOMPACT_BUFFER=33000

# Read stdin once. One field per line avoids shell evaluation of model names
# and paths, and works on macOS's Bash 3.2 without mapfile.
if ! fields=$(jq -esr --argjson buffer "$AUTOCOMPACT_BUFFER" '
  def whole($fallback):
    (tonumber? // $fallback) | if . < 0 or . > 9007199254740991 then $fallback else floor end;
  def single_line: tostring | gsub("[[:cntrl:]]"; " ");
  # Keep missing cost distinct from a free session and nonzero sub-cent usage.
  def dollars:
    if type != "number" or . < 0 or . > 90071992547409 then ""
    elif . > 0 and . < 0.01 then "<$0.01"
    # Compare in dollars so 1.005 rounds up even when scaling gives 100.499...
    else (. * 100 | floor) as $base |
      (if . >= ($base + 0.5) / 100 then $base + 1 else $base end) as $cents |
      "$\($cents / 100 | floor).\("0" + ($cents % 100 | tostring) | .[-2:])"
    end;
  if length != 1 or (.[0] | type) != "object" then error("expected one object") else .[0] end |
  if .error then error("error payload") else . end |
  (.context_window // {}) as $ctx |
  ($ctx.context_window_size | whole(200000)) as $max |
  (if $max > $buffer then $max - $buffer elif $max > 0 then $max else 200000 - $buffer end) as $usable |
  ($ctx.used_percentage | whole(0) | [., 100] | min) as $pct |
  (if $max == 0 then 200000 else $max end) as $size |
  ($pct * $size / 100 | floor) as $used |
  (.model.display_name // "..." | single_line),
  ($used * 100 / $usable | floor),
  $used, $usable,
  (.cost.total_duration_ms | whole(0)),
  (.cost.total_lines_added | whole(0)),
  (.cost.total_lines_removed | whole(0)),
  (.cost.total_cost_usd | dollars),
  ($ctx.total_input_tokens | whole(0)),
  ($ctx.total_output_tokens | whole(0)),
  (.workspace.current_dir // .cwd // "." | single_line)
'); then
  printf 'statusline: could not read session data\n' >&2
  exit 1
fi
{
  IFS= read -r MODEL
  IFS= read -r CTX_PCT
  IFS= read -r CTX_USED
  IFS= read -r CTX_USABLE
  IFS= read -r DURATION_MS
  IFS= read -r LINES_ADDED
  IFS= read -r LINES_REMOVED
  IFS= read -r COST
  IFS= read -r INPUT_TOKENS
  IFS= read -r OUTPUT_TOKENS
  IFS= read -r WORK_DIR || WORK_DIR=.
} <<< "${fields//$'\r'/}"

# Read HEAD directly, including on an unborn branch. Never reuse a branch
# cached by another repository or session. Detached checkouts have no name.
BRANCH=$(git -C "${WORK_DIR:-.}" branch --show-current 2>/dev/null || printf '?')
BRANCH=${BRANCH:-HEAD}

seconds=$((DURATION_MS / 1000))
if (( seconds >= 3600 )); then
  DURATION_FMT="$((seconds / 3600))h$((seconds / 60 % 60))m"
elif (( seconds >= 60 )); then
  DURATION_FMT="$((seconds / 60))m"
else
  DURATION_FMT="${seconds}s"
fi

# printf -v assigns without spawning subprocesses. Round half to even, as
# printf "%.0f" does, and always use a period for the millions separator.
format_tokens() {
  local out=$1 count=$2 divisor value rest
  if (( count < 1000 )); then
    printf -v "$out" '%s' "$count"
    return
  fi
  if (( count >= 1000000 )); then divisor=100000; else divisor=1000; fi
  value=$((count / divisor))
  rest=$((count % divisor))
  if (( rest * 2 > divisor || (rest * 2 == divisor && value % 2) )); then
    value=$((value + 1))
  fi
  if (( divisor == 1000 )); then
    printf -v "$out" '%dk' "$value"
  else
    printf -v "$out" '%d.%dM' "$((value / 10))" "$((value % 10))"
  fi
}

format_tokens IN_FMT "$INPUT_TOKENS"
format_tokens OUT_FMT "$OUTPUT_TOKENS"

# --- Colors ---
RESET='\033[0m'
DIM='\033[2m'
BOLD='\033[1m'
GREEN='\033[32m'
YELLOW='\033[33m'
RED='\033[31m'
CYAN='\033[36m'
MAGENTA='\033[35m'
WHITE='\033[37m'
if [[ -n ${NO_COLOR:-} ]]; then
  RESET= DIM= BOLD= GREEN= YELLOW= RED= CYAN= MAGENTA= WHITE=
fi

# Context color based on usage of usable space
if [ "$CTX_PCT" -ge 80 ]; then
  CTX_COLOR="$RED"
  WARNING='!!'
elif [ "$CTX_PCT" -ge 50 ]; then
  CTX_COLOR="$YELLOW"
  WARNING='!'
else
  CTX_COLOR="$GREEN"
  WARNING=''
fi

# Put critical numbers first. Long branch names must not push them off screen.
if [[ ${STATUSLINE_COMPACT:-} == 1 ]]; then
  printf "${CTX_COLOR}ctx: %d%%%s${RESET}" "$CTX_PCT" "$WARNING"
  if [[ -n $COST ]]; then printf ' %s' "$COST"; fi
  printf " ${DIM}%s${RESET} ${GREEN}+%s${RESET} ${RED}-%s${RESET}" "$DURATION_FMT" "$LINES_ADDED" "$LINES_REMOVED"
  printf " ${DIM}in:%s out:%s${RESET}" "$IN_FMT" "$OUT_FMT"
  if (( ${#BRANCH} > 12 )); then BRANCH='...'; fi
  printf " ${MAGENTA}git:%s${RESET}\n" "$BRANCH"
  exit 0
fi

# Build progress bar (10 segments, capped at 10 filled)
format_tokens CTX_USED_FMT "$CTX_USED"
format_tokens CTX_USABLE_FMT "$CTX_USABLE"
FILLED=$((CTX_PCT / 10))
if [ "$FILLED" -gt 10 ]; then FILLED=10; fi
EMPTY=$((10 - FILLED))
BAR=""
for ((i = 0; i < FILLED; i++)); do BAR+="▰"; done
for ((i = 0; i < EMPTY; i++)); do BAR+="▱"; done

# --- Separator ---
SEP="${DIM} │ ${RESET}"

# --- Build the line ---
# Model
printf "${CYAN}${BOLD}◆${RESET} ${WHITE}${BOLD}%s${RESET}" "$MODEL"
printf "%b" "$SEP"
# Context usage (relative to usable space)
printf "${CTX_COLOR}ctx: %d%% %s${RESET} ${DIM}(%s/%s)${RESET}" "$CTX_PCT" "$BAR" "$CTX_USED_FMT" "$CTX_USABLE_FMT"
printf "%b" "$SEP"
# Git branch
printf "${MAGENTA}%s${RESET}" "$BRANCH"
printf "%b" "$SEP"
# Session duration
printf "${DIM}%s${RESET}" "$DURATION_FMT"
printf "%b" "$SEP"
# Lines changed
printf "${GREEN}+%s${RESET} ${RED}-%s${RESET}" "$LINES_ADDED" "$LINES_REMOVED"
printf "%b" "$SEP"
# Token throughput (input/output)
printf "${DIM}↑%s ↓%s${RESET}" "$IN_FMT" "$OUT_FMT"
printf "\n"
