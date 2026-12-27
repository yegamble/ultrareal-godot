# Looking aside on a walk

![Five metres in the suburb, original left and revised right](../screenshots/realism/glance-cheeks-street-zoom.png)

[Native crops](../screenshots/realism/glance-cheeks-street.png) · [Street context](../screenshots/realism/glance-cheeks-views.png) · [Five walkers on both presets](../screenshots/realism/glance-cheeks-cast-zoom.png) · [Other light and headings](../screenshots/realism/glance-cheeks-light.png)

In [MOT17-09 at 3.5–4.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5,4.4) the walker in green parts her lips before turning. Her companion keeps his mouth closed. In [MOT17-02 at 12.6–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.6,13.2) the cheek changes in shade but a jaw drop is hard to see. Speech, head angle and changing illumination can all move a lip shadow. These shots support variation and restraint. They cannot determine an exact muscle response.

## First pass and review

The game kept the same pinched corners throughout a glance. Give some walkers a small one-sided change in the shaded crease and adjacent fold. It starts after the eyes and neck, settles while the head is still turned and leaves the jaw alone. Speech takes priority. This changes surface shading, with no new mesh or bones.

![Original, cheek motion alone, then revised lip colour on Medium](../screenshots/realism/glance-cheeks-quiet-zoom.png)

Track the red hoodie on the five-metre depth plane at 60 Hz with `res://devtools/people_five_metres.gd -- <dir> age Medium glance`. Repeat with Laptop. Columns show ticks 0, 6, 18, 24, 30, 42 and 48. In the middle row the moving corner brightened by 9.3, 7.9 and 10.1 levels at ticks 18, 24 and 30. Measure mean Rec.709 luma over 3×2 pixels from x354 at y296, 288 and 286. At x345 the same patches were unchanged.

The independent review still found a coral line under a pale strip. Reduce the excess red in small closed lips and shade the centre below the nose. Compare mean red minus green across the lip and four rows above, in 8-bit display values. For the 9×3 strip centred horizontally at (350,290), starting on that row, excess fell from 16.0 to 7.5 on Medium and 20.6 to 9.8 on Laptop. The capture checks both colour and central crease depth.

For all five faces, narrow the strip to five pixels to fit oblique mouths. Use (350,290), (559,322), (784,330), (1032,293) and (1224,339). Means fell from 17.7 to 12.1 and 20.7 to 14.1 respectively. Every mouth retained a luma dip of at least 21 levels against rows two pixels above and below, allowing two rows of tilt. The reference 9×3 samples gave −0.7 and +3.2 in MOT17-09 and +1.3 in MOT17-02. Lighting and video compression limit comparisons. The game still shows more red.

![Medium and Laptop pairs with the original above each revision](../screenshots/realism/glance-cheeks-glance.png)

## Profile regression

![Held view and eight one-pixel camera steps, baseline then unfiltered trial then final](../screenshots/realism/glance-cheeks-profile-zoom.png)

The first colour treatment caused a flash in `curls Laptop side check-mouth`. In two runs the pixel starting at (329,304) jumped from 81 to 112 to 74 during the pan. Fading the colour and groove earlier as the horizontal footprint widens restored 76, 86, 75 there. The peak step over the patch returned to 11 from 38, below the unchanged limit of 20. Medium stayed at 10. This preserves more of the original colour on oblique mouths.

## Street check

In suburb 7 on Laptop at 17:15, replay the same resident’s own 122-tick walk at his street speed, anchored to his position. Pause at the first spontaneous glance, 0.260 rad of head yaw. Swap shading in place. Draw 16 frames per view five metres from eye height. All six images kept one near rig and 19 crowd submissions with 34 active. The 9×3 excess at (799,488) fell from 14.7 to 12.1, and at (784,488) from 11.9 to 9.9. Both changes held one pixel either way. The profile in flare shows little change.

A reviewer also found the head can turn against the glance while steering. A 90° turn reproduced 14 wrong-side frames. Fading the effect as the head crosses centre cleared all 14 and preserved all 605 straight-walk yaw and cheek samples across the five people.

The next visible issue is the small dark eye centres in shade. The grey hair behind the ear still has a triangular edge. See [Linux results](../../BENCHMARKS.md). Tier 2 Characters remains open.
