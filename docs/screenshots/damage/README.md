# Damage on walls: before, after and reference

Rows: brick, cream render, blue render, blue timber, bare timber, concrete.
Columns: intact, 25 %, 50 %, 80 % damage. Same wall, camera and light in every
column. Reproduce with `bench/damage_preview.gd` (see its header), which also
writes `score.json`.

| File | What |
|---|---|
| `walls-before.jpg` / `walls-after.jpg` | The six finishes at each level |
| `house-before.jpg` / `house-after.jpg` | A struck wall in the game (`devtools/wq_capture.gd`, `suburb:7`, shot `damage`) |
| `ref-brick-wall.jpg` | Reference, resized. [Broken wall, former Songshan Tobacco Factory](https://commons.wikimedia.org/wiki/File:Broken_Wall_of_Former_Songshan_Tobacco_Factory_20160422.jpg), 玄史生, CC0 |
| `ref-render-on-brick.jpg` | Reference, resized. [Exposed red bricks in a damaged plaster wall](https://commons.wikimedia.org/wiki/File:Exposed_red_bricks_in_a_damaged_plaster_wall_inside_an_old_building.jpg), Shixart1985, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/) |

No openly licensed photo of a broken timber or concrete wall has been found
yet, so those two are checked by score and by eye only.

## Score

Share of the wall that became clearly lighter (pale) or darker than the same
intact wall. The gate allows at most 5 % pale at any level, requires every level
to show more than the one below, and at least 15 % changed at 80 %.

| Finish | Pale before (25 / 50 / 80 %) | Pale after | Dark after |
|---|---|---|---|
| brick | 0.4 / 5.0 / 10.5 | 0.0 / 0.1 / 0.8 | 1.3 / 11.9 / 48.4 |
| concrete | 2.8 / 25.3 / 11.6 | 0.0 / 0.0 / 0.0 | 0.6 / 6.9 / 41.0 |
| render blue | 0.1 / 0.4 / 0.0 | 0.0 / 0.0 / 0.0 | 0.5 / 6.5 / 36.9 |
| render cream | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 / 0.0 | 0.4 / 6.7 / 41.1 |
| timber bare | 5.8 / 34.4 / 48.4 | 0.0 / 1.5 / 4.8 | 0.6 / 6.2 / 33.3 |
| timber blue | 0.0 / 0.1 / 0.0 | 0.0 / 0.0 / 0.1 | 0.8 / 7.8 / 40.8 |
