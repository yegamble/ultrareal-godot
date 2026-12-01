extends TestCase
## Layout of screens that overflowed or ran text together
## (verification-2 findings 7 and 10; docs/reports/ui-robustness.md).


func _save_world(world_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(WorldSaves.dir_of(world_name).path_join("save"))
	WorldSaves.write_meta(world_name, WorldConfig.from_preset("suburb", "7").to_json())


## Finding 10: each world's name and its save date are separate columns, and
## the date column is wide enough for the date.
func test_load_list_separates_name_and_date() -> void:
	WorldSaves.root_override = SimHarness.temp_dir("load_list")
	var names: PackedStringArray = ["verify2s_1796156344", "a_world_with_a_really_long_name_that_will_not_fit_the_column"]
	for n: String in names:
		_save_world(n)
	var screen := LoadWorldScreen.new()
	add(screen)
	await frames(3)
	var rows: Array = screen.row_texts()
	check_eq(rows.size(), 2, "two worlds listed")
	var saves: Array[Dictionary] = WorldSaves.list()
	for i: int in mini(rows.size(), saves.size()):
		var r: PackedStringArray = rows[i]
		var date: String = str(saves[i]["modified"])
		check_eq(r[0], str(saves[i]["name"]), "row %d: the name column holds only the name" % i)
		check_eq(r[1], date, "row %d: the date column holds the date" % i)
		check(not r[0].contains(date.left(10)), "row %d: no date in the name column" % i)
	var tree: Tree = screen.list_control()
	var font: Font = tree.get_theme_font("font")
	var fs: int = tree.get_theme_font_size("font_size")
	var date_w: float = font.get_string_size("2026-12-01 20:19:15", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	check(tree.get_column_width(1) >= date_w, "date column %d px fits a date (%.0f px)" % [tree.get_column_width(1), date_w])
	check(tree.get_column_width(0) >= 180, "name column has room: %d px" % tree.get_column_width(0))
	# Long names are cut with an ellipsis (full name in the tooltip), never
	# run into the date.
	var long_item: TreeItem = tree.get_root().get_child(0) if str(saves[0]["name"]).length() > 30 else tree.get_root().get_child(1)
	check_eq(long_item.get_text_overrun_behavior(0), TextServer.OVERRUN_TRIM_ELLIPSIS, "long names end in an ellipsis")
	check(long_item.get_tooltip_text(0).contains(names[1]), "full name in the tooltip")
	# Selecting a row and loading it still works.
	var got: Array = []
	screen.load_requested.connect(func(n: String) -> void: got.append(n))
	tree.set_selected(tree.get_root().get_child(1), 0)
	screen._on_load()
	check_eq(got, [str(saves[1]["name"])], "load the selected world")
	for n: String in names:
		WorldSaves.delete(n)
	WorldSaves.root_override = ""
