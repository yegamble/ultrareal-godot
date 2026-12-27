# Where tied hair leaves the forehead

The resident with a ponytail had the same low fringe as a short cut. The edge dipped into the middle of the forehead, then rose toward the temple. In [MOT17-09, 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3) the exposed part sits high and the roots sweep down over one temple. In [MOT17-02, 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) the dark hair blends into the shaded temple. That frame gives no reliable edge for a pixel measurement. Compare silhouettes at similar apparent head size. Actual range and hair tension in the clips are unknown.

![Five metres, original above revision. Laptop in sun and shade, Medium in sun, profile and a more frontal angle](../screenshots/realism/tied-roots.png)

[Enlargement](../screenshots/realism/tied-roots-zoom.png) · [Five residents and alternate parts](../screenshots/realism/tied-roots-cast.png) · [Camera pan](../screenshots/realism/tied-roots-pan.png)

## Following the part

Raise the roots beside the part and lower the heavier side. Keep the sideburns and nape in place. The fine locks and larger masses now share the same sweep. No change to the distant model, triangles, shader or animation.

![Left to right, original, selected sweep, gentler sweep](../screenshots/realism/tied-roots-trials.png)

At 1600×900, run the [five-metre preview](gaze-contrast.md) with `residents Laptop`, append `shade` or `pan`, or use `residents Medium` with and without `side`. At x = 566 and 578, average three columns and find the largest increase in greyscale from row y−1 to y+1 for y = 309…326. Subtract left edge height in screen coordinates from right. In the six lit frames, the same strips six pixels either side of the [near eye](gaze-contrast.md) gave drops of 8, 4, 4, 6, 4 and 6 pixels. This is one person's hairline.

| Light | 49439f6 | Revised |
| --- | ---: | ---: |
| Laptop sun | −1 px | +6 px |
| Laptop shade | −2 px | +6 px |
| Medium sun | −1 px | +6 px |

The gentler 4 px trial kept a small notch. Independent review preferred the 6 px sweep. The last pair in the cast uses a temporary styling override on all five residents and changes their headings. Both temples stay covered, though the redhead's forehead looks high. The ponytail still forms a single solid arc and the cheek has a hard horizontal shadow. Tier 2 Characters remains open.
