//go:build integration

package notifications_test

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
)

// A new account whose first profile save carries the phone's time zone gets
// the default quiet hours, 22:00-07:00, on that clock with no setting touched.
func TestQuietHoursOfNewAccountFollowTimeZoneOfFirstProfileSave(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	fullName, country, birthDate, zone := "Maryam Ali", "EG", "1990-05-01", "Africa/Cairo"
	if _, err := profile.NewService(profile.NewRepository(pool)).UpdateMe(ctx, userID.String(), profile.UpdateProfileRequest{
		FullName: &fullName, Country: &country, BirthDate: &birthDate, Timezone: &zone,
	}); err != nil {
		t.Fatalf("complete profile: %v", err)
	}

	gates, err := notifications.NewRepository(pool).LoadDispatchGates(ctx, userID, notifications.EventCircleArchived)
	if err != nil {
		t.Fatalf("load dispatch gates: %v", err)
	}

	// Cairo is UTC+2 in January and UTC+3 in July.
	for _, tc := range []struct {
		name string
		now  time.Time
		want bool
	}{
		{"winter 21:59", time.Date(2027, 1, 10, 19, 59, 0, 0, time.UTC), false},
		{"winter 22:00", time.Date(2027, 1, 10, 20, 0, 0, 0, time.UTC), true},
		{"winter 06:59", time.Date(2027, 1, 11, 4, 59, 0, 0, time.UTC), true},
		{"winter 07:00", time.Date(2027, 1, 11, 5, 0, 0, 0, time.UTC), false},
		{"summer 22:00", time.Date(2027, 7, 10, 19, 0, 0, 0, time.UTC), true},
		{"summer 07:00", time.Date(2027, 7, 11, 4, 0, 0, 0, time.UTC), false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := notifications.IsQuietHours(gates.QuietHours, tc.now)
			if err != nil {
				t.Fatalf("IsQuietHours: %v", err)
			}
			if got != tc.want {
				t.Fatalf("quiet=%t, want %t", got, tc.want)
			}
		})
	}
}
