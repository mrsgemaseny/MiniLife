extends Node

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.get_node("Systems/SaveSystem").free()
	SaveSystem.instance = null
	GameManager.start_new_game(4321, "riverside_water_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	var world: WorldSystem = main.get_node("World") as WorldSystem
	var village: Dictionary = {}
	SignalBus.village_quest_settlement_queried.emit("settlement_08_14", village)
	check(village.has("tile"), "Riverside village exists")
	if not village.has("tile"):
		get_tree().quit(1)
		return
	var cell: Vector2i = GlobalLandscapeMap.cell_for_tile(village["tile"])
	var placement: Dictionary = world._base_overlay.placement_for_cell(cell)
	check(not placement.is_empty(), "Riverside village has an authored base")
	if placement.is_empty():
		get_tree().quit(1)
		return
	var template: PackedBaseTemplate = placement["template"] as PackedBaseTemplate
	check(template.source_path == WorldBaseOverlay.RIVERSIDE_SOURCE, "Expected riverside source is assigned")
	var row: int = 400
	var old_water: Array[Vector2i] = []
	var visible_water: Array[Vector2i] = []
	var origin: Vector2i = cell * GlobalLandscapeMap.CELL_TILES + (placement["offset"] as Vector2i)
	for x: int in range(template.bounds.position.x, template.bounds.end.x):
		var local: Vector2i = Vector2i(x, row)
		if template.block_at(local) != "water":
			continue
		var tile: Vector2i = origin + local
		old_water.append(tile)
		if world._base_overlay.token_at(tile) == "water":
			visible_water.append(tile)
	check(old_water.size() >= 18 and visible_water.size() >= 3 and visible_water.size() <= 7, "Authored river is narrowed to a usable crossing")
	var river_rows: int = 0
	var width_errors: int = 0
	for y: int in range(template.bounds.position.y, template.bounds.end.y):
		var authored_count: int = 0
		var narrowed_count: int = 0
		for x: int in range(template.bounds.position.x, template.bounds.end.x):
			var local: Vector2i = Vector2i(x, y)
			if template.block_at(local) != "water":
				continue
			authored_count += 1
			if world._base_overlay.token_at(origin + local) == "water":
				narrowed_count += 1
		if authored_count > 0:
			river_rows += 1
			if narrowed_count != 7:
				width_errors += 1
	check(river_rows >= 300 and width_errors == 0, "Whole authored river retains a continuous seven-tile channel")
	if old_water.is_empty():
		get_tree().quit(1)
		return
	var old_bank: Vector2i = old_water[0]
	check(world._base_overlay.token_at(old_bank).is_empty() and world.get_tile(old_bank).passable, "Former wide water becomes passable ground")
	var landing: Vector2i = visible_water[0] + Vector2i(-5, 0) if not visible_water.is_empty() else old_bank
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(landing))
	for frame: int in range(80):
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			preview.save_png(ProjectSettings.globalize_path("user://riverside_narrow_preview.png"))
	var save: Dictionary = world.get_save_data()
	save["quests"] = {"active": {"old_bridge": {
		"template_id": "q_village_bridge_24", "bridge_site": Config.vec2i_to_key(old_bank),
		"bridge_direction": Config.vec2i_to_key(Vector2i.RIGHT), "progress": {"required": 3}
	}}}
	world.load_save_data(save)
	check(world._base_overlay.token_at(old_bank) == "water" and not world.get_tile(old_bank).passable, "Existing saved bridge site retains its water tiles")
	print("RIVERSIDE WATER: ", "PASS" if failures == 0 else "FAIL", " old=", old_water.size(), " current=", visible_water.size())
	get_tree().quit(0 if failures == 0 else 1)
