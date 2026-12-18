# Tern Coast on the country map

The [road trial](region-roads.md) and [country plan](geography.md) now
share a map. Follow the coral road north from Ternwick through Merefield
to Highfold. The diamonds identify built sites. Each has a local street
and a house. The circles, squares and dots mark proposed settlements.

![Seed 7. The road from Merefield to Highfold crosses the border between Doleria and Dolland.](../screenshots/region-atlas/seed7-countries.jpg)

[Zoom at Merefield](../screenshots/region-atlas/seed7-zoom.jpg) ·
[Return to the player at Ternwick](../screenshots/region-atlas/seed7-local.jpg)

## Two route layouts

| Seed | Ternwick | Merefield | Highfold | Planned sites |
|---|---|---|---|---:|
| 7 | Doleria | Doleria | Dolland | 20 |
| 42 | Normark | Normark | Normark | 21 |

![Seed 42. The road bends around the lake, with all three built sites in Normark.](../screenshots/region-atlas/seed42-countries.jpg)

The site owner is the country displayed at the built junction. The country
survey uses 256 m cells in this 4096 m world. Unassigned shoreline cells
can leave green patches around water. A road crossing the border carries
no enforced delay. The plan has no effect on route cost or construction.

## Reproduce

Set `GODOT` to Godot 4.5.2. From the repository root, run the following
checks. Each command creates an isolated temporary project and builds
the tagged core for IPC and native. The normal game and player saves stay
separate. Ordinary world creation still uses the existing settlement.

```bash
tools/region_trial.sh --map-only seed=7
tools/region_trial.sh --map-only seed=42
```

For images, use a Forward+ display. The command writes `countries.jpg`,
`zoom.jpg` and `local.jpg` under each transport directory. It draws the map
without a 3D viewer. To check collision and streaming, run the separate
player journeys.

```bash
tools/region_trial.sh --map-only seed=7 "capture=$PWD/build/atlas-7"
tools/region_trial.sh seed=7
tools/region_trial.sh seed=42
```

## What the checks cover

- The ordinary map tests exercise all four combinations of optional country
  and road layers. A truncated geography trailer now completes the request
  with a decode error and discards partially decoded terrain and roads.
- The [tagged map check](../../game/bench/region_map_check.gd) compares
  road points with the core, checks paving dimensions and grass exclusion,
  looks up provinces at planned and built sites, and checks that switching
  back restores the player position, follow mode and scale.
- The map worker returns separate RGB terrain, LA8 water and RG8 road
  distance data. The water mask covers the whole map. The road texture
  covers a smaller rectangle at one metre per sample. Main-thread code
  installs them after the worker finishes.
- The seed 7 IPC and native images above matched byte for byte in all
  three views. The seed 42 image comes from native. These are Godot 4.5.2
  Forward+ captures on Mesa llvmpipe in an isolated Xvfb display. The
  [High hardware comparison](region-roads.md#remaining-performance-gate)
  remains open.

See [measurements](../../BENCHMARKS.md#combined-regional-map) and
[acceptance results](../../ACCEPTANCE.md#combined-regional-map).
