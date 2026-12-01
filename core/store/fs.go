package store

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
)

// fsys is the narrow file-system surface the store needs. Production code
// uses osFS; OpenMemory and the crash tests use memFS. All paths are
// slash-separated and relative to the save root.
type fsys interface {
	// OpenFile opens name; flag is a combination of os.O_* flags (only
	// O_RDONLY, O_RDWR, O_CREATE, O_TRUNC, O_EXCL are used).
	OpenFile(name string, flag int) (file, error)
	Remove(name string) error
	RemoveAll(name string) error
	Rename(oldName, newName string) error
	MkdirAll(name string) error
	// ReadDir lists the names of the entries of a directory, sorted.
	ReadDir(name string) ([]string, error)
	// SyncDir makes directory entries (creates, renames, removes) durable.
	SyncDir(name string) error
	// Link creates a hard link; implementations may return an error to make
	// callers fall back to copying.
	Link(oldName, newName string) error
}

type file interface {
	io.ReaderAt
	io.WriterAt
	Sync() error
	Truncate(size int64) error
	Size() (int64, error)
	Close() error
}

// osFS is the real file system rooted at a directory.
type osFS struct{ root string }

func (o osFS) path(name string) string { return filepath.Join(o.root, filepath.FromSlash(name)) }

func (o osFS) OpenFile(name string, flag int) (file, error) {
	f, err := os.OpenFile(o.path(name), flag, 0o644)
	if err != nil {
		return nil, err
	}
	return osFile{f}, nil
}

func (o osFS) Remove(name string) error    { return os.Remove(o.path(name)) }
func (o osFS) RemoveAll(name string) error { return os.RemoveAll(o.path(name)) }
func (o osFS) Rename(a, b string) error    { return os.Rename(o.path(a), o.path(b)) }
func (o osFS) MkdirAll(name string) error  { return os.MkdirAll(o.path(name), 0o755) }
func (o osFS) Link(a, b string) error      { return os.Link(o.path(a), o.path(b)) }
func (o osFS) SyncDir(name string) error   { return syncDir(o.path(name)) }

func (o osFS) ReadDir(name string) ([]string, error) {
	ents, err := os.ReadDir(o.path(name))
	if err != nil {
		return nil, err
	}
	names := make([]string, 0, len(ents))
	for _, e := range ents {
		names = append(names, e.Name())
	}
	return names, nil // os.ReadDir sorts by name
}

type osFile struct{ *os.File }

func (f osFile) Size() (int64, error) {
	st, err := f.Stat()
	if err != nil {
		return 0, err
	}
	return st.Size(), nil
}

// readFull reads exactly len(b) bytes at off.
func readFull(f io.ReaderAt, b []byte, off int64) error {
	n, err := f.ReadAt(b, off)
	if n == len(b) {
		return nil
	}
	if err == nil || errors.Is(err, io.EOF) {
		err = io.ErrUnexpectedEOF
	}
	return err
}

// readAll reads a whole small file.
func readAll(fsys fsys, name string) ([]byte, error) {
	f, err := fsys.OpenFile(name, os.O_RDONLY)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	n, err := f.Size()
	if err != nil {
		return nil, err
	}
	b := make([]byte, n)
	if err := readFull(f, b, 0); err != nil {
		return nil, err
	}
	return b, nil
}

// writeFileAtomic writes name via a temporary file, fsync and rename, then
// syncs the directory. Readers see either the old or the new content.
func writeFileAtomic(fsys fsys, dir, name string, data []byte) error {
	tmp := dir + "/" + name + ".tmp"
	f, err := fsys.OpenFile(tmp, os.O_RDWR|os.O_CREATE|os.O_TRUNC)
	if err != nil {
		return err
	}
	if _, err := f.WriteAt(data, 0); err != nil {
		f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	if err := fsys.Rename(tmp, dir+"/"+name); err != nil {
		return err
	}
	return fsys.SyncDir(dir)
}

// copyPrefix copies the first n bytes of src (in sfs) to dst (in dfs) and
// syncs the destination.
func copyPrefix(sfs fsys, src string, dfs fsys, dst string, n int64) error {
	in, err := sfs.OpenFile(src, os.O_RDONLY)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := dfs.OpenFile(dst, os.O_RDWR|os.O_CREATE|os.O_TRUNC)
	if err != nil {
		return err
	}
	buf := make([]byte, 1<<20)
	for off := int64(0); off < n; {
		chunk := buf[:min(int64(len(buf)), n-off)]
		if err := readFull(in, chunk, off); err != nil {
			out.Close()
			return fmt.Errorf("copy %s: %w", src, err)
		}
		if _, err := out.WriteAt(chunk, off); err != nil {
			out.Close()
			return err
		}
		off += int64(len(chunk))
	}
	if err := out.Sync(); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

func isNotExist(err error) bool { return errors.Is(err, fs.ErrNotExist) }
