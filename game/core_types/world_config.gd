class_name WorldConfig
extends RefCounted
## Client-side model of core/world/types.go `Config`, serialised to the exact
## JSON the core expects (seed as a decimal string, uint64 range).
## Also: preset defaults, random seeds and a shareable seed string.

const GEN_VERSION: int = 4  # core/world GenVersion (checked by test_world_config)
const PRESETS: PackedStringArray = ["small", "forest", "village", "town", "suburb", "small_city", "metropolis", "region", "continent", "planet", "custom", "highland_crossing"]
## What a new player gets on the create-world form: the 1 km² suburban
## neighbourhood the first slice is built around. PRESETS keeps its order
## (saved configs and tests refer to presets by name and index).
const DEFAULT_PRESET: String = "suburb"
## Free-form in the core (keyword matched by core/settle); these are the
## values the UI offers (the first entries are the core's defaults).
const ARCH_STYLES: PackedStringArray = ["contemporary", "vernacular", "suburban_mix", "north_american_timber", "european_brick", "victorian_brick", "nordic_timber", "colonial", "medieval_rustic", "modernist"]
const TECH_ERAS: PackedStringArray = ["modern", "contemporary", "postwar", "industrial", "medieval", "near_future"]
const FIDELITY_NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra", "Experimental"]
const PERSISTENCE_NAMES: PackedStringArray = ["Disabled (in-memory)", "Seed only", "Persistent (deltas)", "Historical (deltas + events + snapshots)"]
const DENSITY_KEYS: PackedStringArray = ["population_density", "urban_density", "building_density", "water_coverage", "terrain_elevation", "climate", "geological_age", "vegetation_density", "infrastructure_density"]
const SHARE_PREFIX: String = "UR1."
const CHUNK_SIZE_M: float = 64.0
## core/world MaxActiveNPCsLimit.
const MAX_ACTIVE_NPCS_LIMIT: int = 4096
## core/pop DefaultMaxActive (used when max_active_npcs is 0).
const DEFAULT_MAX_ACTIVE_NPCS: int = 128
const DEFAULT_MAX_ACTIVE_NPCS_SMALL: int = 32

## Mirrors core/world/config.go DefaultConfig (BASE = values before the preset
## switch; PRESET_VALUES = the per-preset overrides). Keep in sync.
const BASE: Dictionary = {
	"seed": "1", "gen_version": GEN_VERSION, "preset": "custom",
	"size_m": 2000.0, "planet_radius_m": 0.0, "gravity": 9.80665,
	"population_density": 0.3, "urban_density": 0.3, "building_density": 0.3, "water_coverage": 0.15,
	"terrain_elevation": 0.4, "climate": 0.5, "geological_age": 0.5, "vegetation_density": 0.5,
	"infrastructure_density": 0.3, "connected_rooms": true, "arch_style": "contemporary", "tech_era": "modern",
	"env_complexity": 2, "physics_complexity": 2, "destruction_fidelity": 2, "persistence": 2,
	"max_active_npcs": 0,
}
const PRESET_VALUES: Dictionary = {
	"small": {"size_m": 128.0, "population_density": 0.1, "urban_density": 0.1, "building_density": 0.2, "water_coverage": 0.0, "terrain_elevation": 0.15, "infrastructure_density": 0.1},
	"forest": {"size_m": 2000.0, "population_density": 0.0, "urban_density": 0.0, "building_density": 0.0, "water_coverage": 0.08, "terrain_elevation": 0.5, "geological_age": 0.6, "vegetation_density": 0.95, "infrastructure_density": 0.05},
	"village": {"size_m": 800.0, "population_density": 0.15, "urban_density": 0.1, "building_density": 0.2, "water_coverage": 0.1, "terrain_elevation": 0.35, "vegetation_density": 0.7, "infrastructure_density": 0.2, "arch_style": "vernacular"},
	"town": {"size_m": 2000.0, "population_density": 0.35, "urban_density": 0.35, "building_density": 0.4, "water_coverage": 0.12, "terrain_elevation": 0.3, "vegetation_density": 0.5, "infrastructure_density": 0.45},
	"suburb": {"size_m": 1000.0, "population_density": 0.45, "urban_density": 0.35, "building_density": 0.55, "water_coverage": 0.05, "terrain_elevation": 0.2, "vegetation_density": 0.55, "infrastructure_density": 0.6},
	"small_city": {"size_m": 4000.0, "population_density": 0.6, "urban_density": 0.6, "building_density": 0.65, "water_coverage": 0.12, "terrain_elevation": 0.25, "vegetation_density": 0.35, "infrastructure_density": 0.7},
	"metropolis": {"size_m": 16000.0, "population_density": 0.9, "urban_density": 0.9, "building_density": 0.85, "water_coverage": 0.2, "terrain_elevation": 0.2, "vegetation_density": 0.2, "infrastructure_density": 0.95, "env_complexity": 1},
	"region": {"size_m": 32000.0, "population_density": 0.2, "urban_density": 0.15, "building_density": 0.2, "water_coverage": 0.18, "terrain_elevation": 0.6, "geological_age": 0.5, "vegetation_density": 0.6, "infrastructure_density": 0.25, "env_complexity": 1, "physics_complexity": 1, "destruction_fidelity": 1},
	"continent": {"size_m": 0.0, "population_density": 0.1, "urban_density": 0.1, "building_density": 0.1, "water_coverage": 0.35, "terrain_elevation": 0.7, "geological_age": 0.5, "vegetation_density": 0.55, "infrastructure_density": 0.15, "env_complexity": 1, "physics_complexity": 1, "destruction_fidelity": 1, "persistence": 1},
	"planet": {"size_m": 0.0, "planet_radius_m": 6371000.0, "population_density": 0.05, "urban_density": 0.05, "building_density": 0.05, "water_coverage": 0.7, "terrain_elevation": 0.7, "geological_age": 0.5, "vegetation_density": 0.5, "infrastructure_density": 0.1, "env_complexity": 1, "physics_complexity": 1, "destruction_fidelity": 0, "persistence": 1},
	"custom": {"size_m": 2000.0},
	"highland_crossing": {"size_m": 8192.0, "population_density": 0.55, "urban_density": 0.5, "building_density": 0.65, "water_coverage": 0.0, "terrain_elevation": 0.65, "geological_age": 0.45, "climate": 0.55, "vegetation_density": 0.75, "infrastructure_density": 0.7},
}

## Config values the core accepts but does not implement. The core reports
## them per world in WorldInfo `unsupported` (core/world/fidelity.go); the
## create screen (shown before any world is open) mirrors that list, and
## test_world_config checks the mirror against the core's report.
const CORE_UNUSED: Dictionary = {
	"planet_radius_m": "Not used by this core: no planet curvature yet, every world is flat; the radius is ignored.",
}
## Presets whose name promises more than the core builds (WorldInfo `unsupported` field "preset").
const PRESET_NOTES: Dictionary = {
	"planet": "flat: curvature not implemented",
	"continent": "flat, unbounded",
}
## core/settle architecture profiles (params.go archProfiles): what each looks like.
const ARCH_PROFILES: Dictionary = {
	"contemporary": "timber + brick, some hip roofs",
	"north_american_timber": "timber, low pitch, more garages",
	"colonial": "timber + brick, often two storeys",
	"nordic_timber": "timber, steep gables",
	"european_brick": "brick, hip roofs",
	"victorian_brick": "brick, steep, two storeys",
	"medieval_rustic": "stone + timber, steep, few garages",
	"modernist": "stone / brick, low roofs",
}


## The core/settle profile an arch_style / tech_era pair maps to (styleFor).
static func arch_profile(arch: String, era: String) -> String:
	arch = arch.to_lower()
	era = era.to_lower()
	if era.contains("medieval") or arch.contains("medieval") or arch.contains("rustic"):
		return "medieval_rustic"
	if arch.contains("victorian"):
		return "victorian_brick"
	if arch.contains("brick") or arch.contains("european") or arch.contains("traditional"):
		return "european_brick"
	if arch.contains("nordic"):
		return "nordic_timber"
	if arch.contains("colonial"):
		return "colonial"
	if arch.contains("timber") or arch.contains("american"):
		return "north_american_timber"
	if arch.contains("modernist"):
		return "modernist"
	return "contemporary"


static func arch_effect(arch: String, era: String) -> String:
	var p: String = arch_profile(arch, era)
	return ("%s profile: " % p.replace("_", " ") if p != arch.to_lower() else "") + str(ARCH_PROFILES[p])


## What core/settle makes of tech_era (params.go): overhead utility poles
## except for contemporary / future eras; medieval also sets the houses.
## tech_era values without content of their own: the core generates them like
## another era and lists them in WorldInfo `unsupported` (core wave 3,
## world.TechEraBase); the create screen marks them, test_world_config checks
## the mirror against the core.
const ERA_GENERATED_AS: Dictionary = {"postwar": "modern", "industrial": "modern", "near_future": "contemporary"}


static func era_effect(era: String) -> String:
	if ERA_GENERATED_AS.has(era.to_lower()):
		return "not implemented: generated as %s (%s)" % [ERA_GENERATED_AS[era.to_lower()], era_effect(ERA_GENERATED_AS[era.to_lower()])]
	era = era.to_lower()
	var poles: bool = not era.contains("future") and not era.contains("contemporary")
	var t: String = "utility poles" if poles else "no utility poles"
	if era.contains("medieval"):
		t += ", medieval houses"
	return t


## core/env weather tiers (EnvFidelity.Model).
static func env_complexity_effect(level: int) -> String:
	return ["weather off (calm)", "synoptic weather", "full weather", "full + fine gusts", "same as Ultra"][clampi(level, 0, 4)]


## What the client simulates for physics_complexity / destruction_fidelity
## (mirrors core/world Fidelity; the core sends it in WorldInfo `fidelity`).
static func physics_effect(level: int) -> String:
	level = clampi(level, 0, 4)
	return "%d Hz, %d active bodies" % [[30, 60, 60, 120, 120][level], [32, 64, 128, 256, 512][level]]


static func destruction_effect(level: int) -> String:
	level = clampi(level, 0, 4)
	if level == 0:
		return "pieces vanish, no fragments"
	return "debris bodies, %d fragments" % [0, 2, 4, 8, 16][level]


## Hover help for every field (units and ranges as the core defines them).
const TOOLTIPS: Dictionary = {
	"seed": "World seed: a decimal number 0 .. 18446744073709551615 (uint64), or any text (hashed to a seed).",
	"gen_version": "Generator version the world is created with (set from the connected core).",
	"preset": "Choose a world and its defaults. Highland Crossing keeps its layout while you tune it at 8192 m. Resizing switches to custom terrain.",
	"size_m": "Side of the square playable area centred on the origin, in metres. 0 = unbounded; otherwise at least 64 m (one chunk).",
	"planet_radius_m": "Planet radius in metres for a curved world; 0 = flat local world (the 'planet' preset uses 6 371 000 m).",
	"gravity": "Gravitational acceleration in m/s² (Earth 9.80665, Moon 1.62, Mars 3.71). Range 0 .. 100.",
	"population_density": "How many people live here, 0 (none) .. 1 (dense). Drives households per house.",
	"urban_density": "How urban the settlement is, 0 (rural) .. 1 (city centre).",
	"building_density": "How tightly buildings are packed, 0 .. 1.",
	"water_coverage": "Share of the land under lakes, rivers and sea, 0 .. 1.",
	"terrain_elevation": "Relief, 0 (flat) .. 1 (mountainous).",
	"climate": "Climate, 0 polar .. 1 tropical. Also sets the latitude for the sun (0 -> 85° N, 0.5 -> ~49° N, 1 -> equator).",
	"geological_age": "Geological age, 0 (young, rugged) .. 1 (old, eroded).",
	"vegetation_density": "Plant cover, 0 (barren) .. 1 (dense forest).",
	"infrastructure_density": "Roads, sidewalks and street furniture, 0 .. 1.",
	"connected_rooms": "Varied front entries, direct kitchen connections and smaller bathrooms. Older saves retain their layouts.",
	"arch_style": "Architectural style keyword (free text in the core; matched by keyword by core/settle).",
	"tech_era": "Technology era keyword (free text in the core).",
	"env_complexity": "Environment simulation fidelity, 0 Low .. 4 Experimental.",
	"physics_complexity": "Physics fidelity, 0 Low .. 4 Experimental.",
	"destruction_fidelity": "Destruction fidelity, 0 Low .. 4 Experimental.",
	"persistence": "What is saved: 0 nothing (in-memory), 1 seed + time only, 2 world changes (deltas), 3 deltas + event log + snapshots.",
	"max_active_npcs": "Most people simulated individually (walking, visible) near you, 0 .. 4096. 0 = core default (128; 32 for the 'small' preset).",
}

var data: Dictionary = BASE.duplicate()


static func from_preset(preset: String, seed_dec: String = "1") -> WorldConfig:
	var c := WorldConfig.new()
	c.apply_preset(preset)
	c.data["seed"] = seed_dec
	return c


func apply_preset(preset: String) -> void:
	if not PRESET_VALUES.has(preset):
		preset = "custom"
	if preset != "custom":
		var keep_seed: String = data.get("seed", "1")
		data = BASE.duplicate()
		data.merge(PRESET_VALUES[preset], true)
		data["seed"] = keep_seed
	data["preset"] = preset


## JSON in the core's field order and types (ints stay ints, seed a string).
func to_json() -> String:
	return JSON.stringify(to_dict(), "", false)


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for k: String in BASE:
		var v: Variant = data.get(k, BASE[k])
		if typeof(BASE[k]) == TYPE_BOOL:
			out[k] = bool(v)
		elif typeof(BASE[k]) == TYPE_INT:
			out[k] = int(v)
		elif typeof(BASE[k]) == TYPE_FLOAT:
			out[k] = float(v)
		else:
			out[k] = str(v)
	return out


## Parses core JSON. Returns null on invalid input.
static func from_json(text: String) -> WorldConfig:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return null
	var d: Dictionary = parsed
	var c := WorldConfig.new()
	if d.has("gen_version"):
		c.data["connected_rooms"] = false
	for k: String in BASE:
		if not d.has(k):
			continue
		match typeof(BASE[k]):
			TYPE_BOOL:
				c.data[k] = bool(d[k])
			TYPE_INT:
				c.data[k] = int(d[k])
			TYPE_FLOAT:
				c.data[k] = float(d[k])
			_:
				c.data[k] = str(d[k])
	if not is_valid_seed(str(c.data["seed"])):
		return null
	return c


func validate() -> PackedStringArray:
	var errs := PackedStringArray()
	if not is_valid_seed(str(data["seed"])):
		errs.append("seed must be a decimal number between 0 and 18446744073709551615")
	var size: float = float(data["size_m"])
	if size < 0.0 or (size > 0.0 and size < CHUNK_SIZE_M):
		errs.append("size must be 0 (unbounded) or >= %d m" % int(CHUNK_SIZE_M))
	if float(data["planet_radius_m"]) < 0.0:
		errs.append("planetary radius must be >= 0")
	if float(data["gravity"]) < 0.0 or float(data["gravity"]) > 100.0:
		errs.append("gravity must be in [0, 100] m/s^2")
	for k: String in DENSITY_KEYS:
		var v: float = float(data[k])
		if v < 0.0 or v > 1.0:
			errs.append("%s must be in 0..1" % k)
	for k: String in ["env_complexity", "physics_complexity", "destruction_fidelity"]:
		if int(data[k]) < 0 or int(data[k]) > 4:
			errs.append("%s must be 0..4" % k)
	if int(data["persistence"]) < 0 or int(data["persistence"]) > 3:
		errs.append("persistence must be 0..3")
	if int(data["max_active_npcs"]) < 0 or int(data["max_active_npcs"]) > MAX_ACTIVE_NPCS_LIMIT:
		errs.append("max_active_npcs must be 0..%d" % MAX_ACTIVE_NPCS_LIMIT)
	return errs


## People simulated individually with this config (core/pop DefaultMaxActive).
func effective_max_active_npcs() -> int:
	var v: int = int(data.get("max_active_npcs", 0))
	if v > 0:
		return v
	return DEFAULT_MAX_ACTIVE_NPCS_SMALL if str(data.get("preset", "")) == "small" else DEFAULT_MAX_ACTIVE_NPCS


# --- seeds -------------------------------------------------------------------------

static func is_valid_seed(s: String) -> bool:
	if s.is_empty() or s.length() > 20 or not s.is_valid_int() or s.begins_with("-") or s.begins_with("+"):
		return false
	if s.length() < 20:
		return true
	return s <= "18446744073709551615"


## uint64 decimal -> int64 bit pattern (values >= 2^63 become negative).
static func u64_from_dec(s: String) -> int:
	var hi: int = 0
	var lo: int = 0
	for ch: String in s:
		var dgt: int = ch.unicode_at(0) - 48
		lo = lo * 10 + dgt
		var carry: int = lo >> 32
		lo &= 0xFFFFFFFF
		hi = (hi * 10 + carry) & 0xFFFFFFFF
	return (hi << 32) | lo


## int64 bit pattern -> uint64 decimal string.
static func u64_to_dec(v: int) -> String:
	if v >= 0:
		return str(v)
	var hi: int = (v >> 32) & 0xFFFFFFFF
	var lo: int = v & 0xFFFFFFFF
	var digits: String = ""
	while hi != 0 or lo != 0:
		# Long division of the 64-bit value (hi:lo) by 10 using 32-bit limbs.
		var r_hi: int = hi % 10
		hi = hi / 10
		var cur: int = (r_hi << 32) | lo
		lo = cur / 10
		var rem: int = cur % 10
		digits = str(rem) + digits
	return digits if digits != "" else "0"


static func random_seed() -> String:
	var r := RandomNumberGenerator.new()
	r.randomize()
	var v: int = (int(r.randi()) << 32) | int(r.randi())
	return u64_to_dec(v)


## Arbitrary text -> deterministic seed (FNV-1a 64), for "type a word" seeds.
static func seed_from_text(t: String) -> String:
	if is_valid_seed(t):
		return t
	var h: int = -3750763034362895579 # 0xcbf29ce484222325 as int64
	for b: int in t.to_utf8_buffer():
		h = h ^ b
		h = h * 1099511628211
	return u64_to_dec(h)


# --- shareable string ------------------------------------------------------------------

## "UR1.<base64url(deflate(json))>": the full config, pasteable.
func to_share_string() -> String:
	var raw: PackedByteArray = to_json().to_utf8_buffer()
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var header := PackedByteArray()
	header.resize(4)
	header.encode_u32(0, raw.size())
	header.append_array(packed)
	var b64: String = Marshalls.raw_to_base64(header)
	return SHARE_PREFIX + b64.replace("+", "-").replace("/", "_").replace("=", "")


## Accepts a share string, a bare decimal seed, or any text (hashed). Null if empty.
static func from_share_string(s: String, fallback: WorldConfig = null) -> WorldConfig:
	s = s.strip_edges()
	if s.is_empty():
		return null
	if s.begins_with(SHARE_PREFIX):
		var b64: String = s.substr(SHARE_PREFIX.length()).replace("-", "+").replace("_", "/")
		while b64.length() % 4 != 0:
			b64 += "="
		var bytes: PackedByteArray = Marshalls.base64_to_raw(b64)
		if bytes.size() < 5:
			return null
		var size: int = bytes.decode_u32(0)
		if size <= 0 or size > 65536:
			return null
		var raw: PackedByteArray = bytes.slice(4).decompress(size, FileAccess.COMPRESSION_DEFLATE)
		return from_json(raw.get_string_from_utf8())
	var c := WorldConfig.new()
	if fallback != null:
		c.data = fallback.data.duplicate()
	c.data["seed"] = seed_from_text(s)
	return c
