# Short hair in light and shade

![Laptop at five metres. Original, 16, 24 and 32 vertical noise cells across the head. First, middle and last pan frames.](../screenshots/realism/short-highlights-trials-zoom.png)

In [MOT17-09 at 6.5–7.5 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.5), short grey tufts change direction in small patches. In [MOT17-02 at 12.9–13.2 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.2) the darker silhouette holds together but the highlights break up before they reach the ear. The game showed three parallel streaks running nearly the full temple. Holding the strand coordinate constant in the [last trial](brow-fringe.md#next-comparison) removed them at the cost of most of the texture.

For short hair only, shorten the regions that catch light along the existing sweep. Anchor the change at 77% of head height. At a reference height of 230 mm the vertical scale of the broad noise falls from about 33 to 10 mm. The alpha of the near rig's hair colour selects the length. Opacity still comes from the hair surface. The finer strands also sample the broad pattern, so check their tips in motion.

Separate review preferred the third column. The second still has stripes. The fourth scored best on alignment but grew a chain of dark loops near the crown. With the [same sampling](brow-fringe.md#next-comparison) the four Laptop coherence scores are 0.86, 0.73, 0.51 and 0.29. Gradient strength on the same patch went from 13.5 to 12.6 in the selected trial. Clips ranged from 0.21 to 0.49 with different cuts, lighting and compression. Use that range as context only.

## Following the head

![Before and after in each view. Oblique Laptop and Medium, then profile Medium and Laptop.](../screenshots/realism/short-highlights-tracks-zoom.png)

Use `people_five_metres.gd` at fixed 60 Hz, render loop disabled, with output directory then `age Laptop bridge` and `age Medium bridge`. The regression uses central differences in a fixed 10×8 patch from (340,294) on the oblique walker, moving one pixel left each frame. This omits the one-pixel shifts in the video comparison. Compare the two eigenvalues of the summed gradient outer products. Their difference over their sum reaches one for parallel stripes. Require median alignment at most 0.78 with RMS gradient 8–18 luma levels per pixel, so a flat patch fails as well.

| Nine frames | Alignment before → after | Gradient before → after |
| --- | ---: | ---: |
| Laptop | 0.94 → 0.53 | 12.8 → 11.8 |
| Medium | 0.95 → 0.52 | 13.2 → 12.3 |

Across the Laptop crown and temple (331,282), 42×30 pixels, the largest aligned step fell from 20 to 18 levels. The 99th percentile held at four. The smaller [fringe window](brow-fringe.md#short-fringe) had a larger shift in 3×3 means, 2.78 to 3.44. In Medium profile the largest single-pixel step rose from 11 to 14 while the 3×3 peak held at 2.56. No distracting flashes stood out in the pans. The crown silhouette remains too smooth.

![Silver and brown hair from the front and side and under different light. Original above, revised below.](../screenshots/realism/short-highlights-tone-zoom.png)

[Full cast comparison](../screenshots/realism/short-highlights-cast-zoom.png) · [Linux cost and constraints](../../BENCHMARKS.md)

## Street replay

![Five-metre front, three-quarter and side. Original on the left, shorter highlights on the right.](../screenshots/realism/short-highlights-city-zoom.png)

[Street context](../screenshots/realism/short-highlights-street.png) · [Repeated oblique view](../screenshots/realism/short-highlights-oblique-zoom.png)

Use the [suburb 7 replay](shaded-eyes.md#street-replay) at 17:15 on Laptop. At pause give the 61-year-old walker the short cut for both captures, retain his grey colour and reapply the mesh and look. Replay 122 fixed ticks. Alternate the original and revised shaders, settling for 16 frames per view at 0, −0.7 and −1.5 radians. All eight images held one near rig and 19 crowd instances with 34 active residents. The cut override lives only in the capture harness.

The frontal streak at (794,445) broke up, with alignment falling from 0.76 to 0.51. In profile at (793,452) it went from 0.86 to 0.66. The back reads almost curly now. The three-quarter view at (782,450) still looks striped. Alignment there went from 0.83 to 0.83 then 0.88 to 0.82 as exposure shifted. A triangular forelock and smooth scalp outline remain conspicuous. Revisit those shapes before increasing noise. Tier 2 Characters stays open.
