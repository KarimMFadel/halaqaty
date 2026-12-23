package config

import (
	"fmt"
	"strings"
	"testing"
)

func erasedListEnv(overrides map[string]string) func(string) string {
	env := map[string]string{
		"ERASED_LIST_EXPORT_ENDPOINT":          "fsn1.your-objectstorage.com",
		"ERASED_LIST_EXPORT_ACCESS_KEY_ID":     "export-key",
		"ERASED_LIST_EXPORT_SECRET_ACCESS_KEY": "export-secret",
		"ERASED_LIST_EXPORT_BUCKET":            "halaqaty-backups",
	}
	for key, value := range overrides {
		env[key] = value
	}
	return func(key string) string { return env[key] }
}

func TestLoadErasedListExportConfig_EmptyWhenUnset(t *testing.T) {
	cfg, err := loadErasedListExportConfig(func(string) string { return "" })
	if err != nil || cfg != (ErasedListExportConfig{}) {
		t.Fatalf("got %+v, %v; want the zero config", cfg, err)
	}
}

// The list goes off the server, so TLS is on unless turned off.
func TestLoadErasedListExportConfig_DefaultsToTLS(t *testing.T) {
	cfg, err := loadErasedListExportConfig(erasedListEnv(nil))
	if err != nil {
		t.Fatalf("load: %v", err)
	}
	want := ErasedListExportConfig{Endpoint: "fsn1.your-objectstorage.com", UseSSL: true, AccessKeyID: "export-key",
		SecretAccessKey: "export-secret", Bucket: "halaqaty-backups"}
	if cfg != want {
		t.Fatalf("got %+v, want %+v", cfg, want)
	}
}

func TestLoadErasedListExportConfig_RefusesAPartialSet(t *testing.T) {
	for _, key := range []string{"ERASED_LIST_EXPORT_ENDPOINT", "ERASED_LIST_EXPORT_ACCESS_KEY_ID",
		"ERASED_LIST_EXPORT_SECRET_ACCESS_KEY", "ERASED_LIST_EXPORT_BUCKET"} {
		if _, err := loadErasedListExportConfig(erasedListEnv(map[string]string{key: ""})); err == nil || !strings.Contains(err.Error(), key) {
			t.Fatalf("without %s: err = %v", key, err)
		}
	}
	if _, err := loadErasedListExportConfig(erasedListEnv(map[string]string{"ERASED_LIST_EXPORT_ENDPOINT": "https://host"})); err == nil {
		t.Fatal("an endpoint with a scheme was accepted")
	}
	if _, err := loadErasedListExportConfig(erasedListEnv(map[string]string{"ERASED_LIST_EXPORT_USE_SSL": "maybe"})); err == nil {
		t.Fatal("an unreadable USE_SSL was accepted")
	}
}

func TestErasedListExportConfig_RedactsTheSecret(t *testing.T) {
	cfg, err := loadErasedListExportConfig(erasedListEnv(nil))
	if err != nil {
		t.Fatal(err)
	}
	for _, text := range []string{fmt.Sprintf("%v", cfg), fmt.Sprintf("%+v", cfg), fmt.Sprintf("%#v", cfg)} {
		if strings.Contains(text, "export-secret") {
			t.Fatalf("secret in %q", text)
		}
	}
}
