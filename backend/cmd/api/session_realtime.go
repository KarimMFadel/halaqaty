package main

import (
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// wireSessionRealtime connects live-session snapshots and hand commands to the
// hub. Hand events use the queue's current-recipient check at delivery.
func wireSessionRealtime(hub *realtime.Hub, service *sessions.Service, projector *queue.RealtimeOutboxProjector) {
	hub.SetSessionSnapshotProvider(service.RealtimeSnapshot)
	hub.SetSessionCommandHandler(service.HandleRealtimeCommand, projector.AuthorizeSessionRecipients)
}
