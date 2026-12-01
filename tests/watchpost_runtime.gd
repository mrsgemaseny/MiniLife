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
	GameManager.start_new_game(4321, "watchpost_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	var village: AlifeSettlement = null
	var site: Dictionary = {}
	for candidate: AlifeSettlement in WorldSimulation.world.settlements.all():
		if candidate.settlement_type != "village":
			continue
		var candidate_site: Dictionary = {}
		SignalBus.watchpost_site_queried.emit(candidate.tile, candidate_site)
		if not candidate_site.is_empty():
			village = candidate
			site = candidate_site
			break
	check(village != null and site.has("wall") and site.has("torch"), "A village has a buildable roadside site")
	if village == null:
		get_tree().quit(1)
		return
	var wall: Vector2i = site["wall"]
	var torch: Vector2i = site["torch"]
	var graph: WorldGraph = (main.get_node("World") as WorldSystem)._terrain.get_graph()
	check(not graph.is_road_at(Vector2(wall) + Vector2(0.5, 0.5)) and not graph.is_road_at(Vector2(torch) + Vector2(0.5, 0.5)), "Post leaves road clear")
	SignalBus.player_teleport_requested.emit(Config.world_to_iso(wall + Vector2i(2, 0)))
	for frame: int in range(100):
		await get_tree().process_frame
	var player: Node = get_tree().get_first_node_in_group("player")
	var inventory: InventoryComponent = player.get("inventory") as InventoryComponent
	var progression: ProgressionSystem = main.get_node("Systems/ProgressionSystem") as ProgressionSystem
	progression.current_level = maxi(2, progression.current_level)
	var quests: QuestSystem = main.get_node("Systems/QuestSystem") as QuestSystem
	SignalBus.local_rep_change_requested.emit(village.settlement_id, 40, "watchpost_verification")
	var offers: Dictionary = {}
	SignalBus.village_quest_offers_queried.emit(village.settlement_id, offers)
	var offered: bool = false
	for offer: Dictionary in offers.get("offers", []):
		offered = offered or str(offer.get("id", "")) == "q_village_watchpost_26"
	check(offered, "Elder offers a watchpost where a roadside site exists")
	check(quests.start_village_quest("q_village_watchpost_26", village.settlement_id), "Watchpost quest starts")
	var quest_id: String = "q_village_watchpost_26@" + village.settlement_id
	check(inventory.add_item("wood", 2) == 2 and inventory.add_item("torch", 1) == 1, "Builder has wall and torch materials")
	var building: BuildingSystem = main.get_node("World/BuildingSystem") as BuildingSystem
	check(building.has_materials(player, "wood_wall") and building.can_place_block("wood_wall", wall), "Marked wall site is buildable when loaded")
	SignalBus.structure_built.emit("wood_wall", wall + Vector2i(20, 0))
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 0, "Wall away from the marked site does not count")
	SignalBus.build_requested.emit("wood_wall", wall, player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 1, "Real roadside wall counts")
	check(inventory.count_of("wood") == 0, "Wall spends wood")
	var bundle: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(bundle)
	SignalBus.save_data_loaded.emit(bundle)
	SignalBus.game_started.emit(4321, "watchpost_verification", false)
	for frame: int in range(10):
		await get_tree().process_frame
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 1, "Partial watchpost progress survives save and load")
	village = WorldSimulation.world.settlements.find(village.settlement_id) as AlifeSettlement
	SignalBus.build_requested.emit("torch", torch, player)
	check(int(quests._active_quests[quest_id]["progress"]["current"]) == 2, "Real adjacent torch finishes construction")
	check(inventory.count_of("torch") == 0, "Torch material is consumed")
	if DisplayServer.get_name() != "headless":
		for frame: int in range(3):
			await get_tree().process_frame
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			preview.save_png(ProjectSettings.globalize_path("user://watchpost_preview.png"))
	var garrison_before: int = village.garrison
	quests.complete_quest(quest_id)
	check(quests._completed_quests.has(quest_id) and village.garrison == garrison_before + 1, "Completed post adds a village guard")
	print("WATCHPOST RUNTIME: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
