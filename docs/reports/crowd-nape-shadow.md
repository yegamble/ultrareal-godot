# Cropped hair behind the ear

At five metres a blue-shirted speaker had a nearly black triangle from his ear to the back of his head. In [MOT17-09, 16.67–17.33 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.67,17.33), the cropped hair darkens gradually toward the nape as the walker turns. The earbud cable obscures part of the jaw. In [MOT17-02, 13.0–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2), even in shade the walker in red on the left has a lighter crown and a distinct temple. Neither clip matches the game lighting or hair colour. We used them to judge shape and contrast. The numbers below compare game renders.

![Front, oblique, profile and shaded oblique](../screenshots/realism/crowd-nape-views.png)

Each pair shows db5b067 above 20d2344. These are native crops from a controlled 1600 × 900 setup with game daylight, ground and automatic exposure. Each eye-height anchor is five metres from the camera, vertical field of view 42°. Medium front, Laptop oblique, Laptop profile and Laptop oblique in shade. The second and fourth residents have the affected hair. This cast overrepresents receding cuts to expose the problem.

## Identify the surface

In the first sunlit profile the hair mesh owned all 90 pixels of a 9 × 10 patch behind the ear. Removing that layer raised median display luma from 4.57 to 21.79. Transmitted light alone left 78 of 90 pixels below 8. Adding screen-space diffusion made a bright standing line during a walk, with a peak of 4.77 in the Medium check.

For the three darkest receding shades, the detailed shader now mixes exposed scalp and transmitted skin light into the existing fibres. A first version thinned the hair too much around the ear. The final mix decreases where the painted skin fraction is already high. It keeps the edge of the ear distinct on the lighter profile without adding transparent geometry.

![Two more complexions including an older walker, in sun, shade and oblique sun](../screenshots/realism/crowd-nape-cast.png)

## Check the turn

![Speech and walk in motion](../screenshots/realism/crowd-nape-motion.png)

The first two pairs show the speaker turning, frames 30 and 36. The last two show frames 0 and 36 of a 1.28 m/s walk in shade. We sampled the second profile at x 261–269, y 44–53 of the 880 × 158 strip, with eyes anchored at (264,42). Rec.709 luma on 8-bit output rose from 4.89 to 8.88 at frame 24. Pixels below 8 fell from 81 to 1. In the fixed edge region (x 257–274, y 40–54), even a held pose shows some shimmer. Its 99th percentile absolute frame delta during the hold went from 1.72 to 1.23 and its maximum rose from 4.07 to 4.78.

The following check uses the preview rigs and a separate draw history. Run each with an isolated save directory and a drawable Vulkan display.

```sh
"$GODOT" --path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_hair_profile.gd -- /tmp/nape-sun Laptop
"$GODOT" --path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_hair_profile.gd -- /tmp/nape-shade Medium
```

The sun check measured 81 → 1 near-black pixels, median 4.96 → 8.52 and ear separation 28.60 → 25.68. The shade check follows the hair edge through 37 frames. The largest median rise above horizontal neighbours peaked at 1.61 and 2.25 for the two walkers. The medians over time were 1.00 and 0.89. The old shader failed in sun and the discarded diffusion trial failed in shade.

## Cost and limits

The pelvis now reuses each planted hip offset when computing heel lift and reach. Once the seat bears half the load, the solver skips reach and continues smoothing the pelvis. Replaying 14,400 paired updates through 80 support transitions matched all 110 tracked pose fields and 28 per foot exactly. The 37 sunlit speaking strips also matched byte for byte across the solver change.

Headless Godot 4.5.2 on one Linux CPU, no other Godot runs. Each condition used 420 alternating pairs of six updates for ten actors across five builds. Median µs per actor update follows.

| Activity | db5b067 | 20d2344 |
|---|---:|---:|
| Seated | 43.50 | 40.93 |
| Half seated, half walking | 59.20 | 57.48 |
| Walking | 63.96 | 64.82 |
| Changing support | 61.30 | 59.35 |

Order affected the results. Median paired savings were 4.6% seated and 3.3% mixed. Resampling whole 30-pair cycles gave 95% intervals of 1.6–7.7% and 0.9–4.9%. Intervals crossed zero for walking and changing support. This does not explain the historical 255.7 ms hitch.

The draw comparison used a shared x86-64 EPYC Linux VM with four CPUs of quota and Vulkan llvmpipe. Five detailed and 123 shared people stayed in the pan at 1600 × 900. Each run measured forced draw plus readback for the last ten of 14 frames. We reversed the run order and pooled 20 observations per build and preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,188.1 (1,014–1,977) | 1,039.0 (927–1,593) | 35 | 974,985 |
| Medium, 0.80 FSR2 | 1,510.4 (1,303–1,913) | 1,559.4 (1,351–2,399) | 45 | 1,479,781 |

Laptop was 12.6% faster here and Medium was 3.2% slower. Both Medium pairs ran slower, so keep watching that preset. In 30 timed five-body builds per version, the median per person was 40.88 → 43.45 ms with unchanged mesh generation, 37,066 vertices and 217,791 indices per group. These noisy software timings cannot predict M2, Neo or hardware GPU speed.

Tier 2 Characters remains open. The cut still forms a hard V on the lighter profile, and eyes become dark dots in the front and oblique shots. Review those eyes against the visible cheek through an actual glance before changing the whole face.
