//go:build contract

package contract

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"path/filepath"
	"strings"
	"testing"
)

// TestFailureAnswers_RecordTheirCause is a source guard: a 500 or 503 hides its
// cause from the client, so the block that writes it must hand the cause to the
// log. Only a missing dependency has no cause to record.
func TestFailureAnswers_RecordTheirCause(t *testing.T) {
	answers := 0
	err := filepath.WalkDir("../../internal", func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") ||
			strings.HasPrefix(filepath.ToSlash(path), "../../internal/platform/http/") {
			return err
		}
		files := token.NewFileSet()
		parsed, err := parser.ParseFile(files, path, nil, 0)
		if err != nil {
			return err
		}
		ast.Inspect(parsed, func(node ast.Node) bool {
			if guard, ok := node.(*ast.IfStmt); ok && checksForNil(guard.Cond) {
				return false
			}
			var statements []ast.Stmt
			switch block := node.(type) {
			case *ast.BlockStmt:
				statements = block.List
			case *ast.CaseClause:
				statements = block.Body
			}
			recorded := false
			for _, statement := range statements {
				recorded = recorded || isCallTo(statement, "RecordError")
			}
			for _, statement := range statements {
				if !isCallTo(statement, "WriteError") || !answersServerFailure(statement) {
					continue
				}
				answers++
				if !recorded {
					t.Errorf("%s answers a server failure without RecordError", files.Position(statement.Pos()))
				}
			}
			return true
		})
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if answers < 40 {
		t.Errorf("only %d failure answers found; the guard no longer recognizes them", answers)
	}
}

// checksForNil reports a condition such as "h == nil || h.service == nil".
func checksForNil(cond ast.Expr) bool {
	comparison, ok := cond.(*ast.BinaryExpr)
	if !ok {
		return false
	}
	if comparison.Op == token.LOR {
		return checksForNil(comparison.X) && checksForNil(comparison.Y)
	}
	right, ok := comparison.Y.(*ast.Ident)
	return ok && comparison.Op == token.EQL && right.Name == "nil"
}

func isCallTo(statement ast.Stmt, name string) bool {
	expression, ok := statement.(*ast.ExprStmt)
	if !ok {
		return false
	}
	call, ok := expression.X.(*ast.CallExpr)
	if !ok {
		return false
	}
	selector, ok := call.Fun.(*ast.SelectorExpr)
	return ok && selector.Sel.Name == name
}

// answersServerFailure reports a 500 or 503 whose message is not "not configured".
func answersServerFailure(statement ast.Stmt) bool {
	failure, notConfigured := false, false
	ast.Inspect(statement, func(node ast.Node) bool {
		if selector, ok := node.(*ast.SelectorExpr); ok {
			name := selector.Sel.Name
			failure = failure || name == "StatusInternalServerError" || name == "StatusServiceUnavailable"
			notConfigured = notConfigured || strings.HasSuffix(name, "NotConfigured")
		}
		return true
	})
	return failure && !notConfigured
}
