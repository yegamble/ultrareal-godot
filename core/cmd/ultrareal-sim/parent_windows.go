//go:build windows

package main

import "syscall"

const (
	processQueryLimitedInformation = 0x1000
	synchronize                    = 0x00100000
	waitTimeout                    = 0x00000102
)

// processAlive reports whether pid is a running process: it must be
// openable and its handle must not be signalled (a signalled process handle
// means the process has exited).
func processAlive(pid int) bool {
	h, err := syscall.OpenProcess(processQueryLimitedInformation|synchronize, false, uint32(pid))
	if err != nil {
		// ERROR_ACCESS_DENIED means it exists but we may not inspect it.
		return err == syscall.ERROR_ACCESS_DENIED
	}
	defer syscall.CloseHandle(h)
	ev, err := syscall.WaitForSingleObject(h, 0)
	return err == nil && ev == waitTimeout
}
