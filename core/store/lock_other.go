//go:build !(darwin || linux || freebsd || netbsd || openbsd || dragonfly || windows)

package store

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
)

// lockFile falls back to an O_EXCL marker file on platforms without flock.
// Unlike the OS locks it survives a crash; delete the LOCK file manually then.
func lockFile(path string) (release func() error, err error) {
	f, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE|os.O_EXCL, 0o644)
	if err != nil {
		if errors.Is(err, fs.ErrExist) {
			return nil, fmt.Errorf("%s: %w", path, ErrLocked)
		}
		return nil, err
	}
	f.Close()
	return func() error { return os.Remove(path) }, nil
}
