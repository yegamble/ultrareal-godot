# Short hair at the neck

**Tier 2 Characters remains open.** The [previous cut](fringe-profile.md) had regular grooves ending abruptly in a dark line. The throat pinched back just below the chin. An independent review compared the simulation with two street videos. All pictures below are Godot renders. The original in each comparison is af891c3. The street replay uses that revision’s buildings for both versions. Main subsequently added a damaged-wall change in d984d7a. The rebase left the people code and capture script byte-identical.

## Compare the same step

[MOT17-09 around 7 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.5) is useful for the changing angle of the silver hair. Six silver nape samples span 1.61–2.06 pixels from hair to skin. Two thinning cuts in [MOT17-13 at 19.5 and 19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.4,19.8) span 2.30–2.43. Real distances, motion blur, focus, compression and lighting differ. The simulation had similar small height variations along the edge, but a much narrower transition.

| Median of nine positions | Laptop before → after | Medium before → after |
|---|---:|---:|
| Rear edge width (px) | 0.90 → 1.29 | 0.83 → 1.59 |
| Side edge width (px) | 0.80 → 1.52 | 0.67 → 1.78 |
| Longest rear stretch within half a pixel (columns) | 10 → 4 | 9 → 5 |
| Strongest rear repeat, share of local variation | 14.80 → 12.04% | 14.76 → 11.60% |
| Rear crown contrast | 8.52 → 8.62% | 9.42 → 9.52% |
| Largest aligned rear step (levels) | 5 → 5 | 4 → 5 |

Measure across 14 columns centred at (791 − frame index, 483). In each column take average RGB at offsets −4 and −3 for hair and +2 and +3 for skin. Project each colour onto the line between them and interpolate the 20% and 80% crossings around the midpoint. Reject columns with less than 18 levels of colour separation. Require at least ten columns and a median width of 1.0–2.1 pixels across the rear pan. For the side diagnostic use six columns centred at (786 − frame index, 482). Measure repeats as in the [ear and crown comparison](temple-transition.md#short-cut).

## Trials

Left to right, original, a change across the whole back that made the profile more regular, a pale line where the tint removed too much shadow, then the final version. Laptop rear above profile.

![Flow and shadow trials](../screenshots/realism/nape-and-throat-flow-zoom.png)

The broadest rear repeat fell without transferring it to the side. In profile the strongest repeat changed from 14.15 to 14.07% on Laptop and from 13.27 to 13.18% on Medium. Reversing the wave all the way to the ear had raised the Laptop result to 18.13%. Across all 127 phases on one adult head, the final rear spacing ranges from 0.18 to 1.90 times the regular column pitch with no reversal.

The largest tips made a dark tab. The next trial softened the roots but left too straight an edge. The final version moves the ends of two small groups with the sweep. It keeps the direction near the ear and varies the spacing over the back. Tint and shadow are separate, preserving cover on the crown. Laptop above Medium.

![Original, longer tips, light transition and combined cut](../screenshots/realism/nape-and-throat-nape-zoom.png)

![Rear pan at positions 0, 2, 4, 6 and 8. Original above revision for each preset](../screenshots/realism/nape-and-throat-moving-zoom.png)

## Jaw and neck

In the neutral hm08 reference the front of the throat advances 3.51 mm between 13.8 and 6.44 mm below the chin, scaled to a 230 mm head. The silver walker's surface went backwards 3.87 mm. It now advances 3.27 mm. Across ten capture heads the median sharpest turn through the first five centreline points fell from 86.84° to 45.78°. Skin weights stayed identical. The lower beard followed the skin, with a maximum weight change of 0.0036 in the separate 14-head check.

The first wider shadow improved the chin but left a bright line three pixels lower. The mesh already carries the shadow across the change from head coordinates to trunk coordinates. The upper throat discarded it. Keep the darker of the existing neck shadow and the interpolated jaw shadow, with enough light to leave the collar and jacket values untouched. Shift the sheltered region back from the projecting chin.

Left to right, original, geometry alone, the bright seam, a correction that left a band on the front of the neck and the final taper.

![Chin trials](../screenshots/realism/nape-and-throat-jaw-zoom.png)

In the 960×540 MOT17-09 frames, average six adjacent luma values and compare with the same strip three pixels lower. With zero-based (x, y) starts of (174, 159), (309, 169) and (336, 176) at 6.5, 7.0 and 7.1 s the changes were −6.5, −8.6 and −19.9 levels. In the game start at (807 − frame index, 496). Take the median change over nine positions. The guard allows −25 to +6 in this lighting.

| Throat step in luma levels | Laptop | Medium |
|---|---:|---:|
| Original | +11.67 | +13.83 |
| Wider shadow alone on revised geometry | +21.67 | +21.00 |
| Untapered shadow | −1.50 | −2.17 |
| Revised with taper | +1.67 | +1.67 |

In the same three frames of the walker, a three-pixel square under the jaw is 36–41% darker than one at the chin. The angle of the sun differs. In the game the difference rises from 0.8 to 10.1% on Laptop and from −1.1 to 7.7% on Medium. Use the median over one-pixel shifts at (816 − frame index, 494), sampling again six pixels left and two down. Separation is still weak. The frontal view showed why the profile alone was insufficient.

![Profile pan at both presets, original above revision](../screenshots/realism/nape-and-throat-profile-zoom.png)

## Feedback from the street view

The first correction passed the side checks. An independent reviewer flagged a horizontal band on the same neck in the frontal and three-quarter replay. In the frontal pan, average 12 columns at x = 794 − frame index. Find the largest rise from one row to three rows lower, starting at y = 496 through 506. The median over nine positions went from 8.42 to 35.75 levels on Laptop and from 10.17 to 31.00 on Medium. A separate guard now limits the rise to 24. Taper the three existing rings below the jaw and bring light in from the sides. The median rises are now 16.17 and 12.25 respectively, still higher than before the geometry change.

![Front, original, wider shadow, rejected band and revised taper. Laptop above Medium](../screenshots/realism/nape-and-throat-collar-zoom.png)

## Other residents and motion

Treating the dark and silver cuts alike failed the existing trim check. The middle resident in shade went from 1.67 to 2.40 pixels against a 1.80 limit. Fade the added skin coverage in with the existing light-hair roll, preserving the darker cuts’ own taper. The revised widths are 1.73 in shade and 1.23 in side light, with peak aligned changes of seven and five levels.

![Five short cuts in shade and side light, original above revision](../screenshots/realism/nape-and-throat-trim-zoom.png)

![Five residents in sun, shade and profile, original above revision](../screenshots/realism/nape-and-throat-controls-zoom.png)

![Turn through 24 ticks, original above revision](../screenshots/realism/nape-and-throat-turn-zoom.png)

## Street replay

Use the [same 18 render checks and suburb replay](temple-transition.md#street-replay). Laptop at 17:15, clear sky, short silver cut, walk speed 1.49 m/s held after 122 ticks. Aim at the eye pivot from five metres at four yaw offsets of 0, −0.7, −1.5 and −2.27 radians. Draw 16 times per mesh. Use controlled pans for direct comparisons as lighting and upscaler history evolve on the street.

![Four angles, original above revision](../screenshots/realism/nape-and-throat-native-zoom.png)

![Street crops at native scale, original left](../screenshots/realism/nape-and-throat-street.png)

All eight images have one detailed resident and 19 in the crowd. The rear transition went from 0.93 to 2.08 pixels. The longest straight stretch grew from five to eight columns. The independent review accepted the taper in both frontal and three-quarter views. Under magnification the frontal gradient still ends a little too evenly. The strongest repeating pattern in six silver hair samples from MOT17-09 accounts for 6.2–13.8% of local variation (median 7.8%). The two thinning cuts in MOT17-13 have less definition and measure 3.6–4.8%. The rear repeat in the replay dropped from 20.08 to 19.20% while the profile increased from 9.95 to 10.61%. Even in the revised rear view, locks look stamped in rows. The most visible remaining issues are those rows, the dark eye sockets and the flat cheeks. The first and fourth residents also have very similar pointed temple shapes.
