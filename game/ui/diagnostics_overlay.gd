class_name DiagnosticsOverlay
extends PanelContainer
## Performance diagnostics (F3): FPS, frame time with a rolling graph and
## p95/p99, process/physics time, draw calls, primitives, VRAM, static memory,
## node count, active rigid bodies, plus a slot for core-supplied stats JSON
## ([method set_core_stats], e.g. from the protocol's Stats (0x87) reply).

const HISTORY: int = 240

var extra_lines: Callable          # () -> String, scene-specific lines
var _times := PackedFloat32Array()
var _head: int = 0
var _filled: int = 0
var _last_us: int = 0
var _label: Label
var _graph: Control
var _core_label: Label
var _core_stats: String = "(core not connected)"
var _accum: float = 0.0


func _ready() -> void:
	theme = UIKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(380, 0)
	_times.resize(HISTORY)
	var v := UIKit.vbox(self, 4)
	_label = UIKit.label(v, "", 13)
	_label.add_theme_font_override("font", _mono())
	_graph = Control.new()
	_graph.custom_minimum_size = Vector2(360, 80)
	_graph.draw.connect(_draw_graph)
	v.add_child(_graph)
	UIKit.label(v, "Core stats", 13, UIKit.ACCENT)
	_core_label = UIKit.label(v, _core_stats, 12, UIKit.TEXT_DIM)
	_core_label.add_theme_font_override("font", _mono())
	_core_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_last_us = Time.get_ticks_usec()


static func _mono() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Menlo", "Consolas", "DejaVu Sans Mono", "monospace"])
	return f


## Shows a core Stats JSON (pretty-printed, flattened one level).
func set_core_stats(json_text: String) -> void:
	var parsed: Variant = JSON.parse_string(json_text)
	if parsed is Dictionary:
		var lines := PackedStringArray()
		var d: Dictionary = parsed
		for k: String in d:
			lines.append("%s: %s" % [k, str(d[k])])
		_core_stats = "\n".join(lines)
	else:
		_core_stats = json_text
	if _core_label != null:
		_core_label.text = _core_stats


func record_frame(ms: float) -> void:
	_times[_head] = ms
	_head = (_head + 1) % HISTORY
	_filled = mini(_filled + 1, HISTORY)


func stats() -> Dictionary:
	return FrameStats.summarize(_times.slice(0, _filled) if _filled < HISTORY else _times)


func _process(delta: float) -> void:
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
