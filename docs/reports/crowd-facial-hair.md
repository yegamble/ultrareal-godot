# Facial hair across detail levels

![Street replay with a silver beard](../screenshots/realism/crowd-facial-hair-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. The [suburb replay](crowd-hairline.md) holds the same five-metre glance at 17:15 with the beard flag on for this walker. Both runs keep 20 people visible, the same replay pose, camera and skin byte (116). The room visible behind the walker varies as the street streams in. Use the fixed gallery for pixel measurements. The gallery below forces two full and two trimmed beards, followed by stubble. The second walker uses a darker complexion to check contrast. The resident group at the end uses the original appearances.

In [MOT17-09 at 16.4–16.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,17) short facial hair rises toward the ear with a lighter cheek above it. An earbud cable crosses the jaw. [MOT17-13 around 20.24–20.60 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.24,20.7) shows a compact dark jaw below a lighter cheek. Blur and the dark collar limit that comparison to broad shape. Neither clip resolves individual whiskers.

![Front in direct sun on Medium](../screenshots/realism/crowd-facial-hair-front.png)
![Laptop profiles in sun](../screenshots/realism/crowd-facial-hair-side.png)
![Laptop three-quarter views in shade](../screenshots/realism/crowd-facial-hair-shade.png)

The silver moustache used to vanish. The red fraction of RGB in its centre changed from 43.5% to 35.6%, against 36.3% on the detailed model. The lip beneath it stays warmer at 47.8%. Average five by two pixels centred on column 55 starting at row 73 and again at 77 in the first frontal crop. The detailed crop uses column 52. On the second profile, mean lower cheek luma divided by upper cheek luma fell from 0.70 to 0.49. The detailed face measures 0.36. Use 3 × 2 patches starting at (176, 73) and seven rows higher in the profile strip, or (181, 75) on the detailed model.

![Detailed, rejected first pass, softened and final](../screenshots/realism/crowd-facial-hair-trial.png)

Independent review caught the square corner on the third walker's beard and the red band under the fifth jaw in row two. A face coordinate also affected the shirt triangles at the throat. Keeping the style constant across each instance fixed that. The third row softens dark hair to preserve the gradient in the skin. The last extends the taper under the chin. The cheek edge is still too straight on the silver beard.

![Four states on the same adult template](../screenshots/realism/crowd-facial-hair-detail.png)
![Unmodified resident appearances](../screenshots/realism/crowd-facial-hair-residents.png)
![Previous and revised crowd over 13 ticks](../screenshots/realism/crowd-facial-hair-turn.png)

The inspection strip shows a bare face, heavy stubble, a trimmed beard and a full beard. The last pair follows the third walker every other tick at 60 Hz. Colour now stays on the jaw, but the shared template lacks the volume of the detailed beard. In shade the fourth mouth still merges into the beard. [Linux checks and performance](../../BENCHMARKS.md#crowd-facial-hair--2026-12-28)
