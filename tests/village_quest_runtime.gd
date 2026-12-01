extends Node

var inventory: InventoryComponent = InventoryComponent.new()
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	add_to_group("player")
	call_deferred("run")

func run() -> void:
	var reputation: ReputationSystem = ReputationSystem.new()
	add_child(reputation)
	var quests: QuestSystem = QuestSystem.new()
	add_child(quests)
	SignalBus.game_started.emit(4321, "village_quest_verification", true)
	var village: AlifeSettlement = null
	for candidate: AlifeSettlement in WorldSimulation.world.settlements.all():
		if candidate.settlement_type == "village" and candidate.status == AlifeSettlement.Status.NORMAL:
			village = candidate
			break
	check(village != null, "A real village exists")
	check(DataRegistry.get_rows("quests_village").size() == 30, "All village templates load")
	if village == null:
		get_tree().quit(1)
		return
	var id: String = village.settlement_id
	var before: float = float(village.stockpile.get("wood", 0.0))
	check(quests.start_village_quest("q_village_wood_01", id), "Village quest binds to a real settlement")
	var quest_id: String = "q_village_wood_01@" + id
	check(str(quests._active_quests[quest_id].get("settlement_id", "")) == id, "Quest state stores settlement id")
	quests.complete_quest(quest_id)
	check(quests._active_quests.has(quest_id) and float(village.stockpile.get("wood", 0.0)) == before, "Delivery cannot complete without goods")
	check(inventory.add_item("wood", 6) == 6, "Player can carry quest goods")
	quests.complete_quest(quest_id)
	check(quests._completed_quests.has(quest_id) and not quests._active_quests.has(quest_id), "Delivery completes once")
	check(inventory.count_of("wood") == 0 and float(village.stockpile.get("wood", 0.0)) == before + 6.0, "Goods move from player to village")
	check(inventory.silver == 12 and reputation.get_local(id) == 5, "Player receives silver and local reputation")
	quests.complete_quest(quest_id)
	check(float(village.stockpile.get("wood", 0.0)) == before + 6.0, "Repeated turn in cannot duplicate village stock")
	var prosperity_before: float = village.prosperity
	check(quests.start_village_quest("q_village_water_05", id), "Second template loads for same village")
	quests.fail_quest("q_village_water_05@" + id, "verification")
	check(village.prosperity == maxf(0.0, prosperity_before - 2.0), "Failed quest changes village prosperity")
	var bundle: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(bundle)
	check(bundle.get("world", {}).has("alife") and bundle.get("world", {}).has("quests"), "Village and quest state enter same save bundle")
	SignalBus.save_data_loaded.emit(bundle)
	SignalBus.game_started.emit(4321, "village_quest_verification", false)
	var restored: AlifeSettlement = WorldSimulation.world.settlements.find(id) as AlifeSettlement
	check(restored != null and float(restored.stockpile.get("wood", 0.0)) == before + 6.0, "Village ripple survives reload")
	check(quests._completed_quests.has(quest_id), "Quest completion survives reload")
	SignalBus.local_rep_change_requested.emit(id, 95, "verification")
	for row: Dictionary in DataRegistry.get_rows("quests_village"):
		var template_id: String = str(row.get("id", ""))
		# Bridge requires a real water crossing and is covered by bridge_repair_runtime.
		if template_id in ["q_village_wood_01", "q_village_water_05", "q_village_bridge_24", "q_village_watchpost_26"]:
			continue
		check(quests.start_village_quest(template_id, id), "Village template can bind: " + template_id)
	var tools_id: String = "q_village_missing_tools_23@" + id
	var distant_store: StructureEntity = StructureEntity.new()
	distant_store.structure_id = "storage"
	distant_store.tile_pos = restored.tile + Vector2i(100, 0)
	add_child(distant_store)
	distant_store.interact(self)
	var store: StructureEntity = StructureEntity.new()
	store.structure_id = "storage"
	store.tile_pos = restored.tile + Vector2i(2, 2)
	add_child(store)
	SignalBus.village_resident_spoken_to.emit(id, "worker_one")
	SignalBus.village_resident_spoken_to.emit(id, "worker_one")
	check(int(quests._active_quests[tools_id]["progress"]["current"]) == 0, "Repeated witness does not solve missing tools")
	var tools_save: Dictionary = {"world": {}}
	SignalBus.save_data_requested.emit(tools_save)
	SignalBus.save_data_loaded.emit(tools_save)
	SignalBus.game_started.emit(4321, "village_quest_verification", false)
	restored = WorldSimulation.world.settlements.find(id) as AlifeSettlement
	SignalBus.village_resident_spoken_to.emit(id, "worker_two")
	check(int(quests._active_quests[tools_id]["progress"]["current"]) == 0, "Distant storage does not solve missing tools")
	store.interact(self)
	check(int(quests._active_quests[tools_id]["progress"]["current"]) == 1, "Two witnesses and local storage solve missing tools after reload")
	var iron_before: float = float(restored.stockpile.get("iron_ingot", 0.0))
	quests.complete_quest(tools_id)
	check(quests._completed_quests.has(tools_id) and float(restored.stockpile.get("iron_ingot", 0.0)) == iron_before + 2.0, "Missing tools reward restores village iron")
	store.queue_free()
	distant_store.queue_free()
	var food_before: float = restored.food
	var hunt_id: String = "q_village_boar_29@" + id
	var hunted_boar: EnemyBase = EnemyBase.new()
	hunted_boar.enemy_id = "forest_boar"
	hunted_boar.global_position = Config.world_to_iso(restored.tile + Vector2i(100, 0))
	SignalBus.entity_died.emit(hunted_boar, "player")
	check(int(quests._active_quests[hunt_id]["progress"]["current"]) == 0, "Distant boar does not satisfy village hunt")
	hunted_boar.global_position = Config.world_to_iso(restored.tile + Vector2i(12, 0))
	SignalBus.entity_died.emit(hunted_boar, "world")
	check(int(quests._active_quests[hunt_id]["progress"]["current"]) == 0, "Non-player kill does not satisfy village hunt")
	SignalBus.entity_died.emit(hunted_boar, "player")
	hunted_boar.free()
	quests.complete_quest(hunt_id)
	check(quests._completed_quests.has(hunt_id) and restored.food == food_before + 8.0, "Local player kill completes hunt and changes village food")
	print("VILLAGE QUEST RUNTIME: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
