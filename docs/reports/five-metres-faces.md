# Hair and eyelids at five metres

This pass covers the procedural models in the Tier 2 Characters task. The existing Five-metre variation check covers the change. The wider asset pipeline and photorealism remain open. The three-hour budget prioritizes matched paused shots and preserving every crowd slot over additional hairstyles.

## Street observations

- In [MOT17-09 around 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) a narrow light patch separates the lash and brow as a walker approaches under the awning. At 4.8 and 5.95 s, the grey fringe of the walker with glasses fans away from a part and breaks up over the temples.
- In [MOT17-02 at 7.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7.2) and at 12.9 s, the grey crown catches light and darkens toward the neck. A darker cut nearly disappears into shade. The second clip is too dark for a reliable lid measurement. Camera distances and exposure are unknown in both clips.

## Paused frames

Rows one and two show the Laptop residents before and after. Rows three and four repeat the comparison for the Medium walkers. The earlier revision is dbe096f. Each pair holds the cast, stride, camera and daylight fixed. At 42° vertical field of view the camera is 1.55 m high and 5 m horizontally from the centre walker. Others share the depth plane. These 1110×185 crops start at (242, 225) in the 1600×900 output.

![Paused head and shoulder comparisons at original resolution](../screenshots/realism/five-metres-daylight.png)

The same heads enlarged three times with nearest-neighbour sampling show where the eyes still read as flat and the blonde fringe develops grooves.

![Matched head crops enlarged for inspection](../screenshots/realism/five-metres-faces.png)

## Evidence

The baseline merged brow and lash into one dark band. Measure the brightest intervening ridge over the darker rows on either side. Average three adjacent columns per row in 8-bit display luma, over ten rows from y−8 to y+1. For every internal row subtract the larger of the minima above and below, then take the largest positive result or zero. A uniform shadow scores zero. High values can also mean excess contrast. This checks only whether the two shadows merge.

| Sample | Before | First adjustment | Final |
| --- | ---: | ---: | ---: |
| Laptop at (792,298) and (807,298) | 0 / 0 | 14.3 / 39.3 | 14.7 / 28.0 |
| Medium at (793,300) and (807,300) | 0 / 7.3 | 6.3 / 15.7 | 10.0 / 17.0 |

For context, the visible eye in the 960×540 MOT17-09 frames at 14.4, 14.9 and 15.2 seconds gave 9.7, 17.3 and 17.3 levels at (343,145), (232,127) and (136,111). These three samples from one person cannot define a target for every face. The second Laptop eye still exceeds this range.

Both lid edges are filtered separately so the opening closes fully during a blink. A thinner brow leaves more visible skin. The first adjustment made some eyes look startled. The final version reduces upper-lid brightness. Across 16 seeds on the same 230 mm skull the nose tip now sits 29.45–35.97 mm below the eyes, previously 31.51 mm throughout. The short cuts now have broader, tapered roots with a narrow part. Across sampled heads the median count of bundles wider than 8.6 mm at the root rose from zero to ten out of fifteen. All changes reuse the existing meshes and draw calls.

## Reproduction

Use Godot 4.5.2 with a scratch home, save root and log. Run the capture again with a different output directory and `walk Medium`. The script prints lid contrast for the centre walker. The headless profile alternates the old and new distance sorts on identical inputs and checks every resulting order. See [Linux costs](../../BENCHMARKS.md#five-metre-variation--2026-12-26).

```sh
export HOME="$(mktemp -d)"
export ULTRAREAL_SAVE_ROOT="$HOME/saves" ULTRAREAL_UNATTENDED=1
godot --fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 \
  --log-file "$HOME/laptop.log" --path game -s res://devtools/people_five_metres.gd \
  -- "$HOME/laptop" residents Laptop
godot --headless --log-file "$HOME/profile.log" --path game -s res://devtools/people_profile.gd
```

Next compare the broad shadow under the nose and repeating crown grooves against oblique, side-lit street views. Try staggered overlapping locks and more localized shading around the nostrils. Check the result in motion for shimmer.
