extends RefCounted
## Validates the optional Overview geography before map code indexes it.
## JSON numbers arrive as floats. IDs stay as decimal strings.

static func decode(source: String, x0: float, z0: float, span: float) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(source) != OK or not parser.data is Dictionary:
		return {}
	var data: Dictionary = parser.data
	if not _integer(data.get("n"), 8, 128) or not data.get("size_m") is float:
		return {}
	var n: int = int(data["n"])
	var width: float = data["size_m"]
	if not is_finite(width) or width < 2048.0 or width > 32768.0 or n != ceili(width / 256.0):
		return {}
	if not is_equal_approx(width, span) or not is_equal_approx(x0, -width * 0.5) or not is_equal_approx(z0, -width * 0.5):
		return {}
	if not data.get("cells") is String or not data.get("reason", "") is String:
		return {}
	var encoded: String = data["cells"]
	if encoded.length() != 4 * ceili(n * n / 3.0) or RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$").search(encoded) == null:
		return {}
	var cells: PackedByteArray = Marshalls.base64_to_raw(encoded)
	if cells.size() != n * n or Marshalls.raw_to_base64(cells) != encoded:
		return {}
	var ids: Dictionary = {}
	if not _records(data.get("countries"), 4, ids) or not _records(data.get("provinces"), 12, ids) or not _records(data.get("places"), 64, ids):
		return {}
	var countries: Array = data["countries"]
	var provinces: Array = data["provinces"]
	for country: Dictionary in countries:
		if not country.get("capital") is String or not country.get("works") is String or not _integer(country.get("delay_s"), 0, 2147483647):
			return {}
		country["delay_s"] = int(country["delay_s"])
	for province: Dictionary in provinces:
		if not _integer(province.get("country"), 1, countries.size()):
			return {}
		province["country"] = int(province["country"])
	for label: int in cells:
		if label > provinces.size():
			return {}
	var capitals: Dictionary = {}
	var occupied: Dictionary = {}
	for place: Dictionary in data["places"]:
		if not _integer(place.get("cell"), 0, cells.size() - 1) or not _integer(place.get("province"), 1, provinces.size()):
			return {}
		var cell: int = int(place["cell"])
		if cells[cell] != place["province"] or occupied.has(cell) or place.get("kind") not in ["capital", "town", "village"]:
			return {}
		occupied[cell] = true
		place["cell"] = cell
		place["province"] = int(place["province"])
		if place["kind"] == "capital":
			var owner: int = provinces[cells[cell] - 1]["country"]
			if capitals.has(owner) or countries[owner - 1]["capital"] != place["name"]:
				return {}
			capitals[owner] = true
	if capitals.size() != countries.size():
		return {}
	data["cells"] = cells
	data["n"] = n
	return data


static func _integer(value: Variant, low: int, high: int) -> bool:
	return value is float and value >= low and value <= high and floorf(value) == value


static func _records(records: Variant, limit: int, ids: Dictionary) -> bool:
	if not records is Array or records.size() > limit:
		return false
	for row: Variant in records:
		if not row is Dictionary or not row.get("name") is String or row["name"].is_empty() or not row.get("id") is String:
			return false
		var id: String = row["id"]
		if id.is_empty() or id.length() > 19 or not id.is_valid_int() or id[0] < "1" or (id.length() == 19 and id > "9223372036854775807") or ids.has(id):
			return false
		ids[id] = true
	return true
