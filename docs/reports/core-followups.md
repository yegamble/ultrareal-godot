# Core follow-ups after the first end-to-end milestone

Branches `feat/core-followups` (items 1-3, PR #19) and `feat/core-followups-2`
(the rest). Machine: Apple M2, shared with up to six other build and test jobs
(1-minute load average 38-68 during most measurements; ratios and byte counts
are reliable, absolute times are inflated).

## Protocol additions (all additive; golden vectors in `core/proto/testdata`)

For the Godot engineer, in order of usefulness:

1. **Partial chunk updates** - frame header `flags` bit 0 (`FlagPartial`) on
   ChunkData: a re-issue of a chunk the client holds at the same LOD/detail
   carries only the changed sections (building events: BUILDINGS + DEBRIS;
   prop events: PROPS; VegetationDestroyed: VEGETATION; TerrainEdit: TERRAIN +
   VEGETATION). A client that applies sections per the existing rule (present
   replaces, absent keeps) needs no change. Golden: `chunk_data_partial`.
2. **No-op events** are accepted and change nothing (no version bump, no
   frame); Stats `events_noop`. Clients may re-report freely (duplicates,
   echoes, settles after destroy).
3. **DEBRIS belongs to BUILDINGS**: a frame with BUILDINGS and without DEBRIS
   means "no settled debris" (what the client already does).
4. **Event 9 DoorState** `u64 building, u32 component, u8 open`; BUILDINGS
   **component flag 8** = door left open. Golden: `report_events_door`.
   `SimProto.EventBatch.door_state()` exists in the client.
5. **ComponentDestroyed on a detached component** (2 -> 3) is now applied
   (the stored pose is dropped). Detached glass that the client shatters
   should be reported destroyed again.
6. **GetOverview 0x0D / Overview 0x8B**: coarse heightmap + surface/water
   flags + road centrelines + building footprints of the bounded world or a
   square region (layout in `docs/PROTOCOL.md`, "Overview").
   `SimProto.encode_get_overview()` and the decoder exist in the client.
   Goldens: `get_overview`, `overview`, `overview_error`.
7. **Generation migration**: WorldInfo `info_json.migrated` on a migrated
   load; on a pinned legacy save `ok = 0` with `info_json.legacy_generation`
   (`status: "pinned_legacy_generation_unavailable"`).
8. Stats: `events_noop`, `chunk_updates`, `chunk_updates_empty`.
9. IPC: after Bye the server half-closes and drains; the client reads a clean
   EOF (never a reset).

(Sections for items 4, 6, 7 and the verification findings are added below as
they land.)
