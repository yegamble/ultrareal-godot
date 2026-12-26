# Lip profile during a glance

[Quarter-speed comparison](../screenshots/realism/lip-profile.mp4) of 1acc21f and the revision. Same [glance](cheek-fall.md) at 60 Hz, ticks 112–155, seed 442. The mouth is closed in this replay.

In [MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3) the shaded mouth becomes less distinct toward the cheek as the head turns. In [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6) a lighter lower lip grades into shadow above the chin. These clips support broad shading cues only. The geometry ranges are authored.

The game drew a uniformly dark seam and gave different faces almost the same profile. Existing face rings now vary the relative projection of both lips by seed and form a shallow hollow below the lower lip. The close shader softens the corners and varies the lower highlight across the mouth. The jaw rig and speech controls are unchanged.

Across the four canonical test identities, upper minus lower projection at the centre was about +0.54 mm on every original face. Revised values range from −0.64 to +0.98 mm. The hollow behind the chin reference increased from 0.18–0.31 mm to 1.49–2.14 mm. Measurements use a normalized head height of 230 mm, centreline depths at 21.5% and 17.7% of head height for lips and 8.5% and 13.9% for chin and hollow.

At tick 135 the corners were 6 greyscale levels lighter than the centre before and 21 after. On the original 640×360 captures take each column's minimum 8-bit luma from rows 249–254. Average columns 274–280 for the centre and 255–259 plus 296–300 for the corners. This checks the closed-mouth shading on one face. There is still no independent muscle motion at the corners.

[Linux measurements](../../BENCHMARKS.md#lip-profile--2026-12-24).
