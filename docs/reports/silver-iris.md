# Silver hair and shaded eyes at five metres

**Tier 2 Characters remains open.** Compare with 32b445b in the [same 18 captures and four street angles](temple-transition.md#street-replay). All pictures are Godot renders. The public video frames guide the comparisons. Their camera distance, lighting, compression and motion blur differ from the game's.

## A groove across the back of the head

The [previous taper](nape-and-throat.md) had left a horizontal shadow that followed the head like a cut in a solid surface. In six rear views of a silver cut in [MOT17-09 around 7–9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7,9) the longest such shadow ran 0–2 pixels. In [MOT17-13 at 19.5 and 19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.4,19.8) the thinning cuts had no continuous shadow in that patch. Darker curls in [MOT17-02 at 9.7 and 10.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=9.7,10.9) had 2–3 pixels.

At the first Laptop position, the strongest six-column trough was 37.1% darker than both flanks. Removing fine strands left 36.0%. Removing the shell ripple left 36.8%. Removing coarse locks erased the line and most of the fine variation, from 5.62% to 0.90%. The first rebalance shortened the line to four pixels but independent review still saw dark oval patches. A second sweep erased the line but left too little detail. The final pass narrows groups and reduces the bend of the finer shafts through them, reusing both noise samples. The shelter at the nape favours the finer layer. The fade with distance remains.

![Laptop rear view from left to right, original, first rebalance, soft trial and revision](../screenshots/realism/silver-iris-nape-zoom.png)

### Check the shadow and the detail independently

Use the 14×12 patch starting at (779 − pan index, 462) in the crown sequence. Compare two-row means to the darker of the flanks three rows away. Count the longest run more than 20% darker. For detail, subtract the average of four neighbours from each interior pixel and divide the RMS by the patch mean. Using neighbours three pixels away instead measures larger features. The six silver footage samples span 5.5–9.2% for one pixel and 11.1–14.3% for three. These are descriptive ranges for one walker.

| Median over nine positions | Laptop before → after | Medium before → after |
|---|---:|---:|
| Longest horizontal groove (px) | 9 → 0 | 9 → 0 |
| Strongest six-column trough at any angle | 36.5% → 11.9% | 37.2% → 11.9% |
| Fine detail at one pixel | 6.05% → 5.15% | 6.41% → 5.81% |
| Larger features at three pixels | 21.91% → 12.58% | 22.67% → 13.30% |
| Fine / coarse RMS above the groove | 0.33 → 0.42 | 0.33 → 0.44 |
| Width at the neck (px) | 1.29 → 1.69 | 1.59 → 1.75 |

For the angle search, rotate the strip and its two flanks in 15° steps, using bilinear sampling at half-pixel centres inside the patch. For the separate ratio above the groove, move the patch 15 pixels right and 12 up. The fine hair in the Laptop capture still has less fine variation than the silver reference. The [strongest short spatial repeat](crown-margin.md) grew from 12.0% to 15.0% of rear variation on Laptop and 11.6% to 14.5% on Medium. Two diagonal streaks above the ear look too similar. The overall direction now follows the sweep in profile.

![Rear pan at positions 0, 2, 4, 6 and 8, Laptop then Medium, original above revision](../screenshots/realism/silver-iris-moving-zoom.png)

![Profile, same order](../screenshots/realism/silver-iris-profile-zoom.png)

![Front, same order at positions 0, 4 and 8](../screenshots/realism/silver-iris-forelock-zoom.png)

## Light under the eyelid

The iris sits under a dark lash in both [MOT17-02 at 13–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) and [MOT17-09 at 14.7–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2). The surrounding lid is warmer and still separable. In the [aligned 7×3 sample](temple-transition.md) both clips had a median four pixels below 40% of cheek brightness. The simulation had a blue-black pool. The first softer shadow reduced the dark area to 6.5 pixels but made the moving pupil fade. Holding the core darker while the corners catch more reflected light recovered the shape in motion. The second trial left eight very dark pixels. The final version lets more light return from the lower lid.

Across six shaded eyes, the median dark area fell from 8.5 to 7.5 of 21 pixels. Median relative blue excess, the difference between blue and red divided by their sum over each fixed 3×3 iris, went from +7.9% to −2.9%. Median sunlit iris contrast rose from 14.2% to 16.4% and the weakest from 7.4% to 8.0%.

![Shade then sun, each group shows original, softer shadow, darker core and combined result](../screenshots/realism/silver-iris-lids-zoom.png)

![Left, centred and right glance and two closed positions, original above revision](../screenshots/realism/silver-iris-gaze-zoom.png)

![Five residents in sun, shade and profile, original above revision](../screenshots/realism/silver-iris-controls-zoom.png)

![Five short cuts on both presets, original above revision](../screenshots/realism/silver-iris-trim-zoom.png)

Track the eye of the second walker in `residents Medium turn`. Measure the darkest 2×2 core against square flanks three pixels away, relative to the cheek below, taking a median over nine alignments. The regression check requires at least 11% through the turn. The [street samples](temple-transition.md) reach 28–37%. The new result still loses definition as the walker turns.

| Tick | Original | Softer shadow | Combined |
|---|---:|---:|---:|
| 6 | 18.8% | 14.6% | 18.8% |
| 12 | 12.1% | 9.8% | 14.5% |
| 18 | 12.6% | 10.4% | 13.0% |
| 24 | 14.5% | 14.6% | 15.0% |

![Turn at ticks 0, 6, 12, 18 and 24, original above revision](../screenshots/realism/silver-iris-turn-zoom.png)

## Street replay

Laptop in clear light at 17:15. Hold a 61-year-old walker at tick 122 of a 1.49 m/s walk, with the short cut selected for the comparison. Keep the eye pivot five metres from the camera for all four angles. Switch the material on the same resident and allow 16 draws per shot.

![Four street angles, original above revision](../screenshots/realism/silver-iris-native-zoom.png)

![Street crops at native scale, original left, revision right](../screenshots/realism/silver-iris-street.png)

All eight renders submitted one near rig and 20 crowd residents each. In the rear 14×12 patch starting at (783,462), the longest horizontal run fell from five pixels to zero and the strongest six-pixel trough over all angles went from 28.1% to 7.7%. Three street eyes kept their dark centres while losing a cold spot. Align each 7×3 patch to its darkest nearby row and count pixels where blue exceeds both other channels by over four levels. The median across the three eyes and small alignment shifts fell from four to zero.

Independent review still sees paired round sockets and similar brows in shade. Across the six shaded eyes the darkest seven-pixel row averaged 65% below the local cheek at the median, against 52% for the sampled MOT17-02 walker. The front of the chin also blends into the neck. Recheck those changes of plane in direct and indirect light. The silver cut still forms a triangular point above the forehead. Neither the sample counts nor a successful render check establish photorealism.
