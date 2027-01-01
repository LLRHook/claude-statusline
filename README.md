# Claude Code Custom Status Line

A custom status line script for [Claude Code](https://docs.anthropic.com/en/docs/claude-code) that displays real-time session metrics in a compact, color-coded bar at the bottom of the terminal.

## Preview

```
◆ Claude Opus 4.6 │ ctx: 40% ▰▰▰▰▱▱▱▱▱▱ (68k/167k) │ main │ 12m │ +42 -7 │ ↑285k ↓18k
```

## Plain text and narrow terminals

Set `NO_COLOR=1` to remove ANSI styling from either layout. Any nonempty value works, including `0`. An empty or unset value keeps the colors.

Set `STATUSLINE_COMPACT=1` for a shorter line. To use both options, set the `command` in the settings below to the following value.

```bash
NO_COLOR=1 STATUSLINE_COMPACT=1 ~/.claude/statusline.sh
```

```text
ctx: 40% $1.23 12m +42 -7 in:285k out:18k git:main
```

Compact mode puts usable context and reported session cost first. It drops the model, bar and token fraction. A `!` marks at least 50% usage and `!!` marks at least 80%, even without color. The percentage can exceed 100%. Cost is rounded to cents, with `<$0.01` for positive amounts below one cent. Missing cost is omitted. Branches longer than 12 characters appear as `git:...`. An unavailable branch lookup shows `git:?`. Large counters can still wrap in very narrow panes.

## Sections

The default layout has six sections separated by dim `│` delimiters.

| Section | Example | Description |
|---|---|---|
| **Model** | `◆ Claude Opus 4.6` | The active model's display name, prefixed with a cyan diamond. |
| **Context usage** | `ctx: 40% ▰▰▰▰▱▱▱▱▱▱ (68k/167k)` | Percentage of *usable* context consumed, with a 10-segment progress bar and rounded token counts. "Usable" = total window minus a 33k autocompact buffer. Color shifts green → yellow (≥50%) → red (≥80%). |
| **Git branch** | `main` | Branch in the reported workspace, refreshed on every run. Shows `?` outside a checkout and `HEAD` when detached. |
| **Session duration** | `12m` | Wall-clock time since the session started, formatted as `Ns`, `Nm`, or `NhNm`. |
| **Lines changed** | `+42 -7` | Cumulative lines added (green) and removed (red) during the session. |
| **Token throughput** | `↑285k ↓18k` | Total input (↑) and output (↓) tokens for the session, formatted as `k` or `M`. |

## Installation

### 1. Copy the script

```bash
mkdir -p ~/.claude
curl -o ~/.claude/statusline.sh \
  https://raw.githubusercontent.com/LLRHook/claude-statusline/main/statusline.sh
chmod +x ~/.claude/statusline.sh
```

### 2. Enable it in Claude Code settings

Add the following to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh",
    "padding": 1
  }
}
```

### 3. Requirements

- **`jq`** — used to parse the JSON payload Claude Code pipes to the script.
- **`git`** — for branch detection (gracefully falls back to `?` if not in a repo).
- Bash 3.2 or newer. Use `NO_COLOR=1` on terminals without ANSI support.

## Why "usable" context instead of raw percentage?

The display estimates usable capacity by reserving 33k tokens. A 200k window shows 167k usable. The displayed percentage can exceed 100%, and the bar stops at ten segments. Windows of 33k or less use the entire reported capacity. The reserve is a display preference and cannot predict exactly when compaction will run.

## Performance and tests

One `jq` process parses the entire input. Bash formats the counters and `git branch --show-current` reads the current branch directly. No shared temporary cache is needed. The working directory comes from `workspace.current_dir`, then `cwd`, then the process directory.

Run `bash test.sh` offline. It uses a temporary home, synthetic stdin and throwaway Git repositories to check both layouts, color handling, costs, small windows, missing data, branch changes, invalid input and the single `jq` invocation.

## Customization

- **Autocompact buffer**: Change `AUTOCOMPACT_BUFFER` at the top of the script if Claude Code adjusts its internal buffer size.
- **Progress bar width**: The bar uses 10 segments by default. Change the divisor in `FILLED=$((CTX_PCT / 10))` and `EMPTY` calculation to adjust.
- **Colors**: All ANSI codes are defined as variables near the top of the script — swap them to match your terminal theme.

## Input format

Claude Code pipes a JSON object to the status line command via stdin. The script reads these fields:

```
.model.display_name
.workspace.current_dir
.cwd
.context_window.used_percentage
.context_window.context_window_size
.context_window.total_input_tokens
.context_window.total_output_tokens
.cost.total_cost_usd
.cost.total_duration_ms
.cost.total_lines_added
.cost.total_lines_removed
```

Send one JSON object per invocation. Empty or malformed input, multiple objects and explicit error payloads produce a diagnostic on stderr and a nonzero exit status. No status line is printed on failure.

## License

MIT
