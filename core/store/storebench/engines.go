package main

import (
	"database/sql"
	"encoding/binary"
	"errors"
	"fmt"
	"path/filepath"
	"time"

	"github.com/cockroachdb/pebble/v2"
	"github.com/cockroachdb/pebble/v2/bloom"
	"github.com/klauspost/compress/zstd"
	bolt "go.etcd.io/bbolt"
	_ "modernc.org/sqlite"

	"ultrareal/core/store"
	"ultrareal/core/world"
)

// engine is the minimal surface the evaluation needs. Puts are buffered and
// written by Commit as one durable, atomic batch (the game's save model).
type engine interface {
	open(dir string) error
	put(c world.ChunkCoord, kind uint8, v []byte) error
	get(c world.ChunkCoord, kind uint8) ([]byte, bool, error)
	commit() error
	close() error
	// snapshot preserves the committed state as a restorable point in
	// time (historical mode); dst is an empty directory it may use.
	snapshot(dst string) error
}

var engines = map[string]func() engine{
	"custom": func() engine { return &customEngine{} },
	"bbolt":  func() engine { return &kvEngine{kv: &boltKV{}} },
	"pebble": func() engine { return &kvEngine{kv: &pebbleKV{}} },
	// pebble with a 64 MiB block cache and 10-bit bloom filters on every level.
	"pebble-tuned": func() engine { return &kvEngine{kv: &pebbleKV{tuned: true}} },
	"sqlite":       func() engine { return &kvEngine{kv: &sqliteKV{}} },
}

// ---- custom: core/store as implemented ----

type customEngine struct{ s *store.Store }

func (e *customEngine) open(dir string) (err error) {
	e.s, err = store.Open(dir, store.Options{})
	return err
}
func (e *customEngine) put(c world.ChunkCoord, k uint8, v []byte) error {
	return e.s.Put(c, store.Kind(k), v)
}
func (e *customEngine) get(c world.ChunkCoord, k uint8) ([]byte, bool, error) {
	return e.s.Get(c, store.Kind(k))
}
func (e *customEngine) commit() error { _, err := e.s.Commit(); return err }
func (e *customEngine) close() error  { return e.s.Close() }
func (e *customEngine) snapshot(string) error {
	return e.s.Snapshot(fmt.Sprintf("snap-%d", time.Now().UnixNano()))
}

// ---- embedded key-value engines with the same app-level policy ----

// kv is a durable ordered key-value store with batched atomic writes.
type kv interface {
	open(dir string) error
	snapshot(dst string) error
	writeBatch(keys, vals [][]byte) error // atomic and durable (fsync)
	get(key []byte) ([]byte, bool, error)
	close() error
}

// kvEngine adds what the game needs on top of a KV engine: buffering of
// pending changes and the same zstd policy core/store uses (compress
// payloads >= 64 B, keep only if >= 1/16 smaller), stored as a codec byte
// + payload, so all engines store identical bytes.
type kvEngine struct {
	kv      kv
	pending map[string][]byte
	enc     *zstd.Encoder
	dec     *zstd.Decoder
}

func (e *kvEngine) open(dir string) error {
	e.pending = map[string][]byte{}
	var err error
	if e.enc, err = zstd.NewWriter(nil, zstd.WithEncoderCRC(false), zstd.WithEncoderConcurrency(1), zstd.WithLowerEncoderMem(true)); err != nil {
		return err
	}
	if e.dec, err = zstd.NewReader(nil, zstd.WithDecoderConcurrency(0)); err != nil {
		return err
	}
	return e.kv.open(dir)
}

// key: chunk X, Z (big-endian with the sign bit flipped, so keys sort by
// coordinate) and kind: all records of a chunk are adjacent.
func key(c world.ChunkCoord, kind uint8) []byte {
	var b [9]byte
	binary.BigEndian.PutUint32(b[0:], uint32(c.X)^0x80000000)
	binary.BigEndian.PutUint32(b[4:], uint32(c.Z)^0x80000000)
	b[8] = kind
	return b[:]
}

func (e *kvEngine) put(c world.ChunkCoord, k uint8, v []byte) error {
	var out []byte
	if len(v) >= 64 {
		z := e.enc.EncodeAll(v, []byte{1})
		if len(z)-1 <= len(v)-len(v)/16 {
			out = z
		}
	}
	if out == nil {
		out = append([]byte{0}, v...)
	}
	e.pending[string(key(c, k))] = out
	return nil
}

func (e *kvEngine) get(c world.ChunkCoord, k uint8) ([]byte, bool, error) {
	v, ok := e.pending[string(key(c, k))]
	if !ok {
		var err error
		if v, ok, err = e.kv.get(key(c, k)); err != nil || !ok {
			return nil, false, err
		}
	}
	if len(v) == 0 {
		return nil, false, errors.New("empty value")
	}
	if v[0] == 0 {
		return v[1:], true, nil
	}
	d, err := e.dec.DecodeAll(v[1:], nil)
	return d, true, err
}

func (e *kvEngine) commit() error {
	keys := make([][]byte, 0, len(e.pending))
	vals := make([][]byte, 0, len(e.pending))
	for k, v := range e.pending {
		keys, vals = append(keys, []byte(k)), append(vals, v)
	}
	if err := e.kv.writeBatch(keys, vals); err != nil {
		return err
	}
	clear(e.pending)
	return nil
}

func (e *kvEngine) snapshot(dst string) error { return e.kv.snapshot(dst) }

func (e *kvEngine) close() error {
	e.enc.Close()
	e.dec.Close()
	return e.kv.close()
}

// bbolt: one bucket, default options (fsync = F_FULLFSYNC on darwin).
type boltKV struct{ db *bolt.DB }

var bucket = []byte("d")

func (b *boltKV) open(dir string) (err error) {
	b.db, err = bolt.Open(filepath.Join(dir, "world.bolt"), 0o644, nil)
	if err != nil {
		return err
	}
	return b.db.Update(func(tx *bolt.Tx) error { _, err := tx.CreateBucketIfNotExists(bucket); return err })
}

func (b *boltKV) writeBatch(keys, vals [][]byte) error {
	return b.db.Update(func(tx *bolt.Tx) error {
		bk := tx.Bucket(bucket)
		for i := range keys {
			if err := bk.Put(keys[i], vals[i]); err != nil {
				return err
			}
		}
		return nil
	})
}

func (b *boltKV) get(k []byte) (v []byte, ok bool, err error) {
	err = b.db.View(func(tx *bolt.Tx) error {
		if x := tx.Bucket(bucket).Get(k); x != nil {
			v, ok = append([]byte(nil), x...), true
		}
		return nil
	})
	return
}

func (b *boltKV) close() error { return b.db.Close() }

// snapshot: bbolt's only consistent copy is a full copy of the file.
func (b *boltKV) snapshot(dst string) error {
	return b.db.View(func(tx *bolt.Tx) error { return tx.CopyFile(filepath.Join(dst, "world.bolt"), 0o644) })
}

// pebble: default options, synced batch commits.
type pebbleKV struct {
	db    *pebble.DB
	tuned bool
	cache interface{ Unref() }
}

type quiet struct{}

func (quiet) Infof(string, ...any)  {}
func (quiet) Errorf(string, ...any) {}
func (quiet) Fatalf(f string, a ...any) {
	panic(fmt.Sprintf(f, a...))
}

func (p *pebbleKV) open(dir string) (err error) {
	opts := &pebble.Options{Logger: quiet{}}
	if p.tuned {
		c := pebble.NewCache(64 << 20)
		p.cache, opts.Cache = c, c
		for i := range opts.Levels {
			opts.Levels[i].FilterPolicy = bloom.FilterPolicy(10)
		}
	}
	p.db, err = pebble.Open(dir, opts)
	return err
}

func (p *pebbleKV) writeBatch(keys, vals [][]byte) error {
	b := p.db.NewBatch()
	for i := range keys {
		if err := b.Set(keys[i], vals[i], nil); err != nil {
			return err
		}
	}
	return b.Commit(pebble.Sync)
}

func (p *pebbleKV) get(k []byte) ([]byte, bool, error) {
	v, closer, err := p.db.Get(k)
	if errors.Is(err, pebble.ErrNotFound) {
		return nil, false, nil
	}
	if err != nil {
		return nil, false, err
	}
	out := append([]byte(nil), v...)
	return out, true, closer.Close()
}

// snapshot: a pebble checkpoint (hard-linked sstables, copied WAL/manifest).
func (p *pebbleKV) snapshot(dst string) error { return p.db.Checkpoint(filepath.Join(dst, "cp")) }

func (p *pebbleKV) close() error {
	err := p.db.Close()
	if p.cache != nil {
		p.cache.Unref()
	}
	return err
}

// sqlite (modernc, pure Go): WAL, synchronous=FULL, fullfsync=ON so its
// durability matches the F_FULLFSYNC the other engines issue on darwin.
type sqliteKV struct {
	db      *sql.DB
	getStmt *sql.Stmt
}

func (s *sqliteKV) open(dir string) (err error) {
	dsn := "file:" + filepath.Join(dir, "world.db") +
		"?_pragma=journal_mode(WAL)&_pragma=synchronous(FULL)&_pragma=fullfsync(1)&_pragma=checkpoint_fullfsync(1)"
	if s.db, err = sql.Open("sqlite", dsn); err != nil {
		return err
	}
	s.db.SetMaxOpenConns(1)
	if _, err = s.db.Exec(`CREATE TABLE IF NOT EXISTS d (k BLOB PRIMARY KEY, v BLOB NOT NULL)`); err != nil {
		return err
	}
	s.getStmt, err = s.db.Prepare(`SELECT v FROM d WHERE k = ?`)
	return err
}

func (s *sqliteKV) writeBatch(keys, vals [][]byte) error {
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	st, err := tx.Prepare(`INSERT OR REPLACE INTO d (k, v) VALUES (?, ?)`)
	if err != nil {
		tx.Rollback()
		return err
	}
	for i := range keys {
		if _, err := st.Exec(keys[i], vals[i]); err != nil {
			tx.Rollback()
			return err
		}
	}
	st.Close()
	return tx.Commit()
}

func (s *sqliteKV) get(k []byte) ([]byte, bool, error) {
	var v []byte
	err := s.getStmt.QueryRow(k).Scan(&v)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, false, nil
	}
	return v, err == nil, err
}

// snapshot: VACUUM INTO writes a full, compacted copy.
func (s *sqliteKV) snapshot(dst string) error {
	_, err := s.db.Exec(`VACUUM INTO ?`, filepath.Join(dst, "world.db"))
	return err
}

func (s *sqliteKV) close() error {
	s.getStmt.Close()
	return s.db.Close()
}
