# Short hair in profile at five metres

Tier 2 Characters remains open. The [previous street comparison](fringe-and-profile.md) shows a long, level edge above the ear in the side and rear views. It persists across the light café doorway and dark trees. The swept locks and the short crown both raised the front. This trial keeps the sweep and rounds the crown with a 5 mm rise centred 8 mm forward at adult scale.

## Evidence before the workspace interruption

Compare the longest continuous span within one pixel of the top. Interpolate the edge crossing in each column, average three adjacent columns and take the median over three luma thresholds. At 1600×900 use the existing five-metre `age` pan and align all nine positions. The Linux Laptop fixture has a light background, with cutoffs 130, 135 and 140. Use the centre columns 804 in profile, 801 behind and 800 in front, subtracting the pan index. The corresponding `nape`, `crown` and `forelock` runs passed with unchanged geometry counts.

| Laptop median | 66a7966 | Crown trial |
|---|---:|---:|
| Profile | 21 px | 14 px |
| Rear three-quarter | 20 px | 15 px |
| Front | 12 px | 12 px |

The revised apex moved through 0.10 and 0.11 px vertically in the profile and rear pans. Independent review still found the forward corner somewhat square. [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7) showed a 12 px profile. Two rear samples in [MOT17-13 around 19.5 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.7) spanned 8 and 7 px. The video subjects differ in head size, style, exposure and motion. These are observations specific to those frames.

The change uses the existing short hair vertices at mesh construction. The near walker retained 7,118 vertices and 13,907 triangles. No frame-time or hardware improvement has been established. A separate cheek relief experiment barely changed profile contrast on Laptop (1.94% to 1.95%) and Medium (2.24% to 2.25%) and is excluded.

## Repeating the silhouette measurement

The five-metre capture tool now reports the median span and the range of apex heights across nine frames for each short-cut pan. This readout is diagnostic. It adds no draws or gameplay work. Use `age Laptop` and `age Medium` with `forelock`, `oblique`, `nape` and `crown`. A missing or clipped outline makes the readout unavailable. The existing image checks still run.

Follow x = 800, 802, 804 and 801 respectively, minus the frame number. Search ±16 columns and rows 431–449 for two consecutive hair samples. Interpolate the first crossing from unrounded luma. Use values below 130/135/140 on Laptop and above 65/70/75 on Medium. The earlier 60 cutoff picked up the Medium background above the forehead. Average each adjacent triple of heights. Use the longest unbroken run within a pixel of the highest point, then take width and height medians independently across the three cutoffs. Vertical range is the maximum height minus the minimum.

An independent read of the existing [front](../screenshots/realism/fringe-and-profile-front-zoom.png), [oblique](../screenshots/realism/fringe-and-profile-temple-zoom.png) and [profile](../screenshots/realism/fringe-and-profile-profile-zoom.png) sheets sampled one pixel per 2×2 block in the second and fourth rows. These are **baseline** frames 0, 4 and 8 from 66a7966. In both presets the median profile span was 21 px and front span was 12 px. The oblique median was 15 px on Laptop and 14 px on Medium. In the latter view the apex varied by 0.46 px across the three saved frames, versus 0.04 px on Laptop. Check all nine positions for shimmer on the revised cut.

## Still to verify

Recover or repeat the game-only captures. Check the new silhouette from the paused street camera in both orders, other short cuts, a moving turn, side light, shade and Medium. Run the complete local suite on the final revision and remeasure the populated walk and 128-person stress scene. The historical hitch is still unresolved. No physical Mac was tested.
