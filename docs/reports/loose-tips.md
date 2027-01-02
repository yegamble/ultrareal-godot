# The last few pixels of tied hair

In [MOT17-09 at 7.80 and 8.13 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.8,8.2), the tail breaks into fine overlapping ends against a light shirt. The [previous walker](tied-tips.md) kept a dark core almost to the cut. The first trial narrowed it but left a hook. The revision lets the outer lock fall past the core and tapers the vertical stagger to avoid folding the last strip.

![Base, trial and revision at five metres, front, 43° and profile](../screenshots/realism/loose-tips-street.png)

Use `--fixed-fps 60 --disable-render-loop -s res://devtools/people_street_profile.gd -- <out> suburb:7 Laptop walker`. Tick 65, one near and 19 shared, draw 17. Doors can vary. Draws 11–23 repeat one held pose.

![Same rows at 4×, draws 11, 17 and 23](../screenshots/realism/loose-tips-detail.png)

Within profile columns 194–203 take each row’s darkest three adjacent pixels by mean display luma (0.299 R + 0.587 G + 0.114 B). Median four-row bands starting at y 160, then median across holds, gave 12.7 / 12.5 / 12.5 / 38.0 before and 12.2 / 11.8 / 20.0 / 40.3 after. Band three cleared band one by four levels in 0 → 13 holds. Both video samples lighten earlier. Backgrounds, scale and exposure differ.

## Inner lids

[MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.11) and [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.74) show shade under the brow toward the bridge. Three frames each gave median contrasts of 28.5% and 34.4% against the cheek using the walker's 3×2 Rec.709 patches. The trial looked slightly squinted. Softer shading raised the two frontal readings and the nearer oblique eye from 24/18/18% to 30/24/23%. The inner lid, outer lid and pupil passed together in 39/39 samples, up from 13/39.

![Same three rows at 5×](../screenshots/realism/loose-tips-face.png)
![Before and after pairs for Laptop sun, Medium sun and Medium shade](../screenshots/realism/loose-tips-angles.png)
![Medium turn at ticks 0, 6, 12, 18 and 24](../screenshots/realism/loose-tips-turn.png)

Across 688 head, clothing, pack and phase combinations, inward curl above 4.3 mm fell from 495 cases to zero. No final strip flipped. Independent review still found a rigid arc, a parallel outer strand and a fixed gaze. The turn samples cannot rule out flicker.

## Rendering cost

Linux, four CPU quota, Godot 4.5.2 Vulkan llvmpipe, FSR2 at 1600×900. Five detailed and 123 shared people. Unchanged mesh counts and weights. Each order timed 24 warmed draws per version including readback. Median milliseconds follow, base → revised.

| Preset | Draw calls | Primitives | First order | Reversed | Pooled |
|---|---:|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 976,068 | 1,522 → 1,470 | 1,590 → 1,591 | 1,537 → 1,538 |
| Medium shade 80% | 15 | 325,356 | 1,433 → 1,594 | 1,671 → 1,526 | 1,560 → 1,536 |

The median change over 16 adjacent pairs of three-draw blocks was +28.5 ms on Laptop and −88.9 ms on Medium. Order effects obscure any hardware cost. M2 and MacBook Neo remain untested.

## Walk follow-up

At 6ba4b20, two of 748 local Godot tests exceeded the 60 ms people limit. High IPC frame 833 took 108.33 ms on people. Of 88.40 ms inside upper-body poses, 88.24 ms fell between nested timers. The Linux trace now preserves the longest whole upper-body step separately from the sum of those gaps.

Native Laptop frame 2226 took 251.81 ms, including 72.85 ms between process and physics, 82.20 ms in eight physics ticks and 68.58 ms on people during process. The slowest capsule scan reused all eight targets. Frame 2233 spent 75.95 ms checking visibility. Neither peak identifies the cause of the earlier 255.7 ms hitch.

Caching the seated height offset preserves live hip, turn and range checks. In 40 alternating pairs of 2,200 scans of 128 residents, median µs per scan changed from 129.6 to 103.0 seated, 105.8 to 94.5 one-third seated and 90.3 to 93.5 standing. With eight targets the change was 27.5 to 27.2. These savings are small beside the stalls. All timing limits stand.

At 2f87531 the sampled Laptop walk peaked at 105.69 ms on people, including one shared pose at 101.40 ms. A 114.85 ms sampling window saw 110 ms of vCPU steal and one throttle. Accounting can lag. Without the sampler, Laptop passed but both High walks failed. Neither run passed the full local suite.

Review also found that a standing 1.75 m capsule stayed that tall after sitting. Resizing in place gave the intended 1.085 m even at an unchanged centre. Checking three heights at five sit weights against the physics server gave correct height and radius in 3/15 cases before and 15/15 after. Repeated poses issue no shape write.

Repeating the scan comparison against the original with resizing enabled gave 123.1 → 117.6 µs seated, 94.9 → 103.4 mixed, 104.6 → 115.4 standing and 28.0 → 28.6 with eight targets. Kept the explicit body validity check. Inferring it from the fit did not reliably improve the common cases.
