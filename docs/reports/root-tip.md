# Short roots and the underside of the nose at five metres

**Tier 2 Characters stays open.** At a glance the necklines had the same hard finish. On older faces two dark points sat on an evenly lit plane. Both cues survived a pause. Eyes still look hollow in shade and the crown can look painted.

## Street comparison

In the cached MOT17-09 sequence around 7–9 s, some short cuts were nearly square. The exposed skin generally came in over a wider band than in the game. In five moving crops of grey hair the median width within each crop was 1.33–2.23 px. Dividing that width by the same head's upper silhouette gave 1.04–1.73. The original centre resident in the held side-light and shade frames gave 0.66 and 1.00 respectively. MOT17-13 also shows substantial changes in the visible edge as the walker turns past the camera. These are repeated views under different optics, motion and compression. The widths guide inspection at this scale.

Under the nose, MOT17-02 frames 390 and 396 in shade showed a connected dark underside. The centre was 50–58% below the tip. In MOT17-09 at 14.9–15 s that difference was 44–47%, falling to about 29% on a different profile at 6.5 s. Compare the direction and location of the light change. Copying those numbers into a diffuse frontal view could close the gap between the nostrils.

## A softer neckline without losing the cut

The neck can hide the lowest two rows of the shell. For tapered short cuts, lift the roots according to the depth hidden inside the neck. Let them follow its surface before turning up the skull. Some residents retain a fresh straight trim. The two lowest rows of darker hair use the existing scalp colour blend. Light hair keeps its shelter.

Below, each row shows original, lifted taper, wider coverage ramp, colour on the first row fading into the second, strong colour on both rows, and the selected blend. The wide ramp lost dense coverage and the strongest blend spread over 2.32 px in shade. Both failed checks. Medium side light is above Laptop shade.

![Trials](../screenshots/realism/root-tip-trials-zoom.png)

For each of 16 columns, estimate the 20–80% rise between the two rows of hair above and two rows of skin below. Reject missing contrast. Track the patch through eight one-pixel camera steps after the held frame. Width is the median across columns and frames. Peak is the largest aligned luma step in the 16×9 patch on an 8-bit scale.

| Preset | Original width | Selected width | Original peak | Selected peak |
| --- | ---: | ---: | ---: | ---: |
| Medium | 0.69 px | 1.25 px | 18 | 6 |
| Laptop | 0.94 px | 1.67 px | 9 | 6 |

Original above selected in each pair. The longest stretch with less than one pixel of height change fell from a median 15 and 16 of 16 columns to 10 on both. Mean step in shade rose slightly from 0.51 to 0.55. The silhouette can still read as one solid mass.

![Pans](../screenshots/realism/root-tip-pan-zoom.png)
![Short cuts on five residents](../screenshots/realism/root-tip-palette-zoom.png)

## Light on the nose

Roll off the highlight as the mature tip turns down. Reduce ambient light there, sparing the already dark wings. Left to right, original, darkened underside, protected wings and final balance. Medium above Laptop. The first attempt also darkened the nostrils. Protecting the wings completely left the Laptop centre only 18.3% below the tip.

![Lighting trials](../screenshots/realism/root-tip-tip-zoom.png)

Two 3×2 samples three rows apart on the central face show the median drop changing from 14.3% to 23.2% on Medium and 13.9% to 21.7% on Laptop. Across nine frames the central ridge still cleared the brighter wing by at least 9% of the reference brightness. A one-pixel shift to the right left as little as 4%. The change is subtle and the separate dots are still visible on some walkers.

![Nose during the pan](../screenshots/realism/root-tip-base-zoom.png)
![Older and younger walkers](../screenshots/realism/root-tip-cast-zoom.png)

## Street replay and controls

For the outdoor pairs, replay 122 steps of the same 61-year-old walker at the recorded speed in suburb 7 at 17:15. Override only the captured haircut to show short silver hair. Place the camera five metres from the eye pivot at relative yaws 0, −0.7, −1.5 and −2.27 radians. Swap the previous and revised mesh and material with 16 draws each. A wall obscured the original rear camera. Replay that pair at the previous capture point about 40 cm along the route. The first reshoot stalled on exit after both images were saved. The repeat with isolated saves and shutdown logging exited cleanly and supplied the rear pair below.

The central shadow deepened from 25.3% to 28.4% frontally and 32.6% to 35.6% obliquely. The independent review still found a brighter divider than in the footage. Silver profile shelter measured 27.5% then 26.9%, rear 42.0% then 43.9%. Lighting varies slightly during draw warmup. The fixed profile pan is a better stability check.

![Outdoor crops, original above revised](../screenshots/realism/root-tip-native-zoom.png)
![Street context, original at left](../screenshots/realism/root-tip-street.png)

Use Godot 4.5.2 with `--fixed-fps 60 --disable-render-loop`, `res://devtools/people_five_metres.gd`, a fresh output directory and each preset. Use `residents Medium trim` and `residents Laptop trim` for the rear pans. The five short cuts in these captures are overrides. Use `age Medium bridge` and `age Laptop bridge` for the diffuse frontal pans. The original mesh failed the trim check on both presets and the original material failed the nose check on both presets. Below, the normal residents under three lighting conditions and a walking glance on Laptop and Medium. The first row in each pair is the baseline. These are crops of 1600×900 game captures, enlarged with nearest-neighbour sampling.

![Cast controls](../screenshots/realism/root-tip-controls-zoom.png)
![Glance](../screenshots/realism/root-tip-look-zoom.png)

[Run details and remaining performance risks](../../BENCHMARKS.md#short-roots-and-nose-shading--2026-12-27)
