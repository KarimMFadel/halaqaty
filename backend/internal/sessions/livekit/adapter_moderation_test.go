package livekit

import (
	"context"
	"errors"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	lkmodel "github.com/livekit/protocol/livekit"
	"github.com/twitchtv/twirp"
)

func TestMuteAll_ContinuesPastFailuresAndReportsThem(t *testing.T) {
	failure := errors.New("provider unavailable")
	rooms := &fakeRoomClient{
		partics: []*lkmodel.ParticipantInfo{
			{Identity: "student-1", Tracks: []*lkmodel.TrackInfo{audioTrack("tr-1")}},
			{Identity: "student-2", Tracks: []*lkmodel.TrackInfo{audioTrack("tr-2")}},
			{Identity: "student-3", Tracks: []*lkmodel.TrackInfo{audioTrack("tr-3")}},
		},
		muteErrs: map[string]error{"tr-1": failure},
	}
	adapter, _ := newTestAdapter(rooms)

	if err := adapter.MuteAll(context.Background(), "room-ref-mute-all"); !errors.Is(err, failure) {
		t.Fatalf("MuteAll error = %v, want the provider failure", err)
	}
	if len(rooms.muted) != 3 {
		t.Fatalf("mute calls = %d, want every participant attempted", len(rooms.muted))
	}
	for _, req := range rooms.muted {
		if !req.Muted {
			t.Fatalf("request %+v would open a microphone", req)
		}
	}
}

func TestMute_ParticipantWhoJustLeftCountsAsSuccess(t *testing.T) {
	rooms := &fakeRoomClient{
		partics:  []*lkmodel.ParticipantInfo{{Identity: "student-1", Tracks: []*lkmodel.TrackInfo{audioTrack("tr-1")}}},
		muteErrs: map[string]error{"tr-1": twirp.NotFoundError("participant left")},
	}
	adapter, _ := newTestAdapter(rooms)

	if err := adapter.MuteAll(context.Background(), "room-ref-left"); err != nil {
		t.Fatalf("MuteAll = %v, want success for someone who left", err)
	}
}

func TestRemoveParticipant_ProviderFailure_SurfacesError(t *testing.T) {
	rooms := &fakeRoomClient{removeErr: errors.New("participant disconnect failed")}
	adapter, _ := newTestAdapter(rooms)

	err := adapter.RemoveParticipant(context.Background(), sessions.MediaRoomRef("room-ref-rm-err"), "student-9")
	if err == nil {
		t.Fatal("RemoveParticipant must surface provider failures")
	}
	if !errors.Is(err, rooms.removeErr) {
		t.Fatalf("RemoveParticipant error = %v, want wrapped provider error", err)
	}
}

func TestRemoveParticipant_WhoAlreadyLeftCountsAsSuccess(t *testing.T) {
	adapter, _ := newTestAdapter(&fakeRoomClient{removeErr: twirp.NotFoundError("participant left")})
	if err := adapter.RemoveParticipant(context.Background(), "room-ref-gone", "student-9"); err != nil {
		t.Fatalf("RemoveParticipant = %v, want success for someone who left", err)
	}
}
