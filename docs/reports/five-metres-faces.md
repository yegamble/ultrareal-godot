# Hair and eyelids at five metres

This pass covers the procedural models in the Tier 2 Characters task. The existing Five-metre variation check covers the change. The wider asset pipeline and photorealism remain open. The three-hour budget prioritizes matched paused shots and preserving every crowd slot over additional hairstyles.

## Street observations

- In [MOT17-09 around 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) a narrow light patch separates the lash and brow as a walker approaches under the awning. At 4.8 and 5.95 s, the grey fringe of the walker with glasses fans away from a part and breaks up over the temples.
- In [MOT17-02 at 7.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7.2) and at 12.9 s, the grey crown catches light and darkens toward the neck. A darker cut nearly disappears into shade. The second clip is too dark for a reliable lid measurement. Camera distances and exposure are unknown in both clips.

## Paused frames

Rows one and two show the Laptop residents before and after. Rows three and four repeat the comparison for the Medium walkers. The earlier revision is dbe096f. Each pair holds the cast, stride, camera and daylight fixed. At 42° vertical field of view the camera is 1.55 m high and 5 m horizontally from the centre walker. Others share the depth plane. These 1110×185 crops start at (242, 225) in the 1600×900 output.

![Paused head and shoulder comparisons at original resolution](../screenshots/realism/five-metres-daylight.png)

The same heads enlarged three times with nearest-neighbour sampling show where the eyes still read as flat and the short blond cut has a strong diagonal ridge.

![Matched head crops enlarged for inspection](../screenshots/realism/five-metres-faces.png)

## Evidence

The baseline merged brow and lash into one dark band. Measure the brightest intervening ridge over the darker rows on either side. Average three adjacent columns per row in 8-bit display luma, over ten rows from y−8 to y+1. For every internal row subtract the larger of the minima above and below, then take the largest positive result or zero. A uniform shadow scores zero. High values can also mean excess contrast. This checks only whether the two shadows merge.

| Sample | Before | First adjustment | Final |
| --- | ---: | ---: | ---: |
| Laptop at (792,298) and (807,298) | 0 / 0 | 14.3 / 39.3 | 14.7 / 28.0 |
| Medium at (793,300) and (807,300) | 0 / 7.3 | 6.3 / 15.7 | 10.0 / 17.0 |

For context, the visible eye in the 960×540 MOT17-09 frames at 14.4, 14.9 and 15.2 seconds gave 9.7, 17.3 and 17.3 levels at (343,145), (232,127) and (136,111). These three samples from one person cannot define a target for every face. The second Laptop eye still exceeds this range.

Both lid edges are filtered separately so the opening closes fully during a blink. A thinner brow leaves more visible skin. The first adjustment made some eyes look startled. The final version reduces upper-lid brightness. Across 16 seeds on the same 230 mm skull the nose tip now sits 29.45–35.97 mm below the eyes, previously 31.51 mm throughout. The short cuts now have broader, tapered roots with a narrow part. Nine to eleven of the fifteen locks per head span more than 8.6 mm at the root for seeds 51, 52, 442 and 445. The earlier median was zero. The vertex and primitive budgets are unchanged.

## Second pass

The first pass still had a straight shadow under the nose. In the [oblique street view at 4.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.8) the shadow is local to the nostrils. Recessing the nasal wings and separating the two shaded areas shortened the band. Along y=310 on the centre Medium face, 10 pixels were at least half as dark as the peak shadow. The first pass gave 9, the final pass 5. This uses x=791 through 809 and subtracts luma from a straight line between the means of the outer three pixels on each side. Upper lip roll now varies by seed, with the centre 0.26–0.71 mm forward of adjacent samples on the fixed skull.

The light cuts looked combed into vertical channels. Seven overlapping locks now curve out from the part toward the temples. At (792,272) and (1020,315) on Laptop, the ratio of mean absolute horizontal to vertical luma differences in 19×7 patches fell from 3.45 and 2.61 to 1.17 and 1.03. The ratio detects vertical striping but cannot distinguish good hair from noise.

To check shimmer, pan eight steps of one output pixel each with the people frozen. Compare 748 hair pixels per step after compensating for that shift. RMS luma change fell from 1.892 to 1.680 levels (11%). The first filter over-smoothed the brown fringe. Restoring the lock scale retained contrast. The intermediate geometry alone measured 1.805, then 1.528 with the chosen filter, before the new sweep. The actual combined result includes geometry, parallax and temporal reconstruction. Individual patches can regress, particularly red curls.

## Reproduction

Use Godot 4.5.2 with a scratch home, save root and log. Run the capture again with a different output directory and `walk Medium`. The script prints lid contrast for the centre walker. Append `pan` after `residents Laptop` for the nine-frame check. Use the same capture script on the baseline models. The headless profile alternates the old and new distance sorts on identical inputs and checks every resulting order. See [Linux costs](../../BENCHMARKS.md#five-metre-variation--2026-12-26).

```sh
export HOME="$(mktemp -d)"
export ULTRAREAL_SAVE_ROOT="$HOME/saves" ULTRAREAL_UNATTENDED=1
godot --fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 \
  --log-file "$HOME/laptop.log" --path game -s res://devtools/people_five_metres.gd \
  -- "$HOME/laptop" residents Laptop
godot --headless --log-file "$HOME/profile.log" --path game -s res://devtools/people_profile.gd
```

Next check the bright eye and soft lips in oblique light. The short blond cut still has a high diagonal ridge and the tied cut has a hard outer edge. Check the curls against a moving street background.
