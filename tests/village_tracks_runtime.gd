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
	GameManager.start_new_game(4321, "village_tracks_verification")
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
	var quests: QuestSystem = main.get_node("Systems/QuestSystem") as QuestSystem
	var world: WorldSystem = main.get_node("World") as WorldSystem
	var quest_id: String = "q_village_tracks_04@" + village_id
	SignalBus.local_rep_change_requested.emit(village_id, 100, "tracks_verification")
	var available: Dictionary = {}
	SignalBus.village_quest_offers_queried.emit(village_id, available)
	var offered: bool = false
	for offer: Dictionary in available.get("offers", []):
		if str(offer.get("id", "")) == "q_village_tracks_04":
			offered = true
	check(offered, "Tracks investigation appears in elder offers")
	check(quests.start_village_quest("q_village_missing_tools_23", village_id), "Tools quest starts alongside tracks")
	check(quests.start_village_quest("q_village_tracks_04", village_id), "Tracks quest starts")
	if not quests._active_quests.has(quest_id):
		get_tree().quit(1)
		return
	var tile: Vector2i = Config.key_to_vec2i(str(quests._active_quests[quest_id]["tracks_site_tile"]))
	var tools_tile: Vector2i = Config.key_to_vec2i(str(quests._active_quests["q_village_missing_tools_23@" + village_id]["tools_cache_tile"]))
	check(tile != tools_tile, "Quest props occupy different tiles")
	var mark: StructureEntity = world._village_quest_props.get(quest_id, {}).get("node") as StructureEntity
	check(is_instance_valid(mark) and not world.get_tile(tile).passable, "Cart mark is present and reserves its tile")
	var player: Node = get_tree().get_first_node_in_group("player")
	SignalBus.structure_interacted.emit("storage", village.tile + Vector2i(2, 2), player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 0, "Unrelated chest does not reveal mark")
	quests.complete_quest(quest_id)
	check(quests._active_quests.has(quest_id), "Quest cannot turn in before inspection")
	var bundle: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(bundle)
	SignalBus.save_data_loaded.emit(bundle)
	SignalBus.game_started.emit(4321, "village_tracks_verification", false)
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(tile + Vector2i(-2, 1)))
	for frame: int in range(140):
		await get_tree().process_frame
	mark = world._village_quest_props.get(quest_id, {}).get("node") as StructureEntity
	check(is_instance_valid(mark), "Cart mark respawns after loading")
	if DisplayServer.get_name() != "headless":
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			var path: String = ProjectSettings.globalize_path("user://village_tracks_preview.png")
			if preview.save_png(path) == OK:
				print("VILLAGE TRACKS PREVIEW: ", path)
	if is_instance_valid(mark):
		mark.interact(player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 1, "Inspecting mark advances quest once")
	if is_instance_valid(mark):
		mark.interact(player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 1, "Repeated inspection grants no extra progress")
	village = WorldSimulation.world.settlements.find(village_id) as AlifeSettlement
	var before: float = village.food
	quests.complete_quest(quest_id)
	check(quests._completed_quests.has(quest_id) and village.food == before + 4.0, "Turn in restores village food")
	check(not world._village_quest_prop_tiles.has(Config.vec2i_to_key(tile)), "Completed mark no longer reserves a tile")
	quests.complete_quest(quest_id)
	check(village.food == before + 4.0, "Repeated turn in cannot duplicate food")
	print("VILLAGE TRACKS: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
