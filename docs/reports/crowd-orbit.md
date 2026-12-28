# Eyelids and cheekbones at five metres

![Suburb in late afternoon](../screenshots/realism/crowd-orbit-street.png)

**Detailed, previous crowd, revised crowd** from top to bottom. The [Laptop street replay](crowd-hairline.md) follows a 61-year-old walker in a spontaneous glance. The following gallery fixes the pose, camera and lighting for five regular residents. The four crowd templates still share much of their facial structure.

![Laptop three-quarter shade](../screenshots/realism/crowd-orbit-shade.png)
![Medium in sunlight](../screenshots/realism/crowd-orbit-front.png)
![Laptop profiles](../screenshots/realism/crowd-orbit-side.png)

In [MOT17-02 at 13.0 and 13.2 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.3) and [MOT17-09 at 14.9 and 15.0 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.1), the lid fades into the cheek. In the old crowd, the entire lower edge of the eye brightened in one horizontal strip.

Start at the darkest of three rows around the eye, averaging the middle five pixels. Across seven columns, find the biggest rise in average brightness over the next five rows. Divide by the mean of rows four and five below the eye. The two clips gave 21–25% using display luma. Different light, compression and viewing angles limit this to a visual comparison. The five shaded game eyes went from **32.8% to 26.9%** at the median. The detailed faces measured 24.9%. Six of seven columns used to brighten most on the same row. Now four do, as on the detailed models. The fourth walker still has six.

![Detailed, previous crowd, early trials and final](../screenshots/realism/crowd-orbit-trial.png)

Independent review caught the dark dots in row three. The next version gave the pupils more light, but the fifth sunlit walker still had a dark hollow over the eye. In the last row, the upper lid catches more light and the lash thins towards the corners. The darkest two by two pixels over that eye now average 15.8% of local cheek brightness against 12.7% on the detailed face. The first trial was 7.5%. The second and third residents still have flatter faces in sunlight.

![Previous and revised eyes turning on two fixed heads](../screenshots/realism/crowd-orbit-gaze.png)
![Walking through a glance, every second tick](../screenshots/realism/crowd-orbit-turn.png)
![Older walkers in shade](../screenshots/realism/crowd-orbit-age.png)

Each pair shows the previous crowd above the revision. These short sequences still show rigid hair outlines and similar resting expressions. [Linux measurements and limits](../../BENCHMARKS.md#crowd-orbit--2026-12-28)
