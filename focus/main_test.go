package main

import (
	"bufio"
	"bytes"
	"os"
	"strconv"
	"strings"
	"testing"
)

func TestSharedStatusLines(t *testing.T) {
	file, err := os.Open("testdata/width.tsv")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	scan := bufio.NewScanner(file)
	n := 0
	for scan.Scan() {
		fields := strings.SplitN(scan.Text(), "\t", 4)
		if len(fields) != 4 {
			t.Fatal("invalid fixture")
		}
		width, err := strconv.Atoi(fields[0])
		if err != nil {
			t.Fatal(err)
		}
		got, err := render([]byte(fields[3]), width, fields[1], false)
		if err != nil || got != fields[2] {
			t.Errorf("%s: want %q, got %q, %v", fields[1], fields[2], got, err)
		}
		n++
	}
	if err := scan.Err(); err != nil {
		t.Fatal(err)
	}
	if n == 0 {
		t.Fatal("empty fixture")
	}
}

func TestInvalid(t *testing.T) {
	for _, raw := range []string{"{", "null", "", "{} {}", "[]", `{"error":"ignored"}`} {
		if line, err := render([]byte(raw), 64, "auto", true); err == nil || line != "" {
			t.Errorf("accepted %q", raw)
		}
	}
	for _, w := range []int{-20, 0, 23, 241, 9999} {
		if _, err := render([]byte("{}"), w, "auto", true); err == nil {
			t.Errorf("accepted width %d", w)
		}
	}
	if _, err := render([]byte("{}"), 64, "invalid", true); err == nil {
		t.Error("accepted unknown context mode")
	}
}

func TestEveryWidth(t *testing.T) {
	payload := []byte(`{"model":{"display_name":"anything else"},"workspace":{"current_dir":"private"},"fast_mode":false,"effort":{"level":"xhigh"},"context_window":{"used_percentage":100,"total_input_tokens":1234567,"total_output_tokens":1234},"cost":{"total_cost_usd":20.2},"rate_limits":{"five_hour":{"used_percentage":33.2}}}`)
	for width := 24; width <= 240; width++ {
		line, err := render(payload, width, "auto", false)
		if err != nil || len(line) > width || !strings.Contains(line, "xhigh") || strings.ContainsAny(line, "\x1b\n\r") || strings.Contains(line, "private") || strings.Contains(line, "anything") {
			t.Fatalf("%d: %q: %v", width, line, err)
		}
		color, err := render(payload, width, "auto", true)
		if err != nil || color != "\x1b[31m"+line+"\x1b[0m" {
			t.Fatalf("%d: %q", width, color)
		}
	}
}

func TestFastVisible(t *testing.T) {
	line, err := render([]byte(`{"fast_mode":true,"effort":{"level":"xhigh"},"context_window":{"total_input_tokens":9000000000000000,"context_window_size":1}}`), 24, "full", false)
	if err != nil || len(line) > 24 || !strings.Contains(line, "Fast! xhigh") {
		t.Fatalf("warning hidden: %q, %v", line, err)
	}
}

func BenchmarkFocus(b *testing.B) {
	cases, err := os.ReadFile("testdata/width.tsv")
	if err != nil {
		b.Fatal(err)
	}
	payload := bytes.SplitN(bytes.SplitN(cases, []byte("\n"), 2)[0], []byte("\t"), 4)[3]
	b.ReportAllocs()
	for b.Loop() {
		if _, err := render(payload, 64, "auto", false); err != nil {
			b.Fatal(err)
		}
	}
}
