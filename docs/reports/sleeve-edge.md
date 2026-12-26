# Long sleeve openings

[Matched walking video, earlier version on the left](../screenshots/realism/sleeve-edge.mp4) · [Linux measurements](../../BENCHMARKS.md#sleeve-edge--2026-12-23)

In [MOT17-09 at 5.27–5.69 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69), the green sleeve bunches above a narrower band as the hand moves across the chest. In [MOT17-02 at 7–7.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.83), the purple outer sleeve keeps its volume above the bag hand. The second clip gives a silhouette reference only. Neither resolves seam dimensions.

At be17693 the darker band tapered directly to the skin. The revised near mesh uses the last three sleeve rings for a fold, a band and an edge that turns inward. Knits and hoodies have a closer fit. The edge shares the wrist's joint blend. The fold varies with the wearer but does not slide independently as cloth would.

Repeat the [wrist replay](wrist-skin.md) with appearance seed 89, ticks 60 through 132 in increments of three. The test checks the outward normals of the 52 triangles facing the two openings after skinning in each pose. An edge turned fully across the forearm would have its normal parallel to the arm. Maximum deviation fell from about 60° to 20° on the recorded outfit and 34° with the same walker switched to knit. The 45° test bound is an authored geometry check. It does not measure real cloth angles or guarantee clearance for all outfits. The outer fold still has angular corners at tick 120.
