# The temple and brow at five metres

Tier 2 Characters remains open. The top row shows 9b9f575, the second shows this revision. These game captures use the same talking pose, suburban street, 17:15 light and 42° vertical field of view. Each angle settles for 11 draws before 13 samples on Laptop. The street had one detailed rig and 19 shared people before, one and 20 after. Doors, passers-by and temporal history can vary.

![Front, 43°, profile and rear quarter on Laptop, frame 17](../screenshots/realism/crowd-brow-and-sideburn-profile.png)

## Clipped hair in shade

In [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28) a receding hairline leaves a darker band above the ear than the bare scalp beside it. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) the short cut follows the turn of the skull. The younger dark cut now extends over the ear in two steps. Its crown stays bare.

In one paused scene at 43°, the beginning and ending baseline measured 12.8% contrast. Filling the side gave 15.0%. Exposing more scalp through the leading tufts gave 15.1%. These compare columns 170–173 against 161–165 across rows 83–89. The edge still looks angular. The median largest one-pixel drop across columns 163–171 rose from 6.8–8.1 to 9.6 luma levels. Independent review caught an ear glint that also occurs in earlier builds.

In the full street replay the side contrast rose from 11.4% to 14.4% and the profile seam fell from 1.20% to 0.48%. Farther back the side remains 84% as bright as the temple, well above the 54–59% in the two [reference patches](crowd-temple-gradient.md). The Medium walking check gave 17.3% contrast and a 2.14-level step against 17.8% and 2.07 previously.

![Medium walk in shade at frames 0, 24 and 36](../screenshots/realism/crowd-brow-and-sideburn-walk.png)

## Brows and lower lids

The lit [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) walker shows skin between the brow and eyelid. In shaded [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the eye reads as a single dark group. Both keep a soft transition into the cheek. Lighting and camera distances differ from the game.

The first brow lift was barely visible. Varying the slope over a wider area with stable facial traits relaxed the fixed frown. Across the nine positions of a frontal pan, peak inner contrast went from 32.6% to 28.5% on Laptop and 34.7% to 30.7% on Medium. Minimum outer arch contrast stayed near 16%.

![Resting brow, Laptop left and Medium right, enlarged four times](../screenshots/realism/crowd-brow-and-sideburn-arch.png)

The first trial passed 13/13 at the centre but the strip one pixel toward the temple dipped 5.8% below its peak and failed every frame. The wider brow trial passed only 4/13 at centre. The reflected band now rolls lower as the wet rim overlaps the fold. The street check requires both strips to stay within 5% while retaining 35% iris contrast at centre on the same draw.

The new check passed 13/13 at each front eye and 13/13 at 43°. The baseline also passed, with a 2.0% median dip one pixel out. All three median dips were zero and iris contrasts were 46%, 42% and 43%. In the [seven-offset sample](crowd-temple-gradient.md), the lower row darkened 3/273 times against 22/273 previously and 2/126 in the videos. In a separate paused run, the wider strip check varied with reconstruction history even with the same shader. Results describe these replays.

![Angled eye, frames 11, 17 and 23, enlarged four times](../screenshots/realism/crowd-brow-and-sideburn-lids.png)

![Five walkers in shade and sun](../screenshots/realism/crowd-brow-and-sideburn-cast.png)

In five blink phases the largest isolated dark spot measured 7.8 luma levels on Laptop and 22.1 on Medium, previously 7.5 and 22.4. A small connected cluster still makes some eyes look narrowed.

![Laptop and Medium blink sequences, frames 10, 14, 16, 20 and 29, before above after for each preset](../screenshots/realism/crowd-brow-and-sideburn-blinks.png)

## Linux cost

All 80 shared hair meshes matched across two ages, eight colours and five seeds. Of 80 detailed shells only the 15 younger dark cuts changed, each with 32 coverage values and eight UVs. Positions, normals, weights and topology matched.

With five detailed and 123 shared people, Laptop held 35 draws and 974,985 primitives, Medium 15 and 324,995. Each comparison used 16 warmed draws per version, alternating within a run and including readback. Median times on Linux Vulkan llvmpipe were 1,102 → 1,148 ms on Laptop and 1,200 → 1,175 ms on Medium. A Laptop repeat in reverse order gave 1,096 → 1,061 ms. No consistent timing change is established. A mislabelled preset run was discarded before sampling.

The four-CPU VM has no laptop GPU. M2-class Linux and Mac performance remain unverified. A separate transform reuse experiment lost its gain on repeat and was excluded. The [full-crowd hitch](crowd-temple-gradient.md) remains open.
