# UI and robustness: first-run fixes from verification-2

Branch `fix/ui-robustness`. Covers verification-2 findings 5, 6, 7, 10 and 13,
plus the test runner's user-data leak check. Status words: PASS / FAIL /
BLOCKED / UNVERIFIED.

## 1. Create-world default (finding 5): PASS

- **Cause:** `WorldCreateScreen` built its config with `from_preset("small")`
  and selected dropdown index 0.
- **Fix:** `WorldConfig.DEFAULT_PRESET = "suburb"` (1000 m). The form uses it
  for its initial config and its dropdown selection. `PRESETS` keeps its
  order, so "small" is still index 0 and "suburb" is still index 4.
- **Evidence:** `test_world_config:test_create_form_defaults_to_the_suburb_slice`
  failed before the fix (preset small, 128 m, index 0) and passes after it.
- **Not verified:** none.

## 2. Player leg IK NaN (finding 6): guarded; the trigger was NOT found

- **What I looked for:** a scratch fuzz of `HumanPose.update` with finite
  inputs: 400 bodies (1.0-2.1 m), 300 frames each. The ground under each
  foot was random from 1.2 m below to 0.6 m above the feet, or missing.
  Crouch, airborne, sit, sleep, heading jumps and dt from 0 to 0.2 s were
  all included. It produced **no NaN**. Direct `_solve_leg` cases found two
  real defects, neither of which makes a NaN:
  - A leg pointing along the knee pole (for example straight ahead and
    level, foot forward) has a zero bend vector, and the fallback
    `BACK - dir * dir.z` is also zero for a leg along Z. The bone bases
    collapse, the engine prints "Basis ... must be normalized" (with zeros,
    not NaN), and the foot lands about 1 m from its target.
  - Each bone's front was the bend vector projected off the bone. That
    projection is zero when the thigh or shin is perpendicular to the
    hip-ankle line. Past that point it flips the bone 180° about itself.
    This can only happen when the shin is longer than the thigh and the
    crouch is deep.
- **What makes it stick:** a single non-finite input frame for the position,
  view yaw (`heading`) or floor height. After that, `_last_pos`, `speed`,
  `_pelvis_h`, `_heading_s` and the foot anchors stay NaN on every later
  frame. This matches the observed episode: errors at lines 723-726 on
  every frame, non-finite rig transforms, and a NaN aim. Where the
  non-finite value came from (the player's Jolt body or its yaw) is
  **UNVERIFIED**.
- **Fix:**
  - `_solve_leg`: the bend falls back to the pelvis front, then the pelvis
    up. Each bone's front is now `hinge x bone`, which is unit and
    continuous for every flexion.
  - `HumanPose.update`: non-finite inputs are replaced by the last good
    values. If any output or carried state is non-finite after an update,
    the pose resets to a standing pose (`stat_nonfinite_resets`, one warning).
  - `PlayerController`: before and after `move_and_slide`, and before the
    camera update, a non-finite position, velocity or view angle is
    restored or zeroed. NaN never reaches Jolt or the camera.
- **Evidence:** `test_pose_robustness` has 4 tests: degenerate IK geometry,
  one-frame non-finite inputs, poisoned state reset, and the player
  rejecting NaN motion. The degenerate-geometry test failed before the fix
  (foot 1.033 m off; thigh front flipped). The other three use the new
  guard API and failed to load before it. `test_people` (12) and
  `test_player` (8) still pass.
- **Not verified:** the original trigger. The 2.1 km prop flight may not be
  related to the NaN at all. The strong push is 4 x 250 N·s, which sends a
  4 kg prop at about 250 m/s. This is an inference from reading the code.

## 3. Diagnostics overlay (finding 7): PASS from 1280x720 up

- **Cause:** one label line per core stat with no height limit, an
  unwrapped summary line, and `GameUI` anchoring the panel with no size cap.
- **Fix:**
  - The panel is 460 px wide and places itself at the top right.
  - The summary wraps.
  - Core stats are shown in two monospace columns. Nested objects are
    flattened (`erosion_regions.hits`), integers print without ".0", and
    fractions use 2 decimals.
  - The section is capped at the height left above the tool bar. If the
    stats do not fit, zero counters fold away first ("27 zero hidden"),
    then the section scrolls (and says so).
- **Evidence:**
  - `test_ui_layout:test_diagnostics_overlay_fits_the_window` checks a
    59-field stats document at 1280x720, 1600x900 and 1920x1080. The panel
    stays inside the window and clear of the tool bar, at most 40 % of the
    width, with every stat visible at 900 px and taller.
  - Captures on the real game scene (suburb seed 7, native core):
    `docs/screenshots/ui-robustness/ui-diagnostics-1280x720.jpg` shows all
    59 stats with 27 zeros folded, and
    `docs/screenshots/ui-robustness/ui-diagnostics-1600x900.jpg` shows all
    59 stats unfolded.
  - Capture command:
    `Godot --path game --resolution 1280x720 -s res://devtools/ui_gaps_preview.gd -- <out> suburb:7 diag,load`.
- **Not verified:** scrolling the section by mouse in play. The mouse is
  captured during play, so scrolling only works with a free cursor. At
  1280x720 nothing needed scrolling with the real stats.

## 4. Load world list (finding 10): PASS

- **Cause:** `ItemList` drew "name\ndate" on one line.
- **Fix:** the list is now a two-column `Tree` (World | Last saved). The date
  column is measured to fit a full timestamp. Long names end in an
  ellipsis, with the full name in the tooltip.
- **Evidence:** `test_ui_layout:test_load_list_separates_name_and_date`, and
  the capture `docs/screenshots/ui-robustness/ui-load-list.jpg`.
- **Junk in the player's save directory, NOT deleted** (user data, listed
  for the user). In
  `~/Library/Application Support/Godot/app_userdata/Ultrareal/`, as of
  2026-12-01 16:16:
  - `saves/`:
    - `dbg_world_82325`
    - `loop_world_84474_1` to `loop_world_84474_5`
    - 11 `milestone_*` worlds: `milestone_1796123025`, `_1796125142`,
      `_1796125190`, `_1796128406`, `_1796128469`, `_1796128521`,
      `_1796128771`, `_1796128898`, `_1796129014`, `_1796129298`,
      `_1796129395`
    - each of these has a `<name>.world.json` next to it
    - `suburb-7` is also there. It is the game's default for a bare launch
      and may be the user's own world.
  - `test_saves/`: `autosave_18115_857920793`,
    `destroy_ipc_36101_870092863`, `destroy_native_45905_852411227`,
    `snap_49010_887249829`
  - `test_saves_sandbox/` and `test_world_saves/`: empty
- **Not verified:** none.

## 5. Config gravity reaches Jolt (finding 13): PASS

- **Cause (confirmed):** the config gravity was set only on
  `player.gravity_vec`. Props, debris and fragments fell at the project's
  9.81 m/s². The new test measured a 5 m drop in 1.02 s at a configured
  3.71 m/s², where 1.64 s was expected.
- **Fix:** `WorldGravity.apply` sets the gravity of the scene's physics
  space from the config, in both the game scene and the local sandbox. The
  project default is restored when the scene leaves the tree.
- **Evidence:** `test_world_gravity` has 2 tests. One creates a small world
  at 3.71 m/s² and times 5 m drops of a prop, a debris-role `SimBody` and the
  player against s = g t²/2, within 3 %, with damping off for the bodies.
  It also checks that the default gravity is restored. The other checks the
  sandbox scene. The first failed before the fix.
- **Not verified:** debris created by real destruction is not timed. It is
  the same `SimBody` class in the same space; the test uses a body with the
  debris role.

## 6. Test-harness leak check: PASS

- **Cause:** the runner compared the whole shared user data dir. Another
  worktree's suite writing `test_saves/*_<pid>_*` at the same time failed
  this run.
- **Fix:** `run_tests.leak_report(before, after, own_pid)` classifies each
  new entry:
  - A name with a `_<n>` token that is a plausible PID (at most 4194304)
    other than this run's, and none equal to it, is "foreign": it is
    printed as a NOTE and does not fail the run.
  - A new directory that holds only foreign entries is also foreign.
  - Everything else is a leak of this run: this run's PID, no PID, or
    10+ digit timestamps.
  - The engine's `.recovery_mode_lock` is ignored. Godot 4.5 keeps it in
    the user data dir while any instance runs, and it failed one local run.
- **Evidence:** `test_save_isolation:test_leak_check_ignores_other_processes`.
- **Limit:** a file this run leaks under a name containing another number in
  the PID range would be excused. Tests now write only to the run's scratch
  dir.

## How to run

- `tools/test_godot.sh test_ui_layout`, `test_pose_robustness`,
  `test_world_gravity`, `test_save_isolation`, `test_world_config`
- Everything: `tools/test.sh`
