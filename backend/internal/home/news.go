package home

import (
	"context"
	"errors"
	"fmt"
	"slices"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

// leftOutOfNews lists what Home says elsewhere: the session block tells about
// sessions and turns, "Waiting for you" about requests, and the conversations
// stand for single messages.
func leftOutOfNews(hasCircles bool) []notifications.EventType {
	types := []notifications.EventType{
		notifications.EventSessionReminder, notifications.EventSessionStarted, notifications.EventSessionEnded,
		notifications.EventQueueNextSoon, notifications.EventQueueYourTurn,
		notifications.EventGroupMessage, notifications.EventPrivateMessage,
	}
	if hasCircles {
		types = append(types, notifications.EventCircleJoinRequested, notifications.EventExcuseRequested)
	}
	return types
}

// news merges notices and conversations, newest first. A circle is named only
// while the person is in it and it is active.
func (s *Service) news(ctx context.Context, userID string, f facts) ([]News, error) {
	lines := []News{}
	for _, conversation := range f.conversations {
		line := News{
			Type: conversation.Type, Count: conversation.Count, CreatedAt: conversation.LatestAt.UTC(),
			SourceRef: notifications.SourceRef{Type: notifications.SourceMessage, ID: conversation.LatestMessageID},
		}
		if conversation.CircleID != nil {
			f.nameCircle(&line, *conversation.CircleID)
		}
		if conversation.SenderID != nil && conversation.SenderName != nil {
			line.Person = &Person{UserID: *conversation.SenderID, DisplayName: *conversation.SenderName}
		}
		lines = append(lines, line)
	}
	for _, notice := range f.notices {
		id := notice.ID.String()
		lines = append(lines, News{Type: notice.Type, SourceRef: notice.SourceRef, NotificationID: &id, Count: 1, CreatedAt: notice.CreatedAt.UTC()})
	}
	slices.SortStableFunc(lines, func(a, b News) int { return b.CreatedAt.Compare(a.CreatedAt) })
	lines = lines[:min(len(lines), newsLimit)]
	for i := range lines {
		if err := s.describe(ctx, userID, &lines[i], f); err != nil {
			return nil, err
		}
	}
	return lines, nil
}

// describe adds what the notice is about. A record that is gone, or that the
// person may no longer read, leaves the line with its general text.
func (s *Service) describe(ctx context.Context, userID string, line *News, f facts) error {
	switch line.SourceRef.Type {
	case notifications.SourceCircle:
		f.nameCircle(line, line.SourceRef.ID.String())
	case notifications.SourceRecitation:
		recitation, err := s.from.Records.Recitation(ctx, progress.Self(userID, nil), line.SourceRef.ID.String())
		if errors.Is(err, progress.ErrNotFound) {
			return nil
		}
		if err != nil {
			return fmt.Errorf("home grade: %w", err)
		}
		line.Range = &progress.AssignedRange{SurahID: recitation.SurahID, FromAyah: recitation.FromAyah, ToSurahID: recitation.ToSurahID, ToAyah: recitation.ToAyah}
		f.nameCircle(line, recitation.CircleID)
	case notifications.SourceExcuseRequest:
		request, err := s.from.Excuses.Get(ctx, userID, line.SourceRef.ID.String())
		if errors.Is(err, attendance.ErrExcuseNotFound) {
			return nil
		}
		if err != nil {
			return fmt.Errorf("home excuse: %w", err)
		}
		line.ExcuseStatus, line.SessionStartsAt = &request.Status, request.StartsAt
		f.nameCircle(line, request.CircleID)
	}
	return nil
}

func (f facts) nameCircle(line *News, circleID string) {
	name, ok := f.learning[circleID]
	if !ok {
		name, ok = f.staffed[circleID]
	}
	if ok {
		line.CircleID, line.CircleName = &circleID, &name
	}
}
