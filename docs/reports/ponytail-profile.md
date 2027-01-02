# Tied hair and lower lids at five metres

In [MOT17-09, 7.43–8.13 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.43,8.13) a high ponytail fans out and overlaps the shoulder. At 7.8 s the dark bundle spans 12 pixels in the middle and 10–12 near the shoulder. These are three-row medians at x 365, y 188 and 210, with grey cutoffs from 90 to 100. In [MOT17-02, 15.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.3) loose hair blends into a dark coat in shade. Different cameras and cuts limit the comparison.

Each pair shows fbc03a5 above the revision. The first strip uses the same paused walk at three camera angles, five metres from eye height in the loaded suburb. Laptop retained one detailed rig and 21 shared people. The second strip shows the start and ticks 6, 12, 18 and 24 of a Medium turn.

![Street front, three-quarter and profile](../screenshots/realism/pony-profile-street.png)
![Medium turn](../screenshots/realism/pony-profile-turn.png)

## Shoulder and pack

The gap between the tied walker's hair and nape narrowed from 11 to 8 pixels in the Medium side fixture. Measure the widest light run between dark pixels at grey 120 over x 518–579 and y 344–358 in the 1600×900 frame. The hair now touches the jacket in projection. An unlit part mask separates the two dark surfaces. The middle stayed at 12 pixels and the lower bundle widened from 7 to 8 (red minus green above 70, three-row medians at y 365 and 386). Across 43 phases, depth on the penultimate ring rose from 36–48% to 56–71% of midsection depth. The geometry still uses 148 near and 27 shared vertices for the tail.

![Medium side lighting](../screenshots/realism/pony-profile-side.png)
![Part mask enlarged three times, before on left](../screenshots/realism/pony-profile-mask.png)
![Laptop rear angles](../screenshots/realism/pony-profile-rear.png)

The first fuller ends caught on fabric. Clearance now follows chest depth and the hood. The pack needed a separate bend. A high arc left the ends suspended, and lowering the tips alone missed contact one ring higher during upward glances. The last two rings now turn together. The strips show successive trials from left to right, then matched walking, resting and pack-hidden poses.

![Drape trials without and with pack](../screenshots/realism/pony-profile-trials.png)
![Walking](../screenshots/realism/pony-profile-pack.png)
![Standing](../screenshots/realism/pony-profile-idlepack.png)
![Walking with the pack hidden](../screenshots/realism/pony-profile-inside.png)

In a replay across 16 cast and canonical entries, rays from behind to skinned hair vertices hit the backpack first in 1,371 of 2,496 poses on main, 24 on the first revision and zero after the bend adjustment. A second sweep across eleven intermediate lengths caught one remaining failure. Allowing for head tilt on shorter cuts reduced 589 affected poses on main to zero of 1,232. These are sampled visibility tests. They cannot rule out all intersections. A separate 1,320 samples cleared tees, jackets and hoods. The hidden-pack pose uses the existing loose-hair joint to restore the resting shape within 6 mm. The ends retain some damping indoors, and a small gap still appears above some packs. Fine tips occasionally look speckled.

## Lower lid

The eye fades into the cheek in [MOT17-09, 14.83–15.10 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) and [MOT17-02, 13.46–13.73 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73). A broader reflection on forward glances reduced the strongest remaining shadow three rows below the eye from 35.2% to 32.2% of eye-to-cheek contrast in Laptop shade and 31.5% to 28.6% in Medium sun. The first walker's adjacent-row step in sun worsened from 29.5% to 30.7%. A brighter trial crossed the 31% ceiling and was discarded. The independent reviewer could barely distinguish the lid change at native size. The side eye still loses its outer fold, and the dark ponytail looks rigid against foliage.

![Medium sun then Laptop shade](../screenshots/realism/pony-profile-cast.png)

## Linux cost

Godot 4.5.2 used Vulkan llvmpipe with a four-CPU quota. Across ten cast entries, shared mesh arrays were byte-identical and detailed vertex and triangle counts stayed fixed. Some swept tips changed winding. The median thread CPU time for a detailed mesh was 40.0 → 39.2 ms across 100 alternating pairs with tied hair, with p95 rising from 72.2 to 76.5 ms. Pack release runs on visibility changes.

Each 1600×900 fixture retained five detailed and 123 shared people. Medians include readback over 24 warmed frames per version.

| Preset | Draws | Primitives | fbc03a5 ms | Revised ms |
|---|---:|---:|---:|---:|
| Laptop sun | 35 | 976,068 | 1,227 | 1,215 |
| Medium shade | 15 | 325,356 | 1,230 | 1,335 |
| Medium reversed order | 15 | 325,356 | 1,163 | 1,120 |

The Medium result changed direction with order. This leaves the cost uncertain. There was no M2-class GPU or Mac available. The historical 255.7 ms hitch remains unattributed. The Tier 2 character task stays open.
