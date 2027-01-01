package config

import (
	"encoding/base64"
	"fmt"
	"os"
	"strconv"
	"time"
)

// LoadSessionRoomKey reads the backend-only HMAC key used to derive stable
// opaque media room references. The value is base64-encoded so deployments do
// not need to rely on shell-safe handling of arbitrary key bytes.
func LoadSessionRoomKey() ([]byte, error) {
	return loadSessionRoomKey(os.Getenv)
}

func loadSessionRoomKey(getenv func(string) string) ([]byte, error) {
	raw := getenv("SESSION_MEDIA_ROOM_HMAC_KEY")
	if raw == "" {
		return nil, fmt.Errorf("SESSION_MEDIA_ROOM_HMAC_KEY is required when live sessions are configured")
	}
	key, err := base64.StdEncoding.DecodeString(raw)
	if err != nil {
		return nil, fmt.Errorf("SESSION_MEDIA_ROOM_HMAC_KEY must be base64: %w", err)
	}
	if len(key) < 32 {
		return nil, fmt.Errorf("SESSION_MEDIA_ROOM_HMAC_KEY must decode to at least 32 bytes")
	}
	return key, nil
}

// AuthConfig centralizes auth/session/rate-limit/timeout settings.
type AuthConfig struct {
	FirebaseProjectID      string
	SessionInactivityTTL   time.Duration
	SessionAbsoluteTTL     time.Duration
	RequestTimeout         time.Duration
	RateLimitPerIPPerMin   int
	RateLimitPerUserPerMin int
	WSMaxConnectionsPerUsr int
	WSMaxMessagesPerMin    int
	TrustedProxyCount      int
	MetricsToken           string

	// ErasureKnownFirebaseUID names an account that must exist in the Firebase
	// project before the erasure worker runs (SP-005). Empty keeps erasure off.
	ErasureKnownFirebaseUID string
	// ClosedEmailKey keys the fingerprint of an email kept for a year after
	// staff closed the account (F-022). Empty keeps none. Never log it.
	ClosedEmailKey string
	// MinAppBuild is the oldest build number of the mobile app that still works
	// with this server. An older app asks the person to update. Zero stops none.
	MinAppBuild int
}

const closedEmailKeyMinLength = 32

// DefaultAuthConfig provides production-safe defaults.
func DefaultAuthConfig() AuthConfig {
	return AuthConfig{
		SessionInactivityTTL: 30 * 24 * time.Hour,
		SessionAbsoluteTTL:   90 * 24 * time.Hour,
		RequestTimeout:       15 * time.Second,
		// One address can be a whole circle on the same Wi-Fi, or many customers
		// of a mobile network, so its limit only stops floods. The limit for one
		// person is the next one, and must stay the smaller of the two.
		RateLimitPerIPPerMin:   600,
		RateLimitPerUserPerMin: 240,
		WSMaxConnectionsPerUsr: 3,
		WSMaxMessagesPerMin:    30,
	}
}

// LoadAuthConfig reads env overrides for auth and rate-limit behavior.
func LoadAuthConfig() (AuthConfig, error) {
	return loadAuthConfig(os.Getenv)
}

func loadAuthConfig(getenv func(string) string) (AuthConfig, error) {
	cfg := DefaultAuthConfig()
	cfg.FirebaseProjectID = getenv("FIREBASE_PROJECT_ID")
	cfg.ErasureKnownFirebaseUID = getenv("ERASURE_KNOWN_FIREBASE_UID")
	cfg.MetricsToken = getenv("METRICS_TOKEN")
	cfg.ClosedEmailKey = getenv("CLOSED_EMAIL_KEY")
	if n := len(cfg.ClosedEmailKey); n > 0 && n < closedEmailKeyMinLength {
		return AuthConfig{}, fmt.Errorf("CLOSED_EMAIL_KEY must have at least %d characters", closedEmailKeyMinLength)
	}

	var err error
	cfg.SessionInactivityTTL, err = envDuration(getenv, "AUTH_SESSION_INACTIVITY_TTL", cfg.SessionInactivityTTL)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.SessionAbsoluteTTL, err = envDuration(getenv, "AUTH_SESSION_ABSOLUTE_TTL", cfg.SessionAbsoluteTTL)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.RequestTimeout, err = envDuration(getenv, "AUTH_REQUEST_TIMEOUT", cfg.RequestTimeout)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.RateLimitPerIPPerMin, err = envInt(getenv, "AUTH_RATE_LIMIT_IP_PER_MIN", cfg.RateLimitPerIPPerMin)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.RateLimitPerUserPerMin, err = envInt(getenv, "AUTH_RATE_LIMIT_USER_PER_MIN", cfg.RateLimitPerUserPerMin)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.WSMaxConnectionsPerUsr, err = envInt(getenv, "AUTH_WS_MAX_CONNECTIONS_PER_USER", cfg.WSMaxConnectionsPerUsr)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.WSMaxMessagesPerMin, err = envInt(getenv, "AUTH_WS_MAX_MESSAGES_PER_MIN", cfg.WSMaxMessagesPerMin)
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.TrustedProxyCount, err = envCount(getenv, "AUTH_TRUSTED_PROXY_COUNT")
	if err != nil {
		return AuthConfig{}, err
	}
	cfg.MinAppBuild, err = envCount(getenv, "MIN_APP_BUILD")
	if err != nil {
		return AuthConfig{}, err
	}

	return cfg, nil
}

func envDuration(getenv func(string) string, key string, fallback time.Duration) (time.Duration, error) {
	raw := getenv(key)
	if raw == "" {
		return fallback, nil
	}

	dur, err := time.ParseDuration(raw)
	if err != nil {
		return 0, fmt.Errorf("%s invalid duration %q: %w", key, raw, err)
	}
	if dur <= 0 {
		return 0, fmt.Errorf("%s must be > 0", key)
	}

	return dur, nil
}

// envCount reads a setting for which zero, the default, is a valid value.
func envCount(getenv func(string) string, key string) (int, error) {
	raw := getenv(key)
	if raw == "" {
		return 0, nil
	}

	count, err := strconv.Atoi(raw)
	if err != nil {
		return 0, fmt.Errorf("%s invalid integer %q: %w", key, raw, err)
	}
	if count < 0 {
		return 0, fmt.Errorf("%s must be >= 0", key)
	}

	return count, nil
}

func envInt(getenv func(string) string, key string, fallback int) (int, error) {
	raw := getenv(key)
	if raw == "" {
		return fallback, nil
	}

	value, err := strconv.Atoi(raw)
	if err != nil {
		return 0, fmt.Errorf("%s invalid integer %q: %w", key, raw, err)
	}
	if value <= 0 {
		return 0, fmt.Errorf("%s must be > 0", key)
	}

	return value, nil
}
