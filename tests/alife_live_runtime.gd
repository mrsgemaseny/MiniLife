extends Node

const RUN_SECONDS: float = 6.0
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
	GameManager.start_new_game(4321, "alife_live_verification")
	main.get_node("UILayer/MainMenu").call("close_menu")
	GameManager.debug_fast_time = not OS.get_cmdline_user_args().has("--normal")
	WorldSimulation.alife_enabled = false
	var baseline: Dictionary = await _sample_frames()
	WorldSimulation.alife_enabled = true
	var live: Dictionary = await _sample_frames()
	print("ALIFE_BASELINE_PROFILE ", baseline)
	var active_routes: int = 0
	for route: CaravanRoute in WorldSimulation.world.routes.all():
		if route.active:
			active_routes += 1
	print("ALIFE_LIVE_PROFILE ", live, " ticks=", WorldSimulation.world.tick_count, " queued=", WorldSimulation.world.travel._requests.size(), " completed=", WorldSimulation.world.travel._completed.size(), " materialized=", WorldSimulation.world.agents.materialized.size(), " caravans=", active_routes)
	check(WorldSimulation.world.tick_count > 0, "Live world advances during play")
	GameManager.debug_fast_time = false
	if DisplayServer.get_name() != "headless":
		for route: CaravanRoute in WorldSimulation.world.routes.all():
			if not route.active:
				continue
			var merchant: GlobalAgent = WorldSimulation.world.agents.find(route.merchant_id) as GlobalAgent
			if merchant == null or not merchant.alive:
				continue
			SignalBus.player_teleport_requested.emit(Config.world_to_iso(merchant.tile + Vector2i(0, 2)))
			for frame: int in range(120):
				await get_tree().process_frame
			var preview: Image = get_viewport().get_texture().get_image()
			if preview != null:
				preview.save_png(ProjectSettings.globalize_path("user://alife_live_caravan_preview.png"))
			break
	var tick_step: float = WorldSimulation.GLOBAL_TICK_INTERVAL / Config.SECONDS_PER_GAME_HOUR
	WorldSimulation.world.simulated_hour -= tick_step * 5.0
	var before_catchup: int = WorldSimulation.world.tick_count
	WorldSimulation._process(0.0)
	check(WorldSimulation.world.tick_count == before_catchup + 1, "Catch-up runs at most one global tick per frame")
	WorldSimulation.alife_enabled = false
	get_tree().quit(0 if failures == 0 else 1)

func _sample_frames() -> Dictionary:
	var started: int = Time.get_ticks_usec()
	var last_frame: int = started
	var max_frame_ms: float = 0.0
	var long_frames: int = 0
	var frames: int = 0
	while float(Time.get_ticks_usec() - started) < RUN_SECONDS * 1000000.0:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		var frame_ms: float = float(now - last_frame) / 1000.0
		max_frame_ms = maxf(max_frame_ms, frame_ms)
		if frame_ms > 50.0:
			long_frames += 1
		last_frame = now
		frames += 1
	return {"frames": frames, "max_ms": snappedf(max_frame_ms, 0.1), "long_frames": long_frames}
