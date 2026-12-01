# Environment findings from verification-2 (3, 8, 11)

Scope: findings 3 (hard shadows under overcast), 8 (weather sliders look
dead) and 11 (wind direction mismatch) of `docs/reports/verification-2.md`.
The night lighting from `docs/reports/game-stability.md` §8 (night ambient
floor) is untouched.

## 1. Overcast light (finding 3)

**Cause.** `Astro.light_state` scaled the sun by `1 - 0.85 n^1.6`, so at full
cover the direct beam kept 15 % of its clear-sky energy (0.33-0.41 in the
verifier's scenes). Shadows stayed at full opacity, and auto exposure brought
the dimmed sun back up to full contrast: crisp tree and pole shadows under a
grey sky.

**Fix.** `game/env/astro.gd` now uses the Kasten & Czeplak (1980) cloud
relations:

- global irradiance `G/G_clear = 1 - 0.75 n^3.4` (a quarter at full overcast)
- diffuse share `D/G = 0.3 + 0.7 n^2`
- direct beam `B/B_clear = (G/G_clear)(1 - D/G)/0.7 = (1 - 0.75 n^3.4)(1 - n^2)`:
  1.0 clear, 0.70 at half cover, 0.23 at 0.8, 0 at full overcast.

The sun and the moon both use the direct factor, so an overcast night casts no
moon shadows either. `game/env/env_system.gd` widens the sun's effective
source from the 0.53 deg disc to 3 deg as cover goes from 0.2 to 0.9 (the
aureole of forward-scattered light around the sun in thin and broken cloud),
so the remaining shadows soften through partial cloud. The sky ambient carries
the overcast scene. The ambient settings are unchanged. When cover is zero the
light state is unchanged (the new test checks the clear-sky energy formula),
and the night ambient floor is untouched.

The cover factor changes smoothly, with no step larger than 15 % of the clear
beam per 0.05 of cover (tested).

**Evidence.** Windowed captures (Metal, suburb seed 7, day 172, 11:00, same
camera; the cloud set through the core's per-quantity override with rain,
snow and fog 0 and humidity 0.6). They were made with
`Godot --path game -s res://devtools/wq_capture.gd -- <out> suburb:7 cover`
(the new `cover` shot set) and are in `docs/screenshots/env-findings/`:

| cover | before | after |
|---|---|---|
| 0.0 | (identical) | `cover-000-after.jpg`: hard sun shadows, as before |
| 0.5 | `cover-050-before.jpg` | `cover-050-after.jpg`: shadows still there, slightly softer and lighter |
| 1.0 | `cover-100-before.jpg`: crisp pole and tree shadows on the road | `cover-100-after.jpg`: no directional shadows, flat diffuse light |

Linear luminance of the lower 40 % of the frame (after auto exposure):
clear 0.270 before and after; full cover 0.178 before and 0.105 after. The
overcast ground is darker than the clear ground but readable. The overcast sky
is about 4x brighter than the ground, which is plausible for ground albedo
around 0.2 under a uniform sky.

A fixed-exposure calibration run (not committed) showed that the game's sky
ambient is only about 2 % of the clear-day ground illuminance, against roughly
30 % diffuse in the real atmosphere. In absolute terms the full-overcast scene
therefore gets about 3 % of the clear-day light where reality gives about
25 %. Auto exposure makes up the difference in the captures. Raising the
overcast sky radiance to match would change the cloud look in
`sky.gdshader`, which is outside this fix.

**Tests.** `test_env:test_light_state_overcast_is_diffuse`, and
`test_env:test_env_system_overcast_softens_and_removes_sun_shadows`. Both
fail on the old code: the overcast beam was 0.15 of clear, and the angular
size never changed.

## 2. Weather sliders (finding 8)

**Cause.** The core blends overrides in over 90 sim seconds, by design
(`env.TestQuantityOverridesBlendAtBoundedRate`). `EnvPanel._process`
overwrote every unfocused slider with the live value four times a second, so
the requested target vanished at once.

**Fix (client only; the core blend is kept).** In `game/ui/env_panel.gd`:

- Each settable weather slider remembers the player's target and holds it.
- A new "live" column shows the current value. While the weather is still
  blending it reads `→ 0.49` in the accent colour, and `= …` once the target
  is reached. Wind speed and direction get a tolerance for gusts.
- "Auto" releases every target, and the sliders follow the live weather again.
- No slider is overwritten while it is being dragged. This uses Slider
  `drag_started` / `drag_ended` and also covers time of day and day of year.
- A note under the grid explains the blend.

The local `EnvDriver` now keeps per-quantity overrides on top of a preset
picked later, as the core does (`docs/PROTOCOL.md`), so the held target is
true there too.

I kept the core's blend rate. 90 sim s is already fast for weather, and a
jump would pop sky and lighting. The blend is deterministic and saved
(`TestQuantityPersistence`). Now that the player can see the blend, the input
no longer looks ignored.

**Evidence.** Windowed capture on the native core: cloud target set to 0.90.
After about 200 frames the slider still read 0.90 and the live column read
`→ 0.49`. The wind target was "from 270", the live column read `= 268`, and
the HUD said "from 268°".

**Tests.** `test_controls_live:test_env_panel_holds_the_target_while_weather_blends`
covers the target being held, the live label, the reached mark, Auto releasing,
and no overwrite during a drag. Against the old panel it fails: the slider snaps
back to 0.30.

## 3. Wind direction (finding 11)

**Cause.** The panel showed `atan2(x, -z)` (the direction the wind blows
toward, the protocol's `wind_dir_deg`). The HUD showed the meteorological
"from" bearing.

**Fix.** Players now see the meteorological convention everywhere.
`EnvState.wind_from_deg(wind)` is the single helper, used by both the HUD and
the panel. The panel row is labelled "Wind from (°)" and has a tooltip. On
send, the panel converts to the protocol's "toward" (`EnvState.toward_deg_from`).
The core, `EnvState.wind` and the EnvControl `wind_dir_deg` keep their
definition (toward), so saves and the wire format are unchanged.

**Consumers checked against the core's definition** (wind = air velocity):

- Rain and snow velocity add `ur_wind`: they move downwind.
- Foliage bends along `ur_wind`, and its gust noise is sampled at
  `p - offset`: it moves downwind.
- Water waves travel along `ur_wind`.
- Audio uses only the wind speed.
- **Clouds and their ground shadows were wrong.** `sky.gdshader` and
  `weather_inc.gdshaderinc` sampled at `p + ur_wind_offset`, so cloud features
  drifted upwind. Both now sample at `p - offset` and stay in step with each
  other.

**Tests.** `test_controls_live:test_wind_direction_one_convention` covers:

- The HUD and the panel agree for two wind vectors.
- "From 270" is sent as `wind_dir_deg` 90.
- The local driver then blows toward +X.
- A source check that the precipitation, sky, cloud-shadow and foliage shaders
  advect downwind.

It fails against the old panel, HUD and sky shader.
`test_env_panel_core_every_control_sends_the_right_bytes` now expects the
converted wind direction.

## Not verified

- No windowed capture of the rain and snow presets with the fix; the cover
  series used a dry cloud override. The light depends only on cloud cover, so
  the presets should match the full-cover capture, but this was not seen.
- Cloud drift direction was not observed on screen. It is checked from the
  shader source only.
- Look on a calibrated display; low-sun overcast; overcast at night.
- Performance cost of the wider sun angle (PCSS blur radius); no numbers
  taken (the machine is shared).
- The panel was seen on one resolution (1280x720 capture).
