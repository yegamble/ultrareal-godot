# Where the jaw meets the neck

![Same walker at five metres in the suburb, original on left](../screenshots/realism/jaw-shadow-street-zoom.png)

[Native street crops](../screenshots/realism/jaw-shadow-street.png) · [Street context](../screenshots/realism/jaw-shadow-wide.png) · [Five residents under four lighting and preset combinations](../screenshots/realism/jaw-shadow-cast.png)

An independent comparison found that a smooth cheek can look quite natural. The red-haired walker looks artificial because the cheek continues into the neck almost without a change in light. Other residents already have pronounced shadows underneath the chin.

## Street observations

For each face, take three 3×3 means in display luma along a diagonal across cheek, jaw and neck. The dip is one minus the jaw mean divided by the average of the two ends. A linear gradient gives zero. Measurements move with a single pixel of registration, lighting, hair, clothing and pose. These are examples, not targets for every face.

- [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,8.1). In profile at 6.5 and 8.1 s the dip was 13.2% and 20.0% at (174,152) and (539,176), with offsets (−5,2) and (−4,1) toward the neck. On another person turning at 14.4 and 14.9 s it was 26.5% and 34.1% at (343,169) and (234,156) with offsets (3,5) and (3,6).
- [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) at 12.9 s. Even in shade the brightness at x 521 falls from 52.8 at y 237 to 39.8 at y 245. A blue collar hides the neck, so this is a cheek-to-jaw observation only.

## Rejected alternatives

![Original, geometry only, ambient and transmission, combined, wider shading](../screenshots/realism/jaw-shadow-trials.png)

In the top profile, rounding the jaw by up to 3.2 mm changed the dip from 5.0 to 4.1%. Ambient and transmission changes alone reached 6.3%. Together they reached 5.4% while darkening another resident's jaw from 26 to 38%. A broader shadow reached 10.9%, but pushed the tied resident's central dip from 45 to 50.5% in Laptop sun. The selected version fades before the chin. It uses the rest coordinates of the outer jaw, attenuating both reflected colour and ambient light. No added geometry or texture samples.

![Original on left, selected on right](../screenshots/realism/jaw-shadow-zoom.png)

[Native pairs](../screenshots/realism/jaw-shadow-jaw.png) · [Walking turn at ticks 0, 6, 12, 18 and 24, original above](../screenshots/realism/jaw-shadow-turn.png)

| View and position | Dip before | Dip after |
| --- | ---: | ---: |
| Medium side, red hair (349,348), (5,5) | 5.0% | 10.7% |
| Medium side, tied hair (575,354), (−4,5) | 26.0% | 30.1% |
| Medium side, bald (1247,329), (−4,6) | 9.5% | 13.8% |
| Laptop sun, tied hair (574,355), (1,5) | 45.0% | 46.0% |
| Laptop sun, bald (1241,330), (4,6) | 31.7% | 32.3% |
| Laptop shade, red hair (353,350), (−3,5) | 8.5% | 9.4% |

Run the 1600×900 fixture with `--fixed-fps 60 --disable-render-loop -s res://devtools/people_five_metres.gd -- <scratch-directory> residents Medium side check-temple check-jaw`. The jaw check failed on the original shader and passed on the revision. It uses unrounded RGB means, giving 5.2% for the first original sample. Across ±1 pixel offsets that sample ranged from 1.7 to 8.6% before and 8.2 to 12.2% after.

## Paused street check

The suburb scene used seed 7, Laptop at 08:15 and a 42° vertical field at five metres. Pause a walking resident, keep the rig and all 21 visible crowd walkers in place, then switch between the prior and final materials for 16 draws each. Using the eye patch to register the pose to the earlier walk moved the jaw sample one pixel right and five up. The profile dip at (796,473), offset (4,5), rose from 4.0 to 9.7%. Moving all patches by ±1 pixel gave 3.7–5.0% before and 7.4–12.0% after. Farther back at (799,470), offset (5,5), it rose from 4.0 to 12.3%.

Frontal (810,474) changed from 3.3 to 4.4% and three-quarter (800,474) from 7.8 to 8.2%. Auto-exposure moved the end patches by several levels even in paired draws. The effect is clearest in profile. The cast sheet is ordered by pairs in Laptop sun, Medium sun, Laptop shade and Medium side light. The turn is a separate, moving Medium fixture.

An independent review saw a clearer change farther back on the three-quarter jaw. At (807,471), offset (4,5), the dip rose from 3.1 to 9.8%. The pale ear and sharply triangular sideburn in front of it now stand out most. The curls and nape still read as one surface. Check the temple and nape against footage next. Very bright light from below may reveal the fixed component of the shadow.
