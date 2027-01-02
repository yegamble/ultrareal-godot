# Eye corners and tied hair at five metres

The dark eye tapers toward the ear in [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.1). In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.73,16.5) that taper almost disappears in deeper shade. The game left a round dot in both profiles. The shader now uses the turn relative to the sightline to recover the existing fold.

The paired strips show ef49731 above the revision. Laptop, suburb 7 at 17.25 h, cameras five metres from the eye pivot. The walker comparison held 20 visible rigs. The speaker scene streamed 25 then 19 shared people around one near rig. Timing uses a fixed crowd below.

![Walk, front, three-quarter and profile](../screenshots/realism/profile-fold-street.png)
![Speaker, front, three-quarter and profile](../screenshots/realism/profile-fold-speaker.png)

## The trial we rejected

The speaker passed in 0/13 original frames and 13/13 revised frames. A wider trial also passed every frame at 16.7% outer contrast, but an independent reviewer caught the persistent squint. Each trio below shows original, wider trial and final at draws 11, 14 and 17. The walker's outer fold still fades in shade.

![Walker then speaker, enlarged three times](../screenshots/realism/profile-fold-detail.png)

Compare three rows at the eye to the cheek five rows lower. From the listed crop pixel toward the ear, measure the first two columns together, then one, then the median of three. Values are median brightness drops.

| Pose | Samples | Eye centre | Corner | Outer fold |
|---|---:|---:|---:|---:|
| Speaker (132,98) | 13 | 35.0 → 33.9% | 25.0 → 27.5% | 0.7 → 10.6% |
| Walker (144,110) | 7 | 21.6 → 21.5% | 2.8 → 7.8% | 1.5 → 1.8% |

The outer drop was 24% and 14% at 6.50 and 7.00 s in the first clip, 24% and −2% at 13.73 and 16.40 s in the second. These include brow shadow and motion blur at unknown distances.

Reproduce the speaker with `--fixed-fps 60 --disable-render-loop -s res://devtools/people_street_profile.gd -- <output> suburb:7 Laptop`. The walker uses the second fixture resident at 1.28 m/s, tick 65, same heading, crop origin (636,358).

## Temple edge

The skin mask thins the roots in front of the ear. Over five columns take the median largest one-row rise divided by the ten-row range. This fell from 64% to 51% at 43° (163,95) and 61% to 51% in profile (148,95). The frontal sample (173,92) worsened from 52% to 55%. The blurrier clips gave 23% and 22% at 14.97 and 13.60 s respectively. The temple contour remains angular and the mouth almost disappears in profile.

![Medium turn at 0, 6, 12, 18 and 24 ticks](../screenshots/realism/profile-fold-turn.png)
![Laptop turn angles, Medium residents in sun and older cast in shade](../screenshots/realism/profile-fold-angles.png)

Moving iris contrast stayed within 0.5 percentage points of baseline. The 37-frame Medium walk retained 19.55% shaded hair contrast.

## Linux cost

Across ten residents, detailed positions and indices matched exactly and shared mesh arrays were byte-identical. Godot 4.5.2 used Vulkan llvmpipe, four CPUs and 1600×900 FSR2. Each run retained five near and 123 shared people. Medians include readback over 24 warmed samples per version.

| Preset | Draws | Primitives | Original → revised, ms | Reversed order, ms |
|---|---:|---:|---:|---:|
| Laptop sun, 75% | 35 | 976,068 | 1,145 → 1,169 | 1,148 → 1,163 |
| Medium shade, 80% | 15 | 325,356 | 1,110 → 1,146 | 1,164 → 1,304 |

Both raw medians rose on each preset. Across 16 adjacent pairs of three-frame blocks per preset, the median change was −10.5 ms on Laptop and +34.9 ms on Medium. The block timings vary widely. Medium needs a hardware retest before drawing a cost conclusion.

No M2-class GPU or Mac was available. The 255.7 ms hitch remains unattributed. The Tier 2 character task stays open.
