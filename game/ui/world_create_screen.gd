class_name WorldCreateScreen
extends Control
## World creation: every field of core/world/types.go Config, presets,
## seed entry / random / share-string copy+paste, live JSON preview.
## Emits [signal create_requested] with the WorldConfig and a save name.

signal create_requested(config: WorldConfig, world_name: String)
signal back_requested

var config: WorldConfig = WorldConfig.from_preset(WorldConfig.DEFAULT_PRESET, WorldConfig.random_seed())
var _updating: bool = false

var preset_opt: OptionButton
var crossing_hint: Label
var seed_edit: LineEdit
var share_edit: LineEdit
var name_edit: LineEdit
var size_spin: SpinBox
var radius_spin: SpinBox
var gravity_spin: SpinBox
var density_sliders: Dictionary = {}
var arch_opt: OptionButton
var floor_plan_opt: OptionButton
var era_opt: OptionButton
var fidelity_opts: Dictionary = {}
var persist_opt: OptionButton
var npc_spin: SpinBox
var npc_hint: Label
var json_view: TextEdit
var error_label: Label


func _ready() -> void:
	UIKit.full_rect(self)
	theme = UIKit.theme()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.04, 0.92)
	UIKit.full_rect(bg)
	add_child(bg)
	var margin := MarginContainer.new()
	UIKit.full_rect(margin)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	var root := UIKit.vbox(margin, 10)
	UIKit.label(root, "Create world", 30, UIKit.ACCENT)
	UIKit.label(root, "Produces the Config JSON the core expects (core/world/types.go). The simulation core generates the world from it. Hover a field for units and ranges; fields marked 'not used yet' are accepted by the core but have no effect today.", 13, UIKit.TEXT_DIM).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cols := UIKit.hbox(root, 24)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)

	_row(grid, "World name")
	name_edit = LineEdit.new()
	name_edit.text = "world_%d" % (Time.get_unix_time_from_system() as int)
	name_edit.custom_minimum_size.x = 320
	grid.add_child(name_edit)

	_row(grid, "Preset", "preset")
	var preset_items := PackedStringArray()
	for pn: String in WorldConfig.PRESETS:
		var title: String = "Highland Crossing" if pn == "highland_crossing" else pn
		preset_items.append(title + (("  (" + WorldConfig.PRESET_NOTES[pn] + ")") if WorldConfig.PRESET_NOTES.has(pn) else ""))
	preset_opt = UIKit.option(grid, preset_items, WorldConfig.PRESETS.find(WorldConfig.DEFAULT_PRESET), _on_preset)
	preset_opt.tooltip_text = WorldConfig.TOOLTIPS["preset"]

	_row(grid, "Seed", "seed")
	var seed_row := UIKit.hbox(grid, 6)
	seed_edit = LineEdit.new()
	seed_edit.custom_minimum_size.x = 220
	seed_edit.placeholder_text = "decimal 0..2^64-1, or any text"
	seed_edit.text_changed.connect(_on_seed_text)
	seed_edit.tooltip_text = WorldConfig.TOOLTIPS["seed"]
	seed_row.add_child(seed_edit)
	UIKit.button(seed_row, "Random", _on_random_seed)

	_row(grid, "Share string")
	var share_row := UIKit.hbox(grid, 6)
	share_edit = LineEdit.new()
	share_edit.custom_minimum_size.x = 220
	share_edit.editable = true
	share_edit.placeholder_text = "paste a UR1.… string here"
	share_row.add_child(share_edit)
	UIKit.button(share_row, "Copy", _on_copy_share)
	UIKit.button(share_row, "Paste", _on_paste_share)
	UIKit.button(share_row, "Apply", func() -> void: _apply_share(share_edit.text))

	_row(grid, "Size (m, 0 = unbounded)", "size_m")
	size_spin = _spin(grid, 0.0, 40000000.0, 1.0, func(v: float) -> void: _set_field("size_m", v))
	_row(grid, "Planetary radius (m, 0 = flat)", "planet_radius_m")
	radius_spin = _spin(grid, 0.0, 100000000.0, 1000.0, func(v: float) -> void: _set_field("planet_radius_m", v))
	_row(grid, "Gravity (m/s²)", "gravity")
	gravity_spin = _spin(grid, 0.0, 100.0, 0.01, func(v: float) -> void: _set_field("gravity", v))

	for k: String in WorldConfig.DENSITY_KEYS:
		_row(grid, k.capitalize() + (" (polar..tropical)" if k == "climate" else " (0..1)"), k)
		var key: String = k
		density_sliders[k] = UIKit.slider(grid, 0.0, 1.0, 0.01, float(config.data[k]), func(v: float) -> void: _set_field(key, v))

	_row(grid, "Architectural style", "arch_style")
	arch_opt = UIKit.option(grid, WorldConfig.ARCH_STYLES, 0, func(i: int) -> void: _set_field("arch_style", WorldConfig.ARCH_STYLES[i]))
	arch_opt.custom_minimum_size.x = 400
	_row(grid, "Floor plan", "connected_rooms")
	floor_plan_opt = UIKit.option(grid, PackedStringArray(["Connected rooms", "Classic hall"]), 0, func(i: int) -> void: _set_field("connected_rooms", i == 0))
	_row(grid, "Tech era", "tech_era")
	era_opt = UIKit.option(grid, WorldConfig.TECH_ERAS, 0, func(i: int) -> void: _set_field("tech_era", WorldConfig.TECH_ERAS[i]))
	for k: String in ["env_complexity", "physics_complexity", "destruction_fidelity"]:
		_row(grid, k.capitalize(), k)
		var key: String = k
		var names := PackedStringArray()
		for lvl: int in WorldConfig.FIDELITY_NAMES.size():
			var eff: String = WorldConfig.env_complexity_effect(lvl) if k == "env_complexity" else (WorldConfig.physics_effect(lvl) if k == "physics_complexity" else WorldConfig.destruction_effect(lvl))
			names.append("%s  (%s)" % [WorldConfig.FIDELITY_NAMES[lvl], eff])
		fidelity_opts[k] = UIKit.option(grid, names, 2, func(i: int) -> void: _set_field(key, i))
	_row(grid, "Persistence", "persistence")
	persist_opt = UIKit.option(grid, WorldConfig.PERSISTENCE_NAMES, 2, func(i: int) -> void: _set_field("persistence", i))
	_row(grid, "Max active people (0 = default)", "max_active_npcs")
	var npc_row := UIKit.hbox(grid, 8)
	npc_spin = _spin(npc_row, 0.0, float(WorldConfig.MAX_ACTIVE_NPCS_LIMIT), 1.0, func(v: float) -> void: _set_field("max_active_npcs", int(v)))
	npc_spin.tooltip_text = WorldConfig.TOOLTIPS["max_active_npcs"]
	npc_hint = UIKit.label(npc_row, "", 13, UIKit.TEXT_DIM)
	npc_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Every control of a row shows the field's help on hover.
	_apply_tooltips(grid)
	_mark_unused(grid)

	var right := UIKit.vbox(cols, 6)
	right.custom_minimum_size.x = 420
	crossing_hint = UIKit.label(right, "Start in the suburb. Follow the main road west through town to the forest, or east through the city and mountain pass to the desert. Keep the world size at 8192 m for this route.", 15, UIKit.TEXT_DIM)
	crossing_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIKit.label(right, "Config JSON", 16, UIKit.ACCENT)
	json_view = TextEdit.new()
	json_view.editable = false
	json_view.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	json_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	json_view.custom_minimum_size.y = 300
	right.add_child(json_view)
	error_label = UIKit.label(right, "", 13, Color(1.0, 0.45, 0.4))
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var buttons := UIKit.hbox(root, 12)
	UIKit.button(buttons, "Back", func() -> void: back_requested.emit(), 120)
	UIKit.button(buttons, "Create world", _on_create, 180)
	_refresh()


func _row(grid: GridContainer, text: String, key: String = "") -> void:
	var l := UIKit.label(grid, text, 14, UIKit.TEXT_DIM)
	l.custom_minimum_size.x = 260
	if key != "":
		l.tooltip_text = WorldConfig.TOOLTIPS.get(key, "")
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.set_meta("config_key", key)


## Fields the core does not use yet: disabled, labelled, explained.
func _mark_unused(grid: GridContainer) -> void:
	var kids: Array[Node] = grid.get_children()
	for i: int in range(0, kids.size() - 1, 2):
		var l: Label = kids[i] as Label
		if l == null or not l.has_meta("config_key") or not WorldConfig.CORE_UNUSED.has(str(l.get_meta("config_key"))):
			continue
		var note: String = WorldConfig.CORE_UNUSED[str(l.get_meta("config_key"))]
		l.text += "  (not used yet)"
		l.tooltip_text = note
		_disable_deep(kids[i + 1], note)


static func _disable_deep(n: Node, note: String) -> void:
	if n is SpinBox:
		(n as SpinBox).editable = false
	elif n is BaseButton:
		(n as BaseButton).disabled = true
	elif n is Range:
		(n as Range).editable = false
	if n is Control:
		(n as Control).tooltip_text = note
	for c: Node in n.get_children():
		_disable_deep(c, note)


## Copies each row label's tooltip onto the control(s) next to it.
func _apply_tooltips(grid: GridContainer) -> void:
	var kids: Array[Node] = grid.get_children()
	for i: int in range(0, kids.size() - 1, 2):
		var l: Control = kids[i] as Control
		if l == null or not l.has_meta("config_key"):
			continue
		_set_tooltip_deep(kids[i + 1], l.tooltip_text)


static func _set_tooltip_deep(n: Node, t: String) -> void:
	if n is Control and (n as Control).tooltip_text == "":
		(n as Control).tooltip_text = t
	for c: Node in n.get_children():
		_set_tooltip_deep(c, t)


func _spin(parent: Node, lo: float, hi: float, step: float, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size.x = 180
	s.value_changed.connect(cb)
	parent.add_child(s)
	return s


func _set_field(key: String, value: Variant) -> void:
	if _updating:
		return
	config.data[key] = value
	# Seed, persistence and the people budget are not part of a preset's look.
	# Crossing is a layout selector as well as a set of defaults.
	var keep_layout: bool = config.data["preset"] == "highland_crossing" and float(config.data["size_m"]) == 8192.0
	if not keep_layout and key != "seed" and key != "persistence" and key != "max_active_npcs":
		config.data["preset"] = "custom"
	_refresh()


func _on_preset(i: int) -> void:
	if _updating:
		return
	config.apply_preset(WorldConfig.PRESETS[i])
	_refresh()


func _on_seed_text(t: String) -> void:
	if _updating:
		return
	if t.strip_edges().is_empty():
		return
	config.data["seed"] = WorldConfig.seed_from_text(t.strip_edges())
	_refresh(false)


func _on_random_seed() -> void:
	config.data["seed"] = WorldConfig.random_seed()
	_refresh()


func _on_copy_share() -> void:
	DisplayServer.clipboard_set(config.to_share_string())


func _on_paste_share() -> void:
	var t: String = DisplayServer.clipboard_get()
	share_edit.text = t
	_apply_share(t)


func _apply_share(t: String) -> void:
	var c: WorldConfig = WorldConfig.from_share_string(t, config)
	if c == null:
		error_label.text = "Not a valid share string or seed."
		return
	config = c
	_refresh()


## Sets the whole form from a config (tests, load-as-template).
func set_config(c: WorldConfig) -> void:
	config = c
	_refresh()


func get_config() -> WorldConfig:
	return config


func world_name() -> String:
	var n: String = name_edit.text.strip_edges().validate_filename()
	return n if n != "" else "world"


func _refresh(update_seed_field: bool = true) -> void:
	_updating = true
	var d: Dictionary = config.data
	preset_opt.select(maxi(WorldConfig.PRESETS.find(str(d["preset"])), 0))
	crossing_hint.visible = d["preset"] == "highland_crossing" and float(d["size_m"]) == 8192.0
	if update_seed_field:
		seed_edit.text = str(d["seed"])
	size_spin.value = float(d["size_m"])
	radius_spin.value = float(d["planet_radius_m"])
	gravity_spin.value = float(d["gravity"])
	for k: String in density_sliders:
		(density_sliders[k] as HSlider).value = float(d[k])
	for i: int in WorldConfig.ARCH_STYLES.size():
		arch_opt.set_item_text(i, "%s  →  %s" % [WorldConfig.ARCH_STYLES[i], WorldConfig.arch_effect(WorldConfig.ARCH_STYLES[i], str(d["tech_era"]))])
	for i: int in WorldConfig.TECH_ERAS.size():
		era_opt.set_item_text(i, "%s  →  %s" % [WorldConfig.TECH_ERAS[i], WorldConfig.era_effect(WorldConfig.TECH_ERAS[i])])
	var ai: int = WorldConfig.ARCH_STYLES.find(str(d["arch_style"]))
	if ai >= 0:
		arch_opt.select(ai)
	floor_plan_opt.select(0 if bool(d["connected_rooms"]) else 1)
	var ei: int = WorldConfig.TECH_ERAS.find(str(d["tech_era"]))
	if ei >= 0:
		era_opt.select(ei)
	for k: String in fidelity_opts:
		(fidelity_opts[k] as OptionButton).select(int(d[k]))
	persist_opt.select(int(d["persistence"]))
	npc_spin.value = float(d.get("max_active_npcs", 0))
	npc_hint.text = "→ %d people" % config.effective_max_active_npcs()
	share_edit.text = config.to_share_string()
	json_view.text = JSON.stringify(config.to_dict(), "  ", false)
	var errs: PackedStringArray = config.validate()
	error_label.text = "\n".join(errs)
	_updating = false


func _on_create() -> void:
	if not config.validate().is_empty():
		return
	create_requested.emit(config, world_name())
