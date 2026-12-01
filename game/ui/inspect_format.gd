class_name InspectFormat
extends RefCounted
## Readouts for the Inspect tool: {"title": String, "lines": PackedStringArray}.
## Enum names follow docs/PROTOCOL.md (BUILDINGS, Population).

const STATE_NAMES: PackedStringArray = ["intact", "damaged", "detached", "removed"]
## Wire Material enum (names also arrive in WorldInfo.info_json.materials).
const MATERIAL_NAMES: PackedStringArray = ["concrete", "reinforced_concrete", "steel", "timber", "brick_masonry", "glass",
	"gypsum_board", "asphalt", "soil", "roof_shingle", "stone", "fabric", "ceramic", "plaster_painted", "vinyl_siding", "metal_sheet"]
const SURFACE_NAMES: PackedStringArray = ["natural ground", "road (asphalt)", "sidewalk (concrete)", "lawn / yard"]
## Floor-to-floor height and ground floor level of core/settle houses (house.go).
const STOREY_H: float = 2.85
const GROUND_FLOOR_Y: float = 0.15
const ROOF_KINDS: Array[int] = [SimBuilding.KIND_ROOF_PANEL, SimBuilding.KIND_ROOF_PITCHED, SimBuilding.KIND_ROOF_HIP, SimBuilding.KIND_CHIMNEY]


static func empty() -> Dictionary:
	return {"title": "", "lines": PackedStringArray()}


## Storey of a component from its building-local centre height: "ground",
## "1", "2", ... ; "roof" for roof kinds; "foundation"; "" when not derivable.
static func storey_of(b: SimBuilding, i: int) -> String:
	var k: int = b.kind(i)
	if k == SimBuilding.KIND_FOUNDATION:
		return "foundation"
	if ROOF_KINDS.has(k):
		return "roof"
	if k == SimBuilding.KIND_FENCE:
		return ""
	var s: int = floori((b.pos(i).y - GROUND_FLOOR_Y) / STOREY_H)
	if b.floors > 0:
		s = mini(s, b.floors - 1)
	s = maxi(s, 0)
	return "ground" if s == 0 else str(s)


static func material_name(id: int, materials: Dictionary = {}) -> String:
	var m: Dictionary = materials.get(id, {})
	if m.has("name"):
		return str(m["name"])
	return MATERIAL_NAMES[id] if id >= 0 and id < MATERIAL_NAMES.size() else "material_%d" % id


## A building component (state from the client's current view of it).
static func component(b: SimBuilding, i: int, materials: Dictionary = {}) -> Dictionary:
	var st: int = b.states[i]
	var lines := PackedStringArray()
	lines.append("building %d   component %d" % [b.id, i])
	lines.append("material: %s" % _pretty(material_name(b.material(i), materials)))
	lines.append("state: %s   health %d%%" % [STATE_NAMES[st] if st < STATE_NAMES.size() else str(st), roundi(b.health(i) * 100.0)])
	lines.append("mass: %s" % mass_text(b.mass(i)))
	lines.append("load-bearing: %s   interior: %s" % ["yes" if (b.cflags(i) & SimBuilding.FLAG_LOAD_BEARING) != 0 else "no", "yes" if b.is_interior(i) else "no"])
	var s: Vector3 = b.size(i)
	lines.append("size: %.2f x %.2f x %.2f m" % [s.x, s.y, s.z])
	var storey: String = storey_of(b, i)
	if storey != "":
		lines.append("storey: %s" % storey)
	return {"title": _pretty(b.kind_name(i)).capitalize(), "lines": lines, "kind": "component", "building": b.id, "component": i}


static func mass_text(kg: float) -> String:
	if kg >= 1000.0:
		return "%.2f t (%d kg)" % [kg / 1000.0, roundi(kg)]
	return "%.1f kg" % kg


## A person from PeopleSystem.describe(id): name, age, sex, occupation,
## activity, purpose, room, storey, building, home_building, indoors.
static func person(d: Dictionary) -> Dictionary:
	var lines := PackedStringArray()
	var who: PackedStringArray = []
	if d.has("age"):
		who.append("%d years" % int(d["age"]))
	if d.has("sex"):
		who.append(_pretty(str(d["sex"])))
	if d.has("occupation"):
		who.append(_pretty(str(d["occupation"])))
	if not who.is_empty():
		lines.append(", ".join(who))
	var doing: String = _pretty(str(d.get("activity", "")))
	var purpose: String = _pretty(str(d.get("purpose", "")))
	if doing != "" or purpose != "":
		lines.append("doing: %s%s" % [doing if doing != "" else "-", ("   purpose: " + purpose) if purpose != "" else ""])
	var home: int = int(d.get("home_building", 0))
	lines.append("home: %s" % ("building %d" % home if home != 0 else "none"))
	if bool(d.get("indoors", false)):
		var where: PackedStringArray = ["indoors"]
		var bld: int = int(d.get("building", 0))
		if bld != 0:
			where.append("building %d%s" % [bld, " (home)" if bld == home else ""])
		if d.has("storey"):
			var s: int = int(d["storey"])
			where.append("ground floor" if s == 0 else "storey %d" % s)
		var room: String = _pretty(str(d.get("room", "")))
		if room != "" and room != "outdoors":
			where.append(room)
		lines.append(", ".join(where))
	else:
		lines.append("outdoors")
	var title: String = str(d.get("name", ""))
	return {"title": title if title != "" else "Person", "lines": lines, "kind": "person", "id": int(d.get("id", 0))}


static func surface(kind: int, height_m: float) -> Dictionary:
	var lines := PackedStringArray()
	lines.append("surface: %s" % (SURFACE_NAMES[kind & 3]))
	if (kind & TerrainChunkData.AUX_WET_BIT) != 0:
		lines.append("wet")
	if not is_nan(height_m):
		lines.append("elevation: %.1f m" % height_m)
	return {"title": "Terrain", "lines": lines, "kind": "terrain"}


## "Title\nline\nline" for the HUD.
static func text(info: Dictionary) -> String:
	if info.is_empty() or str(info.get("title", "")) == "":
		return ""
	var lines: PackedStringArray = info.get("lines", PackedStringArray())
	return str(info["title"]) + ("\n" + "\n".join(lines) if not lines.is_empty() else "")


static func _pretty(s: String) -> String:
	return s.replace("_", " ")
