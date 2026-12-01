// Command bbolt is the binary-size probe for go.etcd.io/bbolt.
package main

import (
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"

	"github.com/klauspost/compress/zstd"
	bolt "go.etcd.io/bbolt"
)

func main() {
	e, _ := zstd.NewWriter(nil)
	_ = e.EncodeAll(binary.LittleEndian.AppendUint64(nil, 42), nil)
	dir, _ := os.MkdirTemp("", "probe")
	defer os.RemoveAll(dir)
	db, err := bolt.Open(filepath.Join(dir, "w.db"), 0o644, nil)
	if err != nil {
		panic(err)
	}
	var v []byte
	_ = db.Update(func(tx *bolt.Tx) error {
		b, _ := tx.CreateBucketIfNotExists([]byte("d"))
		return b.Put([]byte("k"), []byte("x"))
	})
	_ = db.View(func(tx *bolt.Tx) error { v = tx.Bucket([]byte("d")).Get([]byte("k")); return nil })
	fmt.Println(len(v), db.Close())
}
