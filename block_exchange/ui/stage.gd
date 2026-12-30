extends Node3D
## Isolated low-resolution set for a Block Exchange cutscene shot.
## Every game asset is optional and checked with ResourceLoader.exists().

const VISUAL_SCRIPT := "res://scripts/characters/character_visual.gd"
const TABLE_SCENE := "res://scenes/props/table_2.tscn"
const CHAIR_SCENE := "res://assets/Furniture/OFFICE/chairs/conference_chair.glb"
const CHAIR_BLACK_SCENE := "res://assets/Furniture/OFFICE/chairs/conference_chair_black.glb"
const CHAIR_BLUE_SCENE := "res://assets/Furniture/OFFICE/chairs/conference_chair_blue.glb"
const CHAIR_GREY_SCENE := "res://assets/Furniture/OFFICE/chairs/conference_chair_grey.glb"
const MONITOR_SCENE := "res://assets/Furniture/OFFICE/computers/computer_monitor.glb"
const BOX_SCENE := "res://assets/Clothing/Hats/CardboardBox.glb"
const MODEL_PATHS := {
	"caller": "res://assets/Characters/JacketGuy.glb",
	"lex": "res://assets/Characters/JacketGuy.glb",
	"board_a": "res://assets/Characters/WhiteGuyWhiteShirt.glb",
	"board_b": "res://assets/Characters/CyanShirtGuy.glb",
	"board_c": "res://assets/Characters/AsianGuy.glb",
	"board_d": "res://assets/Characters/AfricanHappyGuy.glb",
	"board_e": "res://assets/Characters/GothGirl.glb",
}
const SET_COLORS := {
	"boardroom": Color("263346"),
	"tape": Color("121a24"),
	"default": Color("263346"),
}
const WOOD := Color("735239")
const DARK_WOOD := Color("3a2a26")
const WALL := Color("8793a1")
const TRIM := Color("b5c0c9")
const GLASS := Color("3c6d88")
const GREEN := Color("4ee178")
const RED := Color("ff5b63")

var camera: Camera3D
var _nodes: Dictionary = {}
var _visuals: Dictionary = {}
var _chart_lines: Dictionary = {}
var _chart_values: Dictionary = {}
var _chart_materials: Dictionary = {}
var _ticker_labels: Dictionary = {}
var _ticker_data: Dictionary = {}
var _elapsed := 0.0
var _shot_length := 3.0
var _current_moves: Array = []
var _move_origins: Dictionary = {}
var _move_scales: Dictionary = {}
var _move_rotations: Dictionary = {}
var _animated_faces: Dictionary = {}
var _shake := 0.0
var _base_camera := Transform3D.IDENTITY


func build(shot: Dictionary) -> void:
	clear()
	_shot_length = maxf(0.1, float(shot.get("seconds", 3.0)))
	_elapsed = 0.0
	var set_name := String(shot.get("set", "default")).to_lower()
	_add_environment(SET_COLORS.get(set_name, SET_COLORS.default), String(shot.get("light", "day")))
	if set_name == "boardroom":
		_build_boardroom()
	elif set_name == "tape":
		_build_tape()
	else:
		_add_box("Floor", Vector3(0.0, -0.15, 0.0), Vector3(14.0, 0.3, 10.0), DARK_WOOD)
		_add_box("BackWall", Vector3(0.0, 3.0, -4.5), Vector3(14.0, 6.0, 0.25), WALL)
	_camera(shot.get("camera", {}))
	for actor: Variant in shot.get("actors", []):
		if actor is Dictionary:
			_add_actor(actor)
	for prop: Variant in shot.get("props", []):
		if prop is Dictionary:
			_add_prop(prop)
	for actor: Variant in shot.get("actors", []):
		if actor is Dictionary and actor.has("look_target"):
			_set_look_target(actor)
	_shake = float(shot.get("camera", {}).get("shake", 0.0))
	_current_moves = Array(shot.get("moves", [])).duplicate(true)


func clear() -> void:
	for child in get_children():
		child.queue_free()
	_nodes.clear()
	_visuals.clear()
	_chart_lines.clear()
	_chart_values.clear()
	_chart_materials.clear()
	_ticker_labels.clear()
	_ticker_data.clear()
	_move_origins.clear()
	_move_scales.clear()
	_move_rotations.clear()
	_animated_faces.clear()
	camera = null


func _process(delta: float) -> void:
	_elapsed += delta
	var ratio := clampf(_elapsed / _shot_length, 0.0, 1.0)
	for move: Variant in _current_moves:
		if move is Dictionary:
			_apply_move(move, ratio)
	for id: String in _chart_lines:
		_update_chart(id, ratio)
	for id: String in _ticker_labels:
		var data: Dictionary = _ticker_data.get(id, {})
		var pct := float(data.get("pct", 0.0)) * ratio
		_ticker_labels[id].text = "%s\n%s" % [String(data.get("symbol", "MARKET")), _format_pct(pct)]
	for face: Variant in _animated_faces:
		var pair: Array = _animated_faces[face]
		var show_frown := ratio >= 0.5
		pair[0].visible = not show_frown
		pair[1].visible = show_frown
	if camera != null and _shake > 0.0:
		var wobble := sin(_elapsed * 38.0) * _shake
		camera.position = _base_camera.origin + Vector3(wobble, cos(_elapsed * 29.0) * _shake * 0.5, 0.0)


func _add_environment(color: Color, light: String) -> void:
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("0a1018")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("6e7f9a") if light != "night" else Color("33405c")
	settings.ambient_light_energy = 0.34 if light != "night" else 0.2
	env.environment = settings
	add_child(env)
	var key := DirectionalLight3D.new()
	key.light_energy = 0.55 if light == "night" else 0.7
	key.light_color = Color("ffd09b")
	key.rotation_degrees = Vector3(-62.0, -20.0, 0.0)
	add_child(key)
	var fill := OmniLight3D.new()
	fill.light_energy = 0.28 if light != "neon" else 0.7
	fill.omni_range = 14.0
	fill.position = Vector3(0.0, 3.0, -2.5)
	fill.light_color = Color("77a9e8") if light != "neon" else Color("cb7bff")
	var lamp := OmniLight3D.new()
	lamp.name = "WarmTableLamp"
	lamp.light_energy = 2.4
	lamp.light_color = Color("ffb86b")
	lamp.omni_range = 4.6
	lamp.position = Vector3(0.0, 2.6, -0.1)
	add_child(lamp)
	var cord := _mesh(Color("252932"), CylinderMesh.new())
	(cord.mesh as CylinderMesh).top_radius = 0.025
	(cord.mesh as CylinderMesh).bottom_radius = 0.025
	(cord.mesh as CylinderMesh).height = 1.0
	cord.position = Vector3(0.0, 3.45, -0.1)
	add_child(cord)
	var shade := _mesh(Color("8c5534"), CylinderMesh.new())
	(shade.mesh as CylinderMesh).top_radius = 0.22
	(shade.mesh as CylinderMesh).bottom_radius = 0.52
	(shade.mesh as CylinderMesh).height = 0.34
	shade.position = Vector3(0.0, 3.05, -0.1)
	add_child(shade)
	add_child(fill)


func _build_boardroom() -> void:
	_add_box("Floor", Vector3(0.0, -0.15, 0.0), Vector3(9.6, 0.3, 9.0), Color("202a35"))
	_add_box("Rug", Vector3(0.0, 0.015, 0.0), Vector3(4.8, 0.035, 6.8), Color("26394a"))
	_add_box("BackWall", Vector3(0.0, 2.3, -4.25), Vector3(9.6, 4.6, 0.25), Color("3a4651"))
	_add_box("LeftWall", Vector3(-4.7, 2.3, -0.2), Vector3(0.25, 4.6, 8.3), Color("4b5660"))
	_add_box("RightWall", Vector3(4.7, 2.3, -0.2), Vector3(0.25, 4.6, 8.3), Color("4b5660"))
	_add_box("Ceiling", Vector3(0.0, 4.6, -0.2), Vector3(9.6, 0.2, 8.3), Color("202934"))
	_add_box("TableTop", Vector3(0.0, 0.82, 0.2), Vector3(1.6, 0.18, 5.0), WOOD)
	_add_box("TableApron", Vector3(0.0, 0.62, 0.2), Vector3(1.38, 0.24, 4.7), DARK_WOOD)
	for z in [-1.8, 2.2]:
		_add_box("TableLeg%s" % str(z), Vector3(0.0, 0.36, z), Vector3(1.1, 0.58, 0.22), DARK_WOOD)
	_add_table_dressing()
	_add_chair("chair_left_a", Vector3(-1.15, 0.0, -1.65), -70.0, CHAIR_BLACK_SCENE)
	_add_chair("chair_left_b", Vector3(-1.15, 0.0, 0.0), -70.0, CHAIR_SCENE)
	_add_chair("chair_left_c", Vector3(-1.15, 0.0, 1.65), -70.0, CHAIR_GREY_SCENE)
	_add_chair("chair_right_a", Vector3(1.15, 0.0, -0.85), 70.0, CHAIR_BLUE_SCENE)
	_add_chair("chair_right_b", Vector3(1.15, 0.0, 1.05), 70.0, CHAIR_SCENE)
	_add_open_door(Vector3(-3.25, 0.0, -4.11))
	var cooler := _load_scene_node("res://scenes/props/water_cooler.tscn")
	if cooler != null:
		cooler.position = Vector3(3.9, 0.0, 2.8)
		cooler.scale = Vector3.ONE * 0.9
		add_child(cooler)
	var board_prop := _load_scene_node("res://scenes/props/whiteboard.tscn")
	if board_prop != null:
		board_prop.position = Vector3(3.85, 0.0, -1.8)
		board_prop.rotation_degrees.y = -90.0
		board_prop.scale = Vector3.ONE * 0.85
		add_child(board_prop)
	var plant := _load_scene_node("res://scenes/props/plant_2.tscn")
	if plant != null:
		plant.position = Vector3(3.9, 0.0, -3.35)
		plant.scale = Vector3.ONE * 0.75
		add_child(plant)


func _build_tape() -> void:
	_add_box("TapeFloor", Vector3(0.0, -0.15, 0.0), Vector3(8.0, 0.3, 6.0), Color("111a25"))
	_add_box("TapeBackWall", Vector3(0.0, 2.3, -3.2), Vector3(8.0, 4.6, 0.25), Color("202c39"))
	_add_box("TapeLeftWall", Vector3(-4.0, 2.3, -0.8), Vector3(0.25, 4.6, 4.8), Color("263646"))
	_add_box("TapeRightWall", Vector3(4.0, 2.3, -0.8), Vector3(0.25, 4.6, 4.8), Color("263646"))
	var glow := OmniLight3D.new()
	glow.light_color = Color("70b9d5")
	glow.light_energy = 1.2
	glow.omni_range = 8.0
	glow.position = Vector3(0.0, 2.1, -1.6)
	add_child(glow)


func _add_open_door(at: Vector3) -> void:
	var hallway := _add_box("HallwayLight", at + Vector3(0.0, 1.25, 0.08), Vector3(1.65, 2.5, 0.08), Color("8eb4c8"))
	var hallway_material := _retro_material(Color("9ccdf0"), 1.1)
	(hallway as MeshInstance3D).material_override = hallway_material
	_add_box("DoorFrameLeft", at + Vector3(-0.98, 1.35, 0.0), Vector3(0.18, 2.7, 0.22), TRIM)
	_add_box("DoorFrameRight", at + Vector3(0.98, 1.35, 0.0), Vector3(0.18, 2.7, 0.22), TRIM)
	_add_box("DoorFrameTop", at + Vector3(0.0, 2.7, 0.0), Vector3(2.15, 0.18, 0.22), TRIM)
	var leaf := _add_box("OpenDoor", at + Vector3(-0.62, 1.3, 0.18), Vector3(0.1, 2.55, 1.55), Color("29323d"))
	leaf.rotation_degrees.y = -58.0
	var hallway_light := OmniLight3D.new()
	hallway_light.name = "HallwayLight"
	hallway_light.light_color = Color("9bd6ff")
	hallway_light.light_energy = 2.0
	hallway_light.omni_range = 4.0
	hallway_light.position = at + Vector3(0.0, 1.3, -0.35)
	add_child(hallway_light)


func _add_table_dressing() -> void:
	for z in [-1.25, 0.25, 1.65]:
		var paper := _mesh(Color("d8cdb4"), BoxMesh.new())
		(paper.mesh as BoxMesh).size = Vector3(0.48, 0.025, 0.32)
		paper.position = Vector3(-0.35, 0.93, z)
		paper.rotation_degrees.y = 8.0 if z < 1.0 else -12.0
		add_child(paper)
	for z in [-0.55, 0.95]:
		var mug := _mesh(Color("394d59"), CylinderMesh.new())
		(mug.mesh as CylinderMesh).top_radius = 0.11
		(mug.mesh as CylinderMesh).bottom_radius = 0.11
		(mug.mesh as CylinderMesh).height = 0.16
		mug.position = Vector3(0.34, 0.99, z)
		add_child(mug)
	var plate := _label3d("LEX SPACEBAR", Color("e5d69b"), 15)
	plate.position = Vector3(0.0, 0.96, -2.0)
	plate.rotation_degrees.y = 180.0
	add_child(plate)


func _camera(data: Variant) -> void:
	var values: Dictionary = data if data is Dictionary else {}
	camera = Camera3D.new()
	camera.name = "StageCamera"
	camera.current = true
	camera.fov = float(values.get("fov", 45.0))
	camera.position = _v3(values.get("from", [3.8, 2.8, 6.5]))
	add_child(camera)
	var look := _v3(values.get("look", [0.0, 1.1, 0.0]))
	camera.look_at_from_position(camera.position, look, Vector3.UP)
	_base_camera = camera.transform
	var target := _v3(values.get("to", values.get("from", [3.8, 2.8, 6.5])))
	if target != camera.position:
		var tween := create_tween()
		tween.tween_property(camera, "position", target, _shot_length).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _add_actor(data: Dictionary) -> void:
	var id := String(data.get("id", "actor"))
	var root := Node3D.new()
	root.name = id
	root.position = _v3(data.get("at", [0, 0, 0]))
	root.rotation_degrees.y = float(data.get("yaw", 0.0))
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var look := String(data.get("look", "caller"))
	if not MODEL_PATHS.has(look):
		root.queue_free()
		_nodes.erase(id)
		_move_origins.erase(id)
		_move_scales.erase(id)
		_move_rotations.erase(id)
		return
	var visual_script: Script = load(VISUAL_SCRIPT) as Script if ResourceLoader.exists(VISUAL_SCRIPT) else null
	var visual: Node3D = null
	var model_loaded := false
	if visual_script != null:
		visual = visual_script.new() as Node3D
	if visual != null:
		var model_path := String(MODEL_PATHS.get(look, MODEL_PATHS.get("caller")))
		if ResourceLoader.exists(model_path) and visual.has_method("set_model_path"):
			visual.call("set_model_path", model_path)
			model_loaded = true
	if visual != null and model_loaded:
		if data.has("model_scale"):
			visual.scale = Vector3.ONE * float(data.get("model_scale", 1.0))
		root.add_child(visual)
		_visuals[id] = visual
		if visual.has_method("set_locomotion"):
			visual.call("set_locomotion", 0.0)
		var pose := String(data.get("pose", "idle"))
		if pose == "walk" or pose == "run":
			if visual.has_method("set_locomotion"):
				visual.call("set_locomotion", float(data.get("locomotion", 1.35 if pose == "walk" else 3.0)))
		elif pose == "sit":
			if visual.has_method("set_seated"):
				visual.call("set_seated", true)
		elif pose == "talk":
			if visual.has_method("play_body_loop"):
				visual.call("play_body_loop", &"talk01_loop")
		else:
			if visual.has_method("play_idle"):
				visual.call("play_idle")
		if visual.has_method("face") and camera != null:
			var face: Variant = visual.call("face")
			if face != null:
				face.look_target = camera
		if data.has("carry"):
			var carried := _make_carry_monitor() if String(data.carry) == "monitor" else _load_scene_node(String(data.carry))
			if carried != null:
				carried.scale = Vector3.ONE * float(data.get("carry_scale", 0.82))
				visual.add_child(carried)
				if visual.has_method("set_carry_prop"):
					visual.call("set_carry_prop", carried)
		return
	var body := _mesh(Color("8b5b4b"), BoxMesh.new())
	(body.mesh as BoxMesh).size = Vector3(0.62, 1.0, 0.42)
	body.position.y = 0.62
	root.add_child(body)
	var head := _mesh(Color("bf8066"), SphereMesh.new())
	(head.mesh as SphereMesh).radius = 0.28
	(head.mesh as SphereMesh).height = 0.56
	head.position.y = 1.38
	root.add_child(head)


func _set_look_target(data: Dictionary) -> void:
	var actor := _visuals.get(String(data.get("id", ""))) as Node3D
	var target := _nodes.get(String(data.get("look_target", ""))) as Node3D
	if actor == null or target == null or not actor.has_method("face"):
		return
	var face: Variant = actor.call("face")
	if face != null:
		face.look_target = target


func _add_chair(id: String, at: Vector3, yaw: float, scene_path: String = CHAIR_SCENE) -> void:
	var root := Node3D.new()
	root.name = id
	root.position = at
	root.rotation_degrees.y = yaw
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var scene := _load_scene_node(scene_path)
	if scene != null:
		root.add_child(scene)
	var seat := _mesh(Color("1d2937"), BoxMesh.new())
	(seat.mesh as BoxMesh).size = Vector3(0.85, 0.16, 0.85)
	seat.position.y = 0.62
	root.add_child(seat)
	var back := _mesh(Color("1d2937"), BoxMesh.new())
	(back.mesh as BoxMesh).size = Vector3(0.85, 1.0, 0.14)
	back.position = Vector3(0.0, 1.08, 0.34)
	root.add_child(back)


func _add_prop(data: Dictionary) -> void:
	var id := String(data.get("id", "prop"))
	var kind := String(data.get("kind", "box"))
	if kind == "monitor":
		_add_monitor(data)
		return
	if kind == "ticker":
		_add_ticker(data)
		return
	if kind == "chart":
		_add_chart(data)
		return
	if kind == "headline":
		var headline := _label3d(String(data.get("text", "")), Color.WHITE, 24)
		headline.name = id
		headline.position = _v3(data.get("at", [0, 1.2, 0]))
		headline.rotation_degrees.y = float(data.get("yaw", 0.0))
		add_child(headline)
		_nodes[id] = headline
		return
	var root := Node3D.new()
	root.name = id
	root.position = _v3(data.get("at", [0, 0, 0]))
	root.rotation_degrees.y = float(data.get("yaw", 0.0))
	root.scale = Vector3.ONE * float(data.get("scale", 1.0))
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var scene_path := String(data.get("scene", ""))
	if scene_path.is_empty() and kind == "table":
		scene_path = TABLE_SCENE
	var scene := _load_scene_node(scene_path)
	if scene != null:
		root.add_child(scene)
	else:
		var box := _mesh(Color("9b6747"), BoxMesh.new())
		(box.mesh as BoxMesh).size = Vector3(1.0, 1.0, 1.0)
		root.add_child(box)


func _add_monitor(data: Dictionary) -> void:
	var id := String(data.get("id", "monitor"))
	var root := Node3D.new()
	root.name = id
	root.position = _v3(data.get("at", [0, 1.8, -3.2]))
	root.rotation_degrees.y = float(data.get("yaw", 180.0))
	root.scale = Vector3.ONE * float(data.get("scale", 1.0))
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var model := _load_scene_node(MONITOR_SCENE)
	if model != null:
		model.scale = Vector3.ONE * 0.42
		root.add_child(model)
	var casing := _mesh(Color("4a5056"), BoxMesh.new())
	(casing.mesh as BoxMesh).size = Vector3(2.2, 1.48, 0.08)
	casing.position = Vector3(0.0, 0.24, 0.18)
	root.add_child(casing)
	var screen := _mesh(Color("09121b"), BoxMesh.new())
	(screen.mesh as BoxMesh).size = Vector3(1.95, 1.22, 0.055)
	screen.position = Vector3(0.0, 0.24, 0.22)
	root.add_child(screen)
	var smile := Node3D.new()
	var frown := Node3D.new()
	_add_smiley(smile, Vector3(0.0, 0.24, 0.27), false)
	_add_smiley(frown, Vector3(0.0, 0.24, 0.27), true)
	root.add_child(smile)
	root.add_child(frown)
	frown.visible = false
	if bool(data.get("frown", false)):
		smile.visible = false
		frown.visible = true
	if bool(data.get("turn_face", false)):
		_animated_faces[root] = [smile, frown]
	var base := _mesh(Color("202b36"), BoxMesh.new())
	(base.mesh as BoxMesh).size = Vector3(0.8, 0.14, 0.5)
	base.position = Vector3(0.0, -0.72, 0.0)
	root.add_child(base)
	var screen_light := OmniLight3D.new()
	screen_light.light_color = Color("ffe47a")
	screen_light.light_energy = 2.8
	screen_light.omni_range = 4.0
	screen_light.position = Vector3(0.0, 0.25, 0.3)
	root.add_child(screen_light)


func _add_smiley(root: Node3D, at: Vector3, frown: bool = false) -> void:
	var yellow := _retro_material(Color("ffe56f"), 2.2)
	var pixels: Array[Vector2i] = []
	for row in range(2, 5):
		pixels.append(Vector2i(4, row))
		pixels.append(Vector2i(5, row))
		pixels.append(Vector2i(10, row))
		pixels.append(Vector2i(11, row))
	pixels.append_array([Vector2i(3, 6), Vector2i(12, 6)])
	pixels.append_array([Vector2i(4, 7), Vector2i(11, 7)])
	if frown:
		pixels.append_array([Vector2i(4, 8), Vector2i(11, 8)])
		for col in range(5, 11):
			pixels.append(Vector2i(col, 6))
	else:
		for col in range(5, 11):
			pixels.append(Vector2i(col, 8))
	for pixel: Vector2i in pixels:
		var x := (float(pixel.x) - 7.5) * 0.105
		var y := (5.5 - float(pixel.y)) * 0.105
		_add_pixel(root, at + Vector3(x, y, 0.0), Vector3(0.09, 0.09, 0.035), yellow)


func _add_pixel(root: Node3D, at: Vector3, size: Vector3, material: Material) -> void:
	for depth in [-0.05, 0.05]:
		var pixel := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		pixel.mesh = mesh
		pixel.material_override = material
		pixel.position = at + Vector3(0.0, 0.0, depth)
		root.add_child(pixel)


func _make_carry_monitor() -> Node3D:
	var root := Node3D.new()
	var model := _load_scene_node(MONITOR_SCENE)
	if model != null:
		model.scale = Vector3.ONE * 0.42
		root.add_child(model)
	var casing := _mesh(Color("4a5056"), BoxMesh.new())
	(casing.mesh as BoxMesh).size = Vector3(0.88, 0.6, 0.04)
	casing.position = Vector3(0.0, 0.12, 0.08)
	root.add_child(casing)
	var screen := _mesh(Color("09121b"), BoxMesh.new())
	(screen.mesh as BoxMesh).size = Vector3(0.78, 0.48, 0.025)
	screen.position = Vector3(0.0, 0.12, 0.105)
	root.add_child(screen)
	var smile := Node3D.new()
	var frown := Node3D.new()
	_add_smiley(smile, Vector3(0.0, 0.12, 0.125), false)
	_add_smiley(frown, Vector3(0.0, 0.12, 0.125), true)
	root.add_child(smile)
	root.add_child(frown)
	frown.visible = false
	_animated_faces[root] = [smile, frown]
	return root


func _add_ticker(data: Dictionary) -> void:
	var id := String(data.get("id", "ticker"))
	var root := Node3D.new()
	root.name = id
	root.position = _v3(data.get("at", [0, 1.5, 0]))
	root.rotation_degrees.y = float(data.get("yaw", 0.0))
	root.scale = Vector3.ONE * float(data.get("scale", 1.0))
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var panel := _mesh(Color("111c26"), BoxMesh.new())
	(panel.mesh as BoxMesh).size = Vector3(4.4, 1.45, 0.12)
	root.add_child(panel)
	var symbol := String(data.get("symbol", "MARKET"))
	var pct := float(data.get("pct", 0.0))
	var label := _label3d("%s\n%s" % [symbol, _format_pct(0.0)], GREEN if pct >= 0.0 else RED, 46)
	label.name = "TickerLabel"
	label.position = Vector3(0.0, 0.0, 0.10)
	root.add_child(label)
	_ticker_labels[id] = label
	_ticker_data[id] = {"symbol": symbol, "pct": pct}


func _add_chart(data: Dictionary) -> void:
	var id := String(data.get("id", "chart"))
	var root := Node3D.new()
	root.name = id
	root.position = _v3(data.get("at", [0, 1.5, -0.08]))
	root.rotation_degrees.y = float(data.get("yaw", 0.0))
	root.scale = Vector3.ONE * float(data.get("scale", 1.0))
	add_child(root)
	_nodes[id] = root
	_move_origins[id] = root.position
	_move_scales[id] = root.scale
	_move_rotations[id] = root.rotation
	var panel := _mesh(Color("172532"), BoxMesh.new())
	(panel.mesh as BoxMesh).size = Vector3(4.4, 1.45, 0.08)
	root.add_child(panel)
	for x in [-1.65, -0.55, 0.55, 1.65]:
		var v := _mesh(Color("2b4a5b"), BoxMesh.new())
		(v.mesh as BoxMesh).size = Vector3(0.018, 1.15, 0.018)
		v.position = Vector3(x, 0.0, 0.05)
		root.add_child(v)
	for y in [-0.42, 0.0, 0.42]:
		var h := _mesh(Color("2b4a5b"), BoxMesh.new())
		(h.mesh as BoxMesh).size = Vector3(4.0, 0.018, 0.018)
		h.position = Vector3(0.0, y, 0.05)
		root.add_child(h)
	var line := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = GREEN if float(data.get("value", 0.0)) >= 0.0 else RED
	material.emission_enabled = true
	material.emission = material.albedo_color
	material.emission_energy_multiplier = 0.4
	line.material_override = material
	line.position.z = 0.10
	root.add_child(line)
	_chart_lines[id] = line
	_chart_values[id] = float(data.get("value", 0.0))
	_chart_materials[id] = material


func _update_chart(id: String, ratio: float) -> void:
	var line: MeshInstance3D = _chart_lines.get(id) as MeshInstance3D
	if line == null:
		return
	var final_value := float(_chart_values.get(id, 0.0))
	var up := final_value >= 0.0
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var count := maxi(2, int(ceil(16.0 * ratio)))
	for i in count:
		var t := float(i) / 15.0
		var x := lerpf(-1.85, 1.85, t)
		var shape := sin(t * 8.5) * 0.08 + sin(t * 3.0) * 0.06
		var y := lerpf(-0.42, 0.50, t) if up else lerpf(0.42, -0.50, t)
		mesh.surface_add_vertex(Vector3(x, y + shape, 0.0))
	mesh.surface_end()
	line.mesh = mesh


func _load_scene_node(path: String) -> Node3D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	return packed.instantiate() as Node3D if packed != null else null


func _mesh(color: Color, shape: PrimitiveMesh) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var material := _retro_material(color)
	shape.material = material
	item.mesh = shape
	return item


func _retro_material(color: Color, emission: float = 0.0) -> Material:
	var retro_path := "res://scripts/core/retro_style.gd"
	if ResourceLoader.exists(retro_path):
		var retro := load(retro_path) as Script
		if retro != null:
			var texture: Variant = retro.call("texture", 1)
			var material: Variant = retro.call("textured_material", texture, color, emission)
			if material is Material:
				return material
	var fallback := StandardMaterial3D.new()
	fallback.albedo_color = color
	fallback.roughness = 0.86
	fallback.emission_enabled = emission > 0.0
	fallback.emission = color
	fallback.emission_energy_multiplier = emission
	return fallback


func _label3d(text_value: String, color: Color, size: int) -> Label3D:
	var label := Label3D.new()
	label.text = text_value
	label.font_size = size
	label.modulate = color
	label.outline_size = 8
	label.outline_modulate = Color("0b1118")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.set("no_depth_test", true)
	label.set("render_priority", 10)
	return label


func _add_box(id: String, at: Vector3, size: Vector3, color: Color) -> Node3D:
	var item := _mesh(color, BoxMesh.new())
	(item.mesh as BoxMesh).size = size
	item.position = at
	item.name = id
	add_child(item)
	_nodes[id] = item
	return item


func _apply_move(move: Dictionary, ratio: float) -> void:
	var node := _nodes.get(String(move.get("id", ""))) as Node3D
	if node == null:
		return
	var from := float(move.get("from", 0.0))
	var to := float(move.get("to", 1.0))
	var t := clampf(inverse_lerp(from, to, ratio), 0.0, 1.0)
	var value := _v3(move.get("value", [0, 0, 0]))
	var origin: Vector3 = _move_origins.get(node.name, node.position)
	var original_scale: Vector3 = _move_scales.get(node.name, node.scale)
	var original_rotation: Vector3 = _move_rotations.get(node.name, node.rotation)
	match String(move.get("what", "move")):
		"move": node.position = origin + value * t
		"spin": node.rotation = original_rotation + value * t
		"shake": node.rotation = original_rotation + Vector3(0.0, 0.0, sin(ratio * 50.0) * value.z)
		"grow": node.scale = original_scale.lerp(value, t)
		"hide": node.visible = t < 1.0
		"show": node.visible = t > 0.0
		"drop": node.position = origin + Vector3.DOWN * value.y * t
		"spray": node.scale = original_scale * (1.0 + sin(ratio * 20.0) * value.x * t)


func _format_pct(value: float) -> String:
	return "+%.1f%%" % value if value >= 0.0 else "%.1f%%" % value


func _v3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO
