package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

type noCircles struct{}

func (noCircles) ListCircleIDs(context.Context, string) ([]string, error) { return nil, nil }

func TestNewRealtimeHub_RefusesASignedOutDevice(t *testing.T) {
	tickets := realtime.NewTicketService(noCircles{})
	hub := newRealtimeHub(tickets, nil, func(context.Context, string, string) (bool, error) { return false, nil })
	ticket, err := tickets.IssueForSession(context.Background(), "user-1", "device-1")
	if err != nil {
		t.Fatal(err)
	}
	rec := httptest.NewRecorder()
	hub.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/ws?token="+ticket.Token, nil))
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("handshake = %d, want 401", rec.Code)
	}
}
