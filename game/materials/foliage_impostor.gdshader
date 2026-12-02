// Tree impostors (see foliage_inc.gdshaderinc): camera-facing quads placed in
// view space by the vertex shader.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx, skip_vertex_transform;
#define FOLIAGE_IMPOSTOR
#include "res://materials/foliage_inc.gdshaderinc"
