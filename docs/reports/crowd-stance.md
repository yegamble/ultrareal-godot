# A planted stance and two different hands

[Eight-second matched replay](../screenshots/realism/stance-comparison.mp4) · [128 walkers](../screenshots/realism/crowd-128.jpg) · [CPU measurements](../../BENCHMARKS.md#crowd-and-stance--2026-12-23)

![The speaker opens a palm while the listener raises her other hand toward the backpack strap](../screenshots/realism/stance-comparison.jpg)

## Two street recordings

- In [MOT17-02 at 10.53–11.67 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.5,12.1), the pale blue jacket shifts over stationary shoes. The upper trousers' centre moves from x 478.5 to 482, 485.5 and 489.5 in frames 316, 332, 342 and 350. Both shoe tips move at most a pixel before the step. That gives 11 pixels over 1.13 s, about 4.2% of the person's 265-pixel height. On the 960×540, 30 fps copy, use the dark run at row 370 and the front edges at rows 454 and 469 in x 435–530. Varying the luminance cutoff from 20 to 40 preserves the 11-pixel displacement. This is a projected clothing landmark. It cannot establish foot forces or true 3D pelvis travel.
- [Later in the same recording](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.53,13.47) the purple coat's free elbow opens and returns as the opposite arm carries a bag. The sleeve extends roughly −10, 20 and 2 pixels past the shoulder in frames 376, 392 and 404. The reach takes about 0.53 s and the return 0.40 s.
- In [MOT17-09 at 1.4–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.4,2.8), an adult holds a pink coat across the chest and reaches down to a child with the other hand. The hands stay about 28 ± 4 pixels apart vertically on a 96-pixel figure for 1.4 s. The low hand is partially hidden. Wrist rotations and the pack reach in the simulation are animation choices.

## Matched measurements

The baseline is b311743. The pair has the same camera, lighting, skeletons, clothes, seeds 442 and 803, and 31,524 triangles in both replays. Each speaker gets two different emphases. The elbow leads a palm turn, then a shorter sweep. Listening hands respond to what each person carries. The stance clock is independent of the speaking turn. The pelvis shifts, holds and rolls while the legs solve back to the existing foot anchors.

| Eight seconds at 120 solver updates/s | Pack before | Pack after | Satchel before | Satchel after |
| --- | ---: | ---: | ---: | ---: |
| Largest lateral shift over 136 updates, mm | 13.3 | 71.9 | 12.7 | 70.8 |
| Shift as share of height | 0.80% | 4.36% | 0.71% | 3.98% |
| Speaking wrist pitch range | 10.1° | 36.6° | 9.8° | 33.2° |
| Other wrist vertical range, mm | 5.8 | 484.1 | 7.4 | 96.4 |

No steps or leg reach clamps occurred. Ankle and toe drift stayed below 0.001 mm. An extra fit check sampled 18 pack wearers, using three builds, three body templates and two gesturing sides. The minimum distances from the supporting forearm axis to posed shirt vertices rose from 23 to 42 mm for adults and 15 to 37 mm for children during tuning. The hand axis remained at least 19 mm from the shirt to the nearest millimetre. This checks sampled distances only. The fingers still move as a group and the hand can hover at the strap. The exact repeats of a speaker's gestures and the rigid fingers remain visible in close-up.

## Reproduction

Use [pedestrian_capture.gd](../../game/devtools/pedestrian_capture.gd) on a private display with an isolated save root and log. Run Godot 4.5.2 with `--disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy --path game -s res://devtools/pedestrian_capture.gd -- "$OUT" stance` and use `crowd` for the density check. Copy just the capture script to the baseline for matching views. The comparison has 192 frames per side at 24 fps. The crowd run hashes all 120 sets of instance buffers and saves four 1024×512 frames. The two builds produced the same fingerprint (3404096658) and all four PNG pairs matched byte for byte under Linux software Vulkan. The linked JPEG is cropped for readability.
