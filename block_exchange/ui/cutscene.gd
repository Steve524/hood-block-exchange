extends CanvasLayer
## Plays what a phone call led to: two staged shots, then the tape. It has its own
## little world and changes nothing in the player's. `finished` fires exactly once.

signal finished(token: int)

const Cast := preload("cast.gd")
const Stage := preload("stage.gd")
const Tape := preload("tape.gd")
const DATA := ["res://mods/block_exchange/data/cutscenes.json", "res://block_exchange/data/cutscenes.json"]
const FONT := "res://fonts/ari-w9500.ttf"
## Low, like the game itself.
const PICTURE := Vector2i(512, 288)
const TAPE_SECONDS := 2.6
## People need some frames to dress and take their pose: the picture stays black meanwhile.
const SETTLE_FRAMES := 12
const LOOK := "shader_type canvas_item;
uniform float levels = 30.0;
const float bayer[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void fragment() {
	ivec2 p = ivec2(UV / TEXTURE_PIXEL_SIZE);
	vec3 c = texture(TEXTURE, UV).rgb;
	c = (c - 0.5) * 1.05 + 0.5;
	c += (bayer[(p.y % 4) * 4 + p.x % 4] / 16.0 - 0.5) / levels;
	c = floor(c * levels + 0.5) / levels;
	float d = distance(UV, vec2(0.5));
	COLOR = vec4(c * smoothstep(0.95, 0.4, d), 1.0);
}"

static var _pack: Dictionary = {}

var _token := -1
var _done := true
var _shots: Array = []
var _captions: Array = []
var _index := -1
var _clock := 0.0
var _frames := 0
var _tape: Dictionary = {}
var _view: SubViewport
var _stage: Node3D
var _image: TextureRect
var _cover: ColorRect
var _caption: Label
var _held := false


func play(token: int, scene_id: String, tape: Dictionary) -> void:
	_token = token
	_done = false
	_tape = tape
	_shots = pack().get("scenes", {}).get(scene_id, [])
	_captions = tape.get("shots", [])
	if _shots.is_empty():
		_finish()
		return
	layer = 100
	_build_window()
	_hold_player(true)
	_next()


func skip() -> void:
	_finish()


static func pack() -> Dictionary:
	if _pack.is_empty():
		for path: String in DATA:
			if FileAccess.file_exists(path):
				var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if data is Dictionary:
					_pack = data
				break
	return _pack


func _process(delta: float) -> void:
	if _done:
		return
	if _index < _shots.size() and _frames < SETTLE_FRAMES:
		_frames += 1
		_cover.visible = _frames < SETTLE_FRAMES
		_stage.running = not _cover.visible
		return
	_clock += delta
	var length: float = TAPE_SECONDS if _index >= _shots.size() else float(_shots[_index].get("s", 3.0))
	if _clock >= length:
		_next()


func _next() -> void:
	_index += 1
	_clock = 0.0
	_frames = 0
	if is_instance_valid(_stage):
		_stage.queue_free()
		_stage = null
	if _index > _shots.size():
		_finish()
	elif _index == _shots.size():
		_show_tape()
	else:
		_stage = Stage.new()
		_cover.visible = true
		_view.add_child(_stage)
		_stage.build(_shots[_index], pack().get("sets", {}))
		_caption.text = String(_captions[_index].get("caption", "")) if _index < _captions.size() else ""
		_sound(_shots[_index].get("sfx", ""))


func _show_tape() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_caption.text = ""
	_cover.visible = false
	var screen := Tape.new()
	screen.tape = _tape
	screen.seconds = TAPE_SECONDS
	_image.add_sibling(screen)
	if _tape.get("twist", false):
		_scratch()
		var flash := ColorRect.new()
		flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_caption.add_sibling(flash)
		create_tween().tween_property(flash, "color:a", 0.0, 0.35)
	else:
		_sound("mission_completed" if float(_tape.get("pct", 0.0)) >= 0.0 else "suspicion")


func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if event.is_action_pressed("ui_cancel") or (click != null and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT):
		get_viewport().set_input_as_handled()
		_finish()


func _exit_tree() -> void:
	_hold_player(false)


func _finish() -> void:
	if _done:
		return
	_done = true
	_hold_player(false)
	for child in get_children():
		child.queue_free()
	finished.emit(_token)


# --- the player's own game --------------------------------------------------

func _manager() -> Node:
	return get_node_or_null("/root/UIManager") if is_inside_tree() else null


## The game's own cinematic switch: no walking, no aiming. Getting hurt ends the show.
func _hold_player(on: bool) -> void:
	if _held == on:
		return
	var manager := _manager()
	if manager == null:
		return
	_held = on
	manager.set_cinematic(on)
	var body = manager.get("local_player")
	if not is_instance_valid(body) or not body.has_signal("hurt"):
		return
	if on:
		body.hurt.connect(_on_hurt)
	elif body.hurt.is_connected(_on_hurt):
		body.hurt.disconnect(_on_hurt)


func _on_hurt(_from: Vector3, _dealt: float) -> void:
	_finish()


func _sound(id: String) -> void:
	var sfx := get_node_or_null("/root/Sfx") if is_inside_tree() else null
	if id != "" and sfx != null:
		sfx.play_ui(StringName(id), -9.0)


## A needle dragged across a record, made on the spot.
func _scratch() -> void:
	var rate := 22050
	var bytes := PackedByteArray()
	var noise := RandomNumberGenerator.new()
	noise.seed = 7
	var phase := 0.0
	var count := int(rate * 0.42)
	for i in count:
		var t := float(i) / count
		phase += lerpf(2600.0, 380.0, t) * (0.6 + 0.4 * sin(t * 34.0)) / rate
		var wave := fposmod(phase, 1.0) * 1.2 - 0.6 + noise.randf_range(-0.45, 0.45)
		var value := int(clampf(wave * (1.0 - t), -1.0, 1.0) * 14000.0)
		bytes.append(value & 0xff)
		bytes.append((value >> 8) & 0xff)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = -8.0
	if AudioServer.get_bus_index(&"UI") >= 0:
		player.bus = &"UI"
	add_child(player)
	player.play()


# --- the window -------------------------------------------------------------

func _build_window() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	_rect(root, Color.BLACK, 0.0, 1.0)
	_view = _new_view(PICTURE)
	root.add_child(_view)
	_image = TextureRect.new()
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_image.texture = _view.get_texture()
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.material = _filter()
	root.add_child(_image)
	_cover = _rect(root, Color.BLACK, 0.0, 1.0)
	_rect(root, Color.BLACK, 0.0, 0.075)
	_rect(root, Color.BLACK, 0.865, 1.0)
	_caption = _label(root, 26, Color("f4f1e4"), 0.865, 1.0)
	_caption.anchor_left = 0.1
	_caption.anchor_right = 0.9
	var hint := _label(root, 13, Color("8a8f98"), 0.0, 0.075)
	hint.text = "ESC  SKIP"
	hint.anchor_right = 0.98
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


static func _new_view(size: Vector2i) -> SubViewport:
	var view := SubViewport.new()
	view.size = size
	view.own_world_3d = true
	view.world_3d = World3D.new()
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.gui_disable_input = true
	return view


static func _filter() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = LOOK
	var filter := ShaderMaterial.new()
	filter.shader = shader
	return filter


func _rect(parent: Control, color: Color, top: float, bottom: float) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.anchor_right = 1.0
	rect.anchor_top = top
	rect.anchor_bottom = bottom
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	return rect


func _label(parent: Control, points: int, ink: Color, top: float, bottom: float) -> Label:
	var label := Label.new()
	label.anchor_right = 1.0
	label.anchor_top = top
	label.anchor_bottom = bottom
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", ink)
	if ResourceLoader.exists(FONT):
		label.add_theme_font_override("font", load(FONT))
	parent.add_child(label)
	return label


# --- the caller on the phone ------------------------------------------------

## A live picture of who is calling, for the call page. Null when nobody fits.
func portrait(call_id: String) -> Control:
	var who := String(Cast.CALLERS.get(call_id, ""))
	var body := Cast.build(who)
	if body == null:
		return null
	var frame := PanelContainer.new()
	var edge := StyleBoxFlat.new()
	edge.bg_color = Color("0b0d10")
	edge.border_color = Color("8d8d86")
	edge.set_border_width_all(2)
	edge.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", edge)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picture := TextureRect.new()
	picture.custom_minimum_size = Vector2(124, 124)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.material = _filter()
	frame.add_child(picture)
	var view := _new_view(Vector2i(96, 96))
	picture.add_child(view)
	picture.texture = view.get_texture()
	var room := Node3D.new()
	view.add_child(room)
	var world := WorldEnvironment.new()
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color("26303a")
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color("8a93a8")
	air.ambient_light_energy = 0.6
	world.environment = air
	room.add_child(world)
	for spec: Array in [[Color("ffdcae"), 1.1, -35.0], [Color("6f9dff"), 0.5, 120.0]]:
		var light := DirectionalLight3D.new()
		light.light_color = spec[0]
		light.light_energy = spec[1]
		light.rotation_degrees = Vector3(-24, spec[2], 0)
		room.add_child(light)
	body.rotation.y = PI
	var lens := Camera3D.new()
	lens.fov = 30.0
	room.add_child(lens)
	lens.position = Vector3(0, 1.7, 1.02)
	# Clothes only go on once the body is ready in the tree.
	frame.ready.connect(func():
		room.add_child(body)
		Cast.dress(body, who)
		body.play_talk()
		if body.face() != null:
			body.face().look_target = lens
		lens.current = true, CONNECT_ONE_SHOT)
	var nod := Timer.new()
	nod.wait_time = 0.5
	nod.autostart = true
	nod.timeout.connect(func():
		body.play_talk()
		var head: Vector3 = body.head_global_transform().origin
		lens.position = Vector3(0, head.y + 0.13, 1.02))
	frame.add_child(nod)
	return frame
