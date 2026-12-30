extends CanvasLayer
## Full-screen 3D cutscene player. The stage owns an isolated World3D and never
## changes the player's world, camera, pause state or game state.

signal finished(token: int)

const Stage := preload("stage.gd")
const DATA_PATH := "res://mods/block_exchange/data/cutscenes.json"
const LOCAL_DATA_PATH := "res://block_exchange/data/cutscenes.json"
const PORTRAIT_MODEL := "res://assets/Characters/JacketGuy.glb"
const VISUAL_SCRIPT := "res://scripts/characters/character_visual.gd"

var _token := -1
var _done := true
var _shots: Array = []
var _index := 0
var _stage: Node
var _view: SubViewport
var _image: TextureRect
var _caption: Label
var _timer := 0.0
var _tape: Dictionary = {}


func play(token: int, scene_id: String, tape: Dictionary) -> void:
	if not _done:
		_finish()
	_clear_window()
	_token = token
	_done = false
	_tape = tape.duplicate(true)
	_index = 0
	_timer = 0.0
	var scene := _load_scene(scene_id)
	if scene.is_empty():
		_finish()
		return
	_shots = Array(scene.get("shots", [])).duplicate(true)
	if _shots.is_empty():
		_finish()
		return
	_shots.append(_tape_shot())
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_window()
	_show_shot()
	set_process(true)
	set_process_input(true)


func portrait(call_id: String) -> Control:
	var panel := PanelContainer.new()
	panel.name = "CallerPortrait"
	panel.custom_minimum_size = Vector2(188.0, 228.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("17212c")
	style.border_color = Color("6dd3ff")
	style.set_border_width_all(3)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(column)
	var viewport := SubViewport.new()
	viewport.name = "PortraitViewport"
	viewport.size = Vector2i(180, 190)
	viewport.size_2d_override = Vector2i(180, 190)
	viewport.own_world_3d = true
	viewport.world_3d = World3D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(180.0, 190.0)
	container.stretch = true
	container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(viewport)
	column.add_child(container)
	var name_label := Label.new()
	name_label.text = _caller_name(call_id)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", Color("f2d37b"))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(name_label)
	_build_portrait_world(viewport)
	return panel


func skip() -> void:
	_finish()


func end_session() -> void:
	_finish()


func _process(delta: float) -> void:
	if _done or _index >= _shots.size():
		return
	_timer += delta
	var duration := maxf(0.1, float(_shots[_index].get("seconds", 3.0)))
	if _timer < duration:
		return
	_index += 1
	_timer = 0.0
	if _index >= _shots.size():
		_finish()
	else:
		_show_shot()


func _input(event: InputEvent) -> void:
	if _done:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed):
		_finish()


func _build_window() -> void:
	var root := Control.new()
	root.name = "CutsceneWindow"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(background)
	_view = SubViewport.new()
	_view.name = "CutsceneViewport"
	_view.size = Vector2i(640, 360)
	_view.size_2d_override = Vector2i(640, 360)
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	_view.world_3d = World3D.new()
	_view.msaa_3d = Viewport.MSAA_DISABLED
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(_view)
	_image = TextureRect.new()
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_image.texture = _view.get_texture()
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_image)
	var top := ColorRect.new()
	top.color = Color.BLACK
	top.anchor_right = 1.0
	top.offset_bottom = 54.0
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var bottom := ColorRect.new()
	bottom.color = Color.BLACK
	bottom.anchor_top = 1.0
	bottom.anchor_right = 1.0
	bottom.offset_top = -68.0
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	_caption = Label.new()
	_caption.anchor_left = 0.08
	_caption.anchor_right = 0.92
	_caption.anchor_top = 0.77
	_caption.anchor_bottom = 0.93
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_font_size_override("font_size", 22)
	_caption.add_theme_color_override("font_color", Color.WHITE)
	_caption.add_theme_color_override("font_shadow_color", Color.BLACK)
	_caption.add_theme_constant_override("shadow_offset_x", 2)
	_caption.add_theme_constant_override("shadow_offset_y", 2)
	if ResourceLoader.exists("res://fonts/ari-w9500.ttf"):
		_caption.add_theme_font_override("font", load("res://fonts/ari-w9500.ttf"))
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_caption)
	var hint := Label.new()
	hint.text = "[ESC] SKIP"
	hint.anchor_left = 0.82
	hint.anchor_right = 0.96
	hint.anchor_top = 0.94
	hint.anchor_bottom = 0.99
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color("b9c5d0"))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hint)


func _show_shot() -> void:
	if _stage != null and is_instance_valid(_stage):
		_stage.queue_free()
	_stage = Stage.new()
	_view.add_child(_stage)
	var shot: Dictionary = _shots[_index] if _index < _shots.size() else {}
	_stage.build(shot)
	_image.texture = _view.get_texture()
	_caption.text = String(shot.get("caption", ""))
	_play_sfx(shot.get("sfx", []))
	if _index == _shots.size() - 1:
		_caption.text = String(_tape.get("headline", "")) + "\n" + String(_tape.get("symbol", "MARKET")) + "  " + _format_pct(float(_tape.get("pct", 0.0)))
		if bool(_tape.get("twist", false)):
			_play_sfx([{"id": "record_scratch", "at": 0.0}])
			_hard_cut()


func _hard_cut() -> void:
	var root := get_node_or_null("CutsceneWindow") as Control
	if root == null:
		return
	var flash := ColorRect.new()
	flash.color = Color.BLACK
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(flash)
	var tween := create_tween()
	tween.tween_property(flash, "modulate:a", 0.0, 0.22)
	tween.tween_callback(flash.queue_free)


func _tape_shot() -> Dictionary:
	var pct := float(_tape.get("pct", 0.0))
	var good := pct >= 0.0
	return {
		"set": "tape",
		"seconds": 2.0,
		"caption": "",
		"light": "neon" if good else "fire",
		"props": [
			{"id": "ticker", "kind": "ticker", "at": [0.0, 2.25, -1.25], "scale": 1.0,
				"symbol": String(_tape.get("symbol", "MARKET")), "pct": pct},
			{"id": "chart", "kind": "chart", "at": [0.0, 0.65, -1.20], "scale": 1.0, "value": pct},
			{"id": "headline", "kind": "headline", "at": [0.0, -0.35, -1.2], "text": String(_tape.get("headline", ""))},
		],
		"camera": {"from": [0.0, 2.35, 5.2], "to": [0.0, 2.35, 3.9], "look": [0.0, 1.0, -1.0], "fov": 38.0},
	}


func _build_portrait_world(viewport: SubViewport) -> void:
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("152334")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("c7d8e8")
	settings.ambient_light_energy = 0.9
	env.environment = settings
	viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.2
	key.rotation_degrees = Vector3(-25.0, 25.0, 0.0)
	viewport.add_child(key)
	var fill := OmniLight3D.new()
	fill.light_energy = 0.5
	fill.omni_range = 8.0
	fill.position = Vector3(-1.5, 2.0, 1.0)
	viewport.add_child(fill)
	var host := Node3D.new()
	host.name = "TalkingBust"
	viewport.add_child(host)
	var visual_script: Script = load(VISUAL_SCRIPT) as Script if ResourceLoader.exists(VISUAL_SCRIPT) else null
	if visual_script != null:
		var visual := visual_script.new() as Node3D
		if visual != null:
			if ResourceLoader.exists(PORTRAIT_MODEL) and visual.has_method("set_model_path"):
				visual.call("set_model_path", PORTRAIT_MODEL)
			host.add_child(visual)
			if visual.has_method("set_locomotion"):
				visual.call("set_locomotion", 0.0)
			if visual.has_method("play_body_loop"):
				visual.call("play_body_loop", &"talk01_loop")
			var portrait_camera := Camera3D.new()
			portrait_camera.fov = 30.0
			var neck := Vector3(0.0, 1.55, 0.0)
			if visual.has_method("head_global_transform"):
				neck = (visual.call("head_global_transform") as Transform3D).origin
			viewport.add_child(portrait_camera)
			portrait_camera.current = true
			portrait_camera.position = neck + Vector3(0.0, 0.11, 0.58)
			portrait_camera.look_at_from_position(portrait_camera.position, neck + Vector3(0.0, 0.11, 0.0), Vector3.UP)
			if visual.has_method("face"):
				var face: Variant = visual.call("face")
				if face != null:
					face.look_target = portrait_camera
			_settle_portrait.call_deferred(viewport, visual, portrait_camera)
			var sway := host.create_tween().set_loops()
			sway.tween_property(host, "rotation:y", 0.07, 0.7).set_trans(Tween.TRANS_SINE)
			sway.tween_property(host, "rotation:y", -0.07, 0.7).set_trans(Tween.TRANS_SINE)


func _settle_portrait(viewport: SubViewport, visual: Node3D, portrait_camera: Camera3D) -> void:
	if not is_instance_valid(viewport) or not viewport.is_inside_tree():
		return
	var scene_tree := viewport.get_tree()
	if scene_tree == null:
		return
	for i in 4:
		await scene_tree.process_frame
		if not is_instance_valid(viewport) or not viewport.is_inside_tree():
			return
	if not is_instance_valid(visual) or not visual.is_inside_tree() or not is_instance_valid(portrait_camera):
		return
	var neck := Vector3(0.0, 1.55, 0.0)
	if visual.has_method("head_global_transform"):
		neck = (visual.call("head_global_transform") as Transform3D).origin
	var ahead := -visual.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized() if ahead.length() > 0.01 else Vector3.BACK
	portrait_camera.fov = 30.0
	portrait_camera.position = neck + ahead * 0.54
	portrait_camera.look_at_from_position(portrait_camera.position, neck + Vector3.UP * 0.11, Vector3.UP)
	portrait_camera.reset_physics_interpolation()


func _load_scene(scene_id: String) -> Dictionary:
	for path in [DATA_PATH, LOCAL_DATA_PATH]:
		if not FileAccess.file_exists(path):
			continue
		var parser := JSON.new()
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null and parser.parse(file.get_as_text()) == OK and parser.data is Dictionary:
			var scenes: Variant = parser.data.get("scenes", {})
			if scenes is Dictionary:
				var found: Variant = scenes.get(scene_id, {})
				if found is Dictionary:
					return found
	return {}


func _play_sfx(items: Variant) -> void:
	if not items is Array or not is_inside_tree():
		return
	var sfx := get_tree().root.get_node_or_null("Sfx")
	if sfx == null or not sfx.has_method("play_ui"):
		return
	for item: Variant in items:
		if item is Dictionary and float(item.get("at", 0.0)) <= 0.01:
			sfx.call("play_ui", StringName(item.get("id", "")))


func _finish() -> void:
	if _done:
		return
	_done = true
	set_process(false)
	set_process_input(false)
	_clear_window()
	finished.emit(_token)


func _clear_window() -> void:
	if _stage != null and is_instance_valid(_stage):
		_stage.queue_free()
	_stage = null
	for child in get_children():
		child.queue_free()
	_view = null
	_image = null
	_caption = null


func _caller_name(call_id: String) -> String:
	if call_id == "ceo_boomerang":
		return "LEX SPACEBAR"
	return call_id.replace("_", " ").to_upper()


func _format_pct(value: float) -> String:
	return "+%.1f%%" % value if value >= 0.0 else "%.1f%%" % value
