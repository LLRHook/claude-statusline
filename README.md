# Claude Code Custom Status Line

A custom status line script for [Claude Code](https://docs.anthropic.com/en/docs/claude-code) that displays real-time session metrics in a compact, color-coded bar at the bottom of the terminal.

## Preview

```
◆ Claude Opus 4.6 │ ctx: 40% ▰▰▰▰▱▱▱▱▱▱ (68k/167k) │ main │ 12m │ +42 -7 │ ↑285k ↓18k
```

## Sections

The status line is divided into six sections separated by dim `│` delimiters:

| Section | Example | Description |
|---|---|---|
| **Model** | `◆ Claude Opus 4.6` | The active model's display name, prefixed with a cyan diamond. |
| **Context usage** | `ctx: 34% ▰▰▰▱▱▱▱▱▱▱ (68k/167k)` | Percentage of *usable* context consumed, with a 10-segment progress bar and raw token counts. "Usable" = total window minus a 33k autocompact buffer. Color shifts green → yellow (≥50%) → red (≥80%). |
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
- A terminal that supports ANSI escape codes (virtually all modern terminals).

## Why "usable" context instead of raw percentage?

The display estimates usable capacity by reserving 33k tokens. A 200k window shows 167k usable. The displayed percentage can exceed 100%, and the bar stops at ten segments. Windows of 33k or less use the entire reported capacity. The reserve is a display preference and cannot predict exactly when compaction will run.

## Performance and tests

One `jq` process parses the entire input. Bash formats the counters and `git branch --show-current` reads the current branch directly. No shared temporary cache is needed. The working directory comes from `workspace.current_dir`, then `cwd`, then the process directory.

Run `bash test.sh` to check formatting, small windows, missing data, and rapid switches between temporary Git repositories.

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
.cost.total_duration_ms
.cost.total_lines_added
.cost.total_lines_removed
```

## License

MIT
