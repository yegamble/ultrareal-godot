# Third-party assets

None. The presentation layer ships no downloaded textures, models, sounds or
fonts:

| What | Source | License |
|---|---|---|
| Noise / detail / normal textures | generated at runtime (`materials/noise_lib.gd`, Godot `FastNoiseLite`) | project code |
| Leaf, needle and grass-blade card textures | painted at runtime (`vegetation/vegetation_textures.gd`) | project code |
| Tree, bush and grass meshes, impostors | generated at runtime (`vegetation/vegetation_mesh_gen.gd`), impostors rendered at startup | project code |
| Sky, clouds, stars, moon | shader (`env/sky.gdshader`) | project code |
| `icon.svg` | hand-written SVG in this repo | project code |
| UI font | Godot's built-in default font (part of the engine) and the OS monospace font via `SystemFont` | engine / OS |

If an asset is ever added, record it here with its source URL and license
(CC0 or similarly permissive only) before committing it.
