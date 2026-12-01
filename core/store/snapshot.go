package store

import (
	"cmp"
	"fmt"
	"maps"
	"os"
	"slices"
)

// Snapshot records the last committed state under name (replacing an
// existing snapshot of that name). Uncommitted changes are not included;
// call Commit first. Snapshots share data files with the live save (files
// are immutable below their committed length), so a snapshot costs one
// small manifest file, not a copy of the world.
func (s *Store) Snapshot(name string) error {
	if err := validSnapName(name); err != nil {
		return err
	}
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return ErrClosed
	}
	m := s.cur.m.clone()
	if err := writeFileAtomic(s.fs, s.root+"/"+snapSub, snapFileName(name), encodeSnapshot(name, m)); err != nil {
		return fmt.Errorf("store: snapshot %q: %w", name, err)
	}
	s.mu.Lock()
	s.addSnapshot(name, m)
	s.gc() // a replaced snapshot may have been the last reference to some files
	s.mu.Unlock()
	return nil
}

// Snapshots lists the snapshots ordered by commit sequence, then name.
func (s *Store) Snapshots() []SnapshotInfo {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := make([]SnapshotInfo, 0, len(s.snaps))
	for name, m := range s.snaps {
		out = append(out, SnapshotInfo{Name: name, Seq: m.seq})
	}
	slices.SortFunc(out, func(a, b SnapshotInfo) int { return cmp.Or(cmp.Compare(a.Seq, b.Seq), cmp.Compare(a.Name, b.Name)) })
	return out
}

// DeleteSnapshot removes a snapshot and frees files only it referenced.
func (s *Store) DeleteSnapshot(name string) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return ErrClosed
	}
	m, ok := s.snaps[name]
	if !ok {
		return fmt.Errorf("store: snapshot %q: %w", name, ErrNotFound)
	}
	dir := s.root + "/" + snapSub
	if err := s.fs.Remove(dir + "/" + snapFileName(name)); err != nil && !isNotExist(err) {
		return fmt.Errorf("store: delete snapshot %q: %w", name, err)
	}
	if err := s.fs.SyncDir(dir); err != nil {
		return fmt.Errorf("store: delete snapshot %q: %w", name, err)
	}
	s.mu.Lock()
	delete(s.snaps, name)
	s.refSnap(m, -1)
	s.gc()
	s.mu.Unlock()
	return nil
}

// Restore makes snapshot name the current state (historical mode: rewind).
// Uncommitted changes are discarded. The restore is itself a durable commit;
// the snapshot is kept. Event appends after a restore go to a new event
// file, so the snapshot and any later snapshots stay intact.
func (s *Store) Restore(name string) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return ErrClosed
	}
	snap, ok := s.snaps[name]
	if !ok {
		return fmt.Errorf("store: restore %q: %w", name, ErrNotFound)
	}
	next := snap.clone()
	next.seq = s.cur.m.seq + 1
	next.nextFileID = max(s.cur.m.nextFileID, snap.nextFileID)
	next.appendFile, next.eventAppendFile = 0, 0
	v, err := s.loadView(next, false)
	if err != nil {
		return fmt.Errorf("store: restore %q: %w", name, err)
	}
	var st Stats
	res, err := s.writeData(next, &st, nil, false)
	if err != nil {
		v.close()
		s.mu.Lock()
		s.cur.m.nextFileID = next.nextFileID
		s.mu.Unlock()
		return fmt.Errorf("store: restore %q: %w", name, err)
	}
	s.mu.Lock()
	old := s.cur
	s.cur = v
	old.close()
	s.install(next, res)
	s.resetPending()
	s.lastEventT = lastEventMaxT(next.events)
	s.gc()
	s.mu.Unlock()
	return nil
}

// Clone copies the committed state, all snapshots and the event log into a
// new save at dstDir, which must not exist or be empty. Files are
// hard-linked where the file system allows it (they are never modified
// below their committed length, and the clone never appends to a shared
// file), and copied otherwise. Uncommitted changes are not included.
func (s *Store) Clone(dstDir string) error {
	if err := os.MkdirAll(dstDir, 0o755); err != nil {
		return fmt.Errorf("store: clone: %w", err)
	}
	ents, err := os.ReadDir(dstDir)
	if err != nil {
		return fmt.Errorf("store: clone: %w", err)
	}
	if len(ents) > 0 {
		return fmt.Errorf("store: clone: destination %s is not empty", dstDir)
	}
	_, link := s.fs.(osFS)
	return s.cloneTo(osFS{root: dstDir}, link)
}

func (s *Store) cloneTo(dfs fsys, link bool) error {
	s.wmu.Lock()
	defer s.wmu.Unlock()
	if s.closed {
		return ErrClosed
	}
	root := saveDir
	for _, d := range []string{root + "/" + dataSub, root + "/" + eventSub, root + "/" + snapSub, cacheDir} {
		if err := dfs.MkdirAll(d); err != nil {
			return fmt.Errorf("store: clone: %w", err)
		}
	}
	// Longest referenced prefix of every file.
	need := map[uint32]uint64{}
	isEvent := map[uint32]bool{}
	add := func(m *manifest) {
		for _, f := range m.files {
			need[f.id] = max(need[f.id], f.length)
		}
		for _, e := range m.events {
			need[e.id] = max(need[e.id], e.length)
			isEvent[e.id] = true
		}
	}
	add(s.cur.m)
	for _, m := range s.snaps {
		add(m)
	}
	for _, id := range slices.Sorted(maps.Keys(need)) {
		src, dst := s.dataPath(id), fmt.Sprintf("%s/%s/%0*d%s", root, dataSub, fileIDBase, id, dataExt)
		if isEvent[id] {
			src, dst = s.eventPath(id), fmt.Sprintf("%s/%s/%0*d%s", root, eventSub, fileIDBase, id, eventExt)
		}
		if link {
			so, sok := s.fs.(osFS)
			do, dok := dfs.(osFS)
			if sok && dok && os.Link(so.path(src), do.path(dst)) == nil {
				continue
			}
		}
		if err := copyPrefix(s.fs, src, dfs, dst, int64(need[id])); err != nil {
			return fmt.Errorf("store: clone: %w", err)
		}
	}
	for _, name := range slices.Sorted(maps.Keys(s.snaps)) {
		if err := writeFileAtomic(dfs, root+"/"+snapSub, snapFileName(name), encodeSnapshot(name, s.snaps[name])); err != nil {
			return fmt.Errorf("store: clone: %w", err)
		}
	}
	for _, d := range []string{root + "/" + dataSub, root + "/" + eventSub} {
		if err := dfs.SyncDir(d); err != nil {
			return fmt.Errorf("store: clone: %w", err)
		}
	}
	// The clone's current state is committed into a fresh file of its own;
	// it never appends to a file it shares with this save.
	next := s.cur.m.clone()
	next.seq++
	next.appendFile, next.eventAppendFile = 0, 0
	for _, m := range s.snaps {
		next.nextFileID = max(next.nextFileID, m.nextFileID)
	}
	dst := &Store{opts: s.opts, fs: dfs, root: root, enc: s.enc, cur: &view{m: next}}
	dst.opts.formatVersion = s.opts.formatVersion
	var st Stats
	res, err := dst.writeData(next, &st, nil, false)
	if err != nil {
		return fmt.Errorf("store: clone: %w", err)
	}
	return res.newFile.Close()
}
