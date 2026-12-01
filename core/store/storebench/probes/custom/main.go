// Command custom is the binary-size probe for core/store.
package main

import (
	"encoding/binary"
	"fmt"
	"os"

	"github.com/klauspost/compress/zstd"

	"ultrareal/core/store"
	"ultrareal/core/world"
)

func main() {
	e, _ := zstd.NewWriter(nil)
	_ = e.EncodeAll(binary.LittleEndian.AppendUint64(nil, 42), nil)
	dir, _ := os.MkdirTemp("", "probe")
	defer os.RemoveAll(dir)
	s, err := store.Open(dir, store.Options{})
	if err != nil {
		panic(err)
	}
	_ = s.Put(world.ChunkCoord{X: 1}, store.KindProps, []byte("x"))
	_, _ = s.Commit()
	v, ok, err := s.Get(world.ChunkCoord{X: 1}, store.KindProps)
	_ = s.Snapshot("a")
	_, _ = s.Compact()
	fmt.Println(len(v), ok, err, s.Close())
}
