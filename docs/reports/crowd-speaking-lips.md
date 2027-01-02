# Speaking faces at five metres

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,5.2), the pedestrian in green turns toward a companion. The lips close, then a narrow dark opening reappears. At frames 138, 142, 151 and 153 a seven-pixel strip across the opening retained 30–38% of the brightness four rows above and below it. The smaller backlit turn in [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.4) retained 62–71% with five pixels and three rows of separation. The footage gives no confirmed speech timing. Head angle, exposure and compression differ.

## Why a small mouth looked hollow

![Five residents speaking under skylight, original, first attempt and revision](../screenshots/realism/crowd-speaking-lips.png)

The same five residents hold a speaking pose on Laptop. The rows show d7e29f4, the first trial and the revision, from top to bottom. In the original, the shader widened a contact shadow across the opening and then shaded the interior again. At this scale a single pixel can see both lip rims. The first trial counted only the fraction covered by the opening. That restored light on four faces but almost erased the narrow opening below the moustache. The revision keeps contact shading as the visible interior narrows. It leaves the closed pose alone.

Run `res://devtools/people_five_metres.gd` with `-- <output> residents Laptop speech`, fixed 60 Hz and the automatic render loop disabled. The script holds tick 132 under skylight and checks the image after 12 draws. Median centre luma (0.299 R + 0.587 G + 0.114 B) relative to the surrounding strips went from 23% to 38% to 33%. The original one-row measurement of the third face retained 64%, 85% and 73% of the adjacent lip rims' brightness.

The dark band on this profile now spans two rows. Measuring both rows in the historical crops above at x = 307 and y = 53, 181 and 309 gives 66.9%, 95.4% and 76.1%. The washed-out trial still exceeds the 82% ceiling. Each dark row must also clear the 22% floor.

## Changing the light and angle

![Long cuts from the front, three-quarter angle and profile](../screenshots/realism/crowd-speaking-views.png)

Native crops from 1600 × 900 with 42° vertical field of view. The nominal eye line of each speaker sits five metres from the camera. The first three rows repeat the comparison in morning sun on Medium. The next three turn the same people into shade on Laptop. The final pair shows the original and revision in profile on Laptop. This set forces long cuts and hoodies to match the [shoulder check](crowd-shoulder-light.md). Four originals retained only 20–24% at the mouth in shade. The same four now retain 28–37%.

![Speaking while turning, six-frame intervals](../screenshots/realism/crowd-speaking-turn.png)

Read down the first three rows for the original at frames 24, 30 and 36. The lower three rows replay the same 0.2 seconds on Medium. The outer upper lid now curves up into the arch on an existing row of vertices. On the second face a five-pixel strip two rows above the eye rose from 38% to 49% of cheek brightness. Six dark rows still merge under that brow. The fifth speaker's mouth is still very dark in front light. A further trial smoothing the lower lid failed the Medium walking check and was discarded.

## The closed mouth in profile

![Stubbled profile, Laptop on the left and Medium on the right](../screenshots/realism/crowd-speaking-profile.png)

The earlier build and the first speech revision both flashed at the silhouette. In the Laptop pan a tracked pixel at (329,305) went from 55 to 78 in one step. Moving just the hollow outward helped the pan but flattened six of ten profiles. Moving the chin with it put the lower lip too close to the chin on the older resident. The final version caps their shared displacement at 0.48 mm on a 230 mm head and spreads some of the reflected light below the lip. That pixel now goes from 53 to 58. The maximum over the tracked 8 × 8 area dropped from 23 to 13 on Laptop and 11 to 10 on Medium. Median crease contrast moved from 10.48% to 12.98% and 12.17% to 12.01% respectively.

The top row is the baseline and the lower row is the revision. On each preset the three columns show frames 0, 6 and 7 of the existing nine-frame `curls <preset> side check-mouth` pan. The pan test measures reconstruction at one speed and angle.

In a separate review, the same crease measurement on three brighter [MOT17-09 profiles](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,17.45) gave 21–30% on frames 492, 506 and 523. One pixel inward the game retained about 3% contrast against 6–12% in the footage. The shaded game profile still looks faint. The lighting difference limits the comparison.

## In the street

![Staged suburb replay from the front, oblique angle and side](../screenshots/realism/crowd-speaking-street.png)

This Laptop replay uses the same 61-year-old resident in suburb 7, the same red hoodie, original receding cut, clear weather at 17:15 and speaking tick 49. The camera moves around a fixed eye anchor at five metres. Each row has one detailed rig and 19 crowd figures visible. The runs had different numbers of active background residents (38 and 34). The mouth change is subtle. The eyebrows and the evenly spaced grey points behind the ear still read as drawn shapes.

[Timing, limitations and full population](../../BENCHMARKS.md#speaking-at-five-metres--2026-12-29). Tier 2 Characters remains open.
