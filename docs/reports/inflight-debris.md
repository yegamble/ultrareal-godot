# In-flight debris: a save taken during a collapse continues after the reload

Branch `fix/inflight-debris`. Date 2026-12-01. Apple M2 (8 cores), 24 GB, macOS 26,
Godot 4.5.2 (headless), Go 1.26. The machine was shared with other agents
(1-minute load 6-10 during the loops).

Status words as elsewhere: PASS / FAIL / BLOCKED / UNVERIFIED (not
established by a run, with the reason).

## 1. The bug (docs/reports/reload-flake.md, item 3)

A collapse lasts 10-30 s. A save or quit in that window stored every piece
still moving as "detached, no pose". After the reload the client spawned those
pieces at their built positions; they fell a second time and their impacts
damaged the building again, so the reloaded world was not the saved one.
PR #37 reproduced it deterministically: destroy the ground-floor walls of the
house next to the spawn, save 1.5 s after the first debris body appears,
reload: 54-55 pieces re-dropped in 6 of 6 runs, the building changed within
10 s.

Side finding of the same report: SaveResult and Bye are control-lane replies
and overtook queued bulk frames (ChunkData, and StructuralUpdates fenced
behind older frames of their chunk), so a client could not treat them as
"everything before this was delivered".

## 2. Design

Only Jolt knows where a moving piece is, so the client reports it, in the
frame stream, right before every commit:

- **DebrisMoving** (event 10): building, component, world pose, linear and
  angular velocity, flags. The core stores it as the component's in-flight
  record (replacing a settled pose; DebrisSettled replaces it in turn,
  ComponentDestroyed drops it) and sends it in the new **MOVING** section
  (tag 9) with the building's chunk. The BUILDINGS record carries the pose
  like DEBRIS does.
- The client (`DebrisSystem.report_in_flight`, hooked to
  `SimClient.before_commit`) reports every debris body that is not at rest
  (including bodies waiting for a simulation slot, with the velocity they
  will start with) before **Save**, **SnapshotOp clone** and **Shutdown**;
  the pending event batch is flushed ahead of the request. The core handles
  frames in order, so the commit contains the report. No handshake and no
  delay: the report is one ReportEvents frame (55 pieces: 55 x 70 bytes).
- It also reports a settled body that is woken up again (its stored rest
  pose is stale) and moving bodies of a chunk it unloads (before, they were
  lost and fell again from the built pose when the chunk came back).
- **Autosave** is the core's, on Tick time. When it is due and some
  detached component has no settled pose (`settlement.DebrisUnsettled`),
  a persistent or historical world does not commit blind: the core pushes
  **SaveRequest** (0x93) once; the client answers with its report and
  `Save(kind auto, req 0)`; the result goes back as SaveResult `req 0` like
  any autosave result. A client that does not answer within
  `AutosaveGrace` (default 10 s of Tick time) gets the autosave without the
  report (Stats `autosave_unanswered`). Without debris in flight nothing
  changes. Seed-only worlds never ask (they store no world changes);
  disabled persistence never autosaves.
- On reload the client spawns a piece with an in-flight record at that pose
  with that velocity (`BuildingSystem._detach`, `DebrisSystem.spawn_component`);
  until it gets a simulation slot it is drawn there, never at its built pose.

The four persistence modes: 0 disabled (no commit, nothing to report; the
report is sent and applied in memory only), 1 seed only (no SaveRequest;
manual saves still send the report, harmless), 2 persistent and 3 historical
(full behaviour; in 3 the DebrisMoving events also go to the event log and
named snapshots get the report through Save kind 2).

Rejected: waiting until debris rests before saving (not acceptable for quit,
a silent delay for Save), the core re-simulating debris (it never simulates
active physics), computing rest poses in the core.

Jolt is not deterministic across a reload, so the continuation is not
frame-identical to what would have happened without quitting; what holds:
component states at load equal those at the save, no piece in flight
restarts from its built pose, damage after the reload comes from the
continued motion.

## 3. Ordering: what a client may rely on

`stream.Outbox.PushControlBarrier`: SaveResult (reply and autosave push),
SaveRequest and Bye are delivered only after every frame queued before them, in either lane
(control frames, ChunkData, ChunkDrop, fenced StructuralUpdates); frames
queued later may still overtake them. `PurgeBulk` (world switch, shutdown)
now keeps control frames fenced into the bulk lane (moved to the control lane
in order) and discards only ChunkData / ChunkDrop. Documented in
`docs/PROTOCOL.md`, Delivery order:

- the save covers every frame the client sent before the Save / Shutdown /
  answering Save, including the in-flight report right before it;
- when the SaveResult / Bye arrives the client holds every StructuralUpdate
  caused by what it sent before the request;
- no frame after it carries building state older than the save.

Not guaranteed: re-issued ChunkData for those changes is generated
asynchronously and may follow (it carries the same states); ChunkData queued
at Shutdown may be discarded (StructuralUpdates never are). Cost: a
SaveResult can wait behind up to `OutboxChunks` (64) queued chunk frames
(not measured).

Also fixed on the client: `SimClient.save` sent Save before the events of
the current physics tick (they were flushed once per tick), so the last
events of a frame could miss the save; every commit request now flushes
first. `snapshot_op` flushes too, so events of the old world (e.g. debris
reports from `drop_all`) are applied before a snapshot restore discards
them, not to the restored world.

## 4. Versions and old saves

- Protocol version 1 -> **2** (Hello/HelloAck, golden vectors
  `hello`, `hello_ack` regenerated; new `report_events_moving`,
  `chunk_data_moving`, `save_request`). A version 1 client is refused as
  before (major mismatch).
- Settlement delta format 1/2 -> **3**: every building record carries the
  open-door list and the in-flight list (`u32 n, n x (u32 component, f64
  x,y,z, f32 q[4], f32 v[3], f32 w[3], u8 flags)`). This core writes only
  format 3 and reads 1, 2, 3.
- **Old saves** (format 1/2): a detached piece without a pose was moving or
  waiting when the save was taken (the format cannot tell). On load it gets
  an in-flight record at its **built pose, zero velocity, flag `quiet`**
  (`settlement.repairLegacyDebris`): the client drops it in place, and its
  contacts report no damage (no impact sink), so the building keeps its saved
  component states instead of replaying the collapse; Jolt finds a real rest
  place and the next DebrisSettled stores it. WorldInfo `debris_repaired`
  counts the pieces. The record is written as format 3 at the next commit of
  that chunk (until then the repair is recomputed identically on each load).
  The gen 3 -> 4 migration (sectioned ceilings and roofs, whose settled poses
  are dropped) goes through the same repair.
- In current saves a detached piece with neither record never moved on the
  client (waiting for a spawn slot, or detached by an update the client had
  not received at the save): it falls from its built pose with normal damage,
  which is what would have happened without the save.

## 5. Tests

Go (all deterministic, no sleeps; `go test ./...` and `-race` in `tools/test.sh`):

- `proto.TestGolden` (new vectors), `FuzzDecode*` unchanged.
- `stream.TestPushControlBarrierFollowsEverythingQueued`,
  `stream.TestPurgeBulkKeepsFencedControlFrames`.
- `sim.TestSaveResultAndByeFollowEverythingQueued`: an older frame of the
  building's chunk is queued unread, then events, Save, more events,
  Shutdown; nothing is read before the engine has processed all of it. Order
  must be older < StructuralUpdate < SaveResult < Bye. Fails on the old reply
  path (SaveResult and Bye arrive first).
- `settlement.TestDebrisMovingPersists`, `TestDebrisMovingValidation`,
  `TestLegacyDebrisRepaired` (format 1 vs format 3 records of the same
  building), `TestBuiltPoseInvertsToLocal`, `TestDeltaRoundTrip` /
  `TestDecodeRejects` / `FuzzDecodeDelta` extended.
- `wiring.TestInFlightDebrisSurvivesSaveAndReload` (report and Save back to
  back, reload from the Save alone: MOVING pieces bit-exact, DEBRIS kept,
  same states; every StructuralUpdate of the collapse before the SaveResult),
  `wiring.TestAutosaveAsksForTheInFlightReport` (SaveRequest once, commit on
  the answer, plain autosave without debris in flight, blind autosave after
  the grace), `wiring.TestLegacySaveDebrisIsRepairedOnLoad` (a real save
  rewritten as format 1).

Godot (headless):

- `test_inflight_debris` (new), PR #37's reproduction: knock out the
  ground-floor walls, 1.5 s of physics after the first debris body:
  - `test_{ipc,native}_save_mid_collapse_continues_after_reload`: pause (as
    the pause menu does), Save, SaveResult, quit, reload;
  - `test_{ipc,native}_quit_mid_collapse_continues_after_reload`: quit at once;
  - `test_ipc_autosave_mid_collapse_includes_pieces_in_flight`: IPC core with
    `--autosave 1s`, the autosave goes through SaveRequest, the core is
    killed after the result (no further commit), reload.
  Each asserts: component states when the building's chunk is first applied
  after the reload equal the client's states at the SaveResult / Bye; every
  piece in flight at the report is spawned at the reported pose (2 mm,
  0.002 rad) with the reported velocity (1 mm/s, 1 mrad/s); no piece that had
  settled before the save falls again; at least 10 pieces in flight and some
  that had left their built pose.
  Negative check (temporary, not committed): with the client ignoring the
  in-flight pose at spawn, `test_ipc_quit_*` failed (49 of 54 pieces at the
  wrong rotation).
- `test_debris`: `test_debris_in_flight_reports` (report of moving and quiet
  bodies, none for settled ones, wake report, unload report, spawn velocity,
  quiet bodies have no impact sink), `test_waiting_debris_keeps_its_velocity`.
- `test_sim_proto`: byte-exact encoder for DebrisMoving, MOVING and
  SaveRequest decoding.
- PR #37's checks in `test_sim_e2e.gd` are unchanged (two comments updated).
- Adapted to the new order (found by CI on the first push, not locally):
  `wiring.TestPersistenceSoak`'s helper expected an autosave SaveResult
  before the GetStats reply that followed its Tick; it may now arrive after
  it, so the helper waits for it when Stats shows an autosave ran (a first
  attempt that relabelled late results failed in CI and was replaced). The
  bridge proof
  (`bridge/proof`) sends and expects protocol version 2.

### Results

Loops: 3 parallel headless Godot processes, 10 runs each of
`test_inflight_debris` (1-minute load 6-10 with other agents' work):

| test | IPC | native |
|---|---|---|
| save mid-collapse (paused Save, then quit) | 30 / 30 | 30 / 30 |
| quit mid-collapse | 30 / 30 | 30 / 30 |
| autosave mid-collapse (SaveRequest) | 29 / 30, then 30 / 30 after the fix below | - (no autosave override in the native library) |

Pieces in flight at the save: 53-55 in every run (54-55 in PR #37's
reproduction); all of them resumed at the reported pose and velocity, no
settled piece fell again, states at load equal states at the save in all 120
save/quit runs.

After the merge of main, CI failed once in the paused-save test (native):
component 110 changed 0 -> 1 between the SaveResult and the Bye, and the
reload showed the Bye's state. Cause (by reading the code, not traced): the
test saved in the same frame it paused; damage from contacts of the last
physics step is reported deferred and was sent after the Save, so the quit
committed it. The save semantics hold (the Save covers what was sent before
it); the test now waits 3 frames after pausing, as a player clicking Save
does. Rerun after that change: paused Save 30 / 30 IPC, 30 / 30 native, and
the IPC autosave 30 / 30 again (3 parallel workers x 10).

The one autosave failure (all pieces "wrong", states differ) was in the test,
by reading the code (not traced): the result of an earlier plain autosave,
held back behind queued chunk frames by the new barrier, arrived after the
test started counting, so the test took it for the answer's result, paused,
and killed the core before the answer was committed; the reload showed the
older autosave. Fixed by making SaveRequest a barrier as well (it now follows
any earlier SaveResult) and counting only results after the answer; then
30 / 30 (the save/quit rows ran on the build before this change, which does
not touch their path).

Full Godot suite once (before the loops): 208 passed, 0 failed, 0 skipped
(ULTRAREAL_NO_SKIP=1). `go test ./...`: all packages ok.

## 6. Not verified / limits

- UNVERIFIED: loading a real pre-version-2 save in the game. The repair is
  covered by Go tests on a synthesized format 1 record (`wiring`,
  `settlement`) and the client's handling of `quiet` by unit tests; no
  end-to-end Godot test with an old save directory.
- UNVERIFIED: the pause-menu Save and the main-menu quit through the UI; the
  tests call the same `SimClient.save` / `shutdown_and_close` paths
  (headless only; windowed runs were left to the agent taking GPU
  measurements).
- The native library has no autosave override, so the SaveRequest path is
  tested end to end on IPC only; the engine code is shared (Go tests).
- A client that dies without Shutdown cannot report: the core's commit on
  connection close stores the last report it got (or none).
- Not measured: SaveResult latency behind queued chunk frames; the extra
  chunk re-issues caused by wake reports during a collapse.
- Not addressed (TASKS): saves whose DEBRIS poses equal the built pose
  (frozen mid-air before PR #31) are still loaded as settled; residents'
  capsules still push debris.
