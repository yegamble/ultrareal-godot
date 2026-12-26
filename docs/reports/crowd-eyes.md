# Eyes leading a walking glance

[Matched replay at one fifth speed](../screenshots/realism/crowd-eyes.mp4). Left is 760cbca. Watch the pupils of the first walker as she glances right. The inspection camera magnifies a crowd mesh. Its eyes still look soft and lack distinct eyelids at this scale.

In [MOT17-09, 4.2–6.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,6.2) the man in a cap redirects his face over a few frames without changing course. In [MOT17-02, 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8) the walker in blue turns from profile through a three-quarter view. Neither clip resolves pupil onset reliably. The 50 ms neck delay is a design assumption for spontaneous glances.

Previously the crowd iris stayed centred as the head turned. Both tiers now shift gaze toward the residual target and ease it back as the head catches up. The eye shift uses the existing 12 mm eye radius, with a 0.36 head-height/s speed limit. Signed crowd offsets use three spare shirt bits. The fixed sockets stay put. Targeted interactions keep their own timing.

To repeat the inspection use the crowd_face_preview.gd glance sequence at 800×450, 2.8° FOV, camera and target at x −1.04 m and y 1.60 m, 9 m from the walkers. Render ticks 25–62 inclusive at every step. Crop 260×276 at (264,144) and enlarge twice. At ticks 34–36 the first walker's iris command grew from 0.006 to 0.0174 head heights while yaw held at zero. At tick 37 yaw reached 1.96°. The old head started at tick 34 with zero eye shift.

[Tests and performance](../../BENCHMARKS.md#walking-gaze-and-client-ticks--2026-12-26).
