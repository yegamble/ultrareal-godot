package store

import (
	"fmt"
	"math"
	"os"
	"runtime"
	"slices"
	"sync"
	"time"

	"ultrareal/core/world"
)

// Commit makes all pending changes durable atomically. Cost is proportional
// to the size of the changes: records are appended to the current append
// file, followed by a trailer holding their index and the manifest, and the
// file is fsynced once (twice more only when a new file is started or
// events are written). After Commit returns nil, a crash leaves exactly the
// committed state; a crash during Commit leaves the previous one. On error
// the pending changes are kept and Commit may be retried.
func (s *Store) Commit() (Stats, error) {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return Stats{}, ErrClosed
	}
	if !s.hasPending() {
		return Stats{Seq: s.cur.m.seq}, nil
	}
	start := time.Now()
	var st Stats
	next := s.cur.m.clone()
	next.seq++
	for k, p := range s.pMeta {
		if p.del {
			delete(next.meta, k)
		} else {
			next.meta[k] = p.v
		}
	}
	if s.pReset {
		next.files, next.appendFile = nil, 0
		next.events, next.eventAppendFile = nil, 0
	}
	if len(s.pEvents) > 0 {
		if err := s.writeEvents(next, &st); err != nil {
			s.mu.Lock()
			s.cur.m.nextFileID = next.nextFileID
			s.cur.m.eventAppendFile = 0 // never append to a file whose write failed
			s.mu.Unlock()
			return st, fmt.Errorf("store: commit: events: %w", err)
		}
	}
	res, err := s.writeData(next, &st, s.pendingEntries(), s.pReset)
	if err != nil {
		s.mu.Lock()
		s.cur.m.nextFileID = next.nextFileID
		s.cur.m.appendFile = 0
		s.mu.Unlock()
		return st, fmt.Errorf("store: commit: %w", err)
	}
	s.mu.Lock()
	s.install(next, res)
	s.resetPending()
	if res.dropped {
		s.gc()
	}
	s.mu.Unlock()
	st.Seq = next.seq
	st.Duration = time.Since(start)
	return st, nil
}

// pendingOps lists the pending record operations in file order: chunk
// tombstones first, then per-key operations, each sorted.
type pendingRec struct {
	op   uint8
	c    world.ChunkCoord
	kind Kind
	data []byte
}

func (s *Store) pendingEntries() []pendingRec {
	out := make([]pendingRec, 0, len(s.pChunkDel)+len(s.pending))
	for c := range s.pChunkDel {
		out = append(out, pendingRec{op: opDelChunk, c: c})
	}
	slices.SortFunc(out, func(a, b pendingRec) int { return cmpChunk(a.c, b.c) })
	n := len(out)
	for k, p := range s.pending {
		r := pendingRec{op: opPut, c: k.c, kind: k.kind, data: p.data}
		if p.del {
			r.op = opDelete
		}
		out = append(out, r)
	}
	slices.SortFunc(out[n:], func(a, b pendingRec) int {
		if c := cmpChunk(a.c, b.c); c != 0 {
			return c
		}
		return int(a.kind) - int(b.kind)
	})
	return out
}

// writeResult describes a successful data write, to be installed in memory.
type writeResult struct {
	id          uint32
	newFile     file // non-nil when a new append file was created
	entries     []indexEntry
	trailer     uint64
	sealed      bool
	dropped     bool // files left the current state (reset): run gc
	resetIndex  bool
	sealedIndex bool
}

// encodePayload picks the codec for a payload. Compressed output is kept
// only if it saves at least 1/16 of the size; otherwise decoding would
// cost time for no meaningful gain.
func (s *Store) encodePayload(data, scratch []byte) (uint8, []byte) {
	if s.opts.Compression == CompressNone || len(data) < s.opts.CompressMinSize {
		return codecRaw, data
	}
	out := s.enc.EncodeAll(data, scratch[:0])
	if len(out) > len(data)-len(data)/16 {
		return codecRaw, data
	}
	return codecZstd, out
}

// parallelMinBytes is the amount of compressible payload above which a
// commit compresses on several goroutines.
const parallelMinBytes = 256 << 10

// encodeAll picks codec and payload for every put. Large commits (bulk
// loads, big saves) compress in parallel on up to GOMAXPROCS goroutines,
// all started and joined here.
func (s *Store) encodeAll(recs []pendingRec) ([]uint8, [][]byte) {
	codecs := make([]uint8, len(recs))
	payloads := make([][]byte, len(recs))
	total := 0
	for _, r := range recs {
		total += len(r.data)
	}
	encodeRange := func(lo, hi int) {
		// Compressed payloads are appended to a per-goroutine arena; slices
		// into an outgrown backing array stay valid.
		var arena []byte
		for i := lo; i < hi; i++ {
			d := recs[i].data
			if recs[i].op != opPut {
				continue
			}
			codecs[i], payloads[i] = codecRaw, d
			if s.opts.Compression == CompressNone || len(d) < s.opts.CompressMinSize {
				continue
			}
			start := len(arena)
			arena = s.enc.EncodeAll(d, arena)
			if len(arena)-start > len(d)-len(d)/16 {
				arena = arena[:start] // not worth it: store raw
				continue
			}
			codecs[i], payloads[i] = codecZstd, arena[start:len(arena):len(arena)]
		}
	}
	workers := min(runtime.GOMAXPROCS(0), 8, len(recs)/8)
	if total < parallelMinBytes || workers < 2 {
		encodeRange(0, len(recs))
		return codecs, payloads
	}
	var wg sync.WaitGroup
	per := (len(recs) + workers - 1) / workers
	for lo := 0; lo < len(recs); lo += per {
		wg.Go(func() { encodeRange(lo, min(lo+per, len(recs))) })
	}
	wg.Wait()
	return codecs, payloads
}

// writeData appends recs plus a commit trailer carrying next to the append
// file (or a new file) and fsyncs it. next is updated with the new file
// lengths. Nothing in memory is changed besides next.
func (s *Store) writeData(next *manifest, st *Stats, recs []pendingRec, reset bool) (writeResult, error) {
	res := writeResult{dropped: reset, resetIndex: reset}
	newFile := next.appendFile == 0
	var base uint64 // file offset of buf[0]
	buf := s.wbuf[:0]
	if newFile {
		res.id = next.nextFileID
		next.nextFileID++
		buf = appendFileHeader(buf, magicData, s.opts.formatVersion, res.id)
		next.files = append(next.files, fileRef{id: res.id})
	} else {
		res.id = next.appendFile
		base = next.files[len(next.files)-1].length
	}
	recordsStart := base + uint64(len(buf))
	codecs, payloads := s.encodeAll(recs)
	res.entries = make([]indexEntry, 0, len(recs))
	for i, r := range recs {
		e := indexEntry{c: r.c, op: r.op, kind: uint8(r.kind), off: base + uint64(len(buf))}
		var payload []byte
		if r.op == opPut {
			e.codec, payload = codecs[i], payloads[i]
			e.rawLen, e.stored = uint32(len(r.data)), uint32(len(payload))
			st.RawBytes += int64(len(r.data))
		}
		buf = appendRecord(buf, recordHeader{op: e.op, kind: e.kind, codec: e.codec, c: e.c, rawLen: e.rawLen}, payload)
		res.entries = append(res.entries, e)
	}
	st.Records = len(recs)
	trailerStart := base + uint64(len(buf))
	res.trailer = trailerStart
	res.sealed = trailerStart >= uint64(s.opts.RollSize)
	t := &trailer{seq: next.seq, recordsStart: recordsStart, flags: trlHasManifest, entries: res.entries}
	switch {
	case newFile:
		t.flags |= trlFullIndex
	case res.sealed:
		// Seal: write the deduplicated index of the whole file so later
		// opens read one trailer instead of walking the chain.
		t.flags |= trlFullIndex
		t.prev = s.cur.lastTrailer
		full := &view{appendIdx: cloneMap(s.cur.appendIdx), appendDel: cloneMap(s.cur.appendDel)}
		for _, e := range res.entries {
			full.trackAppend(e)
		}
		t.entries = full.fullIndex()
		res.sealedIndex = true
	default:
		t.prev = s.cur.lastTrailer
	}
	if res.sealed {
		next.appendFile = 0
	} else {
		next.appendFile = res.id
	}
	carrier := &next.files[len(next.files)-1]
	carrier.length = 0 // the reader resolves the carrier length to the trailer end
	t.manifest = next.encode()
	buf = appendTrailer(buf, t, trailerStart)
	carrier.length = base + uint64(len(buf))
	if cap(buf) <= 64<<20 {
		s.wbuf = buf
	}

	var f file
	if newFile {
		var err error
		f, err = s.fs.OpenFile(s.dataPath(res.id), os.O_RDWR|os.O_CREATE|os.O_TRUNC)
		if err != nil {
			return res, err
		}
	} else {
		f = s.cur.files[res.id]
	}
	fail := func(err error) (writeResult, error) {
		if newFile {
			f.Close()
			_ = s.fs.Remove(s.dataPath(res.id))
		}
		return res, err
	}
	if _, err := f.WriteAt(buf, int64(base)); err != nil {
		return fail(err)
	}
	st.BytesWritten += int64(len(buf))
	if err := f.Sync(); err != nil {
		return fail(err)
	}
	st.Syncs++
	if newFile {
		if err := s.fs.SyncDir(s.root + "/" + dataSub); err != nil {
			return fail(err)
		}
		st.Syncs++
		res.newFile = f
	}
	return res, nil
}

func cloneMap[K comparable, V any](m map[K]V) map[K]V {
	out := make(map[K]V, len(m))
	for k, v := range m {
		out[k] = v
	}
	return out
}

// install applies a successful write to the in-memory state. Caller holds s.mu.
func (s *Store) install(next *manifest, res writeResult) {
	v := s.cur
	if res.resetIndex {
		v.index = map[world.ChunkCoord][]loc{}
		v.close()
	}
	if res.newFile != nil {
		v.files[res.id] = res.newFile
		v.appendIdx = map[recKey]indexEntry{}
		v.appendDel = map[world.ChunkCoord]indexEntry{}
	}
	for _, e := range res.entries {
		applyEntry(v.index, res.id, e)
		if !res.sealed {
			v.trackAppend(e)
		}
	}
	if res.sealed {
		v.appendIdx = map[recKey]indexEntry{}
		v.appendDel = map[world.ChunkCoord]indexEntry{}
	}
	v.lastTrailer = res.trailer
	v.m = next
}

// writeEvents appends the pending events as one block to the event append
// file (or a new one) and fsyncs it; next is updated.
func (s *Store) writeEvents(next *manifest, st *Stats) error {
	var raw []byte
	minT, maxT := math.Inf(1), math.Inf(-1)
	for _, e := range s.pEvents {
		raw = le.AppendUint64(raw, math.Float64bits(e.SimTime))
		raw = le.AppendUint32(raw, uint32(len(e.Payload)))
		raw = append(raw, e.Payload...)
		minT, maxT = min(minT, e.SimTime), max(maxT, e.SimTime)
	}
	codec, payload := s.encodePayload(raw, nil)
	newFile := next.eventAppendFile == 0 || next.events[len(next.events)-1].length >= uint64(s.opts.RollSize)
	var buf []byte
	if newFile {
		id := next.nextFileID
		next.nextFileID++
		buf = appendFileHeader(buf, magicEvent, s.opts.formatVersion, id)
		next.events = append(next.events, eventFileRef{fileRef: fileRef{id: id, length: 0}, minT: math.Inf(1), maxT: math.Inf(-1)})
		next.eventAppendFile = id
	}
	ref := &next.events[len(next.events)-1]
	buf = appendEventBlock(buf, eventBlockHead{codec: codec, count: uint32(len(s.pEvents)), rawLen: uint32(len(raw)), minT: minT, maxT: maxT}, payload)
	flag := os.O_RDWR
	if newFile {
		flag |= os.O_CREATE | os.O_TRUNC
	}
	f, err := s.fs.OpenFile(s.eventPath(ref.id), flag)
	if err != nil {
		return err
	}
	defer f.Close()
	if _, err := f.WriteAt(buf, int64(ref.length)); err != nil {
		return err
	}
	if err := f.Sync(); err != nil {
		return err
	}
	st.Syncs++
	if newFile {
		if err := s.fs.SyncDir(s.root + "/" + eventSub); err != nil {
			return err
		}
		st.Syncs++
	}
	st.BytesWritten += int64(len(buf))
	st.Events = len(s.pEvents)
	ref.length += uint64(len(buf))
	ref.minT, ref.maxT = min(ref.minT, minT), max(ref.maxT, maxT)
	ref.count += uint64(len(s.pEvents))
	return nil
}
