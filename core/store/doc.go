// Package store persists the differences ("deltas") between the running
// world and the deterministically generated one, indexed by chunk.
//
// A save is a directory:
//
//	<dir>/LOCK                    single-writer lock (flock / exclusive share mode)
//	<dir>/save/                   irreplaceable player data; back this up
//	<dir>/save/data/NNNNNNNNNN.dat   data files: records + commit trailers
//	<dir>/save/events/NNNNNNNNNN.evl event log files (historical mode)
//	<dir>/save/snapshots/<hex>.snap  named snapshots (manifest copies)
//	<dir>/cache/                  regenerable data; may be deleted at any time
//
// Data files are append-only. A commit appends the changed records followed
// by a trailer holding their index and a manifest (the list of live files,
// meta values and event-log extents), then fsyncs once. The newest valid
// trailer is the committed state; anything after it is a torn commit and is
// discarded on open. Bytes below a file's committed length are never
// rewritten, which makes snapshots and clones cheap: they reference file
// prefixes instead of copying data. Compact rewrites live records of sealed
// files to reclaim space.
//
// Every record and every trailer carries a CRC-32C. A damaged record is
// reported (ErrCorrupt) for that record only; the rest of the world loads.
// Payloads are Zstandard-compressed when that saves space.
//
// The byte-level format is specified in docs/reports/core-store.md.
package store
