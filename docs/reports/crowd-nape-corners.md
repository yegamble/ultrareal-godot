# Clipped hair behind the ear at five metres

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) the close cut tapers continuously behind the ear. [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28) shows that darker sides and a bare crown can coexist. Neither resolves the rear contour well enough to prescribe its shape.

The blue jacket has a receding cut by design. A dark point hung down off-centre. The detailed shell now lifts only low roots between the nape and each ear, fading over three rows. An independent blind review slightly preferred the softer edge of a uniform lift on this resident. That version cut notches in flatter styles.

## Street replay

5fc1611 above, new mesh below. Run `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and `<output> suburb:7 Laptop hold-lid`. Same talking pose, 42° field of view and draw 17. The street varied slightly with one detailed and 19 then 21 shared residents. All 65 eye samples and both profile hair probes across 13 draws passed.

![Front, 43°, profile and 125° crops enlarged twice](../screenshots/realism/crowd-nape-corners-street.png)

For each column in the 320×224 crop, interpolate the first halfway crossing between median luma at rows 95–97 and 106–108. Take the median height over draws 11–23. The rear dip is the lowest point below the line between the endpoints, measured at that point.

| Measurement in pixels | Before | After |
|---|---:|---:|
| Rear dip, x146–164 | 4.60 | 2.33 |
| Largest step between profile columns, x160–169 | 1.59 | 0.93 |
| Largest rear range over time | 1.51 | 0.66 |
| Rear dip using the last hair pixel in a part mask, draws 11–15 | 3.67 | 1.50 |

![Diagnostic hair in red and skin in green, draw 14](../screenshots/realism/crowd-nape-corners-mask.png)

The new regression checks both sides of four heads. A separate sweep used each head's original seed and 1–127. The deepest interpolated half-coverage dip fell from 8.19% to 4.39% of head height. Shared shell arrays matched byte for byte. The new edge still looks too even from behind.

![Four clipped cuts before and after at Laptop draw 0 and Medium draws 24 and 36](../screenshots/realism/crowd-nape-corners-profiles.png)

## Blink follow-up

The [synchronised stress test](crowd-blink-history.md) still makes a black speck. Delaying the same blink from draw 8 to 32 preserves the observed 12-draw jitter phase. Worst dark isolation across six eye patches fell from 117.3 to 11.0 luma levels over the corresponding 21 draws. A separate 318-image Medium run with natural timing and fixed gaze peaked at 12.3. History matters. The cold start and slow recovery remain open. Filters that suppressed the speck also weakened closure, so the shader stays unchanged.

![Early and warmed synthetic blink at equal phases](../screenshots/realism/crowd-nape-corners-history.png)

## Cost

Linux, four CPU quota, Godot 4.5.2 Vulkan llvmpipe. With five detailed and 123 shared rigs, 24 warmed draws per version including readback gave the following medians.

| Preset | Before → after | Draws | Primitives |
|---|---:|---:|---:|
| Laptop sun 75% | 1086 → 1051 ms | 35 | 974,985 |
| Medium shade 80% | 1060 → 1037 ms | 15 | 324,995 |

Paired block differences changed sign on both presets. Median builder thread time for the clipped shell went from 3.00 to 2.57 ms in one run and 2.11 to 2.15 ms in another, with eight batches per version each. No reliable speedup. Only the near mesh build changes. No extra vertices or per-frame work. Software rendering cannot establish M2 or Neo performance.
