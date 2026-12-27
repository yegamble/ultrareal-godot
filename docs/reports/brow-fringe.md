# Brows and short hair at five metres

![Under diffuse light, original, first trial and selected brow. Medium above Laptop.](../screenshots/realism/brow-fringe-brows-zoom.png)

In [MOT17-09 at 14.7–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2), the nearer brow has a broad shadow by the nose and thins over the arch. In [MOT17-02 at 13.0–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2), the brow blends into the socket in shade. The original game face had two short, uniformly raised arcs.

## Follow the moving socket

Compare the darkest adjacent pair of rows 3–8 pixels above the pupil to the forehead 9–11 pixels above. Average three columns, once over the pupil and again four pixels toward the nose. In 09 at 14.7, 14.9, 15.0 and 15.2 s the inner dip was 39–51% and the central dip 19–24%. Use the median over one-pixel shifts around (288,138), (232,127), (202,128) and (136,111). These are oblique, compressed views. They suggest which end should be darker. Contrast will vary with lighting. The darker clip is too ambiguous for that measurement.

![Nine-frame pans. Before and after on Medium, then Laptop.](../screenshots/realism/brow-fringe-pan-zoom.png)

Run `people_five_metres.gd` at fixed 60 Hz with the render loop disabled, an output directory and `age Medium bridge`, then `age Laptop bridge`. Track (793,282) and (810,283) one pixel left per frame. The first trial just brought the inner end level with the centre on one brow. The selected shader lowers and feathers the inner hairs and carries some occlusion into the moving socket.

| Across both eyes and nine frames | Medium | Laptop |
| --- | ---: | ---: |
| Smallest inner minus central dip, percentage points | −11.8 → +3.5 | −9.9 → +4.4 |
| Weakest central dip after | 17.1% | 16.2% |
| Strongest inner dip after | 27.0% | 25.9% |
| Peak eye isolation after | 31.6% | 30.9% |

The fixture guards against reversal beyond 3 points, a missing arch below 10% or an inner dip above 40%. The old model failed both presets. In [gaze controls](../screenshots/realism/brow-fringe-gaze-zoom.png), the top row is from the [iris pass](shaded-eyes.md). Open left and right still differ by up to 58 luma levels inside the eye strip. They agree exactly when closed.

## Short fringe

![Front, oblique and side. Columns show baseline, first trial, selected third and flatter experiment.](../screenshots/realism/brow-fringe-style-zoom.png)

The first cut removed scallops but the longest ends still stuck out. Vary width independently of length, tuck the ends against the scalp and blend the normals of eight front locks 32% toward the head. Across four seeds on the same 230 mm reference head, local root height error fell from 2.42–3.78 to 1.24–2.21 mm RMS. Compare each of seven front columns to its two neighbours. The spread of base widths rose from 6.02–6.39 to 7.99–8.67 mm.

![Four trials in the same order per view. Laptop oblique, then Medium profile.](../screenshots/realism/brow-fringe-tip-zoom.png)

The second Laptop example above changes only the brow. In Medium profile the biggest one-pixel step across the aligned fringe went from 13 to 18 in the first cut and 11 in the selected one. On Laptop a single pixel still jumps by 20 levels, up from 15. Peak changes of 3×3 means fell from 3.00 to 2.78 there. Flattening the sides and lengthening some tips raised that to 3.33. Sample 29×19 from (348,286) in Laptop bridge and (794,288) in Medium side, moving left with the pan.

[Five walkers in different light](../screenshots/realism/brow-fringe-cast-zoom.png) · [Glance sequence](../screenshots/realism/brow-fringe-glance-zoom.png) · [Linux measurements](../../BENCHMARKS.md)

## Street replay

![Original and revised repeated twice, front, three-quarter and profile](../screenshots/realism/brow-fringe-street-zoom.png)

[Native size](../screenshots/realism/brow-fringe-street.png) · [Street context](../screenshots/realism/brow-fringe-views.png) · [Opposite profile, original and revised](../screenshots/realism/brow-fringe-reverse-zoom.png)

Repeat the [suburb 7 replay](shaded-eyes.md#street-replay) at 17:15, 122 fixed ticks and 5 m. Alternate both mesh and material on one balding walker. Hold 35 active residents, one near rig and 19 crowd instances. Glare hides the profile, so repeat from the other side in a separate launch with 34 active and the same visible counts. The short fringe comparison uses the controlled walkers above.

Exposure drifts. Compare inner and outer 3×5 patches four pixels either side of (789,470), rows −8 to −4 relative to the local forehead at −12 to −10. The inner advantage went from 3.3 to 7.2 points then 5.2 to 7.5. At (791,470) in three-quarter view it went from 3.5 to 4.6 and 3.4 to 4.3. The other frontal brow barely changes. Separate review still reads a slight smile through the turn. Both sockets look too evenly dark.

## Next comparison

![Laptop grey temple. Baseline, selected, curved flow, constant flow and flattened crest.](../screenshots/realism/brow-fringe-rails-zoom.png)

The grey locks above the ear still look combed into parallel stripes. In a 10×8 patch from (340,294), average over ±1 px shifts and take the median across the pan. Directional coherence (difference of gradient tensor eigenvalues divided by their sum) stayed at 0.86 on Laptop and 0.87 on Medium. Sampled hair in [09 at 6.5–7.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.5) and 02 at 12.9–13.2 s ranged from 0.21 to 0.49 with different cuts, light and compression.

The last three columns are diagnostics only. Bending the fibre path reached 0.76. Holding its coordinate constant reached 0.48 but erased texture. Flattening the crest alone still gave 0.84. Vary the direction of neighbouring tufts while retaining fine detail. Tier 2 Characters stays open.
