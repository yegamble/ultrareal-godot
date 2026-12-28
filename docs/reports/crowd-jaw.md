# Separating the jaw from the neck at five metres

![Front, three-quarter and profile on the street](../screenshots/realism/crowd-jaw-street.png)

The rows show **detailed, previous crowd, first soft shadow, final crowd**. On the second row the chin and throat merge into one bright surface. The street replay follows the [previous comparison](crowd-head.md) with the same resident, sun and pose at 17:15. Each hold has 20 people in view. The switch is forced at five metres. Loading changes some background details.

In [MOT17-02 at 13.0 and 13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) the underside of a shaded chin is about 40–42% darker than the front. In [MOT17-09 at 14.9 and 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15) it is about 45–46% darker, then the neck catches light again. These are adjacent moments with different exposures, lighting and head angles from the simulation. The useful cue is the direction and position of the change.

| Luma drop under the chin | Detailed | Previous crowd | First soft shadow | Final crowd |
|---|---:|---:|---:|---:|
| Front | 17.7% | −7.7% | 4.9% | 10.5% |
| Three-quarter | 14.0% | −5.4% | 7.3% | 12.6% |

Compare mean luma in 5 × 3 patches on the front and underside of the chin. The game patch centres in 1600 × 900 are at y 494 and 500, x 797 front and 803 oblique. A negative value means the throat was brighter. Moving the samples one pixel gives a final range of 8–12% front and 9–14% oblique. The revised shadow minimum lines up with the detailed model. It is still shallower.

## Feedback and checks

![Diffuse inspection from left to right, previous, rejected hard edge, first soft shadow and final](../screenshots/realism/crowd-jaw-detail.png)

In diffuse light the first attempt left two dark triangles under the jaw. The next version spread the shadow over two existing rings but sat too low in the street replay. Raising just the bottom ring by 3.5% of head height brought the shadow up and left room for the neck to brighten below. The side fade keeps it off the back of the neck.

Run `devtools/crowd_face_preview.gd` with the output directory and `chin` at 800 × 450. This uses a narrow inspection lens at five metres. Cheek luma stayed at 53.8 out of 255. Under the chin it fell from 52.7 to 35.7. The largest step between adjacent rows across three 14-pixel strips was 2.1 in the final render. Both the new mesh test and the image check fail on ae120ae and pass here.

![Five walkers in front light and side light](../screenshots/realism/crowd-jaw-front.png)
![Three-quarter views in skylight](../screenshots/realism/crowd-jaw-shade.png)
![Profiles in sun](../screenshots/realism/crowd-jaw-profile.png)

In each cast compare the detailed model, previous crowd and final crowd from top to bottom. The [same five walkers](crowd-head.md) use Medium for the front and Laptop for the other two angles. The second and third profiles have a narrow dark edge in sun when enlarged.

![Third walker in motion, previous crowd above revised](../screenshots/realism/crowd-jaw-turn.png)

Every other frame of 13 at 60 Hz. The shadow follows the chin. A separate 25-frame camera sweep in shade showed no new diagonal seam. Speckles still trail some edges. The profile moves by up to about three pixels between the last two trials. The flat collar, lost glasses and low detail around the eyes remain obvious. [Linux measurements](../../BENCHMARKS.md#crowd-chin--2026-12-28).
