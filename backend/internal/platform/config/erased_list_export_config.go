package config

import (
	"fmt"
	"os"
	"strings"
)

// ErasedListExportConfig names the off-server bucket where the erasure worker
// writes the erased and pending list (F-001 T148, SP-002, SP-003). It is the
// bucket that holds the off-server backup copies. SecretAccessKey is a
// credential: String and GoString redact it.
type ErasedListExportConfig struct {
	Endpoint        string
	UseSSL          bool
	AccessKeyID     string
	SecretAccessKey string
	Bucket          string
}

// String returns a log-safe representation with the secret redacted.
func (c ErasedListExportConfig) String() string {
	return fmt.Sprintf("ErasedListExportConfig{Endpoint:%q UseSSL:%t AccessKeyID:%q SecretAccessKey:[REDACTED] Bucket:%q}",
		c.Endpoint, c.UseSSL, c.AccessKeyID, c.Bucket)
}

// GoString returns the same redacted representation.
func (c ErasedListExportConfig) GoString() string { return c.String() }

// LoadErasedListExportConfig reads the ERASED_LIST_EXPORT_* settings. With none
// set it returns the zero config, and the worker raises its export alert on
// every run. With any set, endpoint (host[:port]), access key, secret and bucket
// are all required. TLS is on unless ERASED_LIST_EXPORT_USE_SSL is false.
func LoadErasedListExportConfig() (ErasedListExportConfig, error) {
	return loadErasedListExportConfig(os.Getenv)
}

func loadErasedListExportConfig(getenv func(string) string) (ErasedListExportConfig, error) {
	cfg := ErasedListExportConfig{
		Endpoint:        strings.TrimSpace(getenv("ERASED_LIST_EXPORT_ENDPOINT")),
		AccessKeyID:     strings.TrimSpace(getenv("ERASED_LIST_EXPORT_ACCESS_KEY_ID")),
		SecretAccessKey: strings.TrimSpace(getenv("ERASED_LIST_EXPORT_SECRET_ACCESS_KEY")),
		Bucket:          strings.TrimSpace(getenv("ERASED_LIST_EXPORT_BUCKET")),
	}
	useSSL := getenv("ERASED_LIST_EXPORT_USE_SSL")
	if cfg == (ErasedListExportConfig{}) && useSSL == "" {
		return ErasedListExportConfig{}, nil
	}
	for _, required := range []struct{ key, value string }{
		{"ERASED_LIST_EXPORT_ENDPOINT", cfg.Endpoint},
		{"ERASED_LIST_EXPORT_ACCESS_KEY_ID", cfg.AccessKeyID},
		{"ERASED_LIST_EXPORT_SECRET_ACCESS_KEY", cfg.SecretAccessKey},
		{"ERASED_LIST_EXPORT_BUCKET", cfg.Bucket},
	} {
		if required.value == "" {
			return ErasedListExportConfig{}, fmt.Errorf("%s is required when the erased-list export is configured", required.key)
		}
	}
	if strings.Contains(cfg.Endpoint, "://") {
		return ErasedListExportConfig{}, fmt.Errorf("ERASED_LIST_EXPORT_ENDPOINT must be host[:port] without scheme, got %q", cfg.Endpoint)
	}
	var err error
	if cfg.UseSSL, err = envBool(getenv, "ERASED_LIST_EXPORT_USE_SSL", true); err != nil {
		return ErasedListExportConfig{}, err
	}
	return cfg, nil
}
