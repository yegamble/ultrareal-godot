# Hood, temple and nape at five metres

The [previous comparison](short-crown-profile.md) left a straight dark nape, a nearly uniform cheek and a red hood with rigid peaks and a rectangular tab. The hood turned out to be the largest visible defect through the glance. These are game captures. Source images stay out of the project.

![Original, fold trial, then revised cut. Front, oblique, side and rear on Laptop.](../screenshots/realism/temple-and-shoulder-layers-zoom.png)

## Fabric and posture

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) and [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.3) the shoulder reads as a continuous slope. The dark seam is attached to the garment and the loose folds differ on each side. On the walker, the original shoulder was almost uniform. The first trial gave the shoulder a seam and a loose crease. Independent review picked out the rigid collar above it. The final cut turns the lip inward at the back and brings the ends toward the chest on each side of the zipper. The fold responds to the skinned panel and the difference in hip flexion. This approximates twist. It does not simulate cloth collisions.

In a 156×51 crop centred horizontally on the red walker, start at row 492. For rows with more than 22 red pixels, track the left edge and its largest retreat from the furthest outward position. Use red above 55, 1.55× green and 1.42× blue. Median retreat beneath the tab in frames 0, 4 and 8 went from 7 to 1 px in Laptop profile, 6 to 1 in Medium profile and 4 to 0 in both rear views. The rim now sits close to the shoulders. Some hood volume is lost in profile.

The capture tool compares each small patch of cloth to neighbours four pixels away after averaging 3×3. On the two front panels, local contrast across nine positions now spans 2.45–2.83% on Laptop and 2.71–2.99% on Medium. The oblique panel spans 1.94–2.08% and 2.13–2.24%. The highest step in the moving panels was four levels. The original front panels averaged 1.10–1.38%. Example street patches span 3.19% on grey fabric and 8.61% on a contrast seam. Fabric, exposure, scale and compression differ. The comparison supports adding structure without matching a specific number.

[Walking glance](../screenshots/realism/temple-and-shoulder-motion-watch.png) at ticks 0, 6, 12, 18, 24, 48, 96 and 120 on Laptop. The camera follows the first walker's travel. [Medium turn](../screenshots/realism/temple-and-shoulder-motion-glance.png) through tick 24. These fixtures also show a limitation of the test setup. Independently moving actors can intersect.

## Face and hair

The silver walker in [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7) has a broad break in light above the cheek. Its direction changes with lighting and head angle. The adult mesh now rises slightly over the outer cheek and recedes toward the temple. Fullness and cheek height affect the contour. The darker recess uses existing vertex shading. Young heads, eyelids and ears keep their old radii at the sampled locations.

[Profile and three-quarter crops](../screenshots/realism/temple-and-shoulder-cheek-zoom.png) alternate original and revised on Laptop, then Medium. In a shaded 11×10 px profile patch at (802 − pan index, 468), the middle four rows relative to the outer two on each side rose from 0.23% to 0.68% on Laptop and from 0.39% to 0.79% on Medium. The first shading trial reached 0.49% and 0.58%. The final shape concentrates the shading closer to the arch. A bright profile in MOT17-09 gave about 5.6%. The game still lacks much of that facial relief.

In six rear samples of MOT17-09, four showed a rise in light from the roots down the neck and two were nearly level. Both [MOT17-13 samples](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.7) had a pronounced rise. The short cut now shades the skin from its local root heights. The first trial blurred the Medium boundary to 2.16 px and failed the existing 2.10 px limit. Reducing peak shading and moving it lower brought the 20–80% width to 2.04 px on Medium and 1.80 px on Laptop. Baselines were 1.80 and 1.72 px respectively. [Rear pans](../screenshots/realism/temple-and-shoulder-rear-zoom.png) show the original, failed and revised versions per preset.

## Street replay

![Old and revised in the same street, front through rear](../screenshots/realism/temple-and-shoulder-street-zoom.png)

Same [paused Laptop replay](short-crown-profile.md#street-and-motion). One near rig and 19 other residents throughout. The first row is the original mesh. The second uses the later revised block where available. [Both orders](../screenshots/realism/temple-and-shoulder-hold.png) show a small red trace after an abrupt mesh swap. The profile residual at x754–756, y514 fades on subsequent draws. There was also an ObjectDB warning on exit after the replay stopped.

Across the two orders, contrast between 5×5 patches at y467 and y475 rose about one percentage point at the temple (x790 oblique and x807 profile). The oblique change nearer the eye at x797 was −0.02 points. Neck shading changed just 0.42 points, smaller than the variation between original blocks. The street view supports the collar change most clearly. The cheek remains smooth and the hair still ends abruptly by a barely visible ear.

## Reproduction and limits

Use the [short crown setup](short-crown-profile.md#reproduction) with both presets. For moving shoulders use `age Laptop glance`, for a lit turn use `age Medium turn`. Also check [five short cuts](../screenshots/realism/temple-and-shoulder-trim-zoom.png) and [other residents](../screenshots/realism/temple-and-shoulder-controls-zoom.png) under Medium sun, Laptop shade and Medium side light. The paired rows start with f91b2d9. Enlargements use nearest neighbour. [Linux measurements](../../BENCHMARKS.md#hood-temple-and-nape--2026-12-27) include the crowd pose comparison. Tier 2 Characters remains open.
