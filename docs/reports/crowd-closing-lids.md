# Blinks on a turn at five metres

A fast glance could miss the closed pose entirely. Even with the eyes closed for three consecutive frames, the temporal upscaler retained a dark iris. The pose now reaches closure in the sampled turns. The rendered blink still reads as a squint on several faces.

In [MOT17-09, 3.8–5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.8,5.0), the silver-haired walker's dark eye marks narrow to a sloping crease and widen again. Glasses and the changing head angle complicate that read. In [MOT17-02, 15–15.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15,15.5), a walker in blue has a shaded socket that stays visible around a much narrower mark. Neither clip establishes precise blink times. The images here are game captures only.

## Matched frames

Left is a584ecc and right is cf1e045. Read down each sheet for open eyes, the last fully closed sample, reopening, six frames after reopening and a sustained closure for comparison. Each face is a native 112 × 110 crop from the same frozen walking pose. Subjects face the camera, turn partly away or approach profile. The changes are small at this scale.

![Medium, direct sun](../screenshots/realism/crowd-lids-medium.png)
![Laptop, shade](../screenshots/realism/crowd-lids-laptop.png)

On the centre face an earlier attempt moved the lash down and brightened the entire upper lid. Independent review caught a pale speck dividing the left eye as seen on screen. At x 271–273, y 40 on Medium, the three luma samples were 65, 130, 78 at frame 16. Keeping the lash in place and easing its contrast late in closure gives 79, 78, 98. The earlier version scored higher on the measure below. We rejected it.

## What changed

* The turn pose missed full closure in 11 of 32 cases. It now anticipates a skipped hold at slower rates and avoids closing twice when the next update arrives early. All 32 pass, including four 250 ms gaps that should skip the blink entirely. The test covers four seeds, six fixed intervals and two changes of rate. It checks a zero-time update after every step.
* The detailed rig sends the reopening direction in the sign of the existing turn control. Both turn and spontaneous blinks lead the filtered image when the opening is only a few pixels high. They combine after easing so one can lift while the other closes. The close-up turn retains peak isolated contrast 69.4 against a limit of 75. The normal front, side and shade checks for lids, hair, mouths, jaw and sockets gave matching PNGs across the two builds.
* Use Godot 4.5.2 with `--fixed-fps 60 --disable-render-loop --path game -s res://devtools/people_five_metres.gd -- <output> residents Medium blink-pulse`. Run `blink-open` and `blink-shut` in separate processes and directories, then repeat on Laptop. For main use the same capture script with the older game code. The camera is five metres from the line of walkers at 42° vertical field of view. Only the gaze and blink controls advance, with the same spontaneous clock. The pulse ramps up from frame 10 to 14, holds through 16 and eases back by 23. It isolates rendering from pose sampling.

## Temporal response

Use 9 × 6 patches at x 66, 161, 272, 287, 400 and 500 (four pixels either side), rows 38 through 43. Convert RGB to luma with weights 0.299, 0.587 and 0.114. At each frame set D to the main held-shut patch minus main open. For each pulse patch P compute `dot(P − open, D) / dot(D, D)` and take the median over six eyes. This estimates how far the image moved towards the held reference. It cannot measure the anatomical opening.

| Preset | Frame 16, higher is better | Frame 29, lower is better | Frame 29 RMS error from open, luma levels |
|---|---:|---:|---:|
| Medium, sun | 22.3% → 33.4% | 22.9% → 19.3% | 6.3 → 6.9 |
| Laptop, shade | 28.5% → 31.6% | 25.1% → 24.5% | 3.7 → 3.9 |

The projected change fades sooner, but the remaining absolute error increases slightly. The shaded centre eyes stay especially dark. Check moving heads and other scales before retuning. The current faces still need more individual structure and the hair still forms solid masses.

## Linux cost

Godot 4.5.2, Linux EPYC VM, llvmpipe software Vulkan. Same [1600 × 900 pan](crowd-tail-motion.md#linux-measurements), five detailed figures with a turn blink of 0.74 plus 123 shared figures. Time the last ten of 14 forced draws with readback, repeat in reverse order and pool all 20 samples per build and preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,099.5 (927–1,311) | 1,119.4 (958–14,710) | 35 | 970,857 |
| Medium, 0.80 FSR2 | 1,359.3 (1,192–1,836) | 1,376.2 (1,154–7,363) | 45 | 1,475,653 |

Medians increased 1.8% and 1.2%. Only the first revised runs included multi-second stalls. The revised peaks on the second run were 1,328 ms and 1,632 ms. The probe cannot attribute the delays or connect them to the historical 255.7 ms gameplay hitch. The results do not establish a speedup or predict M2 or MacBook Neo performance.

The five meshes retained 36,422 vertices and 213,663 indices. Median build time per person went from 37.28 to 36.15 ms over 30 samples each. In four paired headless runs of 1,450 ticks, alternating order, the median of the run medians for five poses was 253.5 → 253 µs walking, 256 → 252.5 µs turning and 240 → 236.5 µs with mixed activities.
