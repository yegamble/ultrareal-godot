class_name UIKit
extends RefCounted
## Tiny helpers to build consistent UI in code (typed, no scene files).

const PANEL_BG := Color(0.06, 0.07, 0.08, 0.86)
const ACCENT := Color(0.95, 0.78, 0.35)
const TEXT_DIM := Color(0.72, 0.75, 0.78)

static var _theme: Theme


static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_theme.default_font_size = 15
		var sb := StyleBoxFlat.new()
		sb.bg_color = PANEL_BG
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(12)
		_theme.set_stylebox("panel", "PanelContainer", sb)
		var btn := StyleBoxFlat.new()
		btn.bg_color = Color(0.16, 0.18, 0.2, 0.95)
		btn.set_corner_radius_all(4)
		btn.set_content_margin_all(8)
		var btn_h := btn.duplicate() as StyleBoxFlat
		btn_h.bg_color = Color(0.25, 0.28, 0.3, 0.95)
		var btn_p := btn.duplicate() as StyleBoxFlat
		btn_p.bg_color = Color(0.45, 0.36, 0.15, 0.95)
		_theme.set_stylebox("normal", "Button", btn)
		_theme.set_stylebox("hover", "Button", btn_h)
		_theme.set_stylebox("pressed", "Button", btn_p)
		_theme.set_stylebox("focus", "Button", btn_h)
	return _theme


static func panel(parent: Control = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = theme()
	if parent != null:
		parent.add_child(p)
	return p


static func vbox(parent: Node, sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	parent.add_child(v)
	return v


static func hbox(parent: Node, sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h


static func label(parent: Node, text: String, size: int = 15, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


static func button(parent: Node, text: String, cb: Callable, min_w: float = 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.x = min_w
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func option(parent: Node, items: PackedStringArray, selected: int, cb: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it: String in items:
		o.add_item(it)
	o.select(clampi(selected, 0, maxi(items.size() - 1, 0)))
	if cb.is_valid():
		o.item_selected.connect(cb)
	parent.add_child(o)
	return o


## Slider with a live value label. Returns the HSlider.
static func slider(parent: Node, min_v: float, max_v: float, step: float, value: float, cb: Callable, fmt: String = "%.2f", width: float = 220.0) -> HSlider:
	var row := hbox(parent, 6)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.custom_minimum_size.x = width
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var l := label(row, fmt % value, 13, TEXT_DIM)
	l.custom_minimum_size.x = 64
	s.value_changed.connect(func(v: float) -> void:
		l.text = fmt % v
		if cb.is_valid():
			cb.call(v))
	return s


static func full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
