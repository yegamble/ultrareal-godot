# Black hair at five metres

![Suburb in afternoon light, original above and revised below](../screenshots/realism/dark-hair-reflections-street-zoom.png)

In [MOT17-09 at 14.9, 15.0 and 15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.2) there is a broad reflection on the dark hair beside a bright forehead. In shade, [MOT17-02 frames 387, 390, 393 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.2) retain a lighter crown and dark sides. Two small hair patches averaged 21% and 43% of adjacent forehead luma respectively, taking the median over each sequence. Skin tone, blur and exposure differ. In the [previous game captures](forehead-and-temple-transition.md#next-comparison) the black cut lost nearly all interior detail.

![Laptop front and Medium three-quarter pans at positions 0, 4 and 8, before then after](../screenshots/realism/dark-hair-reflections-black-zoom.png)

| Median of nine positions | Front on Laptop | Oblique on Medium |
| --- | ---: | ---: |
| Hair relative to forehead | 2.5% → 13.8% | 2.9% → 14.3% |
| Hair pixels below 8/255 | 100% → 0% | 100% → 2.5% |
| Local luma standard deviation | 0.9 → 3.5 | 1.2 → 4.2 |

For the [five-metre pan](short-crown-profile.md#reproduction), append `check-dark` after `forelock` or `oblique`. The regression tracks 4×4 patches on [both presets](../screenshots/realism/dark-hair-reflections-pans-zoom.png). The table uses a wider sample. Average 5×4 crown and 4×5 temple luma, divide by 5×4 forehead luma. Start at (798,442), (811,442), (798,453) or (801,442), (787,453), (803,454) respectively, subtracting one column per frame. The peak change in consecutive aligned 3×3 means rose from 0.4 to 0.8 and 0.3 to 0.4.

[Trial columns](../screenshots/realism/dark-hair-reflections-trials-zoom.png) show original, extra shine, stronger diffuse return, bright crests, combined shine and diffuse, then the chosen lower diffuse return. Shine alone added blue streaks. The stronger diffuse version lost the outline against the dim wall. On rows 452–462 in nine oblique frames, anchor on the first old pixel below 8. Compare three columns starting there with columns three to five pixels outside. The revised edge was brighter than the wall in 2 of 99 strips versus 33 in the stronger trial. It still nearly disappears at the end of the pan.

[Street replay, original, revised, revised, original](../screenshots/realism/dark-hair-reflections-order-zoom.png). Use the previous [suburb setup](forehead-and-temple-transition.md#street-check) with colour 0. The front ratio rose from 7.5% to 15.9% in the first pair, and from 9.8% to 17.2% in the reverse pair. Oblique changed from 7% to 16% and 12% to 18%, profile from 14.1% to 20% and 14.2% to 21.5%. Use medians over the last six draws and 5×5 samples in the 112×113 crop starting at (744,412). The three centres in each view are (52,31), (64,32), (56,46) in front, (51,31), (38,44), (59,46) oblique, and (54,31), (43,44), (68,46) in profile.

Bright specks above the ear decayed with draw order. Over the four blocks, the counts on the final draws were 10, 7, 5 and 4, including the last return to the original material. Count pixels at least 30 luma levels above their 3×3 median in rectangles (41,37,14,12), (34,44,7,16) and (36,60,8,6) in the profile crop. A [separate launch directly in profile](../screenshots/realism/dark-hair-reflections-cut-zoom.png) at the same pose and camera with the original material yielded zero across all six sampled draws. The top row follows a camera cut and the bottom row starts in profile. This suggests a history effect. The reset path remains unverified.

[Five walkers](../screenshots/realism/dark-hair-reflections-controls-zoom.png), [tied hair under three lights](../screenshots/realism/dark-hair-reflections-tied-zoom.png), [turn](../screenshots/realism/dark-hair-reflections-turn-zoom.png) and [silver controls](../screenshots/realism/dark-hair-reflections-combined-zoom.png). The scalp and loose hair now retain more light. The separate tied tail keeps its original shading. Deep shade still loses most of the texture. The squared fringe tips and flat iris remain visible. [Linux costs and hitch traces](../../BENCHMARKS.md#dark-hair-reflections--2026-12-28).
