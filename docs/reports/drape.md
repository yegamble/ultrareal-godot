# Tied hair and a steady gaze at five metres

![Previous, first trial and revised walker at 0°, 43° and 90°](../screenshots/realism/drape-street.png)

Each row holds walking tick 65 at 60 Hz. Compare [d5e2fa5](loose-tips.md), the first trial and the revision. Run `--fixed-fps 60 --disable-render-loop -s res://devtools/people_street_profile.gd -- <out> suburb:7 Laptop walker`. Draw 17 at native crop size. One detailed and 19 shared people visible, with some variation in doors and foliage. Draws 11–23 sample temporal reconstruction of one pose.

## Hair against the back

In [MOT17-09 at 7.80 and 8.13 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.80,8.14), the tail falls close to the shirt. Several ends overlap and fade against the fabric. Review of the trial still found a stiff gap. The new mesh accounts for shirt depth and stoop. During a walk, a free tail settles a little farther towards the shirt. A pack or raised hood keeps its space.

![Profile at 4×, same rows, draws 11, 17 and 23](../screenshots/realism/drape-detail.png)

For this background, measure the longest continuous run of foliage (G > B and G > R + 2 in columns 179–195). Take the median within each eight-row band from y 138–169, then across draws. The widest band fell from **10 to 7 to 4.5 px**. The old [tip measurement](loose-tips.md) fell short at the original coordinates in all 13 draws (median lift 3.5 levels). Moving the box four pixels left and two down with the tail gave 9.3 levels and 13/13 over four. This measure depends on registration and background.

A local sweep checked 324 posed meshes across six identities, pack on and off, walking and two conversational turns, nine ticks each. Hair vertices that crossed the shirt, collar or bag along the depth axis flagged 11 poses before and zero after. This samples contact and can miss intersections between ticks. No flipped terminal strips in 688 shape cases. All ten shared meshes matched byte for byte and detailed vertex and index counts stayed fixed.

## Eyes

[MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.11) and [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.74) show a dark centre blending into the upper lid. Three frames apiece gave median iris contrast of 16.7% and 12.0% using `iris_patch`. The six samples span 8.6–19.1%. Exposure, scale and pose differ.

![Matched faces at 5×](../screenshots/realism/drape-face.png)

A sharp dot passed every old lid and pupil check. The new check also requires 8–22% iris contrast and at most 25% adjacent column contrast on the same majority of draws per eye. These are working bounds for this shot. The shader filters pigment separately from reflections and returns some cheek light to the near eye.

| Median iris contrast | Previous | Trial | Revised | Revised joint passes |
|---|---:|---:|---:|---:|
| Front x154 | 27.4% | 22.4% | 21.1% | 13/13 |
| Front x169 | 24.6% | 21.8% | 19.3% | 13/13 |
| 43° x152 | 24.8% | 23.8% | 17.7% | 13/13 |

A prior version passed 12/13 oblique draws, then only 3/13 on a fresh capture after a blink adjustment. The stronger angular response passed all 13, with contrast ranging from 17.3% to 18.5%. All 39 samples still passed the original lid and pupil checks and all 13 profile draws passed the closed mouth check.

## Motion and lighting

![Before and after on Medium through a turn at ticks 0, 6, 12, 18 and 24](../screenshots/realism/drape-turn.png)

Moving iris contrast at the four turn samples was 17.0%, 15.2%, 12.1% and 15.2%. One rejected reflection change left a dark fleck during closure. With a softer lash and the reflection fading through the opening, the worst isolated pixel across eight blink samples fell from 26.1 to 23.7 display levels on Medium. Laptop peaked at 12.2. The limit stays at 25.

![Medium blink frames 10, 14, 18, 23 and 29](../screenshots/realism/drape-blink.png)

![Before and after pairs in Laptop sun, Medium sun and Medium shade](../screenshots/realism/drape-angles.png)

Switching meshes in the same viewport left a dotted outline at the old tail. Independent ten-draw histories removed it. On the separate shaded-hair test, Medium contrast was 19.55%. Laptop shade had a median of 7.5 dark pixels per 21-pixel eye patch and 0.54 percentage points of blue above surrounding skin.

Independent review still found a downcast near eye and overly pointed ends. Close crops also show a smooth cap and little cheek definition. The next comparison should follow the same face from tracking into idle. These samples cannot rule out a visible transition there.

## Full crowd on Linux

Godot 4.5.2, Vulkan llvmpipe, 1600×900 FSR2, four CPU quota. Five detailed and 123 shared people. Same count, settings and geometry budget. Each order measured 24 warmed draws per version including readback. Median milliseconds follow from previous to revised.

| Preset | Draws | Primitives | First order | Reversed | Pooled |
|---|---:|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 976,068 | 1,542 → 1,488 | 1,589 → 1,400 | 1,556 → 1,444 |
| Medium shade 80% | 15 | 325,356 | 1,340 → 1,727 | 1,844 → 1,646 | 1,600 → 1,671 |

Median differences over 16 paired blocks were −68 ms on Laptop and +100 ms on Medium. Medium changed direction with order. The near residents are talking in this draw test. It excludes pose updates. Software rendering and host variance limit the comparison. No Apple hardware measurements.

The initial full suite on d5e2fa5 passed 747/749 Godot tests. High IPC people peaked at 103.10 ms. Laptop native frame 622 reached 258.94 ms, with 200.91 ms spanning three physics steps, including 69.79 ms between callbacks. The 27.05 ms capsule scan made no writes. Local visibility changes reversed their advantage with order. A different capsule loop cost 30.0 versus 28.2 µs with eight active targets among 128. Neither change shipped. The historical 255.7 ms hitch remains unexplained. See [PR #184](https://github.com/yegamble/ultrareal-godot/pull/184) for the final full-suite result.
