# Phase 8.4 · Country map

In **Create world**, choose `small_city` and enter seed **7**. Keep the preset
selected. Press **M**, wait for **Mapping…** to become **Countries**, then select
it. The map fits the whole world. Hover to inspect a province, zoom to see
villages, and choose **Local map** to restore the previous view. The larger
`metropolis` and `region` presets also support this layer. Editing most
generation controls switches the preset to `custom`.

![Small City, seed 7. Valeria and Wenland with their capitals and planned towns.](../screenshots/geography/small_city-7-native-countries.jpg)

## What the symbols mean

The coloured territories, borders and sites describe a **plan**. The background
roads and footprints show what the core actually built. Public works and
border delays describe proposed policies. There are no new roads, delays,
residents or physical buildings at these markers. No new state is saved.

On Small City seed 7, Valeria and Wenland contain six provinces and 20 sites.
The round symbols mark Wenano and Norwick, the two capitals. The square marks
show secondary towns. Small dots show villages.

[Zoomed plan](../screenshots/geography/small_city-7-native-zoom.jpg) ·
[Restored local map](../screenshots/geography/small_city-7-native-local.jpg)

The 32 km `region` preset with seed **42** produced four countries, twelve
provinces and sixty planned sites over IPC. Allow several minutes for the
first survey of a large world. The local map remains usable while it runs.

![Region, seed 42. The four capitals are Coressa, Rivvik, Falev and Garwick.](../screenshots/geography/region-42-ipc-countries.jpg)

The plan uses a coarse survey. One grid cell can contain a small lake or shore
as well as dry land. Godot removes the tint over mapped water. Dry parts of
unassigned cells can remain green, including a square around a pond near the
Small City spawn. A marked centre passed a terrain screen. Building fit, roads
and walking access still need site-level surveys.

## How the core chooses sites

1. A whole-world 1024 × 1024 Overview already samples natural ground for the
   map. The same background job reads the original samples before any
   settlement grade or player edit. The survey uses equal cells up to 256 m
   wide. The centre must be dry, along with at least three of four quadrant
   centres. The survey records moisture, river presence, elevation and the
   steepest grade to a dry quadrant.
2. Work on the largest four-connected land mass. Disconnected islands stay
   unassigned. Prefer separated sites with gentle terrain, moisture, river
   access and room for approaches. A maximum 18% grade applies to national
   and provincial seats. Choose up to four capitals, then expand using
   multi-source Dijkstra with integer penalties for steep ground, height
   changes and river edges. Expand again within each country from its
   capital and up to two secondary centres. A province cannot cross a border.
3. Choose up to four villages per province on land with grade at most 12%,
   leaving at least two cell widths between a village and earlier sites.
   Zero building or population density, no land or no eligible seat produces
   an empty plan with an explanation.
4. Derive distinct IDs for each type of record with `core/seed`. Country
   naming traditions, public works and border delays use streams separate
   from geography. Names are disambiguated without changing the positions.
   One raster defines both sides of each border. See the
   [wire contract](../PROTOCOL.md#geography-preview).

The survey runs only for the three named presets at widths from 2048 to
32768 m. A local crop or lower resolution has no extension. Existing clients
ignore trailing bytes. New clients on older cores retain the ordinary map.

## Reproduce

Run `tools/build_core.sh`, then `tools/test_godot.sh test_geography` and
`tools/test_godot.sh test_sim_proto`. The live test creates a persistent
2048 m world over IPC, opens a partial map between two full map requests,
saves and reopens the world on the native core. Both sessions must agree
on the full decoded layer. For the solver, run
`cd core && go test -race ./region/geography ./proto ./terrain`.

The capture driver uses the real core, spawn, SimMapFeed and MapView without
loading the 3D world. Screenshots were rendered with Godot 4.5.2 Forward+
on Mesa llvmpipe, in an isolated Xvfb display. These are map checks only.
Run with an isolated home and unattended window as follows.

```bash
mkdir -p build/country-captures/home
HOME="$PWD/build/country-captures/home" ULTRAREAL_UNATTENDED=1 \
  "$GODOT" --path game --windowed --resolution 800x450 --audio-driver Dummy \
  -s res://bench/geography_capture.gd -- "$PWD/build/country-captures" small_city 7 native </dev/null
```

Replace `small_city 7 native` with `region 42 ipc` for the 32 km capture.
See [acceptance results](../../ACCEPTANCE.md#phase-84-country-map) and
[measurements](../../BENCHMARKS.md#country-map).

## Integration boundary

This change starts from `13ceae0`. The separate Phase 8.3 city implementation
(`556529b`) was unavailable in this checkout and on the remote. The geography
package consumes natural terrain and uses no city-specific types. Integration
with the six city profiles, physical border crossings and traffic remain open.
