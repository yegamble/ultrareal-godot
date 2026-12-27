# Third-party assets

Only CC0 (public domain dedication) third-party assets are shipped. Raw downloads stay outside the repository.

## Adult brow and cheek contour (`assets/people/orbit.gd`)

The [MakeHuman hm08 base mesh](https://raw.githubusercontent.com/makehumancommunity/mpfb2/30c159e4632ce72a6c0c6ec9650987cf432608cc/src/mpfb/data/3dobjs/base.obj)
declares its September 2020 CC0 release in the OBJ header. Checked on 2026-12-26
against [MPFB sections C and D](https://github.com/makehumancommunity/mpfb2/blob/30c159e4632ce72a6c0c6ec9650987cf432608cc/LICENSE.md).
The game uses 336 depth samples derived from the mesh. The build uses Blender alone.

Download the linked file outside the project. From the repository root run

```sh
blender -b --factory-startup -t 2 --python-exit-code 1 --python tools/people/build.py -- /path/to/base.obj game/assets/people/orbit.gd
```

The tool requires source SHA-256 `8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c`.
Blender 4.3.2 on Linux produced SHA-256 `1b73661e2aa18aa9164dae22a214401354842f63da199aec708d8f57c0c2ecde`.

## Vegetation textures (`assets/vegetation/`)

`tools/veg_textures/build.py` downloads the vegetation sources below, checks
their SHA-256 and rebuilds the crops, composites, coverage-preserving mips
and DXT compression byte for byte.

Licence checked on each source page on 2026-12-01 (Leaf Set 001 and Island Tree 01 on 2026-12-02): Poly Haven asset pages state
"CC0 1.0 Universal - public domain dedication, no attribution required"
(https://polyhaven.com/license: "Our assets are all licensed as CC0 ... You can
redistribute them"); ambientCG asset pages state the CC0 licence
(https://ambientcg.com/license: "All ambientCG assets are provided under the
Creative Commons CC0 1.0 Universal License", "You can include the raw files in
your project, for example a video game"). No attribution is required; it is
given here anyway.

| Committed file(s) | Derived from | Source (author) | URL | License |
|---|---|---|---|---|
| `spruce_fronds_albedo.dds`, `spruce_fronds_normal.dds` | 4 fir sprigs cut from the twig diffuse / alpha / normal (GL) maps, 2K | Poly Haven "Fir Tree 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/fir_tree_01 | CC0 |
| `pine_tufts_albedo.dds`, `pine_tufts_normal.dds` | 2 pine sprigs from the twig diffuse / alpha / normal (GL) maps, 2K | Poly Haven "Pine Tree 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/pine_tree_01 | CC0 |
| `oak_leaves_albedo.dds`, `oak_leaves_normal.dds` | 6 scanned oak leaves (Color, Opacity, NormalGL, 2K-JPG) composited into sprays | ambientCG "Leaf Set 016" | https://ambientcg.com/view?id=LeafSet016 | CC0 |
| `birch_leaves_albedo.dds`, `birch_leaves_normal.dds` | 9 scanned leaves (Color, Opacity, NormalGL, 2K-JPG) composited into sprays | ambientCG "Leaf Set 024" | https://ambientcg.com/view?id=LeafSet024 | CC0 |
| `beech_leaves_albedo.dds`, `beech_leaves_normal.dds` | 6 scanned hornbeam/beech-type leaves (Color, Opacity, NormalGL, 2K-JPG) composited into dense leaf clusters (beech, alder, hazel) | ambientCG "Leaf Set 001" | https://ambientcg.com/view?id=LeafSet001 | CC0 |
| `palm_fronds_albedo.dds`, `palm_fronds_normal.dds` | 8 scanned leaves from the leaves diffuse / alpha / normal (GL) maps, 2K, narrowed into pinnate palm-frond leaflets on a drawn rachis, stored at 512 px | Poly Haven "Island Tree 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/island_tree_01 | CC0 |
| `leaf_clusters_albedo.dds`, `leaf_clusters_normal.dds` | four dense rounded leaf clusters at real leaf size composited from the scanned leaves of ambientCG "Leaf Set 016" (oak), "Leaf Set 001" (beech-type), "Leaf Set 024" (birch) and Poly Haven "Island Tree 01" leaves (Rob Tuytel, Rico Cilliers; tropical) | ambientCG, Poly Haven | https://ambientcg.com/view?id=LeafSet016, https://ambientcg.com/view?id=LeafSet001, https://ambientcg.com/view?id=LeafSet024, https://polyhaven.com/a/island_tree_01 | CC0 |
| `oak_bark_albedo.dds`, `oak_bark_normal.dds` | diffuse + normal (GL), 2K, downsampled to 512 x 1024 (1 m x 2 m) | Poly Haven "Jolcham Oak Bark 01" (Charlotte Baglioni) | https://polyhaven.com/a/jolcham_oak_bark_01 | CC0 |
| `pine_bark_albedo.dds`, `pine_bark_normal.dds` | diffuse + normal (GL), 2K, downsampled to 1024 x 1024 (2 m x 2 m) | Poly Haven "Pine Bark" (Dimitrios Savva) | https://polyhaven.com/a/pine_bark | CC0 |
| `atlases.json` | sprite outlines, sizes and coverage computed by the tool | project code | `tools/veg_textures/build.py` | project code |

## Ground cover and ground textures (`assets/ground/`)

Derived by `tools/veg_textures/build_ground.py` (same pipeline: pinned URLs
and SHA-256, crops, composites, coverage-preserving alpha mips, DXT DDS).
Licence checked on each source page on 2026-12-02: every Poly Haven page
below states "CC0 1.0 Universal - public domain dedication"; both ambientCG
pages state the "CC0 license".

| Committed file(s) | Derived from | Source (author) | URL | License |
|---|---|---|---|---|
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cells 0-5: four (of five) rendered grass clumps from the diffuse / dry diffuse / alpha maps (2K) | Poly Haven "Grass Medium 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/grass_medium_01 | CC0 |
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cell 4: six scanned ox-eye daisy heads (Color, Opacity, 2K-JPG) on drawn stems | ambientCG "Flower Set 001" | https://ambientcg.com/view?id=FlowerSet001 | CC0 |
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cells 5-6: two dandelion flower heads (diffuse / alpha, 2K) | Poly Haven "Dandelion 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/dandelion_01 | CC0 |
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cells 5-6: three lesser celandine flowers (diffuse / alpha, 2K) | Poly Haven "Celandine 01" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/celandine_01 | CC0 |
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cell 6: three wood-sorrel trefoils (diffuse / alpha, 2K) | Poly Haven "Shrub Sorrel 01" (Rico Cilliers) | https://polyhaven.com/a/shrub_sorrel_01 | CC0 |
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` | cell 7: five fern fronds (diffuse / alpha, 2K) composited into a fern | Poly Haven "Fern 02" (Rob Tuytel, Rico Cilliers) | https://polyhaven.com/a/fern_02 | CC0 |
| `meadow_ground_albedo.dds` | Color (2K-JPG), downsampled to 1024 px (1.4 m tile) | ambientCG "Grass 004" | https://ambientcg.com/view?id=Grass004 | CC0 |
| `leaf_litter_albedo.dds`, `leaf_litter_normal.dds` | diffuse + normal (GL), 2K, downsampled to 1024 px (3 m tile) | Poly Haven "Forest Leaves 02" (Rob Tuytel) | https://polyhaven.com/a/forest_leaves_02 | CC0 |
| `needle_litter_albedo.dds`, `needle_litter_normal.dds` | diffuse + normal (GL), 2K, downsampled to 1024 px (1.5 m tile) | Poly Haven "Forest Leaves 04" (Rob Tuytel) | https://polyhaven.com/a/forest_leaves_04 | CC0 |
| `ground.json` | cell boxes, card outline, tile sizes and mean colours computed by the tool | project code | `tools/veg_textures/build_ground.py` | project code |

## Everything else

| What | Source | License |
|---|---|---|
| Noise / detail / normal textures | generated at runtime (`materials/noise_lib.gd`, Godot `FastNoiseLite`) | project code |
| Grass-blade card texture (the library's grass tuft species; the drawn ground cover uses `assets/ground/`) | painted at runtime (`vegetation/vegetation_textures.gd`) | project code |
| Tree, bush and grass meshes, impostors | generated at runtime (`vegetation/vegetation_mesh_gen.gd`), impostors rendered at startup | project code |
| Sky, clouds, stars, moon | shader (`env/sky.gdshader`) | project code |
| `icon.svg` | hand-written SVG in this repo | project code |
| UI font | Godot's built-in default font (part of the engine) and the OS monospace font via `SystemFont` | engine / OS |

Before committing any new asset, record it here with its source URL and
licence (CC0 or similarly permissive only).
