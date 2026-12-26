extends TestCase
## The damage score (bench/damage_score.gd) must reject pale "camouflage"
## patches and accept dark breaks that grow with damage.


func _wall(patch: Color, share: float) -> Image:
	var img := Image.create(400, 200, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.5, 0.5))
	img.fill_rect(Rect2i(0, 0, 400, roundi(200.0 * share)), patch)
	return img


func _level(damage: float, patch: Color, share: float) -> Dictionary:
	var s: Dictionary = DamageScore.compare(_wall(patch, 0.0), _wall(patch, share))
	s["damage"] = damage
	return s


func test_compare_separates_pale_from_dark() -> void:
	var pale: Dictionary = DamageScore.compare(_wall(Color.WHITE, 0.0), _wall(Color.WHITE, 0.3))
	check_near(pale["pale"], 0.3, 0.001, "pale share")
	check_near(pale["dark"], 0.0, 0.001, "nothing darker")
	var dark: Dictionary = DamageScore.compare(_wall(Color.BLACK, 0.0), _wall(Color.BLACK, 0.2))
	check_near(dark["dark"], 0.2, 0.001, "dark share")
	check_near(dark["changed"], 0.2, 0.001, "changed counts both")
	var faint: Dictionary = DamageScore.compare(_wall(Color.WHITE, 0.0), _wall(Color(0.53, 0.53, 0.53), 0.5))
	check_near(faint["changed"], 0.0, 0.001, "steps below the threshold do not count")
	check(DamageScore.compare(_wall(Color.WHITE, 0.0), Image.create(400, 100, false, Image.FORMAT_RGB8)).is_empty(), "different sizes cannot be compared")


func test_problems() -> void:
	var black := Color.BLACK
	var good: Array[Dictionary] = [_level(0.25, black, 0.02), _level(0.5, black, 0.1), _level(0.8, black, 0.4)]
	check_eq(DamageScore.problems("wall", good, 0.05, 0.15).size(), 0, "dark breaks that grow pass")
	var camo: Array[Dictionary] = [_level(0.25, Color.WHITE, 0.02), _level(0.5, Color.WHITE, 0.3), _level(0.8, Color.WHITE, 0.5)]
	check_eq(DamageScore.problems("wall", camo, 0.05, 0.15).size(), 2, "both pale levels are reported")
	var flat: Array[Dictionary] = [_level(0.25, black, 0.2), _level(0.5, black, 0.2), _level(0.8, black, 0.3)]
	check_eq(DamageScore.problems("wall", flat, 0.05, 0.15).size(), 1, "a level that shows no more than the last")
	var faint: Array[Dictionary] = [_level(0.25, black, 0.01), _level(0.5, black, 0.02), _level(0.8, black, 0.05)]
	check_eq(DamageScore.problems("wall", faint, 0.05, 0.15).size(), 1, "damage too faint at the highest level")
