# Holding a backpack strap

[Four-second replay](../screenshots/realism/strap-grip.mp4) · [Timings](../../BENCHMARKS.md#strap-grip-and-frame-timing--2026-12-23)

![Same conversation before and after, with frontal and reverse views](../screenshots/realism/strap-grip.jpg)

The upper row shows 6a42baa. The thumb closes on empty space because the original strap was painted onto the jacket. Below, the near mesh has raised webbing. Its center follows a point between the thumb and curled index finger while the ends stay attached. The speaker's free hand can still open independently.

## Reference and fit

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.85), the hand on the purple jacket stays within about three horizontal pixels of the strap over 48 pixels of travel. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.6), the person in green keeps one hand compact while opening the other. The [earlier frame notes](hand-motion.md#street-observations) give the sample coordinates. The clips establish relative motion. They do not resolve fingertip depth.

The comparison uses the same 640×360 hands replay at frames 36, 52 and 60. For the last two views aim at (0.48, 1.27, 0.10) from (−0.35, 1.55, 1.14) and (1.22, 1.52, 1.12). The reverse view exposed the strap clipping through the jacket on the first attempt. Moving it outward cleared the jacket, but a round approximation to the index finger intersected the webbing by about 8 mm. Adjusting the slope through the grip brought that estimate below 1 mm in the matched case.

At conversation phase 0.73, the nearest thumb and index vertices were approximately 0.6 and 0.3 mm from the strap. This check samples each panel on a 41×41 grid after skinning. Across 18 further combinations of build (32, 110, 230), canonical female, male and child bodies, and seeds 442 and 803, the largest sampled distance was 6.3 mm. Some hands still fit loosely. These unsigned distances cannot rule out local intersections. The webbing still bends too sharply at the lower chest.

The near pack adds 88 vertices and 160 triangles to the existing surface and one chest child to the rig. Distant characters keep the shader strap. Four 128-person frames compared byte for byte against 6a42baa with buffer fingerprint 3404096658 over 120 updates. The later width adjustment only touches near packs.

The fixed-pose regression samples the skinned pads with at least 90% influence from the relevant digit chain. It measured 0.82 mm at the thumb and 1.53 mm at the index, with 6.05 mm fingertip clearance from the shirt. It checks attachment over another 30 updates and release on reset. The software Vulkan replay reported 11 draws and 63,378 primitives at each of four samples, up 320 primitives with the same draw count.

## Following the jacket

![Original upper row and curved lower row at rest, during the grip and from behind](../screenshots/realism/strap-curve.jpg)

The pale strap in MOT17-02 follows a continuous diagonal above the hand. In MOT17-09 the dark bag edge curves below the free hand. Neither source gives a physical bend angle. The original game strap formed a pronounced corner against the chest. Frames 2, 52 and 60 use the cameras above on f3b20bf and the revision. The jacket now supports a curved strip with a separate fitted section at the grip. The collar still cuts through the hair in the reverse view.

For the free strap, average each four-corner skinned cross section below the grip midpoint. Take the largest angle between successive segments over the eight-second replay. At 120 Hz the maximum fell from 57.2° to 19.1°. Across the 18 additional body and seed combinations above, sampled at 10 Hz, the worst case fell from 69.3° to 26.0°. The 30° regression limit is an engineering check for visible corners. Thumb and index distances in the shorter test were 0.82 and 1.54 mm.

## Collar clearance

![Front and reverse crops before and after folding the collar under the hair](../screenshots/realism/collar-clearance.jpg)

In [MOT17-02 at 4 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=4,5) dark hair overlaps the red garment at the shoulder. In [MOT17-09 at 14 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14,15) it falls past the light neckline in continuous sections. The footage supports the layering, without resolving the hidden shape of the collar. In the top row from 2eaf3db, pink wedges cut across the hair. The lower row folds the side and rear lip under long hair at mesh construction. The front opening stays intact.

These crops use hands frame 52 and reverse frames 10 and 60 with the cameras above. In ten 640×360 reverse frames spaced ten frames apart starting at zero, the nape rectangle x 375–513, y 46–85 had 3,796 pink pixels before and 25 after (8-bit R > B + 18 and B > G + 3). This rectangle also includes a sliver of exposed shoulder. Separately, the upper rim intersected the outer hair curtain in 80 of 80 sampled poses before and zero afterward over eight seconds at 10 Hz. The regression uses 16 poses at a 60 Hz simulation rate and checks the rim in millimetres for numerical precision. This covers the matched wearer, not every haircut or outfit. Hood geometry is unchanged. The far ends of the hair still move as one piece.
