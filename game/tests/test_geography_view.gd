extends TestCase
## Two countries split east/west, with a province boundary in the west.
## Leave the northwest corner unadministered.


func _plan() -> Dictionary:
	var cells := PackedByteArray()
	for y: int in 8:
		for x: int in 8:
			cells.append(3 if x >= 4 else (1 if y < 4 else 2))
	cells[0] = 0
	return {
		"n": 8, "size_m": 2048.0, "cells": cells,
		"countries": [
			{"id": "1", "name": "West", "capital": "Bay", "works": "Slate", "delay_s": 60},
			{"id": "2", "name": "East", "capital": "Port", "works": "Brick", "delay_s": 90}],
		"provinces": [
			{"id": "3", "country": 1, "name": "North"},
			{"id": "4", "country": 1, "name": "South"},
			{"id": "5", "country": 2, "name": "Valley"}],
		"places": [
			{"id": "6", "name": "Mill", "kind": "village", "cell": 61, "province": 3},
			{"id": "7", "name": "Bay", "kind": "capital", "cell": 9, "province": 1},
			{"id": "8", "name": "Port", "kind": "capital", "cell": 22, "province": 3},
			{"id": "9", "name": "Farm", "kind": "town", "cell": 49, "province": 2}]}


func test_province_lookup_and_shared_edges() -> void:
	var plan: Dictionary = _plan()
	var layer := GeographyLayer.new(plan)
	for i: int in 64:
		check_eq(layer.province_at(layer.cell_center(i)), plan["cells"][i], "row-major cell %d" % i)
	check_eq(layer.province_at(Vector2(-0.01, -0.01)), 1, "northwest of junction")
	check_eq(layer.province_at(Vector2(-1024, 0)), 2, "west edge belongs to map")
	check_eq(layer.province_at(Vector2.ZERO), 3, "east owns shared boundary")
	check_eq(layer.province_at(Vector2(1024, 0)), 0, "east edge lies outside")
	check_eq(layer.province_at(Vector2(0, -1024.5)), 0, "past northern edge")
	check_eq(layer._borders.size(), 16, "eight shared international edges drawn once each")
	check_eq(layer._divisions.size(), 8, "four province edges drawn once each")


func test_world_scale_cell_edges() -> void:
	var plan: Dictionary = _plan()
	plan["size_m"] = 32000.0
	plan["n"] = 125
	var cells := PackedByteArray()
	cells.resize(125 * 125)
	cells.fill(1)
	cells[1] = 2
	plan["cells"] = cells
	var layer := GeographyLayer.new(plan)
	check_eq(layer.province_at(Vector2(-15744, -16000)), 2, "first shared edge belongs to cell 1")
	check_eq(layer.province_at(Vector2(-15744.01, -16000)), 1, "just west belongs to cell 0")


func test_country_toggle_and_local_navigation() -> void:
	var view := MapView.new()
	add(view)
	view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	view.center = Vector2(-350, 166)
	view.follow_player = false
	view.meters_per_px = 0.8
	view.set_geography(_plan())
	var button := view.get_node("Countries") as Button
	check(button.visible and not button.disabled and not view.geography_visible, "local view by default")
	for screen: Vector2 in [Vector2(1600, 900), Vector2(800, 450)]:
		view.size = screen
		button.pressed.emit()
		check(view.geography_visible and not view.follow_player, "show the whole plan")
		var frame: Rect2 = view.geography.fit_rect(screen)
		check(frame.position.x > GeographyLayer.KEY_WIDTH + 16 and frame.end.x <= screen.x, "plan clears key")
		check(view.world_to_screen(Vector2(-1024, -1024)).distance_to(frame.position) < 0.01, "northwest corner fits")
		check(view.world_to_screen(Vector2(1024, 1024)).distance_to(frame.end) < 0.01, "southeast corner fits")
		var site: Vector2 = view.geography.cell_center(49)
		var cursor: Vector2 = view.world_to_screen(site)
		view.zoom(0.5, cursor)
		check_eq(view.geography.province_at(view.screen_to_world(cursor)), 2, "zoom keeps hovered province")
		await frames(2)
		button.pressed.emit()
		check_eq(view.center, Vector2(-350, 166), "return to panned local centre")
		check_eq(view.meters_per_px, 0.8, "restore local zoom")
		check(not view.follow_player, "remain panned")
	view.follow_player = true
	view.set_geography_visible(true)
	view.set_player(Vector2(50, -30), 1.0)
	view.set_geography({})
	check(not view.geography_visible and not button.visible and view.geography == null, "old plan cleared")
	check(view.follow_player and view.center == view.player_pos, "follow the player's current position")


func test_no_suitable_land() -> void:
	var view := MapView.new()
	add(view)
	view.set_geography({})
	check(view.get_node_or_null("Countries") == null, "ordinary maps have no extra controls")
	view.set_geography({"countries": [], "reason": "No suitable mainland"})
	var button := view.get_node("Countries") as Button
	view.set_geography_visible(true)
	check(button.disabled and button.tooltip_text == "No suitable mainland", "empty map offers a reason")
	check(not view.geography_visible, "no phantom plan")


func test_pending_plan_and_wet_pixel_inside_a_province() -> void:
	var view := MapView.new()
	add(view)
	view.set_geography_pending()
	var button := view.get_node("Countries") as Button
	check(button.disabled and button.text == "Mapping…" and not button.tooltip_text.is_empty(), "pending survey")
	var mask := PackedByteArray()
	mask.resize(2 * 65 * 65)
	# One wet sample at (0, 0), midway across 64 intervals of 32 metres.
	mask[2 * (32 * 65 + 32) + 1] = 255
	view.set_geography(_plan(), mask)
	check(button.visible and not button.disabled and button.text == "Countries", "survey ready")
	check_eq(view.geography.province_at(Vector2.ZERO), 0, "wet sample has no visible province")
	check_eq(view.geography.province_at(Vector2(32, 0)), 3, "adjacent dry sample retains its province")
	view.set_geography_visible(true)
	view.set_geography_pending()
	check(not view.geography_visible and view.geography == null and button.disabled, "resurvey clears old layer")
	view.set_geography({})
	check(not button.visible, "unavailable survey restores plain map")


func test_built_sites_have_priority_and_local_roads_survive_toggle() -> void:
	# Actual centres from the seed 7 and 42 surveys. Put the player at
	# the coastal site, with a planned capital in the same screen space.
	var surveys: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(192, 1600), Vector2(-448, 832), Vector2(-576, 64)]),
		PackedVector2Array([Vector2(64, 1792), Vector2(1216, 1344), Vector2(1536, 448)])]
	var names: Array[String] = ["Ternwick", "Merefield", "Highfold"]
	for sites: PackedVector2Array in surveys:
		var view := MapView.new()
		add(view)
		view.set_anchors_preset(Control.PRESET_TOP_LEFT)
		view.add_marker("Ordinary", Vector2.ZERO, Color.WHITE)
		check(not view.has_built_sites(), "ordinary marker does not enable built network")
		for i: int in sites.size():
			view.add_marker(names[i], sites[i], SimMapFeed.BUILDING, true)
		view.set_roads([sites], PackedFloat32Array([7.0]))
		view.set_player(sites[0], 0.0)
		var plan: Dictionary = _plan()
		plan["size_m"] = 4096.0
		plan["places"][2]["cell"] = 60
		view.set_geography(plan)
		check(view.has_built_sites(), "built sites enable network")
		var layer: GeographyLayer = view.geography
		for screen: Vector2 in [Vector2(1600, 900), Vector2(800, 450)]:
			view.size = screen
			view.set_geography_visible(true)
			var bounds: Rect2 = layer.layout_sites(view)
			check(layer._key_bottom(view) < screen.y - 68, "key clears scale bar")
			check_eq(layer.built_labels.size(), 3, "every built name and no ordinary marker at %s" % screen)
			var occupied: Array[Rect2] = []
			for label: String in names:
				if not check(layer.built_labels.has(label), "built label for %s" % label):
					continue
				var box: Rect2 = layer.built_labels[label]
				check(bounds.encloses(box), "%s label fully visible" % label)
				check(box.position.x > GeographyLayer.KEY_WIDTH + 16, "%s clears key" % label)
				for prior: Rect2 in occupied:
					check(not prior.intersects(box), "%s clear of other labels" % label)
				for site: Vector2 in sites:
					check(not box.grow(11).has_point(view.world_to_screen(site)), "%s clears built symbols" % label)
				occupied.append(box)
			await frames(2)
			view.set_geography_visible(false)
			check_eq(view.center, sites[0], "follow at coast restored")
			check_eq(view.roads[0], sites, "world-space points preserved")
			check_eq(view.road_widths[0], 7.0, "carriageway width preserved")
			check_eq(view.markers.size(), 4, "no repeated marks after changing views")
