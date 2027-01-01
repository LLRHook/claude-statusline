#!/usr/bin/env bash
# Local fixtures only. No network, real repositories or credentials.
set -euo pipefail
unset CDPATH NO_COLOR STATUSLINE_COMPACT STATUSLINE_CONTEXT STATUSLINE_WIDTH
script="$(cd "$(dirname "$0")" && pwd)/statusline.sh"
base=$(cd "${TMPDIR:-/tmp}" && pwd -P)
tmp=$(mktemp -d "$base/statusline-check.XXXXXXXX")
[[ $tmp == "$base"/statusline-check.???????? && -d $tmp && ! -L $tmp ]]
trap 'cd "$base" && rm -rf -- "$tmp"' EXIT
cd "$tmp"

# Ignore caller Git overrides, profiles, templates and any parent checkout.
for name in "${!GIT_@}"; do unset "$name"; done
export HOME="$PWD" XDG_CONFIG_HOME="$PWD/config" GIT_CEILING_DIRECTORIES="${PWD%/*}"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TEMPLATE_DIR="$PWD/templates"
mkdir templates bin
REAL_JQ=$(command -v jq)
export REAL_JQ
cat >bin/jq <<'EOF'
#!/usr/bin/env bash
printf x >>"$HOME/jq.calls"
exec "$REAL_JQ" "$@"
EOF
chmod +x bin/jq
export PATH="$PWD/bin:$PATH"

render() {
  : > "$HOME/jq.calls"
  bash "$script" <<< "$1" || return 1
  [[ $(<"$HOME/jq.calls") == x ]] || { echo 'Expected exactly one jq call' >&2; exit 1; }
}

check() {
  local output expected
  output=$(render "$1" | sed $'s/\033\\[[0-9;]*m//g')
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

expect_line() {
  local output
  output=$(render "$1")
  [[ $output == "$2" ]] || { printf 'Expected [%s], got [%s]\n' "$2" "$output" >&2; exit 1; }
}

sample='{"model":{"display_name":"Claude X"},"cwd":"two","context_window":{"used_percentage":34.7,"total_input_tokens":285381,"total_output_tokens":18213},"cost":{"total_duration_ms":737278,"total_cost_usd":1.234,"total_lines_added":42,"total_lines_removed":7}}'
full=$(render "$sample")
[[ $full == *$'\033[32mctx: 40%'* ]]
NO_COLOR='' expect_line "$sample" "$full"
STATUSLINE_COMPACT=0 expect_line "$sample" "$full"
export NO_COLOR=0
expect_line "$sample" '◆ Claude X │ ctx: 40% ▰▰▰▰▱▱▱▱▱▱ (68k/167k) │ charlie │ 12m │ +42 -7 │ ↑285k ↓18k'
expect_line '{"model":{"display_name":"A\u001b[31mB"}}' '◆ A [31mB │ ctx: 0% ▱▱▱▱▱▱▱▱▱▱ (0/167k) │ ? │ 0s │ +0 -0 │ ↑0 ↓0'

export STATUSLINE_COMPACT=1
expect_line "$sample" 'ctx: 40% $1.23 12m +42 -7 in:285k out:18k git:charlie'
expect_line '{}' 'ctx: 0% 0s +0 -0 in:0 out:0 git:?'
expect_line '{"cost":{"total_cost_usd":1.005}}' 'ctx: 0% $1.01 0s +0 -0 in:0 out:0 git:?'
expect_line '{"cost":{"total_cost_usd":null}}' 'ctx: 0% 0s +0 -0 in:0 out:0 git:?'
expect_line '{"cost":{"total_cost_usd":0},"context_window":{"context_window_size":10000,"used_percentage":50}}' \
  'ctx: 50%! $0.00 0s +0 -0 in:0 out:0 git:?'
expect_line '{"cost":{"total_cost_usd":0.004},"context_window":{"used_percentage":100}}' \
  'ctx: 119%!! <$0.01 0s +0 -0 in:0 out:0 git:?'
git -C two symbolic-ref HEAD refs/heads/a-very-long-fictional-branch
high='{"cwd":"two","model":{"display_name":"A long name that would overflow a small pane"},"cost":{"total_cost_usd":2.999,"total_duration_ms":3720000},"context_window":{"context_window_size":33000,"used_percentage":80,"total_input_tokens":1250000}}'
expect_line "$high" 'ctx: 80%!! $3.00 1h2m +0 -0 in:1.2M out:0 git:...'
unset NO_COLOR
colored=$(render "$high")
[[ $colored == $'\033[31mctx: 80%!!\033[0m'* ]]

export NO_COLOR=1
for STATUSLINE_COMPACT in 0 1; do
  for invalid in '{' '' 'null' '{} {}' '{"error":"synthetic failure"}'; do
    if bash "$script" >out 2>err <<< "$invalid" || [[ -s out || ! -s err ]]; then
      echo 'Invalid input must fail visibly without a status bar' >&2
      exit 1
    fi
  done
done

unset STATUSLINE_COMPACT
# Both renderers consume the same expected output. Each test above and
# below still checks that only one jq invocation is made by the script.
while IFS=$'\t' read -r width context expected json; do
  STATUSLINE_WIDTH=$width STATUSLINE_CONTEXT=$context expect_line "$json" "$expected"
done < "${script%/*}/focus/testdata/width.tsv"

current='{"version":"2.1.336","model":{"display_name":"Claude"},"fast_mode":false,"effort":{"level":"high"},"context_window":{"used_percentage":76,"context_window_size":200000,"total_input_tokens":120120},"rate_limits":{"five_hour":{"used_percentage":96}}}'
check "$current" 'Claude Standard high' 'ctx: 76% ▰▰▰▰▰▰▰▱▱▱ 5h:96%' '↑120k'
STATUSLINE_CONTEXT=full check "$current" 'ctx: 60% ▰▰▰▰▰▰▱▱▱▱ (120k/200k)'
STATUSLINE_COMPACT=1 check "$current" 'ctx: 76%! Standard high 5h:96%'
check '{"version":"2.1.400","context_window":{"used_percentage":null}}' 'ctx: ? │'
check '{"version":"3.0.0","fast_mode":true,"effort":{"level":"max"}}' 'Fast! max'
for invalid in 0 23 024 241 -20 500 '1+23'; do
  if STATUSLINE_WIDTH=$invalid bash "$script" >out 2>err <<< "$current" || [[ -s out || ! -s err ]]; then
    echo "Invalid width accepted" >&2; exit 1
  fi
done
if STATUSLINE_CONTEXT=nonsense bash "$script" >out 2>err <<< "$current" || [[ -s out || ! -s err ]]; then
  echo 'Invalid context mode accepted' >&2; exit 1
fi

# Exercise the direct lookup and fallbacks in a real, isolated Git directory.
REAL_GIT=$(command -v git)
export REAL_GIT
cat >bin/git <<'EOF'
#!/usr/bin/env bash
printf x >>"$HOME/git.calls"
exec "$REAL_GIT" "$@"
EOF
chmod +x bin/git
hash -r
mkdir two/subdir linked
printf 'gitdir: ../two/.git\n' > linked/.git
: >git.calls
check '{"cwd":"one repo"}' '│ alpha │'
check '{"cwd":"two"}' '│ a-very-long-fictional-branch │'
STATUSLINE_WIDTH=40 check '{"cwd":"two/subdir"}' 'ctx:0%'
[[ ! -s git.calls ]] || { echo 'Unexpected git call' >&2; exit 1; }
check '{"cwd":"two/subdir"}' '│ a-very-long-fictional-branch │'
check '{"cwd":"linked"}' '│ a-very-long-fictional-branch │'
[[ $(<git.calls) == xx ]] || { echo 'Expected Git delegation' >&2; exit 1; }
printf '1111111111111111111111111111111111111111\n' >two/.git/HEAD
check '{"cwd":"two"}' '│ HEAD │'
echo 'Status line checks passed'
