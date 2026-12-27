# Curls in front of the ear

![Before on the left, same walker on the right](../screenshots/realism/curly-temple-street-zoom.png)

[Native street pairs](../screenshots/realism/curly-temple-street.png) · [Suburb views](../screenshots/realism/curly-temple-wide.png) · [Five residents](../screenshots/realism/curly-temple-cast.png) · [Five curl variations](../screenshots/realism/curly-temple-variety.png)

At five metres, one pointed lock repeatedly reached almost to the lobe. It read as an outline between two solid surfaces.

## Comparison

- [MOT17-09 at 6.5 and 8.1 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,8.1). One side-lit profile has a soft grey temple beside a lit ear with a distinct recess. The inner ear was 28% and 25% darker than the rim. A later, sharper line near the ear at 16.4 seconds overlaps glasses and a cable. That sample is excluded.
- [MOT17-02 at 10.4 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4). In shade the short cut above the ear blends into the temple. Blur hides the folds. The silhouette is usable, the ear contrast is uncertain.

![Side views, original above, revised below](../screenshots/realism/curly-temple-zoom.png)

[Native crops](../screenshots/realism/curly-temple-detail.png) · [Trials](../screenshots/realism/curly-temple-choices.png)

For the trials, read down from the original through a shared tip, extra shader shadow, baked shadow, a variable arc and the final eased turn. The fixed tip still formed wedges in dark hair. The shader added little over baked shading at this distance. We kept the existing vertex channel and changed how much light reaches the groove, inner fold and canal. This preserves the rim and soft lobe. The selected cut varies with the curl already generated on each side.

The old first tip lay 17.3–35.3 mm below the chord between its neighbours. The fixed tip reached 5.0–11.5 mm. On the final arc, measure the drop from above the ear to the tip instead, then the rise to the next root. At half vertex coverage, scaled to a 230 mm head, the drop went from 20.2–40.4 to 2.9–13.0 mm. The next root rises 2.7–6.9 mm. These are mesh estimates before texture cutout. Across both sides of 127 phases on the canonical female head, the strip builder reversed 297 lower temple triangles originally and 239 on the variable arc. Easing the turn one column farther forward eliminated all 239. The five-seed regression covers the drop, return and shared diagonals.

## Paused samples

In display luma, average three rows across nine columns. Find the darkest adjacent pair in the middle five columns. Compare it with the darker of the two outer pairs. A negative result means the centre is brighter than at least one flank. For white hair use the brighter pair and reverse polarity. The reference profile at (169,138) and (537,168) measured −2.4% and −0.4%. These examples illustrate the absence of a dark tip on one cut. They do not prescribe one value for all hair colours or exposures.

| Lower temple, Medium side light | Original | Revised |
| --- | ---: | ---: |
| Red (352,330) | 19.4% | −7.9% |
| Dark (347,289) | 36.0% | −3.6% |
| Brown (574,333) | 18.3% | 6.3% |
| Dark (788,307) | 28.9% | 3.3% |
| Brown (1038,318) | 14.4% | 10.7% |
| White (1245,317), light excess | 28.6% | 27.8% |

Ear contrast compares the two inner columns with the brighter rim column two or three pixels farther back, again over three rows. The red profile rose from 15.2% to 16.7% and the striped resident from 24.7% to 26.0%. On the dark-haired walker in blue it fell from 11.8% to 8.6%. The white temple still looks angular and its light excess at eye level grew from 29.8% to 36.9%.

## Street and motion

Pause the red-haired resident from suburb seed 7 at 08:15 on Laptop. At each angle swap only the mesh on the same rig. Allow 16 draws per mesh. Distance to eye level was 5 m, camera field 42°, one detailed rig and 21 crowd walkers submitted. In profile the lower tip at (800,460) fell from 19.9% to 10.9%. At three quarters (810,461) it fell from 19.0% to 2.2%. At ±1 pixel the profile ranges overlap substantially (11.9–25.6% and −3.4–24.0%). The oblique sample is more robust (7.7–26.0% and −3.7–8.5%). Differences in the frontal pair are slight, with temporal reconstruction still active.

![Six-tick intervals through a walking glance, original above](../screenshots/realism/curly-temple-turn.png)

For the controlled captures use `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop`, output 1600×900. Use `residents Medium side check-temple check-jaw`, `curls Medium side` and `residents Laptop pan`. For the matched turn use a scratch copy of `residents Medium turn`, tracking subject 0 with look direction (−0.07, 0, 1) over 24 ticks. The newly shortened curl stays connected during the turn. Temple pan RMS across the cast rose slightly from 1.924 to 1.928 luma levels with the same peak of 31. Crown RMS remained 1.504.

Independent review still finds the hair compact in front and some shaded profiles lose the mouth. On the striped resident the two-row lip crease is only 4.7% below the flanks in profile versus 15.7% frontally. The red street profile already reaches 18.4%. Check the lip planes in side light before increasing contrast across the cast.
