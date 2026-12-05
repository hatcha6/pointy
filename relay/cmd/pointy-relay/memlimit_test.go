package main

import "testing"

func TestParseMemoryLimit(t *testing.T) {
	cases := map[string]struct {
		want int64
		ok   bool
	}{
		"1073741824\n":        {1 << 30, true},
		"max\n":               {0, false},
		"9223372036854771712": {0, false},
		"":                    {0, false},
		"0":                   {0, false},
	}
	for raw, c := range cases {
		got, ok := parseMemoryLimit(raw)
		if got != c.want || ok != c.ok {
			t.Errorf("parseMemoryLimit(%q) = %d, %v; want %d, %v", raw, got, ok, c.want, c.ok)
		}
	}
}
