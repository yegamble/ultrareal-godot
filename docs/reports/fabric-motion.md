# Trouser tension during a stride, knee bend and sit

[Matched video, cefcb9f on the left](../screenshots/realism/fabric-motion.mp4) · [Linux measurements](../../BENCHMARKS.md#fabric-motion--2026-12-23)

In [MOT17-09 at 5.4–6.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.4,6.2), diagonal creases below the blue shirt deepen on the lifted thigh while the opposite leg hangs straighter. In [MOT17-02 at 5–9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=5,9), the pale trouser legs change outline in turn as the walker crosses the plaza. The bench in the same sequence is too distant to resolve seated folds. Crouching and sitting are pose tests. The footage does not establish the amount of compression.

The previous walker kept the same crease depth and shading as each leg moved. Near rigs now send four compression values to the vertex shader, one per hip and knee, derived from local thigh, spine and shin pitch. The cloth gathers over a raised thigh and behind a bent knee, stretches over the kneecap and eases above a raised shoe. The last effect uses knee bend as a proxy. This is a fitted deformation of the existing cloth, without sliding, a collision solver or extra bones. The ankle still shows an angular notch in deep bends.

Use the [walker 87 setup](trouser-folds.md) with the camera aimed at (0, 0.51, walker z) from offset (1.05, 0.39, 1.76) m. Advance at 60 Hz and capture ticks 60 through 300 every five ticks. Walk at 1.35 m/s until tick 132, then idle. Ramp crouch smoothly from zero to one at ticks 150–185 and back to zero by 220. Switch to sitting at 225 on a 0.44 m test block. The block appears at the start of the seat test. The camera and block are diagnostic fixtures.

The 49 matched views had identical logged hip and knee rotations, draws and submitted primitives. In the separate 60 Hz rig test the left and right hip controls traversed 0.961 and 0.964 of the unit range, and knees 0.895 and 0.899. Both knee controls exceeded 0.9 during the bend and both hip controls exceeded 0.9 after settling on the seat. Reassigning the rig cleared the four controls. These are shader inputs, not measured cloth strain.
