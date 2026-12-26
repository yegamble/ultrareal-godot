# Paused pedestrians at five metres

[Before on the left, revised on the right](../screenshots/realism/five-metres.png) · [Five walkers after the changes](../screenshots/realism/five-metres-full.jpg)

Godot 4.5.2, Linux software Vulkan. Use `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/people_five_metres.gd -- <output-directory>`. The fixture freezes the same five walking poses with a camera 1.55 m high, 5 m horizontally from the centre walker, 42° vertical field of view, 1600×900 internal resolution. Both panels are native-size crops at (520,233), 545×490, from 31e0985 and the revised mesh. This isolates character appearance under daylight. The street environment and gameplay frame rate are outside the fixture.

At 4.4 s in [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4), the two walkers retain distinct shadow under the brows and nose, with fabric gathering diagonally at the bent knee. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=4.4) the approaching group has different shoulder slopes and jacket outlines. Distances in the footage are unknown. These observations guide the shapes, not millimetre targets.

- First pass. Reshaped the brow ridge, upper lid recess and nasal wings. Depth from the upper lid to the brow on the sampled adult male, female and elder meridians changed from 6.9, 4.8 and 6.6 mm to 10.4, 8.2 and 10.9 mm.
- Second pass. The mouth was still indistinct. Filtered the crease shading by projected head size and adjusted the jaw taper, neck contours and hair sweep. The centre walker's nine-pixel mean luma at the nose base (x 796–804, y 309) changed from 133 to 108. At the lip seam (y 316) it changed from 127 to 102. The bridge at y 303 stayed within four levels. Stronger contrast is a visibility check, not a realism score.
- Third pass. Rounded the sleeve caps and reshaped the knee and calf under long trousers. The canonical male with a 55 mm cuff radius changed from 138/134 mm mean knee/calf span to 121/131 mm. The old model failed the new shape test.

Hair still reads as a solid piece, brows appear stern on several faces and the group shares a narrow range of builds and clothing. Compare softer expressions, hair edges and varied fits next. [Performance](../../BENCHMARKS.md#five-metre-models--2026-12-26).
