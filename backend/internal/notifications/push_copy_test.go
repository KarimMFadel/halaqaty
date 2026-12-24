package notifications_test

import (
	"context"
	"regexp"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

var (
	arabicLetter = regexp.MustCompile(`\p{Arabic}`)
	latinLetter  = regexp.MustCompile(`\p{Latin}`)
)

func dispatchedPush(t *testing.T, intent notifications.DispatchIntent, language string) notifications.PushMessage {
	t.Helper()
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true, Language: language, QuietHours: notifications.QuietHours{Timezone: "UTC"},
		},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "token"}},
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
	d.EligibilityRecheck = func(context.Context, notifications.DispatchIntent) (bool, error) { return true, nil }
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent=%d, want 1", len(sender.sent))
	}
	return sender.sent[0]
}

func TestPushFollowsRecipientLanguageForEveryType(t *testing.T) {
	for _, preference := range notifications.EventPreferences() {
		t.Run(string(preference.Type), func(t *testing.T) {
			intent := testIntent()
			intent.Type = preference.Type

			english := dispatchedPush(t, intent, "en")
			if english.Title != intent.Title || english.Body != intent.Body {
				t.Errorf("en push=%q/%q, want the stored English text", english.Title, english.Body)
			}
			arabic := dispatchedPush(t, intent, "ar")
			assertArabicOnly(t, arabic)
		})
	}
}

func assertArabicOnly(t *testing.T, push notifications.PushMessage) {
	t.Helper()
	for _, text := range []string{push.Title, push.Body} {
		if !arabicLetter.MatchString(text) || latinLetter.MatchString(text) {
			t.Errorf("ar push text=%q, want Arabic only", text)
		}
	}
}

// Types that are easy to swap say the right thing.
func TestArabicPushTitlesMatchTheirEvent(t *testing.T) {
	for eventType, title := range map[notifications.EventType]string{
		notifications.EventQueueNextSoon:  "اقترب دورك في التلاوة",
		notifications.EventQueueYourTurn:  "جاء دورك في التلاوة",
		notifications.EventSessionStarted: "بدأت الجلسة",
		notifications.EventSessionEnded:   "انتهت الجلسة",
		notifications.EventGroupMessage:   "رسالة جديدة في الحلقة",
		notifications.EventPrivateMessage: "رسالة خاصة جديدة",
	} {
		intent := testIntent()
		intent.Type = eventType
		if got := dispatchedPush(t, intent, "ar").Title; got != title {
			t.Errorf("%s title=%q, want %q", eventType, got, title)
		}
	}
}

func TestPushWithUnknownLanguageIsArabic(t *testing.T) {
	want := dispatchedPush(t, testIntent(), "ar")
	for _, language := range []string{"", "fr"} {
		if got := dispatchedPush(t, testIntent(), language); got.Title != want.Title || got.Body != want.Body {
			t.Errorf("language %q push=%q/%q, want the Arabic default", language, got.Title, got.Body)
		}
	}
}

func TestPushOfUnknownTypeKeepsStoredText(t *testing.T) {
	intent := testIntent()
	intent.Type = "future_type"
	if got := dispatchedPush(t, intent, "ar"); got.Title != intent.Title || got.Body != intent.Body {
		t.Errorf("push=%q/%q, want the stored text", got.Title, got.Body)
	}
}

// The owner-erased notices share a type with other circle notices but say
// something else, in Arabic as in English.
func TestOwnerErasedPushHasItsOwnArabicText(t *testing.T) {
	for _, eventType := range []notifications.EventType{notifications.EventCircleArchived, notifications.EventCircleTakeoverAvailable} {
		ordinary := testIntent()
		ordinary.Type, ordinary.SourceEventID = eventType, string(eventType)+":"+uuid.NewString()
		erased := ordinary
		erased.SourceEventID = "circle_owner_erased:" + uuid.NewString() + ":" + uuid.NewString()

		got := dispatchedPush(t, erased, "ar")
		assertArabicOnly(t, got)
		if other := dispatchedPush(t, ordinary, "ar"); got.Body == other.Body {
			t.Errorf("%s: owner-erased push body=%q, want its own text", eventType, got.Body)
		}
	}
}

func TestPushUsesLanguageCurrentAtEachDeviceSend(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true, Language: "ar", QuietHours: notifications.QuietHours{Timezone: "UTC"},
		},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "one"}, {DeviceTokenID: uuid.New(), Token: "two"}},
	}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error {
		store.gates.Language = "en"
		return nil
	}}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 2 || !arabicLetter.MatchString(sender.sent[0].Title) || sender.sent[1].Title != intent.Title {
		t.Fatalf("sent=%+v, want Arabic, then the stored English after the change", sender.sent)
	}
}
