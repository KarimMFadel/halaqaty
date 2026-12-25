package main

import (
	"strings"
	"testing"
)

func TestParseLocalAdminURL(t *testing.T) {
	cases := []struct {
		name, url string
		wantErr   string
	}{
		{"localhost", "postgres://u:p@localhost:5432/postgres", ""},
		{"IPv4 loopback", "postgres://u:p@127.0.0.1:5432/postgres", ""},
		{"IPv6 loopback", "postgres://u:p@[::1]:5432/postgres", ""},
		{"empty", " ", "not set"},
		{"malformed", "postgres://u:hunter2@localhost:port/x", "not a valid"},
		{"public host", "postgres://u:p@db.example.com:5432/halaqaty", "not this computer"},
		{"private network", "postgres://u:p@10.0.0.5:5432/halaqaty", "not this computer"},
		{"looks local", "postgres://u:p@localhost.example.com:5432/x", "not this computer"},
		{"remote fallback", "postgres://u:p@localhost:5432,db.example.com:5432/x", "not this computer"},
		{"host in query", "postgres://u:p@localhost:5432/x?host=db.example.com", "not this computer"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := parseLocalAdminURL(tc.url)
			if tc.wantErr == "" {
				if err != nil {
					t.Fatalf("refused a local address: %v", err)
				}
				return
			}
			if err == nil || !strings.Contains(err.Error(), tc.wantErr) {
				t.Fatalf("error = %v, want it to contain %q", err, tc.wantErr)
			}
			if strings.Contains(err.Error(), "hunter2") {
				t.Fatal("the error repeats the password")
			}
		})
	}
}
