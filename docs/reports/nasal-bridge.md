# The bridge between the eyes

![Same resident before and after at five metres](../screenshots/realism/nasal-bridge-street-zoom.png)

[Native pairs](../screenshots/realism/nasal-bridge-street.png) · [Street views](../screenshots/realism/nasal-bridge-views.png) · [Five walkers](../screenshots/realism/nasal-bridge-cast-zoom.png) · [Lighting](../screenshots/realism/nasal-bridge-light.png)

The red hoodie walker’s nose vanished between his eyes and nostrils in diffuse light. His profile already had a projecting tip.

## Street video comparison

Compare a 2×4 strip on each side of the nose with the mean brightness of the ridge and adjacent cheek. Keep all strips on the same row above the nostrils.

- [MOT17-02, 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9). In shade the side plane was 11.8% darker at y231. Starting one pixel higher gave 15.8%.
- [MOT17-09, 3.5 and 3.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5,3.9). Glasses and shadow from a cap coincide with much stronger dips of 21–35%. In bright light at [14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) an oblique view gave only 2.2%. Distance, light, blur, pose and eyewear differ.

## What held up

![Original, shape alone, shading alone, combined and final](../screenshots/realism/nasal-bridge-choices-zoom.png)

The rows show diffuse and direct light. From left to right:

1. Original.
2. Mesh only. Across four identities aged 68, mean depth from 1 to 12 mm off centre at eye height rose from 4.17 to 6.37 mm on a 230 mm head. Diffuse contrast stayed near 6%.
3. Shading only. Reusing the angled sidewall and compensating for direct light gave 12.6% and 10.4%.
4. Combined. Independent review flagged heavy eye rims and up to 21% contrast under glasses in deep shade.
5. Final. Softer side shading and lighter corners while the eyes are open. Direct light on the red walker changed from 16.1% to 16.3%.

![Medium then Laptop, original above each revision](../screenshots/realism/nasal-bridge-temporal-zoom.png)

Run `res://devtools/people_five_metres.gd` at 1600×900 with `--fixed-fps 60 --disable-render-loop` and the output directory followed by `age Medium bridge` or `age Laptop bridge`. This centres the red walker in a separate diffuse fixture. Start strips at x793, 797, 801, 805 and 809 on y288. Follow the same face over eight one-pixel camera steps. For this view the median on each side must stay between 8% and 17% and a pixel in the moving patch may not jump more than 16 luma levels. A single dark band can meet that threshold. A separate negative control requires the ridge to rise above its two side planes. Check the pupils and the taper independently.

| Preset | Before, left / right | Final, left / right | Peak change, before → final |
| --- | --- | --- | --- |
| Medium | 6.7% / 6.1% | 12.1% / 9.3% | 3 → 2 |
| Laptop | 6.5% / 6.0% | 12.1% / 9.9% | 2 → 3 |

On the held Medium frame the outer eye patches changed from 51% and 54% below cheek brightness to 46% and 47%. The centres remained 74% and 68% darker than the cheek. For each eye measure 6×3 pixels starting at (790,282) or (808,282), excluding the inner 2×2 pixels two columns in. Compare with the same full patch five pixels below. The two unglassed video samples gave about 42% and 44% for the outer patch. The cap shadow gave 64%.

![Walking glance at six-tick intervals, original above](../screenshots/realism/nasal-bridge-glance-zoom.png)

## In the neighbourhood

In suburb 7 at 17:15 the camera stayed five metres from the paused walker’s eyes. Swap mesh and material in place and draw 16 frames per view on Laptop. All six captures kept one near rig and 19 crowd submissions, with 34 active.

The gain was smaller outdoors. Frontal strips from (798,463) at four-pixel spacing went from 4.7% and 6.3% to 6.6% and 8.4%. The oblique plane from (783,463) at five-pixel spacing changed from 6.2% to 7.9%. All three gains persisted a pixel either way. The outer eye patches went from 44% and 41% to 41% and 39% below cheek brightness. Centres remained 68% and 74% darker.

Next compare the glance to MOT17-09 at 3.5–4.4 s. The walkers share a pursed mouth. Look for changes in the cheeks and mouth corners that track a turn while some residents stay neutral. Smooth foreheads, shallow ears and solid grey locks remain. See [Linux measurements](../../BENCHMARKS.md). Tier 2 Characters stays open.
