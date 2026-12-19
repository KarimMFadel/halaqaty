package main

import (
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// newQueueHandler builds the production queue handler with policy changes,
// grade/note corrections and opt-outs audited through the shared audit logger.
func newQueueHandler(repo *queue.Repository, rounds *queue.RoundService, auditLogger *logging.AuditLogger) *queue.Handler {
	audit := queue.NewLogAuditSink(auditLogger)
	return queue.NewHandler(repo, rounds,
		queue.NewTurnServiceWithAudit(repo, audit),
		queue.NewPolicyServiceWithAudit(repo, audit),
		queue.NewOptOutServiceWithAudit(repo, audit),
	)
}
