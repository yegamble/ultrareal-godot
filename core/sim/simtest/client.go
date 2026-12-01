// Package simtest is a minimal protocol client for tests: it drives an
// engine in-process (or over any frame transport), keeps the latest frame
// of every chunk and collects every other message.
package simtest

import (
	"bytes"
	"context"
	"math"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// Conn moves whole frames (with the u32 length prefix).
type Conn interface {
	Send(frame []byte)
	Next(ctx context.Context) ([]byte, error)
}

// Stats is the subset of GetStats the client needs to know generation has
// settled.
type Stats struct {
	WorldOpen  bool `json:"world_open"`
	QueueDepth int  `json:"queue_depth"`
	Running    int  `json:"jobs_running"`
}

// Client is a test client. It is not safe for concurrent use.
type Client struct {
	T       testing.TB
	C       Conn
	Timeout time.Duration // per pump (default 120 s)
	req     uint32

	Chunks map[world.ChunkCoord][]byte // latest ChunkData frame per loaded chunk
	Data   map[world.ChunkCoord]*proto.ChunkData
	Drops  int
	Others []proto.Message // every other message, in arrival order

	// ChunkFrames / ChunkBytes count every ChunkData frame received (whole
	// frames incl. the length prefix); PartialFrames those flagged
	// proto.FlagPartial.
	ChunkFrames, PartialFrames int
	ChunkBytes                 int64
	// PartialSections counts, per section tag, the partial frames that
	// carried that section.
	PartialSections map[uint16]int

	// Idle reports whether the core has no generation work left; Settle
	// polls it. Optional.
	Idle func() bool
}

// New returns a client on conn.
func New(t testing.TB, conn Conn) *Client {
	return &Client{T: t, C: conn, Chunks: map[world.ChunkCoord][]byte{}, Data: map[world.ChunkCoord]*proto.ChunkData{}}
}

// Send sends m with a fresh request id and returns the id.
func (c *Client) Send(m proto.Message) uint32 {
	c.req++
	c.C.Send(proto.AppendMessage(nil, c.req, m))
	return c.req
}

// Pump processes incoming frames until cond is true (checked before each
// frame) or the timeout expires (fatal).
func (c *Client) Pump(what string, cond func() bool) {
	c.T.Helper()
	to := c.Timeout
	if to == 0 {
		to = 120 * time.Second
	}
	deadline := time.Now().Add(to)
	for !cond() {
		// Short waits, so a condition that becomes true without a frame
		// (generation going idle) is noticed.
		ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
		f, err := c.C.Next(ctx)
		cancel()
		if err != nil {
			if ctx.Err() != nil && time.Now().Before(deadline) {
				continue
			}
			c.T.Fatalf("waiting for %s: %v", what, err)
		}
		c.Apply(f)
	}
}

// Apply records one frame.
func (c *Client) Apply(f []byte) {
	c.T.Helper()
	fr, _, err := proto.ParseFrame(f)
	if err != nil {
		c.T.Fatal(err)
	}
	m, err := proto.Decode(fr)
	if err != nil {
		c.T.Fatal(err)
	}
	switch m := m.(type) {
	case *proto.ChunkData:
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		c.ChunkFrames++
		c.ChunkBytes += int64(len(f))
		if fr.Flags&proto.FlagPartial != 0 {
			// An update carries only the changed sections: merge them
			// into the chunk as the protocol says (present sections
			// replace, absent ones are kept) and keep the merged chunk as
			// a complete frame, so tests compare whole chunks.
			c.PartialFrames++
			if c.PartialSections == nil {
				c.PartialSections = map[uint16]int{}
			}
			for _, tag := range m.SectionTags() {
				c.PartialSections[tag]++
			}
			old := c.Data[k]
			if old == nil {
				c.T.Fatalf("partial ChunkData for chunk %v that was never sent", k)
			}
			if old.LOD != m.LOD || old.Detail != m.Detail {
				c.T.Fatalf("partial ChunkData for %v changes lod/detail %d/%d -> %d/%d", k, old.LOD, old.Detail, m.LOD, m.Detail)
			}
			m = proto.MergeChunk(old, m)
			f = proto.AppendMessage(nil, fr.Req, m)
		}
		c.Chunks[k] = bytes.Clone(f)
		c.Data[k] = m
	case *proto.ChunkDrop:
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		delete(c.Chunks, k)
		delete(c.Data, k)
		c.Drops++
	default:
		c.Others = append(c.Others, m)
	}
}

// Await returns the first message of type T that arrives after the call.
func Await[T proto.Message](c *Client) T {
	c.T.Helper()
	start := len(c.Others)
	var got T
	c.Pump("reply", func() bool {
		for _, m := range c.Others[start:] {
			if v, ok := m.(T); ok {
				got = v
				return true
			}
		}
		return false
	})
	return got
}

// Open opens a world and returns WorldInfo (fatal if not OK and wantOK).
func (c *Client) Open(mode uint8, dir, cfg string) *proto.WorldInfo {
	c.T.Helper()
	c.Send(&proto.OpenWorld{Mode: mode, SaveDir: dir, ConfigJSON: cfg})
	return Await[*proto.WorldInfo](c)
}

// MustOpen is Open that fails the test on error.
func (c *Client) MustOpen(mode uint8, dir, cfg string) *proto.WorldInfo {
	c.T.Helper()
	wi := c.Open(mode, dir, cfg)
	if !wi.OK {
		c.T.Fatalf("open %q: %s", dir, wi.Error)
	}
	return wi
}

// Wanted returns the in-bounds chunks within r of (x, z).
func Wanted(x, z, r, size float64) []world.ChunkCoord {
	var out []world.ChunkCoord
	c0, c1 := world.ChunkOf(x-r, z-r), world.ChunkOf(x+r, z+r)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			cc := world.ChunkCoord{X: cx, Z: cz}
			if cc.InBounds(size) && DistToChunk(cc, x, z) <= r {
				out = append(out, cc)
			}
		}
	}
	return out
}

// DistToChunk is the horizontal distance from (x, z) to chunk c.
func DistToChunk(c world.ChunkCoord, x, z float64) float64 {
	x0, z0 := c.Origin()
	dx := math.Max(0, math.Max(x0-x, x-(x0+world.ChunkSizeM)))
	dz := math.Max(0, math.Max(z0-z, z-(z0+world.ChunkSizeM)))
	return math.Hypot(dx, dz)
}

// View moves the viewer and waits until every chunk within r has arrived
// and generation is idle (when Idle is set).
func (c *Client) View(x, z, r, detail, size float64) {
	c.T.Helper()
	c.Send(&proto.SetViewer{Pos: [3]float64{x, 0, z}, LoadRadiusM: float32(r), DetailRadius: float32(detail)})
	want := Wanted(x, z, r, size)
	c.Pump("chunks", func() bool {
		for _, cc := range want {
			if _, ok := c.Chunks[cc]; !ok {
				return false
			}
		}
		return c.Idle == nil || c.Idle()
	})
}

// Settle waits until the core has processed everything sent so far (a
// GetStats round trip is the barrier: requests are handled in order) and
// generation is idle (Idle must be set), draining every frame on the way.
func (c *Client) Settle() {
	c.T.Helper()
	c.Barrier()
	c.Pump("idle", func() bool { return c.Idle() })
}

// Barrier waits until the core has processed every request sent so far.
func (c *Client) Barrier() {
	c.T.Helper()
	req := c.Send(&proto.GetStats{})
	start := len(c.Others)
	c.Pump("barrier", func() bool {
		for _, m := range c.Others[start:] {
			if _, ok := m.(*proto.Stats); ok {
				return true
			}
		}
		return false
	})
	_ = req
}

// WaitVersion waits until chunk cc arrives with at least version v.
func (c *Client) WaitVersion(cc world.ChunkCoord, v uint32) *proto.ChunkData {
	c.T.Helper()
	c.Pump("chunk version", func() bool { d := c.Data[cc]; return d != nil && d.Version >= v })
	return c.Data[cc]
}
