# Where the cheek turns into the jaw

![Five metres on the Laptop street replay](../screenshots/realism/crowd-temples-jaw-street.png)

Top to bottom, the detailed rig, [previous shared model](crowd-hairline-shoulders.md) and revision. The camera is five metres from the same resident at the same point in the stride. Each switch had 12 frames to settle. Streaming changed the active count from 34 to 38 and the visible count from 26 to 20. The fixed casts below hold the other walkers constant.

## Light on a turning face

![Five profiles, including the rejected ear trial](../screenshots/realism/crowd-temples-jaw-side.png)

In the [MOT17-09 profile at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,6.7), light wraps under the cheek before reaching the narrower chin. The [backlit turn in MOT17-02 at 12.6–12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.6,13) also shows a broad, soft change. Sun angle and exposure differ between clips.

Compare the third walker down these **four** rows. On the second row a sharp diagonal cuts the cheek short. A first attempt to fit one neutral head made the lit area narrow faster. The next version samples each adult template separately when building the mesh. The third row shows that correction with the first ear trial. In this light the ear looks hollowed out. The last row keeps the fuller lobe and tilts the centre back towards the light.

![Frontal light](../screenshots/realism/crowd-temples-jaw-front.png)
![Reverse light](../screenshots/realism/crowd-temples-jaw-reverse.png)
![Open shade](../screenshots/realism/crowd-temples-jaw-shade.png)
![Reverse three-quarter](../screenshots/realism/crowd-temples-jaw-rear.png)

These views follow the street replay’s three-row order. The lower face is still brighter than the detailed version in reverse light. Several mouths look narrow and expressionless. The neck still makes a straight line with the chin in profile.

## The part above the ear

![Long-lens profiles before, during and after adjustment](../screenshots/realism/crowd-temples-jaw-temple.png)

Previous, first combined trial, final. In both clips the hair sweeps up above the ear. Here the corner rises or falls with the part while the sideburn stays attached. On the second column the first trial let the roots of a ponytail fall as far forward as a short cut. Extra tension at the temple restores the pull on both sides. Even with the softer edge the tip above the ear is angular. The hair still lacks the fine overlapping strands in [MOT17-09 at 5.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.8,6.1).

![Turn in front light](../screenshots/realism/crowd-temples-jaw-motion.png)
![Turn in profile](../screenshots/realism/crowd-temples-jaw-profile.png)
![Different ages in shade](../screenshots/realism/crowd-temples-jaw-age.png)
![Distance check at 22 metres](../screenshots/realism/crowd-temples-jaw-far.png)

The last four comparisons show the previous model above the revision. [Measurements and Linux timings](../../BENCHMARKS.md#crowd-temples-and-jaw--2026-12-29)
