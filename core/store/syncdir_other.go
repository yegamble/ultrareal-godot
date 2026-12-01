//go:build !windows

package store

import "os"

// syncDir fsyncs a directory so that entries created, renamed or removed in
// it survive a power loss.
func syncDir(path string) error {
	d, err := os.Open(path)
	if err != nil {
		return err
	}
	serr := d.Sync()
	cerr := d.Close()
	if serr != nil {
		return serr
	}
	return cerr
}
