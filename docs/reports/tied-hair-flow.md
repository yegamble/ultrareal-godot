# Tied hair at five metres

In the lit profiles in [MOT17-09 at 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=8.1) and at 14.4 s, broad light and dark areas follow the curve of the hair. The ends split unevenly. [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) and at 7.2 s shows why to be cautious in shadow. Most of the interior disappears into dark clothing or another walker. The old game profile stayed almost flat even in side light.

![Before on left and selected on right, enlarged three times](../screenshots/realism/tied-hair-final-zoom.png)

[Native crops](../screenshots/realism/tied-hair-final.png) show the second walker in side light, a rear view, a brown profile and a blond three-quarter view. [All five](../screenshots/realism/tied-hair-cast.png) shows the original above the revision in each pair. The first pair uses ordinary hairstyles. The other pairs force the same style across five identities for inspection. [Sun, shade, side light and sun](../screenshots/realism/tied-hair-main.png) use the standard residents on Laptop then Medium.

## Where the first attempts failed

![Four successive trials at native resolution](../screenshots/realism/tied-hair-trials.png)

From left, df9e06e, a wider section with highlights, two widely separated locks, then the selected version. Reshaping alone left the side dark. The wide split opened a loop of sky in profile. Pulling the roots inside the bundle and bringing the tips closer helped. Independent review then flagged a streak on black hair. The [rear comparison](../screenshots/realism/tied-hair-highlights.png) shows the original, strong glint and softer final highlight. In the 10×20 patch starting at (559,338), Medium p95 grey was 67, 127 and 106 out of 255.

In the Medium side frame, find the dark span around x550 at threshold 80 on each of rows 348–356. Measure the middle seven pixels per row with at least two pixels clear of either edge. The median row range rose from 2 to 10 levels. The range across seven column medians rose from 1 to 10. Two lit 7×9 windows in MOT17-09 centred at (426,181) and (523,208) had median row ranges of 22 and 65. Different scale, exposure and compression make these qualitative checks. The game still looks comparatively dense and the main tip is blunt.

## Motion and cost

![Walking head turn, before above revision](../screenshots/realism/tied-hair-turn.png)
![Rear camera pan, before above revision](../screenshots/realism/tied-hair-pan.png)

Use the five-metre resident fixture at 1600×900, 42° FOV, FSR2. The Medium turn shows steps 0, 6, 12, 18, 24. For the rear diagnostic, override headings to 2.0, 2.75, 3.14, −2.4, −1.86 radians. On Laptop move the camera eight one-pixel steps, shown every other step. Track the same patch at x559 minus the step index. Mean absolute change rose from 0.73 to 1.12 levels per step, below the bright trial's 1.33. Largest changes were 14, 20 and 24 respectively. The highlight followed the head in review, but the ends still move together.

The near mesh spreads below a round tie. At a 230 mm head height the middle went from 62×59 mm to 68–72×51–55 mm across five residents. Two smaller locks use the same existing bones and stagger their ends. The shader filters broad bands near grazing angles. Reuse weights around a ring. Each near ponytail adds 46 vertices and 80 triangles with no extra draw. Five distant meshes matched byte for byte. The two new shape and attachment checks failed against the old geometry. All 101 focused hair, face, detail and shoulder checks passed after integration. See [Linux timings](../../BENCHMARKS.md). The shadow at the temple and the sharp beard edge still give away the face.
