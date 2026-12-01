class_name PauseMenu
extends Control
## Pause menu: resume, save, load, reset world, settings, quit to menu, quit.
## World operations go through [member session] (a [GameSession]).

signal resume_requested
signal settings_requested
signal quit_to_menu_requested
signal quit_to_desktop_requested

var session: GameSession
var _list: ItemList
var _name_edit: LineEdit
var _status: Label
var _extra: VBoxContainer
var _snap_list: ItemList
var _snap_name: LineEdit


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
	_extra = UIKit.vbox(v, 6)
	UIKit.button(v, "Settings", func() -> void: settings_requested.emit())
	UIKit.button(v, "Quit to main menu", func() -> void: quit_to_menu_requested.emit())
	UIKit.button(v, "Quit to desktop", func() -> void: quit_to_desktop_requested.emit())
	_status = UIKit.label(v, "", 13, UIKit.TEXT_DIM)
	visibility_changed.connect(_refresh)
	_build_extra()


## Core-backed sessions: reset the chunk under the player, snapshots.
func _build_extra() -> void:
	if session == null:
		return
	if not session.status_changed.is_connected(_on_status):
		session.status_changed.connect(_on_status)
	if session.supports("reset_chunk"):
		UIKit.button(_extra, "Reset chunk here", func() -> void:
			session.reset_chunk()
			_status.text = "Chunk reset requested.")
	if session.supports("snapshots"):
		UIKit.label(_extra, "Snapshots (historical worlds)", 14, UIKit.TEXT_DIM)
		_snap_list = ItemList.new()
		_snap_list.custom_minimum_size.y = 80
		_extra.add_child(_snap_list)
		var row := UIKit.hbox(_extra)
		_snap_name = LineEdit.new()
		_snap_name.placeholder_text = "snapshot name"
		_snap_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(_snap_name)
		UIKit.button(row, "Take", func() -> void:
			var err: Error = session.take_snapshot(_snap_name.text.strip_edges())
			if err != OK:
				_status.text = "Snapshot failed: %s" % error_string(err))
		UIKit.button(row, "Refresh", _refresh_snapshots)
		UIKit.button(row, "Restore", func() -> void:
			var sel: PackedInt32Array = _snap_list.get_selected_items()
			if not sel.is_empty():
				session.restore_snapshot(_snap_list.get_item_text(sel[0]))
				resume_requested.emit())


func _on_status(t: String) -> void:
	_status.text = t


func _refresh_snapshots() -> void:
	if _snap_list == null:
		return
	var names: PackedStringArray = await session.list_snapshots()
	_snap_list.clear()
	for n: String in names:
		_snap_list.add_item(n)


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
	if err != OK:
		_status.text = "Save failed: %s" % error_string(err)
	elif _status.text == "" or not session.supports("save_as"):
		_status.text = "Saved."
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
