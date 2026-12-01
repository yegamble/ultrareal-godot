class_name PauseMenu
extends Control
## Pause menu: resume, save, load, reset world, settings, quit to menu, quit.
## World operations go through [member session] (a [GameSession]).

signal resume_requested
signal settings_requested
signal quit_to_menu_requested

var session: GameSession
var _list: ItemList
var _name_edit: LineEdit
var _status: Label


func _ready() -> void:
	UIKit.full_rect(self)
	theme = UIKit.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.5)
	UIKit.full_rect(bg)
	add_child(bg)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	add_child(center)
	var p := UIKit.panel(center)
	p.custom_minimum_size = Vector2(520, 0)
	var v := UIKit.vbox(p, 8)
	UIKit.label(v, "Paused", 28, UIKit.ACCENT)
	UIKit.button(v, "Resume", func() -> void: resume_requested.emit())
	var save_row := UIKit.hbox(v)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "save name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_row.add_child(_name_edit)
	UIKit.button(save_row, "Save", _on_save)
	UIKit.label(v, "Saved worlds", 14, UIKit.TEXT_DIM)
	_list = ItemList.new()
	_list.custom_minimum_size.y = 140
	v.add_child(_list)
	var load_row := UIKit.hbox(v)
	UIKit.button(load_row, "Load selected", _on_load)
	UIKit.button(load_row, "Reset world", _on_reset)
	UIKit.button(v, "Settings", func() -> void: settings_requested.emit())
	UIKit.button(v, "Quit to main menu", func() -> void: quit_to_menu_requested.emit())
	UIKit.button(v, "Quit to desktop", func() -> void: get_tree().quit())
	_status = UIKit.label(v, "", 13, UIKit.TEXT_DIM)
	visibility_changed.connect(_refresh)


func _refresh() -> void:
	if not visible or session == null:
		return
	_name_edit.text = session.current_name()
	_list.clear()
	for s: Dictionary in session.list_saves():
		_list.add_item("%s   (%s)" % [s["name"], s.get("modified", "")])
		_list.set_item_metadata(_list.item_count - 1, s["name"])


func _on_save() -> void:
	if session == null:
		return
	var err: Error = session.save_world(_name_edit.text.strip_edges())
	_status.text = "Saved." if err == OK else "Save failed: %s" % error_string(err)
	_refresh()


func _on_load() -> void:
	if session == null or _list.get_selected_items().is_empty():
		return
	var n: String = _list.get_item_metadata(_list.get_selected_items()[0])
	var err: Error = session.load_world(n)
	_status.text = "Loaded %s." % n if err == OK else "Load failed: %s" % error_string(err)
	if err == OK:
		resume_requested.emit()


func _on_reset() -> void:
	if session != null:
		session.reset_world()
		_status.text = "World reset to its generated state."
		resume_requested.emit()
