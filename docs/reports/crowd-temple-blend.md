# Scalp reflections and ear shape at five metres

Tier 2 Characters stays open. Compared with 53c6d87.

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.9,17.4) short hair darkens gradually behind the ear during a turn. [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.8,13.8) shows how easily a face loses contrast in shade. In [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.2,20.6) the heads are too small to judge fine detail. Lighting, compression and haircuts differ.

The suburb profile had a continuous arc above the ear. Changing colour alone left an orange line. Giving every tuft the same sheen erased too much hair. A separate review favoured blending the existing fibre roughness and reflection into the skin response by exposed scalp coverage.

![Laptop suburb 7 at 17:15, front, 43° and profile, earlier above revised](../screenshots/realism/crowd-temple-blend-street.png)

At five metres and 42° vertical field of view, we paused one talking pose and alternated old and new mesh and shader in the same world. Each view settled for twelve draws with 20 people visible. In the 1600×900 profile, the median steepest adjacent-row luma change over x793–802 and y439–447 fell from 6.5 to 2 levels. The nape stayed 16 levels darker than the band above it. Automatic exposure shifted by about three levels, so these are local contrasts.

After matching the face direction and averaging hand-cropped heads to 35×36 pixels, the strongest step accounted for 43% then 34% of vertical RGB change over the upper arc. This uses the median of seven column ratios at x7–13, y6–12. The three MOT17-09 frames measured 31–40%. A similar ratio alone cannot establish a realistic haircut. A sharp lower border, the triangular dark area in sun and the diagonal beard line remain visible.

![Same renders cropped and enlarged four times](../screenshots/realism/crowd-temple-blend-detail.png)

## Other residents and motion

The upper ear turns inward. Neutral hm08 sections at 47% and 51% of head height narrow by 5.5 mm per side. This guided the shape, as the procedural landmarks are at different heights. Four canonical heads previously narrowed by 1.95–3.22 mm at 230 mm head scale. Both ears on all four now pass the 5.5 ± 2 mm check.

![Laptop sun and oblique light, then Medium shade. Earlier above revised for each pair](../screenshots/realism/crowd-temple-blend-light.png)

Run `people_hair_profile.gd` with `--fixed-fps 60 --disable-render-loop` and pass the output directory and `Medium`, `Laptop` or `Laptop eyes`. Over 37 shaded walking frames the second resident’s median one-row drop went from 3.79 to 1.72 and the net drop from 4.51 to 1.72. The new check rejects a drop over 2.7 in one row or under 1 overall. This measures visibility and can still pass a faint sharp line. Nape ridge medians went from 1.38/1.04 to 1.43/0.73, maxima from 2.46/2.43 to 2.91/2.84, within 1.5 and 4. The Laptop ear median narrowly passed at 61.98 against a ceiling of 62. Driver variation remains untested.

![Five more residents under Medium lighting, earlier above revised for each pair](../screenshots/realism/crowd-temple-blend-cast.png)

## Linux cost

The mesh builder reuses the cubic coefficients for each of six skull intervals. This takes 96 doubles per active builder. With the ear correction on both sides of the comparison, all 304 arrays from 42 meshes matched byte for byte in both build orders. Across 288 alternating quartets covering 12 residents, median cropped hair construction in an existing builder went from 3.22 to 2.84 ms. New builders including joints and the entire mesh measured 66.15 and 66.51 ms across 48 quartets. The revision won 24, so there is no demonstrated whole-build speedup.

The first street replay saved all six images and logged simulation shutdown, then hung on exit for two minutes and was terminated. Its profile step went from 7 to 2. The illustrated repeat logged finalization and exited zero with one unclaimed audio name. The exit stall remains unexplained.

Linux EPYC VM, four-CPU quota, Vulkan llvmpipe. Both versions rendered 5 near and 123 shared residents. Ten forced draws including image readback after four settling draws gave these medians. These are software rendering costs. The host has no Apple or equivalent laptop GPU.

| Preset | Calls | Primitives | First run, old → new (ms) | Reverse order, old → new (ms) |
| --- | ---: | ---: | ---: | ---: |
| Laptop sun | 35 | 974,985 | 1260 → 1274 | 1183 → 1355 |
| Medium shade | 15 | 324,995 | 1280 → 1451 | 1153 → 1065 |

Alternating both versions in one Laptop process reversed the slowdown. After warming each, we sampled four draws after four settling draws in each of eight blocks, old/new/new/old then new/old/old/new. The medians were 1200 → 1061 ms over 16 samples per version. The specialization counter stayed at 18. With results changing direction, no frame rate gain is established.

### Timing investigation

The local suite on 2df5787 failed the 60 ms people limit despite green CI. Laptop frame 436 took 124.74 ms, including 77.85 ms in people, 13.45 ms in batch setup and 15.13 ms in detailed poses. There were no pending mesh jobs. The aggregate did not identify one cause.

The trace now pairs the longest setup with its own start using existing clock reads. A separate 60 s walk captured a 189.48 ms frame. People took 0.34 ms and the statistics check took 183.25 ms. The heartbeat was 167.92 ms late. A 177.78 ms gap in the external samples and 250 ms of virtual CPU steal over a wider bracket suggest host interference. They cannot identify the cost of the request itself. The sampler now brackets the statistics check separately. No test limits changed. Neither this trace nor the earlier 87.20 ms maximum proves the historical 255.7 ms stall fixed.

The instrumented 60 s Laptop run exposed 14 setup windows and two statistics windows. Frame 4038 took 104.93 ms, with 14.14 ms in people, zero in the statistics check and a 73.84 ms gap in sampling. Both this run and the 189.48 ms run failed the extra 100 ms wall-time diagnostic despite passing the underlying Godot test.
