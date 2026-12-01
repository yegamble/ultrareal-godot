// Command baseline is the reference for binary-size probes: a program that
// already uses os, encoding/binary and zstd (which the game core needs for
// the wire protocol and saves anyway).
package main

import (
	"encoding/binary"
	"fmt"
	"os"

	"github.com/klauspost/compress/zstd"
)

func main() {
	e, _ := zstd.NewWriter(nil)
	d, _ := zstd.NewReader(nil)
	b := e.EncodeAll(binary.LittleEndian.AppendUint64(nil, 42), nil)
	out, err := d.DecodeAll(b, nil)
	f, _ := os.CreateTemp("", "probe")
	f.Write(out)
	f.Close()
	os.Remove(f.Name())
	fmt.Println(len(out), err)
}
