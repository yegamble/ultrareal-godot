# Keeping the head steady across a change of detail

![One walking step from the side. Near rig above the old and revised crowd versions.](../screenshots/realism/crowd-step-stride.png)

The [crown comparison](crown-proportions.md) exposed an abrupt change of height on a walking glance. Most of the movement came from the hips. The near rig bends the knees before heel strike. The crowd used to wait for the legs to reach their limit, then lower the hips in one frame. Both shoes could be in the air.

In [MOT17-02, 10.60–11.53 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.60,11.53) and [MOT17-09, 7.00–7.67 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.00,7.67), the toes rise before contact. The trailing heel rises around a low forefoot. The shirt and head come up over several frames. The upper shirt edge rises about 6 and 4 pixels relative to a straight line between contacts. Changing endpoints and colour thresholds gives roughly 3–7 pixels. Camera perspective, fabric movement and different footwear limit that comparison.

## What changed

The two rigs now share the dip before heel strike. The crowd eases out of contact before solving both knees. Its ankles follow the shoes around the ball of the foot on push-off and the heel late in swing. A first trial left both shoes flat. Independent review also caught the trailing foot snapping down on a stop. Pitch and clearance now fade with the remaining step.

All rows in the first picture use the same walking phase and angle. The top row keeps the near rig. The middle and bottom rows switch to the crowd at tick 122 on 644c326 and on the revision. The five columns show ticks 122, 129, 134, 141 and 151 at 60 Hz. Each hold starts in a separate Godot process and renders 14 frames at five metres with a 75° field of view on Laptop. The morning control uses a level plane, a short cut and head depth at the high end of the range. The largest difference from the near crown across those five holds fell from seven pixels to two. Count the first crop row with three or more pixels below 120 in the blue channel across the central 45 pixels.

![Front in morning sun on Laptop, then three quarters in shade on Medium. Paired columns show ticks 122 and 134.](../screenshots/realism/crowd-step-views.png)

[At 22 metres](../screenshots/realism/crowd-step-range.png) · [Enlarged three times](../screenshots/realism/crowd-step-range-zoom.png). These show ticks 122 and 134 at the Laptop distance boundary. Both the close and distant controls force each rig in turn. The switch test in game/tests/test_people.gd separately gives up a near slot, checks the submitted crowd motion and restores the slot.

## Ground contact

Compare the same 60 Hz straight walk with the continuously active near pose. After 121 near updates, measure two gait cycles using the actual crowd buffer, decoded on the CPU using the template joints and all shoe vertices. The gap is the vertical distance from the floor to the lowest point on either shoe. The hip step compares consecutive crowd updates. Measurements are in millimetres except where noted.

| Walker | Frames with gap above 10 mm | Largest gap | Largest hip step |
|---|---:|---:|---:|
| Older adult at 1.49 m/s | 35/120 → 0/120 | 58.7 → 7.6 | 72.6 → 9.5 |
| Adult at 1.05 m/s | 37/132 → 0/132 | 38.0 → 6.2 | 44.4 → 5.5 |
| Child at 1.15 m/s | 27/97 → 0/97 | 35.7 → 6.9 | 42.8 → 7.3 |

At the first switch the older walker's highest skull vertex rose 3.3 mm instead of 75.0 mm. The top of the hair still fell 11.0 mm because the two meshes differ. Correcting only the vertical motion left about 31 mm of forward sliding per stance. The shared template also scales forward with body girth. Compensating its stride keeps the shape and reduces the largest excursion to 2.6 mm for this walker. Six further walks at the minimum and maximum builds gave 2.0–7.9 mm of travel and a lowest sole height of −1.2 mm. These probes do not cover every speed, turn, slope or distant update interval.

## Street check

![Near, previous crowd and revised crowd. Front, oblique and profile views.](../screenshots/realism/crowd-step-street.png)

For the street hold the resident keeps the original receding hair. The replay uses suburb seed 7, 17:15 clear light, tick 122 and a 42° vertical lens five metres from the eye-height pivot. The active game scene is paused. Each view holds for 12 draws on Laptop, first with the near resident and then with each crowd version replacing that resident in a separate MultiMesh. Each hold keeps 20 visible people. Temporal history carries across replacements. This exaggerates what the shared model looks like at its usual distance.

The changed head height stands out against the door and window. Head shape and shoulder posture still change, the ear vanishes and the remaining hair behind it disappears. The shared face loses much of the eye and mouth relief. Those differences are still obvious at five metres. [Linux timings](../../BENCHMARKS.md#crowd-heel-strike--2026-12-28).
