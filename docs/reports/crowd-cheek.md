# Side light on cheeks and eyelids at five metres

Tier 2 Characters stays open. Each pair shows 584bff3 above the revision. All images are crops from 1600×900 game captures with a 42° vertical field of view.

![Laptop in morning sun, five profiles](../screenshots/realism/crowd-cheek-plate.png)

The beard on the blue vest looked stuck to the cheek. In [MOT17-09 at 16.9 and 17.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.9,17.4) the change from beard to cheek takes several pixels as the head turns. The median 20–80% transition widths were 2.76 and 3.67 pixels. The heads are smaller, the light differs and an earphone cord crosses the jaw. [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.2,20.6) shows a darker beard but lacks enough detail to measure its edge.

![Same profiles enlarged five times](../screenshots/realism/crowd-cheek-detail.png)

Widening the density ramp and changing reflection left a sharp line. Even a skin-coloured beard shell caught a stripe of light. Its normals tilted up to 15° away from the cheek. The mesh builder now samples the skin normals at the same height and angle. A separate reviewer preferred retaining 22% of the original slope at the sides. Keeping 45% left a line, and replacing it entirely offered little visible benefit.

On the second profile, x545–554, y451–456, the steepest one-pixel step averaged 15 → 9 luma levels. Mean contrast stayed at 33.3 → 32.3. The median width rose from 1.55 to 3.60 px. For each row start at its minimum and interpolate crossings at 20% and 80% of the rise to the cheek using the running maximum. Moving the patch one pixel in each direction gave ranges of 1.44–1.93 and 2.91–4.38 px.

In [MOT17-02 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.6) and [MOT17-09 at 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) a short shadow marks the outer eye even in soft light. The shader now keeps that shadow on younger faces. On the second and third profiles the 3×2 patches at (562,446) and (816,419) darkened relative to skin four rows lower. Contrast rose from 16% and 12% to 23% and 22%. Both eyes still look faint.

![Laptop suburb 7, front, 43 degrees and profile at 17:15](../screenshots/realism/crowd-cheek-street.png)

We placed the same bearded test subject in a resident slot in a paused native suburb, with one detailed and 19 shared people visible. Each pair swaps the mesh and shader while holding the pose. Each angle settled for 12 draws. The same edge in softer evening light barely changed, 2.98 → 2.95 px measured from x789 back to x780 over y468–473. Exposure shifted by about three levels. The beard still ends in a dark point under the ear. The sharp nape and rigid shoulder caps also stand out. The replay exited successfully with three unclaimed string names.

![Medium shaded walk at frames 0, 24 and 36, enlarged three times](../screenshots/realism/crowd-cheek-motion.png)

Run `people_hair_profile.gd` with `--fixed-fps 60 --disable-render-loop` and an output directory followed by `Laptop`, `Laptop eyes` or `Medium`. The 37-frame shaded walk kept its 1.72-level median temple step. The face remains very dark. `speech_profile_preview.gd` in beard mode found zero exposed moustache pixels through rounding.

## Linux cost

Each batch marks residents by its sequence number and reuses the index of the previous sample. Across 270 batches with repeated timestamps, departures, duplicate IDs and re-entry, 33,858 records agreed. Two headless trials of 270 alternating quartets, eight 128-person batches per block, measured median callback costs of 392 → 340 and 409 → 348 µs. This excludes decoding, rendering and the world. It cannot explain the historical 255.7 ms hitch.

Of 25 mesh comparisons, only the 12 dark full beards changed normals. All other arrays matched, including positions, indices and bone weights.

The one-time normal adjustment measured 130 µs median, 456 µs p95 over 200 calls. It runs when building a detailed mesh.

With five detailed and 123 shared people, Laptop kept 35 draws and 974,985 primitives, Medium 15 and 324,995. This Linux EPYC VM runs Godot 4.5.2 Forward+ on Vulkan llvmpipe with four CPUs of quota. Each timing includes a forced draw and readback. Neither a laptop GPU nor a Mac was available.

| Median ms, ten draws after four settling draws | Base | Revision |
|---|---:|---:|
| Laptop | 1118 | 1535 |
| Medium | 1036 | 1306 |
| Laptop, reverse order | 1281 | 1411 |
| Medium, reverse order | 1213 | 1215 |

One draw in each first revision run took 9.09 and 8.54 s respectively. Neither repeated. To check Laptop, I alternated both versions in one process. After 14 warmup draws per version, I kept the last four of eight draws per block. Median time rose from 1219 to 1298 ms across 16 samples each. The difference between the mean block medians was −44 ms in ABBA and +109 ms in BAAB, where B is the revision. Laptop may be slower. The cause remains open.
