# Opening a hand and reaching for a strap

[Matched four-second replay](../screenshots/realism/hand-comparison.mp4) · [Performance](../../BENCHMARKS.md#hand-motion--2026-12-23)

![The speaker opens the thumb and fans the fingers while the listener gathers them at the backpack](../screenshots/realism/hand-comparison.jpg)

In the previous replay all four fingers held one shape, even when the wrist turned over. Checking the actual skin also revealed a missed collision. The forearm cleared the torso, but the index finger disappeared into the shirt.

## Street observations

- [MOT17-09, frames 157–163](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.6). In 0.20 seconds the free hand of the person in green turns and fans across the chest. The other stays compact near the bag. In the 960×540, 30 fps copy, four bright bands cross column 430 at roughly rows 215, 223, 231 and 239. Their span is about 24 pixels for a wrist-to-middle-finger distance of about 53 pixels.
- [MOT17-02, frames 210, 222 and 234](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.85). The hand on the purple coat moves from x 405 to 422 to 453. The pale strap just above it is at x 403, 419 and 450. The hand follows the strap through about 48 pixels of travel. With roughly three pixels of uncertainty this supports a steady hold. Low contrast hides individual joints.

These are 2D cues from different camera angles. The joint angles and depths in the game are authored.

## Matched checks

Use the [capture script](../../game/devtools/pedestrian_capture.gd) from 0caac61 on the earlier 3431474 game and the revised build with the [same isolated setup](crowd-stance.md#reproduction), selecting `hands`. The two fixed 640×360 views show frames 40–135 of the earlier eight-second stance test. Skinning uses the existing four influences per vertex. Two short joint chains control each finger fan. The thumb rotates separately. The second gesture is less open, and the supporting hand waits for the elbow to come up before curling.

- At frame 36, the blue speaker's projected index-to-little fingertip distance rises from 25 to 34 pixels. Wrist to middle fingertip remains about 98 pixels. Some of the real hand's wider spread may come from projection. In 3D the span used to be constant at 68.4 mm. It now reaches 85.4 mm. The two speakers go from 10% to 90% of their opening in 0.21 and 0.23 s.
- Reconstructing skin positions from the mesh weights at 120 Hz puts the pack wearer's closest finger surface **15 mm inside** the jacket before and **6 mm clear** after. This measures depth along the body's forward axis at projected hand vertices against front shirt triangles. All 960 poses per actor were finite. The worst bone-length error and foot drift were both below 0.001 mm. In the deforming mesh, the measured finger centreline lengths varied by up to 1.7 mm.
- An additional 18 pack fits sampled at 10 Hz and 36 varied seeds and builds at 6 Hz had no sampled shirt penetration. Minimum clearances ranged from 2.3 to 13.9 mm. The nearest point sometimes sits outside the painted webbing. The strap still has no independent geometry to grasp. Check raised webbing, fingertip pressure and more varied gestures in future close-ups.
