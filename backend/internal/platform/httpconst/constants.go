package httpconst

import (
	"mime"
	"strings"
)

const (
	HeaderAuthorization = "Authorization"
	HeaderContentType   = "Content-Type"
	HeaderForwardedFor  = "X-Forwarded-For"
	HeaderSessionID     = "X-Halaqaty-Session-ID"
	HeaderRequestID     = "X-Request-ID"
	HeaderCacheControl  = "Cache-Control"
	HeaderPragma        = "Pragma"
	// HeaderIdempotencyKey is the required retry-identity header of the
	// idempotent chat send contracts (F-003, F-004).
	HeaderIdempotencyKey = "Idempotency-Key"
	// HeaderMinAppBuild names, on every answer, the oldest build of the mobile
	// app that still works with this server. Zero stops no app.
	HeaderMinAppBuild = "X-Halaqaty-Min-App-Build"
)

const (
	AuthSchemeBearer = "Bearer"
)

const (
	ContentTypeApplicationJSON = "application/json"
	// ContentTypeWebhookJSON is the JSON type the media provider signs its webhooks with.
	ContentTypeWebhookJSON = "application/webhook+json"
	CacheControlNoStore    = "no-store"
	PragmaNoCache          = "no-cache"
)

// IsJSONContentType reports whether the header value is application/json.
func IsJSONContentType(contentTypeHeader string) bool {
	trimmedContentType := strings.TrimSpace(contentTypeHeader)
	if trimmedContentType == "" {
		return false
	}

	mediaType, _, parseError := mime.ParseMediaType(trimmedContentType)
	if parseError != nil {
		return false
	}

	return mediaType == ContentTypeApplicationJSON
}
