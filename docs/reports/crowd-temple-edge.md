# Where the head sits above the shoulders

![Street replay from the front, oblique and profile](../screenshots/realism/crowd-temple-edge-street.png)

The top row shows the detailed rig at five metres. The middle row shows the [previous shared model](crowd-lip-shadow.md) and the bottom row the revision. The suburb replay holds the pose and camera for 12 frames at each angle, with one detailed and 19 shared residents before the switch and all 20 on shared models afterwards. Background streaming differs on the left of the middle view. Only the head is used for the comparison.

In [MOT17-02 at 12.9–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) the chin leads the trunk as the shoulders turn away. In [MOT17-09 at 5.8–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.8,6.2) a grey sweep stays close to the cheek during a turn. The game’s shared head sat farther back than the detailed one. Accounting for the wearer’s bend reduced the median forward difference from 18.7 to 3.3 mm in the walking sample. Those distances compare the two game rigs. Neither video provides a calibrated depth measurement.

![Profile and shoulder length](../screenshots/realism/crowd-temple-edge-side.png)
![Rear angle and ends over the shoulder blades](../screenshots/realism/crowd-temple-edge-rear.png)

In [MOT17-09 at 14.9–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.3) the dark mass narrows towards the shoulder. The fourth game resident’s long hair used to end in one thick sloping line. The first revision ran 11 px below the detailed hair. Lifting individual ends reduced that to 7 px. At the lower back of the profile crop (x 0–36, y 94–115, R < 86, R ≥ G, R > B + 2) coverage changed from 163 to 122 pixels against 107 on the detailed model. The tips still bunch together from behind.

![Raised hands in shade](../screenshots/realism/crowd-temple-edge-shade.png)
![Light from the opposite side](../screenshots/realism/crowd-temple-edge-reverse.png)

An independent review of the two street sequences flagged the first version’s splayed fingertips. The second version curls the little and ring fingers in and narrows the middle gap. On the blue sleeve, count the first twelve rows of the warm hand silhouette in shade with a background gap of at least two pixels. The count went from zero to eleven to four. The detailed hand gives three to seven rows as the red minus blue threshold varies from zero to three. On the white sleeve it went from two to ten to six at threshold one. Both shared hands still use a fixed curl and can miss the strap.

![Same five walkers under frontal light](../screenshots/realism/crowd-temple-edge-front.png)

## What survives the switch

![Previous and revised transitions at a fixed camera](../screenshots/realism/crowd-temple-edge-history.png)

Previous above, revised below. From left to right the shared model settles for 12 frames, the detailed model replaces it for 12 frames, then the shared one returns for 1, 8, 12, 24 and 36 frames. The head stays still. Compared with the first column, the second column’s mean absolute RGB difference over the head (x 35–85, y 34–94) fell from 10.90 to 9.28 levels. At frame 12 after returning, the residual went from 3.76 to 3.81. The better alignment has little effect on the trail.

At the temple, sample x = 53, 52, 51, 51, 51, 50, 50, 49, 49, 49 on successive rows 53–62. Count pixels more than ten luma levels darker than both horizontal neighbours. Both versions give zero in the first column and seven at frame 12 after returning. Median contrast there fell from 23.5 to 15.5 levels. At frame 24 the previous model had zero and the revised one still had two. Both cleared by 36. This paused Laptop replay retains FSR2. The exact frame counts may differ in motion.

![Age and complexion variation in shade](../screenshots/realism/crowd-temple-edge-age.png)
![Oblique turn](../screenshots/realism/crowd-temple-edge-motion.png)
![Turn in profile](../screenshots/realism/crowd-temple-edge-profile.png)
![Distance check at 22 metres](../screenshots/realism/crowd-temple-edge-far.png)

The last four comparisons show the previous model above the revision. The face still looks flatter than the street footage. The abrupt hairline, profile of the nose, angular sleeve joins and missing hand contact stand out. [Measurements and hardware](../../BENCHMARKS.md#crowd-posture-and-long-hair--2026-12-29).
