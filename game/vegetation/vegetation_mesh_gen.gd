class_name VegetationMeshGen
extends RefCounted
## Procedural vegetation meshes (generated at runtime, deterministic per
## species, variant and seed).
##
## Trees and shrubs come from ONE parametric skeleton generator in the spirit
## of Weber & Penn (1995): a trunk (or several stems), recursive branch levels
## (primaries, secondaries) whose count, angles, curvature, droop and taper are
## per-species parameters, and a crown envelope (shape function of the height
## in the crown, times a per-variant one-sided asymmetry) that prunes the
## limbs so the crown has the species' outline. Foliage cards (photo-scanned
## atlas sprites at real size, VegetationAssets) are attached by a per-habit
## rule (conifer limbs with hanging branchlets, pine shoot tufts, broadleaf
## spray clumps, palm fronds). Every species has [constant VARIANTS] shape
## variants built from (species, variant): the variant changes the crown
## radius, asymmetry, lean, droop, branch counts and, for conifers, the crown
## base (open-grown vs closed-forest).
##
## Full crowns: cards are spent on the crown shell (inner cards are thinned),
## and an opaque dark "crown core" (a low-poly lathe hull at a fraction of the
## measured envelope, or small blobs inside each foliage clump) fills what
## would otherwise be see-through gaps onto limbs and sky. Vertex AO is the
## depth in the crown (radial and from above, measured on the generated
## envelope), so crowns have a dark interior and a lit shell.
##
## Each LOD is built from the one skeleton, so LOD0 and LOD1 share their shape.
## [method build] returns {"bark": MeshAccum, "leaves": MeshAccum, "core":
## MeshAccum (the crown core, drawn first in the merged mesh), "height",
## "trunk_radius", "trunk_height", "crown_c", "crown_r", "cards", "card_min",
## "card_max", "atlas"}; both accumulators carry tangents and UV2 (UV2.x =
## part + 4 * variant: part 0 bark, 1 foliage card, 2 crown core).

const KIND_BROADLEAF: int = 0
const KIND_CONIFER: int = 1
const KIND_BUSH: int = 2
const KIND_GRASS: int = 3
## Card types (skeleton cards[6]): a whole-branch sprite or a twig sprite.
const CARD_BRANCH: int = 0
const CARD_TWIG: int = 1
## A large quad of a dense leaf-cluster cell (clustered crowns, `quads` > 0).
const CARD_CLUSTER: int = 2
## Mesh parts (UV2.x modulo 4).
const PART_BARK: int = 0
const PART_LEAF: int = 1
const PART_CORE: int = 2
## Shape variants per species (chosen per instance by VegetationSystem).
const VARIANTS: int = 4
## Diagnosis (bench/scenario_run.gd "-crowns" toggle): an earlier generation
## of the broadleaf forms, so generations can be compared in one process:
## 1 = main 2b85abd (shell cards and a core per cluster), 2 = main 02bea1f
## (lathe-hull crowns, no clusters, birch atlas for hazel, the old palm),
## 3 = main 13ceae0 (leaf-cluster quads shaded per mass; on this branch's
## atlas). 0 (the game, always): leaf-cluster quads shaded by the crown.
static var legacy: int = 0
## Every tree / shrub form (VegetationLibrary maps the core's species onto these).
const FORMS: PackedStringArray = ["oak", "beech", "birch", "alder", "spruce", "pine", "tropical", "palm", "hazel", "juniper", "willow", "tropical_shrub"]

## Crown envelope shapes (radius factor of the height t in the crown, 0..1).
const SHAPE_CONICAL: int = 0
const SHAPE_SPHERICAL: int = 1
const SHAPE_HEMISPHERICAL: int = 2
const SHAPE_CYLINDRICAL: int = 3
const SHAPE_TAPERED: int = 4
const SHAPE_FLAME: int = 5
const SHAPE_INVERSE: int = 6
const SHAPE_TEND_FLAME: int = 7
const SHAPE_OVOID: int = 8


static func shape_ratio(shape: int, t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	match shape:
		SHAPE_CONICAL: return 0.08 + 0.92 * pow(1.0 - t, 0.9)
		SHAPE_SPHERICAL: return 0.25 + 0.75 * sin(PI * t)
		SHAPE_HEMISPHERICAL: return 0.3 + 0.7 * sin(PI * 0.5 * minf(t * 1.25, 1.0)) * (1.0 if t < 0.8 else (1.0 - t) * 5.0 * 0.6 + 0.4)
		SHAPE_CYLINDRICAL: return 1.0
		SHAPE_TAPERED: return 0.5 + 0.5 * (1.0 - t)
		SHAPE_FLAME: return 0.15 + 0.85 * (t / 0.7 if t <= 0.7 else (1.0 - t) / 0.3)
		SHAPE_INVERSE: return 0.25 + 0.75 * t
		SHAPE_TEND_FLAME: return 0.5 + 0.5 * (t / 0.7 if t <= 0.7 else (1.0 - t) / 0.3)
		SHAPE_OVOID: return 0.2 + 0.8 * sin(PI * pow(t, 0.7))
	return 1.0


const _DEFAULTS: Dictionary = {
	"habit": "tree", "lean": 0.3, "taper": 0.88, "leader": 0.95, "trunk_segs": 9, "flare": 0.45,
	"crown_base": 0.3, "crown_base_closed": -1.0, "shape": SHAPE_SPHERICAL, "asym": 0.25,
	"l1_mode": "spiral", "l1_n": 12, "whorl_dz": 0.9, "per_whorl": 5, "l1_top": 0.9,
	"l1_pitch": Vector2(30.0, 60.0), "l1_droop": 0.2, "l1_curl": 0.1, "l1_segs": 4, "l1_rb": 0.6, "l1_reach": Vector2(0.85, 1.1),
	"l2_per_m": 1.2, "l2_spread": 45.0, "l2_up": 0.2, "l2_len": 0.5, "l2_droop": 0.25, "l2_u0": 0.25,
	"foliage": "spray", "hang": 0.0, "branch_per_l2": 1, "twig_per_l2": 2, "tip_twigs": 2, "branch_per_l1": 2,
	"frond_step": 1.6, "hang_frac": 0.4, "inner_keep": 0.45, "inner_rel": 0.6,
	"core": 0.0, "core_ao": Vector2(0.45, 0.68), "shell_face": 0.55, "limb_tubes": true,
	"shell_cards": 0, "shell_depth": Vector2(0.78, 1.0), "shell_len": 1.0, "shell_branch": 0.6, "clump_r": 0.0,
	"lod1_every": 5, "lod1_scale": 1.9, "lod1_branch_every": 3, "lod1_branch_scale": 1.45, "lod1_limbs": true,
	"crown_w": 0.7, "limb_sides": 4, "stems": 1, "stem_spread": 0.4, "evergreen": false,
	"lobes": 0, "lobe_amp": 0.3,
	# Clustered crowns (_tree_clustered): foliage masses ("clusters", their
	# radius as a fraction of the crown radius, spacing factor, vertical
	# squash, share on the crown's outer layer), the trunk's fork height
	# (fraction of the height; 0 = excurrent, the stem runs to the top and
	# carries lateral limbs), scaffold limbs at the fork, lateral limbs'
	# ascent (degrees) and bow (+ arch up, - sag).
	"clusters": 0, "cluster_r": 0.3, "cluster_gap": 0.8, "cluster_flat": 0.8, "outer": 0.7,
	"fan_fold": 0.18, # Six-vertex cards fold across their longest fan diagonal.
	"far_fork_radius": 0.09, # Min. base radius for the crossed LOD1 supports.
	"under_share": 0.3, "v3": false, "mass_spread": Vector2(0.5, 1.35), "bend": 0.16, "crown_n": 0.72, "inner_rings": 2, "inner_dirs": 6, "quads": 0, "twig_min": 2, "limb_segs": 4, "shell_rings": 6, "shell_dirs": 9, "lod1_inner_thin": false, "inner_scale": 1.3, "leaf_scale_max": 2.0, "quad_size": 1.05, "cluster_cell": 0, "cover_cap": 0.0, "bare_limb": 0.35, "cover_min_len": 4.0, "lat_r_min": 0.03, "core_lod1": 1.5, "cluster_core_ao": Vector2(0.2, 0.4), "fork": 0.0, "scaffolds": 3, "scaffold_len": 0.7, "lat_pitch": Vector2(15.0, 45.0), "lat_bow": 0.1, "twigs_per_m": 1.5,
}


## Per-species parameters (merged over [constant _DEFAULTS]). Heights are the
## core species' nominal heights (core/veg species.go) so a nominal instance
## is drawn at scale 1 and its cards keep their real size.
static func form(name: String) -> Dictionary:
	var p: Dictionary = {}
	match name:
		"oak":
			# Broad, heavy-limbed, rounded; low crown base, few thick sinuous limbs
			# spreading near horizontal low down; clumpy foliage.
			p = {"lobes": 8, "lobe_amp": 0.26, "shell_cards": 340, "core": 0.7, "clump_r": 0.36, "lod1_every": 6, "lod1_branch_every": 4, "lod1_branch_scale": 1.6, "shell_depth": Vector2(0.7, 1.0), "crown_r": 8.6, "crown_base": 0.28, "shell_len": 1.25, "atlas": "oak_leaves", "bark": "oak_bark", "height": 22.0, "r0": 0.42, "leader": 0.62, "lean": 0.45, "shape": SHAPE_SPHERICAL, "asym": 0.3, "l1_n": 10, "l1_top": 0.95, "l1_pitch": Vector2(14.0, 58.0), "l1_droop": 0.12,
				"l1_curl": 0.22, "l1_segs": 5, "l1_rb": 0.72, "l2_per_m": 0.95, "l2_spread": 55.0, "l2_up": 0.3, "l2_len": 0.5, "l2_droop": 0.15,
				"card_len": Vector2(0.8, 1.05), "branch_len": Vector2(1.9, 2.6), "branch_per_l2": 1, "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1,
				"lod1_scale": 1.9, "crown_w": 0.72}
			# Clustered crown: an open-grown oak forks low into heavy limbs.
			if legacy != 2:
				p.merge({"clusters": 16, "cluster_r": 0.28, "cluster_gap": 0.74, "cluster_flat": 0.75, "outer": 0.85, "fork": 0.3, "scaffolds": 4,
					"crown_base": 0.17, "crown_r": 10.5, "core": 0.52, "shell_cards": 500, "shell_branch": 0.5, "shell_len": 1.25, "shell_depth": Vector2(0.82, 1.0),
					"lat_pitch": Vector2(4.0, 28.0), "lat_bow": 0.06,
					"lod1_every": 7, "lod1_branch_every": 5, "lod1_scale": 1.8, "lod1_branch_scale": 1.5}, true)
			if legacy == 0 or legacy == 3:
				# Leaf-cluster quads (no cores): more, smaller masses, limbs covered.
				p.merge({"quads": 5, "atlas": "leaf_clusters", "core": 0.0, "twig_min": 1, "twigs_per_m": 0.4, "limb_segs": 3, "clusters": 30, "cluster_r": 0.115, "cluster_gap": 0.45, "outer": 0.3, "cluster_cell": 0, "quad_size": 1.25, "cover_cap": 0.2, "bare_limb": 0.4, "lat_r_min": 0.055}, true)
			if legacy == 0:
				# Shaded by the crown, bent and varied quads, real-size leaves, a filled interior.
				p.merge({"v3": true, "leaf_scale_max": 1.3, "lod1_inner_thin": true, "cover_cap": 0.45, "bare_limb": 0.3, "cover_min_len": 3.0}, true)
		"beech":
			# Tall smooth grey bole, dense ovoid crown of ascending limbs; foliage
			# in flat, horizontal layered sprays.
			p = {"lobes": 9, "lobe_amp": 0.32, "shell_cards": 370, "core": 0.76, "lod1_branch_every": 5, "lod1_branch_scale": 1.7, "shell_branch": 0.85, "clump_r": 0.32, "crown_r": 7.0, "shell_depth": Vector2(0.7, 1.0), "shell_len": 1.25, "atlas": "birch_leaves", "bark": "oak_bark", "height": 28.0, "r0": 0.36, "leader": 0.85, "lean": 0.2, "crown_base": 0.36,
				"shape": SHAPE_OVOID, "asym": 0.2, "l1_n": 13, "l1_top": 0.93, "l1_pitch": Vector2(35.0, 68.0), "l1_droop": 0.1, "l1_curl": 0.05,
				"l1_segs": 4, "l1_rb": 0.55, "l2_per_m": 1.1, "l2_spread": 60.0, "l2_up": 0.05, "l2_len": 0.45, "l2_droop": 0.25,
				"card_len": Vector2(0.75, 1.0), "branch_len": Vector2(2.0, 2.5), "branch_per_l2": 1, "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1,
				"face_up": 0.8, "lod1_every": 5, "lod1_scale": 1.9, "crown_w": 0.72}
			# Clustered: a tall bole forking into ascending limbs; many flat,
			# layered masses of dense beech-type leaves.
			if legacy != 2:
				p.merge({"clusters": 19, "cluster_r": 0.26, "cluster_gap": 0.76, "cluster_flat": 0.62, "outer": 0.82, "fork": 0.42, "scaffolds": 5, "scaffold_len": 0.72,
					"crown_base": 0.24, "crown_r": 8.2, "core": 0.52, "shell_cards": 520, "shell_branch": 0.5, "shell_len": 1.25, "shell_depth": Vector2(0.82, 1.0),
					"atlas": "beech_leaves", "face_up": 0.6, "lat_pitch": Vector2(10.0, 40.0), "lat_bow": 0.06,
					"lod1_every": 7, "lod1_branch_every": 5, "lod1_scale": 1.8, "lod1_branch_scale": 1.5}, true)
			if legacy == 0 or legacy == 3:
				# Leaf-cluster quads (no cores): more, smaller masses, limbs covered.
				p.merge({"quads": 5, "atlas": "leaf_clusters", "core": 0.0, "twig_min": 1, "twigs_per_m": 0.4, "limb_segs": 3, "clusters": 24, "cluster_r": 0.15, "cluster_gap": 0.45, "outer": 0.3, "cluster_cell": 1, "quad_size": 1.3, "cover_cap": 0.2, "bare_limb": 0.4, "lat_r_min": 0.055}, true)
			if legacy == 0:
				# Shaded by the crown, bent and varied quads, real-size leaves, a filled interior.
				p.merge({"v3": true, "leaf_scale_max": 1.3, "lod1_inner_thin": true}, true)
		"birch":
			# Slender white stem to the top, narrow open crown of ascending limbs
			# arching over at the ends, fine pendulous twigs (hanging sprays).
			p = {"lobes": 7, "lobe_amp": 0.3, "shell_cards": 270, "core": 0.6, "lod1_limbs": false, "l1_rb": 0.3, "lod1_branch_every": 4, "lod1_branch_scale": 1.6, "crown_r": 3.9, "shell_depth": Vector2(0.65, 1.0), "shell_len": 1.2, "atlas": "birch_leaves", "bark": "oak_bark", "height": 18.0, "r0": 0.2, "leader": 0.97, "lean": 0.4, "crown_base": 0.3,
				"shape": SHAPE_TEND_FLAME, "asym": 0.3, "l1_n": 18, "l1_top": 0.92, "l1_pitch": Vector2(40.0, 66.0), "l1_droop": 0.65,
				"l1_curl": 0.0, "l1_segs": 4, "l2_per_m": 1.0, "l2_spread": 40.0, "l2_up": -0.3, "l2_len": 0.55, "l2_droop": 0.9,
				"hang": 0.7, "card_len": Vector2(0.6, 0.8), "branch_len": Vector2(1.6, 2.1), "branch_per_l2": 1, "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1,
				"lod1_every": 5, "lod1_scale": 1.9, "crown_w": 0.65}
			# Clustered: limbs rise from the white stem and arch over; small
			# masses of hanging sprays.
			if legacy != 2:
				p.merge({"clusters": 16, "cluster_r": 0.31, "cluster_gap": 0.78, "cluster_flat": 0.95, "outer": 0.8, "crown_base": 0.32, "crown_r": 4.4, "core": 0.48,
					"shell_cards": 580, "shell_branch": 0.45, "shell_len": 1.25, "shell_depth": Vector2(0.82, 1.0), "lat_pitch": Vector2(40.0, 65.0), "lat_bow": 0.14,
					"lod1_every": 7, "lod1_branch_every": 5, "lod1_scale": 1.8, "lod1_branch_scale": 1.5}, true)
			if legacy == 0 or legacy == 3:
				# Leaf-cluster quads (no cores): more, smaller masses, limbs covered.
				p.merge({"quads": 5, "atlas": "leaf_clusters", "core": 0.0, "twig_min": 1, "twigs_per_m": 0.4, "limb_segs": 3, "clusters": 14, "cluster_r": 0.2, "cluster_gap": 0.48, "outer": 0.4, "cluster_cell": 2, "cover_cap": 0.2, "bare_limb": 0.4, "lat_r_min": 0.055}, true)
			if legacy == 0:
				# Shaded by the crown, bent and varied quads, real-size leaves, a filled interior.
				p.merge({"v3": true, "leaf_scale_max": 1.3, "lod1_inner_thin": true}, true)
		"alder":
			# Single straight stem to the top (excurrent), narrow conical-ovoid
			# crown of many short, near-horizontal limbs; dark dense foliage.
			p = {"lobes": 8, "lobe_amp": 0.3, "shell_cards": 340, "core": 0.76, "lod1_branch_every": 5, "lod1_branch_scale": 1.7, "shell_branch": 0.85, "clump_r": 0.3, "lod1_every": 6, "lod1_limbs": false, "crown_r": 4.6, "shell_depth": Vector2(0.7, 1.0), "shell_len": 1.2, "atlas": "birch_leaves", "bark": "oak_bark", "height": 20.0, "r0": 0.3, "leader": 0.97, "lean": 0.15, "crown_base": 0.22,
				"shape": SHAPE_TEND_FLAME, "asym": 0.2, "l1_n": 22, "l1_top": 0.94, "l1_pitch": Vector2(10.0, 50.0), "l1_droop": 0.2,
				"l1_curl": 0.1, "l1_segs": 3, "l1_rb": 0.45, "l2_per_m": 1.1, "l2_spread": 50.0, "l2_up": 0.15, "l2_len": 0.5, "l2_droop": 0.3,
				"card_len": Vector2(0.75, 1.0), "branch_len": Vector2(1.8, 2.3), "branch_per_l2": 1, "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1,
				"lod1_scale": 1.9, "crown_w": 0.7}
			# Clustered: short limbs all the way up a straight stem, dense dark masses.
			if legacy != 2:
				p.merge({"clusters": 16, "cluster_r": 0.31, "cluster_gap": 0.76, "cluster_flat": 0.8, "outer": 0.8, "crown_base": 0.2, "crown_r": 4.8, "core": 0.52,
					"shell_cards": 460, "shell_branch": 0.5, "shell_len": 1.2, "shell_depth": Vector2(0.82, 1.0), "atlas": "beech_leaves", "lat_pitch": Vector2(5.0, 35.0), "lat_bow": 0.05,
					"lod1_every": 7, "lod1_branch_every": 5, "lod1_scale": 1.8, "lod1_branch_scale": 1.5}, true)
			if legacy == 0 or legacy == 3:
				# Leaf-cluster quads (no cores): more, smaller masses, limbs covered.
				p.merge({"quads": 5, "atlas": "leaf_clusters", "core": 0.0, "twig_min": 1, "twigs_per_m": 0.4, "limb_segs": 3, "clusters": 14, "cluster_r": 0.2, "cluster_gap": 0.48, "outer": 0.4, "cluster_cell": 1, "cover_cap": 0.2, "bare_limb": 0.4, "lat_r_min": 0.055}, true)
			if legacy == 0:
				# Shaded by the crown, bent and varied quads, real-size leaves, a filled interior.
				p.merge({"v3": true, "leaf_scale_max": 1.3, "lod1_inner_thin": true, "inner_rings": 3}, true)
		"spruce":
			# Dense spire: trunk to the top, whorls of limbs drooping and turning up
			# at the tips, curtains of hanging branchlets; foliage to near the ground
			# when open-grown (variants 0, 1), a clear lower trunk in closed forest
			# (variants 2, 3).
			p = {"hang_frac": 0.8, "branch_step": 1.3, "lod1_branch_every": 5, "lod1_branch_scale": 2.08, "lod1_every": 9, "core": 0.6, "atlas": "spruce_fronds", "bark": "pine_bark", "height": 30.0, "r0": 0.38, "leader": 1.0, "lean": 0.12, "taper": 0.96, "trunk_segs": 7,
				"crown_base": 0.04, "crown_base_closed": 0.36, "crown_r": 3.5, "shape": SHAPE_CONICAL, "asym": 0.15, "l1_mode": "whorl",
				"whorl_dz": 0.85, "per_whorl": 6, "l1_top": 0.985, "l1_pitch": Vector2(-28.0, 30.0), "l1_droop": 0.3, "l1_curl": 0.35, "l1_segs": 2,
				"foliage": "conifer", "card_len": Vector2(0.6, 0.85), "branch_len": Vector2(1.5, 2.1), "frond_step": 1.0, "limb_tubes": false, "core_ao": Vector2(0.3, 0.5), "lod1_scale": 1.8, "lod1_limbs": false, "crown_w": 0.6,
				"limb_sides": 3, "evergreen": true}
		"pine":
			# Bare lower trunk, open irregular upper crown: few upturned limbs per
			# whorl (some missing), needle tufts in clumps at the shoot ends.
			p = {"crown_r": 6.4, "l1_reach": Vector2(0.85, 1.2), "crown_base": 0.52, "shape": SHAPE_HEMISPHERICAL, "l1_pitch": Vector2(0.0, 40.0), "core": 0.4, "asym": 0.5, "atlas": "pine_tufts", "bark": "pine_bark", "height": 24.0, "r0": 0.34, "leader": 0.97, "lean": 0.5, "taper": 0.9, "trunk_segs": 8,
				"l1_mode": "whorl", "whorl_dz": 0.85, "per_whorl": 5,
				"l1_top": 0.95, "l1_droop": 0.18, "l1_curl": 0.45, "l1_segs": 3, "foliage": "tufts", "card_len": Vector2(0.8, 1.1), "branch_len": Vector2(1.6, 2.3), "lod1_every": 4, "lod1_scale": 1.6, "lod1_branch_scale": 1.2, "lod1_limbs": false, "crown_w": 0.6, "limb_sides": 4, "evergreen": true}
		"tropical":
			# Tall buttressed bole, wide flat-topped umbrella crown of a few big
			# ascending limbs, large leaves.
			p = {"lobes": 7, "lobe_amp": 0.26, "shell_cards": 330, "core": 0.7, "clump_r": 0.3, "crown_base": 0.5, "lod1_limbs": false, "lod1_branch_every": 4, "lod1_branch_scale": 1.6, "crown_r": 11.0, "l1_pitch": Vector2(25.0, 50.0), "l1_n": 10, "shell_depth": Vector2(0.7, 1.0), "shell_len": 1.25, "atlas": "oak_leaves", "bark": "oak_bark", "height": 35.0, "r0": 0.6, "flare": 0.9, "leader": 0.68, "lean": 0.3, "shape": SHAPE_HEMISPHERICAL, "asym": 0.3, "l1_top": 0.92, "l1_droop": 0.1,
				"l1_curl": 0.0, "l1_segs": 4, "l1_rb": 0.6, "l2_per_m": 0.9, "l2_spread": 55.0, "l2_up": 0.25, "l2_len": 0.5, "l2_droop": 0.2,
				"card_len": Vector2(0.85, 1.1), "branch_len": Vector2(2.1, 2.7), "branch_per_l2": 1, "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1,
				"face_up": 0.6, "lod1_every": 5, "lod1_scale": 1.9, "crown_w": 0.72}
			# Clustered: a tall bole forking into a few huge limbs under a wide,
			# flat umbrella of separate leaf masses.
			if legacy != 2:
				p.merge({"clusters": 16, "cluster_r": 0.25, "cluster_gap": 0.74, "cluster_flat": 0.55, "outer": 0.85, "fork": 0.44, "scaffolds": 4, "scaffold_len": 0.75,
					"crown_base": 0.42, "crown_r": 14.0, "core": 0.45, "under_share": 0.36, "shell_cards": 560, "shell_branch": 0.5, "shell_len": 1.25, "shell_depth": Vector2(0.82, 1.0),
					"lat_pitch": Vector2(10.0, 30.0), "lat_bow": 0.05,
					"lod1_every": 7, "lod1_branch_every": 5, "lod1_scale": 1.8, "lod1_branch_scale": 1.5}, true)
			if legacy == 0 or legacy == 3:
				# Leaf-cluster quads (no cores): more, smaller masses, limbs covered.
				p.merge({"quads": 5, "atlas": "leaf_clusters", "core": 0.0, "twig_min": 1, "twigs_per_m": 0.4, "limb_segs": 3, "clusters": 30, "cluster_r": 0.107, "cluster_gap": 0.45, "outer": 0.3, "cluster_cell": 3, "quad_size": 1.25, "cover_cap": 0.2, "bare_limb": 0.4, "lat_r_min": 0.055}, true)
			if legacy == 0:
				# Shaded by the crown, bent and varied quads, real-size leaves, a filled interior.
				p.merge({"v3": true, "leaf_scale_max": 1.3, "lod1_inner_thin": true, "shell_dirs": 10, "shell_rings": 6, "inner_dirs": 8, "mass_spread": Vector2(0.7, 1.35)}, true)
		"palm":
			# Slender curved trunk without branches, a crown of arching pinnate
			# fronds at the top (scanned frond sections, palm_fronds atlas).
			p = {"habit": "palm", "atlas": "palm_fronds", "bark": "pine_bark", "height": 15.0, "r0": 0.22, "flare": 0.6, "taper": 0.3, "lean": 1.6,
				"trunk_segs": 8, "crown_base": 0.85, "crown_r": 4.4, "l1_n": 16, "card_len": Vector2(0.85, 1.15), "branch_len": Vector2(1.8, 2.4),
				"core": 0.0, "lod1_every": 4, "lod1_scale": 1.6, "lod1_branch_every": 3, "lod1_branch_scale": 1.3, "lod1_limbs": false,
				"crown_w": 0.5, "evergreen": false}
			if legacy == 2:
				# main 02bea1f: rows of birch leaf sprays along the rachis.
				p.merge({"atlas": "birch_leaves", "crown_r": 3.5, "card_len": Vector2(0.6, 0.8), "branch_len": Vector2(1.6, 2.2), "legacy_palm": true}, true)
		"hazel":
			# Multi-stemmed: many stems from the root arching out, side shoots,
			# rounded leaves in a dense mound.
			p = {"lobes": 6, "lobe_amp": 0.26, "core": 0.68, "shell_branch": 0.8, "shell_cards": 130, "clump_r": 0.45, "lod1_every": 6, "lod1_scale": 1.7, "lod1_branch_every": 4, "lod1_branch_scale": 1.45, "lod1_limbs": false, "shell_len": 1.15, "habit": "shrub", "atlas": "birch_leaves" if legacy == 2 else "beech_leaves", "bark": "oak_bark", "height": 4.0, "stems": 9, "stem_spread": 0.45, "crown_r": 2.0,
				"shape": SHAPE_SPHERICAL, "crown_base": 0.15, "l1_droop": 0.4, "l2_per_m": 1.0, "l2_len": 0.45, "l2_spread": 50.0, "l2_droop": 0.4,
				"card_len": Vector2(0.75, 1.0), "branch_len": Vector2(1.4, 1.9), "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1, "hang": 0.2,
				"crown_w": 0.75}
		"juniper":
			# Evergreen columnar shrub: many tight upright stems, dense sprigs.
			p = {"lod1_every": 6, "lod1_scale": 1.7, "lod1_branch_every": 4, "lod1_branch_scale": 1.45, "core": 0.45, "shell_cards": 90, "lod1_limbs": false, "habit": "shrub", "atlas": "spruce_fronds", "bark": "pine_bark", "height": 2.5, "stems": 7, "stem_spread": 0.14, "crown_r": 0.9,
				"shape": SHAPE_FLAME, "crown_base": 0.05, "l1_droop": 0.0, "l2_per_m": 1.6, "l2_len": 0.4, "l2_spread": 35.0, "l2_up": 0.6, "l2_droop": 0.0,
				"card_len": Vector2(0.58, 0.8), "branch_len": Vector2(1.1, 1.4), "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1, "hang": 0.0,
				"crown_w": 0.65, "evergreen": true}
		"willow":
			# Dwarf willow: a low spreading mat of creeping stems, small leaves.
			p = {"lod1_every": 6, "lod1_scale": 1.7, "lod1_branch_every": 4, "lod1_branch_scale": 1.45, "lod1_limbs": false, "shell_cards": 50, "habit": "shrub", "atlas": "birch_leaves", "bark": "oak_bark", "height": 0.6, "stems": 7, "stem_spread": 2.2, "crown_r": 0.9,
				"shape": SHAPE_HEMISPHERICAL, "crown_base": 0.0, "l1_droop": 0.5, "l2_per_m": 2.0, "l2_len": 0.4, "l2_spread": 60.0, "l2_droop": 0.3,
				"card_len": Vector2(0.52, 0.65), "branch_len": Vector2(0.9, 1.1), "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 0, "hang": 0.0,
				"face_up": 0.9, "core": 0.56, "crown_w": 0.8}
		"tropical_shrub":
			# Broad evergreen-looking shrub with large leaves, open vase of stems.
			p = {"lobes": 5, "lobe_amp": 0.22, "clump_r": 0.45, "lod1_every": 6, "lod1_scale": 1.7, "lod1_branch_every": 4, "lod1_branch_scale": 1.45, "lod1_limbs": false, "shell_cards": 80, "habit": "shrub", "atlas": "oak_leaves", "bark": "oak_bark", "height": 3.0, "stems": 7, "stem_spread": 0.75, "crown_r": 1.6,
				"shape": SHAPE_INVERSE, "crown_base": 0.2, "l1_droop": 0.3, "l2_per_m": 1.0, "l2_len": 0.45, "l2_spread": 55.0, "l2_droop": 0.35,
				"card_len": Vector2(0.8, 1.05), "branch_len": Vector2(1.5, 2.0), "twig_per_l2": 1, "tip_twigs": 1, "branch_per_l1": 1, "hang": 0.15,
				"core": 0.5, "crown_w": 0.75}
		_:
			return {}
	var f: Dictionary = _DEFAULTS.duplicate()
	f.merge(p, true)
	f["name"] = name
	return f


## Tree / bush meshes of [param f] (see [method form]) for [param lod].
static func build(f: Dictionary, lod: int, seed: int, variant: int = 0) -> Dictionary:
	return build_from(skeleton(f, seed, variant), f, lod)


## The LOD-independent skeleton: {"limbs": [[points, radii, sway, phase,
## level, optional LOD1 shoot start]], "cards": [[base, up, face, length, sway, phase, sprite, rnd,
## index, ...]], "clumps": [[centre, radius, flat, phase, ...]], plus "height",
## "trunk_radius", "trunk_height", "variant"}.
static func skeleton(f: Dictionary, seed: int, variant: int = 0) -> Dictionary:
	if f.is_empty():
		return {}
	var r := RandomNumberGenerator.new()
	r.seed = seed
	# Variant modifiers (the first draws of the stream).
	var v: Dictionary = {
		"R": r.randf_range(0.86, 1.14),
		"asym": float(f["asym"]) * r.randf_range(0.35, 1.0),
		"asym_yaw": r.randf() * TAU,
		"lean": r.randf_range(0.4, 1.5),
		"droop": r.randf_range(0.8, 1.25),
		"n": r.randf_range(0.88, 1.12),
		"base": float(f["crown_base"]) + r.randf_range(-0.03, 0.04),
	}
	# Crown lobes (irregular clumps on the outline, reference 2): bumps on the
	# envelope from their own random stream (the other draws stay as they were).
	var lobes: Array = []
	var lr := RandomNumberGenerator.new()
	lr.seed = seed * 31 + 977
	var yaw0: float = lr.randf() * TAU
	for i: int in int(f["lobes"]):
		# Spread round the crown (golden angle) and up it, jittered.
		lobes.append([lr.randf_range(0.15, 0.98), yaw0 + float(i) * 2.39996 + lr.randf_range(-0.5, 0.5),
			float(f["lobe_amp"]) * lr.randf_range(0.55, 1.15), lr.randf_range(0.55, 0.95), lr.randf_range(0.13, 0.22)])
	v["lobes"] = lobes
	if float(f["crown_base_closed"]) >= 0.0 and variant >= 2:
		v["base"] = float(f["crown_base_closed"]) + r.randf_range(-0.05, 0.05)
	var sk: Dictionary
	match str(f["habit"]):
		"shrub":
			sk = _shrub(f, v, r)
		"palm":
			sk = _palm(f, v, r)
		_:
			sk = _tree_clustered(f, v, r) if int(f["clusters"]) > 0 else _tree(f, v, r)
	sk["variant"] = variant
	return sk


# --- shared helpers -------------------------------------------------------------------

static func _limb(pts: PackedVector3Array, radii: PackedFloat32Array, sway: PackedFloat32Array, phase: float, level: int) -> Array:
	return [pts, radii, sway, phase, level]


## Point and direction at [param u] (0..1) along a polyline.
static func _at(pts: PackedVector3Array, u: float) -> Array:
	var n: int = pts.size() - 1
	var f: float = clampf(u, 0.0, 1.0) * n
	var k: int = mini(int(f), n - 1)
	var t: float = f - k
	return [pts[k].lerp(pts[k + 1], t), (pts[k + 1] - pts[k]).normalized()]


static func _rand_dir(r: RandomNumberGenerator) -> Vector3:
	return Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1))


## Trunk polyline from the ground to [param top] with a sinuous lean and a
## root flare; radius tapers from [param r0].
static func _trunk(r: RandomNumberGenerator, top: float, r0: float, segs: int, lean_amt: float, taper: float, flare: float = 0.45, base := Vector3.ZERO, dir := Vector3.UP) -> Array:
	var lean := Vector3(r.randf_range(-lean_amt, lean_amt), 0.0, r.randf_range(-lean_amt, lean_amt))
	var ph: float = r.randf() * TAU
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var sw := PackedFloat32Array()
	for i: int in segs + 1:
		var t: float = float(i) / segs
		var y: float = t * top
		var wob := Vector3(sin(t * 5.0 + ph) * 0.06, 0.0, cos(t * 4.0 + ph) * 0.06)
		pts.append(base + dir * y + lean * t * t + wob)
		rad.append(maxf(r0 * (1.0 - taper * t) + r0 * flare * exp(-y * 2.5), 0.02))
		sw.append(t * 0.35)
	return [pts, rad, sw]


static func _trunk_at(tr: Array, y: float) -> Array:
	var pts: PackedVector3Array = tr[0]
	var rad: PackedFloat32Array = tr[1]
	var top: float = pts[pts.size() - 1].y
	var u: float = clampf(y / maxf(top, 0.01), 0.0, 1.0)
	var a: Array = _at(pts, u)
	var n: int = rad.size() - 1
	var f: float = u * n
	var k: int = mini(int(f), n - 1)
	return [a[0], lerpf(rad[k], rad[k + 1], f - k)]


## A curved limb from [param start] along [param dir] bending down by
## [param droop] (0..1, gravity) and up at the tip by [param curl].
static func _branch(start: Vector3, dir: Vector3, length: float, segs: int, droop: float, curl: float, r_base: float, r_tip: float, sway0: float) -> Array:
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var sw := PackedFloat32Array()
	var p: Vector3 = start
	var d: Vector3 = dir.normalized()
	pts.append(p)
	rad.append(r_base)
	sw.append(sway0)
	for i: int in segs:
		var t: float = float(i + 1) / segs
		d = (d + Vector3(0.0, -droop * 0.9 * t + curl * t * t, 0.0)).normalized()
		p += d * length / segs
		pts.append(p)
		rad.append(lerpf(r_base, r_tip, t))
		sw.append(lerpf(sway0, 1.0, t))
	return [pts, rad, sw]


## Crown envelope radius at height [param y] towards [param yaw] (metres).
static func _env(f: Dictionary, v: Dictionary, y0: float, y1: float, y: float, yaw: float) -> float:
	var t: float = (y - y0) / maxf(y1 - y0, 0.01)
	var asym: float = 1.0 + float(v["asym"]) * cos(yaw - float(v["asym_yaw"]))
	return float(f["crown_r"]) * float(v["R"]) * shape_ratio(int(f["shape"]), t) * asym * lobe_factor(v, t, yaw)


## Lobed outline: indented between the lobes, bulging on them (1 without lobes).
static func lobe_factor(v: Dictionary, t: float, yaw: float) -> float:
	var lobes: Array = v.get("lobes", [])
	if lobes.is_empty():
		return 1.0
	var bump: float = 0.0
	for lb: Array in lobes:
		var dy: float = wrapf(yaw - float(lb[1]), -PI, PI) / float(lb[3])
		var dt: float = (t - float(lb[0])) / float(lb[4])
		bump = maxf(bump, float(lb[2]) * exp(-(dy * dy + dt * dt)))
	return 0.86 + bump


## Relative radial position of [param p] in the envelope (0 axis, 1 shell).
static func _rel(f: Dictionary, v: Dictionary, y0: float, y1: float, p: Vector3) -> float:
	var rr: float = Vector2(p.x, p.z).length()
	return rr / maxf(_env(f, v, y0, y1, p.y, atan2(p.z, p.x)), 0.05)


## Shortens a limb so its tip stays inside the envelope (Weber-Penn pruning).
static func _prune(f: Dictionary, v: Dictionary, y0: float, y1: float, start: Vector3, dir: Vector3, length: float, slack: float) -> float:
	var l: float = length
	for k: int in 5:
		var tip: Vector3 = start + dir.normalized() * l
		if tip.y <= y1 * 1.02 and _rel(f, v, y0, y1, tip) <= slack:
			break
		l *= 0.82
	return l


## One leaf spray card at a twig point: pointing outwards (up and away from
## the crown centre, along the twig), facing outwards; [param hang] turns it
## towards hanging down (birch).
static func _spray_card(r: RandomNumberGenerator, p: Vector3, twig: Vector3, cc: Vector3, hang: float, len_range: Vector2, sway: float, phase: float, idx: int, type: int = CARD_TWIG, face_up: float = 0.0, shell: float = 0.0) -> Array:
	var out: Vector3 = p - cc
	out.y *= 0.5
	out = out.normalized() if out.length_squared() > 1e-4 else Vector3.UP
	# Twig sprays scatter around their twig point (clumps); branch sprays follow the limb.
	var spread: float = 0.45 if type == CARD_BRANCH else 0.95
	var up: Vector3 = (twig * 0.8 + out * 0.6 + Vector3.UP * 0.35 + _rand_dir(r) * spread).normalized()
	if hang > 0.0:
		var down: Vector3 = (Vector3.DOWN + out * 0.55 + _rand_dir(r) * 0.3).normalized()
		up = up.lerp(down, hang * r.randf_range(0.6, 1.0)).normalized()
	elif face_up > 0.0:
		up = Vector3(up.x, up.y * (1.0 - face_up * 0.8), up.z).normalized()
	# Facing mostly up (leaves turn to the light), rolled about the twig.
	var side: Vector3 = up.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT
	var face: Vector3 = (Vector3.UP + side * r.randf_range(-0.7, 0.7) * (1.0 - face_up * 0.7) + out * 0.25 + _rand_dir(r) * 0.2).normalized()
	if absf(up.y) > 0.7:
		face = (out + side * r.randf_range(-0.7, 0.7) + _rand_dir(r) * 0.2).normalized()   # hanging: face outwards
	if type == CARD_BRANCH:
		up = (twig * 1.2 + up * 0.4).normalized()
	if shell > 0.0:
		# On the crown shell: the card faces out of the crown (largest area seen
		# from outside), its axis turned towards the shell tangent.
		var o3: Vector3 = (p - cc)
		o3 = o3.normalized() if o3.length_squared() > 1e-4 else Vector3.UP
		face = (face * (1.0 - shell) + (o3 + _rand_dir(r) * 0.35).normalized() * shell).normalized()
		var t: Vector3 = up - face * up.dot(face) * 0.85
		if t.length_squared() > 1e-4:
			up = t.normalized()
	return [p, up, face, r.randf_range(len_range.x, len_range.y), sway, phase, type, r.randf(), idx]


# --- trees (trunk + recursive branch levels) -----------------------------------------

static func _tree(f: Dictionary, v: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var y0: float = H * float(v["base"])
	var y1: float = H
	var limbs: Array = []
	var cards: Array = []
	var clumps: Array = []
	var tr: Array = _trunk(r, H * float(f["leader"]), float(f["r0"]), int(f["trunk_segs"]), float(f["lean"]) * float(v["lean"]), float(f["taper"]), float(f["flare"]))
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var cc := Vector3(0.0, (y0 + y1) * 0.5, 0.0)
	var st: Dictionary = {"card_i": 0}
	var pitch: Vector2 = f["l1_pitch"]
	var reach: Vector2 = f["l1_reach"]
	var top: float = H * float(f["l1_top"])
	var trunk_top: float = H * float(f["leader"])
	# Level-1 positions: whorls (conifers) or a golden-angle spiral.
	var spots: Array = []   # [y, yaw]
	if str(f["l1_mode"]) == "whorl":
		var dz: float = float(f["whorl_dz"]) / lerpf(1.0, float(v["n"]), 0.4)
		var twist: float = r.randf() * TAU
		var y: float = y0 + r.randf_range(0.0, 0.3) * dz
		while y < top:
			var t: float = (y - y0) / maxf(y1 - y0, 0.01)
			var nb: int = int(f["per_whorl"]) - (1 if r.randf() < 0.35 else 0) - (1 if t > 0.88 else 0)
			twist += 0.9 + r.randf_range(0.0, 0.7)
			for b: int in maxi(nb, 2):
				spots.append([y, twist + TAU * float(b) / maxi(nb, 2) + r.randf_range(-0.3, 0.3)])
			y += dz * r.randf_range(0.8, 1.2)
	else:
		var n1: int = maxi(3, roundi(float(f["l1_n"]) * float(v["n"])))
		for i: int in n1:
			var y: float = lerpf(y0 + 0.3, top, (float(i) + r.randf_range(0.1, 0.9)) / n1)
			spots.append([y, float(i) * 2.39996 + r.randf_range(-0.35, 0.35)])
	for sp: Array in spots:
		var y: float = minf(float(sp[0]), trunk_top - 0.2)
		var yaw: float = sp[1]
		var t: float = clampf((float(sp[0]) - y0) / maxf(y1 - y0, 0.01), 0.0, 1.0)
		var at: Array = _trunk_at(tr, y)
		var start: Vector3 = at[0]
		var pt: float = deg_to_rad(lerpf(pitch.x, pitch.y, t) + r.randf_range(-7.0, 7.0))
		var out := Vector3(cos(yaw), 0.0, sin(yaw))
		var dir := Vector3(cos(yaw) * cos(pt), sin(pt), sin(yaw) * cos(pt))
		# Length: the tip lands near the envelope (horizontal reach / cos pitch).
		var env: float = _env(f, v, y0, y1, float(sp[0]), yaw)
		var length: float = env / maxf(cos(pt), 0.45) * r.randf_range(reach.x, reach.y) + 0.25
		length = _prune(f, v, y0, y1, start, dir, length, 1.08)
		var phase: float = r.randf()
		var droop: float = float(f["l1_droop"]) * float(v["droop"])
		match str(f["foliage"]):
			"conifer":
				_conifer_limb(f, r, start, out, dir, length, t, at[1], phase, droop, limbs, cards, st)
			"tufts":
				_pine_limb(f, r, start, out, dir, length, t, phase, droop, limbs, cards, clumps, st)
			_:
				_broadleaf_limb(f, v, r, y0, y1, cc, start, dir, length, at[1], phase, droop, limbs, cards, clumps, st)
	if int(f["shell_cards"]) > 0:
		_shell_fill(f, v, r, y0, y1, cc, limbs, cards, st)
	var th: float = y0 + 1.0
	if str(f["foliage"]) == "conifer":
		th = H * 0.8
	elif str(f["foliage"]) == "tufts":
		th = y0
	return {"limbs": limbs, "cards": cards, "clumps": clumps, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": th}


## Clustered broadleaf tree (reference look: a trunk dividing into visible
## heavy limbs, a crown built from several distinct foliage masses of
## different sizes with sky and shadow between them, an irregular outline).
## 1. Foliage clusters: rounded, slightly flattened masses placed inside the
##    crown envelope by dart throwing with a minimum spacing ([code]cluster_gap
##    [/code] x the radii: the outer layer's shells touch the envelope, gaps
##    stay open between them; an inner layer fills the depth). Sizes vary
##    0.65-1.3x.
## 2. Branching: decurrent forms ([code]fork[/code] > 0: oak, beech,
##    tropical) end the trunk at the fork in [code]scaffolds[/code] heavy limbs
##    (pipe-model radii), each aimed at the clusters on its side and ending in
##    a limb to every one of them; clusters below the fork, and every cluster
##    of an excurrent form (birch, alder), hang on a lateral limb from the
##    stem. Every limb ends inside its cluster in a fan of twigs.
## 3. Foliage: each cluster's shell carries its share of the cards (by
##    area; its lower third left out: the underside is its own shadow), grown
##    from its twigs, shaded as that cluster (normal out of the cluster, dark
##    underside); its small dark core ([method build_from]) fills the gaps
##    between the cards, hidden support rather than the thing one sees.
static func _tree_clustered(f: Dictionary, v: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var y0: float = H * float(v["base"])
	var y1: float = H
	var R: float = float(f["crown_r"]) * float(v["R"])
	var limbs: Array = []
	var cards: Array = []
	var st: Dictionary = {"card_i": 0}
	var excurrent: bool = float(f["fork"]) <= 0.0
	var fork_y: float = H * (float(f["leader"]) if excurrent else float(f["fork"]) * r.randf_range(0.9, 1.1))
	# A forked trunk keeps most of its girth up to the fork.
	var tr: Array = _trunk(r, fork_y, float(f["r0"]), int(f["trunk_segs"]), float(f["lean"]) * float(v["lean"]), float(f["taper"]) if excurrent else 0.32, float(f["flare"]))
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var tpts: PackedVector3Array = tr[0]
	var trad: PackedFloat32Array = tr[1]
	var F: Vector3 = tpts[tpts.size() - 1]
	var rF: float = trad[trad.size() - 1]
	# 1. Clusters [centre, radius].
	var flat: float = f["cluster_flat"]
	var rc0: float = R * float(f["cluster_r"])
	var n_cl: int = maxi(3, roundi(float(f["clusters"]) * float(v["n"])))
	var gap: float = f["cluster_gap"]
	var cl: Array = []
	# The leader's cluster crowns the top.
	var rtop: float = rc0 * r.randf_range(0.8, 1.0)
	cl.append([Vector3(F.x * 0.5, y1 - rtop * flat * 0.9, F.z * 0.5), rtop, true])
	var tries: int = 0
	while cl.size() < n_cl and tries < n_cl * 80:
		tries += 1
		var rc: float = rc0 * r.randf_range(0.65, 1.3)
		var t: float = pow(r.randf(), 0.85)
		var y: float = clampf(lerpf(y0, y1, t), y0 + rc * flat * 0.7, y1 - rc * flat * 0.8)
		var yaw: float = r.randf() * TAU
		var env: float = _env(f, v, y0, y1, y, yaw)
		var outer: bool = r.randf() < float(f["outer"])
		if not outer and int(f["quads"]) > 0:
			rc *= float(f["inner_scale"])   # leaf-cluster crowns: big inner masses, a leafy backdrop
		var rad: float = maxf(env - rc * 0.8, 0.0) if outer else env * r.randf_range(0.05, 0.5)
		var c := Vector3(cos(yaw) * rad, y, sin(yaw) * rad)
		var ok: bool = true
		for o: Array in cl:
			var d: Vector3 = c - (o[0] as Vector3)
			d.y /= flat
			if d.length() < (rc + float(o[1])) * gap:
				ok = false
				break
		if ok:
			cl.append([c, rc, outer])
	if int(f["quads"]) > 0:
		_fill_shell(f, v, r, cl, y0, y1, flat, rc0)
		_grow_into_gaps(cl, flat)
	# 2. Branching. Pipe model: a limb's cross-section is the sum of the
	# clusters it carries (cluster area ~ leaf area).
	var total: float = 0.0
	for c: Array in cl:
		total += float(c[1]) * float(c[1])
	var limb_of: Array = []   # cluster -> [start, target radius, phase, off scaffold, parent radius]
	limb_of.resize(cl.size())
	if not excurrent:
		var ns: int = maxi(2, int(f["scaffolds"]) + (r.randi_range(-1, 1) if int(f["scaffolds"]) > 3 else 0))
		var yaw0: float = r.randf() * TAU
		var groups: Array = []
		for s: int in ns:
			groups.append([])
		for i: int in cl.size():
			var c: Vector3 = cl[i][0]
			if c.y < fork_y - float(cl[i][1]) * 0.3 and i > 0:
				continue   # below the fork: a lateral limb from the trunk
			var hd := Vector2(c.x - F.x, c.z - F.z)
			var best: int = 0
			if hd.length() < 0.5:
				best = i % ns
			else:
				var bd: float = INF
				for s: int in ns:
					var sy: float = yaw0 + TAU * float(s) / ns
					var dd: float = absf(wrapf(atan2(hd.y, hd.x) - sy, -PI, PI))
					if dd < bd:
						bd = dd
						best = s
			(groups[best] as Array).append(i)
		for s: int in ns:
			var g: Array = groups[s]
			if g.is_empty():
				continue
			var share: float = 0.0
			var tgt := Vector3.ZERO
			for i: int in g:
				var a: float = float(cl[i][1]) * float(cl[i][1])
				share += a
				tgt += (cl[i][0] as Vector3) * a
			tgt /= share
			var sr: float = rF * sqrt(share / total) * 1.05
			var d: Vector3 = tgt - F
			# Scaffolds climb: aimed at their clusters but not flatter than 25 degrees.
			var dir: Vector3 = d.normalized()
			if dir.y < 0.42:
				dir = (Vector3(dir.x, 0.0, dir.z).normalized() * 0.9 + Vector3.UP * 0.42).normalized()
			var len_s: float = d.length() * float(f["scaffold_len"]) * r.randf_range(0.85, 1.1)
			var sc: Array = _limb_to(r, F + dir * rF * 0.2, F + dir * len_s, sr, sr * 0.62, 4, 0.11, 0.04 * len_s)
			var ph: float = r.randf()
			limbs.append(_limb(sc[0], sc[1], sc[2], ph, 1))
			var sp: PackedVector3Array = sc[0]
			for i: int in g:
				# The cluster's limb leaves the scaffold where it is nearest.
				var c: Vector3 = cl[i][0]
				var bu: float = 1.0
				var bdist: float = INF
				for k: int in 4:
					var u: float = lerpf(0.5, 1.0, float(k) / 3.0)
					var dd: float = (_at(sp, u)[0] as Vector3).distance_to(c)
					if dd < bdist:
						bdist = dd
						bu = u
				limb_of[i] = [(_at(sp, bu)[0] as Vector3), sr * 0.62 * pow(float(cl[i][1]) * float(cl[i][1]) / share, 0.4) * 1.1, ph, true, sr * lerpf(1.0, 0.62, bu)]
	for i: int in cl.size():
		if limb_of[i] != null:
			continue
		# Lateral limb from the stem: leaves the trunk below its cluster at the
		# form's ascent and runs out to it.
		var c: Vector3 = cl[i][0]
		var hd: float = Vector2(c.x - F.x, c.z - F.z).length()
		var lp: Vector2 = f["lat_pitch"]
		var asc: float = tan(deg_to_rad(r.randf_range(lp.x, lp.y)))
		var ys: float = clampf(c.y - hd * asc, minf(y0 * 0.85, fork_y - 0.5), fork_y - 0.3)
		var at: Array = _trunk_at(tr, ys)
		limb_of[i] = [(at[0] as Vector3), maxf(float(at[1]) * 0.55 * sqrt(float(cl[i][1]) * float(cl[i][1]) / total) * 2.2, float(f["lat_r_min"])), r.randf(), false, at[1]]
	var clumps: Array = []
	var pts := PackedVector3Array()
	var sws := PackedFloat32Array()
	var phs := PackedFloat32Array()
	# Leaf-cluster crowns branch progressively: clusters nearest the fork
	# first; each limb leaves the nearest point of the limbs already built
	# when that is nearer than its own scaffold / stem point (pool of
	# [point, radius, sway, phase, parent branch, joint]).
	var hier: bool = int(f["quads"]) > 0
	var clustered: bool = bool(f["v3"])
	var twig_limit: float = _cluster_card_limit(f) * 0.36 if clustered else INF
	var pool: Array = []
	var branches: Array = []
	var order: Array = range(cl.size())
	if hier:
		for l: Array in limbs:
			if int(l[4]) == 1:
				var lp0: PackedVector3Array = l[0]
				var lr0: PackedFloat32Array = l[1]
				for k: int in range(lp0.size() / 2, lp0.size()):
					pool.append([lp0[k], lr0[k], l[2][k], l[3], -1, k])
		order.sort_custom(func(a: int, b: int) -> bool: return (cl[a][0] as Vector3).distance_to(F) < (cl[b][0] as Vector3).distance_to(F))
	for i: int in order:
		var c: Vector3 = cl[i][0]
		var rc: float = cl[i][1]
		var lo: Array = limb_of[i]
		var start: Vector3 = lo[0]
		var rs: float = minf(float(lo[1]), rF * 0.8)
		var ph: float = lo[2]
		var sway_base: float = 0.3
		var parent: int = -1
		var joint: int = 0
		var attachment: float = lo[4]
		if hier:
			var bd: float = start.distance_to(c)
			for pe: Array in pool:
				var dd: float = (pe[0] as Vector3).distance_to(c)
				if dd < bd and dd > rc * 0.5:
					bd = dd
					start = pe[0]
					attachment = pe[1]
					parent = pe[4]
					joint = pe[5]
					if clustered:
						# Share the motion of the parent ring to avoid gaps in wind.
						sway_base = pe[2]
						ph = pe[3]
			# Size shared paths only once every fork is known.
			rs = float(f["r0"]) * rc / sqrt(total)
		var to_c: Vector3 = c - start
		# A short shoot rooted inside the mass must still grow outward.
		var end: Vector3 = c - to_c.normalized() * minf(rc * 0.3, to_c.length() * 0.6)
		var bow: float = float(f["lat_bow"]) * to_c.length()
		var tip_radius: float = maxf(rs * 0.4, 0.025)
		if clustered:
			tip_radius = maxf(tip_radius, minf(rc * 0.023, 0.038))
		var lb: Array = _limb_to(r, start, end, rs, tip_radius, int(f["limb_segs"]), 0.13, bow, sway_base)
		limbs.append(_limb(lb[0], lb[1], lb[2], ph, 2 if bool(lo[3]) else 1))
		if hier:
			var lbp: PackedVector3Array = lb[0]
			var lbr: PackedFloat32Array = lb[1]
			# LOD1 straightens the shoot. Move its forks onto that line
			# as well, so children remain attached to the parent.
			var anchor: Vector3 = start
			if parent >= 0:
				var prev: Array = limbs[branches[parent][0]]
				var pp: PackedVector3Array = prev[0]
				anchor = (prev[5] as Vector3).lerp(pp[-1], float(joint) / (pp.size() - 1))
			limbs[-1].append(anchor)
			for k: int in range(1, lbp.size() - 1):
				pool.append([lbp[k], lbr[k], lb[2][k], ph, branches.size(), k])
			branches.append([limbs.size() - 1, parent, joint, attachment, rs * rs])
			clumps.append([c, rc, flat, ph, bool(cl[i][2]), to_c.normalized(), to_c.length()])
		else:
			clumps.append([c, rc, flat, ph])
		# Twig fan inside the cluster: from the limb's end out towards its
		# upper and outer surface.
		var n_tw: int = clampi(roundi(rc * float(f["twigs_per_m"])), int(f["twig_min"]), 5)
		var out: Vector3 = Vector3(c.x, 0.0, c.z).normalized() if Vector2(c.x, c.z).length() > 0.3 else Vector3.UP
		for k: int in n_tw:
			var yy: float = 1.0 - 1.4 * (float(k) + 0.5) / n_tw
			var rr: float = sqrt(maxf(1.0 - yy * yy, 0.0))
			var a: float = float(k) * 2.39996 + r.randf() * 0.6
			# Most clusters have just one twig. Rotate its fan per mass so
			# those twigs don't all lean towards +X across the entire crown.
			if clustered:
				a += float(i) * 2.39996
			var d := Vector3(cos(a) * rr, yy, sin(a) * rr)
			var reach: float = r.randf_range(0.6, 0.85)
			var tw: Array
			if clustered:
				# Continue the parent limb into the leafy part of the mass.
				# A large mass may have much smaller, scan-limited cards.
				d = (to_c.normalized() + d * 0.75).normalized()
				var tip: Vector3 = c + Vector3(d.x, d.y * flat, d.z) * minf(rc * reach * 0.75, twig_limit)
				tw = _limb_to(r, end, tip, 0.014, 0.0035, 1, 0.0, 0.0, 1.0)
			else:
				d = (d + out * 0.35).normalized()
				var tip: Vector3 = c + Vector3(d.x, d.y * flat, d.z) * rc * reach
				tw = _limb_to(r, end, tip, 0.022, 0.007, 1, 0.0, 0.0)
			limbs.append(_limb(tw[0], tw[1], tw[2], ph, 3))
			var tp: PackedVector3Array = tw[0]
			for q: Vector3 in tp:
				pts.append(q)
				sws.append(0.8)
				phs.append(ph)
	if int(f["quads"]) > 0:
		_size_branches(limbs, branches)
		# Distribute the sprays along the terminal that carries them.
		_cover_limbs(f, r, limbs, cl, clumps, flat, rc0)
		for e: Array in clumps:
			_cluster_quads(f, r, e, cards, st)
		var th2: float = minf(y0, fork_y) + 1.0
		return {"limbs": limbs, "cards": cards, "clumps": clumps, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": th2}
	# 3. Cards on every cluster's shell, by area.
	const GC: float = 1.5
	var grid: Dictionary = {}
	for k: int in pts.size():
		var key := Vector3i(floori(pts[k].x / GC), floori(pts[k].y / GC), floori(pts[k].z / GC))
		var arr: PackedInt32Array = grid.get(key, PackedInt32Array())
		arr.append(k)
		grid[key] = arr
	var golden: float = PI * (3.0 - sqrt(5.0))
	var cc := Vector3(0.0, (y0 + y1) * 0.5, 0.0)
	for i: int in cl.size():
		var rc: float = cl[i][1]
		var n_c: int = maxi(8, roundi(float(f["shell_cards"]) * rc * rc / total))
		_shell_cards(f, v, r, y0, y1, cc, [cl[i][0], rc, n_c, true, bool(cl[i][2])], pts, sws, phs, grid, cards, st, golden)
	var th: float = minf(y0, fork_y) + 1.0
	return {"limbs": limbs, "cards": cards, "clumps": clumps, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": th}


## Accumulate downstream cross sections towards the trunk. On the way back
## out, cap each child at the parent radius at its actual attachment. The
## terminal twig fan follows its supporting limb in the skeleton array.
static func _size_branches(limbs: Array, branches: Array) -> void:
	for i: int in range(branches.size() - 1, -1, -1):
		var b: Array = branches[i]
		var parent: int = b[1]
		if parent >= 0:
			branches[parent][4] += float(b[4])
	for i: int in branches.size():
		var b: Array = branches[i]
		var parent: int = b[1]
		var attachment: float = b[3] if parent < 0 else limbs[branches[parent][0]][1][b[2]]
		var k: int = b[0]
		var radii: PackedFloat32Array = limbs[k][1]
		var base: float = minf(sqrt(float(b[4])), attachment * 0.85)
		var tip: float = minf(radii[-1], base * 0.55)
		for j: int in radii.size():
			radii[j] = lerpf(base, tip, float(j) / (radii.size() - 1))
		k += 1
		while k < limbs.size() and int(limbs[k][4]) == 3:
			var twig: PackedFloat32Array = limbs[k][1]
			twig[0] = minf(twig[0], tip)
			twig[1] = twig[0] * 0.25
			k += 1


## No holes in the crown's shell: probe points just inside the envelope
## (shell_rings height rings x shell_dirs directions and the top); where no cluster covers
## one, an outer cluster goes there.
static func _fill_shell(f: Dictionary, v: Dictionary, r: RandomNumberGenerator, cl: Array, y0: float, y1: float, flat: float, rc0: float) -> void:
	var rings: int = int(f["shell_rings"])
	var dirs: int = int(f["shell_dirs"])
	var yaw0: float = r.randf() * TAU
	for ring: int in rings:
		for k: int in dirs:
			# Jittered (no rows or columns of masses).
			var t: float = clampf((float(ring) + 0.5 + r.randf_range(-0.45, 0.45)) / rings, 0.0, 1.0)
			var y: float = lerpf(y0 + rc0 * flat * 0.7, y1 - rc0 * flat * 0.8, t)
			var yaw: float = yaw0 + TAU * (float(k) + r.randf_range(-0.45, 0.45) + (0.5 if ring % 2 == 1 else 0.0)) / dirs
			var env: float = _env(f, v, y0, y1, y, yaw)
			var ms: Vector2 = f["mass_spread"] if bool(f["v3"]) else Vector2(0.7, 1.3)
			var rc: float = rc0 * r.randf_range(ms.x, ms.y)
			var q := Vector3(cos(yaw), 0.0, sin(yaw)) * maxf(env - rc * r.randf_range(0.55, 1.05), 0.0) + Vector3(0.0, y, 0.0)
			if not _in_cluster(cl, q, flat, 0.9):
				cl.append([q, rc, true])
	if bool(f["v3"]):
		# Filled interior: probes at 35-55 % of the envelope; dark (crown-depth
		# AO) inner masses wherever the middle would let the sky through.
		for ring: int in int(f["inner_rings"]):
			for k: int in int(f["inner_dirs"]):
				var t: float = clampf((float(ring) + 0.5 + r.randf_range(-0.4, 0.4)) / float(f["inner_rings"]), 0.0, 1.0)
				var y: float = lerpf(y0 + (y1 - y0) * 0.15, y1 - (y1 - y0) * 0.15, t)
				var yaw: float = yaw0 + TAU * (float(k) + r.randf_range(-0.4, 0.4)) / float(f["inner_dirs"])
				var env: float = _env(f, v, y0, y1, y, yaw)
				var q := Vector3(cos(yaw), 0.0, sin(yaw)) * env * r.randf_range(0.25, 0.55) + Vector3(0.0, y, 0.0)
				if not _in_cluster(cl, q, flat, 0.8):
					cl.append([q, rc0 * r.randf_range(1.0, 1.3), false])
	var top := Vector3(0.0, y1 - rc0 * flat * 0.9, 0.0)
	if not _in_cluster(cl, top, flat, 0.9):
		cl.append([top, rc0, true])


## A sunlit shoot in open space has more room to spread. Grow sparse
## masses towards adjacent growth before branching, so tips still reach
## the foliage. Keep large gaps between boughs and respect the atlas size
## limit in _cluster_quads. No extra masses or cards.
static func _grow_into_gaps(cl: Array, flat: float) -> void:
	for c: Array in cl:
		var p: Vector3 = c[0]
		var radius: float = c[1]
		var gap: float = INF
		var towards := Vector3.ZERO
		for other: Array in cl:
			var d: Vector3 = (other[0] as Vector3) - p
			if d.is_zero_approx():
				continue
			var space: float = d.length() - float(other[1]) - radius
			if space < gap:
				gap = space
				towards = d
		var growth: float = clampf((gap + radius * 0.35) * 0.6, 0.0, radius * 0.42)
		towards = towards.normalized()
		towards.y *= flat
		c[0] = p + towards * growth * 0.75
		c[1] = radius + growth


## Limbs disappear into foliage: every stretch of a limb (secondaries and
## laterals; scaffolds beyond [code]bare_scaffold[/code] of their length)
## that runs outside all clusters gets a smaller cluster on it, so only the
## trunk, the fork and the base of the main limbs show.
static func _cover_limbs(f: Dictionary, r: RandomNumberGenerator, limbs: Array, cl: Array, clumps: Array, flat: float, rc0: float) -> void:
	var cap: int = roundi(cl.size() * float(f["cover_cap"]))
	var added: int = 0
	if bool(f["v3"]):
		# Limbs grow from the fork out. Spending the whole allowance in
		# that order left the silhouette with round tufts on bare sticks.
		# Give each exposed outer support one staggered spray first.
		for i: int in range(limbs.size() - 1, -1, -1):
			if added >= cap:
				return
			var limb: Array = limbs[i]
			if int(limb[4]) < 1 or int(limb[4]) > 2:
				continue
			var path: PackedVector3Array = limb[0]
			if path[0].distance_to(path[-1]) < 1.6 * rc0:
				continue
			var u: float = 0.46 + 0.24 * fmod(float(i) * 0.618034, 1.0)
			var q: Vector3 = _at(path, u)[0]
			if _in_cluster(cl, q, flat, 0.86):
				continue
			var rc: float = rc0 * r.randf_range(0.6, 0.85)
			cl.append([q, rc, false, true])
			clumps.append([q, rc, flat, float(limb[3])])
			added += 1
	for l: Array in limbs:
		var level: int = l[4]
		if level < 1 or level > 2:
			continue
		var lp: PackedVector3Array = l[0]
		var total: float = 0.0
		for i: int in lp.size() - 1:
			total += lp[i].distance_to(lp[i + 1])
		if total < float(f["cover_min_len"]):
			continue
		var acc: float = 0.0
		for i: int in lp.size() - 1:
			var seg: float = lp[i].distance_to(lp[i + 1])
			var n: int = maxi(1, ceili(seg / 0.6))
			for k: int in n:
				var q: Vector3 = lp[i].lerp(lp[i + 1], (float(k) + 0.5) / n)
				var along: float = (acc + seg * (float(k) + 0.5) / n) / maxf(total, 0.01)
				if along < float(f["bare_limb"]):
					continue
				if _in_cluster(cl, q, flat, 0.95):
					continue
				if added >= cap:
					return
				var rc: float = rc0 * r.randf_range(0.6, 0.85)
				cl.append([q + Vector3(0.0, rc * flat * 0.25, 0.0), rc, false, true])
				clumps.append([q, rc, flat, float(l[3])])
				added += 1
			acc += seg


static func _in_cluster(cl: Array, q: Vector3, flat: float, k: float) -> bool:
	for c: Array in cl:
		var d: Vector3 = q - (c[0] as Vector3)
		d.y /= flat
		if d.length() < float(c[1]) * k:
			return true
	return false


## Maximum card length allowed by the physical size of the scanned leaves.
static func _cluster_card_limit(f: Dictionary) -> float:
	var cells: Array[Dictionary] = VegetationAssets.sprites(str(f["atlas"]))
	if cells.is_empty():
		return INF
	return float(cells[int(f["cluster_cell"]) % cells.size()]["length_m"]) * float(f["leaf_scale_max"])


## Each spray follows its twig as projected into the foliage plane. Separate
## the terminal growth, the inner leaves and the side shoot along a branch.
## Card extras: [9] centre, [10] radius, [11] outer, [12] quad index,
## [13] limb cover.
static func _cluster_quads(f: Dictionary, r: RandomNumberGenerator, e: Array, cards: Array, st: Dictionary) -> void:
	const ALONG: Array[float] = [0.08, -1.0, 0.0, -0.65, 0.18]
	var c: Vector3 = e[0]
	var rc: float = e[1]
	var phase: float = e[3]
	var cover: bool = e.size() <= 4
	var outer: bool = not cover and bool(e[4])
	# Limb-cover clusters: two crossed quads, LOD0 only.
	var nq: int = 2 if cover else int(f["quads"])
	# The first quad faces out of the crown (seen face-on from outside, most
	# coverage per area), the second at right angles to it.
	var yaw: float = atan2(c.z, c.x) + r.randf_range(-0.35, 0.35) if Vector2(c.x, c.z).length() > 0.5 else r.randf() * TAU
	var spread: float = rc * 2.0 * float(f["quad_size"]) * r.randf_range(1.24, 1.48)
	var limit := _cluster_card_limit(f)
	var radial := Vector3(cos(yaw), 0.0, sin(yaw))
	var across: Vector3 = radial.cross(Vector3.UP)
	var outward: Vector3 = radial.rotated(across, r.randf_range(-0.54, 0.78))
	var tilt: float = r.randf_range(0.2, 0.98) * (-1.0 if r.randf() < 0.5 else 1.0)
	var side: Vector3 = across.rotated(outward, tilt)
	var cap: Vector3 = side.cross(outward)
	var faces: Array[Vector3] = [outward, side, cap, (outward + side).normalized(), (side - outward).normalized()]
	var branch: Vector3 = radial if cover else e[5]
	var reach: float = 0.0 if cover else clampf(float(e[6]) * 0.60, rc * 0.74, rc * 1.35)
	# Birch tips hang down. On beech and broad spreading crowns the
	# outermost shoots spread in thinner horizontal layers.
	var shoot: Vector3 = branch + radial * 0.5
	shoot.y = shoot.y * float(f["cluster_flat"]) + 0.10 - float(f["hang"]) * 1.36
	var fork_side: float = -1.0 if r.randf() < 0.5 else 1.0
	for qi: int in nq:
		var face: Vector3 = faces[qi]
		var axis: Vector3 = shoot + across * (fork_side if qi == 0 else -fork_side * 0.65)
		axis -= face * axis.dot(face)
		if axis.length_squared() < 0.01:
			axis = cap if qi != 2 else side
		var up: Vector3 = axis.normalized().rotated(face, r.randf_range(-0.53, 0.53))
		# The folded top card hinges on the twig. The side sprays
		# diverge across it, with the second returning along the branch.
		var offset := Vector3.ZERO
		if qi != 2 and not cover:
			offset = branch * (reach * ALONG[qi])
			if qi != 1:
				offset += across * rc * fork_side * r.randf_range(0.34, 0.74)
			else:
				offset += branch.cross(Vector3.UP) * rc * fork_side * 0.22
		var size: float = minf(spread * r.randf_range(0.88, 1.14), limit)
		var base: Vector3 = c + offset - up * size * 0.5
		# Quads 3+ are thinnable below Ultra (veg_crown < 1): their random
		# makes fract(rnd * 17.31) >= 0.5 (the shader's thinning test).
		var rnd: float = r.randf()
		if qi >= 3:
			rnd = (float(r.randi_range(0, 16)) + r.randf_range(0.5, 0.95)) / 17.31
		# Match the terminal twig's sway. Short limb covers sit further in.
		var sway: float = 1.0 if bool(f["v3"]) and not cover else 0.75
		cards.append([base, up, face, size, sway, phase, CARD_CLUSTER, rnd, _idx(st), c, rc, outer, qi, cover])


## A limb from [param a] to [param b]: a polyline of [param segs] segments
## with lateral wobble ([param wob] x the length) and a bow (metres: + arches
## up in the middle, - sags), radius tapering [param ra] -> [param rb].
static func _limb_to(r: RandomNumberGenerator, a: Vector3, b: Vector3, ra: float, rb: float, segs: int, wob: float, bow: float, sway_base: float = 0.3) -> Array:
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var sw := PackedFloat32Array()
	var d: Vector3 = b - a
	var L: float = d.length()
	var side: Vector3 = d.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-6 else Vector3.RIGHT
	var up: Vector3 = side.cross(d).normalized() if L > 1e-3 else Vector3.UP
	for i: int in segs + 1:
		var t: float = float(i) / segs
		var p: Vector3 = a + d * t + Vector3.UP * bow * 4.0 * t * (1.0 - t)
		if i > 0 and i < segs:
			p += (side * r.randf_range(-1.0, 1.0) + up * r.randf_range(-0.5, 0.5)) * wob * L * sin(PI * t)
		pts.append(p)
		rad.append(lerpf(ra, rb, t))
		sw.append(lerpf(sway_base, 1.0, t))
	return [pts, rad, sw]


## Broadleaf primary: a heavy limb with secondaries along its outer part;
## spray clumps at the secondaries (inner ones thinned), branch sprays along
## the limbs, a clump of twig sprays at every tip (the crown shell).
static func _broadleaf_limb(f: Dictionary, v: Dictionary, r: RandomNumberGenerator, y0: float, y1: float, cc: Vector3, start: Vector3, dir: Vector3, length: float,
		r_par: float, phase: float, droop: float, limbs: Array, cards: Array, clumps: Array, st: Dictionary) -> void:
	var rb: float = r_par * float(f["l1_rb"])
	var b: Array = _branch(start, dir, length, int(f["l1_segs"]), droop, float(f["l1_curl"]), rb, 0.03, 0.3)
	limbs.append(_limb(b[0], b[1], b[2], phase, 1))
	var bp: PackedVector3Array = b[0]
	var hang: float = f["hang"]
	var card_len: Vector2 = f["card_len"]
	var blen: Vector2 = f["branch_len"]
	var face_up: float = float(f.get("face_up", 0.0))
	var n2: int = maxi(2, roundi(length * float(f["l2_per_m"])))
	var spread: float = tan(deg_to_rad(float(f["l2_spread"])))
	for s: int in n2:
		var u: float = lerpf(float(f["l2_u0"]), 0.95, (float(s) + r.randf_range(0.0, 0.8)) / n2)
		var a: Array = _at(bp, u)
		var pd: Vector3 = a[1]
		var side: Vector3 = pd.cross(Vector3.UP)
		side = (side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT) * (1.0 if s % 2 == 0 else -1.0)
		var sd: Vector3 = (pd + side * spread * r.randf_range(0.7, 1.2) + Vector3(0.0, float(f["l2_up"]) + r.randf_range(-0.15, 0.25), 0.0)).normalized()
		var sl: float = length * float(f["l2_len"]) * (1.15 - 0.6 * u) * r.randf_range(0.8, 1.15)
		sl = _prune(f, v, y0, y1, a[0], sd, sl, 1.12)
		var sb: Array = _branch(a[0], sd, sl, 1, float(f["l2_droop"]), 0.05, maxf(rb * (1.0 - u) * 0.5, 0.016), 0.008, lerpf(0.3, 1.0, u))
		limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
		var sp: PackedVector3Array = sb[0]
		var tip: Vector3 = sp[sp.size() - 1]
		var rel: float = _rel(f, v, y0, y1, tip)
		# Inner secondaries carry fewer cards (they are hidden by the shell).
		var inner: bool = rel < float(f["inner_rel"])
		if inner and r.randf() > float(f["inner_keep"]):
			continue
		var sw: float = lerpf(0.3, 1.0, u)
		for q: int in int(f["branch_per_l2"]):
			var sq: Array = _at(sp, 0.15 + 0.4 * q)
			cards.append(_spray_card(r, sq[0], sd, cc, hang * 0.6, blen, sw, phase, _idx(st), CARD_BRANCH, face_up))
		for k: int in int(f["twig_per_l2"]):
			var vv: float = lerpf(0.35, 0.85, (float(k) + r.randf_range(0.2, 0.9)) / float(f["twig_per_l2"]))
			var sa: Array = _at(sp, vv)
			cards.append(_spray_card(r, sa[0], sa[1], cc, hang, card_len, sw, phase, _idx(st), CARD_TWIG, face_up, float(f["shell_face"])))
		if not inner:
			for k: int in int(f["tip_twigs"]):
				cards.append(_spray_card(r, tip, (sd + _rand_dir(r) * 0.4).normalized(), cc, hang, card_len, 1.0, phase, _idx(st), CARD_TWIG, face_up, float(f["shell_face"])))
	# Branch sprays along the primary itself and a clump at its tip.
	for k: int in int(f["branch_per_l1"]):
		var vv: float = lerpf(0.35, 0.75, (float(k) + r.randf_range(0.2, 0.8)) / maxf(float(f["branch_per_l1"]), 1.0))
		var pa: Array = _at(bp, vv)
		cards.append(_spray_card(r, pa[0], pa[1], cc, hang * 0.6, blen, lerpf(0.3, 1.0, vv), phase, _idx(st), CARD_BRANCH, face_up))
	var ptip: Vector3 = bp[bp.size() - 1]
	for k: int in int(f["tip_twigs"]) + 1:
		cards.append(_spray_card(r, ptip, (dir + _rand_dir(r) * 0.4).normalized(), cc, hang, card_len, 1.0, phase, _idx(st), CARD_TWIG, face_up, float(f["shell_face"])))


## Crown shell fill: [code]shell_cards[/code] directions spread evenly over
## the sphere (Fibonacci) are cast from the crown centre to the envelope; at
## each hit (pushed in to [code]shell_depth[/code]) a twig spray grows from
## the nearest twig point of the skeleton towards the shell, facing out (a
## whole-branch sprite for [code]shell_branch[/code] of them, else a twig
## spray: real-size leaves; branch sprites cover the most per card). This
## spends cards where the crown is seen (its surface, from the side and from
## above) instead of along the limbs, so the crown reads full.
static func _shell_fill(f: Dictionary, v: Dictionary, r: RandomNumberGenerator, y0: float, y1: float, cc: Vector3, limbs: Array, cards: Array, st: Dictionary) -> void:
	# Attachment points: limb polylines resampled every ~0.5 m (outer half only).
	var pts := PackedVector3Array()
	var sws := PackedFloat32Array()
	var phs := PackedFloat32Array()
	for l: Array in limbs:
		if int(l[4]) < 1:
			continue
		var lp: PackedVector3Array = l[0]
		var lw: PackedFloat32Array = l[2]
		for i: int in lp.size() - 1:
			var seg: float = lp[i].distance_to(lp[i + 1])
			var n: int = maxi(1, ceili(seg / 0.5))
			for k: int in n:
				var q: Vector3 = lp[i].lerp(lp[i + 1], float(k) / n)
				if _rel(f, v, y0, y1, q) < 0.35:
					continue
				pts.append(q)
				sws.append(lerpf(lw[i], lw[i + 1], float(k) / n))
				phs.append(float(l[3]))
		pts.append(lp[lp.size() - 1])
		sws.append(lw[lw.size() - 1])
		phs.append(float(l[3]))
	if pts.is_empty():
		return
	const GC: float = 1.5
	var grid: Dictionary = {}
	for k: int in pts.size():
		var key := Vector3i(floori(pts[k].x / GC), floori(pts[k].y / GC), floori(pts[k].z / GC))
		var arr: PackedInt32Array = grid.get(key, PackedInt32Array())
		arr.append(k)
		grid[key] = arr
	var n_s: int = int(f["shell_cards"])
	var golden: float = PI * (3.0 - sqrt(5.0))
	# Clumped crowns: a rounded sub-crown around the outer end of every
	# primary, [centre, radius]. The crown shell is still filled evenly (full
	# crowns), but each shell point is drawn towards its clump (points far from
	# any clump sink in: shadowed gaps between the clumps) and its card is
	# shaded as part of that clump (lit top, dark underside).
	var shells: Array = []
	if float(f["clump_r"]) > 0.0:
		var R: float = float(f["crown_r"]) * float(v["R"])
		for l: Array in limbs:
			if int(l[4]) != 1:
				continue
			var c: Vector3 = _at(l[0], 0.78)[0]
			var rc: float = R * float(f["clump_r"]) * r.randf_range(0.8, 1.2)
			# Keep the clump inside the crown, and apart from its neighbours.
			var rel: float = _rel(f, v, y0, y1, c)
			if rel > 1.0:
				c = Vector3(c.x / rel, c.y, c.z / rel)
			var dup: bool = false
			for sh: Array in shells:
				if (sh[0] as Vector3).distance_to(c) < (float(sh[1]) + rc) * 0.45:
					dup = true
			if dup:
				continue
			shells.append([c, rc])
	_shell_cards(f, v, r, y0, y1, cc, [cc, 0.0, n_s, false], pts, sws, phs, grid, cards, st, golden, shells)


## Cards on one shell (see [method _shell_fill]); clump cards carry their clump
## (centre, radius) for shading: lit top, dark underside.
static func _shell_cards(f: Dictionary, v: Dictionary, r: RandomNumberGenerator, y0: float, y1: float, cc: Vector3, sh: Array, pts: PackedVector3Array,
		sws: PackedFloat32Array, phs: PackedFloat32Array, grid: Dictionary, cards: Array, st: Dictionary, golden: float, clumps: Array = []) -> void:
	const GC: float = 1.5
	var n_s: int = sh[2]
	var clump: bool = sh[3]
	var centre: Vector3 = sh[0] if clump else cc
	var depth: Vector2 = f["shell_depth"]
	var card_len: Vector2 = f["card_len"]
	var scale: float = float(f["shell_len"])
	var face_up: float = float(f.get("face_up", 0.0))
	var hang: float = f["hang"]
	var blen: Vector2 = f["branch_len"]
	var branch_frac: float = float(f["shell_branch"])
	var off: float = r.randf() * TAU
	for i: int in n_s:
		# Fibonacci sphere direction (clusters: the whole sphere but sparser
		# underneath (the share below the equator is [code]under_share[/code]):
		# seen from below in a stand, the underside must be leaves, not the
		# cluster's core).
		var yy: float = 1.0 - 2.0 * (float(i) + 0.5) / n_s
		if clump:
			var q: float = (float(i) + 0.5) / n_s
			var us: float = float(f["under_share"])
			yy = 1.0 - q / (1.0 - us) if q < 1.0 - us else -(q - (1.0 - us)) / us * 0.92
		var rr: float = sqrt(maxf(1.0 - yy * yy, 0.0))
		var a: float = off + golden * i + r.randf_range(-0.2, 0.2)
		var d := Vector3(cos(a) * rr, yy, sin(a) * rr)
		var target: Vector3
		if clump:
			var rc: float = sh[1]
			target = centre + Vector3(d.x, d.y * float(f["cluster_flat"]), d.z) * rc * r.randf_range(depth.x, depth.y)
			# (The clusters themselves are placed inside the crown envelope;
			# their shells may bulge past it: that is the lumpy outline.)
			if target.y > y1 + rc * 0.3:
				continue
		else:
			# March out to the envelope.
			var lo_s: float = 0.0
			var hi_s: float = (y1 - y0) + float(f["crown_r"]) * 2.0
			for it: int in 14:
				var mid: float = (lo_s + hi_s) * 0.5
				var q: Vector3 = cc + d * mid
				if q.y > y1 or q.y < y0 - 0.3 or _rel(f, v, y0, y1, q) > 1.0:
					hi_s = mid
				else:
					lo_s = mid
			if lo_s < 0.3:
				continue
			target = cc + d * lo_s * r.randf_range(depth.x, depth.y)
		var ck: int = -1
		if not clumps.is_empty():
			var cd: float = INF
			for k: int in clumps.size():
				var dd: float = ((clumps[k] as Array)[0] as Vector3).distance_to(target) / float((clumps[k] as Array)[1])
				if dd < cd:
					cd = dd
					ck = k
			# Far from its clump's surface: sink in (a gap between clumps).
			var cc_k: Vector3 = (clumps[ck] as Array)[0]
			# (Not the crown's top cap: sunk there, it opens a hole over the middle.)
			target = cc_k + (target - cc_k) * lerpf(1.0, 0.72, smoothstep(1.0, 1.8, cd) * (1.0 - smoothstep(0.7, 0.92, d.y)))
		# Nearest attachment point (grid of 1.5 m cells, rings outwards).
		var best: int = -1
		var bd: float = INF
		var gk := Vector3i(floori(target.x / GC), floori(target.y / GC), floori(target.z / GC))
		for ring: int in 6:
			for dx: int in range(-ring, ring + 1):
				for dy: int in range(-ring, ring + 1):
					for dz: int in range(-ring, ring + 1):
						if maxi(absi(dx), maxi(absi(dy), absi(dz))) != ring:
							continue
						for k: int in grid.get(gk + Vector3i(dx, dy, dz), PackedInt32Array()):
							var dd: float = pts[k].distance_squared_to(target)
							if dd < bd:
								bd = dd
								best = k
			if best >= 0 and sqrt(bd) <= ring * GC:
				break
		if best < 0:
			continue
		var type: int = CARD_BRANCH if r.randf() < branch_frac else CARD_TWIG
		var length: float = r.randf_range(blen.x, blen.y) if type == CARD_BRANCH else r.randf_range(card_len.x, card_len.y) * scale
		var from: Vector3 = pts[best]
		var axis: Vector3 = target - from
		var dist: float = axis.length()
		axis = (axis / dist) if dist > 0.05 else (target - centre).normalized()
		# The spray starts on its twig and reaches towards the shell point.
		var reach: float = length * (0.65 if type == CARD_BRANCH else 1.0)
		var base: Vector3 = from if dist <= reach else target - axis * reach
		var out: Vector3 = (target - centre).normalized()
		var up: Vector3 = (axis * 0.7 + out * 0.3 + Vector3.UP * 0.15).normalized()
		if hang > 0.0:
			up = up.lerp((Vector3.DOWN + out * 0.5 + _rand_dir(r) * 0.25).normalized(), hang * r.randf_range(0.5, 1.0)).normalized()
		var face: Vector3 = (out + Vector3.UP * (0.3 + face_up) + _rand_dir(r) * 0.4).normalized()
		if clump:
			# Foliage cluster: the card is shingled over the cluster's surface
			# (its plane near the tangent plane, facing out; the tip lifted out
			# of it so the outline stays leafy), centred on the shell point. Cards
			# cover the cluster instead of radiating from it as fins.
			var on: Vector3 = (target - centre)
			on.y /= maxf(float(f["cluster_flat"]), 0.3)
			on = on.normalized() if on.length_squared() > 1e-6 else Vector3.UP
			var tang: Vector3 = axis - on * axis.dot(on)
			if tang.length_squared() < 1e-3:
				tang = Vector3.UP - on * on.y
			if tang.length_squared() < 1e-3:
				tang = on.cross(Vector3.RIGHT)
			up = (tang.normalized() * 0.78 + on * r.randf_range(0.3, 0.6) + _rand_dir(r) * 0.25).normalized()
			if hang > 0.0:
				up = up.lerp((Vector3.DOWN * 0.8 + on * 0.5 + _rand_dir(r) * 0.25).normalized(), hang * r.randf_range(0.5, 1.0)).normalized()
			face = (on + Vector3.UP * (0.25 + face_up * 0.5) + _rand_dir(r) * 0.35).normalized()
			base = target - up * length * 0.5
		var card: Array = [base, up, face, length, maxf(sws[best], 0.6), phs[best], type, r.randf(), _idx(st)]
		if clump:
			card.append(centre)
			card.append(float(sh[1]))
			card.append(bool(sh[4]) if sh.size() > 4 else true)
		elif ck >= 0:
			card.append((clumps[ck] as Array)[0])
			card.append(float((clumps[ck] as Array)[1]))
		cards.append(card)


static func _idx(st: Dictionary) -> int:
	var i: int = st["card_i"]
	st["card_i"] = i + 1
	return i


## Spruce limb: slopes down low in the crown and up near the top, tip turned
## up. Whole-branch cards along it in pairs rolled to a shallow V (they read
## from above and from the side; the sprites draw the limb's own stem), the
## curtains of hanging branchlets below it (fewer near the top) and a frond
## at the tip.
static func _conifer_limb(f: Dictionary, r: RandomNumberGenerator, start: Vector3, out: Vector3, dir: Vector3, length: float, t: float, r_par: float,
		phase: float, droop: float, limbs: Array, cards: Array, st: Dictionary) -> void:
	var segs: int = 2 if length > 1.3 else 1
	var rb: float = clampf(0.008 + length * 0.01, 0.012, 0.045)
	var bl: Array = _branch(start + out * r_par * 0.6, dir, length, segs, droop, float(f["l1_curl"]), rb, 0.008, 0.3)
	limbs.append(_limb(bl[0], bl[1], bl[2], phase, 1))
	var bp: PackedVector3Array = bl[0]
	var blen: Vector2 = f["branch_len"]
	var card_len: Vector2 = f["card_len"]
	var step: float = float(f.get("branch_step", 1.1))
	var n_b: int = maxi(1, ceili(length / step))
	for k: int in n_b:
		var u: float = (float(k) / n_b) * 0.85
		var a: Array = _at(bp, u)
		var ad: Vector3 = a[1]
		var side: Vector3 = ad.cross(Vector3.UP)
		side = side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT
		var bl_len: float = clampf(length * (1.0 - u) * 1.12, blen.x * 0.45, blen.y)
		# The first card of a limb is a V pair (both sides rolled ~35 degrees),
		# the outer ones alternate sides.
		var rolls: Array = [-0.7, 0.7] if k == 0 else [0.7 if k % 2 == 0 else -0.7]
		for roll: float in rolls:
			var face: Vector3 = (Vector3.UP + side * roll + _rand_dir(r) * 0.2).normalized()
			var up: Vector3 = (ad + side * roll * 0.15 + Vector3(0.0, r.randf_range(-0.08, 0.04), 0.0)).normalized()
			cards.append([a[0], up, face, bl_len, lerpf(0.35, 1.0, u), phase, CARD_BRANCH, r.randf(), _idx(st)])
	# Hanging branchlets (the curtains of a Norway spruce) and the tip frond.
	var nf: int = maxi(1, roundi(length * float(f["hang_frac"]) * (1.2 - t * 0.7) / float(f["frond_step"])))
	for k: int in nf:
		var u: float = lerpf(0.3, 0.95, (float(k) + r.randf_range(0.2, 0.8)) / nf)
		var a: Array = _at(bp, u)
		var bdir: Vector3 = a[1]
		var side: Vector3 = bdir.cross(Vector3.UP).normalized() * (1.0 if k % 2 == 0 else -1.0)
		var up: Vector3 = (Vector3.DOWN * 0.85 + bdir * 0.3 + side * 0.3 + _rand_dir(r) * 0.15).normalized()
		var face: Vector3 = (out + side * 0.5 + _rand_dir(r) * 0.3).normalized()
		cards.append([a[0], up, face, r.randf_range(card_len.x, card_len.y) * lerpf(1.0, 0.8, t), lerpf(0.35, 1.0, u), phase, CARD_TWIG, r.randf(), _idx(st)])
	var tip: Array = _at(bp, 1.0)
	cards.append([tip[0], ((tip[1] as Vector3) + Vector3.UP * 0.15 + _rand_dir(r) * 0.15).normalized(), (Vector3.UP + out * 0.4 + _rand_dir(r) * 0.3).normalized(),
		r.randf_range(card_len.x, card_len.y) * lerpf(1.0, 0.8, t), 1.0, phase, CARD_TWIG, r.randf(), _idx(st)])


## Pine limb: upturned, with a few side shoots; needle tufts clumped at the
## shoot ends around a small dark core. Store the primary tip on the
## branch card and mark its leading tuft for the LOD1 pair (index 9).
static func _pine_limb(f: Dictionary, r: RandomNumberGenerator, start: Vector3, out: Vector3, dir: Vector3, length: float, t: float, phase: float, droop: float,
		limbs: Array, cards: Array, clumps: Array, st: Dictionary) -> void:
	var bl: Array = _branch(start, dir, length, int(f["l1_segs"]), droop, float(f["l1_curl"]), clampf(0.015 + length * 0.012, 0.02, 0.06), 0.01, 0.3)
	limbs.append(_limb(bl[0], bl[1], bl[2], phase, 1))
	var pa: Array = _at(bl[0], 0.3)
	var pbl: Vector2 = f["branch_len"]
	var card_len: Vector2 = f["card_len"]
	cards.append([pa[0], ((pa[1] as Vector3) + Vector3.UP * 0.2).normalized(), (Vector3.UP + out * 0.4 + _rand_dir(r) * 0.3).normalized(),
		clampf(length * 0.85, pbl.x * 0.6, pbl.y), 0.6, phase, CARD_BRANCH, r.randf(), _idx(st), bl[0][-1]])
	var tips: Array = [[bl[0], 1.0]]
	var n_side: int = 2 if length > 1.5 else 1
	for s: int in n_side:
		var u: float = r.randf_range(0.45, 0.8)
		var a: Array = _at(bl[0], u)
		var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP).normalized() * (1.0 if s == 0 else -1.0)
		var sd: Vector3 = ((a[1] as Vector3) + side * r.randf_range(0.5, 1.0) + Vector3.UP * 0.3).normalized()
		var sb: Array = _branch(a[0], sd, length * r.randf_range(0.3, 0.45), 1, 0.1, 0.4, 0.02, 0.008, lerpf(0.3, 1.0, u))
		limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
		tips.append([sb[0], lerpf(0.3, 1.0, u)])
	for tp: Array in tips:
		var pts: PackedVector3Array = tp[0]
		var tip: Vector3 = pts[pts.size() - 1]
		var tdir: Vector3 = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		# A tuft clump: shoots radiating up and out around the shoot end, each
		# facing out of the clump (a pom-pom that reads from every side).
		var n_t: int = 3 if pts.size() > 2 else 2
		var spin: float = r.randf() * TAU
		for k: int in n_t:
			var a: Array = _at(pts, 1.0 - 0.12 * k)
			var ang: float = spin + TAU * float(k) / n_t
			var radial: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
			var up: Vector3 = (tdir * 0.7 + Vector3.UP * 0.5 + radial * 0.6 + _rand_dir(r) * 0.25).normalized()
			var face: Vector3 = (radial + out * 0.5 + Vector3.UP * 0.3 + _rand_dir(r) * 0.3).normalized()
			cards.append([a[0], up, face, r.randf_range(card_len.x, card_len.y), float(tp[1]), phase, CARD_TWIG, r.randf(), _idx(st), n_t == 3 and k == 0])


# --- shrubs and palms -----------------------------------------------------------------

## Shrub: many stems from the root, spread by [code]stem_spread[/code] (0
## upright, > 1 creeping), with side shoots; foliage like a broadleaf limb.
static func _shrub(f: Dictionary, v: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var limbs: Array = []
	var cards: Array = []
	var clumps: Array = []
	var y0: float = H * float(v["base"])
	var cc := Vector3(0.0, H * 0.5, 0.0)
	var st: Dictionary = {"card_i": 0}
	var n: int = maxi(3, roundi(float(f["stems"]) * float(v["n"])))
	var spread: float = f["stem_spread"]
	var card_len: Vector2 = f["card_len"]
	var blen: Vector2 = f["branch_len"]
	var face_up: float = float(f.get("face_up", 0.0))
	for s: int in n:
		var yaw: float = float(s) * 2.39996 + r.randf_range(-0.3, 0.3)
		var out := Vector3(cos(yaw), 0.0, sin(yaw))
		var dir: Vector3 = (out * spread * r.randf_range(0.6, 1.3) + Vector3.UP).normalized()
		var phase: float = r.randf()
		# A creeping stem reaches the crown radius, an upright one the height.
		var reach: float = lerpf(H, float(f["crown_r"]) * float(v["R"]), clampf(spread * 0.6, 0.0, 1.0))
		var length: float = reach * r.randf_range(0.8, 1.05) * (1.0 + float(v["asym"]) * cos(yaw - float(v["asym_yaw"])))
		var stem: Array = _branch(out * 0.06, dir, length, 3, float(f["l1_droop"]) * float(v["droop"]), 0.0, clampf(H * 0.009, 0.01, 0.04), 0.006, 0.0)
		limbs.append(_limb(stem[0], stem[1], stem[2], phase, 1))
		var sp0: PackedVector3Array = stem[0]
		if int(f["branch_per_l1"]) > 0:
			var sa: Array = _at(sp0, 0.4)
			cards.append(_spray_card(r, sa[0], sa[1], cc, float(f["hang"]), blen, 0.5, phase, _idx(st), CARD_BRANCH, face_up))
		var paths: Array = [sp0]
		var n2: int = maxi(1, roundi(length * float(f["l2_per_m"])))
		for k: int in n2:
			var a: Array = _at(sp0, lerpf(0.35, 0.85, (float(k) + r.randf_range(0.0, 0.8)) / n2))
			var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP)
			side = (side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT) * (1.0 if k % 2 == 0 else -1.0)
			var sd: Vector3 = ((a[1] as Vector3) + side * tan(deg_to_rad(float(f["l2_spread"]))) + out * 0.3 + Vector3.UP * float(f["l2_up"])).normalized()
			var sb: Array = _branch(a[0], sd, length * float(f["l2_len"]), 1, float(f["l2_droop"]), 0.0, 0.012, 0.005, 0.5)
			limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
			paths.append(sb[0])
		for pi: int in paths.size():
			var pp: PackedVector3Array = paths[pi]
			var n_c: int = (2 if pi == 0 else int(f["twig_per_l2"]))
			for k: int in n_c:
				var vv: float = lerpf(0.35, 0.9, (float(k) + r.randf_range(0.2, 0.9)) / n_c)
				var a: Array = _at(pp, vv)
				cards.append(_spray_card(r, a[0], a[1], cc, float(f["hang"]), card_len, lerpf(0.3, 1.0, vv), phase, _idx(st), CARD_TWIG, face_up, float(f["shell_face"])))
			for k: int in int(f["tip_twigs"]):
				cards.append(_spray_card(r, pp[pp.size() - 1], (dir + _rand_dir(r) * 0.4).normalized(), cc, float(f["hang"]), card_len, 1.0, phase, _idx(st), CARD_TWIG, face_up, float(f["shell_face"])))
	if int(f["shell_cards"]) > 0:
		_shell_fill(f, v, r, y0, H, cc, limbs, cards, st)
	return {"limbs": limbs, "cards": cards, "clumps": clumps, "height": H, "trunk_radius": 0.0, "trunk_height": 0.0}


## Palm: a slender curved trunk and a crown of arching fronds; each frond is a
## pinnate pair of leaf-spray rows (cards angled up from the rachis on both
## sides, a V seen end-on), the oldest fronds hanging.
static func _palm(f: Dictionary, v: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var limbs: Array = []
	var cards: Array = []
	var st: Dictionary = {"card_i": 0}
	var tr: Array = _trunk(r, H * 0.9, float(f["r0"]), int(f["trunk_segs"]), float(f["lean"]) * float(v["lean"]), float(f["taper"]), float(f["flare"]))
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var tp: PackedVector3Array = tr[0]
	var crown: Vector3 = tp[tp.size() - 1]
	var n: int = maxi(8, roundi(float(f["l1_n"]) * float(v["n"])))
	var blen: Vector2 = f["branch_len"]
	var card_len: Vector2 = f["card_len"]
	for i: int in n:
		var age: float = float(i) / n
		var yaw: float = float(i) * 2.39996 + r.randf_range(-0.25, 0.25)
		var pt: float = deg_to_rad(lerpf(62.0, -10.0, age) + r.randf_range(-8.0, 8.0))
		var dir := Vector3(cos(yaw) * cos(pt), sin(pt), sin(yaw) * cos(pt))
		var length: float = float(f["crown_r"]) * float(v["R"]) * r.randf_range(0.85, 1.1) * lerpf(0.8, 1.1, age)
		var phase: float = r.randf()
		var fr: Array = _branch(crown, dir, length, 4, lerpf(0.45, 0.95, age) * float(v["droop"]), 0.0, 0.05, 0.012, 0.5)
		limbs.append(_limb(fr[0], fr[1], fr[2], phase, 1))
		var fp: PackedVector3Array = fr[0]
		if bool(f.get("legacy_palm", false)):
			# main 02bea1f (diagnosis: VegetationMeshGen.legacy): two rows of
			# leaf sprays per step along the rachis.
			var nk0: int = maxi(2, roundi(length / 1.4))
			for k: int in nk0:
				var u: float = lerpf(0.12, 0.7, float(k) / maxf(nk0 - 1, 1))
				var a: Array = _at(fp, u)
				var rd: Vector3 = a[1]
				var side: Vector3 = rd.cross(Vector3.UP)
				side = side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT
				for sgn: float in [-1.0, 1.0]:
					var face: Vector3 = (Vector3.UP * 0.8 - side * sgn * 0.55).normalized()
					var up: Vector3 = (rd + side * sgn * 0.25).normalized()
					cards.append([a[0], up, face, minf(r.randf_range(blen.x, blen.y), length * (1.0 - u) * 1.1 + 0.4), lerpf(0.5, 1.0, u), phase, CARD_BRANCH, r.randf(), _idx(st)])
			continue
		# Frond: scanned pinnate frond sections (leaflets on both sides of the
		# rachis, palm_fronds atlas) chained along the arching rachis, two per
		# step rolled to a shallow V (the leaflets' keel seen end-on).
		var step: float = 0.85
		var nk: int = maxi(2, roundi(length / step))
		for k: int in nk:
			var u: float = (float(k) + 0.1) / nk
			var a: Array = _at(fp, u)
			var rd: Vector3 = a[1]
			var side: Vector3 = rd.cross(Vector3.UP)
			side = side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT
			var seg: float = length * (1.0 - u) + 0.3
			for sgn: float in [-1.0, 1.0]:
				var face: Vector3 = (Vector3.UP * 0.85 + side * sgn * 0.45 + _rand_dir(r) * 0.1).normalized()
				var big: bool = k == 0 and seg > blen.x
				var ln: float = minf(r.randf_range(blen.x, blen.y), seg) if big else minf(r.randf_range(card_len.x, card_len.y), seg)
				cards.append([a[0], rd, face, maxf(ln, card_len.x * 0.7), lerpf(0.5, 1.0, u), phase, CARD_BRANCH if big else CARD_TWIG, r.randf(), _idx(st)])
	return {"limbs": limbs, "cards": cards, "clumps": [], "height": H, "trunk_radius": float(f["r0"]), "trunk_height": H * 0.85}


# --- meshes from a skeleton -------------------------------------------------------------

const _ENV_RINGS: int = 10
const _ENV_SECT: int = 12
const _ENV_GRID: int = 8


## The measured foliage envelope of a skeleton (from its card bases and
## tips): per height ring and sector the 85th-percentile radius, and per XZ
## grid cell the highest foliage point. Used for AO, crown normals and the
## core; LOD-independent so both LODs shade alike.
static func envelope(sk: Dictionary) -> Dictionary:
	var pts := PackedVector3Array()
	for c: Array in sk["cards"]:
		var b: Vector3 = c[0]
		var u: Vector3 = (c[1] as Vector3).normalized()
		pts.append(b)
		pts.append(b + u * float(c[3]) * 0.6)
		pts.append(b + u * float(c[3]))
	var lo: float = INF
	var hi: float = -INF
	var ext: float = 0.3
	for p: Vector3 in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
		ext = maxf(ext, maxf(absf(p.x), absf(p.z)))
	if pts.is_empty():
		return {}
	hi = maxf(hi, lo + 0.2)
	var bins: Array = []
	for i: int in _ENV_RINGS * _ENV_SECT:
		bins.append(PackedFloat32Array())
	var top := PackedFloat32Array()
	top.resize(_ENV_GRID * _ENV_GRID)
	top.fill(-INF)
	for p: Vector3 in pts:
		var ring: int = clampi(int((p.y - lo) / (hi - lo) * _ENV_RINGS), 0, _ENV_RINGS - 1)
		var sect: int = posmod(int(floor((atan2(p.z, p.x) / TAU + 0.5) * _ENV_SECT)), _ENV_SECT)
		var bin: PackedFloat32Array = bins[ring * _ENV_SECT + sect]
		bin.append(Vector2(p.x, p.z).length())
		bins[ring * _ENV_SECT + sect] = bin   # packed arrays in an Array are values
		var gi: int = _grid_i(p, ext)
		top[gi] = maxf(top[gi], p.y)
	var rad := PackedFloat32Array()
	rad.resize(_ENV_RINGS * _ENV_SECT)
	for ring: int in _ENV_RINGS:
		var sum: float = 0.0
		var n: int = 0
		for sect: int in _ENV_SECT:
			var b: PackedFloat32Array = bins[ring * _ENV_SECT + sect]
			if b.is_empty():
				rad[ring * _ENV_SECT + sect] = -1.0
				continue
			b.sort()
			var v: float = b[mini(int(b.size() * 0.85), b.size() - 1)]
			rad[ring * _ENV_SECT + sect] = v
			sum += v
			n += 1
		for sect: int in _ENV_SECT:
			if rad[ring * _ENV_SECT + sect] < 0.0:
				rad[ring * _ENV_SECT + sect] = sum / n * 0.8 if n > 0 else 0.3
	# Grid cells without foliage take the highest foliage of their neighbours
	# (no false "open top" over the crown's middle: main set them to the crown
	# bottom, so a gap in the cards lit everything below it); cells with no
	# foliage around them (outside the crown) keep the bottom.
	var filled: PackedFloat32Array = top.duplicate()
	for gz: int in _ENV_GRID:
		for gx: int in _ENV_GRID:
			var i: int = gz * _ENV_GRID + gx
			if top[i] != -INF:
				continue
			var best: float = -INF
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var x: int = gx + dx
					var z: int = gz + dz
					if x >= 0 and z >= 0 and x < _ENV_GRID and z < _ENV_GRID:
						best = maxf(best, top[z * _ENV_GRID + x])
			filled[i] = best if best != -INF else lo
	top = filled
	return {"lo": lo, "hi": hi, "rad": rad, "top": top, "ext": ext}


static func _grid_i(p: Vector3, ext: float) -> int:
	var gx: int = clampi(int((p.x / ext * 0.5 + 0.5) * _ENV_GRID), 0, _ENV_GRID - 1)
	var gz: int = clampi(int((p.z / ext * 0.5 + 0.5) * _ENV_GRID), 0, _ENV_GRID - 1)
	return gz * _ENV_GRID + gx


## Envelope radius at a point's height and direction (bilinear in ring/sector).
static func env_radius(e: Dictionary, p: Vector3) -> float:
	var rad: PackedFloat32Array = e["rad"]
	var fy: float = clampf((p.y - float(e["lo"])) / (float(e["hi"]) - float(e["lo"])) * _ENV_RINGS - 0.5, 0.0, _ENV_RINGS - 1.0)
	var fa: float = (atan2(p.z, p.x) / TAU + 0.5) * _ENV_SECT - 0.5
	var r0: int = mini(int(fy), _ENV_RINGS - 2)
	var ty: float = fy - r0
	var s0: int = posmod(int(floor(fa)), _ENV_SECT)
	var s1: int = (s0 + 1) % _ENV_SECT
	var ta: float = fa - floor(fa)
	var a: float = lerpf(rad[r0 * _ENV_SECT + s0], rad[r0 * _ENV_SECT + s1], ta)
	var b: float = lerpf(rad[(r0 + 1) * _ENV_SECT + s0], rad[(r0 + 1) * _ENV_SECT + s1], ta)
	return maxf(lerpf(a, b, ty), 0.15)


## Depth in the crown, 0 on the shell (seen from the side or from above) to
## 1 deep inside.
static func crown_depth(e: Dictionary, p: Vector3) -> float:
	var span: float = float(e["hi"]) - float(e["lo"])
	var d_side: float = clampf(1.0 - Vector2(p.x, p.z).length() / env_radius(e, p), 0.0, 1.0)
	var top: float = (e["top"] as PackedFloat32Array)[_grid_i(p, float(e["ext"]))]
	var d_top: float = clampf((top - p.y) / maxf(span * 0.45, 0.5), 0.0, 1.0)
	return minf(d_side, d_top)


## Vertex AO from the depth in the crown: lit shell, dark interior, the lower
## crown a little darker (light comes from above).
static func crown_ao(e: Dictionary, p: Vector3) -> float:
	var d: float = crown_depth(e, p)
	var v: float = clampf((p.y - float(e["lo"])) / maxf(float(e["hi"]) - float(e["lo"]), 0.1), 0.0, 1.0)
	return lerpf(1.0, 0.26, pow(d, 0.8)) * lerpf(0.74, 1.0, minf(v * 1.4, 1.0))


## Crown normal: outwards from the axis, turning up near the crown top.
static func crown_normal(e: Dictionary, p: Vector3) -> Vector3:
	var radial := Vector3(p.x, 0.0, p.z)
	radial = radial.normalized() if radial.length_squared() > 1e-4 else Vector3.ZERO
	var top: float = (e["top"] as PackedFloat32Array)[_grid_i(p, float(e["ext"]))]
	var span: float = float(e["hi"]) - float(e["lo"])
	var w_top: float = 1.0 - clampf((top - p.y) / maxf(span * 0.25, 0.4), 0.0, 1.0)
	return (radial * (1.0 - w_top * 0.6) + Vector3.UP * (0.3 + w_top)).normalized()


## Keep the support all the way to an outer leaf cluster. Omitting the
## secondaries at 60 m left isolated foliage against bright sky. Two crossed
## tapers share the twig's endpoints, bark UV scale, wind phase and sway.
static func _far_fork(mesh: MeshAccum, limb: Array, tag: float, minimum: float) -> void:
	var path: PackedVector3Array = limb[0]
	var radii: PackedFloat32Array = limb[1]
	var sway: PackedFloat32Array = limb[2]
	var start: Vector3 = limb[5]
	var axis: Vector3 = path[-1] - start
	var length: float = axis.length()
	if length < 1e-5:
		return
	axis /= length
	var across: Vector3 = axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var radius: float = minf(maxf(minimum, radii[0]), length * 0.5)
	var base := Color(sway[0], 0.0, limb[3], 0.48)
	var tip := Color(sway[-1], 0.0, limb[3], 0.62)
	for k: int in 2:
		var n: Vector3 = axis.cross(across)
		var first: int = mesh.vcount()
		mesh.add_vertex_t(start - across * radius, n, across, -1.0, Vector2.ZERO, Vector2(tag, radii[0]), base)
		mesh.add_vertex_t(start + across * radius, n, across, -1.0, Vector2(2.0 * radius, 0), Vector2(tag, radii[0]), base)
		mesh.add_vertex_t(path[-1], n, across, -1.0, Vector2(radius, length), Vector2(tag, radii[-1]), tip)
		mesh.add_tri(first, first + 1, first + 2)
		across = n


## One triangle per pine bough in the middle distance. The taper
## reaches zero inside the foliage. Turn the strip upright for side views.
static func _add_shoot(acc: MeshAccum, a: Vector3, b: Vector3, radius: float, sway: float, tip_sway: float, phase: float, e: Dictionary, tag: float) -> void:
	var dir: Vector3 = (b - a).normalized()
	var normal: Vector3 = dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var width: Vector3 = normal.cross(dir)
	var r: float = maxf(radius, 0.03)
	var col := Color(sway, 0.0, phase, crown_ao(e, a) * 0.6)
	var base: int = acc.vcount()
	acc.add_vertex_t(a - width * r, normal, width, -1.0, Vector2.ZERO, Vector2(tag, radius), col)
	acc.add_vertex_t(a + width * r, normal, width, -1.0, Vector2(2.0 * r, 0.0), Vector2(tag, radius), col)
	acc.add_vertex_t(b, normal, width, -1.0, Vector2(r, a.distance_to(b)), Vector2(tag, 0.01), Color(tip_sway, 0.0, phase, crown_ao(e, b) * 0.6))
	acc.add_tri(base, base + 1, base + 2)


## [param lod]: 0, 1, or 2 = the near shadow caster (primary limbs and half
## its cards grown 1.2x, no core: fewer alpha-tested fragments in the shadow
## passes for nearly the same dappled shadow).
static func build_from(sk: Dictionary, f: Dictionary, lod: int) -> Dictionary:
	var bark := MeshAccum.new()
	bark.extra = true
	var leaves := MeshAccum.new()
	leaves.extra = true
	var core := MeshAccum.new()
	core.extra = true
	var variant: int = int(sk.get("variant", 0))
	var vtag: float = 4.0 * variant
	var sprites: Array[Dictionary] = VegetationAssets.sprites(str(f["atlas"]))
	var tile_u: float = VegetationAssets.bark_tile_m(str(f["bark"])).x
	if not sk.has("envelope"):
		sk["envelope"] = envelope(sk)   # once per skeleton (both LODs)
	var e: Dictionary = sk["envelope"]
	# Spend the two extra triangles on the sunlit upper third of the crown.
	# Bending every horizontal card would exceed the tropical LOD0 budget.
	var dome_y: float = lerpf(e["lo"], e["hi"], 2.0 / 3.0) if not e.is_empty() else INF
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c: Array in sk["cards"]:
		lo = lo.min(c[0])
		hi = hi.max(c[0])
	var crown_c: Vector3 = (lo + hi) * 0.5
	var crown_r: Vector3 = ((hi - lo) * 0.5).max(Vector3(0.8, 0.8, 0.8))
	var pine_lod: bool = lod == 1 and str(f["foliage"]) == "tufts"
	# LOD1 clustered crowns keep the scaffold and a tapered strip to
	# each main spray. Losing those connections leaves floating foliage.
	var spray_lod: bool = lod == 1 and int(f["quads"]) > 0
	for l: Array in sk["limbs"]:
		var level: int = l[4]
		if spray_lod and l.size() > 5:
			_far_fork(bark, l, vtag, f["far_fork_radius"])
			continue
		if not (pine_lod and level == 1) and lod >= 1 and (level > 1 or (level == 1 and not bool(f["lod1_limbs"]))):
			continue
		if level > 0 and not bool(f["limb_tubes"]):
			continue   # the branch sprites draw their own stems
		var pts: PackedVector3Array = l[0]
		var rad: PackedFloat32Array = l[1]
		var sw: PackedFloat32Array = l[2]
		if pine_lod and level == 1:
			_add_shoot(bark, pts[0], pts[-1], rad[0], sw[0], sw[-1], float(l[3]), e, vtag)
			continue
		if lod >= 1 and pts.size() > 3:
			var p2 := PackedVector3Array()
			var r2 := PackedFloat32Array()
			var s2 := PackedFloat32Array()
			for i: int in pts.size():
				if i % 2 == 0 or i == pts.size() - 1:
					p2.append(pts[i])
					r2.append(rad[i])
					s2.append(sw[i])
			pts = p2
			rad = r2
			sw = s2
		var sides: int
		if level == 0:
			sides = 10 if lod == 0 else 6
		elif level == 1:
			sides = int(f["limb_sides"]) if lod == 0 else 3
		else:
			sides = 3
		var ao := PackedFloat32Array()
		var lo_y: float = float(e.get("lo", 1e9))
		for p: Vector3 in pts:
			var below: float = clampf(0.55 + p.y / maxf(lo_y, 1.0) * 0.45, 0.55, 1.0)
			# Limbs run under the leaves of their own branch: shaded below the
			# crown AO of their position (they read as pale sticks otherwise).
			ao.append(below if (level == 0 and p.y < lo_y) or e.is_empty() else minf(below, crown_ao(e, p) * (0.6 if level > 0 else 1.0)))
		var first: int = bark.vcount()
		bark.add_bark_tube(pts, rad, sides, sw, float(l[3]), tile_u, ao)
		_tag(bark, first, vtag)
	# Foliage cards.
	var n_cards: int = 0
	var cmin: float = INF
	var cmax: float = 0.0
	var every: int = int(f["lod1_every"])
	var grow: float = float(f["lod1_scale"])
	var crown_w: float = float(f["crown_w"])
	var grow_b: float = float(f["lod1_branch_scale"])
	var b_every: int = int(f["lod1_branch_every"])
	var by_kind: Array = [[], [], []]   # 0 branch sprites, 1 twig sprites, 2 leaf clusters
	var core_k: float = float(f["core"])
	var has_core: bool = core_k > 0.0 and not e.is_empty()
	var clustered: bool = int(f["clusters"]) > 0 and not (sk.get("clumps", []) as Array).is_empty()
	for sp: Dictionary in sprites:
		(by_kind[0 if sp["kind"] == "branch" else (2 if sp["kind"] == "cluster" else 1)] as Array).append(sp)
	for c: Array in sk["cards"]:
		var base: Vector3 = c[0]
		var up: Vector3 = c[1]
		var length: float = c[3]
		var type: int = c[6]
		if type == CARD_CLUSTER:
			# LOD1 keeps the same three outer sprays as High. Omit
			# extra covers there to pay for crossed branch supports.
			var qi: int = c[12]
			var cover: bool = c.size() > 13 and bool(c[13])
			# Both crossed cards hide a limb at LOD0. Only inner crown
			# masses can lose their perpendicular card behind the shell.
			var inner: bool = not cover and not bool(c[11])
			# Crown-shaded crowns: the near shadow caster is the near-horizontal
			# quad of each mass (seen from a high sun it covers most), never
			# dissolved; inner masses (a dark backdrop) have no perpendicular
			# quad at any LOD.
			var sh_skip: bool = qi != 2 if bool(f["v3"]) else qi != 0
			if bool(f["v3"]) and inner and (qi == 1 or lod >= 1):
				continue
			if (lod == 1 and (qi >= 3 or cover or (inner and qi != 2 and bool(f["lod1_inner_thin"])))) or (lod == 2 and (sh_skip or cover)):
				continue
		elif pine_lod:
			# The old global stride could miss entire whorls of branches.
			# Keep one branch and one tip fan per primary. The branch card
			# reaches along the wood and overlaps the base of the fan.
			if type == CARD_BRANCH:
				var to_tip: Vector3 = c[9] - base
				up = to_tip.normalized()
				length = clampf(to_tip.length() * 1.15 + 0.75, 1.5, 5.4)
			else:
				if not bool(c[9]):
					continue
				base -= up * length * 0.80
				length *= 2.2
		elif lod >= 1:
			# LOD 2 (near shadow caster): half of LOD1's cards (clustered crowns: a
			# third), grown a little more.
			var k: int = (3 if clustered else 2) if lod == 2 else 1
			var gs: float = (1.35 if clustered else 1.2) if lod == 2 else 1.0
			var g: float = grow_b * gs
			if type == CARD_BRANCH and int(c[8]) % (b_every * k) != 0:
				continue
			if type == CARD_TWIG:
				if int(c[8]) % (every * k) != 0:
					continue
				g = grow * gs
			# Grown about the card centre so the crown keeps its size.
			base -= up.normalized() * length * (g - 1.0) * 0.5
			length *= g
		var rnd: float = c[7]
		# Cards deep inside a cored crown are hidden by the core: most are
		# dropped (fewer alpha-tested fragments behind the shell).
		if has_core and fmod(rnd * 31.0, 1.0) < 0.75:
			var mid: Vector3 = base + up.normalized() * length * 0.5
			if clustered:
				# Inside its own cluster's core (hidden by it).
				if c.size() > 10:
					var q: Vector3 = (mid - (c[9] as Vector3)) / maxf(float(c[10]), 0.1)
					q.y /= float(f["cluster_flat"])
					if q.length() < core_k * 0.8:
						continue
			elif crown_depth(e, mid) > maxf(core_k * 0.9, 0.55):
				continue
		var list: Array = by_kind[type] if not (by_kind[type] as Array).is_empty() else sprites
		var spr: Dictionary = list[int(rnd * 997.0) % list.size()]
		if type == CARD_CLUSTER:
			spr = list[int(f["cluster_cell"]) % list.size()]
		var col := Color(float(c[4]), 1.0, float(c[5]), 1.0)
		var first: int = leaves.vcount()
		if type == CARD_CLUSTER:
			# Centred on the cluster: the sprite's base sits below the mass.
			base += up.normalized() * length * (0.5 - _cluster_centre_frac(spr))
		var v3q: bool = type == CARD_CLUSTER and bool(f["v3"])
		# Give exposed horizontal cards a rounded dome at LOD0. The other
		# cards fold across a diagonal of the cheaper four-triangle fan.
		var dome: bool = lod == 0 and v3q and bool(c[11]) and int(c[12]) == 2 and (c[9] as Vector3).y >= dome_y
		leaves.add_sprite_card(spr, base, up, c[2], length, crown_c, crown_r, 0.0, col, rnd, fmod(rnd * 13.0, 1.0) > 0.5, dome)
		# LOD0 cards of cored crowns can be thinned by the crown-density setting
		# (open crowns, e.g. pine's tuft clumps, would show their limbs)
		# (veg_crown: UV2.y >= 2 marks them, see foliage_inc). Clustered crowns:
		# only the cards of the inner clusters (seen through the outer ones);
		# the outer masses keep their branch sprays, or High's half density
		# turns them to lace over their cores.
		var thin: bool = float(f["core"]) >= 0.5 and not clustered
		if type == CARD_CLUSTER:
			# Quads 3+ (the diagonal ones): drawn at Ultra only.
			thin = int(c[12]) >= 3
		elif clustered and c.size() > 11:
			# Inner clusters: every card; outer ones: the small twig cards and
			# 60 % of the big branch sprays (the rest keep the masses' coverage
			# and outline).
			thin = not bool(c[11]) or type == CARD_TWIG or fmod(rnd * 7.31, 1.0) < 0.6
		if lod == 0 and thin:
			for i: int in range(first, leaves.vcount()):
				leaves.uv2s[i] = Vector2(leaves.uv2s[i].x, leaves.uv2s[i].y + 2.0)
		if v3q:
			var bend: float = f["bend"] if dome else f["fan_fold"]
			_shape_crown_quad(leaves, first, e, vtag + PART_LEAF, c, length, crown_c, crown_r, bend, float(f["crown_n"]), rnd)
		elif c.size() > 10:
			_shade_clump_card(leaves, first, e, crown_w, vtag + PART_LEAF, c[9], float(c[10]))
		else:
			_shade_card(leaves, first, e, crown_w, vtag + PART_LEAF)
		if v3q and int(c[12]) == 0 and bool(c[11]) and not (c.size() > 13 and bool(c[13])) and lod < 2:
			# One-sided outward quad, crown-shaded: the culling direction (out of
			# the crown at the mass) goes into the tangent. The shader recovers
			# the scan's axes from the UV derivatives: UV2.y + 4 + 16.
			var qc0: Vector3 = c[9]
			var cdir: Vector3 = ((qc0 - crown_c) / crown_r).normalized()
			for i: int in range(first, leaves.vcount()):
				leaves.tangents[i * 4] = cdir.x
				leaves.tangents[i * 4 + 1] = cdir.y
				leaves.tangents[i * 4 + 2] = cdir.z
				leaves.uv2s[i] = Vector2(leaves.uv2s[i].x, leaves.uv2s[i].y + 4.0)
		elif type == CARD_CLUSTER and not bool(f["v3"]) and int(c[12]) == 0 and bool(c[11]) and not (c.size() > 13 and bool(c[13])) and lod < 2:
			# The outward quad of a crown cluster is one-sided (foliage_inc: the
			# crown's far half is culled per view): one normal for the whole
			# quad, out of the cluster and the crown at its centre (UV2.y + 4).
			var qc: Vector3 = c[9]
			var on: Vector3 = Vector3(qc.x, 0.0, qc.z).normalized() + (c[2] as Vector3).normalized() * 2.0
			on = on.normalized() if on.length_squared() > 1e-6 else Vector3.UP
			for i: int in range(first, leaves.vcount()):
				leaves.normals[i] = on
				leaves.uv2s[i] = Vector2(leaves.uv2s[i].x, leaves.uv2s[i].y + 4.0)
		if type == CARD_CLUSTER and not (v3q and lod == 2):
			# Leaf-cluster quad (foliage_inc: dissolves edge-on): UV2.y + 8;
			# crown-shaded ones + 16 (tangent reserved for culling).
			# (Not in the v3 shadow caster: seen from the sun its quads would
			# dissolve and the canopy's shade thin out.)
			for i: int in range(first, leaves.vcount()):
				leaves.uv2s[i] = Vector2(leaves.uv2s[i].x, leaves.uv2s[i].y + (24.0 if v3q else 8.0))
		n_cards += 1
		cmin = minf(cmin, length)
		cmax = maxf(cmax, length)
	# Crown core: a dark opaque hull inside the shell.
	# (Not in the near shadow caster: a large alpha-tested hull in every shadow
	# cascade cost more than it adds to a dappled shadow.)
	if float(f["core"]) > 0.0 and not e.is_empty() and lod < 2:
		if clustered:
			# One small core per foliage cluster (LOD0 6 x 2 rings, LOD1 4 x 2).
			var ci: int = 0
			for cl: Array in sk["clumps"]:
				_add_cluster_core(core, e, cl[0], float(cl[1]), float(cl[2]), minf(float(f["core"]) * (1.0 if lod == 0 else float(f["core_lod1"])), 0.85), f["cluster_core_ao"], vtag, 6 if lod == 0 else 4, 2, 0.75 if lod == 0 else 0.35, ci)
				ci += 1
		elif pine_lod or (lod == 1 and str(f["foliage"]) == "conifer"):
			# Needle branches carry more of the silhouette. Spend the
			# saved hull triangles there, leaving light between pine limbs.
			_add_core(core, e, float(f["core"]) * (0.68 if pine_lod else 1.0), f["core_ao"], vtag, 6, 4, 0.25)
		else:
			# LOD0 trees: a finer hull that follows the lobes; LOD1 (60-200 m) and
			# shrubs: 8 x 6. UV2.y 0.5 = LOD0 core, 0.25 = LOD1 (the shader skips
			# the leaf-cell detail there).
			var fine: bool = str(f["habit"]) != "shrub" and lod == 0
			_add_core(core, e, float(f["core"]), f["core_ao"], vtag, 12 if fine else 8, 7 if fine else 6, 0.5 if lod == 0 else 0.25)
	return {"bark": bark, "leaves": leaves, "core": core, "height": sk["height"], "trunk_radius": sk["trunk_radius"], "trunk_height": sk["trunk_height"],
		"crown_c": crown_c, "crown_r": crown_r, "cards": n_cards, "card_min": cmin, "card_max": cmax, "atlas": f["atlas"]}


## A crown-shaded leaf-cluster quad (vertices from [param first]): rim pulled
## back by [param bend] x its size (a shallow dome on upper horizontal outer
## cards with a centre vertex at LOD0), stretched to an aspect of
## 0.75-1.35 (elongated / drooping masses), normals mostly the crown's (out of
## the crown's ellipsoid, [param crown_n]) with a little of the mass's and the
## card's, so a whole tree has one lit side and one shaded side; AO the depth
## in the crown, darker on the crown's underside.
## Upward lean of the crown-shaded quads' crown normal (0.45 before the
## completion round lit in-world crowns flat: the game's sky ambient already
## lights the shaded side; docs/reports/veg-leafy.md C8).
const CROWN_UP: float = 0.2
## Crown-depth AO exponent of the crown-shaded quads (0.6 in the review round:
## in-world crowns lost their dark interior; the cards' AO is 1).
const CROWN_AO_POW: float = 0.8
## Crown-shaded quads' transmission in the open and floor under their AO: set
## on every foliage material (uniforms crown_backlight / crown_ao_floor) and
## used by the headless VegRender, one source for both.
const CROWN_BACKLIGHT: float = 0.6
const CROWN_AO_FLOOR: float = 0.25


static func _shape_crown_quad(acc: MeshAccum, first: int, e: Dictionary, tag: float, c: Array, size: float, crown_c: Vector3, crown_r: Vector3, bend: float, crown_n: float, rnd: float) -> void:
	var upn: Vector3 = (c[1] as Vector3).normalized()
	var fn: Vector3 = (c[2] as Vector3) - upn * upn.dot(c[2])
	fn = fn.normalized() if fn.length_squared() > 1e-6 else Vector3.FORWARD
	var xa: Vector3 = upn.cross(fn).normalized()
	var mc: Vector3 = c[0] + upn * (0.5 * size)
	# A rim-only fan has no vertex at the centre. Pushing its entire rim
	# back detached the scan from the branch and left a flat centre.
	# Keep the shared edge 0--3 on the twig and slope each wing away
	# from it, including the reverse winding on mirrored cards.
	var dome: bool = acc.vcount() - first == 7
	var ctr: Vector3 = acc.verts[first + 6] if dome else (acc.verts[first] + acc.verts[first + 3]) * 0.5
	var across: Vector3 = fn.cross(acc.verts[first + 3] - acc.verts[first]).normalized()
	var aspect: float = lerpf(0.75, 1.35, fmod(rnd * 5.17, 1.0))
	var half: float = maxf(size * 0.5, 0.1)
	for i: int in range(first, acc.vcount()):
		var rel: Vector3 = acc.verts[i] - ctr
		var ax: float = rel.dot(xa)
		var ay: float = rel.dot(upn)
		var depth: float = (ax * ax + ay * ay) / (half * half) if dome else minf(absf(rel.dot(across)) / half, 1.2)
		var p: Vector3 = mc + xa * ax * aspect + upn * ay - fn * bend * size * depth
		acc.verts[i] = p
		var cs: Vector3 = ((p - crown_c) / crown_r)
		cs = cs.normalized() if cs.length_squared() > 1e-6 else Vector3.UP
		# Lean up (as the cards' crown normal): the side away from a high sun
		# still catches some of it and the sky, so it reads green, not black.
		cs = (cs + Vector3.UP * CROWN_UP).normalized()
		var mn: Vector3 = (p - mc)
		mn = mn.normalized() if mn.length_squared() > 1e-6 else fn
		acc.normals[i] = (cs * crown_n + mn * (0.92 - crown_n) + fn * 0.08).normalized()
		# Keep the scan's U direction tangent to the bent card. One-sided
		# cards replace this with their shared culling axis in build_from.
		var tangent: Vector3 = xa.slide(acc.normals[i])
		if tangent.length_squared() < 1e-6:
			tangent = upn.cross(acc.normals[i])
		tangent = tangent.normalized() * acc.tangents[4 * i + 3]
		acc.tangents[4 * i] = tangent.x
		acc.tangents[4 * i + 1] = tangent.y
		acc.tangents[4 * i + 2] = tangent.z
		var col: Color = acc.colors[i]
		# Milder than the cards' AO: the crown normal already darkens the
		# shaded side; the interior and underside a little darker still.
		col.a = (pow(crown_ao(e, p), CROWN_AO_POW) if not e.is_empty() else 1.0) * lerpf(0.76, 1.0, smoothstep(-0.7, 0.3, cs.y))
		acc.colors[i] = col
		acc.uv2s[i] = Vector2(tag, acc.uv2s[i].y)


## Height of a sprite outline's centre above its base, as a fraction of its
## length (cluster quads are centred on their cluster).
static func _cluster_centre_frac(spr: Dictionary) -> float:
	var pm: PackedVector2Array = spr["polygon_m"]
	var lo: float = INF
	var hi: float = -INF
	for q: Vector2 in pm:
		lo = minf(lo, q.y)
		hi = maxf(hi, q.y)
	return (lo + hi) * 0.5 / maxf(float(spr["length_m"]), 0.01)


## UV2.x of vertices from [param first] on: part + 4 * variant.
static func _tag(acc: MeshAccum, first: int, tag: float) -> void:
	for i: int in range(first, acc.vcount()):
		acc.uv2s[i] = Vector2(tag + acc.uv2s[i].x, acc.uv2s[i].y)


## Crown shading of a card (vertices from [param first]): its normal blends
## the crown normal with the card normal (turned outwards), AO is the depth in
## the crown; UV2.x = part tag.
static func _shade_card(acc: MeshAccum, first: int, e: Dictionary, crown_w: float, tag: float) -> void:
	for i: int in range(first, acc.vcount()):
		var p: Vector3 = acc.verts[i]
		var fn: Vector3 = acc.normals[i]
		var col: Color = acc.colors[i]
		if e.is_empty():
			acc.uv2s[i] = Vector2(tag, acc.uv2s[i].y)
			continue
		var cn: Vector3 = crown_normal(e, p)
		if fn.dot(cn) < 0.0:
			fn = -fn
		acc.normals[i] = (cn * crown_w + fn * (1.0 - crown_w)).normalized()
		col.a = crown_ao(e, p)
		acc.colors[i] = col
		acc.uv2s[i] = Vector2(tag, acc.uv2s[i].y)


## Shading of a card of a clumped crown: the normal turns out of its clump
## (each clump shades as a rounded mass) and the AO adds the clump's own
## underside shadow to the depth in the crown.
static func _shade_clump_card(acc: MeshAccum, first: int, e: Dictionary, crown_w: float, tag: float, c: Vector3, rc: float) -> void:
	for i: int in range(first, acc.vcount()):
		var p: Vector3 = acc.verts[i]
		var fn: Vector3 = acc.normals[i]
		var rel: Vector3 = (p - c) / maxf(rc, 0.1)
		var cn: Vector3 = (rel.normalized() + Vector3.UP * 0.3).normalized() if rel.length_squared() > 1e-4 else Vector3.UP
		if fn.dot(cn) < 0.0:
			fn = -fn
		acc.normals[i] = (cn * crown_w + fn * (1.0 - crown_w)).normalized()
		var col: Color = acc.colors[i]
		var under: float = lerpf(0.5, 1.0, smoothstep(-0.7, 0.5, rel.y))
		col.a = (crown_ao(e, p) if not e.is_empty() else 1.0) * under
		acc.colors[i] = col
		acc.uv2s[i] = Vector2(tag, acc.uv2s[i].y)


## Opaque crown core: a lathe hull (trees 12 sectors x 7 rings + caps, 168
## triangles, enough to follow the crown's lobes; shrubs 8 x 6, 96) at [param k] of the envelope radius, dark (AO [param ao_range]
## from bottom to top).
static func _add_core(acc: MeshAccum, e: Dictionary, k: float, ao_range: Vector2, vtag: float, SECT: int = 12, RINGS: int = 7, lod_tag: float = 0.5) -> void:
	var lo: float = float(e["lo"])
	var hi: float = float(e["hi"])
	var y_a: float = lerpf(lo, hi, 0.06)
	var y_b: float = lerpf(lo, hi, 0.9)
	var ring_base: Array[int] = []
	var tag := Vector2(vtag + PART_CORE, lod_tag)
	# Round the core in metres (at the middle ring): continuous texture
	# coordinates without the planar projection's smears on the sides.
	var circ: float = TAU * env_radius(e, Vector3(1.0, (y_a + y_b) * 0.5, 0.0)) * k
	for ring: int in RINGS:
		var y: float = lerpf(y_a, y_b, float(ring) / (RINGS - 1))
		ring_base.append(acc.vcount())
		for s: int in SECT + 1:
			var a: float = TAU * float(s % SECT) / SECT - PI + PI / SECT
			var dir := Vector3(cos(a), 0.0, sin(a))
			var rr: float = env_radius(e, Vector3(dir.x, y, dir.z)) * k * (0.6 if ring == 0 or ring == RINGS - 1 else 1.0)
			var p: Vector3 = dir * rr + Vector3(0.0, y, 0.0)
			# Outward: down on the lower rings, up on the upper (the underside
			# is shaded as an underside).
			var n: Vector3 = (dir + Vector3.UP * lerpf(-0.8, 0.6, float(ring) / (RINGS - 1))).normalized()
			var ao: float = lerpf(ao_range.x, ao_range.y, float(ring) / (RINGS - 1))
			acc.add_vertex_t(p, n, dir.cross(Vector3.UP), 1.0, _core_uv(p, float(s) / SECT * circ), tag, Color(0.25, 0.0, 0.0, ao))
	for ring: int in RINGS - 1:
		for s: int in SECT:
			var a0: int = ring_base[ring] + s
			var b0: int = ring_base[ring + 1] + s
			acc._quad_outward(a0, a0 + 1, b0 + 1, b0)
	for cap: int in 2:
		var ring: int = 0 if cap == 0 else RINGS - 1
		var y: float = y_a if cap == 0 else y_b
		var cp := Vector3(0.0, y + (-0.4 if cap == 0 else 0.5) * (hi - lo) * 0.08, 0.0)
		var c: int = acc.add_vertex_t(cp, Vector3.DOWN if cap == 0 else Vector3.UP, Vector3.RIGHT, 1.0, _core_uv(cp, circ * 0.5), tag, Color(0.2, 0.0, 0.0, ao_range.x if cap == 0 else ao_range.y))
		for s: int in SECT:
			var i0: int = ring_base[ring] + s
			var i1: int = i0 + 1
			# Winding: outward (down for the bottom cap, up for the top).
			var fn: Vector3 = (acc.verts[i1] - acc.verts[c]).cross(acc.verts[i0] - acc.verts[c])
			if fn.dot(acc.normals[c]) >= 0.0:
				acc.add_tri(c, i0, i1)
			else:
				acc.add_tri(c, i1, i0)


## Core of one foliage cluster (UV2.y: 0.75 LOD0, 0.35 LOD1: the shader
## dissolves its outline into holes and keeps it dark, a shadowed interior
## between the cards, never a lit ball): a small irregular ellipsoid (lathe of
## [param SECT] sectors x [param RINGS] rings between two poles) at
## [param k] x the cluster radius, squashed by [param flat]; dark (AO
## [param ao_range] from its underside to its top, darker deeper in the
## crown). It sways with its cluster's cards (sway 0.6, the limb's phase).
static func _add_cluster_core(acc: MeshAccum, e: Dictionary, c: Vector3, rc: float, flat: float, k: float, ao_range: Vector2, vtag: float, SECT: int, RINGS: int, lod_tag: float, ci: int) -> void:
	var tag := Vector2(vtag + PART_CORE, lod_tag)
	var rk: float = rc * k
	var circ: float = TAU * rk
	var phase: float = fmod(float(ci) * 0.6180339 + 0.13, 1.0)
	var ring_base: Array[int] = []
	for ring: int in RINGS:
		var phi: float = PI * float(ring + 1) / float(RINGS + 1)
		ring_base.append(acc.vcount())
		for s: int in SECT + 1:
			var a: float = TAU * float(s % SECT) / SECT + float(ci) * 1.3
			var dir := Vector3(cos(a), 0.0, sin(a))
			# Irregular, not a smooth egg: a deterministic bump per vertex.
			var j: float = 0.82 + 0.3 * fmod(absf(sin(float(ci) * 12.9898 + float(ring) * 78.233 + float(s % SECT) * 37.719) * 43758.5453), 1.0)
			var p: Vector3 = c + dir * sin(phi) * rk * j + Vector3.UP * (-cos(phi)) * rk * flat * j
			var n: Vector3 = (dir * sin(phi) + Vector3.UP * (-cos(phi)) / maxf(flat, 0.3)).normalized()
			var ao: float = lerpf(ao_range.x, ao_range.y, (1.0 - cos(phi)) * 0.5) * lerpf(1.0, 0.7, crown_depth(e, p))
			acc.add_vertex_t(p, n, dir.cross(Vector3.UP), 1.0, _core_uv(p, float(s) / SECT * circ), tag, Color(0.6, 0.0, phase, ao))
	for ring: int in RINGS - 1:
		for s: int in SECT:
			var a0: int = ring_base[ring] + s
			var b0: int = ring_base[ring + 1] + s
			acc._quad_outward(a0, a0 + 1, b0 + 1, b0)
	for cap: int in 2:
		var ring: int = 0 if cap == 0 else RINGS - 1
		var cp: Vector3 = c + Vector3.UP * (rk * flat * (-1.0 if cap == 0 else 1.0))
		var nn: Vector3 = Vector3.DOWN if cap == 0 else Vector3.UP
		var ci2: int = acc.add_vertex_t(cp, nn, Vector3.RIGHT, 1.0, _core_uv(cp, circ * 0.5), tag, Color(0.6, 0.0, phase, ao_range.x if cap == 0 else ao_range.y))
		for s: int in SECT:
			var i0: int = ring_base[ring] + s
			var i1: int = i0 + 1
			var fn: Vector3 = (acc.verts[i1] - acc.verts[ci2]).cross(acc.verts[i0] - acc.verts[ci2])
			if fn.dot(nn) >= 0.0:
				acc.add_tri(ci2, i0, i1)
			else:
				acc.add_tri(ci2, i1, i0)


## Core UVs: metres round the core (cylindrical, one seam) / 0.75 and
## height / 1.5 (the shader's noise works in metres from these).
static func _core_uv(p: Vector3, around: float) -> Vector2:
	return Vector2(around / 0.75, -p.y / 1.5)


# --- grass -----------------------------------------------------------------------------

static func _rng(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


## Grass clump as three crossed alpha-tested cards (textured blades): 6 tris
## for ~50 blades, so dense ground cover stays cheap. Normals lean up so the
## clump shades like the ground it grows from.
static func grass_cards(seed: int, width: float = 0.55, height: float = 0.5) -> Dictionary:
	var r := _rng(seed)
	var acc := MeshAccum.new()
	for i: int in 3:
		var yaw: float = PI * float(i) / 3.0 + r.randf_range(-0.2, 0.2)
		var ax := Vector3(cos(yaw), 0.0, sin(yaw))
		var fn: Vector3 = ax.cross(Vector3.UP)
		var n: Vector3 = (Vector3.UP * 0.75 + fn * 0.25).normalized()
		var hw: float = width * 0.5
		var base: int = acc.vcount()
		acc.add_vertex(-ax * hw, n, Vector2(0, 1), Color(0.0, 0.0, r.randf(), 0.6))
		acc.add_vertex(ax * hw, n, Vector2(1, 1), Color(0.0, 0.0, r.randf(), 0.6))
		acc.add_vertex(ax * hw + Vector3(0, height, 0), n, Vector2(1, 0), Color(1.0, 1.0, r.randf(), 1.0))
		acc.add_vertex(-ax * hw + Vector3(0, height, 0), n, Vector2(0, 0), Color(1.0, 1.0, r.randf(), 1.0))
		acc.add_tri(base, base + 2, base + 1)
		acc.add_tri(base, base + 3, base + 2)
	return {"bark": MeshAccum.new(), "leaves": acc, "height": height, "trunk_radius": 0.0, "trunk_height": 0.0}


## Grass tuft: curved blades fanning out (geometry only, no textures).
static func grass_tuft(seed: int, blades: int = 9) -> Dictionary:
	var r := _rng(seed)
	var acc := MeshAccum.new()
	for b: int in blades:
		var yaw: float = r.randf() * TAU
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var base := dir * r.randf_range(0.0, 0.09)
		var height: float = r.randf_range(0.28, 0.6)
		var lean: float = r.randf_range(0.1, 0.45)
		var width: float = r.randf_range(0.012, 0.022)
		var side: Vector3 = dir.cross(Vector3.UP).normalized()
		var phase: float = r.randf()
		var segs: int = 3
		var prev_l: int = -1
		var prev_r: int = -1
		for i: int in segs + 1:
			var t: float = float(i) / segs
			var p: Vector3 = base + dir * lean * t * t * height + Vector3(0.0, t * height, 0.0)
			var w: float = width * (1.0 - t * 0.85)
			var n: Vector3 = (Vector3.UP * 0.7 + dir * -0.3 + side * 0.0).normalized()
			var col := Color(t, t, phase, 1.0)
			var il: int = acc.add_vertex(p - side * w, n, Vector2(0.0, 1.0 - t), col)
			var ir: int = acc.add_vertex(p + side * w, n, Vector2(1.0, 1.0 - t), col)
			if prev_l >= 0:
				acc.add_tri(prev_l, il, ir)
				acc.add_tri(prev_l, ir, prev_r)
			prev_l = il
			prev_r = ir
	return {"bark": MeshAccum.new(), "leaves": acc, "height": 0.6, "trunk_radius": 0.0, "trunk_height": 0.0}
