package main

import (
	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

// newExcuseHandler builds the excuse handler. Excuse notices join the creation
// signals, so connected recipients see their unread count change at once.
func newExcuseHandler(excuses *attendance.ExcuseRepository, notices *notifications.Repository) *attendance.ExcuseHandler {
	excuses.SetNotificationTransactionWrapper(notices.WrapCreationTx)
	return attendance.NewExcuseHandler(attendance.NewExcuseService(excuses))
}
