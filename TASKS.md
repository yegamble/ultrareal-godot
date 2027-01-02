# Tasks

Triaged by what the player sees, not by creation date (DECISIONS 83). Status:
TODO / WIP / DONE (DONE requires a PR merged to `main` with green CI).
The flat history before this triage is in `docs/archive/tasks-2026-12.md`.

**Rules.**
- Work the highest open item in the highest tier that is not BLOCKED.
  Tier 3 is not worked while tier 1 or 2 has an open, unblocked item.
- A new row goes into a tier when it is written. A row added to tier 1 or 2
  either displaces an existing row (move that one down and say why) or comes
  with the owner's go-ahead.
- Look work needs a capture: no new look row without a screenshot path.
- Verification findings land here as triaged rows. They never create a new
  ACCEPTANCE.md section of their own (DECISIONS 84).
- **Tier 2 is earned** (DECISIONS 208): each tier 1 item closed (PR merged) allows
  one tier 2 item to start. `[owner]` and BLOCKED tier 1 items do not hold tier 2
  back, but they do not earn credit either.
- **A decision is progress only with its artefact** (DECISIONS 208): a script,
  JSON file, test or capture in the same PR. A decision without one is a note.
- **Near-head topology freeze** (DECISIONS 207): no new near-mesh topology work on
  heads, faces, ears, lips or hair (ring layout, contours, columns) until one
  scanned or generated head from the asset pipeline is in the build. Shading, rig,
  expressions and the crowd tier are not frozen.

## Tier 1: blocks the slice

1. WIP **Land the open stack.** #47 (with #48) merged to `main` on 2026-12-25. PR #58
   brings the 41 Highland follow-up commits. No new PR may target a branch other than
   `main` (DECISIONS 85).
2. TODO **[owner] Triage the other open PRs.** #49/#50/#52 form a second stack (region
   sites, roads, atlas), #51 region geography, #55 orphan check, #53/#54 dependabot.
   Land, rebase onto `main` or close each one.
3. WIP **Default preset Medium; settings changes rebuild only what they affect.** PR #56.
4. TODO **Performance gate on the M2 (`tools/perf_gate.sh`).** Assert a per-preset
   floor instead of printing it: Medium 60 FPS average with p95 under 20 ms on
   `neighbourhood_walk` and `forest`; Low 60 FPS; High 30 FPS until the retune lands.
   Reuse `tools/bench.sh` JSON, `--repeat=3`. Exit non-zero on a miss, report
   contended runs as UNVERIFIED (never PASS). GitHub runners have no GPU, so CI keeps
   the CPU-side guards (`test_sim_frametime`, phase timers). Tighten the 250 ms CI
   frame-time limit to the measured p99 plus margin. Every look PR runs this gate.
5. TODO **High retune.** Shadow filter, shadow atlas size, render scale, LOD1 range,
   vegetation shadow cutoff (vegetation ~50 % and shadows ~45 % of the High GPU frame,
   `docs/reports/perf-high-preset.md`). Done when High passes 30 FPS on the gate,
   with before/after captures showing no visible loss at Medium.
6. TODO **Visual scoring harness, first species (oak).** See "Visual scoring harness"
   below. Done when `tools/look_score.sh oak` runs headless or windowed-unattended,
   writes `build/look/<species>/score.json`, and the oak thresholds are recorded.
   Replaces every "Trees look like the references" row in ACCEPTANCE.md.
7. WIP **Damage visuals read as white camouflage.** [PR 82](https://github.com/yegamble/ultrareal-godot/pull/82). Each material now breaks in
   its own way, scored by `game/bench/damage_preview.gd`
   ([captures](docs/screenshots/damage/README.md)). Left: a reference photo for broken
   timber and concrete.
8. TODO **Asset pipeline bootstrap.** Blender 4.5.15 LTS is installed
   (`/Applications/Blender.app`). Add `tools/assets/` with a headless Blender script
   that turns one CC0 scanned tree (Poly Haven / ambientCG) into a Godot-ready glTF
   with LOD0/LOD1 and a baked impostor, plus a manifest (source URL, licence, size).
   Disk budget 200 MB per download, 1 GB for the asset cache, kept out of git.
   Done when the oak scored by item 6 can be swapped for the scanned asset and both
   scores are reported (DECISIONS 80).
9. TODO **[high] Existing saves keep collapsed roofs frozen mid-air.** New saves were
   fixed by PR #31; on load, treat a DEBRIS pose equal to the built pose as unsettled
   (`game/world/debris_system.gd`).

10. TODO **[high] The 255.7 ms frame.** Seen once in a Linux headless walk
    (`tools/trace_walk_linux.py`) with only 1.9 ms of measured world work, then
    re-reported in five PROGRESS entries (23-24 Dec) without a row (DECISIONS 209).
    Done when either a reproduction with phase samples is fixed with a regression
    test, or ten instrumented 60 s walks (`ULTRAREAL_WALK_S=60`, crowd and Laptop)
    show no frame over 100 ms and the CI stall limit guards it; then close it here,
    not in PROGRESS.

### Visual scoring harness

- Fixed views per species: three camera positions (2 m eye level at 12 m, 35° at
  25 m, canopy floor looking up), fixed FOV 60, 1600x900, Medium preset, 11:00 on
  day 172, cloud cover 0.4, no wind, fixed seed.
- Reference frames: `docs/references/look/<species>/` with source and licence per
  frame (CC0 photos or frames the owner supplies). Each reference frame comes with a
  hand-drawn binary crown mask once.
- Metrics per view: silhouette IoU of the crown mask against the reference mask;
  crown coverage (share of crown-bbox pixels that are foliage); luma histogram
  distance (Earth mover's, 32 bins) inside the crown; sky-through-canopy share for
  the looking-up view; mean crown hue and saturation.
- Thresholds are recorded per species in `docs/references/look/thresholds.json` and
  start at the current oak scores, then tighten towards the reference. A run fails
  if any metric drops below its threshold: the harness is a regression gate and a
  score to beat.
- The loop for look work is build → capture → score → fix the worst metric.

## Tier 2: improves the look

- TODO Characters from the asset pipeline: MPFB-class generated humans (CC0 /
  AGPL-exempt output), hair cards, CC0 mocap clips for walk / idle / sit. Procedural
  rigs stay as the far tier. [Procedural comparison](docs/reports/five-metres-posture.md)
  shows where side-lit hair and faces still need work at five metres. The
  [first authored patch](docs/reports/authored-orbit.md) covers adult brows and
  cheeks. [Wider glances](docs/reports/shoulder-follow.md) now carry into the
  shoulders. [Satchel fingers](docs/reports/satchel-rest.md) now follow the
  diagonal, but the wrist bends sharply in profile. The [lifted ponytail](docs/reports/ponytail-arc.md)
  bends now but looks narrow. The dark crown loses detail in shade and the
  lower eyelid can read as a solid line. The rest of the head, hair and body
  still need authored surfaces.
- TODO Forest interior still light: moss and understory layer, darker lower crowns;
  bright patches visible from the forest floor (report C10).
- TODO Far forest beyond the loaded terrain is a flat mottled plane: distant relief
  from Overview heights, canopy to the view distance.
- TODO Leaf-cluster masses read as rounded "pom-poms" with flat lit tops up close.
- TODO Species at the LOD switch: hazel, pine and palm 1.22-1.29 eye-level luma;
  palm and dwarf willow lose coverage at 35°.
- TODO Crown colour and stand shade in the game still FAIL against reference 2
  (bright undersides, dark twig strokes, angular shadows).
- TODO Repeating residential footprints and façades visible in motion (Highland review).
- TODO Night street under the lamps looks flat and evenly beige.
- TODO Reflection probe for glass.
- TODO Window / door head soffits show the exterior finish from inside.
- TODO Oak close-ups show cut-out card sprays; palm fronds from a frond scan (both
  likely superseded by item 8: check before starting).

## Tier 3: later

Not worked while tiers 1-2 have open, unblocked items.

- Skyline cities (towers to ~100 storeys) and dense urban: no generator yet; phase 8.
- Phase 8 regional proposal ([Tern Coast](docs/region/README.md)): R1 site selection
  merged (#49, [astra-01](docs/region/astra-01.md)). Country map merged (#51). R2 roads
  rebased onto `main` as a draft that replaces #50. The atlas (#52) still has to be rebased.
- Planetary: `planet_radius_m` is validated but unused; cube-sphere terrain; phase 9.
- Tectonics and biome map (`seed.Biomes` unused).
- Destruction breadth (barn, concrete, glass-and-steel, cars, neighbour shake,
  sound breaking glass): war-room destruction domain on `feat/destruction-showcase`.
- Core follow-ups: partial re-plan after displacement, sea connectivity for basins
  wider than 512 m, overview of terrain edits, multi-neighbourhood towns, Windows
  runtime verification of the pinned library and SIGPIPE handling.
- Wave 3 follow-ups: GetRoute in the bench walker, Obstacles for debris piles, hip
  roofs in sections, cold vegetation placement, era content, gen-3 snapshot test,
  nightly persist soak.
- Population follow-ups: vehicles and buses, obstacle-aware standing/sitting, city
  aggregate tier, crowd gait in the shader, conversations and props in hands.
- Reload-flake follow-ups: residents' capsules push debris, saves holding a detached
  foundation, SaveResult latency, end-to-end load of a pre-protocol-2 save.
- Game follow-ups: long-session memory, bevelled furniture, audio listening pass,
  windowed Ultra destruction rerun, texture-memory rise attribution (172.7 → 228.5 MB),
  ground measured at Low / Medium / Ultra.
- Vegetation engineering: signal 11 in parallel mesh generation (serial workaround),
  closed-forest spruce neighbour count across chunks.
- Pushed prop restored 0.11 m off on one of two loads.
- Real distribution: Developer ID signing and notarization, Authenticode, AppImage /
  Flatpak.
- [owner] Delete the tool/test worlds already in the player's saves
  (`docs/reports/ui-robustness.md`).
