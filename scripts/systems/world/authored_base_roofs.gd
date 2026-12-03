class_name AuthoredBaseRoofs
extends Node2D

const Materials = preload("res://scripts/systems/world/settlement_materials.gd")

var _overlay: WorldBaseOverlay
var _world: Node2D
var _player_tile: Vector2i = Vector2i(-99999, -99999)
var _last_bounds: Rect2i
var _last_draw_usec: int = 0
var _last_draw_count: int = 0


func configure(overlay: WorldBaseOverlay, world: Node2D) -> void:
	_overlay = overlay
	_world = world
	z_index = 2
	queue_redraw()


func _ready() -> void:
	SignalBus.player_tile_changed.connect(_on_player_tile_changed)
	SignalBus.fog_batch_updated.connect(func(_changes: Array) -> void: queue_redraw())


func _on_player_tile_changed(tile: Vector2i) -> void:
	_player_tile = tile
	queue_redraw()


func _process(_delta: float) -> void:
	if _overlay == null:
		return
	var bounds: Rect2i = _visible_tile_bounds()
	if bounds != _last_bounds:
		_last_bounds = bounds
		queue_redraw()


func _draw() -> void:
	if _overlay == null or _world == null or _player_tile.x < 0:
		return
	var started: int = Time.get_ticks_usec()
	var drawn: int = 0
	var bounds: Rect2i = _visible_tile_bounds()
	var first: Vector2i = GlobalLandscapeMap.cell_for_tile(bounds.position)
	var last: Vector2i = GlobalLandscapeMap.cell_for_tile(bounds.end - Vector2i.ONE)
	for cell_y: int in range(first.y, last.y + 1):
		for cell_x: int in range(first.x, last.x + 1):
			for detail: Dictionary in _overlay.roofs_for_cell(Vector2i(cell_x, cell_y)):
				var room: Rect2i = detail["rect"] as Rect2i
				var roof: Rect2i = room.grow(1)
				if not roof.intersects(bounds) or roof.has_point(_player_tile):
					continue
				var nearest: Vector2i = Vector2i(clampi(_player_tile.x, room.position.x, room.end.x - 1),
					clampi(_player_tile.y, room.position.y, room.end.y - 1))
				if int(_world.call("get_fog_state", nearest)) == 0:
					continue
				_draw_roof(roof, bounds, str(detail.get("floor", "wood_floor")), detail.get("entrances", []))
				drawn += 1
	_last_draw_usec = Time.get_ticks_usec() - started
	_last_draw_count = drawn


func _draw_roof(roof: Rect2i, visible: Rect2i, floor: String, entrances: Array) -> void:
	var top_left: Vector2 = Config.world_to_iso(roof.position) - Vector2(Config.HALF_TILE)
	var size: Vector2 = Vector2(roof.size * Config.TILE_SIZE)
	var outline: Rect2 = Rect2(top_left, size)
	var stone: bool = floor == "stone_floor"
	var material: int = Materials.Kind.SLATE if stone else Materials.Kind.SHINGLES
	var base_color: Color = Color("45484b") if stone else Color("725741")
	draw_rect(Rect2(top_left + Vector2(7.0, 10.0), size), Color(0.08, 0.07, 0.06, 0.28))
	draw_rect(outline, base_color)
	var clipped: Rect2i = roof.intersection(visible)
	for y: int in range(clipped.position.y, clipped.end.y):
		for x: int in range(clipped.position.x, clipped.end.x):
			var tile: Vector2i = Vector2i(x, y)
			var tint: Color = Color("c8c0b4") if stone else Color("a5947e")
			if y >= roof.position.y + roof.size.y / 2:
				tint = tint.darkened(0.14)
			Materials.draw_ground(self, tile, material, 1, tint)
	var ridge_y: float = top_left.y + size.y * 0.5
	draw_line(Vector2(top_left.x, ridge_y), Vector2(top_left.x + size.x, ridge_y), base_color.darkened(0.35), 3.0)
	draw_rect(outline, base_color.darkened(0.42), false, 3.0)
	var door_texture: Texture2D = StructureEntity._get_structure_tex("door")
	for entrance: Vector2i in entrances:
		if not visible.has_point(entrance):
			continue
		var vertical: bool = entrance.x <= roof.position.x + 1 or entrance.x >= roof.end.x - 2
		var door_center: Vector2 = Config.world_to_iso(entrance)
		draw_set_transform(door_center, PI * 0.5 if vertical else 0.0)
		draw_rect(Rect2(-33.0, -18.0, 66.0, 36.0), base_color.darkened(0.55))
		if door_texture != null:
			draw_texture_rect(door_texture, Rect2(-30.0, -15.0, 60.0, 30.0), false)
		draw_set_transform(Vector2.ZERO)


func _visible_tile_bounds() -> Rect2i:
	var screen: Vector2 = get_viewport().get_visible_rect().size
	var inverse: Transform2D = get_global_transform_with_canvas().affine_inverse()
	var first: Vector2 = inverse * Vector2.ZERO
	var last: Vector2 = inverse * screen
	var start: Vector2i = Vector2i(floori(minf(first.x, last.x) / Config.TILE_SIZE.x) - 2,
		floori(minf(first.y, last.y) / Config.TILE_SIZE.y) - 2)
	var end: Vector2i = Vector2i(ceili(maxf(first.x, last.x) / Config.TILE_SIZE.x) + 3,
		ceili(maxf(first.y, last.y) / Config.TILE_SIZE.y) + 3)
	return Rect2i(start, end - start)
