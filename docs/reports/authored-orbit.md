# Fitting brows and cheeks at five metres

In the [last comparison](lid-shadows.md), a dark bar still joined the brow to the eye in side light. In [MOT17-09 at 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4), a narrow strip of skin catches the light above the moving lid. The woman in blue in [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) has a softer, broader eye shadow under the tree. These are similar pixel scales. Camera distance and light are unknown.

This Tier 2 Characters pass prioritised the existing five-metre comparison and full crowd over new haircuts within a three-hour budget. Each pair shows 1258ae2 above 831aa5b. Start with the [native crops](../screenshots/realism/authored-native.png). The enlargements below show the pixels at 3×.

![Laptop, shade then daylight](../screenshots/realism/authored-laptop.png)
![Medium, daylight then side light](../screenshots/realism/authored-medium.png)

## From the asset to the face

Blender sampled the [CC0 MakeHuman base head](../../game/assets/LICENSES.md) on a 4 mm grid. The 336 depths average both sides and bridge the eye opening with a shallow arc. The near mesh builder aligns this patch with each eye, limits the correction and tapers it toward the nose, temple and lower cheek. The blend grows from age 18 to 22. The existing rig, vertex count and skin shader stay in place.

On ten heads, interpolate across the rings, then vertically, normalising head height to 230 mm. These are profile estimates. At 32 mm from centre, subtract depth 9 mm above the eye from depth 20 mm above. At 44 mm from centre, subtract depth 10 mm below the eye from depth 24 mm below.

| Surface | Brow projection | Cheek rise |
|---|---:|---:|
| Baked reference | 2.53 mm | 2.85 mm |
| Previous mean | 10.05 mm | 1.57 mm |
| Trial at 75% | 4.34 mm | 2.21 mm |
| Final mean | 5.51 mm | 2.07 mm |

At 75%, the cheek range shrank below half a millimetre and the brows looked alike. A separate reviewer preferred 60% but found round dark eyes. Keeping more of the individual contour within 9 mm of the eye softened those spots. Final cheek rise spans 1.66–2.42 mm.

The older bilateral test follows a sloping meridian at different heights. Its 7–13 mm target required the overhang. At those heights the grid spans 1.21 mm at x = 32 mm. The revised 2–7 mm band keeps a distinct rim, rejects the three old profiles and retains the symmetry check. The added ten-head test also rejects a flat face or a loss of variation.

## What moved in the image

The [lid ridge](resident-portraits.md) relative to skin on the centre walker rose from 2.8/13.4% to 11.7/13.7% on Laptop and from 5.3/6.8% to 13.8/10.2% on Medium. One MOT17-09 eye gave 5.6–10.5%. Some new ridges are too bright. The [shadow at the corners](lid-shadows.md) relative to the centre across six shaded eyes rose from 51.3% to 52.3%, still below the 73.6% plaza example. Median centre contrast increased from 68.3% to 70.3%.

![Medium, profile through 0.4 seconds of a glance](../screenshots/realism/authored-glance.png)

The side-lit glance still reads, with a softer iris. In the nine-frame Laptop pan, median centre minus corner contrast relative to skin at (807,298) rose from 6.9% to 16.1%. Following that eye left one pixel per frame, 11×11 luma RMSE fell from 1.92 to 1.76 while the largest step rose from 17 to 19 levels. The profile lock at the neck stayed 2.00 pixels wide. The brightness drop at the ear held at 14.75%. [MOT17-09 at 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=8.1) still has much softer hair edges.

To reproduce, use the [same four captures](lid-shadows.md#reproduce) on both builds. Both 18-frame speech checks passed with standard timing and fixed 60 Hz. The fixed lip dip remains 29.97 against a limit of 30. See [Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26).

## In the street

![Walker in suburb 7](../screenshots/realism/authored-context.png)

A separate local replay used the running game on Laptop at 1600×900, clear morning, suburb seed 7, persistence off. After setting 08:15, let the world run 150 ticks, follow the nearest visible adult outdoor walker until the near rig takes over and freeze the scene. The curly-haired walker was moving at 1.43 m/s. The game had 35 active people and submitted one near and 21 crowd models.

Place the 42° camera 5 m horizontally from the eye-height pivot at heading offsets +0.35 and −0.60 radians. Keep the same skeleton and pose. At each angle swap in the old mesh, the new mesh and the old mesh again, allowing 14 draws per swap with time stopped. Read each row from left to right.

![Two street angles, previous, revised, previous](../screenshots/realism/authored-street.png)

Old-to-new luma RMSE in a 42×23 box at (779,443) was 3.25 and 4.21 levels. Repeating the old mesh gave **4.29 and 6.17**. Even the wall and shirt changed. Temporal history confounds this street comparison. Use the controlled captures above to assess the changed shape. At street scale the blunt, glossy curls and stiff sleeves remain stronger cues. In another stride the satchel-side fingers appeared to pass into the trouser leg. Check that contact through the swing.
