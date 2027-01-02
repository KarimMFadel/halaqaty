//go:build contract

package contract

import (
	"go/parser"
	"go/token"
	"io/fs"
	"maps"
	"path/filepath"
	"strings"
	"testing"
)

// TestIdentityBoundary_FirebaseStaysInItsFiles keeps the sign-in provider
// replaceable (ADR-049): its library is imported only where a token is
// verified, where an erased identity is deleted, and where both are wired.
// Push messaging is outside that boundary but is listed here too, so that a
// new import of Firebase is always a decision.
func TestIdentityBoundary_FirebaseStaysInItsFiles(t *testing.T) {
	const library = "firebase.google.com/go/v4"
	allowed := map[string]string{
		"internal/auth/firebase_verifier.go":      library + "/auth",
		"internal/auth/account_erasure_worker.go": library + "/auth",
		"cmd/api/main.go":                         library,
		"cmd/api/push_sender.go":                  library + "/messaging",
	}
	found := map[string]string{}
	for _, root := range []string{"../../cmd", "../../internal"} {
		err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
			if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
				return err
			}
			parsed, err := parser.ParseFile(token.NewFileSet(), path, nil, parser.ImportsOnly)
			if err != nil {
				return err
			}
			for _, imported := range parsed.Imports {
				name := strings.Trim(imported.Path.Value, `"`)
				if !strings.HasPrefix(name, "firebase.google.com/") {
					continue
				}
				file := strings.TrimPrefix(filepath.ToSlash(path), "../../")
				found[file] = strings.TrimPrefix(found[file]+" "+name, " ")
			}
			return nil
		})
		if err != nil {
			t.Fatalf("read %s: %v", root, err)
		}
	}
	if !maps.Equal(found, allowed) {
		t.Errorf("files that import Firebase:\n got %v\nwant %v", found, allowed)
	}
}
