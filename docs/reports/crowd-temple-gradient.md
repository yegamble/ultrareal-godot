# Receding hair and glances at five metres

Tier 2 Characters remains open. Top rows show 8f9a4ad. The Laptop street replay holds one talking pose at five metres in suburb 7, 17:15, 42° vertical field of view, 1600×900. Both captures began with one detailed rig and 19 shared people. Each angle settled for 11 draws before 13 samples. Background doors and temporal reconstruction vary.

![Laptop street at 0°, 43°, 90° and 125°, frame 17](../screenshots/realism/crowd-temple-gradient-profile.png)

## Hair above the ear

In [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28) a receding walker keeps a broad dark side band. Upper and lower patches are 59% and 57% as bright as the temple. The neighbouring bare head measures 96% and 82%. The clipped hair in [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) measures 54% and 50%. These small samples show the difference in coverage under different lighting.

Raising the dense side band from 60% to 68% of head height darkened the upper patch from 94% to 84% of temple brightness. The lower stayed at 74%. These are 5×4 pixel patches at (161,83) and (161,93) relative to (137,82). The crown is intentionally bare.

Independent review caught a seam that grew from 3.0 to 5.6 luma levels. Shading the scalp by tuft coverage reduced it to 0.84. In the 90° crop, columns 154–156 differ from adjacent hair by 1.2% across 13 frames. The leading edge still looks angular and faint at 43°.

![Medium shaded walk at frames 0, 24 and 36](../screenshots/realism/crowd-temple-gradient-walk.png)

The moving Medium temple step eased from 2.28 to 2.07 levels. The standard hair contrast fell from 23.2% to 17.8% as the upper sample now overlaps the hair. Using the exposed crown four pixels higher, the median across these three frames rose from 23.3% to 31.0%.

## Eye to cheek

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) and [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the lower lid generally brightens into the cheek. A replay with the previous shader showed a 6.6% median dip at 43°, passing 4 of 13 frames. The angled lid now carries more reflected light over the fold.

![Angled eye at frames 11, 17 and 23 enlarged four times](../screenshots/realism/crowd-temple-gradient-lids.png)

Both front eyes and the angled eye passed 13/13 with zero median dip. Median eye contrast was 49%, 43% and 42%. A broader check compared rows two and three below the darkest lash row in overlapping four-pixel strips at seven horizontal offsets. The lower row darkened in 2/126 reference samples, 12 and 36 of 273 in two baseline captures and 22 of 273 after. The improvement at the centre does not extend consistently across the lid.

![Laptop and Medium blinks at frames 10, 14, 16, 20 and 29. Each pair shows before then after](../screenshots/realism/crowd-temple-gradient-blinks.png)

Returning light to the darkest pupil samples reduced the worst isolated dark pixel from 33.3 to 7.5 levels in Laptop shade. Medium sun rose from 21.7 to 22.4. The check uses four direct neighbours in six eye patches at frames 14–16, 18 and 20 of `blink-pulse`. The videos show ordinary glances, so they cannot establish a blink threshold.

A connected patch still reads as a squint. At full closure the darkest 2×2 spot against both flanks rose from 29.4% to 31.8% of cheek brightness on Laptop. We rejected faster closure because it produced a 56.6-level speck on Medium. The repeated tense brow is also visible when paused.

## Linux cost

![Five residents in morning sun](../screenshots/realism/crowd-temple-gradient-sun.png)

The 80 shared hair meshes matched across two ages, eight colours and five seeds. Detailed meshes retained their indices, joints and weights. No density or quality settings changed.

With five detailed and 123 shared people, 16 warmed draws per build including readback on Linux Vulkan llvmpipe gave Laptop medians of 1,122 and 1,139 ms and Medium medians of 1,157 and 1,170 ms. Both differences reversed with test order. Draw calls and primitive counts held at 35 and 974,985 on Laptop, 15 and 324,995 on Medium. This four-CPU VM uses software rendering. M2-class graphics and real Macs remain untested.

The optional crowd trace now splits both peak frames into processing, physics callbacks and gaps. With all 128 residents submitted, frame 294 took 243.90 ms. Processing took 108.78 ms, the gap before physics 21.93 ms and eight ticks including gaps 112.80 ms. Without the external sampler, visibility took 157.54 ms of a 271.98 ms frame.

The separate Laptop walk reached 17.07 ms p99 over 8,458 frames but peaked at 195.00 ms. The Linux sampler recorded 120 ms of vCPU steal in the wider window. Both supplemental traces failed the 100 ms goal. They ran before the last vertex shader change, which does not execute headless. The historical 255.7 ms hitch remains unexplained.
