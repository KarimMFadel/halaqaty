package realtime

import "time"

// SetTicketClock lets external tests move a ticket service past TicketTTL.
func SetTicketClock(s *TicketService, now func() time.Time) { s.now = now }
