# Light under the chin at five metres

The centre walker had a dark triangle that stayed almost one colour from beard to throat. In [MOT17-09 at 16.67–17.33 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.67,17.33), a narrower, sloping band follows the jaw. The chin pad catches light. The collar and earbud lead partly hide the neck. In [MOT17-02 at 12.8–12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.8,12.9) shade softens the transition but leaves the jaw visible. The cameras, light and faces differ. These clips guide visual review only.

![Five walking poses in sun, side light and shade](../screenshots/realism/crowd-throat-controls.png)

Each pair shows d3eebe4 above e5403ce. All images are native game crops. Run `--path game --fixed-fps 60 --disable-render-loop -s res://devtools/people_five_metres.gd -- <out> residents` followed by `Medium check-lid check-tied check-rest`, `Medium side check-jaw` or `Laptop shade check-socket`. Use separate directories.

## Two corrections

* At the front of the neck the long triangles above the collar tipped the surface normals towards the sky. Blend just the two lowest throat rings before the chin filter. In the ten resident and age fixtures the worst change between adjacent normals per head fell from 60–72° to 35–44° across seven columns. The check includes the collar so moving the crease down a row also fails. Positions, weights and triangles stay fixed.
* The beard covers that surface. A first shader trial showed more skin across the whole underside. Independent review still saw a solid patch. Thinning the coverage more towards the tips kept the dark chin pad. This uses the existing pixel footprint and leaves the resolved fibres alone.

The earlier x812 measurement crossed the silhouette. The new side check uses a 15 × 13 patch centred on (803, 324). Sort rounded Rec. 601 luma, trim ten samples at each end for the range, then count all pixels in or below the bottom tenth. Report medians over nine shifts of up to one pixel. This is a regression check for this shot. The other actors need different sample locations.

| Build | Pixels in low band out of 195 | Low / high luma |
|---|---:|---:|
| Main | 57 | 33.6% |
| Neck only | 57 | 34.1% |
| First beard trial | 51 | 37.1% |
| Tapered ends | 37 | 37.1% |

## Motion and limits

![Profile turn on Laptop](../screenshots/realism/crowd-throat-m.png)
![Walk through shade on Medium](../screenshots/realism/crowd-throat-h.png)

Five detailed adults at five metres, 42° vertical field of view, with four beards and a clean-shaven control. Laptop shows the end of a hold and a talking turn at frames 24, 30 and 36. Medium shows a 1.28 m/s walk from the other side at frames 0, 18 and 36. Both replays used 37 frames at 60 Hz. Each pair shows main then revised.

The centre beard now has a gradient through the turn. In the initial hold a boundary pixel on the second bowed face jumped from 23 to 42 luma between frames 1 and 2, versus 18 to 20 before. The silver beard still has a hard upper border. Deep shade still hides too much of the second and fourth faces. The tier 2 character task remains open.

For a 62 × 47 pixel crop below the centre walker's eyes, the largest mean absolute luma change between adjacent frames held at 1.55 in sun and went from 4.88 to 4.84 in shade. This includes motion and temporal reconstruction. In the separate speech profile, the jaw shadow stayed at 17.46 mean luma, with zero exposed moustache pixels and a peak coverage step of 1.12. The front, side and shaded resident checks and all 67 facial structure tests passed.

## Tracing long frames

On the first full run for #157, the 212.0 ms High native frame included 88.83 ms in the simulation client, of which 64.63 ms went to dispatch. The repeat did not reproduce it. A reply can arrive one frame and leave the queue several frames later. The walk probe now keeps the count, slowest duration and message type for callbacks actually run, including when no replies arrive. It keeps the peak separately from the longest whole frame. This reuses the timing in the pump and excludes message contents. The regression drains a queued NPC batch then checks the next idle frame. The historical 255.7 ms hitch remains unconfirmed.

## Linux measurements

Godot 4.5.2 on an x86-64 EPYC VM with software Vulkan (llvmpipe). The 1600 × 900 camera moved laterally over the same 128 people with five near rigs and 123 shared walkers. Four near rigs wore beards. Each run measured forced draw plus image readback on frames 5–14 at a fixed 60 Hz simulation step. Reverse run order and pool the 20 samples per preset and build.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,245.2 (949–1,760) | 1,387.9 (1,145–13,730) | 35 | 974,985 |
| Medium, 0.80 FSR2 | 1,717.9 (1,405–2,843) | 1,714.0 (1,417–12,594) | 45 | 1,479,781 |

The pooled Laptop median rose 11.5%. Medium fell 0.2%. The multi-second stalls were confined to the first revised runs. In reverse order the revised peaks were 1,559 ms and 1,822 ms. Reversing the order narrowed the Laptop median gap to 2.2%. This probe does not separate driver work from scheduling or establish a cause for the gameplay hitch.

A second Laptop comparison in baseline, revised, revised, baseline order gave 1,245.5 (1,087–1,831) versus 1,052.6 (896–1,371) ms across 20 more samples each. The five meshes retained 37,066 vertices and 217,791 indices. Across 60 headless batches per build the median construction time per person went from 45.88 to 43.72 ms. The reversal and wide ranges preclude a speed claim. There was no hardware GPU or Apple silicon available.
