class_name MapView
extends Control
## Top-down map: draws a heightmap image plus roads, building footprints,
## water and the player marker from data handed to it; pan (drag / WASD /
## stick), zoom (wheel / triggers), scale bar, north arrow, cursor coordinates.
##
## Data API (world-space meters on the XZ plane; +X east, -Z north = up on the map):
##   set_heightmap(image, world_rect)    image covers world_rect (Rect2: x, z, w, d)
##   set_roads(Array[PackedVector2Array], widths: PackedFloat32Array = [])
##   set_buildings(Array[PackedVector2Array])   footprint polygons
##   set_player(position: Vector2, heading_rad: float)
##   add_marker(name, position, color, built = false)   built sites also appear in Countries
##   set_tile(chunk_key, texture) / remove_tile(chunk_key)   64 m tiles (SimMapFeed)
##   set_world_bounds(size_m)    bounded worlds: square of side size_m centred on 0
##   set_people(positions, headings)   people markers (heading: atan2(dx, dz))
##   set_crossing_route(centreline)   Highland Crossing overview collector
##   set_geography(data)   optional administrative plan from the whole-world overview

const PERSON_COLOR := Color(0.35, 0.85, 1.0)
const PLAYER_COLOR := Color(1.0, 0.85, 0.2)
## Area names from west to east along the collector, in world metres.
const CROSSING_AREAS: Dictionary = {
	"West Forest": -2700.0, "Town": -1550.0, "Suburb": -600.0, "City": 250.0,
	"Foothills": 1200.0, "Mountain Pass": 1900.0, "East Desert": 3100.0,
}

var map_texture: ImageTexture
var map_rect: Rect2 = Rect2(-512, -512, 1024, 1024)
var roads: Array[PackedVector2Array] = []
var road_widths := PackedFloat32Array()
var buildings: Array[PackedVector2Array] = []
var markers: Array[Dictionary] = []
var player_pos: Vector2 = Vector2.ZERO
var player_heading: float = 0.0
var follow_player: bool = true
var tiles: Dictionary = {}           # Vector2i chunk -> Texture2D (64 m square)
var tile_m: float = 64.0
var world_size_m: float = 0.0
var people_pos := PackedVector2Array()
var people_heading := PackedFloat32Array()
var show_legend: bool = true
var _crossing_route := PackedVector2Array()
var _crossing_anchors: Dictionary = {}  # area name -> Vector2 on the actual centreline
var geography: GeographyLayer
var geography_visible: bool = false
var _countries: Button
var _local_center: Vector2
var _local_scale: float
var _local_follow: bool

var center: Vector2 = Vector2.ZERO   # world point at the view centre
var meters_per_px: float = 2.0
var _dragging: bool = false
var _cursor_screen := Vector2.INF


func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func set_heightmap(img: Image, world_rect: Rect2) -> void:
	map_texture = ImageTexture.create_from_image(img)
	map_rect = world_rect
	queue_redraw()


func set_roads(polylines: Array[PackedVector2Array], widths: PackedFloat32Array = PackedFloat32Array()) -> void:
	roads = polylines
	road_widths = widths
	queue_redraw()


func set_buildings(polys: Array[PackedVector2Array]) -> void:
	buildings = polys
	queue_redraw()


func set_tile(key: Vector2i, tex: Texture2D) -> void:
	tiles[key] = tex
	if visible:
		queue_redraw()


func remove_tile(key: Vector2i) -> void:
	tiles.erase(key)
	if visible:
		queue_redraw()


func set_world_bounds(size_m: float) -> void:
	world_size_m = maxf(size_m, 0.0)
	queue_redraw()


func set_crossing_route(centreline: PackedVector2Array) -> void:
	_crossing_route = centreline
	_crossing_anchors.clear()
	for area: String in CROSSING_AREAS:
		var x: float = CROSSING_AREAS[area]
		for i: int in range(1, centreline.size()):
			var a: Vector2 = centreline[i - 1]
			var b: Vector2 = centreline[i]
			if a.x != b.x and x >= minf(a.x, b.x) and x <= maxf(a.x, b.x):
				_crossing_anchors[area] = a.lerp(b, (x - a.x) / (b.x - a.x))
				break
	queue_redraw()


func _geography_button(title: String, hint: String) -> void:
	if _countries == null:
		_countries = UIKit.button(self, title, func() -> void: set_geography_visible(not geography_visible), 144)
		_countries.name = "Countries"
		_countries.theme = UIKit.theme()
		_countries.position = Vector2(16, 16)
	_countries.text = title
	_countries.tooltip_text = hint
	_countries.disabled = geography == null
	_countries.visible = true


func set_geography_pending() -> void:
	set_geography_visible(false)
	geography = null
	_geography_button("Mapping…", "Surveying this world for the country map")
	queue_redraw()


## Geography is optional. A subsequent local-only overview must remove the
## previous plan and its controls, including when the map is currently open.
func set_geography(data: Dictionary, water_mask: PackedByteArray = PackedByteArray()) -> void:
	set_geography_visible(false)
	geography = null
	if data.is_empty():
		if _countries != null:
			_countries.visible = false
	else:
		if not data["countries"].is_empty():
			geography = GeographyLayer.new(data, water_mask)
		_geography_button("Countries", data.get("reason", ""))
	queue_redraw()


func set_geography_visible(enabled: bool) -> void:
	if geography == null or enabled == geography_visible:
		return
	geography_visible = enabled
	_dragging = false
	_cursor_screen = Vector2.INF
	if enabled:
		_local_center = center
		_local_scale = meters_per_px
		_local_follow = follow_player
		follow_player = false
		var frame: Rect2 = geography.fit_rect(size)
		meters_per_px = geography.size_m / frame.size.x
		center = (size * 0.5 - frame.get_center()) * meters_per_px
	else:
		follow_player = _local_follow
		center = player_pos if follow_player else _local_center
		meters_per_px = _local_scale
	_countries.text = "Local map" if enabled else "Countries"
	queue_redraw()


func set_people(pos: PackedVector2Array, headings: PackedFloat32Array) -> void:
	people_pos = pos
	people_heading = headings
	if visible:
		queue_redraw()


func set_player(pos: Vector2, heading: float) -> void:
	player_pos = pos
	player_heading = heading
	if follow_player:
		center = pos
	if visible:
		queue_redraw()


func add_marker(marker_name: String, pos: Vector2, color: Color, built: bool = false) -> void:
	markers.append({"name": marker_name, "pos": pos, "color": color, "built": built})
	queue_redraw()


func has_built_sites() -> bool:
	for marker: Dictionary in markers:
		if marker.get("built", false):
			return true
	return false


func world_to_screen(w: Vector2) -> Vector2:
	return size * 0.5 + (w - center) / meters_per_px


func screen_to_world(s: Vector2) -> Vector2:
	return center + (s - size * 0.5) * meters_per_px


func zoom(factor: float, around_screen: Vector2) -> void:
	var before: Vector2 = screen_to_world(around_screen)
	meters_per_px = clampf(meters_per_px * factor, 0.05, 2000.0)
	var after: Vector2 = screen_to_world(around_screen)
	center += before - after
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_cursor_screen = mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom(1.0 / 1.2, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom(1.2, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				follow_player = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			follow_player = true
			center = player_pos
			queue_redraw()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_cursor_screen = mm.position
		if _dragging:
			center -= mm.relative * meters_per_px
		queue_redraw()


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"map_view.proc", t0)


func _process_body(delta: float) -> void:
	if not visible:
		return
	var pan := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if pan != Vector2.ZERO:
		follow_player = false
		center += pan * meters_per_px * 600.0 * delta
		queue_redraw()
	if Input.is_action_pressed("tool_primary") and Input.get_connected_joypads().size() > 0:
		zoom(1.0 - delta, size * 0.5)


func _draw_local_roads() -> void:
	for i: int in roads.size():
		var w: float = road_widths[i] if i < road_widths.size() else 8.0
		var pts := PackedVector2Array()
		for p: Vector2 in roads[i]:
			pts.append(world_to_screen(p))
		draw_polyline(pts, Color(0.12, 0.12, 0.12), maxf(w / meters_per_px, 1.5) + 2.0, true)
		draw_polyline(pts, Color(0.85, 0.8, 0.6), maxf(w / meters_per_px, 1.0), true)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.07))
	if map_texture != null:
		var a: Vector2 = world_to_screen(map_rect.position)
		var b: Vector2 = world_to_screen(map_rect.end)
		draw_texture_rect(map_texture, Rect2(a, b - a), false)
	_draw_tiles()
	if world_size_m > 0.0:
		var h: float = world_size_m * 0.5
		var a: Vector2 = world_to_screen(Vector2(-h, -h))
		var b: Vector2 = world_to_screen(Vector2(h, h))
		draw_rect(Rect2(a, b - a), Color(1.0, 0.85, 0.3, 0.9), false, 2.0)
	# The country view draws the built network above the province tint.
	if not geography_visible or not has_built_sites():
		_draw_local_roads()
	for poly: PackedVector2Array in buildings:
		var pts := PackedVector2Array()
		for p: Vector2 in poly:
			pts.append(world_to_screen(p))
		if pts.size() >= 3:
			draw_colored_polygon(pts, Color(0.72, 0.42, 0.35))
			pts.append(pts[0])
			draw_polyline(pts, Color(0.2, 0.1, 0.08), 1.0)
	if not _crossing_anchors.is_empty():
		_draw_crossing()
	for m: Dictionary in markers:
		if geography_visible and m.get("built", false):
			continue
		var sp: Vector2 = world_to_screen(m["pos"])
		draw_circle(sp, 5.0, m["color"])
		draw_string(get_theme_default_font(), sp + Vector2(8, 4), m["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	if geography_visible:
		geography.draw_map(self)
	else:
		_draw_people()
	# Player arrow (heading 0 = facing north/-Z, i.e. up).
	var pp: Vector2 = world_to_screen(player_pos)
	var fwd := Vector2(-sin(player_heading), -cos(player_heading))
	var side := Vector2(-fwd.y, fwd.x)
	var tri := PackedVector2Array([pp + fwd * 12.0, pp - fwd * 7.0 + side * 7.0, pp - fwd * 4.0, pp - fwd * 7.0 - side * 7.0])
	draw_colored_polygon(tri, PLAYER_COLOR)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[3], tri[0]]), Color.BLACK, 1.5)
	_draw_scale_bar()
	# North arrow.
	var n := Vector2(size.x - 40, 50)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -18), n + Vector2(8, 8), n + Vector2(0, 3), n + Vector2(-8, 8)]), Color(0.9, 0.9, 0.9))
	draw_string(get_theme_default_font(), n + Vector2(-5, 28), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	var cursor: Vector2 = screen_to_world(_cursor_screen) if _cursor_screen.is_finite() else player_pos
	draw_string(get_theme_default_font(), Vector2(16, size.y - 16), "x %.0f  z %.0f   (drag pan, wheel zoom, RMB recentre, M close)" % [cursor.x, cursor.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.85, 0.85))
	if geography_visible:
		geography.draw_key(self, cursor, _cursor_screen.is_finite())
	elif show_legend and not tiles.is_empty():
		_draw_legend()


func _draw_tiles() -> void:
	if tiles.is_empty():
		return
	var lo: Vector2 = screen_to_world(Vector2.ZERO) / tile_m
	var hi: Vector2 = screen_to_world(size) / tile_m
	for k: Vector2i in tiles:
		if k.x + 1 < lo.x or k.x > hi.x or k.y + 1 < lo.y or k.y > hi.y:
			continue
		# Snap to whole pixels so neighbouring tiles never leave a seam.
		var a: Vector2 = world_to_screen(Vector2(k) * tile_m).floor()
		var b: Vector2 = world_to_screen(Vector2(k + Vector2i.ONE) * tile_m).floor()
		draw_texture_rect(tiles[k], Rect2(a, b - a), false)


func _crossing_font_size() -> int:
	return clampi(roundi(18.0 - meters_per_px * 0.4), 13, 17)


## Screen rectangles include the text halo. Prefer north of the road, then
## south where labels crowd together or the map controls would cover them.
func crossing_label_rects() -> Dictionary:
	var labels: Dictionary = {}
	if _crossing_anchors.is_empty():
		return labels
	var font: Font = get_theme_default_font()
	var font_size: int = _crossing_font_size()
	var anchors: Dictionary = _crossing_anchors
	if meters_per_px > 18.0:
		anchors = {"Highland Crossing": _crossing_route[_crossing_route.size() / 2]}
	var safe := Rect2(8, 8, size.x - 16, size.y - 48)
	var blocked: Array[Rect2] = [
		Rect2(size.x - 64, 16, 56, 72), Rect2(8, size.y - 80, 164, 72),
		Rect2(world_to_screen(player_pos) - Vector2(16, 16), Vector2(32, 32)),
	]
	if show_legend and not tiles.is_empty():
		blocked.append(Rect2(8, 8, 136, 172))
	var gap: float = clampf(145.0 / meters_per_px, 22.0, 80.0)
	for area: String in anchors:
		var p: Vector2 = world_to_screen(anchors[area])
		if not Rect2(Vector2.ZERO, size).has_point(p):
			continue
		var box: Vector2 = font.get_string_size(area, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).ceil() + Vector2(12, 8)
		for offset: float in [-gap - box.y, gap]:
			var rect := Rect2((p + Vector2(-0.5 * box.x, offset)).round(), box)
			if not safe.encloses(rect):
				continue
			var clear: bool = true
			for obstacle: Rect2 in blocked:
				if obstacle.intersects(rect):
					clear = false
					break
			if clear:
				labels[area] = rect
				blocked.append(rect)
				break
	return labels


func _draw_crossing() -> void:
	# The 8 m overview grid can miss the 7 m carriageway. Trace the supplied
	# polyline at regional scales and leave the detailed street tiles clear.
	var opacity: float = smoothstep(1.0, 3.5, meters_per_px)
	if opacity > 0.0:
		var path := PackedVector2Array()
		for p: Vector2 in _crossing_route:
			path.append(world_to_screen(p))
		draw_polyline(path, Color(0.1, 0.12, 0.12, opacity), 3.5, true)
		draw_polyline(path, Color(UIKit.ACCENT, opacity), 1.5, true)
	var font: Font = get_theme_default_font()
	var font_size: int = _crossing_font_size()
	var labels: Dictionary = crossing_label_rects()
	for area: String in labels:
		var rect: Rect2 = labels[area]
		var baseline: Vector2 = rect.position + Vector2(6, 4 + font.get_ascent(font_size))
		draw_string_outline(font, baseline, area, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0.06, 0.07, 0.08, 0.95))
		draw_string(font, baseline, area, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1.0, 0.98, 0.9))


func _draw_people() -> void:
	var r: float = clampf(1.2 / meters_per_px, 3.0, 6.0)
	for i: int in people_pos.size():
		var sp: Vector2 = world_to_screen(people_pos[i])
		if sp.x < -10 or sp.y < -10 or sp.x > size.x + 10 or sp.y > size.y + 10:
			continue
		draw_circle(sp, r + 1.0, Color(0.05, 0.05, 0.08))
		draw_circle(sp, r, PERSON_COLOR)
		if i < people_heading.size():
			var h: float = people_heading[i]
			draw_line(sp, sp + Vector2(sin(h), cos(h)) * (r + 5.0), PERSON_COLOR, 2.0)


func _draw_legend() -> void:
	var legend: Array = [["road", SimMapFeed.ROAD], ["sidewalk", SimMapFeed.SIDEWALK], ["lawn", SimMapFeed.LAWN],
		["building", SimMapFeed.BUILDING], ["water", SimMapFeed.WATER], ["person", PERSON_COLOR], ["you", PLAYER_COLOR]]
	var font: Font = get_theme_default_font()
	var o := Vector2(16, 66 if _countries != null and _countries.visible else 16)
	draw_rect(Rect2(o, Vector2(120, 16 + legend.size() * 20)), Color(0.04, 0.05, 0.06, 0.8))
	for i: int in legend.size():
		var p: Vector2 = o + Vector2(10, 10 + i * 20)
		draw_rect(Rect2(p, Vector2(14, 14)), legend[i][1])
		draw_string(font, p + Vector2(22, 12), legend[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.9, 0.9, 0.9))


func _draw_scale_bar() -> void:
	var target_px: float = 140.0
	var meters: float = target_px * meters_per_px
	var p10: float = pow(10.0, floor(log(meters) / log(10.0)))
	var nice: float = p10
	for m: float in [1.0, 2.0, 5.0, 10.0]:
		if m * p10 <= meters:
			nice = m * p10
	var px: float = nice / meters_per_px
	var o := Vector2(16, size.y - 44)
	draw_line(o, o + Vector2(px, 0), Color.WHITE, 3.0)
	draw_line(o, o + Vector2(0, -6), Color.WHITE, 2.0)
	draw_line(o + Vector2(px, 0), o + Vector2(px, -6), Color.WHITE, 2.0)
	var txt: String = ("%.0f m" % nice) if nice < 1000.0 else ("%.1f km" % (nice / 1000.0))
	draw_string(get_theme_default_font(), o + Vector2(0, -10), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)


## Builds a hillshaded, hypsometric-tinted map image from a height sampler
## Callable(x, z) -> float over [param rect] (also used by the sandbox).
static func render_heightmap(sampler: Callable, rect: Rect2, px: int, water_level: float = NAN) -> Image:
	var img := Image.create(px, px, false, Image.FORMAT_RGB8)
	var hs := PackedFloat32Array()
	hs.resize(px * px)
	var step: Vector2 = rect.size / float(px)
	for j: int in px:
		for i: int in px:
			hs[j * px + i] = sampler.call(rect.position.x + (i + 0.5) * step.x, rect.position.y + (j + 0.5) * step.y)
	var light := Vector3(-1.0, 1.4, -1.0).normalized()
	for j: int in px:
		for i: int in px:
			var h: float = hs[j * px + i]
			var hx: float = hs[j * px + mini(i + 1, px - 1)] - hs[j * px + maxi(i - 1, 0)]
			var hz: float = hs[mini(j + 1, px - 1) * px + i] - hs[maxi(j - 1, 0) * px + i]
			var n := Vector3(-hx / (2.0 * step.x), 1.0, -hz / (2.0 * step.y)).normalized()
			var shade: float = clampf(n.dot(light) * 0.9 + 0.25, 0.25, 1.15)
			var c: Color
			if not is_nan(water_level) and h < water_level:
				c = Color(0.18, 0.32, 0.45).lerp(Color(0.1, 0.2, 0.33), clampf((water_level - h) / 10.0, 0.0, 1.0))
				shade = 1.0
			elif h < 15.0:
				c = Color(0.36, 0.48, 0.28)
			elif h < 40.0:
				c = Color(0.36, 0.48, 0.28).lerp(Color(0.55, 0.5, 0.36), (h - 15.0) / 25.0)
			else:
				c = Color(0.55, 0.5, 0.36).lerp(Color(0.85, 0.85, 0.85), clampf((h - 40.0) / 60.0, 0.0, 1.0))
			img.set_pixel(i, j, c * shade)
	return img
