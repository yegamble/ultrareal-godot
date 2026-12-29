# Where the fringe meets the forehead

![Five-metre street replay at 17:15](../screenshots/realism/crowd-roots-street.png)

Read the rows as **detailed rig, previous crowd, revised crowd**. The [Laptop street replay](crowd-hairline.md) sets a silver ponytail on the same 61-year-old walker and forces both levels at five metres. The walk phase and camera match. Streaming changed the shopfront in the centre view. Twenty people remain visible.

In [MOT17-09 around 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.4,6.7) the lit silver hair follows the head down to the ear. In [MOT17-02 around 10.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,10.7) the shaded forehead also meets a continuous dark edge. The highlights soften towards the cheek. Motion blur limits detail in both clips. They guide the comparison qualitatively.

![Diagnostic profiles with the old fringe above the revised one](../screenshots/realism/crowd-roots-contact.png)

At 180 pixels per head the clearest error was daylight under the fringe, especially on the curls at right. The short and tied cuts at left also shared the same edge. The inner ring now tucks into the forehead, with curl volume building above it. The tied style pulls the roots back. Six profiles contained **200 pixels of sky inside the fringe before and zero after**. The hard sideburn is still easy to spot.

![Sunlit Laptop profiles](../screenshots/realism/crowd-roots-side.png)

At normal scale the effect is smaller. Compare the temples on the first three people and the cheek below the eye on the second and fifth. The two latter faces catch the light over a wider area. On the first face a sharp patch remains near the ear.

![First trial, cheek correction, final contact](../screenshots/realism/crowd-roots-trial.png)

The first trial gave the third resident a new bright patch just ahead of the ear. We spread the turn across two columns of surface normals and shortened the tip of the fringe after the curls check found four holes. The red curls still read as one piece and the second resident's ponytail hooks into the jacket too early.

![Morning sun, Medium](../screenshots/realism/crowd-roots-front.png)
![Three-quarter shade, Laptop](../screenshots/realism/crowd-roots-shade.png)
![Rear views, Medium](../screenshots/realism/crowd-roots-rear.png)

The pairs below show the previous crowd above the revision. Walking strips show every second frame of two 13-tick glances. The similar jawlines, narrow mouths and solid hairstyles remain conspicuous in shade. [Measurements and Linux performance](../../BENCHMARKS.md#crowd-hair-roots--2026-12-28)

![Profile glance, Laptop](../screenshots/realism/crowd-roots-profile.png)
![Frontal glance, Medium](../screenshots/realism/crowd-roots-motion.png)
![Older people in shade](../screenshots/realism/crowd-roots-age.png)
![Walking at 22 metres](../screenshots/realism/crowd-roots-far.png)
