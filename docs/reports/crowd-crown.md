# Rounding the crowd skull

![The suburb at five metres, from the front, three-quarter and side](../screenshots/realism/crowd-crown-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. The [walking replay](crowd-head.md) uses the same pose, light and camera, without glasses. The earlier street hold predates the eyewear pass. Twenty people remain visible in each hold. The forced switch on Laptop still changes the nose, skin and hairline.

## What changed

The top used to look like a small flat patch between two straight edges. In [MOT17-09 at 16.7 and 16.9 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.7,17) and [MOT17-02 at 10.5 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.5,11) the outline bends more gradually. The second clip has dark hair and low contrast. Neither video is calibrated to the game.

![Medium in morning sunlight](../screenshots/realism/crowd-crown-front.png)
![Laptop in profile](../screenshots/realism/crowd-crown-side.png)
![Laptop in shade](../screenshots/realism/crowd-crown-shade.png)

The [older cast](crowd-eyewear.md) is paused five metres from the camera at tick 122. The three exposed crowns in columns 1, 2 and 4 show the strongest change. With head width W measured about 0.4 W below the top, take the mean vertical drop from the top at ±0.30 W and divide by the drop at ±0.37 W. On the previous front views that ratio was 0.74–0.75. The detailed heads measured 0.55–0.59, the revised crowd 0.56–0.59 and the street samples 0.53–0.68. Different hair and angles make the last range a visual guide.

An independent review traced edges against the local background, holding width and centre fixed for the crowd comparison. Across all nine views the mean absolute difference from the detailed model fell from 0.118 to 0.023. A smaller adjustment gave 0.031. The width of the outline within 0.035 W of the apex came closer too, with mean absolute error down from 8.18 to 5.16 percentage points of W. At ±0.37 W the drop error went up slightly, from 1.29 to 1.45 points. No sampled apex shifted more than 0.07 pixels.

## Geometry and motion

Instead of evenly spacing the rows by height, the last two below the cap sit at 80.3% and 92.4% of head height above the chin. In the four canonical bodies the largest gap from sampled points on the detailed front and rear profile to the shared mesh fell from 4.23 to 2.19 mm. Moving only one row gave 3.49 mm. The smaller two-row change gave 2.40 mm.

![Younger cast with short and tied hair, all wearing glasses for comparison](../screenshots/realism/crowd-crown-hair.png)
![Alternate frames of the same walker, previous above revised](../screenshots/realism/crowd-crown-turn.png)

The second walker turns over 13 frames at 60 Hz. The curve follows the head. The shaded fourth head still narrows too quickly, and the hair on the younger cast still reads as a shell. [Linux checks and costs](../../BENCHMARKS.md#crowd-skull--2026-12-28).
