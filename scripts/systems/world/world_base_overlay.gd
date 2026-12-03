class_name WorldBaseOverlay
extends RefCounted

const MAX_LOADED_BASES: int = 3
const RIVERSIDE_SOURCE: String = BaseTemplateCatalog.SOURCE_ROOT + "MiniLife_Living_Riverside_Village_36.json"
const RIVERSIDE_CENTERLINE_PATH: String = "res://data/base_tiles/riverside_centerline.json"
const ROOFS_PATH: String = "res://data/base_tiles/roofs.json"
const TOKEN_TO_POINT_TYPE: Dictionary = {
	"settlement_castle": "castle",
	"settlement_city": "city",
	"settlement_fortress": "fortress",
	"settlement_village": "village",
	"settlement_village_2": "hamlet",
	"settlement_village_3": "city",
	"settlement_village_mark": "independent",
}
const SOLID_TOKENS: Array[String] = ["brick", "pillar", "stone_wall", "wood_wall", "water"]

var _seed: int = 0
var _enabled: bool = false
var _catalog: BaseTemplateCatalog = null
var _graph: WorldGraph = null
var _placements: Dictionary[Vector2i, Dictionary] = {}
var _empty_cells: Dictionary[Vector2i, bool] = {}
var _order: Array[Vector2i] = []
var _riverside_centers: Dictionary = {}
var _riverside_half_width: int = 3
var _preserved_bridge_water: Dictionary[Vector2i, bool] = {}
var _roof_templates: Dictionary = {}
var _roof_cache: Dictionary[Vector2i, Array] = {}


func setup(seed_value: int, generator_version: int) -> void:
	_seed = seed_value
	_enabled = generator_version >= 4
	_graph = WorldGraph.for_seed(seed_value, generator_version) if _enabled else null
	_placements.clear()
	_empty_cells.clear()
	_order.clear()
	_preserved_bridge_water.clear()
	_roof_cache.clear()
	if _enabled and _catalog == null:
		_catalog = BaseTemplateCatalog.load_default()
		if _catalog == null:
			_enabled = false
	if _enabled and _roof_templates.is_empty():
		var roof_file: FileAccess = FileAccess.open(ROOFS_PATH, FileAccess.READ)
		if roof_file != null:
			var roof_data: Variant = JSON.parse_string(roof_file.get_as_text())
			if roof_data is Dictionary and int(roof_data.get("schema_version", 0)) == 1:
				for entry: Variant in roof_data.get("templates", []):
					if entry is Dictionary:
						_roof_templates[str(entry.get("source", ""))] = entry
	if _enabled and _riverside_centers.is_empty():
		var file: FileAccess = FileAccess.open(RIVERSIDE_CENTERLINE_PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			if parsed is Dictionary and str(parsed.get("source", "")) == RIVERSIDE_SOURCE.trim_prefix(BaseTemplateCatalog.SOURCE_ROOT):
				var width: int = int(parsed.get("width", 0))
				if width >= 3 and width <= 15 and width % 2 == 1 and parsed.get("centers") is Dictionary:
					_riverside_half_width = width >> 1
					_riverside_centers = parsed["centers"]
		if _riverside_centers.is_empty():
			push_error("WorldBaseOverlay: riverside centerline is unavailable")


func token_at(tile: Vector2i) -> String:
	if not _enabled or not WorldLayout.contains_tile(tile):
		return ""
	var cell: Vector2i = GlobalLandscapeMap.cell_for_tile(tile)
	var placement: Dictionary = placement_for_cell(cell)
	if placement.is_empty():
		return ""
	var local: Vector2i = tile - cell * GlobalLandscapeMap.CELL_TILES - (placement["offset"] as Vector2i)
	var template: PackedBaseTemplate = placement["template"] as PackedBaseTemplate
	var token: String = template.block_at(local)
	if token == "water" and template.source_path == RIVERSIDE_SOURCE and not _riverside_centers.is_empty() and not _preserved_bridge_water.has(tile):
		if not _riverside_centers.has(str(local.y)) or absi(local.x - int(_riverside_centers[str(local.y)])) > _riverside_half_width:
			return ""
	return token


func roofs_for_cell(cell: Vector2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _roof_cache.has(cell):
		result.assign(_roof_cache[cell])
		return result
	var placement: Dictionary = placement_for_cell(cell)
	if placement.is_empty():
		_roof_cache[cell] = []
		return result
	var template: PackedBaseTemplate = placement["template"] as PackedBaseTemplate
	var relative: String = template.source_path.trim_prefix(BaseTemplateCatalog.SOURCE_ROOT)
	var entry: Dictionary = _roof_templates.get(relative, {})
	if int(entry.get("block_count", -1)) != template.block_count:
		_roof_cache[cell] = []
		return result
	var origin: Vector2i = cell * GlobalLandscapeMap.CELL_TILES + (placement["offset"] as Vector2i)
	for item: Variant in entry.get("rooms", []):
		if not item is Dictionary:
			continue
		var room: Dictionary = item as Dictionary
		var entrances: Array[Vector2i] = []
		for pair: Variant in room.get("entrances", []):
			if pair is Array and pair.size() == 2:
				entrances.append(origin + Vector2i(int(pair[0]), int(pair[1])))
		result.append({"rect": Rect2i(origin + Vector2i(int(room.get("x", 0)), int(room.get("y", 0))),
			Vector2i(int(room.get("width", 0)), int(room.get("height", 0)))),
			"floor": str(room.get("floor", "wood_floor")), "entrances": entrances})
	_roof_cache[cell] = result
	return result


func preserve_bridge_water(quest_state: Dictionary) -> void:
	var active_value: Variant = quest_state.get("active", {})
	if not active_value is Dictionary:
		return
	var active: Dictionary = active_value as Dictionary
	for id: Variant in active:
		if not active[id] is Dictionary:
			continue
		var state: Dictionary = active[id] as Dictionary
		if str(state.get("template_id", "")) != "q_village_bridge_24":
			continue
		var progress: Variant = state.get("progress", {})
		if not progress is Dictionary:
			continue
		var span: int = int((progress as Dictionary).get("required", 0))
		var site_key: String = str(state.get("bridge_site", ""))
		var direction_key: String = str(state.get("bridge_direction", ""))
		var site_parts: PackedStringArray = site_key.split(",")
		var direction_parts: PackedStringArray = direction_key.split(",")
		if span < 1 or span > 12 or site_parts.size() != 2 or direction_parts.size() != 2:
			continue
		if not site_parts[0].is_valid_int() or not site_parts[1].is_valid_int() or not direction_parts[0].is_valid_int() or not direction_parts[1].is_valid_int():
			continue
		var site: Vector2i = Config.key_to_vec2i(site_key)
		var direction: Vector2i = Config.key_to_vec2i(direction_key)
		if not WorldLayout.contains_tile(site) or direction not in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			continue
		for index: int in range(span):
			var tile: Vector2i = site + direction * index
			if WorldLayout.contains_tile(tile):
				_preserved_bridge_water[tile] = true


func placement_for_cell(cell: Vector2i) -> Dictionary:
	if not _enabled or _empty_cells.has(cell):
		return {}
	if _placements.has(cell):
		return _placements[cell]
	var site: Dictionary = _graph.site_for_cell(cell)
	var point_type: String = str(TOKEN_TO_POINT_TYPE.get(site.get("token", ""), ""))
	if point_type.is_empty():
		_empty_cells[cell] = true
		return {}
	var source: String = _catalog.choose(point_type, _seed, cell)
	if source.is_empty():
		_empty_cells[cell] = true
		return {}
	var template: PackedBaseTemplate = PackedBaseTemplate.load_from_source(source)
	if template == null:
		_empty_cells[cell] = true
		return {}
	var offset: Vector2i = (site["tile"] as Vector2i) - cell * GlobalLandscapeMap.CELL_TILES - Vector2i(500, 500)
	offset.x = clampi(offset.x, -template.bounds.position.x, 1000 - template.bounds.end.x)
	offset.y = clampi(offset.y, -template.bounds.position.y, 1000 - template.bounds.end.y)
	var placement: Dictionary = {"template": template, "offset": offset, "site": site}
	_placements[cell] = placement
	_order.append(cell)
	if _order.size() > MAX_LOADED_BASES:
		_placements.erase(_order.pop_front())
	return placement


static func is_solid(token: String) -> bool:
	return SOLID_TOKENS.has(token)
