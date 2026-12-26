# When the listener nods

[Four seconds of matched views](../screenshots/realism/attention-comparison.mp4) · [CPU measurements](../../BENCHMARKS.md#conversation-gaze--2026-12-23)

The earlier listener nodded with eyes fixed to the head except for a timed drift. Nearby partners now follow a point at the other person's eye height. A listener briefly looks down toward the mouth, looks up and raises the brows before nodding. Speakers can look away before the head turns.

## What the street clips show

- In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.8,6.3) the walker in a pale cap turns while the shirt stays front-on. At 960×540 and 30 fps, the nose moved from about 1 to 40 pixels right of the top shirt button between frames 144 and 152 (±3 pixels). The profile held through frame 180 and the offset returned to 6 pixels by frame 188. That's about 0.27 s to turn, 0.93 s to hold and 0.27 s to return.
- In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.8,13.7) the person in pale blue turns toward the camera between frames 384 and 388 and back by 408. The shoulder strap at row 265 moves just one pixel between 384 and 400.

These clips show head movement independent of the torso. Glare and resolution prevent measuring eye or brow motion. The eye lead, 12 mm eyeball radius and brow response are animation choices. The speaker's sideways glance lasts about one second on the eight-second replay clock.

## What changed on screen

Earlier and revised listener, frames 0, 4, 12 and 18 of the second camera.

![Earlier brow stays level as the listener starts nodding](../screenshots/realism/listener-previous.jpg)
![The brow lifts before the listener nods](../screenshots/realism/listener-revised.jpg)

From frame 0 to 4 the top of the visible brow moved up **3 pixels** instead of zero. Starting at row 115, take the first row with mean 8-bit luma below 105 over columns 245–251. The earlier edge stays at 124 and the revised edge moves from 125 to 122.

The same person speaking, frames 69, 74, 79 and 87.

![Earlier eyes turn with the face](../screenshots/realism/glance-previous.jpg)
![Revised eyes move first and settle as the head catches up](../screenshots/realism/glance-revised.jpg)

On frame 74 the dark centre of the nearer eye moved from **x 224.3 to 215.8** between builds. Average x over pixels below luma 29 in columns 210–241, rows 145–153 inclusive. Thresholds 24 and 34 give shifts of 9.4 and 8.1 pixels. The first revision exposed a flat white wedge. Adding lid and corner shading reduced mean luma there from 149 to 137 (columns 227–234, rows 146–150). The next render showed patchy brows, so the last pass reduced grain variation.

The [paired test](../../game/tests/test_people.gd) sampled 300 frames. Over 53 nod frames the head axis deviated up to 5.00° from the assigned partner direction. Reconstructing the gaze ray from the two pupil offsets and bone transforms gave a maximum error below 0.01°. This checks the projection math. The eyes are still shaded onto the face and both use the same direction.

The [clinic test](../../game/tests/test_vehicle_traffic.gd) followed a patient from their car into the appointment. After 1.8 seconds to settle, both nearby rigs had gaze enabled and each targeted the other within 25 mm of the expected height-adjusted line. This passed using both the native and IPC simulation.

## Repeat and next check

Follow the [conversation capture](conversation.md#repeat) with 047f441 for the earlier build. Cameras, pose ticks and framing match. The independent shader blink clock can differ between runs. All frame measurements use the original PNGs. The two standing actors are a controlled replay. At street distance the bigger remaining cue is how still both bodies stay between gestures. Compare weight shifts, foot placement and the hands of real waiting pairs next.
