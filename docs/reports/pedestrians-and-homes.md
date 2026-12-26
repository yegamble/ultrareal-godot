# What gives the street away?

[Watch the three-second walk comparison](../screenshots/realism/walk-comparison.mp4) · [See the fronts of the houses](#the-same-three-homes)

![Six people in the revised walk and clothing check](../screenshots/realism/people-after.jpg)

The strongest cue in the first pedestrian render was uniformity. Clothing followed every curve of the body, trouser legs tapered to the ankle and nearly every hand described the same arc. In the street footage, it is possible to tell what people are doing even before seeing their faces.

## What the cameras show

The [MOTChallenge collection](https://motchallenge.net/data/MOT17/) provides the two raw street recordings below. The review used the 960 × 540, 30 fps previews. The observations concern a few people in those frames. They don't estimate how often a particular garment or gait occurs in a city.

| Clip and time | Observation | Check in the game |
|---|---|---|
| [MOT17-09, 2–5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=2,5) | One walker in a striped blue polo turns his head and keeps his hands low at his pockets. The companion in green keeps one forearm across the chest at a bag strap, with the other hand free. The dark trousers hang over the shoes. | Watch the different arm motions in the clip above. Compare the shirts, the fall of the trousers and how the bag sits as the wearer turns. |
| [MOT17-09, 13–15 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13,15) | A grey layer over a darker neckline, leggings and shoes with a light sole. Both arms bend while carrying items. | Look for different widths at the cuff, a lighter sole and separation between the top layer and undershirt. Hands can come toward a strap. They do not grasp arbitrary objects. |
| [MOT17-02, 3–13 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=3,13) | The walker in a purple coat slows, turns and stops beside the others. A large bag changes the silhouette on one side. Nearby people continue past. | The near rigs share a conversation clock, turn towards a partner at the appropriate height, look away and take turns gesturing. The bags stay attached to the body. They still lack independent swing. |

Sampling the polo at 0.2 s intervals suggests about four alternating step intervals in 2.4 s, roughly 1.7 steps/s. The test adult takes 2.0 steps/s at 1.4 m/s. The real walking speed and scale are unknown. This makes the comparison useful for checking asymmetry and timing. It cannot calibrate the speed of a walker.

## Same camera, same people

| Earlier | Revised |
|---|---|
| ![Six earlier people](../screenshots/realism/people-before.jpg) | ![Same six identities](../screenshots/realism/people-after.jpg) |
| ![Earlier faces](../screenshots/realism/face-before.jpg) | ![Same faces with less glare, shaped brows, hair and ears](../screenshots/realism/face-after.jpg) |

[Rear view of the clothing and hair](../screenshots/realism/people-rear.jpg)

These are controlled engine renders in daylight. Eight top designs include T-shirts, stripes, collared shirts, knits, jackets, hoodies, overshirts and quilted vests. Backpack and satchel wearers can carry an arm differently. A resident keeps the same clothing selection when the renderer switches to a simpler mesh at a distance. The six-person comparison holds the identities, skin tones, clothing colours, camera and travel paths fixed. The walking video tracks two people as a third passes behind, with 60 solver updates per second and 20 recorded frames per second. It is an offline capture. The frame rate says nothing about the speed of a laptop.

* Keeping body proportions fixed and changing only the motion seed, the eight free wrists of four walkers travelled **464–472 mm** fore and aft relative to the same-side shoulder. After the changes the range is **321–448 mm**. Each sample ran five seconds at 60 Hz after a second of warm-up. The seeds were 391370, 391633, 3451 and 90038.
* A separate conversation check ran for ten seconds after settling. Both heads faced within about 10° of the other for 227 of 300 frames. One person gestured for 46 frames and the other for 71, with no overlapping gestures. The check uses head direction as a proxy for gaze.
* A raised forearm went through the green shirt in the first revision. Sampling the skinned shirt surface during a stride put the nearest point **2 mm** from the elbow-to-wrist axis. The revised arm path left **48 mm**. This measures a centreline distance. It cannot rule out every possible sleeve intersection.
* With the distance between the eyes scaled to 17 pixels, the mean brightness of a 7 × 3 pixel eye patch divided by a cheek patch six pixels below it fell from about **0.92 to 0.72** in the centre face. Three samples from MOT17-09 at 5 s and 15 s gave **0.52–0.59**. Lighting, angle and glasses differ. Eyes and skin still look too uniform in close-up.

The six skinned meshes together use **86,132 triangles**, down from **101,112**. Clothing, collars, bags and fingers share each body's existing surface. Nearby rigs and the crowd share the outfit selection. The crowd carries the style, bag and four arm angles in its existing instance data. It uses simpler geometry and skips fine cloth noise.

## Why the walker looked like he was floating

The patient from the [clinic drive](street-life.md#reproduce-the-arrival) steps onto a path in deep shade. Without screen-space ambient occlusion, the pavement under his shoe was almost as bright as open pavement. The same issue was visible under the tyres.

| Contacts off | Contacts on |
|---|---|
| ![Walker and car with no local occlusion](../screenshots/realism/contacts-before.jpg) | ![Same pose with the local shadows on](../screenshots/realism/contacts-after.jpg) |

The same camera and frozen pedestrian pose appear in both pictures. This is suburb 7, day 120 at about 09:44:51, Laptop preset, 1280 × 720, with a 132 m streaming radius and 90 m detail radius. The camera was 2.25 m west, 1.49 m up and 3.2 m along positive Z from the actor, looking 1 m above his position with a 40° vertical field of view. The light, grass and temporal filtering can vary between draws.

| Pavement sample, pixel origin and size | Off | On |
|---|---:|---:|
| Under leading shoe, (683, 584) 18 × 3 | 114.2 | 102.1 |
| At front tyre, (939, 457) 29 × 4 | 117.7 | 90.9 |
| Under sill, (786, 471) 30 × 6 | 115.6 | 77.1 |
| Clear pavement, (818, 583) 23 × 4 | 113.8 | 113.1 |

Values are means of 0.2126 R + 0.7152 G + 0.0722 B on the 8-bit engine captures before JPEG compression. This checks where the shading changed. It does not measure physical irradiance. Both images reported 581 draw calls and 1,073,847 primitives. The projection still costs GPU work.

* Up to six nearby walkers share twelve small projectors. Each follows a foot and shifts toward the ball as the heel rises. They fade from 8 to 13 m. A moving or parked household car uses one shared 64 × 128 texture with soft chassis shading and four tyre marks, fading from 19 to 28 m. These effects run when screen-space ambient occlusion is disabled.
* Both simulator connections passed the real drive, park, door crossing and consultation checks. A delayed position update can still put the body ahead of its ordinary gait. In this capture, the pose estimated 2.09 m/s while the path reported 1.19 m/s. The leading leg looks stretched and the rear shoe points outwards. We didn't log the individual foot angles in this capture.
* The standalone capture printed an ObjectDB warning during shutdown after both images were written. That warning also occurred in a capture preceding the new shadows. Its cause is unresolved.

## Turning away from the car

The rear shoe in the clinic picture prompted a separate test. The solver could keep a shoe locked at its original angle when the body had already turned. As weight transfers onto the other foot, the raised heel can now turn about the ball of the foot. A flat planted foot stays still.

| Heel held on the original heading | Heel allowed to turn |
|---|---|
| ![Earlier shoe angle](../screenshots/realism/turn-before.jpg) | ![Heel turning with the body](../screenshots/realism/turn-after.jpg) |

This is the largest angular change in the right turns tested at 60 Hz, 33.4°. The camera looks down at the trailing shoe. Body heading is 83° in both frames. They show a stress test, separate from the earlier clinic pictures above.

The [test](../../game/tests/test_people.gd) walks at 1.2 m/s through a 90° turn lasting 0.25 s. It tests both directions at twelve points in the stride. Count only updates in which both feet are planted and the measured heel is raised at least 0.1 radians. The 50° threshold marks large mismatches for inspection. It is not a clinical limit.

| Rate | Samples more than 50° from body heading, earlier → revised | Greatest mismatch, earlier → revised |
|---|---:|---:|
| 30 Hz | 21 → 12 of 308 | 87.9° → 72.6° |
| 60 Hz | 48 → 29 of 543 | 86.4° → 74.7° |

The calculated support point moved less than 0.001 mm while planted in these trials. That measures the target given to the leg solver. At 30 Hz the solver still reached its extension limit four times, unchanged from the earlier version. At 60 Hz both versions had zero such events. Even after the correction, a sudden turn can still leave the foot at an awkward angle.

## The same three homes

The earlier [Hampden walk](https://www.youtube.com/watch?v=h1zpXrCAbh0&t=90s) and [Dilworth drive](https://www.youtube.com/watch?v=2nlNP7vBDvs&t=830s) supplied the wider street context. The [earlier review](neighbourhood-realism.md) records those observations. For house proportions see the [measured bungalow plans](house-plans.md). This pass changes the visible elevations and gardens. Room plans stay the same.

| Earlier | Revised |
|---|---|
| ![Plain frontage and ochre timber](../screenshots/realism/street-13-before.jpg) | ![Lighter timber and a narrow planted bed opposite the drive](../screenshots/realism/street-13-after.jpg) |
| ![Gable house before](../screenshots/realism/street-14-before.jpg) | ![Shutters, planters, porch and carriage doors](../screenshots/realism/street-14-after.jpg) |
| ![Two storeys with dark brown cladding](../screenshots/realism/street-16-before.jpg) | ![Red siding, shutters and a flower bed on the left](../screenshots/realism/street-16-after.jpg) |

These are actual suburb 7 Laptop captures, 960 × 540, clear weather at 09:47:50 on day 120, with the camera fixed for each pair. Streaming and occupants can vary. Timber used to multiply nearly every paint colour by the same brown pigment. On a gable patch in the middle pair, pixels x 423–448, y 224–232, median RGB moved from roughly (136, 107, 77) to (171, 171, 146).

In 45 owner-occupied and rental plans, the number of different combinations of footprint family, storeys, entry canopy, bay, dormer count and front gable rose from **35 to 38**. Also count vent versus attic light, shutters, awning and garage door design and there are **44**. This excludes paint, sash patterns, furniture and planting. A difference in one detail can still leave two houses looking alike across the road.

Two additional suburbs tested how much this depended on the seed. The counts below use only the revised generator. A combination counts once within its own suburb.

| Suburb seed | Occupied houses and rentals | Six major features | Including four smaller details |
|---|---:|---:|---:|
| 7 | 45 | 38 | 44 |
| 13 | 42 | 40 | 42 |
| 29 | 47 | 39 | 45 |

Pots and chairs fit beside the entrance on occupied porches. The new flower beds sit clear of the drive and walk. Vacant and abandoned properties skip these additions. Eleven beds appear across the 57 buildings in the test area. The two planting meshes are static. Repeated lawns, straight blinds, sharp driveway edges and grainy shadows remain obvious at this distance.

## Repeat the checks

* Run `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh` with each filter separately, `test_people`, `test_wardrobe`, `test_pose_robustness`, `test_vehicle_traffic`, `test_sole_contacts`, `test_building_architecture`, `test_world_quality` and `sim_frametime`. Keep concurrent renders off during timing tests.
* With the built simulator available and a temporary save root and log, run `--headless --path game -s res://devtools/neighbourhood_audit.gd -- 7`. The audit counts complete designs at the door and separately counts the geometry at actual chunk detail for a 256 m harness radius.
* Use the [unattended capture settings](../../AGENTS.md) with `--disable-render-loop --path game --windowed --resolution 800x450 -s res://devtools/pedestrian_capture.gd -- <output-dir>`. Append `walk` for the 60-frame sequence. The baseline used 93a1386 with the same capture script and the new outdoor-pose flag omitted.
* Compare the same frames and repeat the measurements on another seed. Leave the real footage out of the repository. See [timings and geometry](../../BENCHMARKS.md) for the hardware limits.

### Match the street cameras

Use a 60° vertical field of view and a 128 m load radius with 85 m detail. Convert both points with `SimWorld.world_to_local` before placing the camera and aiming it. These shots precede the later ground contact changes.

| House | Eye in world metres (X, Y, Z) | Aim in world metres (X, Y, Z) |
|---|---|---|
| 13 | (−382.912, 19.432, −238.800) | (−400.144, 20.242, −241.640) |
| 14 | (−386.276, 21.054, −219.615) | (−403.385, 21.864, −216.113) |
| 16 | (−376.733, 24.602, −181.233) | (−384.429, 26.362, −165.556) |
