# Hair during a stride and glance

[Four-second comparison, before on the left](../screenshots/realism/hair-motion.mp4) · [Frame timings](../../BENCHMARKS.md#hair-and-frame-tracing--2026-12-23)

In [MOT17-09, 13.6–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,15.2), the gray-shirted walker’s long ends trail over the shoulder and change spacing as the head rises. In [MOT17-02, 11.3–12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.9), the person carrying the black bag turns from profile toward the camera. The hair stays attached at the crown while the lower outline remains near the shoulder. Sampled every 0.2 s. Occlusion and perspective prevent a reliable 3D lag measurement. The ponytail response is an authored extrapolation.

Use the [capture script](../../game/devtools/pedestrian_capture.gd) from 2225352 on c947feb and 2225352 with the [isolated setup](crowd-stance.md#reproduction), selecting `hair`. Seeds 142 and 442 walk at 1.35 m/s, glance outward, stop and settle. The rear camera follows at the same distance. Each half uses 80 frames at 20 fps from a 60 Hz pose solver.

The original lowest ponytail point stayed fixed relative to the head during straight walking and the long ends stayed fixed relative to the chest. During the first 0.7 s the revised lateral spans were 30.7 and 6.6 mm. The ends deflect as the head turns, then settle to within 1.2 mm of lateral rest over the final 15 solver steps. A raised hood previously swallowed the ponytail tip, so its rest path now curves over the hood. Hair uses a damped response to hip travel and yaw, with stronger damping for loose hair and reduced movement against a pack. No changes to distant meshes or gait.

The separate regression samples each walking, turning and settling pose at 30, 60 and 120 Hz. Crown error stayed below 0.1 mm. Walking span varied by less than 0.4 mm across rates. The long hair still moves in broad sections. This approximation does not solve individual strands or guarantee contact with every collar.
