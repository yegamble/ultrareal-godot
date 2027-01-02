# Hair behind the ear at five metres

In the [previous replay](temple-and-shoulder.md) the edge retreated diagonally above the neck, with an exposed wedge of skin behind the ear. The ear read as a narrow slot. In [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.4) there is a break of light on the rim. The skin behind it is darker than the lobe. The short locks follow the ear before curving towards the nape. In [MOT17-13 at 19.5 and 19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.7) the diagonal remains pronounced in rear view. Motion blur limits what those frames show of the folds.

## Separating light and shape

![Main, ear alone and hair with ear. Laptop, then Medium.](../screenshots/realism/ear-and-sideburn-choices-zoom.png)

The first change shades the skin beneath the actual rear contour of each ear. The rolled rim catches more light while the canal stays in shadow. The second extends the existing feathered locks behind each ear. The ends vary with the local curl. Square trims keep their shape.

Across nine positions at five metres the profile edge retreated 4.02 px on Laptop and 4.10 px on Medium over eight rows. Changing only the ear gave 4.03 and 4.10 px. With the locks included the result was 2.17 and 2.27 px. The silver profile in MOT17-09 measured 1.63 px. The two rear samples in MOT17-13 gave 5.72 and 5.53 px, wider than the game’s revised rear of 3.28 and 3.41 px. These people have different haircuts and head angles. The narrower line has stronger support in profile than in the rear views.

[Profile](../screenshots/realism/ear-and-sideburn-profile-zoom.png) and [rear](../screenshots/realism/ear-and-sideburn-nape-zoom.png) show frames 0, 4 and 8, before and after per preset. Smoothing the silver hair texture above the ear looked almost identical and raised the maximum aligned pixel change around the ear from 7 to 9 levels on Laptop. We kept the existing texture. The same trial lowered the Medium peak from 11 to 7.

[Side light on a balding head](../screenshots/realism/ear-and-sideburn-sidelight-zoom.png) isolates the ear from the longer ends. [Five trims](../screenshots/realism/ear-and-sideburn-trim-zoom.png), [other residents in varied light](../screenshots/realism/ear-and-sideburn-controls-zoom.png) and a [moving glance](../screenshots/realism/ear-and-sideburn-turn-zoom.png) use the original and revised versions in pairs.

## Street check

![Same walking pose on Laptop. Original above, revision below.](../screenshots/realism/ear-and-sideburn-street-zoom.png)

The suburb replay uses the same 61-year-old resident, short cut and 122-tick walk for both meshes. The camera stays five metres from eye height with a 42° field of view. All 14 captures kept one close rig and 19 crowd residents. Each block draws 16 frames. The profile, rear and oblique cameras show original, revised, revised, original. The front uses one pair.

[Both orders in profile and from behind](../screenshots/realism/ear-and-sideburn-order-zoom.png) show a shorter diagonal. In the final frame of each profile block, the edge retreated 4.50 to 2.59 px in the first pair and 3.41 to 2.47 px when shown in reverse. The street measurement below uses x791 and a threshold of 21. The skin behind the ear became darker relative to the neck in both orders. Across the last six frames the median difference rose from 2.8% to 6.6% and from 2.4% to 7.2%. The sample compares two 3×4 patches starting at (792,475) and (792,483).

Independent review found no new hook or shimmer in the moving cut. Changes at three quarters were hard to separate from temporal variation. The cheek under the silver hair looks unusually flat in both versions.

## Measurement and limits

Use the [five-metre procedure](short-crown-profile.md#reproduction) and the age cast. For the side light add `side check-age` after the preset. In the 1600×900 profile pan, centre on x792 minus frame number, or x802 minus frame number from the rear. Within ten columns on each side, interpolate the first crossing into two consecutive pixels where red minus green reaches 20 levels. Subtract the three-row median at y475 from the one at y467. Report the median over the nine positions. Shifting the threshold by ±4 changes each revised profile result by at most 0.04 px. Video cutoffs of 39 and 32 reflect different exposures.

The ear remains hard to distinguish at a distance and the lower end of the cut forms a sharp point. Tier 2 Characters stays open. [Linux measurements and limits](../../BENCHMARKS.md#hair-behind-the-ear--2026-12-27).
