package main

import (
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// newQueueHandler builds the production queue handler with policy changes and
// grade/note corrections audited through the shared audit logger (FR-012, FR-013).
func newQueueHandler(repo *queue.Repository, rounds *queue.RoundService, optOuts *queue.OptOutService, auditLogger *logging.AuditLogger) *queue.Handler {
	audit := queue.NewLogAuditSink(auditLogger)
	return queue.NewHandler(repo, rounds,
		queue.NewTurnServiceWithAudit(repo, audit),
		queue.NewPolicyServiceWithAudit(repo, audit),
		optOuts,
	)
}
