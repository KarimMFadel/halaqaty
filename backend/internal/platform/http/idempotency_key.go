package http

import (
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

const maxIdempotencyKeyLength = 128

// OptionalIdempotencyKey reads the retry key of a request that also works
// without one, because older apps send none. It answers 400 and returns false
// when the key is malformed.
func OptionalIdempotencyKey(w http.ResponseWriter, r *http.Request) (string, bool) {
	key := r.Header.Get(httpconst.HeaderIdempotencyKey)
	if len(key) > maxIdempotencyKeyLength || strings.TrimSpace(key) != key || !utf8.ValidString(key) {
		WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
			httpconst.FieldIdempotencyKey: httpconst.ErrorMessageIdempotencyKeyInvalid,
		})
		return "", false
	}
	return key, true
}
