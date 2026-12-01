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
	GameManager.start_new_game(4321, "bridge_repair_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	var settlement_id: String = "settlement_08_14"
	var settlement: Dictionary = {}
	SignalBus.village_quest_settlement_queried.emit(settlement_id, settlement)
	check(settlement.has("tile"), "Authored riverside village exists")
	if not settlement.has("tile"):
		get_tree().quit(1)
		return
	var bridge: Dictionary = {}
	SignalBus.bridge_site_queried.emit(settlement["tile"], bridge)
	check(bridge.has("site") and bridge.has("direction"), "Village has a repairable water crossing")
	if not bridge.has("site"):
		get_tree().quit(1)
		return
	var site: Vector2i = bridge["site"]
	var direction: Vector2i = bridge["direction"]
	var span: int = int(bridge["length"])
	print("BRIDGE_SITE: ", site, " direction=", direction, " length=", span)
	var shore: Vector2i = site - direction
	var world: WorldSystem = main.get_node("World") as WorldSystem
	check(world.is_passable(shore), "Bridge starts at a walkable shore")
	check(world.is_passable(site + direction * span), "Bridge ends at a walkable opposite shore")
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(shore))
	for frame: int in range(100):
		await get_tree().process_frame
	var player: Node = get_tree().get_first_node_in_group("player")
	var inventory: InventoryComponent = player.get("inventory") as InventoryComponent
	var progression: ProgressionSystem = main.get_node("Systems/ProgressionSystem") as ProgressionSystem
	progression.current_level = maxi(2, progression.current_level)
	check(inventory.add_item("wood", span * 2) == span * 2, "Builder receives bridge materials")
	var quest_id: String = "q_village_bridge_24@" + settlement_id
	var quests: QuestSystem = main.get_node("Systems/QuestSystem") as QuestSystem
	var offers: Dictionary = {}
	SignalBus.village_quest_offers_queried.emit(settlement_id, offers)
	var bridge_offered: bool = false
	for offer: Dictionary in offers.get("offers", []):
		bridge_offered = bridge_offered or str(offer.get("id", "")) == "q_village_bridge_24"
	check(bridge_offered, "Elder advertises the repairable bridge")
	var started: Dictionary = {}
	SignalBus.village_quest_start_requested.emit("q_village_bridge_24", settlement_id, started)
	check(bool(started.get("started", false)), "Elder can offer the bridge repair")
	if not bool(started.get("started", false)):
		get_tree().quit(1)
		return
	var elsewhere: Vector2i = shore + Vector2i(20, 20)
	SignalBus.bridge_plank_placed.emit(elsewhere)
	check(int(quests._active_quests[quest_id].progress.current) == 0, "An unrelated plank does not count")
	for index: int in range(span):
		var tile: Vector2i = site + direction * index
		if index >= 4:
			SignalBus.player_teleport_requested.emit(Config.world_to_iso(site + direction * (index - 3)))
		var before: Dictionary = {}
		SignalBus.world_tile_queried.emit(tile, before)
		check(str(before.get("tile_id", "")) == "water" and not bool(before.get("passable", true)), "Repair site begins as blocked water")
		SignalBus.build_requested.emit("floor", tile, player)
		var after: Dictionary = {}
		SignalBus.world_tile_queried.emit(tile, after)
		check(bool(after.get("passable", false)) and str(after.get("structure_id", "")) == "floor", "Built plank makes water passable")
		check(int(quests._active_quests[quest_id].progress.current) == index + 1, "Real placement advances bridge quest")
		if index == 1:
			var snapshot: Dictionary = {}
			SignalBus.save_data_requested.emit(snapshot)
			var restored: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
			SignalBus.save_data_loaded.emit(restored)
			SignalBus.game_started.emit(4321, "bridge_repair_verification", false)
			for frame: int in range(10):
				await get_tree().process_frame
			check(int(quests._active_quests[quest_id].progress.current) == 2, "Partial bridge progress survives save and load")
	check(inventory.count_of("wood") == 0, "Bridge planks consume construction materials")
	var route: Array[Vector2i] = PathfindingService.compute_local_route(shore, site + direction * span, world.is_passable)
	check(not route.is_empty() and route.back() == site + direction * span, "Pathfinding can cross the repaired bridge")
	var turn_ins: Dictionary = {}
	SignalBus.village_quest_offers_queried.emit(settlement_id, turn_ins)
	var bridge_ready: bool = false
	for entry: Dictionary in turn_ins.get("turn_ins", []):
		bridge_ready = bridge_ready or str(entry.get("id", "")) == quest_id
	check(bridge_ready, "Elder offers turn-in after the third plank")
	if DisplayServer.get_name() != "headless":
		for frame: int in range(5):
			await get_tree().process_frame
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			var path: String = ProjectSettings.globalize_path("user://bridge_repair_preview.png")
			if preview.save_png(path) == OK:
				print("BRIDGE_REPAIR_PREVIEW: ", path)
	SignalBus.quest_turn_in_requested.emit(quest_id)
	check(quests._completed_quests.has(quest_id), "Completed bridge can be turned in")
	print("BRIDGE_REPAIR_RESULT: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
