# Looking away after a passer disappears

[Quarter-speed replay](../screenshots/realism/glance-release.mp4) with 74c11a7 on the left and revised on the right. Around 1.1 s the original head already faces the camera. The revised eyes have redirected while the head is still turning.

In [MOT17-02 at 9.7–11.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=9.7,11.2), the person in pale blue turns toward the companion while passing figures move out of view. In [MOT17-09 at 1.3–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.3,2.8), the man in blue keeps his head angled toward the other pedestrian across several steps. These clips show continuous head orientation through changes in nearby movement. They cannot resolve pupil motion or calibrate angular speed.

The game capped turns only during tracking. Clearing the target dropped eye control immediately and let the neck swing 8.31° in one 60 Hz tick. The new return lets the eyes lead while the head accelerates over 100 ms. The original 3.2 rad/s tracking limit continues during a 650 ms return. Eye control fades into ordinary idle movement over the last 120 ms. No additional scene queries.

| Updates/s | Peak before, °/s | Peak revised, °/s |
|---|---:|---:|
| 30 | 473.6 | 183.3 |
| 60 | 500.2 | 183.3 |
| 120 | 512.8 | 183.3 |

The regression measures the combined chest, neck and head yaw control. The controlled close-up supplies a car-height sightline to outdoor female 442 starting at (−4.5, −0.44, 1.9) m at tick 90, moving at 4 m/s along +X and disappearing at tick 123. No car is drawn. Camera (−0.25, 1.56, 0.89) faces (0, 1.53, 0) at 21°. PeoplePreview lighting, ticks 112–155 at 60 Hz after one setup tick. The first revised return step is 0.23°. The loose hair still separates into stiff strips at the jaw. [Linux measurements](../../BENCHMARKS.md#glance-release--2026-12-24).
