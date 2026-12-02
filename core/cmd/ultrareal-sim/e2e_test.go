package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/world"
)

// tcpConn is a simtest.Conn over the IPC socket.
type tcpConn struct {
	c      net.Conn
	frames chan []byte
	err    chan error
}

func dialConn(t *testing.T, addr string) *tcpConn {
	t.Helper()
	c, err := net.DialTimeout("tcp", addr, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	tc := &tcpConn{c: c, frames: make(chan []byte, 1024), err: make(chan error, 1)}
	go func() { // reader: ends when the connection closes
		r := proto.NewReader(bufio.NewReaderSize(c, 1<<20))
		for {
			if _, err := r.Next(); err != nil {
				tc.err <- err
				close(tc.frames)
				return
			}
			tc.frames <- bytes.Clone(r.Raw())
		}
	}()
	t.Cleanup(func() { c.Close() })
	return tc
}

func (tc *tcpConn) Send(f []byte) {
	if _, err := tc.c.Write(f); err != nil {
		panic(err)
	}
}

func (tc *tcpConn) Next(ctx context.Context) ([]byte, error) {
	select {
	case f, ok := <-tc.frames:
		if !ok {
			return nil, <-tc.err
		}
		return f, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// settleRemote waits until the remote engine has no generation work and no
// queued frames, using GetStats as both barrier and probe.
func settleRemote(t *testing.T, c *simtest.Client) {
	t.Helper()
	deadline := time.Now().Add(120 * time.Second)
	for quiet := 0; quiet < 2; {
		if time.Now().After(deadline) {
			t.Fatal("remote engine never went idle")
		}
		c.Barrier()
		var st struct {
			Queue   int `json:"queue_depth"`
			Running int `json:"jobs_running"`
			Bulk    int `json:"outbox_bulk"`
		}
		js := c.Others[len(c.Others)-1].(*proto.Stats).JSON
		if err := json.Unmarshal([]byte(js), &st); err != nil {
			t.Fatal(err)
		}
		if st.Queue == 0 && st.Running == 0 && st.Bulk == 0 {
			quiet++
		} else {
			quiet = 0
			time.Sleep(20 * time.Millisecond)
		}
	}
}

// TestExecBinaryPersistenceEndToEnd runs the built ultrareal-sim with the
// production pipeline (full erosion, settlement, vegetation, environment,
// disk store): it creates a suburb world, streams it, damages a building
// until part of it collapses, moves a prop across a chunk border, edits
// the terrain, saves, kills the process with SIGKILL, restarts it on the
// same save directory and verifies that every modified chunk comes back
// byte-identical with the collapse, the moved prop and the edit.
func TestExecBinaryPersistenceEndToEnd(t *testing.T) {
	exe := buildBinary(t)
	dir := filepath.Join(t.TempDir(), "suburb")
	const cfg = `{"seed":"42","preset":"suburb"}`

	cmd, addr := startBinary(t, exe, "--parent-pid", fmt.Sprint(os.Getpid()))
	c := simtest.New(t, dialConn(t, addr))
	c.Send(&proto.Hello{ProtoVersion: proto.Version})
	simtest.Await[*proto.HelloAck](c)
	start := time.Now()
	wi := c.MustOpen(proto.OpenCreate, dir, cfg)
	t.Logf("create (full erosion + plan): %v", time.Since(start))
	var in struct {
		Spawn [3]float64 `json:"spawn"`
	}
	json.Unmarshal([]byte(wi.InfoJSON), &in)
	view := func(c *simtest.Client) {
		c.View(in.Spawn[0], in.Spawn[2], 192, 160, 1000)
		settleRemote(t, c)
	}
	view(c)

	// Break walls of a building until part of it collapses (a wrecked
	// foundation stays in place and carries on, so walls it is).
	var bc world.ChunkCoord
	var b proto.Building
	for k, d := range c.Data {
		if d.Detail == 1 && d.Buildings != nil && len(d.Buildings.Buildings) > 0 && (b.ID == 0 || k.X < bc.X || (k.X == bc.X && k.Z < bc.Z)) {
			bc, b = k, d.Buildings.Buildings[0]
		}
	}
	if b.ID == 0 {
		t.Fatal("no building near the spawn")
	}
	detached := map[uint32]bool{}
	for i, cp := range b.Components {
		if cp.Kind != 1 || len(detached) > 0 {
			continue
		}
		c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDamaged, Building: b.ID, Component: uint32(i), Value: 1}}})
		su := simtest.Await[*proto.StructuralUpdate](c)
		for _, ch := range su.Changes {
			if ch.NewState == 2 && ch.Component != uint32(i) {
				detached[ch.Component] = true
			}
		}
	}
	if len(detached) == 0 {
		t.Fatal("no collapse")
	}
	// Move a prop across a chunk border; edit the terrain.
	var pc world.ChunkCoord
	var p proto.Prop
	var to world.ChunkCoord
	for k, d := range c.Data {
		n := world.ChunkCoord{X: k.X, Z: k.Z + 1}
		if d.Props != nil && len(d.Props.Props) > 0 && c.Data[n] != nil && c.Data[n].Detail == 1 &&
			(p.ID == 0 || k.X < pc.X || (k.X == pc.X && k.Z < pc.Z)) {
			pc, p, to = k, d.Props.Props[0], n
		}
	}
	if p.ID == 0 {
		t.Fatal("no prop with a detail neighbour")
	}
	ox, oz := to.Origin()
	moved := [3]float64{ox + 10.5, p.Pos[1] + 0.25, oz + 7.25}
	c.Send(&proto.ReportEvents{Events: []proto.Event{
		{Kind: proto.EvObjectMoved, ID: p.ID, Pos: moved, Rot: [4]float32{0, 0.6, 0, 0.8}, Sleeping: 1},
		{Kind: proto.EvTerrainEdit, Pos: [3]float64{in.Spawn[0] + 20, 0, in.Spawn[2] - 20}, Radius: 4, Delta: -1},
	}})
	settleRemote(t, c)
	before := map[world.ChunkCoord][]byte{}
	for k, d := range c.Data {
		if d.Version > 0 {
			before[k] = c.Chunks[k]
		}
	}
	c.Send(&proto.Save{Kind: proto.SaveManual})
	if r := simtest.Await[*proto.SaveResult](c); !r.OK {
		t.Fatal(r.Error)
	} else {
		t.Logf("save: %d bytes, %.1f ms, %d modified chunks", r.BytesWritten, r.Ms, len(before))
	}
	cmd.Process.Kill() // SIGKILL: no exit commit
	cmd.Wait()

	cmd2, addr2 := startBinary(t, exe, "--parent-pid", fmt.Sprint(os.Getpid()))
	c2 := simtest.New(t, dialConn(t, addr2))
	c2.Send(&proto.Hello{ProtoVersion: proto.Version})
	simtest.Await[*proto.HelloAck](c2)
	c2.MustOpen(proto.OpenLoad, dir, "")
	view(c2)
	for k, f := range before {
		if !bytes.Equal(f, c2.Chunks[k]) {
			t.Errorf("chunk %v differs after kill + restart", k)
		}
	}
	nb := c2.Data[bc].Buildings.Buildings
	for _, bb := range nb {
		if bb.ID == b.ID {
			for k := range detached {
				if bb.Components[k].State != 2 {
					t.Errorf("collapsed component %d state %d after restart", k, bb.Components[k].State)
				}
			}
		}
	}
	found := false
	for _, q := range c2.Data[to].Props.Props {
		if q.ID == p.ID && q.Pos == moved {
			found = true
		}
	}
	if !found {
		t.Error("moved prop not in its new chunk after restart")
	}
	c2.Send(&proto.Shutdown{})
	simtest.Await[*proto.Bye](c2)
	if err := waitExit(t, cmd2, 30*time.Second); err != nil {
		t.Fatalf("exit: %v", err)
	}
}
