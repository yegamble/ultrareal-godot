# Hair and lower eyelids in street shade

Tier 2 Characters remains open. The first row of each comparison shows 7767e77. The following rows show this revision. Only game captures are included.

![Front, 43°, profile and 125° at five metres on Laptop](../screenshots/realism/crowd-street-profile.png)

## Lower lid

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) and [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the lower lid usually brightens into the cheek. I tracked one eye through nine frames of each. In overlapping four-column strips at seven offsets, the third row below the dark lash was darker than the second in only 2 of 126 samples. The game showed this reversal in 175 of 273 samples before the change and in 36 and 12 of 273 across two new runs. Head angles, exposure and camera distance differ. These strips are correlated samples.

![Frames 11, 17 and 23 of the front and angled eyes at four times native size, baseline and two reruns](../screenshots/realism/crowd-street-lids.png)

The highlight and under-eye shadow landed within a pixel of each other. Spreading the highlight equally for every gaze left a line at 43°. The near shader now spreads the reflected light farther across the rounded lid as the iris turns aside. The regression requires a drop of at most 5% of cheek brightness **and** eye contrast of at least 35% in a majority of settled frames per eye.

| Eye | Median drop before → after | Median contrast after | Frames passing before → after |
|---|---:|---:|---:|
| Front, x800 | 8.1% → 0% / 0% | 48.9% / 46.9% | 0 → 13 / 13 |
| Front, x816 | 11.6% → 0% / 0% | 42.3% / 41.8% | 0 → 13 / 13 |
| 43°, x792 | 16.2% → 4.9% / 0% | 43.5% / 35.7% | 0 → 8 / 9 |

Each run has 13 frames per patch. At 43° the first run still shows a faint line in some frames. The second approaches the minimum eye contrast. The independent review found a steady pupil in both sequences. The oblique result remains sensitive to frame history.

## Receding hair

In [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28), two adjacent walkers show different scalp coverage. Over seven frames, upper and lower side brightness relative to the temple measured 0.59 and 0.57 on the receding cut, 0.96 and 0.82 on the bare head. The small 3×2 patches make this approximate. [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.26,16.54) shows 0.54 and 0.50 on a closer clipped cut.

In the game two overlapping fades exposed 84% scalp across three consecutive rows. The revised mesh carries dark fibres higher behind the ear and the skin showing through the roots is less red. The first temple extension formed a dark hook. Carrying the tip back over the ear removed the break, but the upper edge still lost 3.21 brightness levels in one row. More scalp now shows through at the outer edge. The five-metre profile ratios moved from 0.98 and 0.80 to 0.94 and 0.74 on both runs. The upper band is still closer to the bare head in MOT17-13. The crown is deliberately bare in this style. From the front it still reads as bald.

![Medium shaded walk at frames 0, 24 and 36](../screenshots/realism/crowd-street-walk.png)

Over the 37-frame Medium walk the upper hair contrast improved from 9.7% to 23.2%. The median peak step was 2.28 levels, up from 1.72 before the change and below the existing 2.70 limit. The total drop increased from 1.79 to 5.07. In morning sun 14 of the 90 hair samples fell below 8/255, up from zero. The minimum was 7.35. The median went from 10.49 to 8.78. The nape midpoint fell from 0.339 to 0.273, inside the guard but below the [previous reference range](crowd-nape-fade.md).

![Laptop morning sun on five profiles](../screenshots/realism/crowd-street-sun.png)

The red-haired walker on Medium has a steeper rise below the iris, from 25.9% to 28.9% of cheek brightness in one row. This is close to the steepest steps measured in the two clips (29.2% and 28.0%). Its five-pixel width is unchanged.

![Medium five-metre residents](../screenshots/realism/crowd-street-cast.png)

The blink still leaves two dark pixels in each eye at full closure. The same artifact is present in the baseline. Compare a held closure with the moving eyelid next.

![Laptop look and blink at frames 10, 12, 16, 20 and 29](../screenshots/realism/crowd-street-blink.png)

## Reproduction

Use Godot 4.5.2 with the native core, an isolated display and the same devtools for both builds. Run from the repository root. For the walk use the same flags with `people_hair_profile.gd` and an output directory followed by `Medium`. Use `Laptop` for sun and `Laptop eyes` for oblique eye contrast.

```sh
ULTRAREAL_TRANSPORT=native "$GODOT" --path game --fixed-fps 60 --disable-render-loop \
  --windowed --resolution 800x450 --audio-driver Dummy \
  -s res://devtools/people_street_profile.gd -- /tmp/street-profile suburb:7 Laptop </dev/null
```

The street tool places a talking subject into an existing outdoor rig at 17:15. Camera and pose are fixed at 1600×900 and 42° vertical FOV. Each angle settles for 11 draws, then saves 13 crops. The first panel shows frame 17. Worker timing, door state and spontaneous blinks can differ. All three captures started with one detailed rig and 19 shared figures.

## Linux performance

On this four-CPU Linux VM the resident update now reads the floating origin once per batch. It preserves double precision up to the final local vector. Membership and sample buffers matched on 33,858 resident records including changes of origin, repeated IDs and re-entry. In two runs of 270 paired comparisons with 128 people, median paired savings were 15.6% and 14.1%. This measures batch ingestion only.

All 80 shared hair shells were unchanged across five seeds, two ages and eight colours. The 80 detailed shells kept the same indices, bones and weights. The render test kept five detailed people and 123 shared figures. No crowd or quality settings changed.

On Vulkan llvmpipe, 16 timed draws per version and preset included readback. After warming up, we alternated builds in ABBA and BAAB blocks. Laptop stayed at 35 draws and 974,985 primitives, Medium at 15 draws and 324,995 primitives. Median draw times went from 1,004 to 1,006 ms on Laptop and 1,010 to 980 ms on Medium. The differences changed sign with block order. These software timings cannot establish a rendering gain on an M2-class GPU. No Mac was tested.

The supplemental headless Laptop walk passed its 100 ms ceiling over 8,392 frames (17.32 ms p99, 76.62 ms peak). The separate crowd trace failed it. With all 128 residents submitted, the 225.35 ms frame included 91.09 ms in five people physics steps and 65.51 ms in people processing. The 50-person run also spiked at 208.33 ms, with 80.28 ms in upper arms. These are different peaks. Trace why physics steps accumulate and why the arm update stalls. The historical 255.7 ms hitch remains unresolved.
