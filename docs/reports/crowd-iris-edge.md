# Sideways glances and clipped hair at five metres

Tier 2 Characters remains open. The top rows show 76fb350 and the bottom rows show this revision. The Laptop street replay holds one speaking pose at 1600×900, 42° vertical FOV. Run `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and `<directory> suburb:7 Laptop hold-lid`. The cameras and subject match. Activity and exposure history vary. Both runs showed one detailed and 19 shared residents.

![Front, three-quarter, profile and rear quarter at draw 17](../screenshots/realism/crowd-iris-edge.png)

## Eye shape

At street scale, the lash blends into the socket in [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73). The eye narrows into the corners in brighter [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10). Across a seven-column strip, take the largest jump between neighbouring three-pixel column means, divided by mean light on the cheek four and five rows down. Medians were 15.8% and 16.7% across three and six eye patches. Blur, light and head size differ. The 25% replay limit catches a square iris in this shot.

| Median over 13 draws | Front left | Front right | 43° first | 43° second | 43° third |
| --- | --- | --- | --- | --- | --- |
| Main | 20.9% | 27.1% | 22.3% | 24.7% | 28.6% |
| Revised | 18.0% | 18.6% | 23.5% | 23.5% | 23.4% |

The iris edge now spreads into the narrow white crescent during lateral glances. A wider filter left a dark dot during blinks. Tapering the reflection and softening the closed lash brought the worst Medium fleck over frames 14–20 back to 23.0 levels against 25 allowed (20.3 on main). Early closure at frame 12 still worsened from 23.0 to 29.7 outside that check. Advancing closure further made the later fleck worse, so the original timing stays. All 65 lid, colour and contrast samples passed at the original location and one row higher. Two rows higher the first 43° hold failed 13/13 as the dark eye shifted down one pixel. The first hold also looked nearly closed in review. Another replay passed in all three positions. The moving Medium turn retained 12.8% minimum iris contrast.

![Medium blink from left to right at frames 10, 12, 14, 16, 18, 20 and 29](../screenshots/realism/crowd-iris-edge-blink.png)

In a blind comparison of the repeat, the reviewer preferred the softer three-quarter view. A five-person test held heads still and moved the eyes ±18°. In all ten frontal eye patches the darker pixels shifted in the intended direction on draws 11, 13 and 15, but the reviewer could not reliably tell left from right. The dark bars still merge at this scale.

![Five walkers in Laptop shade](../screenshots/realism/crowd-iris-edge-cast.png)

## Side hair

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) and [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28), clipped hair fades into scalp [over several rows](crowd-stubble-rise.md). Retaining sparse roots behind the ear reduced the median peak step in hair contrast relative to the temple over rows 78–85 from 9.4 to 5.4 percentage points in profile. Extending the strip up to row 73 gave 9.4 → 5.7 pp. The seam above the ear fell from 3.51% to 3.16%. Both heights retained hair in 13/13 profiles. Backlit Medium walking contrast was 19.55%. The high forehead still reads bald from the front quarter. Check the wedge at the nape through a moving turn next.

![Backlit Medium walk at frames 0, 24 and 36](../screenshots/realism/crowd-iris-edge-walk.png)

## Linux cost

The beard builder reuses head weights above the jaw and skips coverage calculations outside the beard. All 216 beard samples and 72 whole meshes matched byte for byte. Median thread CPU across eight alternating batches per revision fell from 9.15 to 7.70 ms for the beard alone (38 builds per batch, six faster pairs). Whole bearded builds went from 41.31 to 41.71 ms (eight per batch, four faster pairs). Whole-build gains are inconclusive.

| Five detailed plus 123 shared | Wall ms | Process CPU ms | Draws | Primitives |
| --- | --- | --- | --- | --- |
| Laptop sun, 0.75 | 1,058 → 1,091 | 2,085 → 2,110 | 35 | 974,985 |
| Medium shade, 0.80 | 1,105 → 1,021 | 2,210 → 2,045 | 15 | 324,995 |

Godot 4.5.2, Vulkan llvmpipe, four-CPU Linux quota. [Same alternating draw protocol](crowd-stubble-rise.md#linux-cost), 24 samples per version including readback. Paired wall differences ranged from −74 to +128 ms on Laptop and −120 to −54 ms on Medium. This software renderer cannot establish M2 or MacBook Neo performance. The [255.7 ms hitch](crowd-temple-gradient.md) remains open.
