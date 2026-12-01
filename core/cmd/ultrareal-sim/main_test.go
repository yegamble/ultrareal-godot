package main

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"math"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// client speaks the protocol over a real TCP connection.
type client struct {
	t      *testing.T
	conn   net.Conn
	r      *proto.Reader
	w      *bufio.Writer
	req    uint32
	chunks map[world.ChunkCoord]*proto.ChunkData
	seen   map[world.ChunkCoord]bool
	bytes  int64
}

func dial(t *testing.T, addr string) *client {
	t.Helper()
	conn, err := net.DialTimeout("tcp", addr, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.Close() })
	return &client{t: t, conn: conn, r: proto.NewReader(bufio.NewReader(conn)), w: bufio.NewWriter(conn),
		chunks: map[world.ChunkCoord]*proto.ChunkData{}, seen: map[world.ChunkCoord]bool{}}
}

func (c *client) send(m proto.Message) {
	c.t.Helper()
	c.req++
	if _, err := c.w.Write(proto.AppendMessage(nil, c.req, m)); err != nil {
		c.t.Fatal(err)
	}
	if err := c.w.Flush(); err != nil {
		c.t.Fatal(err)
	}
}

// recv reads one frame and applies chunk frames to the client's state.
func (c *client) recv() proto.Message {
	c.t.Helper()
	c.conn.SetReadDeadline(time.Now().Add(120 * time.Second))
	f, err := c.r.Next()
	if err != nil {
		c.t.Fatalf("read: %v", err)
	}
	c.bytes += int64(len(c.r.Raw()))
	m, err := proto.Decode(f)
	if err != nil {
		c.t.Fatalf("decode %s: %v", f.Type, err)
	}
	switch m := m.(type) {
	case *proto.ChunkData:
		if err := m.Validate(); err != nil {
			c.t.Fatalf("invalid chunk: %v", err)
		}
		if m.Terrain == nil {
			c.t.Fatal("chunk without terrain")
		}
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		c.chunks[k] = m
		c.seen[k] = true
	case *proto.ChunkDrop:
		delete(c.chunks, world.ChunkCoord{X: m.CX, Z: m.CZ})
	}
	return m
}

func await[T proto.Message](c *client) T {
	c.t.Helper()
	for {
		if v, ok := c.recv().(T); ok {
			return v
		}
	}
}

func chunkDist(c world.ChunkCoord, x, z float64) float64 {
	x0, z0 := c.Origin()
	return math.Hypot(math.Max(0, math.Max(x0-x, x-x0-64)), math.Max(0, math.Max(z0-z, z-z0-64)))
}

// waitArea receives until every in-bounds chunk within r of (x,z) is held.
func (c *client) waitArea(x, z, r, size float64) {
	c.t.Helper()
	var want []world.ChunkCoord
	c0, c1 := world.ChunkOf(x-r, z-r), world.ChunkOf(x+r, z+r)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			k := world.ChunkCoord{X: cx, Z: cz}
			if k.InBounds(size) && chunkDist(k, x, z) <= r {
				want = append(want, k)
			}
		}
	}
	for {
		missing := 0
		for _, k := range want {
			if c.chunks[k] == nil {
				missing++
			}
		}
		if missing == 0 {
			return
		}
		c.recv()
	}
}

// startInProcess runs the real server (run) in this process.
func startInProcess(t *testing.T, args ...string) (addr string, done <-chan error) {
	t.Helper()
	pr, pw := io.Pipe()
	errc := make(chan error, 1)
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	opts := sim.Options{TerrainOptions: terrain.Options{ErosionIterations: 1, RegionCellM: 64}, Workers: 4}
	go func() {
		errc <- run(ctx, append([]string{"--listen", "127.0.0.1:0"}, args...), pw, io.Discard, opts)
		pw.Close()
	}()
	line, err := bufio.NewReader(pr).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	go io.Copy(io.Discard, pr)
	return parseListen(t, line), errc
}

func parseListen(t *testing.T, line string) string {
	t.Helper()
	const pfx = "ULTRAREAL_SIM_LISTEN "
	if !strings.HasPrefix(line, pfx) || !strings.HasSuffix(line, "\n") {
		t.Fatalf("bad listen line %q", line)
	}
	addr := strings.TrimSpace(strings.TrimPrefix(line, pfx))
	if !strings.HasPrefix(addr, "127.0.0.1:") {
		t.Fatalf("not loopback: %q", addr)
	}
	return addr
}

// TestEndToEndFlyOver starts the real TCP server in-process, opens a 1 km²
// suburb world, flies the viewer across it and checks that every chunk of
// the world arrives, that chunks stay consistent with their neighbours, and
// that Shutdown ends the server cleanly.
func TestEndToEndFlyOver(t *testing.T) {
	addr, done := startInProcess(t)
	c := dial(t, addr)
	c.send(&proto.Hello{ProtoVersion: proto.Version})
	if ack := await[*proto.HelloAck](c); ack.ProtoVersion != proto.Version {
		t.Fatalf("ack %+v", ack)
	}
	c.send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"seed":"1234","preset":"suburb"}`})
	wi := await[*proto.WorldInfo](c)
	if !wi.OK {
		t.Fatal(wi.Error)
	}
	const size, radius = 1000.0, 192.0
	start := time.Now()
	for s := -500.0; s <= 500; s += 50 {
		// Boustrophedon sweep: x across the world, z advancing.
		for _, x := range []float64{-450, -150, 150, 450} {
			if int(s/50)%2 != 0 {
				x = -x
			}
			c.send(&proto.SetViewer{Pos: [3]float64{x, 50, s}, LoadRadiusM: radius, DetailRadius: 64})
			c.send(&proto.Tick{DT: 1.0 / 60})
			c.waitArea(x, s, radius, size)
		}
	}
	elapsed := time.Since(start)
	// Every chunk of the 1 km world (16 x 16) was delivered at least once.
	all := 0
	for cz := int32(-8); cz < 8; cz++ {
		for cx := int32(-8); cx < 8; cx++ {
			all++
			if !c.seen[world.ChunkCoord{X: cx, Z: cz}] {
				t.Fatalf("chunk (%d,%d) never delivered", cx, cz)
			}
		}
	}
	for k := range c.seen {
		if !k.InBounds(size) {
			t.Fatalf("out-of-world chunk %v delivered", k)
		}
	}
	// Held neighbours at equal LOD share edges bit-exactly.
	pairs := 0
	for k, a := range c.chunks {
		b := c.chunks[world.ChunkCoord{X: k.X + 1, Z: k.Z}]
		if b == nil || b.LOD != a.LOD {
			continue
		}
		n := int(a.Terrain.N)
		for j := 0; j < n; j++ {
			if a.Terrain.Heights[j*n+n-1] != b.Terrain.Heights[j*n] {
				t.Fatalf("edge mismatch between %v and its east neighbour", k)
			}
		}
		pairs++
	}
	if pairs == 0 {
		t.Fatal("no neighbour pairs checked")
	}
	c.send(&proto.GetStats{})
	st := await[*proto.Stats](c)
	t.Logf("flew 1 km² in %v: %d chunks seen, %.1f MB received; stats %s", elapsed, len(c.seen), float64(c.bytes)/1e6, st.JSON)

	c.send(&proto.Shutdown{})
	await[*proto.Bye](c)
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(20 * time.Second):
		t.Fatal("server did not exit after Shutdown")
	}
}

func TestDisconnectEndsServer(t *testing.T) {
	addr, done := startInProcess(t)
	c := dial(t, addr)
	c.send(&proto.Hello{ProtoVersion: proto.Version})
	await[*proto.HelloAck](c)
	c.send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"preset":"small"}`})
	await[*proto.WorldInfo](c)
	c.send(&proto.SetViewer{LoadRadiusM: 300})
	c.conn.Close()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(20 * time.Second):
		t.Fatal("server did not exit after disconnect")
	}
}

// Regression: with --parent-pid set, run used to wait for the watchdog
// goroutine before cancelling it, hanging after Bye until the parent died.
func TestShutdownWithParentWatchdog(t *testing.T) {
	addr, done := startInProcess(t, "--parent-pid", fmt.Sprint(os.Getpid()))
	c := dial(t, addr)
	c.send(&proto.Shutdown{})
	await[*proto.Bye](c)
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("run did not return after Shutdown with a parent watchdog")
	}
}

func TestPprofFlag(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	pp := ln.Addr().String()
	ln.Close()
	addr, done := startInProcess(t, "--pprof", pp)
	resp, err := httpGet("http://" + pp + "/debug/pprof/")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(resp, "goroutine") {
		t.Fatalf("pprof index: %.200s", resp)
	}
	c := dial(t, addr)
	c.send(&proto.Shutdown{})
	await[*proto.Bye](c)
	if err := <-done; err != nil {
		t.Fatal(err)
	}
}

func httpGet(url string) (string, error) {
	cl := &http.Client{Timeout: 10 * time.Second}
	resp, err := cl.Get(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	b, err := io.ReadAll(resp.Body)
	return string(b), err
}

// buildBinary compiles the real binary once per test run.
func buildBinary(t *testing.T) string {
	t.Helper()
	if testing.Short() {
		t.Skip("builds the binary")
	}
	exe := filepath.Join(t.TempDir(), "ultrareal-sim")
	if runtime.GOOS == "windows" {
		exe += ".exe"
	}
	cmd := exec.Command("go", "build", "-o", exe, ".")
	cmd.Env = append(os.Environ(), "CGO_ENABLED=0")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("build: %v\n%s", err, out)
	}
	return exe
}

func startBinary(t *testing.T, exe string, args ...string) (*exec.Cmd, string) {
	t.Helper()
	cmd := exec.Command(exe, append([]string{"--listen", "127.0.0.1:0"}, args...)...)
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	cmd.Stderr = os.Stderr
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	line, err := bufio.NewReader(stdout).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	return cmd, parseListen(t, line)
}

func waitExit(t *testing.T, cmd *exec.Cmd, within time.Duration) error {
	t.Helper()
	ch := make(chan error, 1)
	go func() { ch <- cmd.Wait() }()
	select {
	case err := <-ch:
		return err
	case <-time.After(within):
		t.Fatalf("process did not exit within %v", within)
		return nil
	}
}

// TestExecBinary runs the built binary exactly as Godot will: parse the
// listen line, connect, open a world with the real (full) terrain pipeline,
// stream chunks, shut down.
func TestExecBinary(t *testing.T) {
	exe := buildBinary(t)
	cmd, addr := startBinary(t, exe, "--parent-pid", fmt.Sprint(os.Getpid()))
	c := dial(t, addr)
	c.send(&proto.Hello{ProtoVersion: proto.Version})
	await[*proto.HelloAck](c)
	c.send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"seed":"9","preset":"small"}`})
	if wi := await[*proto.WorldInfo](c); !wi.OK {
		t.Fatal(wi.Error)
	}
	c.send(&proto.SetViewer{Pos: [3]float64{0, 0, 0}, LoadRadiusM: 200, DetailRadius: 32})
	c.waitArea(0, 0, 200, 128) // the 128 m "small" world: 2 x 2 chunks
	if len(c.chunks) != 4 {
		t.Fatalf("small world should have 4 chunks, got %d", len(c.chunks))
	}
	c.send(&proto.Shutdown{})
	await[*proto.Bye](c)
	if err := waitExit(t, cmd, 20*time.Second); err != nil {
		t.Fatalf("exit: %v", err)
	}
}

// TestExecParentDeath: the process exits on its own when --parent-pid dies,
// even with no client connected.
func TestExecParentDeath(t *testing.T) {
	exe := buildBinary(t)
	parent := exec.Command(exe, "--listen", "127.0.0.1:0") // any short-lived process we own
	parentOut, _ := parent.StdoutPipe()
	if err := parent.Start(); err != nil {
		t.Fatal(err)
	}
	bufio.NewReader(parentOut).ReadString('\n')
	cmd, _ := startBinary(t, exe, "--parent-pid", fmt.Sprint(parent.Process.Pid))
	parent.Process.Kill()
	parent.Wait()
	if err := waitExit(t, cmd, 10*time.Second); err != nil {
		t.Fatalf("exit: %v", err)
	}
}
