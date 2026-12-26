# How a backpack sits during a stride

![Matched rear and side views before and after fitting the strap and pocket](../screenshots/realism/pack-pocket.jpg)

The dark bag in [MOT17-09 at 5.4–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.4,6.1) carries curved zip lines and smaller pockets that project from the bag. In [MOT17-02 at 6.8–7.7 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=6.8,7.7), a separate flap overlaps the blue bag and its strap tracks the coat. These are shoulder bags. The backpack design takes the visible layering and fasteners from these examples. The measurements below are from the simulation.

The top row shows c3f2be0. The lower row adds a raised pocket, a zip with a pull, and a narrower gap beneath the unloaded strap. Pocket depth and shape vary with the appearance seed. The supporting hand retains its existing grip. The first fit cut the side gap to two pixels but clipped through the front of the jacket. The final fit leaves more room over the chest. An equivalent loose strap remains possible on the gripping side when the hand drops.

For reproduction use the female preset, seed 442, outdoors, walking along +Z at 1.35 m/s from tick zero at 60 Hz. At 640×360 and 30° vertical FOV, aim at the walker position plus (0, 1.11, −0.16) from an offset of (1.16 sin a, 0.16, −1.16 cos a). The views use ticks 60, 117 and 98 at angles 0, −0.65 and 1.2 radians. For the last view count light neutral background pixels after the first dark strap pixel in each row of x 100–204, y 135–229 (8-bit red below 45 for the strap, red above 110 and RGB range below 8 for the background). This is a silhouette check, not a physical distance.

Across the 95 rows the background count fell from 471 to 173. The widest opening fell from 13 to 5 pixels. In 18 sampled poses the pocket extended 19.9–20.0 mm beyond the pack shell along the spine's local depth axis. A new test checks that projection, the overlap in depth and the near vertex budget. [Linux costs](../../BENCHMARKS.md#backpack-pocket--2026-12-23).
