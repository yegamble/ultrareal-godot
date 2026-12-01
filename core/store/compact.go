package store

import (
	"fmt"
	"maps"
	"os"
	"slices"
	"time"

	"ultrareal/core/world"
)

// CompactStats describes one Compact call.
type CompactStats struct {
	FilesIn, FilesOut int
	BytesIn, BytesOut int64
	Duration          time.Duration
	DroppedCorrupt    []RecordRef // corrupt records that could not be carried over
}

// Compaction policy: rewrite the sealed files when at least this fraction of
// their bytes is reclaimable, or when there are more than compactMaxFiles
// and merging would at least halve their number.
const (
	compactMinGarbage = 0.25
	compactMaxFiles   = 8
)

// Compact reclaims space held by overwritten and deleted records. It never
// runs implicitly: Commit cost stays proportional to the changes, and the
// integrator calls Compact at a convenient moment (e.g. on a loading screen
// or a background goroutine). Readers are not blocked; writers wait.
//
// It rewrites the live records of all sealed (non-append) data files into
// new files ordered by chunk, dropping dead records and tombstones (the
// sealed files are the oldest, so nothing older can be resurrected), then
// commits the new file set. Files still referenced by snapshots are kept.
func (s *Store) Compact() (CompactStats, error) {
	return s.compact(false)
}

func (s *Store) compact(force bool) (CompactStats, error) {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return CompactStats{}, ErrClosed
	}
	start := time.Now()
	m := s.cur.m
	sealed := m.files
	if m.appendFile != 0 {
		sealed = sealed[:len(sealed)-1]
	}
	if len(sealed) == 0 {
		return CompactStats{}, nil
	}
	inRange := map[uint32]bool{}
	var total, freed int64
	for _, f := range sealed {
		inRange[f.id] = true
		total += int64(f.length)
		if s.snapRefs[f.id] == 0 {
			freed += int64(f.length)
		}
	}
	type liveRec struct {
		c world.ChunkCoord
		l loc
	}
	var live []liveRec
	var liveBytes int64
	for k, l := range s.cur.index.recs {
		if inRange[l.file] {
			live = append(live, liveRec{k.c, l})
			liveBytes += int64(l.size)
		}
	}
	freed -= liveBytes
	// Many small files are merged even with little garbage, but only if
	// that actually reduces the file count (a large world is split into
	// RollSize outputs anyway).
	outputs := int(liveBytes/s.opts.RollSize) + 1
	manySmall := len(sealed) > compactMaxFiles && len(sealed) > 2*outputs
	if !force && float64(freed) < compactMinGarbage*float64(total) && !manySmall {
		return CompactStats{}, nil
	}
	if !force && freed <= 0 {
		return CompactStats{}, nil
	}
	slices.SortFunc(live, func(a, b liveRec) int {
		if c := cmpChunk(a.c, b.c); c != 0 {
			return c
		}
		return int(a.l.kind) - int(b.l.kind)
	})

	next := m.clone()
	next.seq++
	type out struct {
		id      uint32
		f       file
		entries []indexEntry
		length  uint64
	}
	var outs []*out
	st := CompactStats{FilesIn: len(sealed), BytesIn: total}
	cleanup := func() {
		for _, o := range outs {
			o.f.Close()
			_ = s.fs.Remove(s.dataPath(o.id))
		}
	}
	var buf []byte
	var cur *out
	flush := func() error {
		t := &trailer{seq: next.seq, recordsStart: fileHeaderSize, flags: trlFullIndex, entries: cur.entries}
		buf = appendTrailer(buf, t, uint64(len(buf)))
		if _, err := cur.f.WriteAt(buf, 0); err != nil {
			return err
		}
		if err := cur.f.Sync(); err != nil {
			return err
		}
		cur.length = uint64(len(buf))
		st.BytesOut += int64(len(buf))
		cur = nil
		return nil
	}
	for _, r := range live {
		if cur == nil {
			id := next.nextFileID
			next.nextFileID++
			f, err := s.fs.OpenFile(s.dataPath(id), os.O_RDWR|os.O_CREATE|os.O_TRUNC)
			if err != nil {
				cleanup()
				return st, fmt.Errorf("store: compact: %w", err)
			}
			cur = &out{id: id, f: f}
			outs = append(outs, cur)
			buf = appendFileHeader(buf[:0], magicData, s.opts.formatVersion, id)
		}
		// Records are copied verbatim (no recompression) after verifying
		// them. A corrupt record cannot be carried over; it is dropped
		// (its chunk falls back to generated content) and reported.
		n := int(r.l.size)
		off := len(buf)
		buf = append(buf, make([]byte, n)...)
		if err := readFull(s.cur.files[r.l.file], buf[off:], int64(r.l.off)); err != nil {
			cleanup()
			return st, fmt.Errorf("store: compact: read file %d: %w", r.l.file, err)
		}
		h, _, err := parseRecordHeader(buf[off:])
		if r.l.bad || err != nil || !checkRecord(buf[off:]) || h.size() != n || h.op != opPut || h.c != r.c || Kind(h.kind) != r.l.kind {
			buf = buf[:off]
			st.DroppedCorrupt = append(st.DroppedCorrupt, RecordRef{r.c, r.l.kind})
			continue
		}
		cur.entries = append(cur.entries, indexEntry{recordHeader: h, off: uint64(off)})
		if int64(len(buf)) >= s.opts.RollSize {
			if err := flush(); err != nil {
				cleanup()
				return st, fmt.Errorf("store: compact: %w", err)
			}
		}
	}
	if cur != nil {
		if err := flush(); err != nil {
			cleanup()
			return st, fmt.Errorf("store: compact: %w", err)
		}
	}
	if len(outs) > 0 {
		if err := s.fs.SyncDir(s.root + "/" + dataSub); err != nil {
			cleanup()
			return st, fmt.Errorf("store: compact: %w", err)
		}
	}
	files := make([]fileRef, 0, len(outs)+1)
	for _, o := range outs {
		files = append(files, fileRef{id: o.id, length: o.length})
	}
	next.files = append(files, next.files[len(sealed):]...)
	var cs Stats
	res, err := s.writeData(next, &cs, nil, false)
	if err != nil {
		cleanup()
		s.mu.Lock()
		s.cur.m.nextFileID = next.nextFileID
		s.cur.m.appendFile = 0
		s.mu.Unlock()
		return st, fmt.Errorf("store: compact: %w", err)
	}
	s.mu.Lock()
	for _, o := range outs {
		s.cur.files[o.id] = o.f
		for _, e := range o.entries {
			s.cur.index.apply(o.id, e)
		}
	}
	for _, r := range st.DroppedCorrupt {
		s.cur.index.apply(0, indexEntry{recordHeader: recordHeader{op: opDelete, c: r.Chunk, kind: uint8(r.Kind)}})
	}
	for id := range inRange {
		if f, ok := s.cur.files[id]; ok {
			f.Close()
			delete(s.cur.files, id)
		}
	}
	s.install(next, res)
	s.gc()
	s.mu.Unlock()
	st.FilesOut = len(outs)
	st.Duration = time.Since(start)
	return st, nil
}

// Verify reads every committed record and checks its checksum and encoding.
// It returns the records that failed; the rest of the world is intact.
func (s *Store) Verify() ([]CorruptRecord, error) {
	s.mu.RLock()
	if s.closed {
		s.mu.RUnlock()
		return nil, ErrClosed
	}
	coords := slices.SortedFunc(maps.Keys(s.cur.index.chunks), cmpChunk)
	s.mu.RUnlock()
	var bad []CorruptRecord
	for _, c := range coords {
		s.mu.RLock()
		for _, k := range s.cur.index.kinds(c) {
			l, _ := s.cur.index.lookup(c, k)
			if _, err := s.readRecord(s.cur, l, c); err != nil {
				bad = append(bad, CorruptRecord{RecordRef{c, l.kind}, err})
			}
		}
		s.mu.RUnlock()
	}
	return bad, nil
}
