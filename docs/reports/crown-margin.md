# Silver hair and open eyes at five metres

**Tier 2 Characters remains open.** The crown had dark loops as prominent as the lower locks. The eyes blended into deep, evenly shaped sockets in shade. Both improved. The band above the ear and the cool eye centres still give away the render.

## Crown

In four MOT17-09 views of a grey cut around 7–9 s, coarse texture varied by 9.69–9.91% of mean luma. The previous street replay gave 12.93%. Average 2×2 groups in a patch inside the hair, remove a fitted plane to allow for light direction, divide the residual standard deviation by the original mean and take the median across nine shifts of up to one pixel. The references have much stronger light gradients. The thinning cuts in MOT17-13 around 19.5 s also show how much a turn can change the visible scalp. These observations guide the comparison across different optics, lighting and compression.

The near short cut now stores an upper rear weight opposite the existing neckline weight. It reduces the broad component of pale locks while leaving fine strands and coverage intact. Brightness sets its strength. Blond and white cuts share the effect. Lighter brown and red cuts receive a partial blend. From left to right, baseline, light reduction, stronger reduction and final. The strong trial left a flat patch. The final trial starts blending lower down with a smaller maximum reduction. Laptop is above Medium.

![Crown trials](../screenshots/realism/crown-margin-crown-zoom.png)

For the repeatable check, hold a walking pose after 122 ticks and rotate the camera −2.27 radians from the look direction. After ten draws, pan eight times by one pixel. Measure the standard deviation of overlapping 2×2 luma averages relative to their mean in a tracked 24×16 patch starting at (788,447). Use rounded luma without detrending. The peak is the largest aligned pixel change on a 0–255 scale. The new check rejects a blank patch, excessive contrast or a jump during the pan.

| Preset | Original median | Final median | Peak before and after |
| --- | ---: | ---: | ---: |
| Laptop | 13.0% | 10.43% | 9 |
| Medium | 14.3% | 11.45% | 6 |

![Original above revised on Laptop then Medium](../screenshots/realism/crown-margin-pan-zoom.png)

The independent review still found an abrupt change above the ear. Detrended texture contrast there relative to the upper crown was about 1.7× in both final pans, compared with 0.90–1.24× in the sampled grey cuts in MOT17-09. Target that band next and keep the grain at the top.

## Eyes

In MOT17-02 frames 390 and 396 and MOT17-09 at 14.7–15.2 s, about 34% and 36% respectively of the eye shadow remained two rows below its darkest point. Average across seven columns, search five rows for the darkest, then use the mean five and six rows below that as cheek level. Repeat at nine offsets as above. These are repeated observations of two faces.

The rounded lid margin now picks up light as the eye opens. The effect weakens with age and follows the moving lower lid. Each group below shows the original, increased sky exposure alone, a small lift to the margin and the final lift. The six-eye median went from 59.5 through 57.4 and 55.5 to 52.1% on Laptop in shade and from 52.7 through 51.7 and 50.4 to 47.8% on Medium in sun.

![Lid trials in shade and sun](../screenshots/realism/crown-margin-lids-zoom.png)

The fixed game check samples two rows below a known centre. Its worst eye went from 65.4 to 56.5% in shade. The mean went from 45.7 to 41.3% and the weakest contrast against the cheek went from 67.6 to 66.4%. On Medium the largest lower-lid step fell from 29.9 to 28.4% with eye width still six pixels. The independent review saw no bright outline. In the separate gaze check the dark centres still travel two and three pixels between extremes. The centre pose shifts the second minimum by a pixel. The closed eye patches match between gaze directions.

One limitation shows up in a 7×3 patch centred on the darkest row. The median number of pixels under 40% of cheek brightness is still 11.5 of 21 in game shade, compared with 4 in each street clip. The sunlit game median is only 1. A uniform lift could wash out direct light.

![Left, centre, right, closed left and closed right](../screenshots/realism/crown-margin-gaze-zoom.png)
![Five residents in sun, shade and side light](../screenshots/realism/crown-margin-controls-zoom.png)
![Six ticks between samples of a walking turn](../screenshots/realism/crown-margin-turn-zoom.png)

## Street replay

In suburb 7 at 17:15 on Laptop, replay a 61-year-old walker at 1.49 m/s with the short silver cut for inspection. Hold the same step, position and light. Set the camera five metres from the eye pivot, yaw 0, −0.7, −1.5 and −2.27 radians. Allow 16 draws per mesh and material. The frontal shadow two rows below the eye went from 48.3 and 53.3% to 43.8 and 48.7%. The rear patch changed from 11.3 to 10.3% after detrending. Mean luma also drifted from 111 to 105 during warmup. Use the controlled pans above to isolate the material change. The walking turn still loses definition between steps.

![Front to rear, baseline above revised](../screenshots/realism/crown-margin-native-zoom.png)
![Street crops at output scale, baseline at left](../screenshots/realism/crown-margin-street.png)

Game captures only. The crops above use nearest-neighbour enlargement except for the last sheet. To repeat the controlled checks with a separate directory per run, use Godot 4.5.2 and the following example. Substitute `age Medium crown`, `residents Laptop shade check-socket`, `residents Medium check-lid check-rest`, `residents Medium side check-temple check-jaw`, `residents Medium turn` or `gaze Medium left` after the output path.

```sh
out=$(mktemp -d)
HOME="$out" ULTRAREAL_SAVE_ROOT="$out/saves" ULTRAREAL_UNATTENDED=1 \
  "$GODOT" --fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 \
  --audio-driver Dummy --log-file "$out/log.txt" --path game \
  -s res://devtools/people_five_metres.gd -- "$out" age Laptop crown </dev/null
```

[Run details and limitations](../../BENCHMARKS.md#silver-crown-and-lower-lid-margin--2026-12-27)
