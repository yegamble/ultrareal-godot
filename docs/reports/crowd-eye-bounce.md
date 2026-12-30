# Looking down at five metres

The blue vest draws attention to a downward gaze. Its dark centres merge with the lashes. In [MOT17-09, 14.6–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.6,15.2) the near eye stays distinct from the upper cheek across a bright shopfront. In [MOT17-02, 13.0–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) the shaded walker in light blue turns toward the camera. The second clip has only about 8–10 pixels between eyes, so eyelid position is uncertain.

![Five controlled faces, previous then revised in each pair](../screenshots/realism/crowd-eye-views.png)

Each pair shows 45bc5e2 above 6f44ff6. Front on Medium, oblique and profile on Laptop, then oblique shade on Laptop. Game daylight, ground and auto exposure at 1600 × 900 with 42° vertical field of view and five metres to each eye-height anchor. These are native crops of a controlled cast. The pose and lighting differ from the videos.

## How much detail survives

Find the darkest 3 × 2 patch within two pixels of each expected pupil and divide its mean Rec.709 display luma by that of the same area four pixels down. The visible eye in four frames of 09 measured 0.33–0.38. Three frames of 02 gave 0.39–0.41, with more uncertainty. Scaling the patch and offset with eye spacing confirmed excessive darkness on the 35-year-old. The older walker's result was sensitive to blur. The video measurements guide inspection and are unsuitable as pass thresholds.

| Laptop oblique, image order | Previous | Revised |
|---|---:|---:|
| Blue vest, left | 0.179 | 0.271 |
| Blue vest, right | 0.124 | 0.190 |
| Older walker, visible eye | 0.254 | 0.254 |

Increasing corneal reflection alone moved the second ratio to just 0.127. Adding lower-lid light across orientations washed out a red-haired walker, dropping centre contrast from 52.8% to 35.7% in the Medium walk. The selected version uses the surface normal relative to world up to estimate shelter below the brow. It reuses the existing masks for an open eye, iris coverage, lid reflection and maturity. The Medium control retained 52.8%. All four other faces in the oblique crop stayed within one code value per channel. Only 19 pixels changed by two or more on the blue vest. The improvement is subtle and the nose, moustache and mouth still run together in shadow.

The repeatable check below uses the preview rig and its own temporal history. It rejected the previous material (0.188, 0.107, 0.220) and passed the revised one (0.296, 0.208, 0.220).

```sh
"$GODOT" --path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_hair_profile.gd -- /tmp/eye-contrast Laptop eyes
```

## Motion

![Two residents with a moving gaze, blink and held closure](../screenshots/realism/crowd-eye-motion.png)

Left, crossing, right, blink peak, reopening and held closure from a 13-sample Laptop diagnostic with the head held still. Compare the left and right three columns of a 7 × 4 patch during the sweep. All seven visible eyes shifted in the intended direction. On the blue vest, the signed change dropped from 5.03 to 4.69 and 11.76 to 10.94 luma levels, retaining 93% of the previous signal. Residuals during held closure shrank from 0.25 to 0.08 and from −2.06 to −1.89. Temporal upscaling still makes the older walker's brief blink hard to see.

## On the street

![Café frontage, before above after](../screenshots/realism/crowd-eye-street.png)

We paused the generated suburb (seed 7, clear 17:15, native transport), fitted the blue vest to one detailed rig and replayed the same speaking pose at a fixed point outside the café. The camera orbited the eye-height anchor at five metres. The test switched that rig's material in place, with twelve draws per capture. One detailed rig and 19 shared residents were visible throughout. This is a staged check in the game world. The separate load test keeps 128 people on screen.

The oblique ratios rose from 0.485 and 0.488 to 0.530 and 0.511. Frontal ratios moved from 0.462 and 0.471 to 0.479 and 0.477. Background exposure and temporal history also changed. In profile we could not distinguish the small difference from drift. The original street run timed out before saving a frame. For the street comparison only, we disabled llvmpipe's LLVM optimisation passes (`GALLIVM_PERF=nopt`). All game settings stayed on Laptop.

The most visible remaining issue in profile is the straight edge of the beard. In front, the moustache and mouth merge during speech. The temple still ends in a sharp change in hair density.

## Linux cost

Godot 4.5.2 Linux Vulkan llvmpipe on a shared x86-64 EPYC VM. We pinned the pan to two CPUs and used normal shader compiler settings. Five detailed rigs and 123 shared residents, 1600 × 900. Forced draw plus readback for the last ten frames of a 14-frame lateral pan. Reversing the order and pooling the two runs gives 20 observations per preset and revision.

The first comparison overlapped street capture on different cores. It had extreme stalls, including 25.57 s on previous Laptop and 10.96 s on revised Medium. The table uses a complete repeat after street capture finished.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,322.9 (1,075–1,805) | 1,301.8 (1,068–2,031) | 35 | 974,985 |
| Medium, 0.80 FSR2 | 1,695.1 (1,440–2,314) | 1,620.8 (1,458–2,384) | 45 | 1,479,781 |

The medians fell 1.6% on Laptop and 4.4% on Medium. The direction reversed between runs on both presets. The draw and geometry counts stayed constant. Headless five-body mesh creation moved from 49.06 to 66.09 ms per body over 30 samples per revision despite identical mesh code and output counts. The second revised batch alone reached a median of 76.10 ms. These timings are noisy. They establish neither a speedup nor performance on a hardware GPU, M2 or Neo. The historical 255.7 ms hitch remains open.

## When a conversation ends

Idle, seated, sleeping and working people keep their last crowd pose when support, position and heading are unchanged and the turn and syllable have finished. The timer, reaction and hair reset still run. A speaker, a walker and anyone releasing a head turn or closing their jaw still get the moving update.

![Five detailed speakers with 123 other people, Laptop in sun above Medium in shade](../screenshots/realism/crowd-eye-release.png)

Five detailed rigs at five metres in front of 123 shared models. The regular rows and repeated outfits deliberately stress the renderer. After a conversation some of the background people remain engaged, others have just looked away and others have settled. The 1600 × 900 captures matched 93b379c byte for byte on each preset. Only one copy of each crop is shown. The close speaker's mouth still merges with the moustache. In the café three-quarter view just four of nine columns across the lip show a gap more than ten luma levels above both adjacent rows. At this scale one pixel of movement changes the result. The jaw is partly hidden by an earbud cable in [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,17.0) and by a collar in [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.12,20.6). Both help judge the outline. Neither supplies a lip brightness target.

On the same Linux VM, paired 128-person runs with variable steps matched 110 pose fields and 28 per foot on all 61,440 updates. Closing jaws, horizontal turns and vertical turns were checked as people settled or switched activities. Two 60 Hz timings alternated four batches per group (ABBA then BAAB, reversing the starting order on the second launch). After 120 warmups, 300 groups per workload per launch gave the following median paired savings per batch.

| All 128 people | First launch, µs | Reverse launch, µs |
|---|---:|---:|
| Idle | 40.75 | 40.50 |
| Working | 43.00 | 42.50 |
| Walking | 8.75 | −21.25 |
| Talking | 20.25 | −16.25 |

Only idle and working improved consistently. A mixed crowd was sensitive to order as well. Normal llvmpipe draw plus readback over ten frames after four warmups took 1,580 → 1,493 ms median on Laptop (35 draws, 974,985 primitives), 1,833 → 1,558 ms on Medium in shade (15 draws, 324,995 primitives). Counts stayed fixed within each pair. The first Laptop baseline and first revised Medium run included 29.08 s and 10.68 s outliers respectively. These timings cannot establish a graphics speedup.

## Tracing the stall

On 93b379c, a 120.73 ms Laptop people update included 116.46 ms in crowd pose and the heartbeat ran 116.74 ms late. A separate native flight reached 307.08 ms with only 13.9 ms in the five timed systems. The flight now retains the phase boundaries and those five costs on the same frame. Run `python3 tools/trace_walk_linux.py --flight` with Godot 4.5.2 set in `GODOT`. The first two 40 s flights with the new trace peaked at 127.99 ms IPC and 50.83 ms native. In the IPC peak the first physics tick started 36.77 ms after processing finished and one callback interval lasted 68.11 ms. The sampler also missed 85.52 ms and the heartbeat ran 106.95 ms late. The native peak spent 50.49 ms in processing. Neither repeated the original stall. No durations were subtracted. The 255.7 ms hitch remains unexplained.

On c821766, all 71 people tests passed. A separate Laptop trace (`python3 tools/trace_walk_linux.py`) failed the 12 ms people p99 limit at 12.45 ms. The people peak was 28.58 ms. In the longest whole frame (222.37 ms), people used 24.75 ms and the simulation client used 178.91 ms. Sending the tick took 107.23 ms and dispatch took 71.20 ms including 70.82 ms for a chunk removal. The independent sampler had a 73.92 ms gap. The virtual CPU recorded 220 ms of steal over a 223.34 ms window. Accounting can lag, so the split locates elapsed time without proving which operations consumed CPU.
