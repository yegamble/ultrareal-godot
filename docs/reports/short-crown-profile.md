# Short hair in profile at five metres

In the [previous street replay](fringe-and-profile.md), the top of the silver cut ran level almost to the brow. The front of the cap rose underneath an already raised sweep. [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7) shows the upper locks rolling down to the forehead. The rear of the head in [MOT17-13 around 19.5 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.7) curves sooner as well. The level spans were 12 px in the first profile and 8 and 7 px in the latter two frames. Size, cut, exposure and motion differ across subjects. Those widths describe these particular frames.

The first trial raised the crown by 5 mm. An independent review still saw a square corner at the front. The second raises it by 6 mm at adult scale, centred 8 mm forward, and lowers the outer sweep by up to 3 mm. On the silver head the drop to the upper locks at 0.18 head heights forward rose from 1.24% of head height to 3.99% and then 4.99%. The five-head regression catches the first trial even though it already passed the width test.

## Controlled comparison

![Front, oblique, profile and rear. Laptop before and after, then Medium before and after.](../screenshots/realism/short-crown-profile-views-zoom.png)

[Both iterations on Laptop](../screenshots/realism/short-crown-profile-options-zoom.png) show 66a7966, the first trial and the revision from top to bottom. The controlled views use the same held glance and 42° camera five metres from the walker. These sheets enlarge game pixels by 2× without smoothing. For the pans below, each cell gives median width in output pixels across nine positions, in the same order as the iterations. The final column is the full vertical range of the revised apex.

| View | Laptop | Medium | Laptop / Medium range |
|---|---|---|---|
| [Front](../screenshots/realism/short-crown-profile-front-zoom.png) | 12 → 12 → 10 | 12 → 11 → 12 | 0.12 / 0.43 px |
| [Oblique](../screenshots/realism/short-crown-profile-temple-zoom.png) | 15 → 12 → 10 | 15 → 12 → 13 | 0.12 / 0.23 px |
| [Profile](../screenshots/realism/short-crown-profile-profile-zoom.png) | 21 → 14 → 11 | 21 → 11 → 11 | 0.20 / 0.08 px |
| [Rear](../screenshots/realism/short-crown-profile-nape-zoom.png) | 20 → 15 → 12 | 20 → 12 → 12 | 0.20 / 0.07 px |

The front on Medium still varies most, up from 0.39 px on main. The revised Laptop profile varies more than the first trial (0.10 px). No obvious new ridge appeared as the camera moved.

## Street and motion

![Paused street replay before and after, four angles](../screenshots/realism/short-crown-profile-native-zoom.png)

The Laptop replay held one existing suburb walker at the same street position, set the short style and advanced a walking glance by 122 ticks at 60 Hz. Camera offsets from the gaze were 0, −0.70, −1.50 and −2.27 radians. All 14 captures retained one near rig and 19 crowd residents. Front used the original and revised meshes once each. The other views repeated them in reverse order on the same rig. Each block used 16 draws. Measure its last six.

[Profile and rear in both orders](../screenshots/realism/short-crown-profile-reverse-zoom.png) put the old mesh above the new one, with the reversed pair on the right. Profile widths in draw order were 21, 6, 10 and 20 px. Rear widths were 20, 11, 12.5 and 15 px. Use thresholds 135/140/145 against the wall and 60/65/70 against the trees. Changing exposure and temporal reconstruction limit precision. The siding crosses the oblique outline, so judge that view visually.

The six-pixel result is sensitive to a small raised lock. Repeating at 1.5 px below the apex gives 23.5, 13.5, 16 and 23 px in profile, compared with 15 px in MOT17-09. The forward ledge remains visible. Further lift risks a point. Independent review found no new seam or shimmer in the four views.

[Five short cuts](../screenshots/realism/short-crown-profile-trim-zoom.png) retained median neckline widths of 1.73 px in shade and 1.23 px in side light. [Other residents](../screenshots/realism/short-crown-profile-controls-zoom.png) alternate old and new under Medium sun, Laptop shade and Medium side light. A [tied-hair turn](../screenshots/realism/short-crown-profile-turn-zoom.png) checks an unaffected style over 24 ticks. Motion-compensated hair luma error in the group pan rose slightly from 1.556 to 1.569 levels.

## Reproduction

Run `res://devtools/people_five_metres.gd` with `age Laptop` and `age Medium` and each of `forelock`, `oblique`, `nape` and `crown` at 1600×900. The diagnostic follows columns 800, 802, 804 and 801 respectively minus the pan index. Within ±16 columns and rows 431–449 it interpolates the crossing into two consecutive hair samples, averages adjacent triples and takes the longest continuous run within one pixel of the top. Use the median across three cutoffs, below 130/135/140 on Laptop and above 65/70/75 on Medium. Reject missing or clipped outlines. A previous cutoff of 60 picked up background. The saved pan sheets show positions 0, 4 and 8. The readout uses all nine and runs only in the capture tool.

The change uses existing vertices at build time. [Linux workload and timing](../../BENCHMARKS.md#short-crown-at-five-metres--2026-12-27). Tier 2 Characters remains open. The nape is still blunt, the locks read as parallel grooves and the cheek looks flat in shade. A separate cheek geometry trial barely shifted profile contrast and is excluded.
