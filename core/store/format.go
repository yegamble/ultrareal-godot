package store

import (
	"encoding/binary"
	"errors"
	"fmt"
	"hash/crc32"
	"math"
	"slices"
	"strings"

	"ultrareal/core/world"
)

// FormatVersion is the save-format version written by this package. Readers
// accept older versions through migrations (see migrate.go) and refuse newer
// ones with ErrFormatTooNew.
const FormatVersion uint32 = 1

// All multi-byte integers on disk are little-endian; floats are IEEE-754
// bit patterns. Nothing is written by dumping Go structs.
var le = binary.LittleEndian

var castagnoli = crc32.MakeTable(crc32.Castagnoli)

func crc(b []byte) uint32 { return crc32.Checksum(b, castagnoli) }

// File magics (8 bytes each).
var (
	magicData  = [8]byte{'U', 'L', 'T', 'R', 'D', 'A', 'T', 'A'}
	magicEvent = [8]byte{'U', 'L', 'T', 'R', 'E', 'V', 'N', 'T'}
	magicSnap  = [8]byte{'U', 'L', 'T', 'R', 'S', 'N', 'A', 'P'}
	magicFoot  = [8]byte{'U', 'L', 'T', 'R', 'C', 'M', 'I', 'T'}
	tagTrailer = [4]byte{'T', 'R', 'L', 'R'}
)

// Sizes of fixed-layout structures.
const (
	fileHeaderSize   = 24
	footerSize       = 24
	trailerHeadSize  = 8  // tag + body length
	trailerFixedBody = 32 // seq, prev, recordsStart, flags, nEntries
	eventBlockHeader = 36
)

// Record operations.
const (
	opPut          uint8 = 1
	opDelete       uint8 = 2 // delete one (chunk, kind) record
	opDelChunk     uint8 = 3 // delete every record of a chunk
	maxOpCode            = opDelChunk
	codecRaw       uint8 = 0
	codecZstd      uint8 = 1
	maxCodec             = codecZstd
	maxRawLen            = 256 << 20 // sanity bound for a single record
	maxMetaKey           = 255
	maxMetaVal           = 1 << 20
	maxSnapName          = 128
	maxManifest          = 64 << 20
	maxTrailerBody       = 1 << 30
)

// Trailer flags.
const (
	trlHasManifest uint32 = 1 // trailer carries a manifest: it is a commit point
	trlFullIndex   uint32 = 2 // index covers the whole file; no need to walk further back
)

// Errors reported by the store. They are wrapped with context; test with errors.Is.
var (
	ErrCorrupt       = errors.New("store: corrupt data")
	ErrFormatTooNew  = errors.New("store: save format is newer than this build supports")
	ErrLocked        = errors.New("store: save is locked by another process")
	ErrClosed        = errors.New("store: closed")
	ErrNotFound      = errors.New("store: not found")
	ErrEventOrder    = errors.New("store: event time earlier than the previous event")
	ErrInvalidName   = errors.New("store: invalid name")
	ErrInvalidMetaKV = errors.New("store: invalid meta key or value")
	ErrInvalidKind   = errors.New("store: invalid record kind")
)

// fileHeader is the 24-byte header of data and event files:
//
//	[8]magic  u32 version  u32 fileID  u32 flags(0)  u32 crc32c([0:20])
func appendFileHeader(b []byte, magic [8]byte, version, id uint32) []byte {
	start := len(b)
	b = append(b, magic[:]...)
	b = le.AppendUint32(b, version)
	b = le.AppendUint32(b, id)
	b = le.AppendUint32(b, 0)
	return le.AppendUint32(b, crc(b[start:]))
}

func parseFileHeader(b []byte, magic [8]byte) (version, id uint32, err error) {
	if len(b) < fileHeaderSize {
		return 0, 0, fmt.Errorf("file header: short (%d bytes): %w", len(b), ErrCorrupt)
	}
	if [8]byte(b[:8]) != magic {
		return 0, 0, fmt.Errorf("file header: bad magic %q: %w", b[:8], ErrCorrupt)
	}
	if crc(b[:20]) != le.Uint32(b[20:24]) {
		return 0, 0, fmt.Errorf("file header: checksum mismatch: %w", ErrCorrupt)
	}
	return le.Uint32(b[8:12]), le.Uint32(b[12:16]), nil
}

// recordHeader describes a record. On disk a record is
//
//	u32     crc32c of every following byte of the record (header rest + payload)
//	u8      flags: bits 0-1 op (1 put, 2 delete, 3 delete chunk), bits 2-3 codec (0 raw, 1 zstd), bits 4-7 zero
//	u8      kind                      (0..63)
//	varint  cx, varint cz             (zig-zag, LEB128)
//	puts only:
//	uvarint storedLen                 (payload bytes on disk)
//	uvarint rawLen                    (only if codec != raw; decoded length)
//	payload [storedLen]
//
// The header is 9..27 bytes, typically 10-12.
type recordHeader struct {
	op, kind, codec uint8
	c               world.ChunkCoord
	rawLen, stored  uint32
}

func zigzag(v int32) uint64 { return uint64(uint32(v<<1) ^ uint32(v>>31)) }

func unzigzag(u uint64) int32 { return int32(uint32(u>>1) ^ -uint32(u&1)) }

func uvarintLen(v uint64) int {
	n := 1
	for v >= 0x80 {
		v >>= 7
		n++
	}
	return n
}

// headerLen returns the encoded header length of h.
func (h recordHeader) headerLen() int {
	n := 6 + uvarintLen(zigzag(h.c.X)) + uvarintLen(zigzag(h.c.Z))
	if h.op == opPut {
		n += uvarintLen(uint64(h.stored))
		if h.codec != codecRaw {
			n += uvarintLen(uint64(h.rawLen))
		}
	}
	return n
}

// size returns the encoded length of the record (header + payload).
func (h recordHeader) size() int { return h.headerLen() + int(h.stored) }

// appendRecord encodes a record (header + payload). h.stored must equal
// len(payload); for raw payloads h.rawLen must equal it too.
func appendRecord(b []byte, h recordHeader, payload []byte) []byte {
	start := len(b)
	b = le.AppendUint32(b, 0) // crc placeholder
	b = append(b, h.op|h.codec<<2, h.kind)
	b = binary.AppendUvarint(b, zigzag(h.c.X))
	b = binary.AppendUvarint(b, zigzag(h.c.Z))
	if h.op == opPut {
		b = binary.AppendUvarint(b, uint64(len(payload)))
		if h.codec != codecRaw {
			b = binary.AppendUvarint(b, uint64(h.rawLen))
		}
	}
	b = append(b, payload...)
	le.PutUint32(b[start:], crc(b[start+4:]))
	return b
}

// readUvarint decodes a canonical uvarint of at most 5 bytes (values < 2^35).
func readUvarint(b []byte) (uint64, int, bool) {
	v, n := binary.Uvarint(b)
	if n <= 0 || n > 5 || n != uvarintLen(v) {
		return 0, 0, false
	}
	return v, n, true
}

// parseRecordHeader decodes and validates a record header at the start of b
// and returns it with its length. It does not verify the checksum.
func parseRecordHeader(b []byte) (recordHeader, int, error) {
	bad := func(why string) (recordHeader, int, error) {
		return recordHeader{}, 0, fmt.Errorf("record header: %s: %w", why, ErrCorrupt)
	}
	if len(b) < 9 {
		return bad("short")
	}
	h := recordHeader{op: b[4] & 3, codec: b[4] >> 2 & 3, kind: b[5]}
	if b[4]&0xF0 != 0 || h.op == 0 || h.codec > maxCodec || Kind(h.kind) > MaxKind {
		return bad("bad flags")
	}
	p := 6
	var vals [4]uint64
	nv := 2
	if h.op == opPut {
		nv = 3
		if h.codec != codecRaw {
			nv = 4
		}
	} else if h.codec != codecRaw {
		return bad("tombstone with codec")
	}
	for i := range nv {
		v, n, ok := readUvarint(b[p:])
		if !ok {
			return bad("bad varint")
		}
		vals[i], p = v, p+n
	}
	if vals[0] > math.MaxUint32 || vals[1] > math.MaxUint32 {
		return bad("coordinate out of range")
	}
	h.c = world.ChunkCoord{X: unzigzag(vals[0]), Z: unzigzag(vals[1])}
	if h.op == opPut {
		if vals[2] > maxRawLen || (h.codec != codecRaw && vals[3] > maxRawLen) {
			return bad("implausible length")
		}
		h.stored, h.rawLen = uint32(vals[2]), uint32(vals[2])
		if h.codec != codecRaw {
			h.rawLen = uint32(vals[3])
		}
	}
	return h, p, nil
}

// checkRecord verifies the checksum of a complete record (header+payload).
func checkRecord(b []byte) bool { return len(b) >= 9 && crc(b[4:]) == le.Uint32(b) }

// indexEntry locates one record inside a data file.
type indexEntry struct {
	recordHeader
	off uint64 // offset of the record in the file
	bad bool   // in memory only: found corrupt by a recovery scan
}

func (e indexEntry) end() uint64 { return e.off + uint64(e.size()) }

// Index entries are stored in trailers as a delta-coded stream, in file
// offset order, starting from a base offset (recordsStart for a commit,
// the file header end for a full index):
//
//	uvarint gap        (record offset minus the end of the previous record)
//	u8      flags      (as in the record header)
//	u8      kind
//	varint  dcx, dcz   (zig-zag delta to the previous entry's chunk; first entry: to 0,0)
//	puts only: uvarint storedLen, [uvarint rawLen if codec != raw]
//
// Contiguous records (the normal case) cost about 7-9 bytes each.
func appendIndex(b []byte, entries []indexEntry, base uint64) []byte {
	prevEnd, prev := base, world.ChunkCoord{}
	for _, e := range entries {
		b = binary.AppendUvarint(b, e.off-prevEnd)
		b = append(b, e.op|e.codec<<2, e.kind)
		b = binary.AppendUvarint(b, zigzag(e.c.X-prev.X))
		b = binary.AppendUvarint(b, zigzag(e.c.Z-prev.Z))
		if e.op == opPut {
			b = binary.AppendUvarint(b, uint64(e.stored))
			if e.codec != codecRaw {
				b = binary.AppendUvarint(b, uint64(e.rawLen))
			}
		}
		prevEnd, prev = e.end(), e.c
	}
	return b
}

func parseIndex(b []byte, n int, base uint64) ([]indexEntry, error) {
	if n > len(b)/4 { // every entry takes at least 4 bytes
		return nil, fmt.Errorf("index: implausible entry count %d: %w", n, ErrCorrupt)
	}
	out := make([]indexEntry, 0, n)
	prevEnd, prev := base, world.ChunkCoord{}
	p := 0
	next := func() uint64 {
		v, k, ok := readUvarint(b[min(p, len(b)):])
		if !ok {
			p = len(b) + 1
			return 0
		}
		p += k
		return v
	}
	for range n {
		gap := next()
		if p+2 > len(b) {
			return nil, fmt.Errorf("index: truncated: %w", ErrCorrupt)
		}
		e := indexEntry{recordHeader: recordHeader{op: b[p] & 3, codec: b[p] >> 2 & 3, kind: b[p+1]}}
		if b[p]&0xF0 != 0 || e.op == 0 || e.codec > maxCodec || (e.op != opPut && e.codec != codecRaw) || Kind(e.kind) > MaxKind {
			return nil, fmt.Errorf("index: bad flags: %w", ErrCorrupt)
		}
		p += 2
		dx, dz := next(), next()
		e.c = world.ChunkCoord{X: prev.X + unzigzag(dx), Z: prev.Z + unzigzag(dz)}
		if e.op == opPut {
			st, raw := next(), uint64(0)
			if e.codec != codecRaw {
				raw = next()
			} else {
				raw = st
			}
			if st > maxRawLen || raw > maxRawLen {
				return nil, fmt.Errorf("index: implausible length: %w", ErrCorrupt)
			}
			e.stored, e.rawLen = uint32(st), uint32(raw)
		}
		if p > len(b) || dx > math.MaxUint32 || dz > math.MaxUint32 {
			return nil, fmt.Errorf("index: truncated: %w", ErrCorrupt)
		}
		e.off = prevEnd + gap
		if e.off < prevEnd { // overflow
			return nil, fmt.Errorf("index: bad offset: %w", ErrCorrupt)
		}
		prevEnd, prev = e.end(), e.c
		out = append(out, e)
	}
	if p != len(b) {
		return nil, fmt.Errorf("index: %d trailing bytes: %w", len(b)-p, ErrCorrupt)
	}
	return out, nil
}

// trailer closes every commit (and every compaction output file):
//
//	"TRLR" u32 bodyLen
//	body: u64 seq, u64 prevTrailer (0 = none), u64 recordsStart, u32 flags,
//	      u32 nEntries, u32 indexLen, index stream, u32 manifestLen, manifest
//	footer: u64 trailerStart, u32 crc32c(tag..body), u32 0, [8]"ULTRCMIT"
//
// The footer is fixed-size and sits at the very end of the committed part of
// the file, so the latest commit is found by reading the last 24 bytes.
// The index base is recordsStart, or the end of the file header for a full
// index.
type trailer struct {
	seq          uint64
	prev         uint64
	recordsStart uint64
	flags        uint32
	entries      []indexEntry
	manifest     []byte // encoded manifest; nil when absent
	start, end   uint64 // file offsets of the trailer (start) and end of footer (end)
}

func (t *trailer) indexBase() uint64 {
	if t.flags&trlFullIndex != 0 {
		return fileHeaderSize
	}
	return t.recordsStart
}

func appendTrailer(b []byte, t *trailer, start uint64) []byte {
	base := len(b)
	b = append(b, tagTrailer[:]...)
	b = le.AppendUint32(b, 0) // body length placeholder
	b = le.AppendUint64(b, t.seq)
	b = le.AppendUint64(b, t.prev)
	b = le.AppendUint64(b, t.recordsStart)
	b = le.AppendUint32(b, t.flags)
	b = le.AppendUint32(b, uint32(len(t.entries)))
	lenAt := len(b)
	b = le.AppendUint32(b, 0)
	b = appendIndex(b, t.entries, t.indexBase())
	le.PutUint32(b[lenAt:], uint32(len(b)-lenAt-4))
	b = le.AppendUint32(b, uint32(len(t.manifest)))
	b = append(b, t.manifest...)
	le.PutUint32(b[base+4:], uint32(len(b)-base-trailerHeadSize))
	sum := crc(b[base:])
	b = le.AppendUint64(b, start)
	b = le.AppendUint32(b, sum)
	b = le.AppendUint32(b, 0)
	return append(b, magicFoot[:]...)
}

// parseFooter validates a footer and returns the trailer start and checksum.
func parseFooter(b []byte) (start uint64, sum uint32, ok bool) {
	if len(b) != footerSize || [8]byte(b[16:24]) != magicFoot || le.Uint32(b[12:16]) != 0 {
		return 0, 0, false
	}
	return le.Uint64(b[0:8]), le.Uint32(b[8:12]), true
}

// parseTrailer decodes a trailer from b, which spans exactly from the trailer
// start to the end of its footer.
func parseTrailer(b []byte, start uint64) (*trailer, error) {
	if len(b) < trailerHeadSize+trailerFixedBody+8+footerSize {
		return nil, fmt.Errorf("trailer: short: %w", ErrCorrupt)
	}
	if [4]byte(b[:4]) != tagTrailer {
		return nil, fmt.Errorf("trailer: bad tag: %w", ErrCorrupt)
	}
	bodyLen := int(le.Uint32(b[4:8]))
	if trailerHeadSize+bodyLen+footerSize != len(b) {
		return nil, fmt.Errorf("trailer: length mismatch: %w", ErrCorrupt)
	}
	fs, sum, ok := parseFooter(b[len(b)-footerSize:])
	if !ok || fs != start || crc(b[:len(b)-footerSize]) != sum {
		return nil, fmt.Errorf("trailer: checksum mismatch: %w", ErrCorrupt)
	}
	d := &decoder{b: b[trailerHeadSize : trailerHeadSize+bodyLen]}
	t := &trailer{seq: d.u64(), prev: d.u64(), recordsStart: d.u64(), flags: d.u32(), start: start, end: start + uint64(len(b))}
	n := int(d.u32())
	idx := d.take(int(d.u32()))
	man := d.take(int(d.u32()))
	if d.err != nil || len(d.b) != 0 {
		return nil, fmt.Errorf("trailer: malformed body: %w", ErrCorrupt)
	}
	if t.prev >= start || t.recordsStart > start || t.recordsStart < fileHeaderSize {
		return nil, fmt.Errorf("trailer: bad back pointers: %w", ErrCorrupt)
	}
	var err error
	if t.entries, err = parseIndex(idx, n, t.indexBase()); err != nil {
		return nil, fmt.Errorf("trailer: %w", err)
	}
	if t.flags&trlHasManifest != 0 {
		t.manifest = man
	} else if len(man) != 0 {
		return nil, fmt.Errorf("trailer: unexpected manifest: %w", ErrCorrupt)
	}
	return t, nil
}

// fileRef is a reference to a prefix of a data or event file.
type fileRef struct {
	id     uint32
	length uint64
}

// eventFileRef additionally summarizes the event blocks in the prefix.
type eventFileRef struct {
	fileRef
	minT, maxT float64
	count      uint64
}

// manifest is the complete description of one committed state:
//
//	u32 formatVersion, u64 seq, u32 nextFileID, u32 appendFile, u32 eventAppendFile
//	u32 nFiles, nFiles x (u32 id, u64 length)              -- oldest first; later files win
//	u32 nMeta, nMeta x (u16 keyLen, key, u32 valLen, val)   -- sorted by key
//	u32 nEvents, nEvents x (u32 id, u64 length, f64 minT, f64 maxT, u64 count)
//
// appendFile / eventAppendFile name the files the next commit may append to
// (0 = start a new file). They are always the last entries of their lists.
type manifest struct {
	version         uint32
	seq             uint64
	nextFileID      uint32
	appendFile      uint32
	eventAppendFile uint32
	files           []fileRef
	meta            map[string][]byte
	events          []eventFileRef
}

func (m *manifest) clone() *manifest {
	c := *m
	c.files = slices.Clone(m.files)
	c.events = slices.Clone(m.events)
	c.meta = make(map[string][]byte, len(m.meta))
	for k, v := range m.meta {
		c.meta[k] = v // values are never mutated in place
	}
	return &c
}

func (m *manifest) encode() []byte {
	b := make([]byte, 0, 64+len(m.files)*12+len(m.events)*36)
	b = le.AppendUint32(b, m.version)
	b = le.AppendUint64(b, m.seq)
	b = le.AppendUint32(b, m.nextFileID)
	b = le.AppendUint32(b, m.appendFile)
	b = le.AppendUint32(b, m.eventAppendFile)
	b = le.AppendUint32(b, uint32(len(m.files)))
	for _, f := range m.files {
		b = le.AppendUint32(b, f.id)
		b = le.AppendUint64(b, f.length)
	}
	keys := make([]string, 0, len(m.meta))
	for k := range m.meta {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	b = le.AppendUint32(b, uint32(len(keys)))
	for _, k := range keys {
		b = le.AppendUint16(b, uint16(len(k)))
		b = append(b, k...)
		b = le.AppendUint32(b, uint32(len(m.meta[k])))
		b = append(b, m.meta[k]...)
	}
	b = le.AppendUint32(b, uint32(len(m.events)))
	for _, e := range m.events {
		b = le.AppendUint32(b, e.id)
		b = le.AppendUint64(b, e.length)
		b = le.AppendUint64(b, math.Float64bits(e.minT))
		b = le.AppendUint64(b, math.Float64bits(e.maxT))
		b = le.AppendUint64(b, e.count)
	}
	return b
}

// decoder is a bounds-checked little-endian reader; the first failure sticks.
type decoder struct {
	b   []byte
	err error
}

func (d *decoder) take(n int) []byte {
	if d.err != nil {
		return nil
	}
	if n < 0 || n > len(d.b) {
		d.err = fmt.Errorf("truncated: %w", ErrCorrupt)
		return nil
	}
	v := d.b[:n]
	d.b = d.b[n:]
	return v
}

func (d *decoder) u16() uint16 {
	if v := d.take(2); v != nil {
		return le.Uint16(v)
	}
	return 0
}

func (d *decoder) u32() uint32 {
	if v := d.take(4); v != nil {
		return le.Uint32(v)
	}
	return 0
}

func (d *decoder) u64() uint64 {
	if v := d.take(8); v != nil {
		return le.Uint64(v)
	}
	return 0
}

func (d *decoder) f64() float64 { return math.Float64frombits(d.u64()) }

// count reads a u32 element count and checks it against the remaining bytes.
func (d *decoder) count(minElem int) int {
	n := int(d.u32())
	if d.err == nil && n > len(d.b)/minElem {
		d.err = fmt.Errorf("implausible count %d: %w", n, ErrCorrupt)
		return 0
	}
	return n
}

func decodeManifest(b []byte) (*manifest, error) {
	d := &decoder{b: b}
	m := &manifest{version: d.u32(), seq: d.u64(), nextFileID: d.u32(), appendFile: d.u32(), eventAppendFile: d.u32()}
	n := d.count(12)
	m.files = make([]fileRef, 0, n)
	for range n {
		m.files = append(m.files, fileRef{id: d.u32(), length: d.u64()})
	}
	n = d.count(6)
	m.meta = make(map[string][]byte, n)
	prev := ""
	for i := range n {
		k := string(d.take(int(d.u16())))
		v := d.take(int(d.u32()))
		if d.err == nil && (k == "" || (i > 0 && k <= prev)) {
			d.err = fmt.Errorf("manifest: meta keys not sorted/unique: %w", ErrCorrupt)
		}
		prev = k
		m.meta[k] = slices.Clone(v)
	}
	n = d.count(36)
	m.events = make([]eventFileRef, 0, n)
	for range n {
		e := eventFileRef{fileRef: fileRef{id: d.u32(), length: d.u64()}}
		e.minT, e.maxT, e.count = d.f64(), d.f64(), d.u64()
		m.events = append(m.events, e)
	}
	if d.err == nil && len(d.b) != 0 {
		d.err = fmt.Errorf("manifest: %d trailing bytes: %w", len(d.b), ErrCorrupt)
	}
	if d.err != nil {
		return nil, fmt.Errorf("manifest: %w", d.err)
	}
	if err := m.validate(); err != nil {
		return nil, err
	}
	return m, nil
}

func (m *manifest) validate() error {
	seen := map[uint32]bool{}
	for i, f := range m.files {
		carrier := i == len(m.files)-1 && f.length == 0 // resolved by the reader
		if f.id == 0 || f.id >= m.nextFileID || seen[f.id] || (f.length < fileHeaderSize && !carrier) {
			return fmt.Errorf("manifest: bad data file reference %d: %w", f.id, ErrCorrupt)
		}
		seen[f.id] = true
	}
	for _, e := range m.events {
		if e.id == 0 || e.id >= m.nextFileID || seen[e.id] || e.length < fileHeaderSize {
			return fmt.Errorf("manifest: bad event file reference %d: %w", e.id, ErrCorrupt)
		}
		seen[e.id] = true
	}
	if m.appendFile != 0 && (len(m.files) == 0 || m.files[len(m.files)-1].id != m.appendFile) {
		return fmt.Errorf("manifest: append file is not the newest file: %w", ErrCorrupt)
	}
	if m.eventAppendFile != 0 && (len(m.events) == 0 || m.events[len(m.events)-1].id != m.eventAppendFile) {
		return fmt.Errorf("manifest: event append file is not the newest: %w", ErrCorrupt)
	}
	return nil
}

// Snapshot file: "ULTRSNAP" u32 version, u16 nameLen, name, u32 manifestLen,
// manifest, u32 crc32c(everything before).
func encodeSnapshot(name string, m *manifest) []byte {
	mb := m.encode()
	b := make([]byte, 0, 8+4+2+len(name)+4+len(mb)+4)
	b = append(b, magicSnap[:]...)
	b = le.AppendUint32(b, m.version)
	b = le.AppendUint16(b, uint16(len(name)))
	b = append(b, name...)
	b = le.AppendUint32(b, uint32(len(mb)))
	b = append(b, mb...)
	return le.AppendUint32(b, crc(b))
}

func decodeSnapshot(b []byte) (string, *manifest, error) {
	if len(b) < 8+4+2+4+4 || [8]byte(b[:8]) != magicSnap {
		return "", nil, fmt.Errorf("snapshot: bad header: %w", ErrCorrupt)
	}
	if crc(b[:len(b)-4]) != le.Uint32(b[len(b)-4:]) {
		return "", nil, fmt.Errorf("snapshot: checksum mismatch: %w", ErrCorrupt)
	}
	d := &decoder{b: b[8 : len(b)-4]}
	version := d.u32()
	name := string(d.take(int(d.u16())))
	mb := d.take(int(d.u32()))
	if d.err != nil || len(d.b) != 0 {
		return "", nil, fmt.Errorf("snapshot: malformed: %w", ErrCorrupt)
	}
	m, err := decodeManifest(mb)
	if err != nil {
		return "", nil, fmt.Errorf("snapshot %q: %w", name, err)
	}
	if m.version != version {
		return "", nil, fmt.Errorf("snapshot %q: version mismatch: %w", name, ErrCorrupt)
	}
	return name, m, nil
}

// snapFileName maps an arbitrary snapshot name to a portable file name
// (hex, so case-insensitive file systems and reserved characters are no issue).
func snapFileName(name string) string { return fmt.Sprintf("%x.snap", name) }

func validSnapName(name string) error {
	if name == "" || len(name) > maxSnapName || strings.ContainsRune(name, 0) {
		return fmt.Errorf("snapshot name %q: %w", name, ErrInvalidName)
	}
	return nil
}

// Event block (in event files):
//
//	u32 crc32c(bytes [4:end of payload]), u8 codec, [3]0, u32 count, u32 rawLen,
//	u32 storedLen, f64 minT, f64 maxT, payload
//
// The raw payload is count x (f64 simTime, u32 len, bytes).
type eventBlockHead struct {
	codec          uint8
	count          uint32
	rawLen, stored uint32
	minT, maxT     float64
}

func appendEventBlock(b []byte, h eventBlockHead, payload []byte) []byte {
	start := len(b)
	b = le.AppendUint32(b, 0)
	b = append(b, h.codec, 0, 0, 0)
	b = le.AppendUint32(b, h.count)
	b = le.AppendUint32(b, h.rawLen)
	b = le.AppendUint32(b, uint32(len(payload)))
	b = le.AppendUint64(b, math.Float64bits(h.minT))
	b = le.AppendUint64(b, math.Float64bits(h.maxT))
	b = append(b, payload...)
	le.PutUint32(b[start:], crc(b[start+4:]))
	return b
}

func parseEventBlockHead(b []byte) (eventBlockHead, error) {
	if len(b) < eventBlockHeader {
		return eventBlockHead{}, fmt.Errorf("event block: short: %w", ErrCorrupt)
	}
	h := eventBlockHead{
		codec: b[4], count: le.Uint32(b[8:12]), rawLen: le.Uint32(b[12:16]), stored: le.Uint32(b[16:20]),
		minT: math.Float64frombits(le.Uint64(b[20:28])), maxT: math.Float64frombits(le.Uint64(b[28:36])),
	}
	if h.codec > maxCodec || b[5] != 0 || b[6] != 0 || b[7] != 0 || h.rawLen > maxRawLen || h.stored > maxRawLen {
		return h, fmt.Errorf("event block: bad header: %w", ErrCorrupt)
	}
	return h, nil
}

// decodeEvents splits a raw event payload into events.
func decodeEvents(raw []byte, count uint32, fn func(t float64, payload []byte) bool) error {
	d := &decoder{b: raw}
	for range count {
		t := d.f64()
		p := d.take(int(d.u32()))
		if d.err != nil {
			return fmt.Errorf("event payload: %w", d.err)
		}
		if !fn(t, p) {
			return nil
		}
	}
	if len(d.b) != 0 {
		return fmt.Errorf("event payload: trailing bytes: %w", ErrCorrupt)
	}
	return nil
}
