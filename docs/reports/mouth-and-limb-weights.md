# Mouth corners at five metres

![Matched street replay. Original above and revision below.](../screenshots/realism/mouth-and-limb-weights-street-zoom.png)

The [previous walker](cheek-and-lower-lid.md) has a dark line right across the lips. At [13.0 and 13.2 s in MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) one corner is hard to distinguish while the centre remains dark. In [MOT17-09 at 14.9 and 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15) the weaker corner nearly disappears as the head moves. Neither clip resolves the same face, lighting or angle as the game.

## Lip contact

![Original, first trial and revised on Laptop, then Medium](../screenshots/realism/mouth-and-limb-weights-trials-zoom.png)

The crease now fades earlier where the lip relaxes. It reaches further into the cheek on the lifted side. In the two clips the weaker corner measured 33% and 41%, then 39% and 12% of the centre dip. A one-pixel offset can change one reading from 33% to 92%. These are observations of different walkers, with poor precision at this size.

In the controlled frontal pan the weaker corner fell from 79.8% to 64.9% on Laptop and from 78.9% to 58.2% on Medium. The first trial still gave 71.4% on Laptop and 65.7% on Medium. The centre remained legible, dipping 33.2 and 32.8 luma levels in the final renders. For the oblique pan the change was smaller, from 79.7% to 71.0% and from 70.3% to 62.3% respectively.

[Enlarged lip pans](../screenshots/realism/mouth-and-limb-weights-mouths-zoom.png) use every second position. [Front, oblique and profile](../screenshots/realism/mouth-and-limb-weights-combined-zoom.png) use the middle position in each pan. [Three lighting conditions](../screenshots/realism/mouth-and-limb-weights-controls-zoom.png) and [a head turn](../screenshots/realism/mouth-and-limb-weights-turn-zoom.png) compare the same residents. The [two-second glance](../screenshots/realism/mouth-and-limb-weights-mature-zoom.png) uses the usual balding cut on Medium. The existing staged overlap obscures part of the jaw.

## Speech in profile

![Previous and revised moving profiles at close range](../screenshots/realism/mouth-and-limb-weights-speech-zoom.png)

At close range the original speaking mouth failed the existing [shadow check](mouth-stability.md). The first change to resting lips left the same 75 dark samples against a minimum of 90. A trial with stronger shading in the open corners produced 205 in a fixed-step run. A smaller increase gave 115 with the documented command and 128 with a fixed step, compared with 86 on the original fixed-step run. The peak isolated dip was 19.53 and 20.17 levels respectively, below the 30 limit. Both beard replays passed. The shadow follows the existing opening. Speech timing and geometry are unchanged.

## Street and limits

[Both orders](../screenshots/realism/mouth-and-limb-weights-order-zoom.png) repeat oblique and profile in the same 122-tick suburb pose, five metres from eye level on Laptop.

The native replay moved several pixels relative to the previous run. Measured on the new pair alone, the front centre dip grew from 17.3 to 23.8 luma levels. The sides fell from 15.5 to 14.1 and 15.6 to 13.3. These are medians over the last six frames at crop columns 47, 54 and 62, row 75, relative to (744,412). At an angle the far side meets the background. On the visible side at column 64 the dip fell from 22.1 to 19.3 in the first comparison and from 18.4 to 17.7 in reverse order. That second change is smaller than the variation between repeats.

Use the [five-metre procedure](short-crown-profile.md#reproduction) with the age cast and forelock pan. At (803 − frame,487), compare the middle three columns with groups centred four pixels either side. Within two rows of the expected seam, find the largest difference between a row and the mean of the rows two pixels above and below. Take the weaker side divided by the centre in each frame, then the median of nine positions.

A small notch left of centre still stands out on Laptop. The silver hair still forms parallel streaks above the ear. The skin is too uniform, especially in shade. Tier 2 Characters stays open. [Linux timings and mesh checks](../../BENCHMARKS.md#mouth-corners-and-limb-weights--2026-12-28).
