# Damage on walls: before, after and reference

Rows: brick, cream render, blue render, blue timber, bare timber, concrete, stone,
plasterboard, siding, metal sheet, painted trim, furniture wood.
Columns: intact, 25 %, 50 %, 80 % damage. Same wall, camera and light in every
column. Reproduce with `bench/damage_preview.gd` (see its header), which also
writes `score.json`.

| File | What |
|---|---|
| `walls-before.jpg` / `walls-after.jpg` | The twelve finishes at each level |
| `house-before.jpg` / `house-after.jpg` | A struck wall in the game (`devtools/wq_capture.gd`, `suburb:7`, shot `damage`) |
| `ref-brick-wall.jpg` | Reference, resized. [Broken wall, former Songshan Tobacco Factory](https://commons.wikimedia.org/wiki/File:Broken_Wall_of_Former_Songshan_Tobacco_Factory_20160422.jpg), 玄史生, CC0 |
| `ref-render-on-brick.jpg` | Reference, resized. [Exposed red bricks in a damaged plaster wall](https://commons.wikimedia.org/wiki/File:Exposed_red_bricks_in_a_damaged_plaster_wall_inside_an_old_building.jpg), Shixart1985, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/) |

No openly licensed photo of a broken timber or concrete wall has been found
yet, so those two are checked by score and by eye only.

## Score

Share of the wall that became clearly lighter (pale) or darker than the same
intact wall. The gate allows at most 5 % pale at any level, requires every level
to show more than the one below, and at least 15 % changed at 80 % (4 % for metal and
solid wood, which dent or chip).

| Finish | Pale before (25 / 50 / 80 %) | Pale after | Dark after |
|---|---|---|---|
| brick | 0.4 / 5.1 / 10.5 | 0.0 / 0.1 / 0.8 | 1.3 / 11.9 / 48.3 |
| render cream | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 / 0.0 | 0.4 / 6.6 / 41.1 |
| render blue | 0.1 / 0.5 / 0.1 | 0.0 / 0.0 / 0.0 | 0.5 / 6.5 / 36.8 |
| timber blue | 0.0 / 0.1 / 0.0 | 0.0 / 0.0 / 0.1 | 0.8 / 7.8 / 40.8 |
| timber bare | 5.8 / 34.4 / 48.4 | 0.0 / 1.5 / 4.8 | 0.6 / 6.2 / 33.3 |
| concrete | 2.8 / 25.4 / 11.8 | 0.0 / 0.0 / 0.0 | 0.6 / 6.9 / 41.0 |
| stone | 0.0 / 0.0 / 0.0 | 0.0 / 0.1 / 0.1 | 2.1 / 16.4 / 56.3 |
| plasterboard | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 / 0.0 | 0.7 / 7.2 / 41.4 |
| siding | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 / 0.0 | 0.7 / 8.8 / 38.2 |
| metal | 13.5 / 46.9 / 57.9 | 0.0 / 1.3 / 3.0 | 0.0 / 2.6 / 24.0 |
| trim | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 / 0.0 | 0.0 / 0.6 / 9.0 |
| furniture | 25.9 / 54.7 / 82.2 | 0.0 / 0.0 / 4.4 | 0.0 / 0.2 / 2.0 |
Frame time: a wall filling the 1600x900 frame held 60 FPS intact and at 80 %
damage. That is the display's cap, so the exact shader cost is not measured.
