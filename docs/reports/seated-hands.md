# Seated hands · 2026-12-23

[Matched clip, old left and new right](../screenshots/realism/seated-hands.mp4). Godot 4.5.2 Forward+ on Linux llvmpipe. Same male seed 87 and 44 cm seat as the [fabric test](fabric-motion.md). Seat begins on tick 225. Frames 220–300 sampled every five ticks at 60 Hz, center crops from 640×360 at 12 fps.

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=1,10) the bench sitter keeps bent arms close to the body. Distance and occlusion obscure the fingers. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69) one hand stays near a bag while the free hand opens. The old fixed angles left both arms suspended outside the lap. Resting each palm on its own thigh is a design choice. Neither video establishes exact hand placement.

Near resting sitters now ease toward separate thigh targets after leg placement. Arm lengths constrain the reach on high seats. Work and speech gestures retain their own targets. No mesh queries in gameplay. All 17 render pairs matched draw and primitive counts, settling at 10 draws and 28,018 primitives.

At 120 ticks, downward rays from sampled palm vertices missed the corresponding thigh on eight of eight hands at 3e21393. With the change, the smallest vertical gaps per hand across male, female, child and elder were 1.11–7.37 mm at palms and 0.73–9.58 mm at fingertip centers. These are CPU-skinned mesh samples. Shader folds, contact during descent and clearance against the satchel remain unverified. The inner elbow still pinches and the resting poses remain similar across residents.
