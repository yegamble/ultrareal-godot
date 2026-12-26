# Forefoot release after push-off

[Matched replay at one-fifth speed](../screenshots/realism/toe-release.mp4). The upper view is 6819f5d. Both follow the same adult rig (seed 16), stepping off at tick 8, walking at 1.25 m/s. Fixed side view relative to the walker, ticks 30–47 at 60 Hz. Watch the trailing shoe as it leaves its shadow.

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) the pedestrian in cropped trousers rolls off a dark shoe and the forefoot angles down before it swings through. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13) the shopper’s blue trainer leaves the floor toe-last and turns its sole into view. Sampled at 100 ms intervals from 12 s. These clips establish the sequence only.

Previously the toe joint stayed horizontal through early swing, leaving a visible kink in the raised shoe. The new pose unbends the forefoot between 3% and 28% of swing and lets the heel come down more gradually. The toe shares the foot’s yaw, so a single local pitch rotation replaces a second world orientation and inverse. The distant crowd animation is unchanged.

At 30/60/120 Hz peak early swing toe-down in the test walk changed from 0° to 16.4/16.5/16.8°. The planted forefoot remained level. The lowest sampled sole centre across 13 rings on the left shoe stayed within 0.83 mm below ground. No shoe collision simulation is involved. [Linux measurements](../../BENCHMARKS.md#forefoot-release--2026-12-24).

A separate 60 Hz check sampled both shoes over three seconds for each canonical male, female, child, elder and toddler rig at 0.8, 1.25, 1.65 and 3.0 m/s. Across these 20 flat-ground cases the minimum height changed by less than 0.001 mm per case. Stairs and uneven terrain remain unverified.
