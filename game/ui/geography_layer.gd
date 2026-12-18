class_name GeographyLayer
extends RefCounted
## A planning overlay on MapView. The core supplies the province raster and
## every place. Colours, border strokes and label priority are display-only.

const SWATCHES: Array[Color] = [Color("efad56"), Color("51cfce"), Color("d996cd"), Color("b3d679")]
const INK := Color("10191f")
const PAPER := Color("fff8e8")
const KEY_WIDTH := 248.0
const LEFT := KEY_WIDTH + 40.0
const KINDS: Array[String] = ["capital", "town", "village"]
const LABEL_SIDES: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]

var size_m: float
var _n: int
var _cells: PackedByteArray
var _countries: Array
var _provinces: Array
var _places: Array[Dictionary] = []
var _tint: ImageTexture
var _water: PackedByteArray
var _samples: int
var _borders := PackedVector2Array()
var _divisions := PackedVector2Array()
var _occupied: Array[Rect2] = []


func _init(data: Dictionary, water_mask: PackedByteArray = PackedByteArray()) -> void:
	_n = int(data["n"])
	size_m = float(data["size_m"])
	_cells = data["cells"]
	_countries = data["countries"]
	_provinces = data["provinces"]
	for kind: String in KINDS:
		for place: Dictionary in data["places"]:
			if place["kind"] == kind:
				_places.append(place)
	# Store edge pairs in grid coordinates once. Only shared boundaries
	# need strokes: a zero neighbour is open terrain, an island or water.
	var image := Image.create(_n, _n, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	# Fill complete horizontal runs. At 125² cells most positions need
	# neither a draw call nor a province dictionary lookup.
	var start: int = 0
	for i: int in _cells.size():
		var province: int = _cells[i]
		var x: int = i % _n
		var y: int = i / _n
		if x == 0 or province != _cells[i - 1]:
			start = x
			if x > 0 and province != 0 and _cells[i - 1] != 0:
				_edge(province, _cells[i - 1], Vector2(x, y), Vector2.DOWN)
		if province == 0:
			continue
		if x == _n - 1 or province != _cells[i + 1]:
			image.fill_rect(Rect2i(start, y, x - start + 1, 1), SWATCHES[_country(province) - 1])
		if y > 0 and _cells[i - _n] != 0 and _cells[i - _n] != province:
			_edge(province, _cells[i - _n], Vector2(x, y), Vector2.RIGHT)
	# The map worker supplies a full-resolution LA8 mask. Erase wet pixels
	# in bulk so the coarse province grid never paints over rivers or sea.
	_water = water_mask
	_samples = roundi(sqrt(_water.size() / 2.0))
	var scaled: int = _samples if _samples > 0 else _n * ceili(512.0 / _n)
	image.resize(scaled, scaled, Image.INTERPOLATE_NEAREST)
	if _samples > 0:
		var mask := Image.create_from_data(scaled, scaled, false, Image.FORMAT_LA8, _water)
		var clear := Image.create(scaled, scaled, false, Image.FORMAT_RGBA8)
		clear.fill(Color.TRANSPARENT)
		image.blit_rect_mask(clear, mask, Rect2i(0, 0, scaled, scaled), Vector2i.ZERO)
	_tint = ImageTexture.create_from_image(image)


func _country(province: int) -> int:
	return int(_provinces[province - 1]["country"])


func _edge(a: int, b: int, start: Vector2, direction: Vector2) -> void:
	var lines: PackedVector2Array = _borders if _country(a) != _country(b) else _divisions
	lines.append(start)
	lines.append(start + direction)


## Zero covers both unadministered cells and positions outside the plan.
func province_at(pos: Vector2) -> int:
	# Scalar floats retain exact 256 m boundaries in a 125-cell region.
	var x: int = floori((pos.x + size_m * 0.5) * _n / size_m)
	var y: int = floori((pos.y + size_m * 0.5) * _n / size_m)
	if x < 0 or x >= _n or y < 0 or y >= _n:
		return 0
	if _samples > 0:
		var i: int = roundi((pos.x + size_m * 0.5) * (_samples - 1) / size_m)
		var j: int = roundi((pos.y + size_m * 0.5) * (_samples - 1) / size_m)
		if _water[2 * (j * _samples + i) + 1] != 0:
			return 0
	return _cells[y * _n + x]


func cell_center(i: int) -> Vector2:
	return (Vector2(i % _n, i / _n) + Vector2(0.5, 0.5)) * (size_m / _n) - Vector2.ONE * size_m * 0.5


## Reserve the key and compass while fitting the square world. Centre the
## plan on wider displays where neither inset overlaps the centred square.
func fit_rect(screen: Vector2) -> Rect2:
	var side: float = maxf(1.0, minf(screen.x - LEFT - 80.0, screen.y - 88.0))
	return Rect2(maxf(LEFT, (screen.x - side) * 0.5), (screen.y - side) * 0.5 - 12.0, side, side)


func draw_map(view: MapView) -> void:
	var origin: Vector2 = view.world_to_screen(-Vector2.ONE * size_m * 0.5)
	var span: float = size_m / view.meters_per_px
	# The first and last overview pixels are centred on the world edges.
	var world := Rect2(origin, Vector2.ONE * span)
	var half_pixel: float = span * 0.5 / (_samples - 1) if _samples > 1 else 0.0
	view.draw_texture_rect(_tint, world.grow(half_pixel), false, Color(1, 1, 1, 0.52))
	var step: float = span / _n
	view.draw_set_transform(origin, 0.0, Vector2.ONE * step)
	if not _divisions.is_empty():
		view.draw_multiline(_divisions, Color(PAPER, 0.64), 1.25 / step, true)
	if not _borders.is_empty():
		view.draw_multiline(_borders, INK, 4.0 / step, true)
		view.draw_multiline(_borders, PAPER, 1.8 / step, true)
	view.draw_set_transform(Vector2.ZERO)
	var bounds := Rect2(8, 8, view.size.x - 16, view.size.y - 42)
	_occupied.clear()
	_occupied.append(Rect2(0, 0, LEFT - 12, _key_bottom(view)))
	_occupied.append(Rect2(view.size.x - 80, 0, 80, 96))
	_occupied.append(Rect2(view.world_to_screen(view.player_pos) - Vector2(14, 14), Vector2(28, 28)))
	# Reserve visible marks before placing any names. Give capitals first
	# choice of label position, then towns, then villages after zooming in.
	for place: Dictionary in _places:
		var point: Vector2 = view.world_to_screen(cell_center(int(place["cell"])))
		if bounds.has_point(point):
			_occupied.append(Rect2(point - Vector2(8, 8), Vector2(16, 16)))
	for place: Dictionary in _places:
		var point: Vector2 = view.world_to_screen(cell_center(int(place["cell"])))
		if not bounds.has_point(point):
			continue
		var kind: String = place["kind"]
		_symbol(view, kind, point)
		if kind != "village" or span >= 1000.0:
			_label(view, bounds.intersection(world.grow(-6)), point, place["name"], 17 if kind == "capital" else 13)


func _label(view: MapView, bounds: Rect2, point: Vector2, text: String, font_size: int) -> void:
	var font: Font = view.get_theme_default_font()
	var extent: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	for axis: Vector2 in LABEL_SIDES:
		var box := Rect2((point + axis * (extent * 0.5 + Vector2.ONE * 12.0) - extent * 0.5).round(), extent)
		if not bounds.encloses(box) or _overlaps(box):
			continue
		_occupied.append(box.grow(3))
		var base: Vector2 = box.position + Vector2(0, font.get_ascent(font_size))
		view.draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, INK)
		view.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, PAPER)
		return


func _overlaps(box: Rect2) -> bool:
	for taken: Rect2 in _occupied:
		if taken.intersects(box):
			return true
	return false


func _symbol(view: MapView, kind: String, p: Vector2) -> void:
	if kind == "capital":
		view.draw_circle(p, 9, INK, true, -1, true)
		view.draw_circle(p, 6, PAPER, false, 2, true)
		view.draw_circle(p, 2.6, UIKit.ACCENT, true, -1, true)
	elif kind == "town":
		view.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), INK)
		view.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), PAPER)
	else:
		view.draw_circle(p, 4, INK, true, -1, true)
		view.draw_circle(p, 2, PAPER, true, -1, true)


func _key_bottom(view: MapView) -> float:
	return 274.0 + _countries.size() * 20 if view.size.y < 600 else 342.0 + _countries.size() * 46


func draw_key(view: MapView, cursor: Vector2, inspecting: bool) -> void:
	var compact: bool = view.size.y < 600
	var step: float = 20.0 if compact else 46.0
	var province: int = province_at(cursor)
	var selected: int = _country(province) if province > 0 else 0
	var box := Rect2(16, 66, KEY_WIDTH, _key_bottom(view) - 66)
	view.draw_style_box(UIKit.theme().get_stylebox("panel", "PanelContainer"), box)
	_text(view, 32, 88, "REGIONAL PLAN", 13, UIKit.ACCENT)
	var y: float = 111 if compact else 122
	for i: int in _countries.size():
		var country: Dictionary = _countries[i]
		var col: Color = SWATCHES[i]
		view.draw_rect(Rect2(32, y - 11, 12, 12 if compact else 32), col)
		_text(view, 54, y, country["name"], 14 if compact else 18, col if selected == i + 1 else PAPER)
		if not compact:
			_text(view, 54, y + 19, "Capital   %s" % country["capital"], 13, UIKit.TEXT_DIM)
		y += step
	view.draw_line(Vector2(32, y), Vector2(KEY_WIDTH, y), Color(PAPER, 0.22))
	y += 20 if compact else 28
	_text(view, 32, y, "Planned settlements", 14, PAPER)
	y += 22 if compact else 26
	for i: int in KINDS.size():
		var x: float = 40.0 + i * 76
		_symbol(view, KINDS[i], Vector2(x, y - 5))
		_text(view, x + 12, y, KINDS[i].capitalize(), 13, PAPER)
	if not compact:
		y += 30
		view.draw_line(Vector2(32, y - 4), Vector2(52, y - 4), PAPER, 3)
		_text(view, 60, y, "Country", 13, UIKit.TEXT_DIM)
		view.draw_line(Vector2(143, y - 4), Vector2(163, y - 4), Color(PAPER, 0.64), 1)
		_text(view, 171, y, "Province", 13, UIKit.TEXT_DIM)
	y += 12 if compact else 22
	view.draw_line(Vector2(32, y), Vector2(KEY_WIDTH, y), Color(PAPER, 0.22))
	y += 19 if compact else 28
	_text(view, 32, y, "AT CURSOR" if inspecting else "AT PLAYER", 12, UIKit.ACCENT)
	y += 20 if compact else 24
	if selected == 0:
		_text(view, 32, y, "Outside the planned provinces", 14, PAPER)
		return
	var country: Dictionary = _countries[selected - 1]
	_text(view, 32, y, "%s · %s" % [_provinces[province - 1]["name"], country["name"]], 14, PAPER)
	if compact:
		y += 18
		_text(view, 32, y, "Capital   %s" % country["capital"], 13, UIKit.TEXT_DIM)
	y += 18 if compact else 22
	_text(view, 32, y, "Public works   %s" % country["works"], 13, UIKit.TEXT_DIM)
	_text(view, 32, y + (18 if compact else 22), "Border delay   %d s" % int(country["delay_s"]), 13, UIKit.TEXT_DIM)


func _text(view: MapView, x: float, y: float, text: String, font_size: int, color: Color) -> void:
	view.draw_string(view.get_theme_default_font(), Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, KEY_WIDTH - x, font_size, color)
