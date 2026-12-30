# Short dark hair at five metres

![Front, three quarters, profile and rear three quarters. Original above, revised below.](../screenshots/realism/short-dark-locks-street-zoom.png)

[Native pixels](../screenshots/realism/short-dark-locks-street.png) · [Separate launches](../screenshots/realism/short-dark-locks-fresh-zoom.png) · [Native pixels from separate launches](../screenshots/realism/short-dark-locks-fresh.png). Pairs start with f0a787c. Enlargements use nearest neighbours.

## Highlights in motion

The game showed bright parallel ridges curving down to the ear. Dark hair in [MOT17-02, frames 387–396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.2) and [MOT17-09, 14.9–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.2) held larger areas of similar tone as the walkers moved. The edges still broke up near the temple.

Compare the crown and temple in patches of 5×4 and 4×5 pixels. Fit a plane to display luma with Rec. 709 weights, then divide the RMS residual by the mean luma. Take the median over frames and all nine placements within a pixel. The first clip gave 8.6% at the crown and 8.9% at the temple, the second 7.6% and 9.6%. Different cuts, exposure and compression limit the comparison. The clips do not establish a distance or a threshold.

## How far to soften the locks

[Original, 32%, 39%, 55% and 39% with more scalp showing](../screenshots/realism/short-dark-locks-choice-zoom.png). At 32% the profile change was small compared with variation across draws. At 55% the oblique temple lost its texture. We kept 39% at the darkest end, fading out as the hair gets lighter. Fine strands still follow the original locks. We tried exposing more scalp at the temples. At three quarters on Medium the median hairline shift at luma 55 was just 0.045 px and the sideburn still ended in a point. We kept the original roots.

[Pans at native size](../screenshots/realism/short-dark-locks-pans.png) · [Enlarged](../screenshots/realism/short-dark-locks-pans-zoom.png). Each pair shows frames 0, 4 and 8. Run the [five-metre capture](short-crown-profile.md#reproduction) with `age Laptop forelock check-dark`, then substitute `Medium` and `oblique` in turn. The fixture uses nine one-pixel steps. It checks the median variation of 18 fixed 4×4 patches in rounded display luma and the nine temple patches separately.

| View | Combined before → after | Temple after |
| --- | ---: | ---: |
| Front, Laptop | 17.1% → 10.8% | 13.3% |
| Front, Medium | 20.0% → 13.9% | 16.5% |
| Three quarters, Laptop | 14.8% → 11.1% | 8.1% |
| Three quarters, Medium | 16.1% → 11.4% | 8.4% |

The combined range for these fixtures is 6.5–15%. At the temple alone the lower bound is 6.5%. The original failed the Laptop frontal check at 17.1%. The 55% reduction passed the combined test at 9.2% on Medium in the oblique view but failed at the temple with 5.6%.

## Street replay and limitations

[Original, revised, revised, original](../screenshots/realism/short-dark-locks-order-zoom.png) · [Last six draws of each profile block](../screenshots/realism/short-dark-locks-profilehold-zoom.png). Repeat the [suburb walk](dark-hair-reflections.md) on Laptop at 17.25 h. Give the same 61-year-old walker short hair in colour 0 and hold the pose after 122 steps at 60 Hz. Start in profile, then move to three quarters, front and rear three quarters. For each view, change only the material between versions. Hold each block for 16 draws and sample the final six. Use the video method above in the crop starting at (744,412).

| View and patch origins | Crown in render order | Temple in render order |
| --- | --- | --- |
| Profile (52,29) and (41,42) | 29.1, 23.4, 23.0, 25.2% | 23.7, 21.7, 21.1, 22.7% |
| Three quarters (49,29) and (36,42) | 20.3, 17.3, 17.5, 21.5% | 19.1, 17.1, 16.8, 19.6% |

The four comparisons moved in the same direction in both orders. The two original crown samples in profile differ by 3.9 points, so the size of the effect is uncertain. With separate launches for each material, profile variation fell from 27.9% to 18.7% at the crown and 22.6% to 18.0% at the temple. Three-quarter figures fell from 21.0% to 14.5% and 20.4% to 12.3%. Independent review still found a wet sheen in profile.

The frontal camera cut left [bright flecks](cheek-colour.md#white-flecks-after-a-camera-cut) in both versions. Exclude a placement from all comparisons if any sampled pixel ever exceeded its 3×3 median by 30 luma levels or more. All nine placements survived in the profile and three-quarter patches. Seven survived at the frontal crown (50,29), with 18.0, 11.7, 12.1 and 14.3% across blocks, and 12.5% → 10.2% across launches. Only two survived at the frontal temple (62,30). That sample is too fragile for a conclusion.

At three quarters the transition from hair to skin remains abrupt. Measure the middle half of the brightness change across five rows at (40,42) in a 16×5 patch, correcting for the slope of the edge. The median width was 0.73–0.84 px across blocks and 0.79 → 0.70 px across launches. Four frames from the two clips spanned 1.37–1.85 px. Motion blur may account for some of the difference.

[Five residents in direct light, shade and side light](../screenshots/realism/short-dark-locks-controls-zoom.png) · [Walking turn](../screenshots/realism/short-dark-locks-turn-zoom.png) · [Two-second glance](../screenshots/realism/short-dark-locks-mature-zoom.png) · [Linux measurements](../../BENCHMARKS.md#short-dark-hair--2026-12-28). The triangular fringe, straight rear neck and soft eyes during turns still stand out.
