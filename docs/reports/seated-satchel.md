# Satchel clearance · 2026-12-23

[Matched clip, original left and revised right](../screenshots/realism/seated-satchel.mp4). Same camera, person and 44 cm seat as the [elbow pass](seated-elbows.md). The old bag disappeared into trousers and forearm as the elbows came in.

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69) one bent arm frames the black bag and a hand steadies the strap while the other gestures. [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=1,10) shows a compact seated silhouette and passing shoulder bags, with frequent occlusion. Neither shows the full transfer. Raising a crossbody bag onto the lap is an inferred motion.

Near satchels use the existing backpack strap bone, since only one bag is worn. The bag rises ahead of the thigh, shifts inward with hip width and clears the opening elbows. The shirt hides the lower strap as the bag moves. No runtime surface queries.

For three adult fixtures, test seated entry after 90 idle ticks, sampling every other tick for two seconds at 60 Hz. Count poses in which any satchel triangle edge crosses an arm or leg triangle. At b22446a this occurred in 173 of 180 samples, now zero. Minimum signed vertical gap from the bottom ring to the leg mesh at tick 119 in mm follows.

| Fixture | Before | After |
|---|---:|---:|
| Male | −35.85 | 18.99 |
| Female | −16.09 | 18.40 |
| Elder | −17.30 | 7.26 |

This checks sampled CPU surfaces. It cannot exclude every intersection or measure shader folds. The motion still lacks a hand guiding the bag, and the strap remains painted on the shirt. Other seat heights, torso contact and transitions to the distant crowd mesh need review.
