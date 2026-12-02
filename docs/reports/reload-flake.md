# Destruction reload flake: the save was taken mid-collapse

Branch `fix/reload-flake`. Date 2026-12-01. Apple M2 (8 cores), 24 GB, macOS 26,
Godot 4.5.2 (headless), Go 1.26. The machine was shared with an agent running a
windowed game for GPU measurements; 1-minute load 3-14 during the loops.

Status words as elsewhere. **FIXED** = cause found and removed, with a test that
catches it. **UNVERIFIED** = not established by a run, with the reason.

| # | problem | status |
|---|---|---|
| 1 | `test_*_destruction_debris_persists_through_reload`: "same component states after reload" (e.g. `112:0->1`) | FIXED in the test: it saved while the collapse was still going on. Not a persistence or ordering bug: the core saved and reloaded exactly what it had, and the client's view at Bye matched it |
| 2 | same test: debris "not asleep in Jolt" | Two causes. (a) the same unfinished collapse: FIXED in the test. (b) a pile that never sleeps: one case traced, a wrecked foundation (52.7 t) simulated as debris on top of light pieces; FIXED in the core (`core/structure`: a foundation is wrecked in place, never debris). Whether the earlier 120 s cases (CI pieces 43-73, local 11 and 84) had the same cause is UNVERIFIED (not traced) |
| 3 | a player who saves or quits during a collapse gets a different building after the reload | NOT FIXED here (documented DEBRIS behaviour); fixed later in `fix/inflight-debris`, docs/reports/inflight-debris.md |
| 4 | impact damage on a foundation brought down the whole house | FIXED (core), found while tracing 2 (b) |

## 1. Reproduction

Tools: `godot --headless -s res://tests/run_tests.gd -- destruction_debris_persists`
(both transports per run) in 3-4 parallel loops, once also next to a
`go test -race ./structure ./stream ./settlement` loop. Temporary tracing (not
committed): every StructuralUpdate / ChunkData received / chunk applied for the
test building with its component states, every impact damage the client
reported (with the body that hit), the client's chunk queue at Bye, which
detached components were not at rest at Bye, and, in the reloaded world, every
damage report and debris spawn.

Before the fix, **5 failing executions out of 250** (about 1 in 50 executions,
1 in 25 runs of the pair), on both transports:

| loop | executions | failures |
|---|---|---|
| single run | 2 | IPC: piece 11 not asleep after 120 s |
| 4 parallel x 6 | 48 | IPC: piece 84 not asleep after 120 s; native: `112:0->1` |
| 4 parallel x 10 | 80 | IPC: `1:1->2, 98:0->1, 112:0->1, 116:1->2, 117:0->2` |
| 3 parallel + `go test -race` x 10 | 60 | none (2 runs where the reloaded client re-dropped debris that hit the building, without a state change) |
| 4 parallel x ~7 (stopped) | 60 | native: "debris 78 at its settled position (off by 0.0585 m)" |

CI: PR #35's first run (native: `112:0->1` and pieces 43, 46, 48, 50, 73 not
asleep, same execution) and PR #36's first run (native: `112:0->1`).
Component 112 is an interior cabinet (kind 16) standing on the foundation
(component 0); `0 -> 1` is "damaged". Pieces 43-73 are among those detached
late (below).

## 2. Mechanism

The test took the set of debris to wait for from the first StructuralUpdates
(a burst over 3-4 frames right after the walls were destroyed), waited for
those bodies to sleep, waited for 90 frames without client events, saved and
quit, then compared the client's states at Bye with the reloaded ones.

1. **The set was incomplete.** In all 102 traced executions it missed 7-31
   detached pieces. The collapse cascades: falling debris hits components, the client
   reports ComponentDamaged, the core's solver detaches more, and their
   StructuralUpdates arrive up to ~1,200 frames (seconds) after the first burst. The test never
   waited for these.
2. **Pieces were still moving at the save.** In 17 of 102 traced executions
   detached pieces were not at rest at Bye (`unsettled ["28(body sl false rep false)",
   ...]`), some of them first asleep and then woken by later falls. A piece
   that has not settled has no DEBRIS pose in the save (PROTOCOL: "a detached
   component without a DEBRIS entry has not settled yet: it is at its original
   pose and the client lets it fall"). The 6 cm pose error (piece 78) is the
   same thing seen through the pose check: it re-settled between the save
   request and Bye, after its earlier report had been saved.
3. **The reloaded world changes itself before the comparison.** After the
   reload the client spawns those pieces at their built positions; they fall
   again and their impacts are reported as ComponentDamaged by the *reloaded*
   client, so the core changes the building in the second session. Traced:
   `reloaded client reported damage: c116 ... by Body2 role 2 comp 74` (74 was
   one of the late pieces). In the failing run with five differing components,
   the session-1 client had received no StructuralUpdate for any of them after
   frame 1066 and nothing was queued at Bye; component 1 (a foundation) had
   health 0.000 after the reload against two reported hits of 0.022 and 0.076
   before the save, and 116 and 117, which stand on it, had detached: the
   re-dropped pieces wrecked the foundation in the second session and, before
   the core fix in section 4, that detached it and what it carried.

Deterministic confirmation (temporary experiment, 3 runs per transport):
destroy the same walls, save 1.5 s after the first debris body appears, reload.
In all 6 runs 54-55 pieces had no pose, the reloaded client spawned every one
of them and reported 2-28 impact damages from them (one on component 112). In
the 3 IPC runs, whose output I kept whole, the building differed within 10 s of
the reload every time (`0:0->1`; `110:0->1`; `1:0->1, 109:0->1, 116:0->1`); the
native lines were cut by my log filter after the damage list.

Hypotheses from the task, by evidence:

- (a) save during the core's solve: **no**. The core applies each event and
  solves it to a fixed point on its actor goroutine before it reads the next
  frame, so a Save after a ReportEvents includes its result; the persisted
  status is installed as stored on load, without re-solving
  (`settlement/layer.go applyRec`). The reloaded states differed because the
  second session changed them.
- (b) client event in flight at save: **no**. The failing runs sent no event in
  the quiet window (`events quiet-end 149 at-bye 149`), and the session-1 client
  received no update for the differing components.
- (c) native-specific ordering: **no**. 3 of the 5 local failures were IPC. CI
  only showed native ones by chance (2 data points).
- (d) "not asleep": **the same root** as far as the test is concerned (bodies of
  the unfinished collapse). See 4 for the 120 s case.

Side finding (not the cause here, documented in the test): Bye and SaveResult
are replies on the control lane, which the core's outbox delivers before
queued bulk frames, so a chunk frame or a StructuralUpdate fenced behind one
(`Outbox.PushControlAfter`) can still follow the Bye. The old test comment
("every StructuralUpdate before the Bye is applied") did not hold. A client
that wants everything delivered must reach quiescence before it saves.

## 3. Fix (test, `game/tests/test_sim_e2e.gd`)

The test now waits for the end of the collapse instead of a snapshot of it:
`_collapse_over` requires, for 90 frames in a row, every component the client
holds as detached to be at rest (a body asleep in Jolt, not frozen, reported;
or a static piece at its reported pose), no client event sent or pending, no
StructuralUpdate for the building, and no chunk data waiting to be applied or
built (timeout 120 s; the forced freeze stays out of reach, so only real sleep
passes). New assertions make the failure modes visible instead of flaky:

- nothing moved and no event was sent between the save request and Bye (names
  the pieces and what they touch);
- the reloaded client spawned no debris body (nothing falls again);
- the state diff names each component's kind and what the reloaded client did
  (events, damage reports, bodies spawned).

The collapse takes 7-31 s of wall time on this machine under load (135 of 136
traced runs; the other is the timeout in section 4). The assertion that every piece must sleep in Jolt by itself is kept.

After the test fix (core unchanged): **321 of 322 executions passed** (3-4
parallel loops, both transports, same machine). The one failure was a pile that
never fell asleep, traced in section 4. After the core fix as well:
**96 of 96 passed** with the final test (4 parallel loops x 12, both transports,
1-minute load up to 36 from other agents' work). The loop before the last test
change had 79 of 80: the failure was my first save-window check, too broad (one
client event about some other object between the save and Bye, the building and
its debris unchanged); it now compares the building itself. Before: about 1
failing execution in 50.

## 4. A pile that never sleeps: a foundation simulated as debris

The one timeout after the test fix (IPC, hunt loop with tracing): 14 detached
pieces awake for 120 s, every one "resting" (in contact, slower than 0.5 m/s)
for 40-113 s without Jolt putting it to sleep. Among them component 1, the
house's reinforced-concrete foundation (6.3 x 0.5 x 6.7 m, **52,763 kg**),
its centre 1.5 m above the terrain, lying on two roof sections (1.3 t each) and a 50 kg
table. Pieces under it never came to rest: the table at a fixed position with
0.1 m/s and 0.1-0.2 rad/s of solver velocity and contact impulses of 1-2 N s
per step; a floor slab pressed between the static foundation 0 and the pile at
0.06-0.08 m/s without moving. Mass ratios of 1000:1 (table) to 8,500:1
(6 kg window frames) in one contact island: Jolt never reaches the sleep
threshold, so the whole island stays awake.

Why a foundation was a rigid body at all: impact damage reaching 1 detached
any element. Debris landing on a foundation reports ComponentDamaged (capped at
0.5 per contact), so two hard hits wreck it; the core detached it and, since
everything on it lost its support, the house standing on it
(`settlement.TestDamagedFoundationStaysGrounded` on the old code: foundation 0
-> 2 and 85 other components detached). The client spawned the slab at its
built pose, half inside the terrain and with debris lying on it; Jolt pushed it
out upwards onto the pile.

Fix (`core/structure`): a Ground element (foundation, slab on grade) is never
detached by damage: `Model.AddDamage` leaves it in place, Damaged with damage
1 (health 0), and the solver does not fail it as Broken; it keeps carrying what
stands on it (the soil under it does). Settlement and `Model.Impact` use it.
Documented in PROTOCOL (ComponentDamaged semantics). `cmd/ultrareal-sim`
`TestExecBinaryPersistenceEndToEnd` caused its collapse by damaging a
foundation; it now breaks walls. Saves that already hold a
detached foundation keep it (detached never comes back). Tests:
`structure.TestGroundElementNeverFalls`, `settlement.TestDamagedFoundationStaysGrounded`
(fails on the old code).

Not established: whether the earlier 120 s cases (CI pieces 43, 46, 48, 50,
73; local 11 and 84) were this. They were not traced; in the local case 84
(a partition) touched only terrain and the building. One more observation:
residents' collision capsules (kinematic, layer 16) are in every debris body's
mask, and in 16 of 16 traced runs a resident touched awake debris of the
collapsing house for 2-302 physics frames per piece; the core does not route
residents around debris piles (TASKS). That lengthens a collapse; no run showed
a resident keeping a pile awake for long. The test's failure message now lists
what each restless piece touches (including `resident`), so the next
occurrence says which it is.

## 5. Player impact

A player can hit item 3: save or quit (Shutdown commits) during the 10-30 s a
collapse lasts, and every piece still moving is stored as detached without a
pose. On reload those pieces appear at their built positions and fall again;
their impacts damage the building a second time, so the reloaded house can
differ from the one saved (deterministic in the experiment above). This is the
documented DEBRIS behaviour, not a regression; fixing it needs in-flight
debris in the save (pose + velocity of moving pieces at save time, a protocol
and store change) or a client that saves only after debris has come to rest.
Recorded as a follow-up in TASKS. The core's persistence and the wire order
were not at fault in any traced failure.

Item 4 was player-visible too: a house could collapse entirely because debris
hit its foundation twice, and the wrecked slab became a 50 t body that kept a
debris pile restless forever (never persisted, simulated every frame).

## How to run

- The test: `tools/test_godot.sh destruction_debris_persists`.
- Loop (headless, both transports per run): run the line above in a shell loop;
  keep at most 4 in parallel on this machine.
