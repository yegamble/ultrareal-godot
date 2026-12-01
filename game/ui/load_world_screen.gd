class_name LoadWorldScreen
extends Control
## Lists worlds saved by the core (WorldSaves, user://saves/<name>) with their
## config summary; load or delete.

signal load_requested(world_name: String)
signal back_requested

## Two columns: world name (cut with an ellipsis, full name in the tooltip)
## and when it was last saved. (An ItemList ran "name\ndate" into one line.)
var _list: Tree
var _info: Label


func _ready() -> void:
	UIKit.full_rect(self)
	theme = UIKit.theme()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.04, 0.92)
	UIKit.full_rect(bg)
	add_child(bg)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	add_child(center)
	var p := UIKit.panel(center)
	p.custom_minimum_size = Vector2(720, 520)
	var v := UIKit.vbox(p, 10)
	UIKit.label(v, "Load world", 28, UIKit.ACCENT)
	var h := UIKit.hbox(v, 12)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list = Tree.new()
	_list.custom_minimum_size = Vector2(430, 380)
	_list.columns = 2
	_list.hide_root = true
	_list.select_mode = Tree.SELECT_ROW
	_list.column_titles_visible = true
	_list.set_column_title(0, "World")
	_list.set_column_title(1, "Last saved")
	_list.set_column_title_alignment(0, HORIZONTAL_ALIGNMENT_LEFT)
	_list.set_column_title_alignment(1, HORIZONTAL_ALIGNMENT_LEFT)
	_list.set_column_expand(0, true)
	_list.set_column_clip_content(0, true)
	_list.set_column_expand(1, false)
	_list.item_selected.connect(func() -> void: _on_select(0))
	_list.item_activated.connect(_on_load)
	h.add_child(_list)
	_list.set_column_custom_minimum_width(1, _date_column_width())
	_info = UIKit.label(h, "", 13, UIKit.TEXT_DIM)
	_info.custom_minimum_size.x = 240
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var b := UIKit.hbox(v, 10)
	UIKit.button(b, "Back", func() -> void: back_requested.emit(), 110)
	UIKit.button(b, "Delete", _on_delete, 110)
	UIKit.button(b, "Load", _on_load, 140)
	refresh()


func refresh() -> void:
	_list.clear()
	var root: TreeItem = _list.create_item()
	for s: Dictionary in WorldSaves.list():
		var it: TreeItem = _list.create_item(root)
		var tag: String = list_tag(s)
		it.set_text(0, str(s["name"]) + tag)
		it.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
		it.set_tooltip_text(0, str(s["name"]) + tag)
		it.set_text(1, str(s["modified"]))
		it.set_metadata(0, s["name"])
		if tag != "":
			it.set_custom_color(0, Color(1.0, 0.7, 0.45))
	_info.text = "No saved worlds yet." if root.get_child_count() == 0 else "Select a world."


## Width of the date column: a full "YYYY-MM-DD hh:mm:ss" plus padding.
func _date_column_width() -> int:
	var font: Font = _list.get_theme_font("font")
	var fs: int = _list.get_theme_font_size("font_size")
	return int(ceilf(font.get_string_size("0000-00-00 00:00:00", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)) + 24


## [name column, date column] text per listed world (tests).
func row_texts() -> Array:
	var out: Array = []
	var root: TreeItem = _list.get_root()
	if root == null:
		return out
	for it: TreeItem in root.get_children():
		out.append(PackedStringArray([it.get_text(0), it.get_text(1)]))
	return out


func list_control() -> Tree:
	return _list


## Marker for saves of an older generator ("" for current ones).
static func list_tag(s: Dictionary) -> String:
	if s.get("legacy_generation") is Dictionary:
		return "   [cannot load: older generator]"
	var gen: int = int((s["config"] as Dictionary).get("gen_version", WorldConfig.GEN_VERSION)) if s.get("config") is Dictionary else WorldConfig.GEN_VERSION
	return ("   [older generator v%d]" % gen) if gen < WorldConfig.GEN_VERSION else ""


func _selected() -> String:
	var it: TreeItem = _list.get_selected()
	return "" if it == null else str(it.get_metadata(0))


func _on_select(_i: int) -> void:
	var meta: Dictionary = WorldSaves.read_meta(_selected())
	var c: WorldConfig = WorldConfig.from_json(JSON.stringify(meta.get("config"))) if meta.get("config") is Dictionary else null
	if c == null:
		_info.text = "No description stored for this world (it can still be loaded)."
		return
	_info.text = "preset %s\nseed %s\nsize %.0f m\narch %s, era %s\npersistence %s\ngenerator v%d" % [c.data["preset"], c.data["seed"], float(c.data["size_m"]), c.data["arch_style"], c.data["tech_era"], WorldConfig.PERSISTENCE_NAMES[int(c.data["persistence"])], int(c.data["gen_version"])]
	var legacy: String = WorldSaves.legacy_text(meta.get("legacy_generation"))
	if legacy != "":
		_info.text += "\n\n" + legacy
	elif int(c.data["gen_version"]) < WorldConfig.GEN_VERSION:
		_info.text += "\n\n" + older_generator_text(int(c.data["gen_version"]))


## Info text for a save made by an older generator. The core migrates saves
## it has migration steps for (v3 -> v4: building states are remapped onto
## the sectioned ceilings and gable roofs) and refuses the rest with a reason,
## which is then shown instead (WorldSaves.legacy_text).
static func older_generator_text(gen: int) -> String:
	return "Made by an older world generator (v%d; this game generates v%d). The core upgrades it when it is loaded; if it cannot, it says why and the world is left unchanged." % [gen, WorldConfig.GEN_VERSION]


func _on_load() -> void:
	var n: String = _selected()
	if n != "":
		load_requested.emit(n)


func _on_delete() -> void:
	var n: String = _selected()
	if n != "":
		WorldSaves.delete(n)
		refresh()
