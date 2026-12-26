# Skin in side light at five metres

![Medium side light, before at left and revision at right, enlarged four times](../screenshots/realism/temple-light-step-zoom.png)

In the [native crops](../screenshots/realism/temple-light-step.png), a rectangle runs from the temple to the cheek. The same shape appears on two people with different hair, complexions and facial hair. It ends abruptly just below the eye. In [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5) and [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) there is a gradient across the temple. The darker clip has a steep fall near the hairline, but it bends toward the cheek.

To separate a corner from a simple gradient, take four adjacent 2×2 luma means and subtract one diagonal sum from the other. Use the absolute value. At (794,305) and (1243,316), the two lower corners went from 8.2 and 6.5 levels to 0.0 and 0.2. Moving the sampling point one pixel in either direction raised the revised maxima to 3.8 and 1.8. The two video samples at (172,141) and (518,236) measured about 1 level, with local maxima 3 and 4. Compression, pose and lighting differ. These examples cannot establish realism.

## Isolating the edge

![Controls in side light](../screenshots/realism/temple-light-controls.png)

From left, a888535, screen scattering disabled, backlighting disabled, the facial suppression removed, one fade based on distance to the nearest boundary, and two overlapping fades. The first two controls each left a seam. Disabling tint alone also left it. Both light paths use the same suppression mask. Removing it everywhere reduced the shade-to-cheek contrast from 58% to 49% on the bearded face. The final version keeps 52% and leaves the lit cheek and eye contrast unchanged. The single fade left a larger step at the forehead.

The near shader now fades the skin response towards the ear, upper forehead and chin, raising the transition below the eye towards the temple. It shares that weight with the warm cheek colour. The crowd path and eye, nose and lip detail stay intact.

## Reproduce the regression

Use Godot 4.5.2 with a display on the Linux test machine. Run the five-metre preview with `--fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy --path game -s res://devtools/people_five_metres.gd -- <scratch-directory> residents Medium side check-temple`. The preview renders at 1600×900 with a 42° vertical field of view. The optional check failed against a888535 and passed after the change. The regular capture still reports the values without enforcing a limit.

Average six pixels in each row and find the largest jump between adjacent rows, separately for luma and red minus blue. The fixture checks for steps below 5 display levels and eye contrast above or equal to 15% on both faces. These bounds apply to this capture only.

| Top left, height | Peak luma step | Peak red minus blue step |
| --- | --- | --- |
| (794,300), 10 | 8.83 → 1.67 | 12.67 → 3.17 |
| (1244,293), 27 | 8.67 → 2.50 | 8.67 → 2.00 |

## Where it still looks artificial

[Five residents](../screenshots/realism/temple-light-cast.png) show the original above the revision in each pair. Medium side light, Laptop sun and shade, then Medium sun. [Turn](../screenshots/realism/temple-light-turn.png) at steps 0, 6, 12, 18 and 24. [Pan](../screenshots/realism/temple-light-pan.png) at offsets 0, 2, 4, 6 and 8 pixels. The frontal beard and forehead still look sculpted. In Medium sun the sharpest two-pixel drop on the outer cheek of the middle face fell from 27.5% to 25.4% but the peak at x814–816 now repeats on all ten rows, up from eight. The side-lit fix did not restore all the subtle plane changes in real faces.

![Same paused suburb walker, original left and revision right](../screenshots/realism/temple-light-street.png)

[Enlarged crops](../screenshots/realism/temple-light-street-zoom.png) and [street context](../screenshots/realism/temple-light-street-wide.png). Suburb seed 7, 08:15, Laptop. Pause the scene, move to five metres from the walker at eye height and switch the near material between the two shaders. Allow 16 draws per shot. Temporal reconstruction and moving foliage can still vary. Use the controlled side view for measurements. The right-angled seam is much less prominent in the street lighting, and the red curls still read as a solid mass. See [Linux timings](../../BENCHMARKS.md).
