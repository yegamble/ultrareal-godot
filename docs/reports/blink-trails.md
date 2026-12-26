# Dark speckles during rapid closure

[Quarter-speed comparison](../screenshots/realism/blink-trails.mp4), b804922 left, same [glance](lid-motion.md) and render settings. Watch the near eye just above the lash line at tick 125.

[MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3) shows a dark, compact eye region in shadow as a pedestrian turns. [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6) shows softer eye shadows in daylight. Neither resolves individual lashes. The isolated black pixels left behind the moving lid in the game are a rendering issue.

The original 640×360 Linux preview used FSR2 at 85% scale. An isolated native-resolution control without temporal reconstruction reduced peak dark pixel contrast on tick 125 from 126 to 32. It missed the previous camera-specific lid height bound by 0.05 pixels. Both resolution and reconstruction changed in this diagnostic. All scored comparisons use the original FSR2 settings.

The [render check](lid-motion.md#render-check) now subtracts each pixel's 8-bit luma from the mean of its four direct neighbours, over x 192–289 and y 168–182 on ticks 123–132. The limit of 75 exceeds the native control's peak of 70 and catches the two original closure outliers. It is a regression threshold for this camera.

The upper lid now closes at an even rate for 46% of the turn blink, rests until 55%, then releases smoothly. The lower lid rises later in both natural and turn blinks. Earlier trials that brightened the pupil or softened the lash still left dark outliers and were discarded. The eye colours, projection, resolution and population settings remain unchanged.

On the matched 44-frame replay the original failed ticks 124 and 125 at 106.1 and 126.1. The revision passed at 64.6 and 73.4, reducing the peak by 42%. Open frame 122 measured the same lid height (174.73). The turn blink reached full closure at 30, 60 and 120 Hz and lasted 167–175 ms above 1% closure. Mild residual speckling remains. The threshold is specific to this replay and does not establish temporal stability on other faces or Metal.

[Linux performance](../../BENCHMARKS.md#blink-trails--2026-12-24).
