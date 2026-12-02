// Tree impostors (see foliage_inc.gdshaderinc).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
#define FOLIAGE_IMPOSTOR
#include "res://materials/foliage_inc.gdshaderinc"
