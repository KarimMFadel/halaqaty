package main

import (
	"errors"
	"fmt"
	"net"
	"strings"

	"github.com/jackc/pgx/v5"
)

// databasePrefix marks the databases this tool creates. It never seeds, loads,
// or drops a database without it.
const databasePrefix = "halaqaty_load_"

// parseLocalAdminURL accepts only a PostgreSQL address on this computer. The
// tool has no option for an API address: it starts its own API and sends load
// to nothing else, so there is no address to get wrong.
func parseLocalAdminURL(raw string) (*pgx.ConnConfig, error) {
	if strings.TrimSpace(raw) == "" {
		return nil, errors.New("LOAD_ADMIN_DATABASE_URL is not set")
	}
	config, err := pgx.ParseConfig(raw)
	if err != nil {
		// The parse error can repeat the address, which holds a password.
		return nil, errors.New("LOAD_ADMIN_DATABASE_URL is not a valid PostgreSQL address")
	}
	hosts := []string{config.Host}
	for _, fallback := range config.Fallbacks {
		hosts = append(hosts, fallback.Host)
	}
	for _, host := range hosts {
		if !isLoopback(host) {
			return nil, fmt.Errorf("refusing to run: the database host %q is not this computer", host)
		}
	}
	return config, nil
}

func isLoopback(host string) bool {
	if strings.EqualFold(host, "localhost") {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}
