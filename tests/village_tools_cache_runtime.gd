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
	GameManager.start_new_game(4321, "village_tools_cache_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	var village: AlifeSettlement = null
	var nearest: int = 2147483647
	for candidate: AlifeSettlement in WorldSimulation.world.settlements.all():
		if candidate.settlement_type != "village" or candidate.status != AlifeSettlement.Status.NORMAL:
			continue
		var distance: int = Config.tile_distance(candidate.tile, WorldLayout.start_tile())
		if distance < nearest:
			nearest = distance
			village = candidate
	check(village != null, "Village exists")
	if village == null:
		get_tree().quit(1)
		return
	var village_id: String = village.settlement_id
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(village.tile))
	for frame: int in range(100):
		await get_tree().process_frame
	SignalBus.local_rep_change_requested.emit(village_id, 100, "tools_cache_verification")
	var quests: QuestSystem = main.get_node("Systems/QuestSystem") as QuestSystem
	var world: WorldSystem = main.get_node("World") as WorldSystem
	var quest_id: String = "q_village_missing_tools_23@" + village_id
	check(quests.start_village_quest("q_village_missing_tools_23", village_id), "Missing tools quest starts")
	if not quests._active_quests.has(quest_id):
		get_tree().quit(1)
		return
	var tile: Vector2i = Config.key_to_vec2i(str(quests._active_quests[quest_id]["tools_cache_tile"]))
	var cache: StructureEntity = world._village_quest_props.get(quest_id, {}).get("node") as StructureEntity
	check(is_instance_valid(cache) and not world.get_tile(tile).passable, "Quest cache is present and reserves its tile")
	var player: Node = get_tree().get_first_node_in_group("player")
	SignalBus.village_resident_spoken_to.emit(village_id, "worker_one")
	SignalBus.village_resident_spoken_to.emit(village_id, "worker_one")
	SignalBus.village_resident_spoken_to.emit(village_id, "worker_two")
	SignalBus.structure_interacted.emit("storage", village.tile + Vector2i(2, 2), player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 0, "Unrelated chest does not count")
	var bundle: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(bundle)
	SignalBus.save_data_loaded.emit(bundle)
	SignalBus.game_started.emit(4321, "village_tools_cache_verification", false)
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(tile + Vector2i(-2, 1)))
	for frame: int in range(180):
		await get_tree().process_frame
	cache = world._village_quest_props.get(quest_id, {}).get("node") as StructureEntity
	check(is_instance_valid(cache), "Quest cache respawns after loading")
	var legacy_bundle: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(legacy_bundle)
	(legacy_bundle["world"]["quests"]["active"][quest_id] as Dictionary).erase("tools_cache_tile")
	SignalBus.save_data_loaded.emit(legacy_bundle)
	SignalBus.game_started.emit(4321, "village_tools_cache_verification", false)
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(village.tile))
	for frame: int in range(100):
		await get_tree().process_frame
	check(quests._active_quests[quest_id].has("tools_cache_tile"), "Older active quest gains a cache site when village loads")
	cache = world._village_quest_props.get(quest_id, {}).get("node") as StructureEntity
	check(is_instance_valid(cache), "Older quest cache appears in the world")
	if DisplayServer.get_name() != "headless":
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			var path: String = ProjectSettings.globalize_path("user://village_tools_cache_preview.png")
			if preview.save_png(path) == OK:
				print("VILLAGE TOOLS CACHE PREVIEW: ", path)
	if is_instance_valid(cache):
		cache.interact(player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 1, "Two witnesses and cache inspection solve objective")
	village = WorldSimulation.world.settlements.find(village_id) as AlifeSettlement
	var before: float = float(village.stockpile.get("iron_ingot", 0.0))
	quests.complete_quest(quest_id)
	check(quests._completed_quests.has(quest_id) and float(village.stockpile.get("iron_ingot", 0.0)) == before + 2.0, "Turn in restores village iron")
	check(not world._village_quest_prop_tiles.has(Config.vec2i_to_key(tile)), "Completed cache no longer reserves a tile")
	print("VILLAGE TOOLS CACHE: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
