# Scalp lighting at five metres

In [MOT17-09 at 16.67–17.33 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.67,17.33) light falls across a close crop toward a darker temple as the head turns. In [MOT17-02 at 13.0–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.0,13.2) the left walker’s crown blends into the side in shade. Neither shows the repeated bright arcs inside multiple simulated scalps. Lighting, scale and compression differ, so the numbers below compare game builds only.

![Front, three-quarter, profile and shaded pairs](../screenshots/realism/crowd-crown-views.png)

Each pair shows c3bb71f above 24d9787. Same five adults, 1600 × 900, native crops at 42° vertical field of view, five metres to each eye-height anchor. Medium front, Laptop oblique, profile and shade. This cast emphasizes receding hair and facial hair.

## Follow the ridge as it moves

In the first Medium walking frame, find the first row below 70 in Rec.709 luma in each column within ten pixels of x262, 614 and 788 on the 880 × 158 strip. For offsets 3–11 take the largest rise above the mean of the two adjacent rows. Use the median of all 63 peaks. A single row gave misleading results when changing resolution.

| Same pose in shade | Median rise | Median steepest silhouette step |
|---|---:|---:|
| Medium at 80% with FSR2 | 5.43 | 69.79 |
| Bilinear at 80% | 2.79 | 62.15 |
| Native resolution | 12.18 | 89.65 |
| Native with TAA | 9.42 | 72.22 |
| Disable skin diffusion everywhere | 1.04 | 76.79 |
| Remove it on the distant crown | 1.00 | 76.79 |
| Retain at least 22% on the crown | 0.93 | 71.29 |

Keep the renderer and upscaler. Removing diffusion globally changed nose and ear samples by 8.5 and 8.9 levels at p95. The last version kept those changes at zero. It eases in over a projected pixel footprint of 1.5–4 mm on the scalp. Review found a discontinuity in the first fade. Align the guard with the start of the smooth curve. The ear chart and backlighting remain independent.

![Sunlit talking turn and walking in shade](../screenshots/realism/crowd-crown-motion.png)

Across 37 walking frames at 1.28 m/s, the median of the frame scores fell from 2.86 to 0.75. The worst fell from 5.43 to 0.93. Over the upper 24 rows starting at y7 of the sunlit profiles, p99 absolute change per frame stayed at 0.93 through the hold and increased from 3.80 to 3.87 during the turn. Independent review found two isolated interior pixels rising or falling by more than four levels in the first four frames. Neither repeated. The area behind the blue vest wearer’s ear remains nearly black, with 81 of 90 pixels below 8 on the held profile. Several eye sockets look hollow in direct sun. Tier 2 Characters stays open.

Run `--path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_five_metres.gd -- <out> age Medium skyline`. This separate regression uses rounded Rec.601 luma against a fixed horizon and the age cast. A brighter trial clipped to white. With the final background near 134, x351 and x1024 gave 3.0 and 4.5 on the original shader, 1.0 and 1.0 on the revision against a limit of 3.0. Missing contrast also fails. All 70 facial tests and the existing lid, resting face, tied hair, jaw, socket, silver beard and receding hair controls passed.

## Linux cost with all 128 people

Godot 4.5.2 on a shared x86-64 EPYC VM with Vulkan llvmpipe. No hardware GPU, M2 or MacBook Neo was available. Five detailed people plus 123 shared walkers. Pan at 1600 × 900 over 14 frames, time the last ten forced draws including readback, reverse order and pool 20 samples per build and preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,172.3 (912–1,706) | 1,112.5 (927–1,558) | 35 | 974,985 |
| Medium, 0.80 FSR2 | 1,650.8 (1,353–1,869) | 1,654.7 (1,301–9,434) | 45 | 1,479,781 |

Laptop median draw plus readback fell 5.1% and Medium rose 0.24%. Medium peaked at 9,434 ms in the first revised run and 1,848 ms in the repeat. All five meshes still used 37,066 vertices and 217,791 indices. Median headless build time per person over 30 batches rose from 42.91 to 44.92 ms. No mesh code changed. Treat these timings as noisy, especially the multi-second outlier.

## Hitch investigation

The Linux sampler now keeps dispatch, collision and debris peak frames once even when they fall outside the slow list. It brackets the longest pedestrian physics callback from its recorded start and duration. Dispatch and debris only have frame-level attribution.

Two native Laptop walks with `python3 tools/trace_walk_linux.py --minute` reached 37 visible people on the normal route. Both recorded each of the three peaks once.

- 8,562 frames, p99 13.13 ms, maximum 83.61 ms including 73.54 ms in the environment. On separate frames the client took 42.89 ms with 42.73 ms in native receive, and one pedestrian physics tick took 22.30 ms with six reused bodies, zero writes and nine interior samples. Godot passed. The combined shell command exited nonzero without a trace failure message, so this run is diagnostic only.
- The independent rerun exited zero. 8,492 frames, p99 15.21 ms, maximum 99.28 ms including 35.27 ms in audio physics and 20.80 ms in pedestrian processing. A 56.44 ms sampling gap covered 10.66 ms of the 10.71 ms pedestrian physics tick. Its bracket cannot establish thread time inside the tick.

Neither walk reproduces or explains the 255.7 ms hitch.
