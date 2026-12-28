# The crowd nose in profile

![Late afternoon suburb replay, front to profile](../screenshots/realism/crowd-relief-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. These five-metre crops repeat the [street glance](crowd-lids.md), with the same walk, time of day and camera. All 20 visible residents remain in the scene. Look at where the bridge ends and the space above the lip begins.

![Medium in morning sunlight](../screenshots/realism/crowd-relief-front.png)
![Laptop profile](../screenshots/realism/crowd-relief-side.png)
![Laptop three-quarter in shade](../screenshots/realism/crowd-relief-shade.png)

The [MOT17-02 turn, frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) and [MOT17-09 at 14.9 and 15.0 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.1) show a dark underside beneath a lighter nose tip. The closed mouth loses contrast towards the corners. Each pair follows one person. Different cameras, pose, exposure and compression make these approximate guides.

| Five-metre shaded view | Previous | Revised | Detailed | Clip samples |
|---|---:|---:|---:|---:|
| Darkest part under the nose relative to tip | 74% | 56% | 51% | 46–55% |
| Lip seam relative to skin and lower lip | 62% | 56% | 52% | 64–70% |
| Lip contrast retained towards corners | 78% | 69% | 49% | 41–70% |

For the nose, take the darkest column mean in a 7 × 2 strip under the tip divided by the mean of the two rows above. For the mouth, compare three pixels on the seam with two rows above and below. For the taper, allow the seam to move one row and divide the average contrast four pixels either side by the centre contrast. Values are medians over the five faces in the shaded game strip. One pixel of misalignment can noticeably change the readings.

![Three trials in morning light, enlarged twice](../screenshots/realism/crowd-relief-trials.png)

From left to right, lowering the whole ring drew a line across the cheeks, lowering just the tip with a softer crease washed out the lips, and keeping a broad tint as the lip turns away recovered more of the profile. An independent review caught both failures. On a two-column profile sample the median brightness drop from the skin above the lips fell from 16.2 to 8.5 and recovered to 14.6 on a 0–255 scale. The detailed model measured 15.9. The profile still loses some red.

![Turning walker, every other frame at 60 Hz](../screenshots/realism/crowd-relief-turn.png)
![Older cast, previous above revised](../screenshots/realism/crowd-relief-silver.png)

The pairs above show previous over revised. The same 13 head angles played back at 60 Hz with no visible separation from the face. The lip is a little heavy in shade, and the nose is still angular. The crowd loses beard coverage, rounds off the chin and shows a straight neckline under an abruptly flared neck. Four of the five sunlit shirts change from skin to fabric on the same row across 19 central columns. This is especially conspicuous on the red hoodie.

[Linux results and checks](../../BENCHMARKS.md#crowd-nose-and-lips--2026-12-28)
