package main

import (
	"bufio"
	"os"
	"os/exec"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
)

// TestExecBrokenStderrPipe is a regression test: Godot's
// OS.execute_with_pipe gives the child a stderr pipe that the client may
// drop; the server must still answer Shutdown with Bye (and commit)
// instead of dying from SIGPIPE on its next log line.
func TestExecBrokenStderrPipe(t *testing.T) {
	exe := buildBinary(t)
	cmd := exec.Command(exe, "--listen", "127.0.0.1:0", "-v")
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	cmd.Stderr = w
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	w.Close()
	r.Close() // nobody can read stderr any more
	line, err := bufio.NewReader(stdout).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	c := simtest.New(t, dialConn(t, parseListen(t, line)))
	c.Send(&proto.Hello{ProtoVersion: proto.Version})
	simtest.Await[*proto.HelloAck](c)
	c.Send(&proto.Shutdown{})
	simtest.Await[*proto.Bye](c)
	if err := waitExit(t, cmd, 20*time.Second); err != nil {
		t.Fatalf("exit: %v", err)
	}
}
