# What stays visible at five metres

![Three angles of the same resident on the Laptop street replay](../screenshots/realism/crowd-gaze-and-part-street.png)

Read down each column for the detailed rig, [previous crowd model](crowd-temples-jaw.md) and revised crowd model. The camera sits five metres from the same walker on the same step. Each switch had 12 frames to settle. Streaming changed the active population from 38 to 35 and moved a background edge. Both runs showed 20 people.

The line between the lips now reaches farther towards the corners in the front view. The eyes still read as two dark marks. The profile gives away the model most clearly. The cheek, mouth and chin form a flat wedge, and the hair has a hard border at the temple.

## How dark should the eyes be?

![Five residents in frontal sun](../screenshots/realism/crowd-gaze-and-part-front.png)
![Same poses in reverse light](../screenshots/realism/crowd-gaze-and-part-reverse.png)

The same row order applies to these five walkers on Medium. In the [backlit turn in MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.2) and [sunlit face in MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.2), the eyes often merge with the upper lid but the mouth remains easy to locate. In the middle row the eyes overpower the rest of the face. Admitting a little more reflected sky as the iris shrinks helps most in the reverse light. The mouths still fade on the fourth and fifth walkers.

![Brow and gaze controls on two complexions](../screenshots/realism/crowd-gaze-and-part-brow.png)

With a narrower lens, the first trial lost the iris on the darker face. The revised reflection weakens as the face fills more pixels. Top to bottom, previous, revised and revised with only the brow direction flipped. The pupils remain still.

![Five resting expressions](../screenshots/realism/crowd-gaze-and-part-mouth.png)

Previous above, revised below. The neutral mouth in column two holds its shape farther out before fading. An independent review flagged how little the lower face responds. Though the corners move, the centre of the lip line varies by only 0.02 px here. Watch the moving jaw and open mouth in [MOT17-09 at 4–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,6.1). These game poses only cover closed resting expressions. The detailed rig has a jaw joint. In the shared model the hands already gesture during conversation, but the shader still receives zero jaw opening. A talking pose needs motion under the lip, in the cheeks and in the chin.

## Where the part leads

![Short hair and curls with opposite parts](../screenshots/realism/crowd-gaze-and-part-flow.png)

Before, the fringe changed sides under identical highlights. Now the locks follow the part up into the crown. In both clips the highlights also break up within a single sweep. Our straight cut is still too smooth and the curls have the same repeated grooves. In shade the whole mass can read as one solid colour.

![Profile in full sun](../screenshots/realism/crowd-gaze-and-part-side.png)
![Three-quarter view in open shade](../screenshots/realism/crowd-gaze-and-part-shade.png)
![Rear view](../screenshots/realism/crowd-gaze-and-part-rear.png)

## Motion, age and distance

![Turn in sun on Medium](../screenshots/realism/crowd-gaze-and-part-motion.png)
![Turn in profile on Laptop](../screenshots/realism/crowd-gaze-and-part-profile.png)
![Different ages in shade](../screenshots/realism/crowd-gaze-and-part-age.png)
![Distance check at 22 metres](../screenshots/realism/crowd-gaze-and-part-far.png)

These pairs show the previous model above the revision. The turn strips show every second frame of a 13-frame sequence. [Measurements and Linux timings](../../BENCHMARKS.md#crowd-gaze-and-part--2026-12-29)
