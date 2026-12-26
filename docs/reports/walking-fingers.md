# Relaxed hands through a stride

[Matched 1.25 s replay](../screenshots/realism/walking-fingers.mp4) · [Linux measurements](../../BENCHMARKS.md#walking-fingers--2026-12-23)

The left half shows b9fbcc9. The right half shows the same skinned hand curling as the arm travels back and relaxing as it comes forward. The camera tracks the wrist so wrist travel cannot hide a rigid hand.

## Street references

- In [MOT17-09, 4.50–5.50 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.5,5.5), the green jacket's free hand hangs with the fingertips gathered. The palm turns and the fingers separate as the hand rises. The other hand stays at the strap.
- In [MOT17-02, 6.80–7.97 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=6.8,7.97), the purple coat's bag hand stays compact through several steps. The darker, smaller image limits finger detail.

These observations guide the difference between free and supported hands. The recordings do not establish joint angles. The simulation uses the smoothed arm swing with a 100 ms response time and a different resting curl per walker. The thumb turns inward and the outer fingers curl further. A hand steadying a bag keeps its existing pose. The middle and ring fingers still share the outer chains, so they cannot move independently.

## Verification

Use the male preset, seed 88 outdoors walking along +Z at 1.35 m/s from the origin. Record ticks 60–132 every third update at 60 Hz. Aim at the left wrist minus 4 cm vertically from a (0.33, −0.09, 0.47) m offset, 30° vertical field of view, 640 × 360. Crop 360 × 360 at (142, 0) per half. All 25 revised frames matched pixel for pixel before and after caching rest transforms.

The old walking hand kept constant fingertip coordinates relative to the palm. The new test skins the mesh, transforms the caps back into palm space and measures inward travel over two seconds after one second of warmup.

| Hz | Index mm | Middle mm | Ring mm | Little mm |
| ---: | ---: | ---: | ---: | ---: |
| 30 | 13.24 | 17.97 | 17.88 | 12.08 |
| 60 | 13.22 | 17.94 | 17.86 | 12.07 |
| 120 | 13.23 | 17.95 | 17.86 | 12.07 |

Peak index speed was 0.046 m/s at each rate. Both sides returned to rest within a second of stopping. Separate left and right support tests kept the held hand unchanged. This checks one walker's skin and the two carrying modes. It does not establish clearance against every coat or trouser fit.
