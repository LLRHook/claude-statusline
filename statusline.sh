#!/usr/bin/env bash
# Claude Code status line. Requires Bash 3.2+, jq and (optionally) git.
set -euo pipefail

# Reserve only in compatibility mode. Current versions report the percentage
# of the auto-compact window themselves.
AUTOCOMPACT_BUFFER=33000
context=${STATUSLINE_CONTEXT:-auto}
width=${STATUSLINE_WIDTH:-}
case $context in auto|reported|full|legacy) ;; *)
  printf 'STATUSLINE_CONTEXT must be auto, reported, full or legacy\n' >&2
  exit 1 ;;
esac
if [[ -n $width ]]; then
  case $width in
    [1-9][0-9]|[12][0-9][0-9]) ;;
    *) width=0 ;;
  esac
  if (( width < 24 || width > 240 )); then
    printf 'STATUSLINE_WIDTH must be an integer from 24 to 240\n' >&2
    exit 1
  fi
fi

# Read stdin once. One field per line avoids shell evaluation of model names
# and paths, and works on macOS's Bash 3.2 without mapfile.
if ! fields=$(jq -esr --arg mode "$context" --argjson buffer "$AUTOCOMPACT_BUFFER" '
  def whole($fallback):
    (tonumber? // $fallback) | if . == null or . < 0 or . > 9007199254740991 then $fallback else floor end;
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
  def pct:
    if type == "number" and . >= 0 and . <= 100 then floor else null end;
  def limit($label):
    (.used_percentage | pct) as $p |
    if $p == null then "" else "\($label):\($p)%" end;
  def current:
    if (.version | type) == "string" and (.version | test("^[0-9]+\\.[0-9]+\\.[0-9]+")) then
      (.version | split("-")[0] | split("+")[0] | split(".") | .[:3] | map(tonumber)) >= [2,1,336]
    else has("fast_mode") or has("effort") or has("rate_limits") end;
  def context_data($ctx; $input_count):
    ($ctx.context_window_size | whole(0)) as $size |
    if $mode == "legacy" or ($mode == "auto" and (current | not)) then
      (if $size > 0 then $size else 200000 end) as $max |
      (if $max > $buffer then $max - $buffer else $max end) as $usable |
      ($ctx.used_percentage | whole(0) | [., 100] | min) as $pct |
      ($pct * $max / 100 | floor) as $used |
      [($used * 100 / $usable | floor), $used, $usable]
    elif $mode == "full" then
      if $size > 0 and $input_count != null
      then [($input_count * 100 / $size | floor), $input_count, $size]
      else [-1,0,0] end
    else
      ($ctx.remaining_percentage | pct) as $remaining |
      [($ctx.used_percentage | pct) // (if $remaining != null then 100 - $remaining else -1 end),0,0]
    end;
  if length != 1 or (.[0] | type) != "object" then error("expected one object") else .[0] end |
  if .error then error("error payload") else . end |
  (.context_window // {}) as $ctx |
  ($ctx.current_usage // {}) as $usage |
  ($ctx.total_input_tokens | whole(null)) as $total |
  ($total // (if ($usage.input_tokens | type) == "number" then
     (($usage.input_tokens | whole(0)) + ($usage.cache_creation_input_tokens | whole(0)) +
      ($usage.cache_read_input_tokens | whole(0))) else null end)) as $in |
  (.model.display_name // .model.id // "..." | single_line),
  (context_data($ctx; $in)[]),
  (.cost.total_duration_ms | whole(0)),
  (.cost.total_lines_added | whole(0)),
  (.cost.total_lines_removed | whole(0)),
  (.cost.total_cost_usd | dollars),
  ($in // 0),
  ($ctx.total_output_tokens // $usage.output_tokens | whole(0)),
  (if .fast_mode == true then "Fast!" elif .fast_mode == false then "Standard" else "" end),
  (.effort.level as $level | if ($level | type) == "string" and (["low","medium","high","xhigh","max"] | index($level)) != null
      then $level else "" end),
  (.rate_limits.five_hour | limit("5h")),
  (.rate_limits.seven_day | limit("7d")),
  (.rate_limits.spend_limit | limit("cap")),
  (.workspace.current_dir // .cwd // "." | single_line | if . == "" then "." else . end)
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
  IFS= read -r SPEED
  IFS= read -r EFFORT
  IFS= read -r FIVE_HOUR
  IFS= read -r SEVEN_DAY
  IFS= read -r SPEND
  IFS= read -r WORK_DIR || WORK_DIR=.
} <<< "${fields//$'\r'/}"

# A regular checkout root has a branch in .git/HEAD. Delegate worktrees,
# subdirectories, detached HEADs, reftables and environment overrides to Git.
# Never cache a ref across calls or invoke Git in the width-limited layout.
read_branch() {
  local gd="$WORK_DIR/.git" head=''
  if [[ -z ${GIT_DIR:-} && -z ${GIT_WORK_TREE:-} && -z ${GIT_COMMON_DIR:-} &&
        -d $gd/objects && -d $gd/refs && ! -d $gd/reftable &&
        -f $gd/HEAD && ! -L $gd/HEAD && -r $gd/HEAD ]] &&
        IFS= read -r head < "$gd/HEAD"; then
    head=${head%$'\r'}
    case $head in
      'ref: refs/heads/'?*)
        BRANCH=${head#ref: refs/heads/}
        if [[ $BRANCH != .* && $BRANCH != *[[:cntrl:][:space:]]* ]]; then return; fi
        ;;
    esac
  fi
  BRANCH=$(git -C "$WORK_DIR" branch --show-current 2>/dev/null || printf '?')
  BRANCH=${BRANCH:-HEAD}
}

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
  RESET='' DIM='' BOLD='' GREEN='' YELLOW='' RED='' CYAN='' MAGENTA='' WHITE=''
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

# Only display the values provided by this session. Missing speed is unknown.
MODE=$SPEED
if [[ -n $EFFORT ]]; then MODE="${MODE:+$MODE }$EFFORT"; fi
MODE_COLOR=$CYAN
if [[ $SPEED == 'Fast!' ]]; then MODE_COLOR=$YELLOW; fi
if (( CTX_PCT < 0 )); then CTX_COLOR=$DIM; PERCENT='?'; else PERCENT="$CTX_PCT%"; fi

# This layout uses ASCII only. Count printable columns before adding color,
# and drop whole optional fields instead of chopping words or a color code.
if [[ -n $width ]]; then
  line="ctx:$PERCENT$WARNING"
  if (( ${#line} + ${#MODE} + 1 > width )); then
    MODE=${MODE/Standard/Std}
    if (( ${#line} + ${#MODE} + 1 > width )); then line='ctx:>999%!!'; fi
  fi
  if [[ -n $MODE ]]; then line+=" $MODE"; fi
  for item in "$FIVE_HOUR" "$SEVEN_DAY" "$SPEND" "$COST" "$DURATION_FMT" "in:$IN_FMT" "out:$OUT_FMT"; do
    if [[ -n $item ]] && (( ${#line} + 1 + ${#item} <= width )); then line+=" $item"; fi
  done
  printf "${CTX_COLOR}%s${RESET}\n" "$line"
  exit 0
fi

read_branch
show_limits() {
  local field
  for field in "$FIVE_HOUR" "$SEVEN_DAY" "$SPEND"; do
    if [[ -n $field ]]; then printf ' %s' "$field"; fi
  done
}

# Put critical numbers first. Long branch names must not push them off screen.
if [[ ${STATUSLINE_COMPACT:-} == 1 ]]; then
  printf "${CTX_COLOR}ctx: %s%s${RESET}" "$PERCENT" "$WARNING"
  if [[ -n $MODE ]]; then printf " ${MODE_COLOR}%s${RESET}" "$MODE"; fi
  show_limits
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
if [[ -n $MODE ]]; then printf " ${MODE_COLOR}%s${RESET}" "$MODE"; fi
printf "%b" "$SEP"
printf "${CTX_COLOR}ctx: %s${RESET}" "$PERCENT"
if (( CTX_PCT >= 0 )); then printf " ${CTX_COLOR}%s${RESET}" "$BAR"; fi
if (( CTX_USABLE > 0 )); then
  printf " ${DIM}(%s/%s)${RESET}" "$CTX_USED_FMT" "$CTX_USABLE_FMT"
fi
show_limits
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
# Context token counts (input/output)
printf "${DIM}↑%s ↓%s${RESET}" "$IN_FMT" "$OUT_FMT"
printf "\n"
