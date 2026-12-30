# Long hair at the ear, five metres

![Street replay in front, three-quarter and profile views](../screenshots/realism/crowd-hair-at-ear-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. This [Laptop replay](crowd-hairline.md) uses the same walking glance at 17:15 in the suburb with 20 visible people. For comparison the subject wears long light brown hair in all three rows. The live background differs at the left edge of the oblique shot. The other panels use five resident appearances with the long cut forced on each and silver dye on the last.

[MOT17-09 at 7.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.4,7.5) shows hair bending around an ear and falling behind the shoulder. [Later on that street](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.4) two narrow sections reach forward while the ear stays visible. In [MOT17-02 at 15.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.3,15.4) ends fan out at different lengths over the back.

![Laptop profiles in sun](../screenshots/realism/crowd-hair-at-ear-side.png)
![Medium front in sun](../screenshots/realism/crowd-hair-at-ear-front.png)
![Laptop oblique in shade](../screenshots/realism/crowd-hair-at-ear-shade.png)
![Medium rear three-quarter](../screenshots/realism/crowd-hair-at-ear-rear.png)

On the fourth profile the old hair cut a vertical line straight across the ear. Over 32 rows the strongest dark-to-light edge fell inside a three-pixel strip on 31 rows. That fell to 16, against 11 on the detailed head. Search x = 39–57 starting at y = 51 inside the 112 × 126 tile, comparing the mean luma of two pixels on either side. A similar check on the dark hair in MOT17-09 gave 19–24 rows. The camera angles and scale differ, and a loose lock can become the strongest edge.

![Detailed model, exposed ear trial, straight lock trial and final curve](../screenshots/realism/crowd-hair-at-ear-path.png)

The second row exposed the ear but left a wedge below it. Independent review caught a new problem in the third row. All five locks fell the same way, and the silver tip stuck out by up to 15 pixels in the last column. The final row shortens the lock, brings its tip back to the jaw and matches the side of the part to the detailed model. The rear ends on the first and last profiles still look blunt.

![Centre walker before and after](../screenshots/realism/crowd-hair-at-ear-turn.png)
![Two revised cheek locks during movement](../screenshots/realism/crowd-hair-at-ear-locks.png)

Every second tick of 13 at 60 Hz. The middle walker still loses his beard and the shirt opening changes. On separate front and shaded turns the small openings beside the fourth and second faces close without obvious repeated flashing. The centre lock sometimes merges with the cheek shadow. [Geometry checks and Linux timings](../../BENCHMARKS.md#crowd-hair-at-the-ear--2026-12-28)
