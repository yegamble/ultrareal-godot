// Command sqlite is the binary-size probe for modernc.org/sqlite.
package main

import (
	"database/sql"
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"

	"github.com/klauspost/compress/zstd"
	_ "modernc.org/sqlite"
)

func main() {
	e, _ := zstd.NewWriter(nil)
	_ = e.EncodeAll(binary.LittleEndian.AppendUint64(nil, 42), nil)
	dir, _ := os.MkdirTemp("", "probe")
	defer os.RemoveAll(dir)
	db, err := sql.Open("sqlite", filepath.Join(dir, "w.db"))
	if err != nil {
		panic(err)
	}
	_, _ = db.Exec(`CREATE TABLE d (k BLOB PRIMARY KEY, v BLOB)`)
	_, _ = db.Exec(`INSERT INTO d VALUES (?, ?)`, []byte("k"), []byte("x"))
	var v []byte
	err = db.QueryRow(`SELECT v FROM d WHERE k = ?`, []byte("k")).Scan(&v)
	fmt.Println(len(v), err, db.Close())
}
