// Command pebble is the binary-size probe for github.com/cockroachdb/pebble/v2.
package main

import (
	"encoding/binary"
	"fmt"
	"os"

	"github.com/cockroachdb/pebble/v2"
	"github.com/klauspost/compress/zstd"
)

func main() {
	e, _ := zstd.NewWriter(nil)
	_ = e.EncodeAll(binary.LittleEndian.AppendUint64(nil, 42), nil)
	dir, _ := os.MkdirTemp("", "probe")
	defer os.RemoveAll(dir)
	db, err := pebble.Open(dir, &pebble.Options{})
	if err != nil {
		panic(err)
	}
	_ = db.Set([]byte("k"), []byte("x"), pebble.Sync)
	v, c, err := db.Get([]byte("k"))
	if err == nil {
		c.Close()
	}
	fmt.Println(len(v), db.Checkpoint(dir+"/cp"), db.Close())
}
