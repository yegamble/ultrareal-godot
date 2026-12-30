# How hair and eyelids catch the light at five metres

## Reference and camera

In [MOT17-09, 14.5–15.5 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.5,15.5), hair sweeps from the forehead toward the ear with a gradual change in brightness. A short dark lash stays distinct from the warmer lid. In [MOT17-02, 10.87–12.83 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.87,12.83), the eye in shade remains dark while cheek light returns just below it. [MOT17-13, 16.72–17.04 seconds](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=16.72,17.04) resolves the outline of hair in motion but has too few pixels across an eye to measure a lid. The clips have different exposure, optics, head sizes and compression. Their distances are unknown.

The isolated game comparisons use five resident identities, the same speaking targets and pose at tick 132, with exactly five metres to each standing eye anchor. The camera has a 42° vertical field of view. Each image pairs the previous build above the revision in four views. Read down for Medium near front, Laptop oblique in skylight, Laptop profile and Laptop opposite oblique in sun. Each native 112 × 126 crop follows 12 draws at 1600 × 900 with the preset's usual scaling. Each model is forced separately for diagnosis.

## Detailed residents

![Detailed faces and hair, previous and revised](../screenshots/realism/crowd-temple-shadows-near.png)

Look at the blond speaker in the fourth column. Switching off cast shadows left the black diagonal unchanged. Bending the loose wisp normals toward the head did too. The swept **surface under the wisps** turned away from the light. The repair blends its root normals toward the skull and fades back to the sculpted ridges before the crown. A first attempt removed the lower stripe but left a black hook at the top. Extending the blend higher with slightly less weight preserved a narrow shadow without the hook.

![Hair and upper lid trials](../screenshots/realism/crowd-temple-shadows-trials.png)

The same light exposed broad dark bands above the eyes. The underside of the brow now turns gradually onto the plane of the upper lid. A wider adjustment flattened the difference between the inner and outer corners of one shaded eye. Limiting the correction to the area over each opening recovered the inner fold.

In the trial sheet, read down for the baseline, the lower root correction, extended root correction and final eye adjustment. The fourth speaker's median trough went from 19 to 81.5 to 70 and stayed at 70 on an eight-bit luma scale. Neighbouring hair and skin measured 109 and 94 in the last frame. The lower tone in the final version keeps a recess without losing the hair texture. The strongest dark patch is still the hard light boundary over the other side of the face.

Count rows where the five-pixel mean through the eye falls below 60% of the cheek. The reference samples gave 2 and 3 rows in MOT17-09 and 2 in MOT17-02. The sunlit game samples went from **6, 7, 3, 2, 8** to **2, 6, 2, 2, 8**. The fifth speaker's upper lid rose from 14% to 29% of cheek brightness, but the shadow still covers eight rows. The wider trial reached 43% at the expense of the crease in shade. An independent review also flagged the second and fifth faces. Their brow, upper lid and lash still merge at some angles.

## Shared residents

![Shared model using the same camera and targets](../screenshots/realism/crowd-temple-shadows-crowd.png)

The previous shared hairline had an even band of exposed skin. The revised fringe reveals scalp between the existing locks, returning a little sheen to the exposed skin. The tied cut now exposes more skin at the temple than a short cut. The lower lid catches light under the lash and the inner corners keep their colour. The screen footprint controls how far to spread the light, so a closer eye still has a distinct lid.

The fourth shaded hairline barely changed. The first trial actually sharpened it, from 8.52 to 9.50 luma levels per pixel. Removing the extra occlusion in the dark hair path and returning skin sheen brought it to 7.99. The tied ponytail is still a solid mass. The two models differ noticeably at the chin, eyes and hair volume.

## Motion

![Detailed and shared turn samples](../screenshots/realism/crowd-temple-shadows-turn.png)

Each pair shows previous above revised. The first two pairs show the detailed residents at rest and after a small turn while speaking. The last two show the same beats in shared profile. After 12 warmup draws the test holds for 24 intervals, then advances by 12 ticks at 60 Hz with 0.009 radians of body rotation per tick. The face and hair move with their rigs in both versions.

## Street replay

![Same staged speaker in suburb 7, previous above revised](../screenshots/realism/crowd-temple-shadows-street.png)

Laptop in clear weather at 17:15, five metres to the same 61-year-old speaker in suburb 7. Both captures place him at the same mark, apply a long cut and copper colour for the test, and replay tick 49 of his speaking pose. The simulation reports one detailed rig and 19 shared residents in each view. Background activity can vary. The revised capture process finished all three images and shut down, then Godot warned of leaked ObjectDB instances. This was an unattended diagnostic that rebuilds a live character. The warning needs checking separately in normal play.

Against the lit house the fine change to the face is subtle. The bigger remaining giveaways are a broad slab of hair at the shoulder, a narrow ribbon at the cheek and mottled jaw shadows. Photorealism at five metres remains open. [Test conditions and timings](../../BENCHMARKS.md#temple-and-eyelid-shadows--2026-12-29).
