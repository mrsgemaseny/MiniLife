class_name QuestSystem
extends Node

const SUPPORTED_VILLAGE_OFFERS: Array[String] = ["q_village_wood_01", "q_village_herbs_02", "q_village_fence_03", "q_village_tracks_04", "q_village_water_05", "q_village_missing_tools_23", "q_village_bridge_24", "q_village_watchpost_26"]

var _quests_defs: Dictionary = {}
var _active_quests: Dictionary = {} # quest_id -> Dictionary state
var _completed_quests: Dictionary = {}
var _failed_quests: Dictionary = {}

func _ready() -> void:
	_quests_defs = DataRegistry.get_table("quests")
	_connect_signals()
	SignalBus.game_started.connect(_on_game_started)

func _on_game_started(_seed: int, _slot: String, is_new: bool) -> void:
	if not is_new:
		return
	_active_quests.clear()
	SignalBus.village_quest_props_clear_requested.emit()
	_completed_quests.clear()
	_failed_quests.clear()
	_start_initial_quest()
	_emit_snapshot()

func _start_initial_quest() -> void:
	if _active_quests.is_empty() and _completed_quests.is_empty():
		var first_id: String = "cull_wolves_01" if _quests_defs.has("cull_wolves_01") else ""
		if first_id.is_empty() and not _quests_defs.is_empty():
			first_id = str(_quests_defs.keys()[0])
		if not first_id.is_empty():
			start_quest(first_id, "village_elder")

func _connect_signals() -> void:
	SignalBus.quest_start_requested.connect(start_quest)
	SignalBus.quest_turn_in_requested.connect(complete_quest)
	SignalBus.village_quest_offers_queried.connect(_on_village_quest_offers_queried)
	SignalBus.village_quest_start_requested.connect(_on_village_quest_start_requested)
	SignalBus.village_resident_spoken_to.connect(_on_village_resident_spoken_to)
	SignalBus.village_quest_prop_interacted.connect(_on_village_quest_prop_interacted)
	SignalBus.chunk_loaded.connect(_on_chunk_loaded)
	SignalBus.village_quest_action_performed.connect(_on_village_quest_action_performed)
	SignalBus.bridge_plank_placed.connect(_on_bridge_plank_placed)
	SignalBus.hour_passed.connect(_on_hour_passed)
	SignalBus.npc_killed.connect(_on_npc_killed)
	SignalBus.entity_died.connect(_on_entity_died)
	SignalBus.item_crafted.connect(_on_item_crafted)
	SignalBus.structure_built.connect(_on_structure_built)
	SignalBus.resource_harvested.connect(_on_resource_harvested)
	SignalBus.poi_discovered.connect(_on_poi_discovered)
	SignalBus.save_data_requested.connect(_on_save_data_requested)
	SignalBus.save_data_loaded.connect(_on_save_data_loaded)

func start_quest(quest_id: String, _giver_id: String = "") -> bool:
	if _active_quests.has(quest_id) or _completed_quests.has(quest_id):
		return false
	if not _quests_defs.has(quest_id):
		return false
	var def: Dictionary = _quests_defs[quest_id]
	var obj: Dictionary = def.get("objective", {})
	var req_count: int = int(obj.get("count", def.get("required_count", 1)))
	var target_id: String = str(obj.get("target_id", obj.get("item_id", obj.get("structure_id", obj.get("poi_id", def.get("target_id", ""))))))
	var q_title: String = str(def.get("title", def.get("name", quest_id.replace("_", " ").capitalize())))

	var state: Dictionary = {
		"id": quest_id,
		"title": q_title,
		"type": str(def.get("type", "survive")),
		"target_id": target_id,
		"giver_faction": str(def.get("giver_faction", "")),
		"time_limit": float(def.get("time_limit", def.get("time_limit_hours", -1.0))),
		"elapsed_hours": 0.0,
		"progress": {"current": 0, "required": maxi(1, req_count)}
	}
	_active_quests[quest_id] = state
	SignalBus.quest_started.emit(quest_id)
	_emit_snapshot()
	return true

func start_village_quest(template_id: String, settlement_id: String) -> bool:
	var template: Dictionary = DataRegistry.get_entry("quests_village", template_id)
	if template.is_empty() or settlement_id.is_empty():
		return false
	var settlement: Dictionary = {}
	SignalBus.village_quest_settlement_queried.emit(settlement_id, settlement)
	if settlement.is_empty() or str(settlement.get("settlement_type", "")) != "village":
		return false
	var reputation: Dictionary = {}
	SignalBus.local_rep_queried.emit(settlement_id, reputation)
	var required_rep: int = int(template.get("min_reputation", -2))
	if required_rep > -2 and (not reputation.has("value") or int(reputation["value"]) < required_rep * 20):
		return false
	var quest_id: String = template_id + "@" + settlement_id
	if _active_quests.has(quest_id) or _completed_quests.has(quest_id) or _failed_quests.has(quest_id):
		return false
	var objective: Dictionary = template.get("objective", {})
	var target_id: String = str(objective.get("target_id", ""))
	if target_id.is_empty():
		return false
	var bridge: Dictionary = {}
	if template_id == "q_village_bridge_24":
		SignalBus.bridge_site_queried.emit(settlement["tile"], bridge)
		if bridge.is_empty():
			return false
	var watchpost: Dictionary = {}
	if template_id == "q_village_watchpost_26":
		SignalBus.watchpost_site_queried.emit(settlement["tile"], watchpost)
		if watchpost.is_empty():
			return false
	var tools_cache: Dictionary = {}
	if template_id == "q_village_missing_tools_23":
		SignalBus.village_tools_cache_site_queried.emit(settlement["tile"], tools_cache)
		if not tools_cache.has("tile"):
			return false
	var tracks_site: Dictionary = {}
	if template_id == "q_village_tracks_04":
		SignalBus.village_tools_cache_site_queried.emit(settlement["tile"], tracks_site)
		if not tracks_site.has("tile"):
			return false
	var action_text: String = str(template.get("action", ""))
	var count: int = maxi(1, int(objective.get("count", 1)))
	var target_settlement: String = "соседнего поселения"
	var connections: Array = settlement.get("connections", [])
	if not connections.is_empty():
		var neighbor: Dictionary = {}
		SignalBus.village_quest_settlement_queried.emit(str(connections[0]), neighbor)
		target_settlement = str(neighbor.get("name", connections[0]))
	var title: String = str(template.get("hook", template_id)).replace("{settlement}", str(settlement["name"]))
	title = title.replace("{target_settlement}", target_settlement).replace("{faction}", str(settlement.get("owner_faction", "")))
	var quest_state: Dictionary = {
		"id": quest_id, "template_id": template_id, "settlement_id": settlement_id,
		"title": title, "description": action_text.replace("{settlement}", str(settlement["name"])).replace("{target_settlement}", target_settlement).replace("{faction}", str(settlement.get("owner_faction", ""))),
		"type": "village", "action_type": str(template.get("action_type", "")),
		"target_id": target_id, "progress": {"current": 0, "required": count},
		"time_limit": -1.0, "elapsed_hours": 0.0,
	}
	if not bridge.is_empty():
		quest_state["bridge_site"] = Config.vec2i_to_key(bridge["site"])
		quest_state["bridge_direction"] = Config.vec2i_to_key(bridge["direction"])
		quest_state["progress"]["required"] = int(bridge["length"])
		quest_state["description"] += " Секций: %d. Начало ремонта: (%d, %d)." % [int(bridge["length"]), bridge["site"].x, bridge["site"].y]
	if not watchpost.is_empty():
		quest_state["watchpost_wall"] = Config.vec2i_to_key(watchpost["wall"])
		quest_state["watchpost_torch"] = Config.vec2i_to_key(watchpost["torch"])
		quest_state["description"] += " Стена: (%d, %d). Факел: (%d, %d)." % [watchpost["wall"].x, watchpost["wall"].y, watchpost["torch"].x, watchpost["torch"].y]
	if template_id == "q_village_missing_tools_23":
		var cache_tile: Vector2i = tools_cache["tile"]
		quest_state["tools_cache_tile"] = Config.vec2i_to_key(cache_tile)
		quest_state["description"] += " Поговорите с двумя разными жителями и осмотрите ящик с инструментами (%d, %d)." % [cache_tile.x, cache_tile.y]
	if template_id == "q_village_tracks_04":
		var mark_tile: Vector2i = tracks_site["tile"]
		quest_state["tracks_site_tile"] = Config.vec2i_to_key(mark_tile)
		quest_state["description"] += " Осмотрите брошенный ящик у следов (%d, %d), затем вернитесь к старосте." % [mark_tile.x, mark_tile.y]
	_active_quests[quest_id] = quest_state
	if not tools_cache.is_empty():
		SignalBus.village_quest_prop_spawn_requested.emit(quest_id, "tools_cache", tools_cache["tile"])
	if not tracks_site.is_empty():
		SignalBus.village_quest_prop_spawn_requested.emit(quest_id, "cart_mark", tracks_site["tile"])
	SignalBus.quest_started.emit(quest_id)
	_emit_snapshot()
	SignalBus.notification_posted.emit("Новое поручение: " + title)
	return true

func _on_village_quest_start_requested(template_id: String, settlement_id: String, result: Dictionary) -> void:
	result["started"] = start_village_quest(template_id, settlement_id)

func _on_village_quest_offers_queried(settlement_id: String, result: Dictionary) -> void:
	var offers: Array[Dictionary] = []
	var turn_ins: Array[Dictionary] = []
	var reputation: Dictionary = {}
	SignalBus.local_rep_queried.emit(settlement_id, reputation)
	var local_value: int = int(reputation.get("value", 0))
	var templates: Array[Dictionary] = []
	for preferred_id: String in SUPPORTED_VILLAGE_OFFERS:
		var preferred: Dictionary = DataRegistry.get_entry("quests_village", preferred_id)
		if not preferred.is_empty():
			templates.append(preferred)
	for candidate: Dictionary in DataRegistry.get_rows("quests_village"):
		if str(candidate.get("id", "")) not in SUPPORTED_VILLAGE_OFFERS:
			templates.append(candidate)
	for template: Dictionary in templates:
		var template_id: String = str(template.get("id", ""))
		if template_id not in SUPPORTED_VILLAGE_OFFERS and str(template.get("action_type", "")) not in ["доставка", "охота"]:
			continue
		var instance_id: String = template_id + "@" + settlement_id
		if _active_quests.has(instance_id):
			var state: Dictionary = _active_quests[instance_id]
			var progress: Dictionary = state.get("progress", {})
			var target_id: String = str(state.get("target_id", ""))
			var action_type: String = str(state.get("action_type", ""))
			var player: Node = get_tree().get_first_node_in_group("player")
			var inventory: InventoryComponent = player.get("inventory") as InventoryComponent if player != null else null
			var needs_items: bool = action_type == "доставка" or (action_type == "поиск" and DataRegistry.has_entry("items", target_id))
			if (needs_items and inventory != null and inventory.has_item(target_id, int(progress.get("required", 1)))) or (not needs_items and int(progress.get("current", 0)) >= int(progress.get("required", 1))):
				turn_ins.append({"id": instance_id, "title": str(state.get("title", template_id))})
			continue
		if _completed_quests.has(instance_id) or _failed_quests.has(instance_id):
			continue
		var minimum: int = int(template.get("min_reputation", -2))
		if minimum > -2 and local_value < minimum * 20:
			continue
		if template_id == "q_village_bridge_24":
			var settlement: Dictionary = {}
			SignalBus.village_quest_settlement_queried.emit(settlement_id, settlement)
			if not settlement.has("tile"):
				continue
			var bridge: Dictionary = {}
			SignalBus.bridge_site_queried.emit(settlement["tile"], bridge)
			if bridge.is_empty():
				continue
		if template_id == "q_village_watchpost_26":
			var watchpost_settlement: Dictionary = {}
			SignalBus.village_quest_settlement_queried.emit(settlement_id, watchpost_settlement)
			if not watchpost_settlement.has("tile"):
				continue
			var watchpost: Dictionary = {}
			SignalBus.watchpost_site_queried.emit(watchpost_settlement["tile"], watchpost)
			if watchpost.is_empty():
				continue
		if template_id == "q_village_missing_tools_23":
			var tools_settlement: Dictionary = {}
			SignalBus.village_quest_settlement_queried.emit(settlement_id, tools_settlement)
			if not tools_settlement.has("tile"):
				continue
			var tools_site: Dictionary = {}
			SignalBus.village_tools_cache_site_queried.emit(tools_settlement["tile"], tools_site)
			if not tools_site.has("tile"):
				continue
		if template_id == "q_village_tracks_04":
			var tracks_settlement: Dictionary = {}
			SignalBus.village_quest_settlement_queried.emit(settlement_id, tracks_settlement)
			if not tracks_settlement.has("tile"):
				continue
			var tracks_location: Dictionary = {}
			SignalBus.village_tools_cache_site_queried.emit(tracks_settlement["tile"], tracks_location)
			if not tracks_location.has("tile"):
				continue
		offers.append({"id": template_id, "title": str(template.get("hook", template_id))})
	result["offers"] = offers
	result["turn_ins"] = turn_ins

func _on_village_resident_spoken_to(settlement_id: String, resident_uid: String) -> void:
	if settlement_id.is_empty() or resident_uid.is_empty():
		return
	var quest_id: String = "q_village_water_05@" + settlement_id
	if _active_quests.has(quest_id):
		var state: Dictionary = _active_quests[quest_id]
		var seen: Array = state.get("seen_residents", [])
		if not seen.has(resident_uid):
			seen.append(resident_uid)
			state["seen_residents"] = seen
			_active_quests[quest_id] = state
			advance_quest(quest_id, 1)
	var tools_id: String = "q_village_missing_tools_23@" + settlement_id
	if not _active_quests.has(tools_id):
		return
	var tools: Dictionary = _active_quests[tools_id]
	if int(tools.get("progress", {}).get("current", 0)) > 0:
		return
	var witnesses: Array = tools.get("witnesses", [])
	if witnesses.has(resident_uid):
		return
	witnesses.append(resident_uid)
	tools["witnesses"] = witnesses
	_active_quests[tools_id] = tools
	SignalBus.notification_posted.emit("Опрос работников: %d/2." % mini(witnesses.size(), 2))
	_try_finish_tools_investigation(tools_id)

func _on_village_quest_prop_interacted(quest_id: String, actor: Node) -> void:
	if actor == null or not actor.is_in_group("player") or not _active_quests.has(quest_id):
		return
	var state: Dictionary = _active_quests[quest_id]
	if str(state.get("template_id", "")) == "q_village_tracks_04":
		if int(state.get("progress", {}).get("current", 0)) == 0:
			advance_quest(quest_id, 1)
			SignalBus.notification_posted.emit("Тележная метка найдена. Покажите её старосте.")
		return
	if str(state.get("template_id", "")) != "q_village_missing_tools_23" or bool(state.get("storage_checked", false)):
		return
	state["storage_checked"] = true
	_active_quests[quest_id] = state
	SignalBus.notification_posted.emit("Ящик проверен. Сопоставьте находку с показаниями работников.")
	_try_finish_tools_investigation(quest_id)

func _on_chunk_loaded(chunk: Vector2i) -> void:
	for quest_id: Variant in _active_quests.keys():
		var state: Dictionary = _active_quests[quest_id]
		var template_id: String = str(state.get("template_id", ""))
		if template_id not in ["q_village_missing_tools_23", "q_village_tracks_04"]:
			continue
		var site_key: String = "tracks_site_tile" if template_id == "q_village_tracks_04" else "tools_cache_tile"
		var prop_id: String = "cart_mark" if template_id == "q_village_tracks_04" else "tools_cache"
		if not state.has(site_key):
			var settlement: Dictionary = {}
			SignalBus.village_quest_settlement_queried.emit(str(state.get("settlement_id", "")), settlement)
			if not settlement.has("tile") or Config.tile_distance(settlement["tile"], Config.chunk_origin(chunk)) > 40:
				continue
			var site: Dictionary = {}
			SignalBus.village_tools_cache_site_queried.emit(settlement["tile"], site)
			if not site.has("tile"):
				continue
			state[site_key] = Config.vec2i_to_key(site["tile"])
			_active_quests[quest_id] = state
			SignalBus.village_quest_prop_spawn_requested.emit(str(quest_id), prop_id, site["tile"])
			_emit_snapshot()
		var tile: Vector2i = Config.key_to_vec2i(str(state.get(site_key, "")))
		if Config.tile_to_chunk(tile) == chunk:
			SignalBus.village_quest_prop_spawn_requested.emit(str(quest_id), prop_id, tile)

func _try_finish_tools_investigation(quest_id: String) -> void:
	var state: Dictionary = _active_quests[quest_id]
	if state.get("storage_checked", false) and (state.get("witnesses", []) as Array).size() >= 2 and int(state.get("progress", {}).get("current", 0)) == 0:
		advance_quest(quest_id, 1)
		SignalBus.notification_posted.emit("Пропавшие инструменты найдены. Сообщите старосте.")

func _on_village_quest_action_performed(settlement_id: String, action_type: String, target_id: String, amount: int) -> void:
	if amount <= 0:
		return
	for quest_id: Variant in _active_quests.keys():
		var state: Dictionary = _active_quests[quest_id]
		if str(state.get("type", "")) != "village" or str(state.get("settlement_id", "")) != settlement_id:
			continue
		if str(state.get("action_type", "")) != action_type:
			continue
		var expected: String = str(state.get("target_id", ""))
		if not expected.is_empty() and expected != target_id:
			continue
		advance_quest(str(quest_id), amount)

func _on_bridge_plank_placed(tile_pos: Vector2i) -> void:
	for quest_id: Variant in _active_quests.keys():
		var state: Dictionary = _active_quests[quest_id]
		if str(state.get("template_id", "")) != "q_village_bridge_24":
			continue
		var site: Vector2i = Config.key_to_vec2i(str(state.get("bridge_site", "0,0")))
		var direction: Vector2i = Config.key_to_vec2i(str(state.get("bridge_direction", "0,0")))
		var expected: Array[String] = []
		for index: int in range(int(state.get("progress", {}).get("required", 3))):
			expected.append(Config.vec2i_to_key(site + direction * index))
		var key: String = Config.vec2i_to_key(tile_pos)
		if not expected.has(key):
			continue
		var placed: Array = state.get("bridge_tiles", [])
		if placed.has(key):
			continue
		placed.append(key)
		state["bridge_tiles"] = placed
		_active_quests[quest_id] = state
		advance_quest(str(quest_id), 1)

func advance_quest(quest_id: String, delta_count: int = 1) -> void:
	if not _active_quests.has(quest_id):
		return
	var state: Dictionary = _active_quests[quest_id]
	var prog: Dictionary = state.get("progress", {"current": 0, "required": 1})
	var cur: int = clampi(int(prog.get("current", 0)) + delta_count, 0, int(prog.get("required", 1)))
	prog["current"] = cur
	state["progress"] = prog
	_active_quests[quest_id] = state
	SignalBus.quest_objective_updated.emit(quest_id, prog)
	_emit_snapshot()
	if cur >= int(prog.get("required", 1)) and str(state.get("type", "")) != "village":
		complete_quest(quest_id)

func complete_quest(quest_id: String) -> void:
	if not _active_quests.has(quest_id):
		return
	var state: Dictionary = _active_quests[quest_id]
	if str(state.get("type", "")) == "village":
		_complete_village_quest(quest_id, state)
		return
	_active_quests.erase(quest_id)
	_completed_quests[quest_id] = state
	SignalBus.quest_completed.emit(quest_id)

	var def: Dictionary = _quests_defs.get(quest_id, {})
	if str(def.get("next_quest_id", "")).is_empty():
		for candidate: Dictionary in _quests_defs.values():
			if str(candidate.get("next_quest_id", "")) == quest_id:
				SignalBus.quest_chain_completed.emit(quest_id)
				break
	var rewards: Dictionary = def.get("reward", def.get("rewards", {}))
	SignalBus.quest_reward_granted.emit(rewards)

	var giver_faction: String = str(def.get("giver_faction", ""))
	var rep_delta: int = int(rewards.get("rep_delta", 0))
	if rep_delta != 0 and not giver_faction.is_empty():
		SignalBus.faction_rep_change_requested.emit(giver_faction, rep_delta, "quest_" + quest_id)

	var rep_rewards: Dictionary = rewards.get("reputation", {})
	for fid in rep_rewards.keys():
		SignalBus.faction_rep_change_requested.emit(str(fid), int(rep_rewards[fid]), "quest_" + quest_id)

	var join_fac: String = str(rewards.get("join_faction", ""))
	if not join_fac.is_empty():
		SignalBus.faction_join_requested.emit(join_fac)

	var gold_reward: int = int(rewards.get("gold", 0))
	if gold_reward > 0:
		var player: Node = get_tree().get_first_node_in_group("player")
		if player != null and player.get("inventory") is InventoryComponent:
			(player.get("inventory") as InventoryComponent).add_gold(gold_reward)

	var unique_trait: String = str(rewards.get("unique_trait", ""))
	if not unique_trait.is_empty():
		var player2: Node = get_tree().get_first_node_in_group("player")
		if player2 != null and player2.get("traits") is TraitsComponent:
			(player2.get("traits") as TraitsComponent).add_trait(unique_trait)

	var next_quest: String = str(def.get("next_quest_id", ""))
	if not next_quest.is_empty():
		start_quest(next_quest, "chain")
	_emit_snapshot()
	SignalBus.notification_posted.emit("Quest Completed: %s" % str(state.get("title", quest_id)))

func _complete_village_quest(quest_id: String, state: Dictionary) -> void:
	var template: Dictionary = DataRegistry.get_entry("quests_village", str(state.get("template_id", "")))
	if template.is_empty():
		return
	var progress: Dictionary = state.get("progress", {})
	var required: int = maxi(1, int(progress.get("required", 1)))
	var target_id: String = str(state.get("target_id", ""))
	var action_type: String = str(state.get("action_type", ""))
	var player: Node = get_tree().get_first_node_in_group("player")
	var inventory: InventoryComponent = player.get("inventory") as InventoryComponent if player != null else null
	var needs_items: bool = action_type == "доставка" or (action_type == "поиск" and DataRegistry.has_entry("items", target_id))
	if needs_items:
		if inventory == null or not inventory.has_item(target_id, required):
			return
	elif int(progress.get("current", 0)) < required:
		return
	var effect_set: Dictionary = template.get("effects", {})
	var changes: Dictionary = effect_set.get("success", {})
	var result: Dictionary = {}
	SignalBus.village_quest_ripple_requested.emit(str(state["settlement_id"]), changes, result)
	if not bool(result.get("applied", false)):
		return
	if needs_items:
		inventory.remove_item(target_id, required)
	var reward_text: String = str(template.get("reward", ""))
	if inventory != null and reward_text.contains("серебра"):
		var digits: RegEx = RegEx.new()
		digits.compile("[0-9]+")
		var match_number: RegExMatch = digits.search(reward_text)
		if match_number != null:
			inventory.add_silver(int(match_number.get_string()))
	_active_quests.erase(quest_id)
	_completed_quests[quest_id] = state
	if str(state.get("template_id", "")) in ["q_village_missing_tools_23", "q_village_tracks_04"]:
		SignalBus.village_quest_prop_remove_requested.emit(quest_id)
	SignalBus.quest_completed.emit(quest_id)
	SignalBus.local_rep_change_requested.emit(str(state["settlement_id"]), 5, "quest_" + quest_id)
	_emit_snapshot()
	SignalBus.notification_posted.emit(str(template.get("resolution", {}).get("success", "Задание выполнено.")))

func fail_quest(quest_id: String, reason: String = "timeout") -> void:
	if not _active_quests.has(quest_id):
		return
	var state: Dictionary = _active_quests[quest_id]
	if str(state.get("type", "")) == "village":
		var template: Dictionary = DataRegistry.get_entry("quests_village", str(state.get("template_id", "")))
		var changes: Dictionary = template.get("effects", {}).get("fail", {})
		var result: Dictionary = {}
		SignalBus.village_quest_ripple_requested.emit(str(state.get("settlement_id", "")), changes, result)
		if not bool(result.get("applied", false)):
			return
		SignalBus.local_rep_change_requested.emit(str(state["settlement_id"]), -5, "quest_failed_" + quest_id)
	_active_quests.erase(quest_id)
	_failed_quests[quest_id] = state
	if str(state.get("template_id", "")) in ["q_village_missing_tools_23", "q_village_tracks_04"]:
		SignalBus.village_quest_prop_remove_requested.emit(quest_id)
	var def: Dictionary = _quests_defs.get(quest_id, {})
	var fail_cons: Dictionary = def.get("fail_consequence", {})
	var rep_pen: int = int(fail_cons.get("rep_delta", 0))
	var giver_faction: String = str(def.get("giver_faction", ""))
	if rep_pen != 0 and not giver_faction.is_empty():
		SignalBus.faction_rep_change_requested.emit(giver_faction, rep_pen, "quest_failed_" + quest_id)
	SignalBus.quest_failed.emit(quest_id, reason)
	_emit_snapshot()

func _emit_snapshot() -> void:
	SignalBus.quest_log_changed.emit({
		"active": _active_quests.duplicate(true),
		"completed": _completed_quests.duplicate(true),
		"failed": _failed_quests.duplicate(true)
	})

func _on_hour_passed(_hour: int) -> void:
	var to_fail: Array[String] = []
	for qid in _active_quests.keys():
		var state: Dictionary = _active_quests[qid]
		var tlimit: float = float(state.get("time_limit", -1.0))
		if tlimit > 0.0:
			var elapsed: float = float(state.get("elapsed_hours", 0.0)) + 1.0
			state["elapsed_hours"] = elapsed
			_active_quests[qid] = state
			if elapsed >= tlimit:
				to_fail.append(str(qid))
	for qid in to_fail:
		fail_quest(qid, "expired")
	if not to_fail.is_empty():
		_emit_snapshot()

func _on_npc_killed(npc_id: String, _faction: String, killer: String) -> void:
	if killer != "player":
		return
	for qid in _active_quests.keys():
		var st: Dictionary = _active_quests[qid]
		var t_id: String = str(st.get("target_id", ""))
		if str(st.get("type", "")) == "kill" and (t_id.is_empty() or t_id == npc_id):
			advance_quest(str(qid), 1)

func _on_entity_died(entity: Node, killer_id: String) -> void:
	if killer_id != "player" or not entity is EnemyBase:
		return
	var enemy: EnemyBase = entity as EnemyBase
	var death_tile: Vector2i = Config.iso_to_world(enemy.global_position)
	for qid: Variant in _active_quests.keys():
		var village: Dictionary = _active_quests[qid]
		if str(village.get("type", "")) != "village" or str(village.get("action_type", "")) != "охота" or str(village.get("target_id", "")) != enemy.enemy_id:
			continue
		var settlement: Dictionary = {}
		SignalBus.village_quest_settlement_queried.emit(str(village.get("settlement_id", "")), settlement)
		if settlement.has("tile") and Config.tile_distance(death_tile, settlement["tile"]) <= 40:
			advance_quest(str(qid), 1)

func _on_item_crafted(item_id: String) -> void:
	for qid in _active_quests.keys():
		var st: Dictionary = _active_quests[qid]
		var t_id: String = str(st.get("target_id", ""))
		if str(st.get("type", "")) == "fetch" and (t_id.is_empty() or t_id == item_id):
			advance_quest(str(qid), 1)

func _on_structure_built(structure_id: String, _tile_pos: Vector2i) -> void:
	for qid in _active_quests.keys():
		var st: Dictionary = _active_quests[qid]
		var t_id: String = str(st.get("target_id", ""))
		if str(st.get("type", "")) == "build" and (t_id.is_empty() or t_id == structure_id):
			advance_quest(str(qid), 1)
	for qid: Variant in _active_quests.keys():
		var post: Dictionary = _active_quests[qid]
		if str(post.get("template_id", "")) != "q_village_watchpost_26":
			continue
		var key: String = Config.vec2i_to_key(_tile_pos)
		var component: String = ""
		if structure_id in ["wood_wall", "wall"] and key == str(post.get("watchpost_wall", "")):
			component = "wall"
		elif structure_id == "torch" and key == str(post.get("watchpost_torch", "")):
			component = "torch"
		if component.is_empty():
			continue
		var built: Array = post.get("watchpost_built", [])
		if built.has(component):
			continue
		built.append(component)
		post["watchpost_built"] = built
		_active_quests[qid] = post
		advance_quest(str(qid), 1)
	if structure_id not in ["wood_wall", "wall"]:
		return
	for qid in _active_quests.keys():
		var state: Dictionary = _active_quests[qid]
		if str(state.get("template_id", "")) != "q_village_fence_03":
			continue
		var settlement: Dictionary = {}
		SignalBus.village_quest_settlement_queried.emit(str(state.get("settlement_id", "")), settlement)
		if settlement.has("tile") and Config.tile_distance(_tile_pos, settlement["tile"]) <= 40:
			advance_quest(str(qid), 1)
			break

func _on_resource_harvested(resource_id: String, amount: int, _tile_pos: Vector2i) -> void:
	for qid in _active_quests.keys():
		var st: Dictionary = _active_quests[qid]
		var t_id: String = str(st.get("target_id", ""))
		if str(st.get("type", "")) == "fetch" and (t_id.is_empty() or t_id == resource_id):
			advance_quest(str(qid), maxi(1, amount))
	for qid in _active_quests.keys():
		var village: Dictionary = _active_quests[qid]
		if str(village.get("type", "")) == "village" and str(village.get("action_type", "")) == "поиск" and str(village.get("target_id", "")) == resource_id:
			advance_quest(str(qid), maxi(1, amount))
			break

func _on_poi_discovered(poi_id: String, _tile_pos: Vector2i) -> void:
	for qid in _active_quests.keys():
		var st: Dictionary = _active_quests[qid]
		var t_id: String = str(st.get("target_id", ""))
		if str(st.get("type", "")) == "explore" and (t_id.is_empty() or t_id == poi_id):
			advance_quest(str(qid), 1)

func _on_save_data_requested(bundle: Dictionary) -> void:
	var w: Dictionary = bundle.get("world", {})
	w["quests"] = {
		"active": _active_quests.duplicate(true),
		"completed": _completed_quests.duplicate(true),
		"failed": _failed_quests.duplicate(true)
	}
	bundle["world"] = w

func _on_save_data_loaded(bundle: Dictionary) -> void:
	var w: Dictionary = bundle.get("world", {})
	var q: Dictionary = w.get("quests", {})
	_active_quests = q.get("active", {}).duplicate(true)
	_completed_quests = q.get("completed", {}).duplicate(true)
	_failed_quests = q.get("failed", {}).duplicate(true)
	SignalBus.village_quest_props_clear_requested.emit()
	for quest_id: Variant in _active_quests.keys():
		var state: Dictionary = _active_quests[quest_id]
		var template_id: String = str(state.get("template_id", ""))
		if template_id not in ["q_village_missing_tools_23", "q_village_tracks_04"]:
			continue
		var site_key: String = "tracks_site_tile" if template_id == "q_village_tracks_04" else "tools_cache_tile"
		if state.has(site_key):
			SignalBus.village_quest_prop_spawn_requested.emit(str(quest_id), "cart_mark" if template_id == "q_village_tracks_04" else "tools_cache", Config.key_to_vec2i(str(state[site_key])))
	if not w.has("quests"):
		_start_initial_quest()
	_emit_snapshot()
