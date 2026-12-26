# Neighbourhood realism review

![Suburb 7 with the Laptop preset, a pedestrian on the sidewalk and the sedan in tree shade](../screenshots/neighbourhood/laptop-car.jpg)

The Laptop preset in suburb 7. The [sidewalk view](../screenshots/neighbourhood/laptop-street.jpg) and [closer front view](../screenshots/neighbourhood/laptop-block.jpg) show the same block. This is Linux software Vulkan using FSR 2. The Mac path uses MetalFX on Metal.

## Reference observations

Two public YouTube walks/drives were checked using vidIQ's visual analysis. The timestamps are approximate. The observations below are qualitative. They do not supply photometric measurements, exact geometry or counts of residents. In particular, apparent changes in sun angle within a clip are insufficient to infer time of day.

| Footage | Visible cue reported | Check in the simulation |
|---|---|---|
| [World Travelaholic, Hampden, Baltimore, 00:30](https://www.youtube.com/watch?v=h1zpXrCAbh0&t=30s) and [01:30](https://www.youtube.com/watch?v=h1zpXrCAbh0&t=90s) | Individual steps, rails, downspouts, window air conditioners, overlapping canopy, irregular curb parking in diffuse light | Compare houses on the same street. Inspect a damaged entry, a vacant home, a shop, and the contact of each tire on a grade. |
| [My life in America, Dilworth, Charlotte, 08:34](https://www.youtube.com/watch?v=2nlNP7vBDvs&t=514s), [13:50](https://www.youtube.com/watch?v=2nlNP7vBDvs&t=830s) and [23:44](https://www.youtube.com/watch?v=2nlNP7vBDvs&t=1424s) | Broad gables, chimneys, porch decoration and lawns, gaps and shadows under mature trees, wider parking intervals and sharper reflections in sun | Check the skyline for spurious roof seams. Look for horizontal sheets of leaves. Move around a parked car to check that the glass and metal highlights respond to the view. |
| [Cityscapes examples, GPS and motion recording](https://www.cityscapes-dataset.com/examples/#videos), approximately 00:16, 00:27 and 00:38 | A more open residential street, parked rows beside storefronts and pedestrians crossing | Compare local variation along a street, pedestrian destinations and the transition from curb to front door. The annotated overlay obscures part of the image. |

No footage, textures, logos or real licence plates from these sources ship with the game. Street parking follows the width of the generated roads. These narrow streets can accommodate one row of parked cars. The two-sided rows in the Baltimore footage would leave insufficient space here.

## What the camera caught

The review used a 1280 × 720 viewport in the actual suburb 7 game scene with its HUD hidden. The terrain, vegetation, buildings, residents and vehicles came from the running simulation. The sunlit street and the parked car use the same seed throughout. People, exposure and wind can change between captures.

### Lighting at the curb

These three Low captures use an identical camera. Direct light is the directional light's energy setting in Godot. It is useful for comparing the lighting model across conditions, without implying lux measurements from video.

| [Sun through leaves](../screenshots/neighbourhood/street.jpg) | [Overcast](../screenshots/neighbourhood/street_overcast.jpg) | [Dusk](../screenshots/neighbourhood/street_dusk.jpg) |
|---|---|---|
| ![Morning, broken shadow](../screenshots/neighbourhood/street.jpg) | ![Soft morning light](../screenshots/neighbourhood/street_overcast.jpg) | ![Warm light at dusk](../screenshots/neighbourhood/street_dusk.jpg) |
| 10:30, direct light 2.29 | 10:30, direct light 0.14 | 19:45, direct light 0.28 |

Direct sunlight fell by 94% in the overcast view. The hard shadow on the hood disappeared and the windshield picked up a neutral sky. The broken canopy pattern on the road and the hood in the [closer sunlit view](../screenshots/neighbourhood/parked.jpg) resembles the tree shade in the Charlotte drive. The Baltimore footage also shows wet pavement and closer parking. This test isolates cloud cover and does not duplicate those conditions.

### Street-level activity

| [Café in sunlight](../screenshots/neighbourhood/cafe-street.jpg) | [Market in the shade](../screenshots/neighbourhood/market-street.jpg) |
|---|---|
| ![Timber siding and café entrance](../screenshots/neighbourhood/cafe-street.jpg) | ![Resident visible through a market window](../screenshots/neighbourhood/market-street.jpg) |

These Low captures show two open businesses. Someone is visible behind the market window. At the café the siding continues under the eaves. An earlier capture showed strips of white plaster across these boards, which led to the wall test below.

### Iterations

| Issue | Check and correction |
|---|---|
| Interior plaster striped the outside of the café | The shelter check landed under the overhang on some wall angles. Moving the sample from 0.60 to 1.05 m from the wall clears both the eave and the shelter grid's rounding error. Across 32 rotations of a test house, 1,764 incorrect exterior samples fell to zero. All 5,184 interior samples retained their plaster. |
| Sedans looked suspended on hills | Sample the road under all four tire centres and fit a rigid chassis to the longitudinal and lateral slopes. At the actual lower tread edges, median distance from the road dropped from 24.54 mm to 3.70 mm across 120 tires. |
| A curb turned through the front of a car | The bend near spawn turns nearly 70° in three metres. A curb vertex was inside the body and 34 cm above the street. Joining the offsets at the bend and using the road triangles for height gave 24.46 cm minimum body clearance without moving the car. |
| A black line divided each windshield | Both halves now meet at the same midpoint on the glass texture. A second close-up caught headrests projected onto side windows and lenses passing through the fenders. The front glass now has its own projection and all four lenses follow the body corners. |
| Wheel spokes formed a flat star and mirrors were boxes | Compare the [earlier wheels in the lighting test](../screenshots/neighbourhood/parked.jpg) with the [revised sedan](../screenshots/neighbourhood/laptop-car.jpg). Each close wheel now has a dished face with a hub, bolt recesses and paired spokes. These details are shaded on the face. Each mirror has an inset lens and a tapered housing. The three models use 40–56 fewer triangles apiece. |
| Tree crowns read as stacked plates | Rotate each spray off the world axes and check taper against the leaf area each fork carries. Across 20 broadleaf models, 17.7% of the sampled planes are now within 15° of horizontal or vertical, down from 94.5%. The compact index buffers skip faces already hidden by the shader. |
| Cloud edges formed lines and then a diagonal grid | Compute the real half-resolution sampling grid, limit static jitter, and place coarse cloud samples at consistent distances from the eye. The last change also avoids projecting flat height slices into horizontal streaks. |
| Isolated bright pixels broke up shadows under trees | For the lowest two filter settings, including Low and Laptop, use filtered depth comparisons. This removes a sparse search for shadow casters. The footprint still widens under cloud. Higher filters retain the variable penumbra from the apparent angular size of the sun. |

See [measurements and sampling regions](../../BENCHMARKS.md). Numbers describe a specific build, seed and camera. A lower error or fewer triangles cannot establish that a scene is photorealistic.

### Isolated model checks

![Hatchback, sedan and crossover under neutral inspection lighting](../screenshots/neighbourhood/vehicles.jpg)

These are separate diagnostic renders under simple lighting. The café and office use the same wall and door layout to make changes in the blinds, canopy, signage and window fittings easier to see.

| [Rental](../screenshots/neighbourhood/rental.jpg) | [Abandoned house](../screenshots/neighbourhood/boarded.jpg) |
|---|---|
| ![Rental exterior](../screenshots/neighbourhood/rental.jpg) | ![Boarded windows](../screenshots/neighbourhood/boarded.jpg) |
| ![Café](../screenshots/neighbourhood/cafe.jpg) | ![Office](../screenshots/neighbourhood/office.jpg) |

## What changes during the day

The core assigns local jobs and school places, with off-map commuting when local capacity runs out. It uses staggered days off for shop and café staff, weekday appointments and actual seats or standing places. Displaced staff and damaged premises affect visits. Building roles are available independently of current occupancy. A dark home can be temporarily empty. A vacant or abandoned building has no assigned household. Commercial uses adapt the existing room layouts.

Of the 57 properties in this scene, 34 are owner homes, 11 are rentals, two are vacant and two are abandoned. Three offices, two shops, a café, a school and a clinic fill the rest. The 30 parked vehicles comprise seven sedans, 16 hatchbacks and seven crossovers. This count and the mix of venues change with the seed and world configuration.

Doors, front steps, glazing, blinds, signage and rooftop details provide exterior clues. High and higher presets add small fittings including window units, planters and desk or table contents at close range. The fittings follow their supporting components through damage. Residents do not interact with individual cosmetic items. Cars are parked with static collision. There is no moving traffic, leasing market, shopping transaction system or multi-day holiday simulation.

## Repeatable checks

After building the core, run the headless checks from the repository root. The IPC contact test compares ground height with the lower tread edge of each loaded wheel. The vegetation tests check coverage, branch shape, orientation, compact submission and recovery of the full geometry after a quality change.

```sh
tools/build_core.sh
(cd core && go test ./settle ./pop -run 'TestParking|TestKerbAtSharpBend|TestRoadMeshTopFaces|TestLocalLife|TestDamagedVenue|TestLegacyCensus' -v)
tools/test_godot.sh parked_car
tools/test_godot.sh vegetation
tools/test_godot.sh world_quality
tools/test_godot.sh shelter
tools/test_godot.sh people
tools/test_godot.sh settings
tools/test_godot.sh test_env
tools/test_godot.sh distant_terrain
tools/test_godot.sh test_pause_menu_ops_while_paused
tools/test_godot.sh native_frametime_walk
```

The optional street and parked cameras in the existing capture tool face the vehicle nearest spawn. Use a fresh temporary home and a windowed Godot build. These are intended for comparisons across quality settings or revisions with the same seed and vehicle layout. For a neighbourhood walk benchmark, use the same display size and transport across runs. An occluded window invalidates frame-time comparisons.

```sh
out="$(mktemp -d)"
HOME="$out" ULTRAREAL_SAVE_ROOT="$out/saves" "$GODOT" --path game --windowed --resolution 800x450 \
  --log-file "$out/capture.log" -s res://devtools/ground_capture.gd -- \
  "$out/shots" suburb:7 street,street_overcast,street_dusk,parked,veg_broadleaf_close laptop </dev/null
tools/bench.sh neighbourhood_walk laptop
```

## Laptop budget

**Settings → Quality preset → Laptop** is available on every platform. On a fresh macOS installation an adapter named Apple M1, Apple M2 or Apple A18 Pro selects it automatically. Other devices keep their existing default. A saved selection takes precedence. MetalFX Temporal is requested on Metal, FSR 2 on other Forward+ drivers, and FSR 1 where temporal reconstruction is unavailable. The default 1600 × 900 window renders 3D at 1200 × 675. Larger viewports target at most 1280 × 720 internal pixels until the 50% scale floor is reached. The UI remains at display resolution.

The preset keeps two shadow splits in a 2048-pixel atlas, restores more foliage than Low, and skips volumetric fog and the screen-space reflection, ambient occlusion and indirect lighting passes. The physical world still runs at 60 Hz. In the [headless walk](../../BENCHMARKS.md#laptop-cpu-check), measured main-thread work at the 99th percentile took 5.22 ms on Laptop and 7.28 ms on High. The most important remaining device checks are sustained frame pacing, temperature and memory pressure on a fanless MacBook. The Linux software Vulkan renderer can validate shaders and geometry. It cannot measure Metal frame times or MetalFX reconstruction quality.

## What still gives the scene away

From the curb, the largest remaining clues are the repeated house shapes, dense rounded masses of leaves in the middle distance and stationary vehicles even during work hours. At close range, the cars share three profiles and their opaque glazing approximates the inside of the cabin. Shadow edges still show grain. Distant relief is a visual approximation with coarse shorelines. The captures used a limited number of rendered frames. The bright front view of the car shows the effect of exposure changing between camera moves. Temporal reconstruction can also differ from continuous play.
