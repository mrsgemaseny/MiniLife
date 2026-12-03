extends Node


func _ready() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.get_node("Systems/SaveSystem").free()
	SaveSystem.instance = null
	GameManager.start_new_game(42819, "topdown_structures_preview")
	main.get_node("UILayer/MainMenu").close_menu()
	GameManager.set_day_and_hour(1, 12.0)
	var world: WorldSystem = main.get_node("World") as WorldSystem
	var center: Vector2i = WorldLayout.start_tile()
	var ids: Array[String] = ["storage", "bed", "forge", "workbench", "furnace", "alchemy_station", "research_table", "iron_vault", "ore_smelter", "water_collector", "campfire", "well", "spike_trap", "pit_trap", "water_mill", "mechanical_water_mill", "torch"]
	for index: int in range(ids.size()):
		var structure := StructureEntity.new()
		structure.structure_id = ids[index]
		structure.tile_pos = center + Vector2i((index % 6) * 2 - 5, (index / 6) * 2 - 3)
		structure.is_player_built = false
		structure.global_position = Config.world_to_iso(structure.tile_pos)
		world.add_child(structure)
		if ids[index] in ["spike_trap", "pit_trap"]:
			assert(structure.z_index == 0, "Trap must render above ground")
		if StructureEntity._get_structure_tex(ids[index]) == null:
			push_error("Missing top-down sprite: " + ids[index])
			get_tree().quit(1)
			return
	for x: int in range(-5, -1):
		var wall := StructureEntity.new()
		wall.structure_id = "door" if x == -3 else "wood_wall"
		wall.tile_pos = center + Vector2i(x, 2)
		wall.global_position = Config.world_to_iso(wall.tile_pos)
		world.add_child(wall)
	for y: int in range(1, 5):
		var wall := StructureEntity.new()
		wall.structure_id = "wood_door" if y == 2 else "stone_wall"
		wall.tile_pos = center + Vector2i(4, y)
		wall.global_position = Config.world_to_iso(wall.tile_pos)
		world.add_child(wall)
	for door_id: String in ["door", "wood_door"]:
		if StructureEntity._get_structure_tex(door_id) == null:
			push_error("Missing top-down sprite: " + door_id)
			get_tree().quit(1)
			return
	for frame: int in range(75):
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var result: Error = get_viewport().get_texture().get_image().save_png("res://output/topdown_structures_preview.png")
		if result != OK:
			push_error("Could not save structure preview")
			get_tree().quit(1)
			return
	print("PASS topdown_structures_preview: ", ids)
	get_tree().quit(0)
