# Middle and ring finger motion

[Matched walking video, earlier version on the left](../screenshots/realism/inner-fingers.mp4) · [Linux costs](../../BENCHMARKS.md#independent-fingers--2026-12-23)

In [MOT17-09 at 5.27–5.69 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69), the person in green opens the free hand across the chest. Gaps between fingertips change unevenly over six samples at 12 Hz. The other hand stays near the bag. In [MOT17-02 at 7.0–7.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.83), the bag hand on the purple sleeve stays compact as the carrier walks. These views support distinct free and supported hands. Perspective, motion blur and occlusion prevent measuring individual joint angles or reaction times.

In 23e88fa, both inner fingers inherited a blend of index and little finger motion. Each now has its own proximal and distal hinge and its own skin weights. Both respond to the hand gesture. The ring finger closes sooner and the middle finger extends sooner. These timing differences are authored. The distal hinge combines the last two joints, so articulation remains approximate. The rig still lacks a full finger contact solver.

Use the [walking capture](walking-fingers.md#verification) with the camera looking at the left wrist minus 96 mm vertically from offset (0.19, −0.105, 0.36) m. Both versions have 25 frames. Look at the fingertips as the arm passes the trousers. At 60 Hz, middle and ring fingertip travel in palm space changed from 17.94 and 17.86 mm to 13.92 and 14.47 mm. The index and little fingers retained 13.22 and 12.07 mm.

The skin isolation test flexes each of the eight new hinges alone on both hands. Only the corresponding fingertip should move. The timing test switches between a half curl and rest and checks the order of half-response, settling on the actual rig and reset during a tier change.

At 60 Hz the ring reached half curl 50 ms earlier, and the middle reached half release 50 ms earlier. Measured to the first crossing frame, the separation was two frames at 30 Hz and five at 120 Hz. Each isolated hinge moved only its own fingertip by more than 8 mm. Other fingertips moved less than 0.01 mm.
