# Silver beards at five metres

In the [MOT17-09 street clip at 16.40–16.90 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,16.9) the dark hair slopes down from the ear, then turns under the cheek. The earbud lead partly hides it. [MOT17-13 at 20.24–20.60 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.24,20.60) shows the compact jaw against a high collar from the opposite side. Neither resolves a comparable white beard. They inform the shape review only.

![Front, oblique, profile and shaded views at five metres](../screenshots/realism/crowd-silver-views.png)

Each pair shows ba5602d above d977123 at native scale, 42° vertical field of view and five metres to each eye-height anchor. Medium front, Laptop oblique, profile and shade. The other four adults are controls. The cast deliberately overrepresents bald heads and facial hair.

## A straight highlight survived the first fixes

Independent review caught a straight highlight even after the third shader trial curved the colour edge. Thinning the raised shell through the hollow on both cheeks moved them together. Keep the first trial’s taper, existing lip, chin and alpha threshold.

| Version | Side light step | Total contrast | Bright edge moved in sun | Colour minus light in px |
|---|---:|---:|---:|---:|
| Main | 14.4 | 31.8 | — | 0.08 |
| Root taper | 11.4 | 31.6 | 3/17 | 0.74 |
| Rim taper | 9.7 | 32.05 | 0/17 | 1.25 |
| Curved colour | 8.8 | 31.5 | 2/17 | 3.77 |
| Shaped shell | 11.8 | 31.7 | 16/17 | 0.50 |

Run `--path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_five_metres.gd -- <out> age Laptop silver`. Across ten columns starting at (812, 318), average the steepest one-row drop in red minus blue over 17 rows. Compare the first and last two rows to guard against erasing the beard.

For sun, median RGB of 25 held frames with eye anchor (88, 42). Across x99–115, y47–63 compare the first downward red minus blue crossing at 48 with the midpoint of the strongest upward luma step. Report median vertical offset and count columns where the step moved. The midpoint of a quadratic fit to the light edge moved from 0.10 px above its chord to 1.24 px below it.

![Talking turn and walking in shade](../screenshots/realism/crowd-silver-motion.png)

Review covered 77 pairs, including 37 frames each of a talking turn and a 1.28 m/s walk. In the silver cheek window, paused p95 absolute frame-to-frame luma change held at 1. The largest turn change rose from 14.00 to 17.86. No persistent flash stood out. Speech retained 17.46 jaw luma and zero exposed moustache pixels. All 69 facial tests passed.

In shade the same ridge recurs six rows below the crown on walkers two, four and five. The white moustache and beard below the ear still look solid. Tier 2 Characters stays open.

## Pedestrian physics

On #158 two pedestrian physics callbacks took 60.24 and 9.35 ms of a 154.79 ms Laptop frame without writing, acquiring or releasing bodies. The 32.69 ms runnable wait may overlap them. Walks now retain the slowest tick and distinguish reused bodies from empty scans. Check visibility and exact camera range before reading a pose. Still visit every resident and release ineligible bodies immediately.

Headless, 128 identities, six runs interleaving three implementations. Compare original and selected methods over 60 batches of 180 ticks per case per run. Medians include shifting roots in the moving case.

| Visible | Bodies | Previous µs/tick | Revised µs/tick | Change |
|---|---:|---:|---:|---:|
| 37 | 19 | 43.66 | 27.24 | −37.7% |
| 128 | 19 | 51.66 | 34.02 | −33.8% |
| 128 | 128 stationary | 88.07 | 85.81 | −2.4% |
| 128 | 128 moving | 168.83 | 173.87 | +2.1% |

Standalone builds in original, revised, revised, original order gave 37.29 → 25.68, 44.26 → 35.98, 84.49 → 82.99 and 174.49 → 161.48 µs respectively (60 batches of 220 ticks per run). Both comparisons support a mixed-distance gain. The moving results disagree. The 255.7 ms hitch remains unexplained.

## Linux graphics

Godot 4.5.2, x86-64 EPYC VM, Vulkan llvmpipe, 1600 × 900. Five detailed people and 123 shared walkers. Move the camera sideways for 14 frames, time forced draw and image readback for the last ten, reverse order and pool 20 samples for each build and preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,277.1 (996–1,846) | 1,361.2 (1,127–16,396) | 35 | 974,985 |
| Medium, 0.80 FSR2 | 1,740.5 (1,343–2,225) | 1,557.2 (1,221–10,534) | 45 | 1,479,781 |

Laptop median rose 6.6% and Medium fell 10.5%. Only the first revised runs contained multi-second stalls. On the repeat, revised peaks were 2,146 ms on Laptop and 1,866 ms on Medium. The five meshes still used 37,066 vertices and 217,791 indices. Median build cost per person over 30 batches rose from 43.53 to 44.55 ms.

Two extra warmed Laptop comparisons used opposite orders. The first gave 1,114 → 1,290 ms, the second 1,205 → 1,180 ms. Pooled over 40 additional samples each, 1,147 → 1,237 ms is 7.8% slower. Retain this as a possible regression. There was no hardware GPU, M2 or MacBook Neo available.
