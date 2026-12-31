//go:build integration

// These tests are bounded policy guards over two declarative artifacts
// (docker-compose.yml, .env.example) required by Spec-Kit task T013 and
// ADR-047: the file content IS the deliverable being verified (image pinned by
// digest, console off, secret-free placeholders, healthcheck, volume,
// versioning init). They supplement, not replace, the behavioral coverage in
// backend/internal/platform/config and backend/internal/chat tests.

package integration

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// chatMediaRepoPath resolves a repo-root-relative path from this test file's
// location (backend/tests/integration), following the runMigrationFile
// runtime.Caller pattern so the test works from any working directory.
func chatMediaRepoPath(t *testing.T, elements ...string) string {
	t.Helper()
	_, currentFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("could not determine test file path")
	}
	return filepath.Join(append([]string{filepath.Dir(currentFile), "..", "..", ".."}, elements...)...)
}

func chatMediaReadFile(t *testing.T, elements ...string) string {
	t.Helper()
	raw, err := os.ReadFile(chatMediaRepoPath(t, elements...))
	if err != nil {
		t.Fatalf("read %s: %v", filepath.Join(elements...), err)
	}
	return string(raw)
}

// composeServiceBlock extracts one top-level service's block from the compose
// file by indentation: from the "  <service>:" key until the next service or
// top-level key. The compose file is project-owned and two-space indented.
func composeServiceBlock(t *testing.T, compose, service string) string {
	t.Helper()
	var block []string
	inBlock := false
	for _, line := range strings.Split(compose, "\n") {
		if strings.HasPrefix(line, "  "+service+":") {
			inBlock = true
			continue
		}
		if !inBlock {
			continue
		}
		if trimmed := strings.TrimRight(line, " \t\r"); trimmed == "" {
			block = append(block, line)
			continue
		}
		// Service body keys live at four-space indent; a shallower key ends
		// the block.
		if !strings.HasPrefix(line, "    ") {
			break
		}
		block = append(block, line)
	}
	if len(block) == 0 {
		t.Fatalf("compose service %q not found", service)
	}
	return strings.Join(block, "\n")
}

// envExampleValue returns the value of one KEY=value line in .env.example.
func envExampleValue(t *testing.T, content, key string) string {
	t.Helper()
	for _, line := range strings.Split(content, "\n") {
		if after, ok := strings.CutPrefix(line, key+"="); ok {
			return strings.TrimSpace(strings.TrimRight(after, "\r"))
		}
	}
	t.Fatalf(".env.example is missing %s", key)
	return ""
}

// pinnedObjectStoreImage is the reviewed RustFS release (ADR-047). The digest
// keeps a moved tag from changing what runs.
const pinnedObjectStoreImage = "rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620"

func TestChatObjectStoreCompose_ServiceVolumeHealthcheckAndBucketInit(t *testing.T) {
	compose := chatMediaReadFile(t, "docker-compose.yml")

	store := composeServiceBlock(t, compose, "rustfs")
	for _, fragment := range []string{
		"image: " + pinnedObjectStoreImage,
		`RUSTFS_CONSOLE_ENABLE: "false"`,
		"RUSTFS_CORS_ALLOWED_ORIGINS:",
		"halaqaty-rustfs-data:/data",
		"healthcheck:",
		"RUSTFS_ACCESS_KEY: ${RUSTFS_ACCESS_KEY:-",
		"RUSTFS_SECRET_KEY: ${RUSTFS_SECRET_KEY:-",
	} {
		if !strings.Contains(store, fragment) {
			t.Fatalf("compose rustfs service missing %q:\n%s", fragment, store)
		}
	}

	if !strings.Contains(compose, "  halaqaty-rustfs-data:") {
		t.Fatal("compose must declare the persistent halaqaty-rustfs-data volume at top level")
	}

	init := composeServiceBlock(t, compose, "rustfs-init")
	for _, fragment := range []string{
		"image: " + pinnedObjectStoreImage,
		"condition: service_healthy",
		"rc bucket create --ignore-existing",
		"rc bucket version enable",
		"CHAT_MEDIA_BUCKET: ${CHAT_MEDIA_BUCKET:-halaqaty-chat}",
	} {
		if !strings.Contains(init, fragment) {
			t.Fatalf("compose rustfs-init service missing %q:\n%s", fragment, init)
		}
	}
}

func TestChatObjectStoreEnvExample_PlaceholdersOnlyAndBoundedDefaults(t *testing.T) {
	content := chatMediaReadFile(t, ".env.example")

	required := []struct {
		key  string
		want string
	}{
		{key: "RUSTFS_ACCESS_KEY", want: "minioadmin"},
		{key: "RUSTFS_SECRET_KEY", want: "minioadmin"},
		{key: "RUSTFS_PORT", want: "9000"},
		{key: "CHAT_MEDIA_ENDPOINT", want: "localhost:9000"},
		{key: "CHAT_MEDIA_USE_SSL", want: "false"},
		{key: "CHAT_MEDIA_ACCESS_KEY_ID", want: "minioadmin"},
		{key: "CHAT_MEDIA_SECRET_ACCESS_KEY", want: ""},
		{key: "CHAT_MEDIA_BUCKET", want: "halaqaty-chat"},
		{key: "CHAT_MEDIA_PRESIGN_TTL", want: "168h"},
		{key: "CHAT_MEDIA_OPERATION_TIMEOUT", want: "60s"},
	}
	for _, tc := range required {
		tc := tc
		t.Run(tc.key, func(t *testing.T) {
			value := envExampleValue(t, content, tc.key)
			if value != tc.want {
				t.Fatalf("%s: got %q, want %q", tc.key, value, tc.want)
			}
			// Placeholder guard for the gitleaks gate: no shipped value may
			// look like a real credential.
			if len(value) > 24 {
				t.Fatalf("%s ships a high-entropy value (len %d); placeholder values only", tc.key, len(value))
			}
		})
	}
}
