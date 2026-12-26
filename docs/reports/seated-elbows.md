# Elbow width during seated reach · 2026-12-23

[Matched video, original left and revised right](../screenshots/realism/seated-elbows.mp4). Same [seated transition](seated-hands.md), seed 87, ticks 220–300 every five ticks at 60 Hz. For this pair both cameras target 12 cm forward at 89 cm height with an 18° vertical field of view. Linux llvmpipe Forward+ at 640×360, cropped for comparison. Draw and primitive counts match on all 17 frames, settling at 9 draws and 28,016 primitives.

The supporting arm in [MOT17-09, green jacket](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69) keeps a broad curve around the elbow as the free hand rises. The [MOT17-02 bench](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=1,10) gives a distant check on seated posture. Neither resolves bare joint dimensions. In the original capture the far elbow develops a narrow waist by tick 260.

The wrist target rolled the forearm against the upper arm. Linear skinning then collapsed the intervening ring. The new pose shares 60% of the axial twist with the upper arm while retaining the solved elbow and wrist targets. This fraction is a visual tuning choice. The change applies only during the near lap reach.

Minimum opposite-vertex diameter as a percentage of each pair's rest diameter, both arms sampled every fourth tick for two seconds at 60 Hz. These are mesh measurements.

| Body | 9633748 | Revised |
|---|---:|---:|
| Male | 65.3% | 87.4% |
| Female | 67.6% | 88.2% |
| Child | 71.0% | 93.6% |
| Elder | 65.1% | 86.3% |

The eight settled palm gaps still range from 1.11 to 7.37 mm. A sharp crease remains on the inner elbow near the satchel. The test does not measure bag penetration or sleeve stretch at the shoulder.
