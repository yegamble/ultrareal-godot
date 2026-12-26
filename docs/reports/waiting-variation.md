# Releasing the elbow during a long wait

[Matched 22-second replay](../screenshots/realism/waiting-variation.mp4) with 2f5d2a8 on the left and revised on the right. Same [camera and identities](idle-stance.md), captured every tenth update from 60 through 1380 at 60 Hz. Look at the red sleeve around 7.8 seconds and the blue sleeve around 9 seconds. The replay samples motion at 6 fps.

In [MOT17-02 at 12.53–13.47 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.53,13.47) the purple coat's free elbow opens and comes back in under a second while the opposite hand keeps carrying a bag. In [MOT17-09 at 1.4–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.4,2.8) the pedestrian in green maintains a hand at the shoulder as the lower arm moves. These show different durations of support and release. They do not establish elbow angles or the frequency of gestures during a long wait.

The baseline locked elbow flexion to hip load. Two slow waves with individual phase offsets now ease the free arm out of the bend independently of the stance clock. This leaves both hands alone when occupied. It still favors the same side over a long wait and lacks responses to nearby events.

The regression takes the largest elbow angle range within a single uninterrupted left lean, starting 0.6 s after filtered support reaches 0.65. Male 803 went from 0.09° to 21.71°, female 442 from 0.11° to 20.12°. Maximum change after warmup fell from 0.86° to 0.85° per tick for 803 and stayed at 0.82° for 442. In the eight-second strap check the male right wrist retained its 1 mm depth range relative to the chest. [Linux costs](../../BENCHMARKS.md#elbow-release--2026-12-24).
