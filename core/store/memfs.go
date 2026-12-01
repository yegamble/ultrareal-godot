package store

import (
	"errors"
	"io"
	"io/fs"
	"maps"
	"math/rand/v2"
	"os"
	"path"
	"slices"
	"strings"
	"sync"
)

// memFS is an in-memory fsys. OpenMemory uses it so that the
// persistence-disabled mode runs exactly the same code as the on-disk store
// without touching the disk.
//
// For tests it can also model durability: with tracking enabled, file
// contents become durable only at Sync and directory entries only at
// SyncDir (or immediately with eagerNames). crash() then reverts the file
// system to its durable state, optionally keeping a torn, partially written
// tail of unsynced data. failOp injects a failure ("the process dies") at
// the n-th mutating operation; every later operation fails too.
type memFS struct {
	mu    sync.Mutex
	names map[string]*memInode
	dirs  map[string]bool

	track      bool
	eagerNames bool
	durNames   map[string]*memInode
	ops        int // mutating operations so far
	failOp     int // 1-based op index to fail at; 0 = never
	dead       bool
	torn       *rand.Rand // non-nil: crash keeps a random prefix of unsynced appends
}

type memInode struct {
	data   []byte
	synced []byte
}

var errInjected = errors.New("memfs: injected failure")

func newMemFS() *memFS {
	return &memFS{names: map[string]*memInode{}, dirs: map[string]bool{".": true}}
}

// newCrashFS returns a memFS that tracks durability for crash simulation.
func newCrashFS() *memFS {
	m := newMemFS()
	m.track = true
	m.durNames = map[string]*memInode{}
	return m
}

func clean(name string) string { return path.Clean(strings.TrimPrefix(name, "/")) }

// step counts a mutating operation and reports whether it must fail.
func (m *memFS) step() error {
	if m.dead {
		return errInjected
	}
	m.ops++
	if m.failOp > 0 && m.ops >= m.failOp {
		m.dead = true
		return errInjected
	}
	return nil
}

func (m *memFS) nameChanged(name string) {
	if m.track && m.eagerNames {
		if ino, ok := m.names[name]; ok {
			m.durNames[name] = ino
		} else {
			delete(m.durNames, name)
		}
	}
}

// crash reverts to the durable state and clears the failure injection.
func (m *memFS) crash() {
	m.mu.Lock()
	defer m.mu.Unlock()
	names := make(map[string]*memInode, len(m.durNames))
	seen := map[*memInode]bool{}
	for _, n := range slices.Sorted(maps.Keys(m.durNames)) {
		ino := m.durNames[n]
		names[n] = ino
		if seen[ino] {
			continue
		}
		seen[ino] = true
		keep := len(ino.synced)
		if m.torn != nil && len(ino.data) > keep && slices.Equal(ino.data[:keep], ino.synced) {
			keep += m.torn.IntN(len(ino.data) - keep + 1)
			ino.data = ino.data[:keep]
		} else {
			ino.data = slices.Clone(ino.synced)
		}
	}
	m.names = names
	m.dead, m.failOp = false, 0
}

func (m *memFS) OpenFile(name string, flag int) (file, error) {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.dead {
		return nil, errInjected
	}
	ino, ok := m.names[name]
	switch {
	case ok && flag&os.O_CREATE != 0 && flag&os.O_EXCL != 0:
		return nil, &fs.PathError{Op: "open", Path: name, Err: fs.ErrExist}
	case !ok && flag&os.O_CREATE == 0:
		return nil, &fs.PathError{Op: "open", Path: name, Err: fs.ErrNotExist}
	case !ok:
		if !m.dirs[path.Dir(name)] {
			return nil, &fs.PathError{Op: "open", Path: name, Err: fs.ErrNotExist}
		}
		if err := m.step(); err != nil {
			return nil, err
		}
		ino = &memInode{}
		m.names[name] = ino
		m.nameChanged(name)
	case flag&os.O_TRUNC != 0:
		if err := m.step(); err != nil {
			return nil, err
		}
		ino.data = nil
	}
	return &memFile{fs: m, ino: ino, ro: flag&(os.O_RDWR|os.O_WRONLY) == 0}, nil
}

func (m *memFS) Remove(name string) error {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.step(); err != nil {
		return err
	}
	if _, ok := m.names[name]; ok {
		delete(m.names, name)
		m.nameChanged(name)
		return nil
	}
	if m.dirs[name] {
		for n := range m.names {
			if path.Dir(n) == name {
				return &fs.PathError{Op: "remove", Path: name, Err: errors.New("directory not empty")}
			}
		}
		delete(m.dirs, name)
		return nil
	}
	return &fs.PathError{Op: "remove", Path: name, Err: fs.ErrNotExist}
}

func (m *memFS) RemoveAll(name string) error {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.step(); err != nil {
		return err
	}
	prefix := name + "/"
	for _, n := range slices.Sorted(maps.Keys(m.names)) {
		if n == name || strings.HasPrefix(n, prefix) {
			delete(m.names, n)
			m.nameChanged(n)
		}
	}
	for d := range m.dirs {
		if d == name || strings.HasPrefix(d, prefix) {
			delete(m.dirs, d)
		}
	}
	return nil
}

func (m *memFS) Rename(oldName, newName string) error {
	oldName, newName = clean(oldName), clean(newName)
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.step(); err != nil {
		return err
	}
	if ino, ok := m.names[oldName]; ok {
		if !m.dirs[path.Dir(newName)] {
			return &fs.PathError{Op: "rename", Path: newName, Err: fs.ErrNotExist}
		}
		m.names[newName] = ino
		delete(m.names, oldName)
		m.nameChanged(oldName)
		m.nameChanged(newName)
		return nil
	}
	if !m.dirs[oldName] {
		return &fs.PathError{Op: "rename", Path: oldName, Err: fs.ErrNotExist}
	}
	if m.dirs[newName] {
		return &fs.PathError{Op: "rename", Path: newName, Err: fs.ErrExist}
	}
	// Directory rename: move every entry below it.
	prefix := oldName + "/"
	for _, n := range slices.Sorted(maps.Keys(m.names)) {
		if strings.HasPrefix(n, prefix) {
			nn := newName + "/" + strings.TrimPrefix(n, prefix)
			m.names[nn] = m.names[n]
			delete(m.names, n)
			m.nameChanged(n)
			m.nameChanged(nn)
		}
	}
	for _, d := range slices.Sorted(maps.Keys(m.dirs)) {
		if d == oldName || strings.HasPrefix(d, prefix) {
			delete(m.dirs, d)
			m.dirs[newName+strings.TrimPrefix(d, oldName)] = true
		}
	}
	if m.track && !m.eagerNames {
		// Model directory renames as immediately durable: the store only
		// renames directories during migration, which it makes idempotent.
		for _, n := range slices.Sorted(maps.Keys(m.durNames)) {
			if strings.HasPrefix(n, prefix) {
				m.durNames[newName+"/"+strings.TrimPrefix(n, prefix)] = m.durNames[n]
				delete(m.durNames, n)
			}
		}
	}
	return nil
}

func (m *memFS) MkdirAll(name string) error {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.dead {
		return errInjected
	}
	for d := name; d != "." && d != "/"; d = path.Dir(d) {
		if _, isFile := m.names[d]; isFile {
			return &fs.PathError{Op: "mkdir", Path: d, Err: fs.ErrExist}
		}
		m.dirs[d] = true
	}
	return nil
}

func (m *memFS) ReadDir(name string) ([]string, error) {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.dead {
		return nil, errInjected
	}
	if !m.dirs[name] {
		return nil, &fs.PathError{Op: "readdir", Path: name, Err: fs.ErrNotExist}
	}
	var out []string
	for n := range m.names {
		if path.Dir(n) == name {
			out = append(out, path.Base(n))
		}
	}
	for d := range m.dirs {
		if d != name && path.Dir(d) == name {
			out = append(out, path.Base(d))
		}
	}
	slices.Sort(out)
	return out, nil
}

func (m *memFS) SyncDir(name string) error {
	name = clean(name)
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.step(); err != nil {
		return err
	}
	if !m.track {
		return nil
	}
	for n, ino := range m.names {
		if path.Dir(n) == name {
			m.durNames[n] = ino
		}
	}
	for n := range m.durNames {
		if path.Dir(n) == name {
			if _, ok := m.names[n]; !ok {
				delete(m.durNames, n)
			}
		}
	}
	return nil
}

func (m *memFS) Link(oldName, newName string) error {
	oldName, newName = clean(oldName), clean(newName)
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.step(); err != nil {
		return err
	}
	ino, ok := m.names[oldName]
	if !ok {
		return &fs.PathError{Op: "link", Path: oldName, Err: fs.ErrNotExist}
	}
	if _, exists := m.names[newName]; exists {
		return &fs.PathError{Op: "link", Path: newName, Err: fs.ErrExist}
	}
	m.names[newName] = ino
	m.nameChanged(newName)
	return nil
}

type memFile struct {
	fs     *memFS
	ino    *memInode
	ro     bool
	closed bool
}

func (f *memFile) ReadAt(b []byte, off int64) (int, error) {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	if f.fs.dead {
		return 0, errInjected
	}
	if off < 0 {
		return 0, errors.New("memfs: negative offset")
	}
	if off >= int64(len(f.ino.data)) {
		return 0, io.EOF
	}
	n := copy(b, f.ino.data[off:])
	if n < len(b) {
		return n, io.EOF
	}
	return n, nil
}

func (f *memFile) WriteAt(b []byte, off int64) (int, error) {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	if f.ro || f.closed {
		return 0, errors.New("memfs: file not writable")
	}
	if err := f.fs.step(); err != nil {
		return 0, err
	}
	if end := off + int64(len(b)); end > int64(len(f.ino.data)) {
		f.ino.data = append(f.ino.data, make([]byte, end-int64(len(f.ino.data)))...)
	}
	copy(f.ino.data[off:], b)
	return len(b), nil
}

func (f *memFile) Sync() error {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	if err := f.fs.step(); err != nil {
		return err
	}
	if f.fs.track {
		f.ino.synced = slices.Clone(f.ino.data)
	}
	return nil
}

func (f *memFile) Truncate(size int64) error {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	if err := f.fs.step(); err != nil {
		return err
	}
	if size < int64(len(f.ino.data)) {
		f.ino.data = f.ino.data[:size]
	} else {
		f.ino.data = append(f.ino.data, make([]byte, size-int64(len(f.ino.data)))...)
	}
	return nil
}

func (f *memFile) Size() (int64, error) {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	if f.fs.dead {
		return 0, errInjected
	}
	return int64(len(f.ino.data)), nil
}

func (f *memFile) Close() error {
	f.fs.mu.Lock()
	defer f.fs.mu.Unlock()
	f.closed = true
	return nil
}
