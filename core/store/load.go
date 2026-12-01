package store

import (
	"bytes"
	"fmt"
	"os"
	"slices"
	"strconv"
	"strings"

	"ultrareal/core/world"
)

// listIDs returns the ids of files named %010d<ext> in dir, ascending, and
// the names of other entries (leftovers such as temporary files).
func (s *Store) listIDs(dir, ext string) (ids []uint32, other []string, err error) {
	names, err := s.fs.ReadDir(dir)
	if err != nil {
		return nil, nil, err
	}
	for _, n := range names {
		base, ok := strings.CutSuffix(n, ext)
		id, perr := strconv.ParseUint(base, 10, 32)
		if !ok || perr != nil || len(base) != fileIDBase || id == 0 {
			other = append(other, n)
			continue
		}
		ids = append(ids, uint32(id))
	}
	slices.Sort(ids)
	return ids, other, nil
}

// findLatestManifest locates the newest durable commit. Only the append file
// receives commit trailers and a new append file always gets the highest id
// so far, so the newest commit is the last manifest-bearing trailer of the
// highest-numbered data file that has one. A torn tail (crash mid-commit) is
// skipped by scanning backwards for the previous valid trailer.
func (s *Store) findLatestManifest() (*manifest, error) {
	dataIDs, _, err := s.listIDs(s.root+"/"+dataSub, dataExt)
	if err != nil {
		return nil, err
	}
	evIDs, _, err := s.listIDs(s.root+"/"+eventSub, eventExt)
	if err != nil {
		return nil, err
	}
	maxID := uint32(0)
	if n := len(dataIDs); n > 0 {
		maxID = dataIDs[n-1]
	}
	if n := len(evIDs); n > 0 {
		maxID = max(maxID, evIDs[n-1])
	}
	var m *manifest
	for i := len(dataIDs) - 1; i >= 0 && m == nil; i-- {
		m, err = s.lastManifestIn(dataIDs[i])
		if err != nil {
			return nil, err
		}
	}
	if m == nil {
		m = &manifest{version: s.opts.formatVersion, nextFileID: 1, meta: map[string][]byte{}}
	}
	m.nextFileID = max(m.nextFileID, maxID+1)
	return m, nil
}

// lastManifestIn returns the newest valid manifest stored in data file id,
// or nil if it has none. The manifest's own (carrier) file length is
// resolved to the end of the trailer holding it.
func (s *Store) lastManifestIn(id uint32) (*manifest, error) {
	f, err := s.fs.OpenFile(s.dataPath(id), os.O_RDONLY)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	size, err := f.Size()
	if err != nil {
		return nil, err
	}
	if size < fileHeaderSize+footerSize {
		return nil, nil
	}
	hdr := make([]byte, fileHeaderSize)
	if err := readFull(f, hdr, 0); err != nil {
		return nil, err
	}
	version, hid, err := parseFileHeader(hdr, magicData)
	if err != nil || hid != id {
		s.note("data file %d: unreadable header, ignored", id)
		return nil, nil
	}
	if version > s.opts.formatVersion {
		return nil, fmt.Errorf("data file %d has format %d, this build supports %d: %w", id, version, s.opts.formatVersion, ErrFormatTooNew)
	}
	// Fast path: the tail is a complete trailer.
	if t, err := readTrailerAt(f, uint64(size)); err == nil {
		if t.flags&trlHasManifest == 0 {
			return nil, nil // a compaction output; it never carries commits
		}
		if m, err := s.carrierManifest(t, id); err == nil {
			return m, nil
		}
	}
	// Slow path: torn or corrupt tail. Scan backwards for a valid trailer.
	b := make([]byte, size)
	if err := readFull(f, b, 0); err != nil {
		return nil, err
	}
	for hi := len(b); ; {
		p := bytes.LastIndex(b[:hi], magicFoot[:])
		if p < 0 {
			return nil, nil
		}
		hi = p
		end := p + len(magicFoot)
		if end < footerSize {
			continue
		}
		start, _, ok := parseFooter(b[end-footerSize : end])
		if !ok || start >= uint64(end) || start < fileHeaderSize {
			continue
		}
		t, err := parseTrailer(b[start:end], start)
		if err != nil || t.flags&trlHasManifest == 0 {
			continue
		}
		m, err := s.carrierManifest(t, id)
		if err != nil {
			continue
		}
		s.recovery.TornTailBytes += size - int64(end)
		s.note("data file %d: discarded %d bytes after the last valid commit", id, size-int64(end))
		return m, nil
	}
}

func (s *Store) carrierManifest(t *trailer, id uint32) (*manifest, error) {
	m, err := decodeManifest(t.manifest)
	if err != nil {
		return nil, err
	}
	n := len(m.files)
	if n == 0 || m.files[n-1].id != id || m.files[n-1].length != 0 {
		return nil, fmt.Errorf("manifest in file %d does not describe its carrier: %w", id, ErrCorrupt)
	}
	m.files[n-1].length = t.end
	return m, nil
}

// readTrailerAt reads the trailer whose footer ends at end.
func readTrailerAt(f file, end uint64) (*trailer, error) {
	if end < fileHeaderSize+footerSize {
		return nil, fmt.Errorf("no trailer before %d: %w", end, ErrCorrupt)
	}
	foot := make([]byte, footerSize)
	if err := readFull(f, foot, int64(end-footerSize)); err != nil {
		return nil, err
	}
	start, _, ok := parseFooter(foot)
	if !ok || start < fileHeaderSize || start >= end || end-start > maxTrailerBody {
		return nil, fmt.Errorf("bad footer before %d: %w", end, ErrCorrupt)
	}
	b := make([]byte, end-start)
	if err := readFull(f, b, int64(start)); err != nil {
		return nil, err
	}
	return parseTrailer(b, start)
}

func (s *Store) note(format string, args ...any) {
	s.recovery.Notes = append(s.recovery.Notes, fmt.Sprintf(format, args...))
}

// loadSnapshots reads every snapshot manifest. If one is unreadable, garbage
// collection is disabled for this session so no file it may need is deleted.
func (s *Store) loadSnapshots() error {
	dir := s.root + "/" + snapSub
	names, err := s.fs.ReadDir(dir)
	if err != nil {
		return err
	}
	for _, n := range names {
		if !strings.HasSuffix(n, ".snap") {
			if strings.HasSuffix(n, ".tmp") {
				_ = s.fs.Remove(dir + "/" + n)
			}
			continue
		}
		b, err := readAll(s.fs, dir+"/"+n)
		if err != nil {
			return err
		}
		name, m, err := decodeSnapshot(b)
		if err == nil && snapFileName(name) != n {
			err = fmt.Errorf("snapshot file name does not match %q: %w", name, ErrCorrupt)
		}
		if err == nil && m.version != s.opts.formatVersion {
			err = fmt.Errorf("snapshot %q has format %d: %w", name, m.version, ErrCorrupt)
		}
		if err != nil {
			s.gcUnsafe = true
			s.note("snapshot %s unreadable (%v); garbage collection disabled", n, err)
			continue
		}
		s.addSnapshot(name, m)
	}
	return nil
}

func (s *Store) addSnapshot(name string, m *manifest) {
	if old, ok := s.snaps[name]; ok {
		s.refSnap(old, -1)
	}
	s.snaps[name] = m
	s.refSnap(m, 1)
}

func (s *Store) refSnap(m *manifest, d int) {
	for _, f := range m.files {
		s.snapRefs[f.id] += d
		if s.snapRefs[f.id] <= 0 {
			delete(s.snapRefs, f.id)
		}
	}
	for _, e := range m.events {
		s.snapRefs[e.id] += d
		if s.snapRefs[e.id] <= 0 {
			delete(s.snapRefs, e.id)
		}
	}
}

// loadView opens the files of m and builds the record index. With writer
// set, the append file is opened read-write and its bookkeeping is built.
func (s *Store) loadView(m *manifest, writer bool) (*view, error) {
	v := &view{
		m: m, index: map[world.ChunkCoord][]loc{}, files: map[uint32]file{},
		appendIdx: map[recKey]indexEntry{}, appendDel: map[world.ChunkCoord]indexEntry{},
	}
	for _, fr := range m.files {
		flag := os.O_RDONLY
		if writer && fr.id == m.appendFile {
			flag = os.O_RDWR
		}
		f, err := s.fs.OpenFile(s.dataPath(fr.id), flag)
		if err != nil {
			v.close()
			return nil, fmt.Errorf("referenced data file %d: %w (%w)", fr.id, err, ErrCorrupt)
		}
		v.files[fr.id] = f
		entries, last, err := s.fileEntries(f, fr)
		if err != nil {
			v.close()
			return nil, fmt.Errorf("data file %d: %w", fr.id, err)
		}
		isAppend := writer && fr.id == m.appendFile
		for _, e := range entries {
			applyEntry(v.index, fr.id, e)
			if isAppend {
				v.trackAppend(e)
			}
		}
		if isAppend {
			v.lastTrailer = last
		}
	}
	return v, nil
}

func (v *view) close() {
	for _, f := range v.files {
		f.Close()
	}
	v.files = map[uint32]file{}
}

// trackAppend maintains the newest entry per key of the append file, used to
// write a full index when the file is sealed.
func (v *view) trackAppend(e indexEntry) {
	if e.op == opDelChunk {
		for k := range v.appendIdx {
			if k.c == e.c {
				delete(v.appendIdx, k)
			}
		}
		v.appendDel[e.c] = e
		return
	}
	v.appendIdx[recKey{e.c, Kind(e.kind)}] = e
}

// fullIndex returns the deduplicated index of the append file: chunk
// tombstones first (they are older than any surviving entry of their chunk),
// then per-key entries, each group sorted.
func (v *view) fullIndex() []indexEntry {
	out := make([]indexEntry, 0, len(v.appendDel)+len(v.appendIdx))
	for _, e := range v.appendDel {
		out = append(out, e)
	}
	slices.SortFunc(out, func(a, b indexEntry) int { return cmpChunk(a.c, b.c) })
	n := len(out)
	for _, e := range v.appendIdx {
		out = append(out, e)
	}
	slices.SortFunc(out[n:], cmpEntry)
	return out
}

func cmpEntry(a, b indexEntry) int {
	if c := cmpChunk(a.c, b.c); c != 0 {
		return c
	}
	return int(a.kind) - int(b.kind)
}

// applyEntry applies one index entry of file id to an index.
func applyEntry(index map[world.ChunkCoord][]loc, id uint32, e indexEntry) {
	switch e.op {
	case opDelChunk:
		delete(index, e.c)
	case opDelete:
		ls := index[e.c]
		for i, l := range ls {
			if l.kind == Kind(e.kind) {
				ls = slices.Delete(ls, i, i+1)
				break
			}
		}
		if len(ls) == 0 {
			delete(index, e.c)
		} else {
			index[e.c] = ls
		}
	case opPut:
		nl := loc{off: e.off, file: id, stored: e.stored, raw: e.rawLen, kind: Kind(e.kind), codec: e.codec, bad: e.bad}
		ls := index[e.c]
		for i, l := range ls {
			if l.kind == nl.kind {
				ls[i] = nl
				return
			}
		}
		index[e.c] = append(ls, nl)
	}
}

// fileEntries returns the index entries of the committed prefix of a data
// file in write order, following the trailer chain backwards from the end.
// If the chain is damaged it falls back to scanning the records.
func (s *Store) fileEntries(f file, fr fileRef) ([]indexEntry, uint64, error) {
	hdr := make([]byte, fileHeaderSize)
	if err := readFull(f, hdr, 0); err != nil {
		return nil, 0, err
	}
	version, id, err := parseFileHeader(hdr, magicData)
	if err != nil || id != fr.id {
		return nil, 0, fmt.Errorf("bad header (id %d): %w", id, ErrCorrupt)
	}
	if version != s.opts.formatVersion {
		return nil, 0, fmt.Errorf("format %d, expected %d: %w", version, s.opts.formatVersion, ErrCorrupt)
	}
	var chain []*trailer
	end := fr.length
	ok := true
	for {
		t, err := readTrailerAt(f, end)
		if err != nil || (len(chain) > 0 && chain[len(chain)-1].prev != t.start) {
			ok = false
			break
		}
		chain = append(chain, t)
		if t.flags&trlFullIndex != 0 || t.recordsStart == fileHeaderSize {
			break
		}
		if t.prev == 0 {
			ok = false
			break
		}
		end = t.recordsStart
	}
	for _, t := range chain {
		for _, e := range t.entries {
			if !entryInBounds(e, t.start) {
				ok = false
			}
		}
	}
	if ok {
		var out []indexEntry
		for i := len(chain) - 1; i >= 0; i-- {
			out = append(out, chain[i].entries...)
		}
		return out, chain[0].start, nil
	}
	s.recovery.FallbackScans++
	s.note("data file %d: trailer chain damaged, re-indexing by scan", fr.id)
	b := make([]byte, fr.length)
	if err := readFull(f, b, 0); err != nil {
		return nil, 0, err
	}
	entries, regions, lastTrailer := scanRecords(b)
	s.recovery.CorruptRegions += regions
	for _, e := range entries {
		if e.bad {
			s.recovery.CorruptRecords = append(s.recovery.CorruptRecords, RecordRef{e.c, Kind(e.kind)})
		}
	}
	return entries, lastTrailer, nil
}

// entryInBounds checks that an index entry describes a plausible record
// located before the trailer that lists it.
func entryInBounds(e indexEntry, trailerStart uint64) bool {
	if e.op != opPut && (e.stored != 0 || e.rawLen != 0) {
		return false
	}
	if e.rawLen > maxRawLen || (e.codec == codecRaw && e.rawLen != e.stored) {
		return false
	}
	return e.off >= fileHeaderSize && e.off+recordHeaderSize+uint64(e.stored) <= trailerStart
}

// scanRecords walks a data file image record by record, skipping trailers.
// Records whose checksum fails but whose header is plausible are returned
// with bad set (puts only). Unparseable regions are skipped by searching
// for the next valid record or trailer; their count is returned.
func scanRecords(b []byte) (entries []indexEntry, badRegions int, lastTrailer uint64) {
	pos := fileHeaderSize
	inBad := false
	for pos < len(b) {
		if n, ok := trailerAt(b, pos); ok {
			lastTrailer = uint64(pos)
			pos += n
			inBad = false
			continue
		}
		h, err := parseRecordHeader(b[pos:])
		if err == nil && pos+recordHeaderSize+int(h.stored) <= len(b) {
			n := recordHeaderSize + int(h.stored)
			good := checkRecord(b[pos : pos+n])
			if good || h.op == opPut {
				// A bad put is kept (as corrupt) only if the header is
				// plausible; a bad tombstone is dropped.
				if good || !inBad {
					entries = append(entries, indexEntry{c: h.c, op: h.op, kind: h.kind, codec: h.codec,
						rawLen: h.rawLen, stored: h.stored, off: uint64(pos), bad: !good})
				}
				pos += n
				inBad = false
				continue
			}
		}
		if !inBad {
			badRegions++
			inBad = true
		}
		pos++
		// Resynchronize: advance to the next position holding a valid record or trailer.
		for pos < len(b) {
			if _, ok := trailerAt(b, pos); ok {
				break
			}
			if h, err := parseRecordHeader(b[pos:]); err == nil && pos+recordHeaderSize+int(h.stored) <= len(b) &&
				checkRecord(b[pos:pos+recordHeaderSize+int(h.stored)]) {
				break
			}
			pos++
		}
	}
	return entries, badRegions, lastTrailer
}

// trailerAt reports whether a complete valid trailer starts at pos, and its length.
func trailerAt(b []byte, pos int) (int, bool) {
	if pos+trailerHeadSize > len(b) || [4]byte(b[pos:pos+4]) != tagTrailer {
		return 0, false
	}
	n := trailerHeadSize + int(le.Uint32(b[pos+4:])) + footerSize
	if n <= 0 || pos+n > len(b) {
		return 0, false
	}
	if _, err := parseTrailer(b[pos:pos+n], uint64(pos)); err != nil {
		return 0, false
	}
	return n, true
}

// prepareAppendFiles discards bytes after the committed end of the append
// files (left by a crash during a commit), so the next commit continues at
// a clean boundary.
func (s *Store) prepareAppendFiles() error {
	m := s.cur.m
	if m.appendFile != 0 {
		f := s.cur.files[m.appendFile]
		if err := truncateTo(f, m.files[len(m.files)-1].length); err != nil {
			return fmt.Errorf("truncate data file %d: %w", m.appendFile, err)
		}
	}
	if m.eventAppendFile != 0 {
		f, err := s.fs.OpenFile(s.eventPath(m.eventAppendFile), os.O_RDWR)
		if err != nil {
			return fmt.Errorf("event file %d: %w", m.eventAppendFile, err)
		}
		err = truncateTo(f, m.events[len(m.events)-1].length)
		f.Close()
		if err != nil {
			return fmt.Errorf("truncate event file %d: %w", m.eventAppendFile, err)
		}
	}
	return nil
}

func truncateTo(f file, n uint64) error {
	size, err := f.Size()
	if err != nil {
		return err
	}
	if uint64(size) < n {
		return fmt.Errorf("file is %d bytes, committed length %d: %w", size, n, ErrCorrupt)
	}
	if uint64(size) == n {
		return nil
	}
	if err := f.Truncate(int64(n)); err != nil {
		return err
	}
	return f.Sync()
}

// gc deletes data and event files that neither the current state nor any
// snapshot references. Failures (e.g. a file still open elsewhere on
// Windows) are ignored; the next gc retries.
func (s *Store) gc() {
	if s.gcUnsafe {
		return
	}
	live := map[uint32]bool{}
	for _, f := range s.cur.m.files {
		live[f.id] = true
	}
	for _, e := range s.cur.m.events {
		live[e.id] = true
	}
	for id := range s.snapRefs {
		live[id] = true
	}
	for _, d := range []struct{ sub, ext string }{{dataSub, dataExt}, {eventSub, eventExt}} {
		dir := s.root + "/" + d.sub
		ids, other, err := s.listIDs(dir, d.ext)
		if err != nil {
			continue
		}
		for _, id := range ids {
			if !live[id] {
				if f, ok := s.cur.files[id]; ok {
					f.Close()
					delete(s.cur.files, id)
				}
				_ = s.fs.Remove(fmt.Sprintf("%s/%0*d%s", dir, fileIDBase, id, d.ext))
			}
		}
		for _, n := range other {
			_ = s.fs.Remove(dir + "/" + n)
		}
	}
}
