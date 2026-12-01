//go:build windows

package store

// syncDir is a no-op on Windows: directories cannot be flushed with
// FlushFileBuffers without backup semantics, and NTFS journals metadata
// operations (create, MoveFileEx) itself.
func syncDir(string) error { return nil }
