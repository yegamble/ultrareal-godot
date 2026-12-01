package store

import (
	"errors"
	"fmt"
	"maps"
	"math"
	"slices"

	"ultrareal/core/world"
)

// migration upgrades a save from format version from to from+1 by copying
// it record by record through transformation hooks. The copy is written to
// a separate directory and swapped in atomically, so a crash during a
// migration leaves either the old or the fully migrated save.
type migration struct {
	from uint32
	// record transforms one record; returning nil data drops it. nil = copy unchanged.
	record func(c world.ChunkCoord, kind Kind, data []byte) ([]byte, error)
	// meta may edit the meta map of each copied state in place. nil = unchanged.
	meta func(meta map[string][]byte) error
}

// builtinMigrations lists the migrations shipped with this build. Format 1
// is the first released format, so there are none yet. A future format N+1
// adds an entry {from: N, ...} here and bumps FormatVersion.
func builtinMigrations() []migration { return []migration{} }

// Directory suffixes used while migrating.
const (
	migratingSuffix = ".migrating" // the new save being built
	oldSuffix       = ".old"       // the old save after the swap, removed last
)

// migrateIfNeeded finishes or rolls back an interrupted migration, then
// migrates the save to opts.formatVersion if it is older.
func migrateIfNeeded(fsys fsys, opts Options) error {
	root := opts.root
	if err := recoverMigration(fsys, root); err != nil {
		return err
	}
	version, exists, err := detectVersion(fsys, opts)
	if err != nil || !exists || version >= opts.formatVersion {
		return err // a newer version is reported by openStore
	}
	// Resolve the whole chain first so a missing step changes nothing.
	var chain []migration
	for from := version; from < opts.formatVersion; from++ {
		i := slices.IndexFunc(opts.migrations, func(m migration) bool { return m.from == from })
		if i < 0 {
			return fmt.Errorf("no migration from save format %d to %d: %w", from, from+1, ErrFormatTooNew)
		}
		chain = append(chain, opts.migrations[i])
	}
	// Each step is atomic; an interrupted chain resumes from the last
	// completed step on the next open.
	for _, mig := range chain {
		from := mig.from
		if err := migrateStep(fsys, opts, mig); err != nil {
			return fmt.Errorf("migrate save format %d to %d: %w", from, from+1, err)
		}
	}
	return nil
}

func dirExists(fsys fsys, name string) bool {
	_, err := fsys.ReadDir(name)
	return err == nil
}

// recoverMigration completes the directory swap of an interrupted migration:
// a finished "<root>.migrating" is only ever renamed after it is complete,
// so if root is missing it is promoted; otherwise it is incomplete and discarded.
func recoverMigration(fsys fsys, root string) error {
	tmp, old := root+migratingSuffix, root+oldSuffix
	if dirExists(fsys, tmp) {
		if !dirExists(fsys, root) {
			if err := fsys.Rename(tmp, root); err != nil {
				return err
			}
			if err := fsys.SyncDir("."); err != nil {
				return err
			}
		} else if err := fsys.RemoveAll(tmp); err != nil {
			return err
		}
	}
	if dirExists(fsys, old) && dirExists(fsys, root) {
		return fsys.RemoveAll(old)
	}
	return nil
}

// detectVersion returns the format version of the newest commit, and
// whether the save has any commit at all.
func detectVersion(fsys fsys, opts Options) (uint32, bool, error) {
	if !dirExists(fsys, opts.root+"/"+dataSub) {
		return 0, false, nil
	}
	probe := &Store{fs: fsys, root: opts.root, opts: opts}
	probe.opts.formatVersion = math.MaxUint32
	m, err := probe.findLatestManifest()
	if err != nil {
		return 0, false, err
	}
	return m.version, len(m.files) > 0, nil
}

func migrateStep(fsys fsys, opts Options, mig migration) (err error) {
	root, tmp, old := opts.root, opts.root+migratingSuffix, opts.root+oldSuffix
	if err := fsys.RemoveAll(tmp); err != nil {
		return err
	}
	srcOpts := opts
	srcOpts.formatVersion, srcOpts.migrations = mig.from, []migration{}
	src, err := openStore(fsys, srcOpts)
	if err != nil {
		return fmt.Errorf("open format %d: %w", mig.from, err)
	}
	defer src.Close()
	dstOpts := opts
	dstOpts.formatVersion, dstOpts.root = mig.from+1, tmp
	dst, err := openStore(fsys, dstOpts)
	if err != nil {
		return err
	}
	if err := copySave(src, dst, mig); err != nil {
		dst.Close()
		return err
	}
	if err := dst.Close(); err != nil {
		return err
	}
	src.Close()
	if err := fsys.Rename(root, old); err != nil {
		return err
	}
	if err := fsys.SyncDir("."); err != nil {
		return err
	}
	if err := fsys.Rename(tmp, root); err != nil {
		return err
	}
	if err := fsys.SyncDir("."); err != nil {
		return err
	}
	return fsys.RemoveAll(old)
}

// copySave copies every snapshot (oldest first) and then the current state
// of src into dst through mig. Snapshots no longer share files after a
// migration; each is written as a full copy.
func copySave(src, dst *Store, mig migration) error {
	for _, si := range src.Snapshots() {
		v, err := src.loadView(src.snaps[si.Name], false)
		if err != nil {
			return fmt.Errorf("snapshot %q: %w", si.Name, err)
		}
		err = copyView(src, v, dst, mig)
		v.close()
		if err != nil {
			return fmt.Errorf("snapshot %q: %w", si.Name, err)
		}
		if err := dst.Snapshot(si.Name); err != nil {
			return err
		}
	}
	return copyView(src, src.cur, dst, mig)
}

// copyBatchBytes bounds the uncommitted data held in memory while copying.
const copyBatchBytes = 64 << 20

func copyView(src *Store, v *view, dst *Store, mig migration) error {
	if err := dst.ResetWorld(); err != nil {
		return err
	}
	meta := maps.Clone(v.m.meta)
	if mig.meta != nil {
		if err := mig.meta(meta); err != nil {
			return err
		}
	}
	for k := range dst.cur.m.meta {
		if _, ok := meta[k]; !ok {
			if err := dst.DeleteMeta(k); err != nil {
				return err
			}
		}
	}
	for _, k := range slices.Sorted(maps.Keys(meta)) {
		if err := dst.PutMeta(k, meta[k]); err != nil {
			return err
		}
	}
	batch := 0
	for _, c := range slices.SortedFunc(maps.Keys(v.index.chunks), cmpChunk) {
		for _, k := range v.index.kinds(c) {
			l, _ := v.index.lookup(c, k)
			data, err := src.readRecord(v, l, c)
			if errors.Is(err, ErrCorrupt) {
				continue // cannot be carried over; the chunk falls back to generated content
			}
			if err != nil {
				return err
			}
			if mig.record != nil {
				if data, err = mig.record(c, l.kind, data); err != nil {
					return err
				}
				if data == nil {
					continue
				}
			}
			if err := dst.Put(c, l.kind, data); err != nil {
				return err
			}
			if batch += len(data); batch >= copyBatchBytes {
				if _, err := dst.Commit(); err != nil {
					return err
				}
				batch = 0
			}
		}
	}
	var ierr error
	src.iterEventFiles(v.m.events, math.Inf(-1), math.Inf(1), func(e Event, err error) bool {
		if err == nil {
			err = dst.AppendEvent(e.SimTime, e.Payload)
		}
		ierr = err
		return err == nil
	})
	if ierr != nil {
		return ierr
	}
	_, err := dst.Commit()
	return err
}
