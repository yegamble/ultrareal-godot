# Tied hair in front of the ear

At five metres the walker had a dark point running down the cheek. In [MOT17-09 at 7.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.43,8.13) the swept hair thins toward the ear. [MOT17-02 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) shows a softer transition in deep shade. In the first clip the darkest of three pixels around x 390 went from 60% darker than skin four pixels toward the face to 15% across rows 170–176. At x 523 in the second clip it fell from 39% to 16% across rows 234–243. Different cuts, exposures and compression limit the comparison.

![Laptop game crops at five metres, original above revision](../screenshots/realism/tied-tips-street.png)

Run `--fixed-fps 60 --disable-render-loop -s res://devtools/people_street_profile.gd -- <out> suburb:7 Laptop walker`. Hold tick 65 in shade. Both runs have one near and 19 shared people. The doors and background can vary. The contact sheet uses draw 17.

## Did the taper survive?

For each 320×224 crop use rounded display luma (0.299 R + 0.587 G + 0.114 B). Compare the darkest of x−1 through x+1 to skin at x−4 on the same row. Use x 171 at 43° and 155 in profile. Take the median contrast on each row over draws 11–23. A dark upper lock, visible thinning and a softer end should survive in most frames. The working bounds for this fixture were at least 55% at row 107, 15–45% at row 110 and less at row 112.

| View | Original | First trial | Revised | Frames within bounds |
|---|---:|---:|---:|---:|
| 43° | 71 / 45 / 19% | 54 / 32 / 8% | 63 / 36 / 7% | 7 → 4 → 13 of 13 |
| 90° | 73 / 66 / 42% | 58 / 40 / 20% | 66 / 43 / 14% | 0 → 13 → 13 of 13 |

![Original, first trial and revision grouped by draw 11, 17 and 23, enlarged 4×](../screenshots/realism/tied-tips-detail.png)

The first trial also lightened the upper lock. A steeper falloff confines the skin blend to the lowest fibres. Independent review preferred the second version. The closed mouth still passed 13/13. No new pale patch was apparent on the silver cut or in the turn.

![Original then revision for Laptop sun, Medium sun and the older cast in shade](../screenshots/realism/tied-tips-angles.png)
![Medium turn at ticks 0, 6, 12, 18 and 24, original above revision](../screenshots/realism/tied-tips-turn.png)

## Cost and remaining work

Only ten UV.y values changed on each tied head. All ten shared meshes and the eight other near meshes matched byte for byte. No shader or pose work was added. The mesh regression caught the old tips on both sides of both heads. All 175 targeted tests passed.

Godot 4.5.2 on Linux with four CPUs and Vulkan llvmpipe. The 1600×900 FSR2 fixture kept five near and 123 shared residents. Both versions used the same material. Each order measured 24 warmed draws per version including readback.

| Preset | Draws | Primitives | Original → revised, ms | Reverse order, ms |
|---|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 976,068 | 1,285 → 1,287 | 1,197 → 1,081 |
| Medium shade 80% | 15 | 325,356 | 1,273 → 1,204 | 1,302 → 1,228 |

Pooled medians fell 3.4% and 5.1%. Across 16 adjacent pairs of three-draw blocks the median difference was +29 ms on Laptop and −68 ms on Medium. Timing noise precludes a speed claim. No M2-class GPU or Mac was available. The historical 255.7 ms hitch remains open.

The tail still moves like one stiff strip with a uniform outline. Next compare the fan and separated ends in the first clip. The lower lip projects by less than a pixel at this scale and needs a clean side reference before changing its shape. The Tier 2 character task remains open.

## Walk follow-up

At 6007547 the local suite passed 742 of 744 Godot tests. Native High frame 2077 spent 63.68 ms on people, including 24.32 ms preparing one visible indoor resident with no floor query. Native Laptop frame 237 spent 61.33 ms on people. Of that, 59.61 ms fell outside the named near stages. Heartbeat lateness was 61.64 ms. Neither peak built a mesh. Both exceeded the 60 ms limit.

Laptop frame 2662 took 241.57 ms, including 1.15 ms on people, 74.03 ms in the client, 73.98 ms in the viewer block and 57.62 ms in the environment. The standard log lacked heartbeat timing on this peak. It now retains the frame end for the existing post-walk check. No time is deducted.

The viewer block sent nothing. Checking the send interval first avoids measuring distance on blocked calls. Eight warmed batches of 100,000 calls per version gave median times of 0.451 → 0.325 µs when blocked and 0.579 → 0.552 µs when stationary and due. That saving cannot explain the spike.

At 41f270a the Laptop walk reached 87.39 ms on people (p99 8.26 ms). The 49.86 ms webbing interval included checks on people with no bag, so the trace now distinguishes skipped checks from real satchel updates. Skipping the seated lift calculation while upright preserved all 4,200 sampled poses across ten wearers, including long-frame recovery. The separate 128-person stress run averaged 8.71 ms with a 40.96 ms peak.

At 4c24174 the standard Laptop walk spent 117.01 of 118.49 ms checking visibility on frame 1824. A separate 128-resident replay gave median scans below 0.30 ms across moving, stationary, mixed, delayed and late arrivals. Four lookup and interpolation trials showed no consistent saving, so the original sampling code stays. The standard walk now retains the complete scan window and hidden population with each peak for comparison with Linux scheduler samples.
