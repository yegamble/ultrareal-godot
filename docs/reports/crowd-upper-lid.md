# Upper lid at five metres

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) the dark upper edge sits in a continuous shadow. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the whole socket darkens in shade. In the game a bright strip between the brow and lash made an already dark iris look detached.

In each pair 9e1ca18 is above the revision. The first pair uses Medium sun and the second uses Laptop shade.

![Five residents at native size](../screenshots/realism/crowd-upper-lid-cast.png)
![Same exposures enlarged four times](../screenshots/realism/crowd-upper-lid-detail.png)

The shadow now follows the underside of the moving brow, easing off where deeper folds already shade the lid. The lower rim stays unchanged. Dimming the whole lid lost the outer glint. A stronger shadow left an isolated dark pixel during blinks and a more reflective iris went blue in shade. Those trials were discarded.

## Checks

Use `people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and an output folder followed by `residents Medium check-lid`, `residents Laptop shade check-socket` or `residents Medium turn`. Both new checks failed on the old shader. The table measures luma two rows above the eye minus the darkest pair of brow rows as a percentage of local forehead luma. Positive means a brighter lid.

| Face | Before | After |
|---|---:|---:|
| Black jacket in sun | 12.5% | 7.9% |
| Black jacket in shade | 13.6% | 7.9% |
| Centre, image right in shade | 12.3% | 4.6% |
| Centre, image left in shade | −10.4% | −15.9% |

The lid that was already dark got darker. In nine tracked MOT17-09 frames the median was about −4%. MOT17-02 is too dark for a stable forehead baseline. Neither is a calibrated target. Independent review found the versions hard to distinguish at native size. The central eyes still read as dark holes. The pointed jaw and straight neck during a turn are more visible.

![Turning at ticks 6, 12, 18 and 24](../screenshots/realism/crowd-upper-lid-turn.png)
![Laptop street replay from the front, 43°, profile and rear quarter](../screenshots/realism/crowd-upper-lid-street.png)

Minimum moving iris contrast was 12.9%. The Medium turn blink peaked at 18.6 levels of dark isolation over eight samples. The [street replay](crowd-nape-corners.md) passed 65 eye samples with one detailed and 19 shared residents. The earlier run had 21 shared and slightly different scenery.

## Performance and rejected work

On Linux Godot 4.5.2 with a four CPU quota and Vulkan llvmpipe, five detailed and 123 shared people stayed present. With 24 warmed draws per version including readback, Laptop median changed from 1204 to 1162 ms and Medium from 1112 to 1158 ms. Paired blocks varied in both directions. Counts held at 35 draws and 974,985 primitives in Laptop sun, 15 and 324,995 in Medium shade. These results cannot predict M2 or Neo frame rates.

Reusing adjacent vertex normals saved about 0.1 ms per 43 head strips. It cost 0.71 ms at the paired median over 400 complete builds with 10 identities and alternating order. Removed that experiment. All 45 controlled render files matched byte for byte after removal. The final shader adds one smoothstep in the near brow region. No mesh, simulation or crowd budget changes.
