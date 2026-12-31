#!/usr/bin/env bash
# Local fixtures only. No network, real repositories or credentials.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/statusline.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"

check() {
  local output expected
  output=$(bash "$script" <<< "$1" | sed $'s/\033\\[[0-9;]*m//g')
  shift
  for expected in "$@"; do
    [[ $output == *"$expected"* ]] || {
      printf 'Expected %s in %s\n' "$expected" "$output" >&2
      exit 1
    }
  done
}

check '{}' '◆ ...' 'ctx: 0% ▱▱▱▱▱▱▱▱▱▱ (0/167k)' '│ ? │ 0s │ +0 -0 │ ↑0 ↓0'
check '{"workspace":{"current_dir":""}}' '│ ? │'
check '{"cwd":""}' 'ctx: 0%'
check '{"model":{"display_name":"Claude X"},"context_window":{"used_percentage":34.7,"context_window_size":200000,"total_input_tokens":285381,"total_output_tokens":18213},"cost":{"total_duration_ms":737278,"total_lines_added":42,"total_lines_removed":7}}' \
  '◆ Claude X' 'ctx: 40% ▰▰▰▰▱▱▱▱▱▱ (68k/167k)' '│ 12m │ +42 -7 │ ↑285k ↓18k'
check '{"context_window":{"context_window_size":33000,"used_percentage":100,"total_input_tokens":1250000,"total_output_tokens":3456789},"cost":{"total_duration_ms":3720000}}' \
  'ctx: 100% ▰▰▰▰▰▰▰▰▰▰ (33k/33k)' '│ 1h2m │' '↑1.2M ↓3.5M'
check '{"context_window":{"context_window_size":10000,"used_percentage":50}}' 'ctx: 50%' '(5k/10k)'
check '{"context_window":{"used_percentage":100}}' 'ctx: 119% ▰▰▰▰▰▰▰▰▰▰'
check '{"context_window":{"context_window_size":0,"used_percentage":null},"cost":{"total_lines_added":-1}}' 'ctx: 0%' '(0/167k)' '+0 -0'
check '{"model":{"display_name":"ABC\nD\\E"},"cost":{"total_duration_ms":59999}}' 'ABC D\E' '│ 59s │'
git init -q "one repo"
git -C "one repo" symbolic-ref HEAD refs/heads/alpha
git init -q two
git -C two symbolic-ref HEAD refs/heads/bravo
check '{"workspace":{"current_dir":"one repo"}}' '│ alpha │'
check '{"cwd":"two"}' '│ bravo │'
git -C two symbolic-ref HEAD refs/heads/charlie
check '{"cwd":"two"}' '│ charlie │'
check '{"workspace":{"current_dir":"one repo"},"cwd":"two"}' '│ alpha │'
if bash "$script" 2>/dev/null <<< '{' ; then
  echo 'Invalid JSON must not produce a plausible status bar' >&2
  exit 1
fi
echo 'Status line checks passed'
