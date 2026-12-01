class_name DiagnosticsOverlay
extends PanelContainer
## Performance diagnostics (F3): FPS, frame time with a rolling graph and
## p95/p99, process/physics time, draw calls, primitives, VRAM, static memory,
## node count, active rigid bodies, plus a slot for core-supplied stats JSON
## ([method set_core_stats], e.g. from the protocol's Stats (0x87) reply).

const HISTORY: int = 240
## Panel width (px) and its distance from the top-right corner; the panel
## never extends below the viewport height minus BOTTOM_MARGIN (the tool bar).
const WIDTH: float = 460.0
const MARGIN_RIGHT: float = 16.0
const MARGIN_TOP: float = 40.0
const BOTTOM_MARGIN: float = 72.0
const CORE_FONT: int = 11

var extra_lines: Callable          # () -> String, scene-specific lines
var _times := PackedFloat32Array()
var _head: int = 0
var _filled: int = 0
var _last_us: int = 0
var _label: Label
var _graph: Control
var _core_title: Label
var _core_scroll: ScrollContainer
var _core_cols: Array[Label] = []
var _core_stats: String = "(core not connected)"
var _core_lines := PackedStringArray()
## Indices into _core_lines of counters that are zero (folded away when the
## window is too short to show every line).
var _core_zero := PackedInt32Array()
var _zeros_hidden: bool = false
var _accum: float = 0.0


func _ready() -> void:
	theme = UIKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, 0)
	_times.resize(HISTORY)
	var v := UIKit.vbox(self, 4)
	_label = UIKit.label(v, "", 12)
	_label.add_theme_font_override("font", _mono())
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_constant_override("line_spacing", 0)
	_graph = Control.new()
	_graph.custom_minimum_size = Vector2(WIDTH - 24.0, 48)
	_graph.draw.connect(_draw_graph)
	v.add_child(_graph)
	_core_title = UIKit.label(v, "Core stats", 12, UIKit.ACCENT)
	# Core stats in two columns; the section scrolls when the window is too
	# short for all of them (the panel itself never leaves the screen).
	_core_scroll = ScrollContainer.new()
	_core_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_core_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(_core_scroll)
	var cols := UIKit.hbox(_core_scroll, 12)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i: int in 2:
		var l := UIKit.label(cols, "", CORE_FONT, UIKit.TEXT_DIM)
		l.add_theme_font_override("font", _mono())
		l.add_theme_constant_override("line_spacing", 0)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.clip_text = true
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		l.size_flags_vertical = Control.SIZE_FILL
		l.custom_minimum_size.x = (WIDTH - 24.0 - 12.0) / 2.0
		_core_cols.append(l)
	_core_lines = PackedStringArray([_core_stats])
	_last_us = Time.get_ticks_usec()
	place()
	get_viewport().size_changed.connect(_fit)
	_fit()


## Anchors the panel to the top-right corner of its viewport.
func place() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_left = -WIDTH - MARGIN_RIGHT
	offset_right = -MARGIN_RIGHT
	offset_top = MARGIN_TOP
	offset_bottom = MARGIN_TOP


## Caps the core-stats section to the height left on screen. When the
## window is too short, zero counters are folded away first (the title says
## how many); whatever still does not fit scrolls.
func _fit() -> void:
	if _core_scroll == null or not is_inside_tree():
		return
	var vp_h: float = get_viewport_rect().size.y
	var above: float = _label.get_combined_minimum_size().y + _graph.custom_minimum_size.y + _core_title.get_combined_minimum_size().y + 3 * 4.0 + 24.0
	var room: float = maxf(vp_h - MARGIN_TOP - BOTTOM_MARGIN - above, 40.0)
	_fill_core_columns(false)
	var want: float = _core_text_height()
	if want > room + 0.5 and not _core_zero.is_empty():
		_fill_core_columns(true)
		want = _core_text_height()
	_core_scroll.custom_minimum_size.y = minf(want, room)
	var notes := PackedStringArray()
	if _zeros_hidden:
		notes.append("%d zero hidden" % _core_zero.size())
	if want > room + 0.5:
		notes.append("scroll for more")
	_core_title.text = "Core stats (%d)%s" % [_core_lines.size(), ("  - " + ", ".join(notes)) if not notes.is_empty() else ""]
	size = Vector2(size.x, 0.0)   # shrink back to the content after it got shorter


func _fill_core_columns(hide_zero: bool) -> void:
	_zeros_hidden = hide_zero
	var shown := PackedStringArray()
	for i: int in _core_lines.size():
		if not (hide_zero and _core_zero.has(i)):
			shown.append(_core_lines[i])
	var half: int = int(ceil(shown.size() / 2.0))
	_core_cols[0].text = "\n".join(shown.slice(0, half))
	_core_cols[1].text = "\n".join(shown.slice(half))


func _core_text_height() -> float:
	var want: float = 0.0
	for l: Label in _core_cols:
		want = maxf(want, l.get_combined_minimum_size().y)
	return want


## True when every core stat shown fits without scrolling (tests).
func core_stats_fully_visible() -> bool:
	return _core_text_height() <= _core_scroll.custom_minimum_size.y + 0.5


static func _mono() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Menlo", "Consolas", "DejaVu Sans Mono", "monospace"])
	return f


## Shows a core Stats JSON: one "key value" line per field (nested objects
## flattened one level as "parent.key"), integers without ".0".
func set_core_stats(json_text: String) -> void:
	var parsed: Variant = JSON.parse_string(json_text)
	_core_lines = PackedStringArray()
	_core_zero = PackedInt32Array()
	if parsed is Dictionary:
		var d: Dictionary = parsed
		for k: String in d:
			var val: Variant = d[k]
			if val is Dictionary:
				for k2: String in val:
					_add_core_line("%s.%s" % [k, k2], val[k2])
			else:
				_add_core_line(k, val)
		_core_stats = "\n".join(_core_lines)
	else:
		_core_stats = json_text
		_core_lines = PackedStringArray([json_text])
	if not _core_cols.is_empty():
		_fit()


func _add_core_line(key: String, val: Variant) -> void:
	if (val is float or val is int) and float(val) == 0.0:
		_core_zero.append(_core_lines.size())
	_core_lines.append("%s %s" % [key, format_value(val)])


## A JSON value for display: whole numbers as integers (JSON numbers arrive
## as floats), others with two decimals.
static func format_value(v: Variant) -> String:
	if v is float:
		var f: float = v
		if is_finite(f) and f == floorf(f) and absf(f) < 1.0e15:
			return str(int(f))
		return "%.2f" % f
	return str(v)


func record_frame(ms: float) -> void:
	_times[_head] = ms
	_head = (_head + 1) % HISTORY
	_filled = mini(_filled + 1, HISTORY)


func stats() -> Dictionary:
	return FrameStats.summarize(_times.slice(0, _filled) if _filled < HISTORY else _times)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"diagnostics_overlay.proc", t0)


func _process_body(delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	record_frame(float(now - _last_us) / 1000.0)
	_last_us = now
	if not visible:
		return
	_accum += delta
	if _accum < 0.25:
		return
	_accum = 0.0
	var s: Dictionary = stats()
	var lines := PackedStringArray()
	lines.append("FPS %5.1f   frame %5.2f ms" % [Performance.get_monitor(Performance.TIME_FPS), float(s.get("avg_ms", 0.0))])
	lines.append("p95 %5.2f ms   p99 %5.2f ms   max %5.2f" % [float(s.get("p95_ms", 0.0)), float(s.get("p99_ms", 0.0)), float(s.get("max_ms", 0.0))])
	lines.append("process step %5.2f ms   physics step %5.2f ms" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	lines.append("draw calls %d   primitives %s" % [int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), _si(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
	lines.append("objects in frame %d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
	lines.append("VRAM %.0f MiB   static mem %.0f MiB" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	lines.append("nodes %d   active rigid bodies %d" % [int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))])
	lines.append("physics %d Hz   time scale %.2f" % [Engine.physics_ticks_per_second, Engine.time_scale])
	if extra_lines.is_valid():
		lines.append(str(extra_lines.call()))
	_label.text = "\n".join(lines)
	_graph.queue_redraw()
	_fit()


static func _si(v: float) -> String:
	if v >= 1.0e6:
		return "%.2fM" % (v / 1.0e6)
	if v >= 1.0e3:
		return "%.1fk" % (v / 1.0e3)
	return "%d" % int(v)


func _draw_graph() -> void:
	var sz: Vector2 = _graph.size
	_graph.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.35))
	var max_ms: float = 50.0
	for ms: float in [16.67, 33.33]:
		var y: float = sz.y - ms / max_ms * sz.y
		_graph.draw_line(Vector2(0, y), Vector2(sz.x, y), Color(1, 1, 1, 0.25), 1.0)
	var pts := PackedVector2Array()
	for i: int in _filled:
		var idx: int = (_head - _filled + i + HISTORY) % HISTORY
		var x: float = float(i) / float(HISTORY - 1) * sz.x
		var y: float = sz.y - clampf(_times[idx] / max_ms, 0.0, 1.0) * sz.y
		pts.append(Vector2(x, y))
	if pts.size() >= 2:
		_graph.draw_polyline(pts, Color(0.4, 1.0, 0.5), 1.5)
	_graph.draw_string(get_theme_default_font(), Vector2(4, 12), "50 ms", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.6))
