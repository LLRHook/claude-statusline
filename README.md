# Claude Code status line

See the session's model, context usage, speed, reasoning effort and rate limits alongside local Git and editing activity. The Bash script reads a single JSON object on stdin. A separate optional executable prints the narrow layout on machines where starting Bash and jq is expensive.

## Pick a layout

```text
◆ Claude Opus 5.6 Standard high │ ctx: 76% ▰▰▰▰▰▰▰▱▱▱ 5h:62% 7d:39% │ harbor │ 1m │ +8 -6 │ ↑120k ↓1k
```

The script uses a fresh branch name on each run. `HEAD` means a detached checkout. `?` means no branch information. The final counters show input and output from the latest context. Input includes cache reads and writes. Duration accumulates active session time across resumes.

| Command | What appears |
|---|---|
| `bash statusline.sh` | Full line with model, bar, branch, elapsed time and activity |
| `STATUSLINE_COMPACT=1 bash statusline.sh` | Context, mode, limits, session cost when known, duration, changes, counters and branch |
| `STATUSLINE_WIDTH=64 bash statusline.sh` | At most 64 ASCII columns, no Git lookup |
| `NO_COLOR=1 STATUSLINE_WIDTH=24 bash statusline.sh` | Narrow plain-text display for split panes |

```text
ctx:76%! Standard high 5h:62% 7d:39% $1.32 1m in:120k out:1k
ctx:76%! Standard high
```

Set `STATUSLINE_WIDTH` to an integer from 24 to 240. It takes precedence over compact mode. This layout drops optional fields as space runs out. Standard may shorten to Std. The other layouts allow Unicode names and have no fixed width. Compact mode replaces branch names longer than 12 characters with `...`.

Set `NO_COLOR` to any nonempty value, including `0`, to disable ANSI styling. An empty or unset value keeps the colors. Both narrow layouts mark context at 50% with `!` and at 80% with `!!`. The long layout uses green, yellow and red.

## Read the session

- **Standard** means Claude Code sent `fast_mode: false`. **Fast!** means it sent `true`. If the field is absent the line makes no speed claim. The effort label uses `effort.level` when available. The script does not read preferences, change the model or turn on a paid service.
- **5h**, **7d** and **cap** are percentages already used, taken from the corresponding `rate_limits` fields. Each is optional. The context bar is separate.
- **Cost** uses Claude Code's reported estimate. It may differ from the actual bill. Missing cost stays blank, zero is `$0.00` and a positive amount below one cent appears as `<$0.01`. The [status line field reference](https://code.claude.com/docs/en/statusline) describes availability and pricing semantics.
- **Context** normally displays the percentage Claude Code reports. An unavailable percentage is `?` in reported mode. The absolute token counts have their own meaning and are not reconstructed from that percentage.

### Choose the context calculation

[Claude Code changed the percentage basis in 2.1.336](https://code.claude.com/docs/en/statusline#context-window-fields). Applying a second fixed reserve can trigger false warnings. For example, a current session reporting 76% of its auto-compact window used to display 91% with a 200k model.

| `STATUSLINE_CONTEXT` | Rule |
|---|---|
| `auto` (default) | Use reported mode from version 2.1.336. Below that version keep the previous estimate. Without a version, speed, effort or rate-limit fields select reported mode. |
| `reported` | Use `context_window.used_percentage`, with `remaining_percentage` as a fallback. No extra reserve is subtracted. |
| `full` | Calculate input tokens as a percentage of `context_window_size`. Unknown counts or sizes show `?`. |
| `legacy` | Estimate usable capacity by subtracting 33,000 from the model window, defaulting to a 200,000-token model. Windows of 33,000 or less use the full size. This estimate can exceed 100%. |

## Install

From a checked-out copy, review the script and place it in your preferred location. The shell variant requires Bash 3.2+ and jq. Git is optional. If replacing an existing file, keep your current version until you have tried the new one.

```bash
mkdir -p ~/.claude
cp -i statusline.sh ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

Merge the `statusLine` entry into the settings file you use for Claude Code. Preserve other keys.

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh",
    "padding": 1
  }
}
```

On Windows use your Git Bash path or the optional executable below. See [Claude Code configuration](https://code.claude.com/docs/en/statusline) for shell-specific quoting.

### Optional native narrow layout

Build this with Go 1.26+ and its standard library. The resulting executable needs no Go installation, Git, jq, access to the working tree or extra files. It supports `STATUSLINE_WIDTH` (default 64), `STATUSLINE_CONTEXT` and `NO_COLOR`. It always prints the width-limited layout.

```powershell
Set-Location focus
go test ./...
go build -trimpath -o focus.exe .
'{"version":"2.1.336","fast_mode":false,"effort":{"level":"high"}}' | .\focus.exe
```

Set the status line command to the executable path, for example `C:/Tools/ClaudeStatus/focus.exe` if you placed it there. Startup time depends on the host shell. Build the same directory with `go build -o focus .` on Unix.

## Performance and offline checks

Bash uses one jq process. In a regular checkout root it reads a symbolic branch from [Git's HEAD file](https://git-scm.com/docs/gitrepository-layout). Linked worktrees, nested directories, unusual layouts and detached states go through `git branch --show-current`. The working directory comes from `workspace.current_dir`, then `cwd`, then the process directory. There is no branch cache or transcript access.

Run `bash test.sh` from a checkout. It creates a temporary home and synthetic repositories and exercises the layouts, version boundary, missing fields, cost rounding, colors, Git fallbacks and invalid input. Run `go test ./...` inside `focus/` for the standalone renderer. Both suites consume `focus/testdata/width.tsv`. Empty input, multiple objects, malformed JSON and explicit errors exit with a diagnostic without printing a status line.

## License

MIT
