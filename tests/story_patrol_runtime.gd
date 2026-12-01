extends Node

var failures: int = 0
var last_speaker: String = ""
var last_text: String = ""

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	SignalBus.dialogue_node_shown.connect(func(speaker: String, body: String, _choices: Array) -> void:
		last_speaker = speaker
		last_text = body
	)
	call_deferred("run")

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.get_node("Systems/SaveSystem").free()
	SaveSystem.instance = null
	GameManager.start_new_game(4321, "story_patrol_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	for frame: int in range(20):
		await get_tree().process_frame
	check(_patrol().is_empty(), "No story patrol before day four")
	GameManager.set_day_and_hour(4, 6.0)
	SignalBus.day_passed.emit(4)
	for frame: int in range(5):
		await get_tree().process_frame
	var patrol: Array = _patrol()
	check(patrol.size() == 3, "Three soldiers arrive on day four")
	var leader: NPCBase = null
	for npc: NPCBase in patrol:
		if npc.has_meta("story_patrol_leader"):
			leader = npc
	check(leader != null, "Patrol has an interactable commander")
	SignalBus.day_passed.emit(5)
	check(_patrol().size() == 3, "Next day does not duplicate patrol")
	var pending: Dictionary = {}
	SignalBus.save_data_requested.emit(pending)
	SignalBus.game_started.emit(4321, "story_patrol_verification", true)
	SignalBus.save_data_loaded.emit(pending)
	SignalBus.game_started.emit(4321, "story_patrol_verification", false)
	for frame: int in range(5):
		await get_tree().process_frame
	check(_patrol().size() == 3, "Pending order restores patrol after load")
	for npc: NPCBase in _patrol():
		if npc.has_meta("story_patrol_leader"):
			leader = npc
	if leader != null:
		leader.interact(get_tree().get_first_node_in_group("player"))
	var target: Dictionary = {}
	SignalBus.story_village_target_queried.emit(WorldLayout.start_tile(), target)
	check(not target.is_empty(), "Order names an existing village")
	check(last_speaker == "Командир патруля" and last_text.contains(str(target.get("name", "missing"))), "Commander orders player to the actual village")
	for frame: int in range(4):
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		var preview: Image = get_viewport().get_texture().get_image()
		if preview != null:
			var path: String = ProjectSettings.globalize_path("user://story_patrol_preview.png")
			if preview.save_png(path) == OK:
				print("STORY_PATROL_PREVIEW: ", path)
	var bundle: Dictionary = {}
	SignalBus.save_data_requested.emit(bundle)
	check(bool(bundle.get("world", {}).get("story_events", {}).get("story_order_received", false)), "Order completion is saved")
	SignalBus.game_started.emit(4321, "story_patrol_verification", true)
	check(_patrol().is_empty(), "New game clears old patrol")
	SignalBus.save_data_loaded.emit(bundle)
	SignalBus.game_started.emit(4321, "story_patrol_verification", false)
	for frame: int in range(3):
		await get_tree().process_frame
	check(_patrol().is_empty(), "Completed order does not respawn after load")
	print("STORY_PATROL_RESULT: ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)

func _patrol() -> Array:
	var result: Array = []
	for npc: Node in get_tree().get_nodes_in_group("npc"):
		if npc is NPCBase and str(npc.get("spawn_uid")).begins_with("story_patrol_") and not npc.is_queued_for_deletion():
			result.append(npc)
	return result
