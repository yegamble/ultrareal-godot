package simtest

import (
	"context"
	"testing"

	"ultrareal/core/sim"
)

// EngineConn connects a Client to an in-process engine.
type EngineConn struct{ E *sim.Engine }

// Send implements Conn.
func (c EngineConn) Send(f []byte) { c.E.Handle(f) }

// Next implements Conn (frames are kept by the client, not recycled).
func (c EngineConn) Next(ctx context.Context) ([]byte, error) { return c.E.Next(ctx) }

// NewEngine returns a client for an in-process engine; its Idle reports
// that generation has finished and every queued frame was taken.
func NewEngine(t testing.TB, e *sim.Engine) *Client {
	c := New(t, EngineConn{e})
	c.Idle = func() bool {
		st := e.Stats()
		return st.QueueDepth == 0 && st.Running == 0 && e.PendingLen() == 0
	}
	return c
}
