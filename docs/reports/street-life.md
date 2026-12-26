# From the street to the consultation room

![The patient turns off the road into the clinic drive](../screenshots/realism/approach.jpg)

In suburb 7, a patient turned into the clinic driveway at 09:44 on day 120. The same resident left the car, walked around the back, crossed the front path and went inside. The car stayed outside during the appointment. Both the native game and the separate simulation process ran the [arrival test](../../game/tests/test_vehicle_traffic.gd).

| Parking at 09:44:43 | Walking around the car at 09:44:48 |
|---|---|
| ![Car entering the assigned space](../screenshots/realism/parking.jpg) | ![Driver walking behind the car](../screenshots/realism/driver.jpg) |
| **On the path at 09:44:52** | **Crossing the threshold at 09:44:57** |
| ![The patient follows the diagonal walk](../screenshots/realism/front-walk.jpg) | ![Patient crossing the open door](../screenshots/realism/entrance.jpg) |

| Waiting at 09:45 | During the appointment |
|---|---|
| ![Patient visible through the waiting room window after the door closes](../screenshots/realism/waiting.jpg) | ![Patient and clinician in the second room after the turn](../screenshots/realism/consultation.jpg) |

## How the buildings compare

The [house plans](house-plans.md) put two measured California bungalows beside the generated home on lot 41. Each has a different footprint, but the revised living room now spans the front and measures 7.8 × 3.0 m. The historic examples measure about 7.1 × 3.2 m and 7.0 × 2.8 m. The [clinic plans](venue-plan.md) compare a measured doctor's office in Indiana with the converted home on lot 35. Both visits and buildings were checked at room scale.

| Façade feature | Earlier model | Revised model |
|---|---|---|
| Two-storey hip roof, lot 54 | ![Short porch](../screenshots/realism/porch-before.jpg) | ![Wide porch with paired posts and dormer](../screenshots/realism/porch-after.jpg) |
| Front gable, lot 7 | ![Blank gable](../screenshots/realism/gable-before.jpg) | ![Clad gable with paired attic windows](../screenshots/realism/gable-after.jpg) |

These are isolated engine renders with the same view in each pair, taken while working on the exterior. The [Minnesota Foursquare](https://commons.wikimedia.org/wiki/File:831Richland.jpg) has a nearly full-width roofed porch supported by paired posts on masonry piers. On lot 54 the porch widened from 4.48 to 9.08 m across a 9.90 m front, from 45% to 92%. On the [Zellers-Langel House in Ohio](https://commons.wikimedia.org/wiki/File:Zellers-Langel_House.jpg), the grouped attic windows span about 120 pixels across a roughly 450-pixel gable. The generated pair spans 26% of the gable width. These are proportions from a photograph and a mesh. They cannot establish the depth of the rooms. The [Hartford residence in Maine](https://commons.wikimedia.org/wiki/File:Hartford_Residence,_Bridgton,_ME.jpg) provided another roof and dormer reference.

The [Hampden walk at 01:30](https://www.youtube.com/watch?v=h1zpXrCAbh0&t=90s) and [Dilworth drive at 13:50](https://www.youtube.com/watch?v=2nlNP7vBDvs&t=830s) show irregular breaks between roofs, rails and trees, parked vehicles and dispersed patches of light. See the [footage review](neighbourhood-realism.md) for what could be checked from those sources. The repeated garages, setbacks and parallel blinds still give the generated street away. The house sample is 45 homes, and the two historic houses are from one development. There is no defensible percentage for how closely the whole city resembles reality.

## Trees and cars

| Earlier crown | Revised crown |
|---|---|
| ![Round masses at the tips](../screenshots/realism/tree-before.jpg) | ![Branch-supported foliage with gaps](../screenshots/realism/tree-after.jpg) |

Leaf sprays follow branching limbs. The sunlit side of distant tree cards now agrees with the nearby tree geometry on all five sampled species. Winter twigs and conifer tips retain supporting branches. Distant trees still use textured planes. The [measurements](../../BENCHMARKS.md) separate shape, contrast and cost.

![Hatchback, sedan and crossover in an isolated mesh check](../screenshots/realism/vehicles.jpg)

The [three body shapes](../../game/world/parked_car.gd) use curved sections through the cabin and lower body, wheel arches, glass, lamps, mirrors and tyre profiles. Approaching cars show wheel rotation, braking and reverse lights. Parked and moving cars share meshes. There is no visible driver or door animation on the car. Boarding and alighting each take 2.4 seconds.

## One week in the suburb

In a clear-weather run on days 120–126, 103 residents made **75 driving round trips**. Fifteen went to work, 49 to shops, six to appointments and five to a café. A seventh patient walked. These counts describe this seed and the current driving rules. Real travel demand would need a separate comparison.

* Adults can share a household car for suitable trips longer than 68 m. The [planner](../../core/pop/driving.go) reserves a car and a destination space. It checks routes against stationary vehicles and other scheduled drives. People walk when driving or parking is unavailable.
* The [road route](../../core/pop/road_route.go) starts in reverse, stops, follows the road and ends in the assigned drive. The [round-trip test](../../core/pop/driving_test.go) samples every tenth of a second, including the parked state and handoff back to walking. Across four synthetic terrains, 404 outings reached peak speed 9 m/s, peak acceleration or braking 2.60 m/s² and peak turn rate 0.72 rad/s.
* The driver can use the new concrete path on 56 lots. The remaining entrance already meets the drive. Each nearby doorway swings on its hinge and its collision shape follows. A pedestrian passing through leaves the player's saved door state alone.
* The model supports up to 128 household vehicles and one space per participating venue. It schedules direct return trips. It does not yet simulate searching for a parking space, reacting to an unexpected road obstruction, hand contact on handles or a full city traffic network.

## Reproduce the arrival

From the `core` directory, run `go test ./pop -run '^TestSuburbStreetLife$' -count=1 -v`. The [sample test](../../core/pop/street_life_test.go) reports homes, room connections, driving purposes, clinic visits and the two route lengths for that same seed. From the project root, `tools/test_godot.sh vehicle_traffic` exercises the handoff and foot contacts in both transports after `tools/build_core.sh`.

Use a new **Suburb** world, seed **7**, **Connected rooms**, the **Laptop** preset and clear weather. Set calendar day 120 and start at 09:44:36 near world X −158, Z −268, looking toward the clinic. The car stops near X −152.65, Z −267.95 at about 09:44:43. The patient steps away at 09:44:45, crosses the entrance around 09:44:57, waits three minutes and walks to the clinician. The in-game clock can be advanced to 09:51 to check the two positions. A clock change allows people time to walk to a new position.

The images are engine captures from Godot 4.5.2 on Linux software Vulkan. The arrival sequence uses a 1280 × 720 viewport, a 224 m streaming radius and 110 m detail radius. The indoor view uses 128 m and 85 m respectively. These are visual checks. Frame rate, heat and battery use on M2 and MacBook Neo require measurements on those devices.
