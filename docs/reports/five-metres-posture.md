# Hair, face and posture at five metres

The [MOT17-02 street view at 11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.8) shows two people waiting in profile. The tied hair leaves the neck visible. A loose cut interrupts the outline above the collar. In [MOT17-09 at 3.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5) and [5.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.4), the walker holding a bag angles her head independently of the loaded shoulder. Beside her, the man in blue opens one elbow to bring his hand toward his waist. Camera distances are unknown. The measurements below are from the simulation.

## Paused comparisons

The top panel in each pair shows the previous local models at bb8185f. The lower panel shows the integrated models at 0d54c93. Each pair repeats the same identities, strides, light and camera. The centre walker is 5 m away horizontally. The other walkers share the depth plane. These are native 1110×355 crops from (242, 208) on the 1600×900 output, using a camera 1.55 m high with 42° vertical field of view.

![Five residents with the Laptop preset](../screenshots/realism/five-metres-laptop.png)

![Five walkers with the Medium preset](../screenshots/realism/five-metres-medium.png)

For Laptop run the following with a scratch HOME and save root. For Medium substitute `walk Medium` for `residents Laptop`.

```sh
godot --fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 \
  --path game -s res://devtools/people_five_metres.gd -- /tmp/people-laptop residents Laptop
```

## What changed

- Lower fringe sheen and irregular tips leave small openings near the shoulders. On two tested long cuts 138 of 336 edge samples allow cutouts. The other 198 retain coverage. Shade follows the roots and leaves bare foreheads clear.
- With one skull and 16 seeds, normalized to a 230 mm head, eye spacing ranges from 59.7 to 68.1 mm, mouth span from 47.1 to 54.6 mm and jaw setback from 18.2 to 26.3 mm. The first chin shadow produced a visible boundary. Spreading it across the full chin reduced the largest adjacent shading change from 0.132 to 0.076, inside the existing 0.08 limit.
- Across 24 seeds at rest, left minus right shoulder height ranges from −32.3 to +15.0 mm. Walking fore-aft travel drops from 17.0 mm free to 4.2 mm under a pack. The first revision lifted the straps too far. Restricting the loaded shoulder keeps the existing clearance test green.
- At a fixed step the eye line still spanned only −0.53° to −0.22°. Rolling about the final sight axis gave −4.45° to +3.04°. The maximum forward deviation during a two-target glance was 0.000009°. The new test failed before this change. The inclination eases during turns and runs.

These staged shots still show sculpted hair masses and similar front-facing expressions. Check temple and outer ear silhouettes against side light, heavy coats and hats in a moving street crowd next. Graphics costs are in [Benchmarks](../../BENCHMARKS.md#five-metre-variation--2026-12-26).
