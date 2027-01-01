// Command focus prints the bounded status line without starting Bash, jq or Git.
// It only consumes the status JSON on stdin and display options in the environment.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"strconv"
	"strings"
)

type object = map[string]any

func child(parent object, key string) object {
	v, _ := parent[key].(object)
	return v
}

func count(value any, fallback int64) int64 {
	n, ok := value.(float64)
	if s, isString := value.(string); isString {
		var err error
		n, err = strconv.ParseFloat(s, 64)
		ok = err == nil
	}
	if !ok || math.IsNaN(n) || n < 0 || n > 9007199254740991 {
		return fallback
	}
	return int64(n)
}

func percent(value any) int64 {
	n, ok := value.(float64)
	if !ok || n < 0 || n > 100 {
		return -1
	}
	return int64(n)
}

func modern(data object) bool {
	version, _ := data["version"].(string)
	version, _, _ = strings.Cut(version, "-")
	version, _, _ = strings.Cut(version, "+")
	parts := strings.Split(version, ".")
	if len(parts) >= 3 {
		a, x := strconv.Atoi(parts[0])
		b, y := strconv.Atoi(parts[1])
		c, z := strconv.Atoi(parts[2])
		if x == nil && y == nil && z == nil {
			return a > 2 || (a == 2 && (b > 1 || (b == 1 && c >= 336)))
		}
	}
	for _, k := range []string{"fast_mode", "effort", "rate_limits"} {
		if _, ok := data[k]; ok {
			return true
		}
	}
	return false
}

func contextPercent(data object, mode string, in int64) int64 {
	ctx := child(data, "context_window")
	size := count(ctx["context_window_size"], 0)
	if mode == "full" {
		if in < 0 || size == 0 {
			return -1
		}
		return in * 100 / size
	}
	if mode == "legacy" || (mode == "auto" && !modern(data)) {
		if size == 0 {
			size = 200000
		}
		usable := size
		if usable > 33000 {
			usable -= 33000
		}
		pct := min(count(ctx["used_percentage"], 0), int64(100))
		return (pct * size / 100) * 100 / usable
	}
	p := percent(ctx["used_percentage"])
	if p < 0 {
		if r := percent(ctx["remaining_percentage"]); r >= 0 {
			return 100 - r
		}
	}
	return p
}

func counters(ctx object) (int64, int64) {
	usage := child(ctx, "current_usage")
	in := count(ctx["total_input_tokens"], -1)
	if _, ok := usage["input_tokens"].(float64); ok && in < 0 {
		in = count(usage["input_tokens"], 0) + count(usage["cache_creation_input_tokens"], 0) + count(usage["cache_read_input_tokens"], 0)
	}
	out := ctx["total_output_tokens"]
	if out == nil {
		out = usage["output_tokens"]
	}
	return in, count(out, 0)
}

func tokens(value int64) string {
	if value < 1000 {
		return strconv.FormatInt(max(value, 0), 10)
	}
	d := int64(1000)
	if value >= 1000000 {
		d = 100000
	}
	q, r := value/d, value%d
	if r*2 > d || (r*2 == d && q%2 == 1) {
		q++
	}
	if d == 1000 {
		return fmt.Sprintf("%dk", q)
	}
	return fmt.Sprintf("%d.%dM", q/10, q%10)
}

func duration(ms int64) string {
	s := ms / 1000
	if s >= 3600 {
		return fmt.Sprintf("%dh%dm", s/3600, s/60%60)
	}
	if s >= 60 {
		return fmt.Sprintf("%dm", s/60)
	}
	return fmt.Sprintf("%ds", s)
}

func dollars(raw any) string {
	n, ok := raw.(float64)
	if !ok || n < 0 || n > 90071992547409 {
		return ""
	}
	if n > 0 && n < .01 {
		return "<$0.01"
	}
	cents := int64(n * 100)
	if n >= (float64(cents)+.5)/100 {
		cents++
	}
	return fmt.Sprintf("$%d.%02d", cents/100, cents%100)
}

func render(payload []byte, width int, mode string, color bool) (string, error) {
	var data object
	if err := json.Unmarshal(payload, &data); err != nil || data == nil || (data["error"] != nil && data["error"] != false) {
		return "", fmt.Errorf("expected one Claude Code status object")
	}
	if width < 24 || width > 240 {
		return "", fmt.Errorf("STATUSLINE_WIDTH must be from 24 to 240")
	}
	switch mode {
	case "", "auto":
		mode = "auto"
	case "reported", "legacy", "full":
	default:
		return "", fmt.Errorf("invalid STATUSLINE_CONTEXT")
	}
	in, out := counters(child(data, "context_window"))
	p := contextPercent(data, mode, in)
	line, tint := "ctx:?", "2"
	if p >= 0 {
		line, tint = fmt.Sprintf("ctx:%d%%", p), "32"
		if p >= 80 {
			line += "!!"
			tint = "31"
		} else if p >= 50 {
			line += "!"
			tint = "33"
		}
	}
	tag := ""
	if fast, known := data["fast_mode"].(bool); known {
		if fast {
			tag = " Fast!"
		} else {
			tag = " Standard"
		}
	}
	if level, ok := child(data, "effort")["level"].(string); ok {
		switch level {
		case "low", "medium", "high", "xhigh", "max":
			tag += " " + level
		}
	}
	if len(line)+len(tag) > width {
		tag = strings.Replace(tag, "Standard", "Std", 1)
		if len(line)+len(tag) > width {
			line = "ctx:>999%!!"
		}
	}
	line += tag
	appendWord := func(word string) {
		if word != "" && len(line)+1+len(word) <= width {
			line += " " + word
		}
	}
	limits := child(data, "rate_limits")
	for _, kind := range [][2]string{{"five_hour", "5h"}, {"seven_day", "7d"}, {"spend_limit", "cap"}} {
		if pct := percent(child(limits, kind[0])["used_percentage"]); pct >= 0 {
			appendWord(fmt.Sprintf("%s:%d%%", kind[1], pct))
		}
	}
	cost := child(data, "cost")
	appendWord(dollars(cost["total_cost_usd"]))
	appendWord(duration(count(cost["total_duration_ms"], 0)))
	appendWord("in:" + tokens(in))
	appendWord("out:" + tokens(out))
	if color {
		return "\x1b[" + tint + "m" + line + "\x1b[0m", nil
	}
	return line, nil
}

func run() error {
	width := 64
	if arg := os.Getenv("STATUSLINE_WIDTH"); arg != "" {
		n, err := strconv.Atoi(arg)
		if err != nil || strconv.Itoa(n) != arg {
			return fmt.Errorf("invalid STATUSLINE_WIDTH")
		}
		width = n
	}
	raw, err := io.ReadAll(os.Stdin)
	if err != nil {
		return fmt.Errorf("could not read session data")
	}
	line, err := render(raw, width, os.Getenv("STATUSLINE_CONTEXT"), os.Getenv("NO_COLOR") == "")
	if err != nil {
		return err
	}
	_, err = fmt.Println(line)
	return err
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "focus:", err)
		os.Exit(1)
	}
}
