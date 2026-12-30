# Hair roots, sleeves and the face in profile

![Street replay at five metres](../screenshots/realism/crowd-hairline-shoulders-street.png)

Top to bottom, the detailed rig, [previous shared model](crowd-temple-edge.md) and revision. The same resident stands at the same point in a walking stride in all three angles. The camera is five metres from the subject. Asynchronous streaming changed the background population from 20 to 26 visible people. The subject’s pose, camera and 12-frame hold stayed fixed. The first frames after a switch can still retain traces of the previous model.

## The edge of the hair

![Front light](../screenshots/realism/crowd-hairline-shoulders-front.png)
![Shade](../screenshots/realism/crowd-hairline-shoulders-shade.png)

The [turned head in MOT17-02 at 12.9 and 13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) and [side-lit forehead in MOT17-09 at 14.9 and 15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.3) show a gradual transition from dark roots to skin. In the four sampled patches, the largest vertical jump accounted for 28–37% of the local brightness range. On the second game resident it accounted for 59–60%. A first change to the blend left the front at 55%. Spreading the transition over both root rows brought it to 48% in front light and 38% in shade. Reverse light still gives 55%. Exposure, motion blur, compression and head scale differ.

![Older and younger walkers](../screenshots/realism/crowd-hairline-shoulders-age.png)
![Root rows under a longer lens](../screenshots/realism/crowd-hairline-shoulders-roots.png)

These pairs show the previous version above the revision. At 180 pixels per head the dark edge is softer. It still looks like a continuous band in the close view. The [grey hair at 5.8–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.8,6.2) breaks into overlapping locks above the brow. The game repeats the arc between temple and ear.

## Shoulder and lower face

![Reverse light and raised sleeves](../screenshots/realism/crowd-hairline-shoulders-reverse.png)
![Rear sleeve contour](../screenshots/realism/crowd-hairline-shoulders-rear.png)
![Five side profiles](../screenshots/realism/crowd-hairline-shoulders-side.png)

Look at the third and fifth sleeves. In [MOT17-09 at 4.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,4.3) the blue polo curves over the upper arm. The purple jacket in MOT17-02 has a similar slope. The first game adjustment removed the ledge but left a notch and a vertical wall on the red sleeve from behind. Redistributing three sections lets the sleeve widen towards the biceps. The dark shirt still has a straight edge below the ponytail.

The lip and chin changes are easiest to see on the first profile. The nose tip keeps its position. Moving the central samples closer to the upper lip and the base of the nose restores a shallow recess between them. The eye socket and lips are still hard to distinguish in deep shade. Ears remain angular.

![Turning in frontal light](../screenshots/realism/crowd-hairline-shoulders-motion.png)
![Turning in profile](../screenshots/realism/crowd-hairline-shoulders-profile.png)
![Distance comparison at 22 metres](../screenshots/realism/crowd-hairline-shoulders-far.png)

[Measurements and hardware limitations](../../BENCHMARKS.md#crowd-hairline-and-shoulders--2026-12-29)
