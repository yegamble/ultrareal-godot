package store

import (
	"cmp"
	"fmt"
	"iter"
	"maps"
	"math"
	"os"
	"runtime"
	"slices"
	"sync"
	"time"

	"github.com/klauspost/compress/zstd"

	"ultrareal/core/world"
)

// Kind identifies a record type within a chunk. The store treats kinds as
// opaque; the constants below are the vocabulary the simulation uses.
type Kind uint8

// Record kinds used by the simulation core.
const (
	KindTerrain    Kind = 1 // terrain edits (heightfield deltas)
	KindBuildings  Kind = 2 // building component damage / state
	KindProps      Kind = 3 // moved, spawned or removed props
	KindVegetation Kind = 4 // destroyed vegetation instances
	KindDebris     Kind = 5 // settled debris poses
	KindMisc       Kind = 6 // anything else
)

// Compression selects the payload codec policy.
type Compression uint8

const (
	// CompressAuto compresses payloads of at least Options.CompressMinSize
	// bytes with Zstandard and keeps the result only if it is smaller.
	CompressAuto Compression = iota
	// CompressNone stores every payload raw.
	CompressNone
)

// Defaults for Options; see docs/reports/core-store.md for the measurements
// behind them.
const (
	DefaultCompressMinSize = 64
	DefaultRollSize        = 32 << 20
)

// Options configures a Store. The zero value is valid.
type Options struct {
	Compression     Compression
	CompressMinSize int   // payloads shorter than this are stored raw; 0 = DefaultCompressMinSize
	RollSize        int64 // an append file is sealed once it reaches this size; 0 = DefaultRollSize

	// Unexported hooks for tests and migrations.
	fs            fsys        // file system; nil = the real OS rooted at dir
	formatVersion uint32      // 0 = FormatVersion
	migrations    []migration // nil = builtinMigrations()
	root          string      // subdirectory holding the save; "" = "save"
	noLock        bool
}

func (o Options) withDefaults() Options {
	if o.CompressMinSize <= 0 {
		o.CompressMinSize = DefaultCompressMinSize
	}
	if o.RollSize <= 0 {
		o.RollSize = DefaultRollSize
	}
	if o.formatVersion == 0 {
		o.formatVersion = FormatVersion
	}
	if o.migrations == nil {
		o.migrations = builtinMigrations()
	}
	if o.root == "" {
		o.root = saveDir
	}
	return o
}

// Directory layout below the directory given to Open.
const (
	lockName   = "LOCK"
	saveDir    = "save"  // irreplaceable: deltas, meta, events, snapshots
	cacheDir   = "cache" // regenerable: anything here may be deleted at any time
	dataSub    = "data"
	eventSub   = "events"
	snapSub    = "snapshots"
	dataExt    = ".dat"
	eventExt   = ".evl"
	fileIDBase = 10 // file names are %010d + extension
)

// Stats describes one Commit.
type Stats struct {
	Seq          uint64        // sequence number of the committed state
	Records      int           // records written (puts and tombstones)
	Events       int           // events written
	RawBytes     int64         // payload bytes before compression
	BytesWritten int64         // bytes appended to save files
	Syncs        int           // fsync calls (files and directories)
	Duration     time.Duration // wall time of the commit
}

// Event is one entry of the historical event log.
type Event struct {
	SimTime float64
	Payload []byte
}

// RecordRef names one record.
type RecordRef struct {
	Chunk world.ChunkCoord
	Kind  Kind
}

// CorruptRecord reports a record that failed its integrity check.
type CorruptRecord struct {
	RecordRef
	Err error
}

// Recovery summarizes what Open had to repair or skip.
type Recovery struct {
	TornTailBytes  int64       // bytes after the last valid commit that were discarded
	FallbackScans  int         // files whose trailers were damaged and were re-indexed by scanning records
	CorruptRecords []RecordRef // records known to be corrupt at open (Get reports ErrCorrupt for them)
	CorruptRegions int         // unreadable byte ranges skipped during scans
	Notes          []string    // human-readable details
}

// SnapshotInfo describes a named snapshot.
type SnapshotInfo struct {
	Name string
	Seq  uint64 // sequence number of the commit the snapshot captured
}

type recKey struct {
	c    world.ChunkCoord
	kind Kind
}

// loc locates the newest committed record of a (chunk, kind).
type loc struct {
	off    uint64
	file   uint32
	stored uint32
	raw    uint32
	kind   Kind
	codec  uint8
	bad    bool // known corrupt (found by a recovery scan)
}

// view is one committed state: a manifest plus the record index built from
// the files it references.
type view struct {
	m     *manifest
	index map[world.ChunkCoord][]loc
	files map[uint32]file
	// Append-file bookkeeping (only for the store's current view).
	appendIdx   map[recKey]indexEntry           // newest put/delete per key in the append file
	appendDel   map[world.ChunkCoord]indexEntry // chunk tombstones in the append file
	lastTrailer uint64                          // start of the newest trailer in the append file
}

type pendingOp struct {
	del  bool
	data []byte
}

type pendingMeta struct {
	del bool
	v   []byte
}

// Store is a sparse, chunk-indexed delta store. It is safe for concurrent use:
// readers (Get, GetMeta, Kinds, Chunks, Events, ...) run concurrently with each
// other and with a writer; writers (Put, Commit, Snapshot, ...) are serialized.
// While Commit or Compact runs, other writers block but readers do not.
type Store struct {
	wmu sync.Mutex   // serializes writers
	mu  sync.RWMutex // guards everything below that readers touch

	opts    Options
	fs      fsys
	dir     string // "" for OpenMemory
	root    string
	release func() error
	enc     *zstd.Encoder
	dec     *zstd.Decoder
	closed  bool

	cur      *view
	snaps    map[string]*manifest
	snapRefs map[uint32]int
	gcUnsafe bool // a snapshot could not be read; never delete files
	recovery Recovery

	// Uncommitted changes.
	pending    map[recKey]pendingOp
	pChunkDel  map[world.ChunkCoord]bool
	pMeta      map[string]pendingMeta
	pEvents    []Event
	pReset     bool
	lastEventT float64 // time of the newest event (pending or committed); -Inf if none

	wbuf []byte // reusable commit buffer
	pool sync.Pool
}

// Open opens (creating if needed) the save at dir and takes the single-writer
// lock. It recovers from a crash by discarding an incomplete commit, migrates
// older save formats, and garbage-collects unreferenced files.
func Open(dir string, opts Options) (*Store, error) {
	opts = opts.withDefaults()
	fsys := opts.fs
	if fsys == nil {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return nil, fmt.Errorf("store: open %s: %w", dir, err)
		}
		fsys = osFS{root: dir}
	}
	var release func() error
	if !opts.noLock && opts.fs == nil {
		r, err := lockFile(osFS{root: dir}.path(lockName))
		if err != nil {
			return nil, fmt.Errorf("store: open %s: %w", dir, err)
		}
		release = r
	}
	if err := fsys.MkdirAll(cacheDir); err != nil {
		return nil, closeWith(release, fmt.Errorf("store: open %s: %w", dir, err))
	}
	if err := migrateIfNeeded(fsys, opts); err != nil {
		return nil, closeWith(release, fmt.Errorf("store: open %s: %w", dir, err))
	}
	s, err := openStore(fsys, opts)
	if err != nil {
		return nil, closeWith(release, fmt.Errorf("store: open %s: %w", dir, err))
	}
	s.dir, s.release = dir, release
	return s, nil
}

func closeWith(release func() error, err error) error {
	if release != nil {
		_ = release()
	}
	return err
}

// OpenMemory returns a store that never touches the disk (persistence
// disabled). It runs the same code as an on-disk store on an in-memory
// file system, so its semantics are identical.
func OpenMemory() *Store {
	opts := Options{fs: newMemFS(), noLock: true}.withDefaults()
	s, err := openStore(opts.fs, opts)
	if err != nil {
		panic(fmt.Sprintf("store: in-memory open cannot fail: %v", err)) // invariant: empty memFS
	}
	return s
}

func openStore(fsys fsys, opts Options) (*Store, error) {
	enc, err := zstd.NewWriter(nil, zstd.WithEncoderLevel(zstd.SpeedFastest), zstd.WithEncoderCRC(false),
		zstd.WithEncoderConcurrency(min(runtime.GOMAXPROCS(0), 8)), zstd.WithLowerEncoderMem(true))
	if err != nil {
		return nil, err
	}
	dec, err := zstd.NewReader(nil, zstd.WithDecoderConcurrency(0), zstd.WithDecoderMaxMemory(maxRawLen))
	if err != nil {
		return nil, err
	}
	s := &Store{
		opts: opts, fs: fsys, root: opts.root, enc: enc, dec: dec,
		snaps: map[string]*manifest{}, snapRefs: map[uint32]int{},
		lastEventT: math.Inf(-1),
	}
	s.resetPending()
	for _, d := range []string{s.root, s.root + "/" + dataSub, s.root + "/" + eventSub, s.root + "/" + snapSub} {
		if err := fsys.MkdirAll(d); err != nil {
			return nil, err
		}
	}
	m, err := s.findLatestManifest()
	if err != nil {
		return nil, err
	}
	if m.version > opts.formatVersion {
		return nil, fmt.Errorf("save format %d, this build supports %d: %w", m.version, opts.formatVersion, ErrFormatTooNew)
	}
	if m.version < opts.formatVersion {
		return nil, fmt.Errorf("save format %d needs migration to %d: %w", m.version, opts.formatVersion, ErrCorrupt)
	}
	if err := s.loadSnapshots(); err != nil {
		return nil, err
	}
	v, err := s.loadView(m, true)
	if err != nil {
		return nil, err
	}
	s.cur = v
	if err := s.prepareAppendFiles(); err != nil {
		s.closeFiles()
		return nil, err
	}
	if n := len(m.events); n > 0 && m.events[n-1].count > 0 {
		s.lastEventT = lastEventMaxT(m.events)
	}
	s.gc()
	return s, nil
}

func lastEventMaxT(evs []eventFileRef) float64 {
	t := math.Inf(-1)
	for _, e := range evs {
		if e.count > 0 {
			t = max(t, e.maxT)
		}
	}
	return t
}

func (s *Store) dataPath(id uint32) string {
	return fmt.Sprintf("%s/%s/%0*d%s", s.root, dataSub, fileIDBase, id, dataExt)
}

func (s *Store) eventPath(id uint32) string {
	return fmt.Sprintf("%s/%s/%0*d%s", s.root, eventSub, fileIDBase, id, eventExt)
}

func (s *Store) resetPending() {
	s.pending = map[recKey]pendingOp{}
	s.pChunkDel = map[world.ChunkCoord]bool{}
	s.pMeta = map[string]pendingMeta{}
	s.pEvents = nil
	s.pReset = false
}

func (s *Store) hasPending() bool {
	return len(s.pending) > 0 || len(s.pChunkDel) > 0 || len(s.pMeta) > 0 || len(s.pEvents) > 0 || s.pReset
}

// Dir returns the directory the store was opened at ("" for OpenMemory).
func (s *Store) Dir() string { return s.dir }

// CacheDir returns the directory for regenerable data (generated-chunk
// caches and the like), or "" for an in-memory store. Its contents are never
// needed to load the save and may be deleted whenever the store is closed.
func (s *Store) CacheDir() string {
	if s.dir == "" {
		return ""
	}
	return osFS{root: s.dir}.path(cacheDir)
}

// Recovery reports what Open repaired.
func (s *Store) Recovery() Recovery {
	s.mu.RLock()
	defer s.mu.RUnlock()
	r := s.recovery
	r.CorruptRecords = slices.Clone(r.CorruptRecords)
	r.Notes = slices.Clone(r.Notes)
	return r
}

// Close releases files and the lock. Uncommitted changes are discarded.
func (s *Store) Close() error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return nil
	}
	s.closed = true
	err := s.closeFiles()
	s.enc.Close()
	s.dec.Close()
	if s.release != nil {
		if rerr := s.release(); err == nil {
			err = rerr
		}
	}
	return err
}

func (s *Store) closeFiles() error {
	var first error
	if s.cur == nil {
		return nil
	}
	for _, id := range slices.Sorted(maps.Keys(s.cur.files)) {
		if err := s.cur.files[id].Close(); err != nil && first == nil {
			first = err
		}
	}
	s.cur.files = map[uint32]file{}
	return first
}

// ---- validation helpers ----

func checkMetaKV(key string, v []byte) error {
	if key == "" || len(key) > maxMetaKey || len(v) > maxMetaVal {
		return fmt.Errorf("meta %q (%d bytes): %w", key, len(v), ErrInvalidMetaKV)
	}
	return nil
}

// ---- writer API ----

// Put sets the record (c, kind) to data. The store copies data. The change
// becomes durable at the next Commit.
func (s *Store) Put(c world.ChunkCoord, kind Kind, data []byte) error {
	if len(data) > maxRawLen {
		return fmt.Errorf("store: put %v/%d: record of %d bytes exceeds %d", c, kind, len(data), maxRawLen)
	}
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	s.pending[recKey{c, kind}] = pendingOp{data: slices.Clone(data)}
	return nil
}

// Delete removes the record (c, kind), restoring the generated state for it.
func (s *Store) Delete(c world.ChunkCoord, kind Kind) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	k := recKey{c, kind}
	if !s.pReset && !s.pChunkDel[c] && s.cur.has(c, kind) {
		s.pending[k] = pendingOp{del: true}
	} else {
		delete(s.pending, k)
	}
	return nil
}

// DeleteChunk removes every record of chunk c (selective chunk reset).
func (s *Store) DeleteChunk(c world.ChunkCoord) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	for k := range s.pending {
		if k.c == c {
			delete(s.pending, k)
		}
	}
	if !s.pReset && len(s.cur.index[c]) > 0 {
		s.pChunkDel[c] = true
	}
	return nil
}

// ResetWorld deletes every chunk record and the event log, keeping meta
// (config, seed) and snapshots. It takes effect at the next Commit.
func (s *Store) ResetWorld() error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	meta := s.pMeta
	s.resetPending()
	s.pMeta = meta
	s.pReset = true
	s.lastEventT = math.Inf(-1)
	return nil
}

// PutMeta sets a meta value (config, seed, sim time, ...). Meta is stored
// in every commit record, so keep values small (at most 1 MiB each).
func (s *Store) PutMeta(key string, v []byte) error {
	if err := checkMetaKV(key, v); err != nil {
		return err
	}
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	s.pMeta[key] = pendingMeta{v: slices.Clone(v)}
	return nil
}

// DeleteMeta removes a meta value.
func (s *Store) DeleteMeta(key string) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	s.pMeta[key] = pendingMeta{del: true}
	return nil
}

// AppendEvent appends a timestamped event to the historical log. Times must
// be non-decreasing (ErrEventOrder otherwise).
func (s *Store) AppendEvent(simTime float64, payload []byte) error {
	if math.IsNaN(simTime) || math.IsInf(simTime, 0) {
		return fmt.Errorf("store: event time %v: %w", simTime, ErrEventOrder)
	}
	if len(payload) > maxMetaVal {
		return fmt.Errorf("store: event payload of %d bytes exceeds %d", len(payload), maxMetaVal)
	}
	s.wmu.Lock()
	defer s.wmu.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return ErrClosed
	}
	if simTime < s.lastEventT {
		return fmt.Errorf("store: event at %v after %v: %w", simTime, s.lastEventT, ErrEventOrder)
	}
	s.pEvents = append(s.pEvents, Event{SimTime: simTime, Payload: slices.Clone(payload)})
	s.lastEventT = simTime
	return nil
}

// ---- reader API ----

func (v *view) has(c world.ChunkCoord, kind Kind) bool {
	for _, l := range v.index[c] {
		if l.kind == kind {
			return true
		}
	}
	return false
}

func (v *view) lookup(c world.ChunkCoord, kind Kind) (loc, bool) {
	for _, l := range v.index[c] {
		if l.kind == kind {
			return l, true
		}
	}
	return loc{}, false
}

// Get returns a copy of the record (c, kind), including uncommitted changes.
// A record that fails its integrity check yields an error wrapping ErrCorrupt;
// other records are unaffected.
func (s *Store) Get(c world.ChunkCoord, kind Kind) ([]byte, bool, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if s.closed {
		return nil, false, ErrClosed
	}
	if p, ok := s.pending[recKey{c, kind}]; ok {
		if p.del {
			return nil, false, nil
		}
		return slices.Clone(p.data), true, nil
	}
	if s.pReset || s.pChunkDel[c] {
		return nil, false, nil
	}
	l, ok := s.cur.lookup(c, kind)
	if !ok {
		return nil, false, nil
	}
	data, err := s.readRecord(s.cur, l, c)
	if err != nil {
		return nil, false, fmt.Errorf("store: get %v kind %d: %w", c, kind, err)
	}
	return data, true, nil
}

// readRecord reads, verifies and decodes the record at l. The caller holds
// s.mu (read) or exclusively owns v.
func (s *Store) readRecord(v *view, l loc, c world.ChunkCoord) ([]byte, error) {
	if l.bad {
		return nil, ErrCorrupt
	}
	f := v.files[l.file]
	if f == nil {
		return nil, fmt.Errorf("data file %d not open: %w", l.file, ErrCorrupt)
	}
	n := recordHeaderSize + int(l.stored)
	bp, _ := s.pool.Get().(*[]byte)
	if bp == nil {
		bp = new([]byte)
	}
	defer s.pool.Put(bp)
	if cap(*bp) < n {
		*bp = make([]byte, n)
	}
	buf := (*bp)[:n]
	if err := readFull(f, buf, int64(l.off)); err != nil {
		return nil, fmt.Errorf("read file %d at %d: %w (%w)", l.file, l.off, err, ErrCorrupt)
	}
	if !checkRecord(buf) {
		return nil, fmt.Errorf("checksum mismatch in file %d at %d: %w", l.file, l.off, ErrCorrupt)
	}
	h, err := parseRecordHeader(buf)
	if err != nil {
		return nil, err
	}
	if h.op != opPut || h.c != c || Kind(h.kind) != l.kind || h.stored != l.stored || h.rawLen != l.raw || h.codec != l.codec {
		return nil, fmt.Errorf("record header does not match index in file %d at %d: %w", l.file, l.off, ErrCorrupt)
	}
	return s.decode(h.codec, buf[recordHeaderSize:], int(h.rawLen))
}

func (s *Store) decode(codec uint8, payload []byte, rawLen int) ([]byte, error) {
	switch codec {
	case codecRaw:
		return slices.Clone(payload), nil
	case codecZstd:
		out, err := s.dec.DecodeAll(payload, make([]byte, 0, min(rawLen, 1<<20)))
		if err != nil {
			return nil, fmt.Errorf("zstd: %v: %w", err, ErrCorrupt)
		}
		if len(out) != rawLen {
			return nil, fmt.Errorf("zstd: decoded %d bytes, want %d: %w", len(out), rawLen, ErrCorrupt)
		}
		return out, nil
	}
	return nil, fmt.Errorf("unknown codec %d: %w", codec, ErrCorrupt)
}

// GetMeta returns a meta value, including uncommitted changes.
func (s *Store) GetMeta(key string) ([]byte, bool, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if s.closed {
		return nil, false, ErrClosed
	}
	if p, ok := s.pMeta[key]; ok {
		if p.del {
			return nil, false, nil
		}
		return slices.Clone(p.v), true, nil
	}
	v, ok := s.cur.m.meta[key]
	return slices.Clone(v), ok, nil
}

// MetaKeys returns the meta keys (committed and pending), sorted.
func (s *Store) MetaKeys() []string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	set := map[string]bool{}
	for k := range s.cur.m.meta {
		set[k] = true
	}
	for k, p := range s.pMeta {
		set[k] = !p.del
	}
	var out []string
	for k, ok := range set {
		if ok {
			out = append(out, k)
		}
	}
	slices.Sort(out)
	return out
}

// Kinds returns the kinds of the records stored for chunk c, ascending.
func (s *Store) Kinds(c world.ChunkCoord) []Kind {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.kindsLocked(c)
}

func (s *Store) kindsLocked(c world.ChunkCoord) []Kind {
	var out []Kind
	if !s.pReset && !s.pChunkDel[c] {
		for _, l := range s.cur.index[c] {
			if p, ok := s.pending[recKey{c, l.kind}]; !ok || !p.del {
				out = append(out, l.kind)
			}
		}
	}
	for k, p := range s.pending {
		if k.c == c && !p.del && !slices.Contains(out, k.kind) {
			out = append(out, k.kind)
		}
	}
	slices.Sort(out)
	return out
}

// Chunks iterates over the coordinates of all chunks that have at least one
// record (committed or pending), in ascending (X, Z) order. The set is
// captured when iteration starts.
func (s *Store) Chunks() iter.Seq[world.ChunkCoord] {
	return func(yield func(world.ChunkCoord) bool) {
		s.mu.RLock()
		var out []world.ChunkCoord
		touched := map[world.ChunkCoord]bool{}
		for k := range s.pending {
			touched[k.c] = true
		}
		if !s.pReset {
			for c := range s.cur.index {
				if !touched[c] && !s.pChunkDel[c] {
					out = append(out, c)
				}
			}
		}
		for c := range touched {
			if len(s.kindsLocked(c)) > 0 {
				out = append(out, c)
			}
		}
		s.mu.RUnlock()
		slices.SortFunc(out, cmpChunk)
		for _, c := range out {
			if !yield(c) {
				return
			}
		}
	}
}

func cmpChunk(a, b world.ChunkCoord) int {
	return cmp.Or(cmp.Compare(a.X, b.X), cmp.Compare(a.Z, b.Z))
}

// Len returns the number of modified chunks (committed state plus pending).
func (s *Store) Len() int {
	n := 0
	for range s.Chunks() {
		n++
	}
	return n
}

// Events iterates over events with from <= SimTime < to, in log order,
// including uncommitted ones. Iteration stops at the first error.
func (s *Store) Events(from, to float64) iter.Seq2[Event, error] {
	return func(yield func(Event, error) bool) {
		s.mu.RLock()
		if s.closed {
			s.mu.RUnlock()
			yield(Event{}, ErrClosed)
			return
		}
		var refs []eventFileRef
		if !s.pReset {
			refs = slices.Clone(s.cur.m.events)
		}
		pend := slices.Clone(s.pEvents)
		s.mu.RUnlock()
		if !s.iterEventFiles(refs, from, to, yield) {
			return
		}
		for _, e := range pend {
			if e.SimTime >= from && e.SimTime < to && !yield(Event{e.SimTime, slices.Clone(e.Payload)}, nil) {
				return
			}
		}
	}
}

func (s *Store) iterEventFiles(refs []eventFileRef, from, to float64, yield func(Event, error) bool) bool {
	for _, r := range refs {
		if r.count == 0 || r.maxT < from || r.minT >= to {
			continue
		}
		f, err := s.fs.OpenFile(s.eventPath(r.id), os.O_RDONLY)
		if err != nil {
			return yield(Event{}, fmt.Errorf("store: events: %w", err))
		}
		ok, err := s.iterEventFile(f, r, from, to, yield)
		f.Close()
		if err != nil {
			return yield(Event{}, fmt.Errorf("store: events in file %d: %w", r.id, err))
		}
		if !ok {
			return false
		}
	}
	return true
}

func (s *Store) iterEventFile(f file, r eventFileRef, from, to float64, yield func(Event, error) bool) (bool, error) {
	hdr := make([]byte, fileHeaderSize)
	if err := readFull(f, hdr, 0); err != nil {
		return false, err
	}
	if _, _, err := parseFileHeader(hdr, magicEvent); err != nil {
		return false, err
	}
	head := make([]byte, eventBlockHeader)
	for off := uint64(fileHeaderSize); off < r.length; {
		if err := readFull(f, head, int64(off)); err != nil {
			return false, err
		}
		h, err := parseEventBlockHead(head)
		if err != nil {
			return false, err
		}
		end := off + eventBlockHeader + uint64(h.stored)
		if end > r.length {
			return false, fmt.Errorf("event block overruns file: %w", ErrCorrupt)
		}
		if h.maxT >= from && h.minT < to {
			blk := make([]byte, end-off)
			if err := readFull(f, blk, int64(off)); err != nil {
				return false, err
			}
			if crc(blk[4:]) != le.Uint32(blk) {
				return false, fmt.Errorf("event block at %d: checksum mismatch: %w", off, ErrCorrupt)
			}
			raw, err := s.decode(h.codec, blk[eventBlockHeader:], int(h.rawLen))
			if err != nil {
				return false, err
			}
			stop := false
			err = decodeEvents(raw, h.count, func(t float64, p []byte) bool {
				if t >= from && t < to && !yield(Event{SimTime: t, Payload: slices.Clone(p)}, nil) {
					stop = true
					return false
				}
				return true
			})
			if err != nil {
				return false, err
			}
			if stop {
				return false, nil
			}
		}
		off = end
	}
	return true, nil
}
