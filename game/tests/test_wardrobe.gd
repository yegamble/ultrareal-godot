extends TestCase
## The two rendering tiers share one appearance even when the skeleton is
## replaced by a crowd template. Exercise the exact float path the GPU sees.


func test_pooled_short_locks() -> void:
	var rig := HumanRig.new()
	add(rig)
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var joints := HumanSkeleton.joints(p)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(joints)
	var colour := p.hair_color
	# Reuse a rig across cuts, holding the geometry and colour fixed.
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_MEDIUM, BodyParams.HAIR_LONG,
			BodyParams.HAIR_BALD, BodyParams.HAIR_PONYTAIL, BodyParams.HAIR_CURLY, BodyParams.HAIR_SHORT]:
		p.hair_style = style
		var packed := CrowdRenderer.pack_look(p, 0.5)
		rig.assign(10 + style, p, mesh, skin, joints)
		rig.set_outdoors(false)
		var hair: Color = rig.mesh_instance.get_instance_shader_parameter(&"hair_col")
		check_eq(hair, Color(colour, 0.0 if style == BodyParams.HAIR_SHORT else 1.0), "lock length follows cut")
		check_eq(p.hair_color, colour, "keep body colour intact")
		check_eq(CrowdRenderer.pack_look(p, 0.5), packed, "keep crowd appearance intact")


func test_crowd_outfits_round_trip() -> void:
	var cuts := {}
	var bags := {}
	for k in 256:
		var ident := BodyParams.canonical("male" if k % 2 else "female")
		ident.appearance_seed = k * 7919 - 814233
		var p := BodyParams.from_identity(ident)
		var other := BodyParams.from_identity(ident)
		check(p.top == other.top and p.bag == other.bag and p.cuff == other.cuff, "reproducible clothing")
		var words := CrowdRenderer.pack_look(p, 0.5)
		var floats := PackedFloat32Array([words.x, words.y, words.z])
		var wear: int = int(floats[2])
		check(wear < 1 << 23 and wear == words.z, "fits float32 exactly")
		check_eq((wear >> 18) & 7, p.top, "style survives packing")
		check_eq(wear >> 21, p.bag, "bag survives packing")
		check_eq(wear & 65535, CrowdRenderer.pack565(p.hair_color), "does not overwrite hair")
		check_eq((words.x >> 16) & 1, int(p.sleeve > 0.9), "sleeve survives packing")
		if p.top >= BodyParams.Top.JACKET:
			check(p.sleeve == 1.0 and p.shirt_y < p.hip_y, "outer layer covers hip and arm")
		cuts[p.top] = true
		bags[p.bag] = true
	check_eq(cuts.size(), BodyParams.Top.size(), "seed sample exercises every top")
	check_eq(bags.size(), BodyParams.Bag.size(), "seed sample exercises both bags and empty hands")


func test_wardrobe_silhouette_and_budget() -> void:
	var ident := BodyParams.canonical("male")
	ident.appearance_seed = 87
	var p := BodyParams.from_identity(ident)
	p.bag = BodyParams.Bag.SATCHEL
	p.hem = 1.0
	for crowd in [false, true]:
		var arrays: Array = HumanMesh.build(p, crowd)
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var bags := {}
		var cuff := 0.0
		var hip_front := -INF
		var through_shirt := -INF
		var hem := HumanRig.look_cloth(p).w * p.height
		var ankle := p.ankle_joint(1.0)
		for i in pos.size():
			var part := tags[4 * i]
			if part == HumanMesh.PART_BAG:
				bags[int(uv[i].x)] = true
			elif part == HumanMesh.PART_TRUNK and absf(pos[i].y - hem) < 0.02:
				hip_front = maxf(hip_front, pos[i].z)
			elif part == HumanMesh.PART_LEG:
				if pos[i].y >= hem:
					through_shirt = maxf(through_shirt, pos[i].z)
				if tags[4 * i + 1] > 0.91 and pos[i].x > 0.0:
					cuff = maxf(cuff, absf(pos[i].x - ankle.x))
		check(bags.has(BodyParams.Bag.SATCHEL) and bags.has(BodyParams.Bag.PACK) == crowd, "near bakes only the selected bag")
		check(cuff > 0.04, "trousers hang away from ankle")
		if not crowd:
			check(hip_front > through_shirt + 0.012, "room for thigh under shirt")
		check(pos.size() < (2600 if crowd else 9000), "outfit vertex budget")
		print("wardrobe crowd=%s vertices=%d cuff=%.1f mm" % [crowd, pos.size(), cuff * 1000.0])


func test_pale_hair_stays_neutral() -> void:
	var d := BodyParams.canonical("elder")
	for index: int in [4, 5, 6, 7]:
		d.hair_color = index
		for k: int in range(-32, 32):
			d.appearance_seed = k
			var p := BodyParams.from_identity(d)
			var c := p.hair_color
			# The near hair shader uses linear blue to preserve blonde detail.
			var scatter := smoothstep(0.11, 0.40, c.srgb_to_linear().b)
			if index == 7:
				check(is_equal_approx(scatter, 1.0), "white receives full scatter")
			elif index == 6:
				check(scatter > 0.0 and scatter < 1.0, "grey retains pigment")
			else:
				check(is_zero_approx(scatter), "pigmented strands retain detail")
			if index >= 6:
				check(maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)) < 0.105, "grey and white stay near neutral")
			else:
				check(c.r > c.g and c.g > c.b, "blond and copper retain warmth")
			check_eq(CrowdRenderer.pack_look(p, 0.5).z & 65535, CrowdRenderer.pack565(c), "crowd carries the same hair colour")
