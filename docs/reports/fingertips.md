# Rounded fingertips

[Walking comparison, original on the left](../screenshots/realism/fingertips.mp4) · [Linux measurements](../../BENCHMARKS.md#rounded-fingertips--2026-12-23)

In [MOT17-09 at 5.27–5.69 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69), the open hand against the green jacket shows soft ends as the fingers spread. In [MOT17-02 at 7–7.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.83), the hand around the bag stays compact. Only the first view resolves individual finger outlines. Neither gives reliable dimensions.

At frame 90 of the [same left wrist replay](inner-fingers.md), sharp corners break the outline of the swinging thumb and middle finger. On the canonical male mesh at 9c0f5d5, dividing the distance from each cap center to its tip by the rim radius gives 0.749–0.956 across both hands. Redistributing the existing rings brings that range to 0.337–0.430. The new test checks the actual triangle fans. The bounds are design choices.

The first thumb revision left 4.63 mm between sampled skin and webbing. Keeping the original cross section at three quarters of the thumb shaft brought this to 0.82 mm on the seed 442 pack carrier. The index measured 1.57 mm and the closest tip cleared the shirt by 6.05 mm. The middle and ring still travel 13.92 and 14.47 mm in palm space at 60 Hz on walker 88. Finger bases still meet the palm abruptly, especially at the index. Other grip poses need separate checks.
