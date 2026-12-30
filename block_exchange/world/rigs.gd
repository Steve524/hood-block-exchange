extends Node3D

const Batch := preload("batch.gd")
const STYLE := "res://scripts/core/retro_style.gd"
const BOLD := "res://fonts/ari-w9500-condensed-bold.ttf"

# RetroStyle caches by texture resource path. Its generated textures share
# an empty path, so use the same grain for all tinted metal parts.
static func _finish(tint: String, glow: float) -> Material:
	if ResourceLoader.exists(STYLE):
		var style = load(STYLE)
		return style.textured_material(style.texture(style.TextureKind.METAL), Color(tint), glow)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	return mat

static func _part(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, tint: String, glow: float) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	mesh.material = _finish(tint, glow)
	part.mesh = mesh
	part.position = at
	parent.add_child(part)
	return part

static func box(parent: Node3D, size: Vector3, at: Vector3, tint: String, glow := 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _part(parent, mesh, at, tint, glow)

static func letters(parent: Node3D, caption: String, at: Vector3, size: Vector2, tint: String, glow := 1.5) -> void:
	var mesh := TextMesh.new()
	if ResourceLoader.exists(BOLD):
		mesh.font = load(BOLD)
	mesh.font_size = 96
	mesh.text = caption
	mesh.depth = 0.06
	var bounds := mesh.get_aabb()
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var text := _part(parent, mesh, at, tint, glow)
	text.scale = Vector3(size.x / bounds.size.x, size.y / bounds.size.y, 1.0)
	text.position -= bounds.get_center() * text.scale


const FURNITURE := "res://assets/Furniture/"
const INK := "141c22"
const STEEL := "879699"
const CHROME := "d5e3de"
const GOLD := "ffad22"
const MINT := "52ffb2"
const RED := "ff3824"
var _fault := false
var _rotors: Array[Node3D] = []
var _bulbs: Array[Node3D] = []
var _time := 0.0
var _bubbles: Array[Node3D] = []
static var _packed: Dictionary = {}

# All models sit at y = 0 and face +Z. Import just the visual models,
# never the game's interactive storage, physics bodies or save hooks.
static func build(id: String, broken: bool) -> Node3D:
	var key := id + ("_broken" if broken else "_working")
	if _packed.has(key):
		var stored: Node3D = _packed[key].instantiate()
		var cached := new()
		cached.name = "Rig_" + id
		cached._fault = broken
		while stored.get_child_count() > 0:
			var child := stored.get_child(0)
			stored.remove_child(child)
			_clear_owner(child)
			cached.add_child(child)
		stored.free()
		cached._collect_motion()
		return cached
	var rig := new()
	rig.name = "Rig_" + id
	rig._fault = broken
	match id:
		"toaster": rig._toaster()
		"cart": rig._cart()
		"arcade": rig._arcade()
		"fridge": rig._fridge()
		"hottub": rig._tub()
		"silo": rig._silo()
		_: rig.set_process(false)
	if broken:
		# Use overrides so one fault cannot dim the shared showroom materials.
		for part in rig.find_children("*", "MeshInstance3D", true, false):
			var original: Material = part.get_active_material(0)
			if original is ShaderMaterial:
				var color: Color = original.get_shader_parameter("albedo_color")
				part.material_override = _finish(color.darkened(0.54).to_html(false), 0.0)
			elif original is StandardMaterial3D:
				var dull := original.duplicate() as StandardMaterial3D
				dull.emission_enabled = false
				dull.albedo_color = Color("797470")
				part.material_override = dull
		for lamp in rig.find_children("*", "Light3D", true, false):
			lamp.visible = false
		rig._smoke()
	for rotor in rig._rotors:
		Batch.merge(rotor)
	Batch.merge(rig, rig._rotors + rig._bulbs + rig._bubbles)
	rig._label_motion()
	var stored := Node3D.new()
	for child in rig.get_children():
		var copy := child.duplicate()
		stored.add_child(copy)
		_set_owner(copy, stored)
	var packed := PackedScene.new()
	packed.pack(stored)
	stored.free()
	_packed[key] = packed
	return rig

static func _clear_owner(node: Node) -> void:
	node.owner = null
	for child in node.get_children():
		_clear_owner(child)

static func _set_owner(node: Node, owner: Node) -> void:
	node.owner = owner
	for child in node.get_children():
		_set_owner(child, owner)

func _label_motion() -> void:
	for i in _rotors.size():
		_rotors[i].name = "Rotor_%d" % i
	for i in _bulbs.size():
		_bulbs[i].name = "Bulb_%d" % i
	for i in _bubbles.size():
		_bubbles[i].name = "Bubble_%d" % i

func _collect_motion() -> void:
	_rotors.clear()
	_bulbs.clear()
	_bubbles.clear()
	for node in find_children("Rotor_*", "Node3D", true, false):
		_rotors.append(node)
	for node in find_children("Bulb_*", "Node3D", true, false):
		_bulbs.append(node)
	for node in find_children("Bubble_*", "Node3D", true, false):
		_bubbles.append(node)

func _process(delta: float) -> void:
	_time += delta
	if not _fault:
		for rotor in _rotors:
			rotor.rotate_z(delta * 5.0)
	for i in _bulbs.size():
		_bulbs[i].visible = fmod(_time * 2.0 + i * 0.6, 2.0) < 1.45

func _smoke() -> void:
	var smoke := CPUParticles3D.new()
	smoke.name = "FaultVapor"
	smoke.amount = 17
	smoke.lifetime = 1.58
	smoke.preprocess = 1.5
	smoke.position.y = 0.49 if name == "Rig_toaster" else 1.12
	smoke.position.z = 0.54
	smoke.direction = Vector3.UP
	smoke.spread = 25.0
	smoke.gravity = Vector3(0.12, 0.34, 0.17)
	smoke.initial_velocity_min = 0.23
	smoke.initial_velocity_max = 0.39
	smoke.color_ramp = Gradient.new()
	smoke.color_ramp.colors = PackedColorArray([Color(0.27, 0.26, 0.25, 0.85), Color(0.95, 0.9, 0.83, 0)])
	smoke.scale_amount_min = 0.095
	smoke.scale_amount_max = 0.255
	var puff := SphereMesh.new()
	puff.radial_segments = 7
	puff.rings = 4
	smoke.mesh = puff
	var ash := StandardMaterial3D.new()
	ash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ash.vertex_color_use_as_albedo = true
	ash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke.mesh.material = ash
	add_child(smoke)

func _model(path: String, at: Vector3, yaw := 0.0) -> Node3D:
	if not ResourceLoader.exists(FURNITURE + path):
		return null
	var model := (load(FURNITURE + path) as PackedScene).instantiate() as Node3D
	model.position = at
	model.rotation.y = yaw
	add_child(model)
	return model

func _tower(at: Vector3, tilt := 0.0, alt := false, factor := 1.0) -> void:
	var path := "computer_tower_alt" if alt else "computer_tower"
	var tower := _model("OFFICE/computers/" + path + ".glb", at)
	if tower:
		tower.rotation.z = tilt
		tower.scale *= factor
	var diode := box(self, Vector3(0.083, 0.02, 0.017), at + Vector3(0, 0.5, 0.31).rotated(Vector3.BACK, tilt) * factor, RED if _fault else MINT, 2)
	diode.rotation.z = tilt
	_bulbs.append(diode)

func _drum(at: Vector3, radius: float, height: float, tint: String, glow := 0.0, top := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top < 0 else top
	mesh.height = height
	mesh.radial_segments = 24
	mesh.rings = 1
	return _part(self, mesh, at, tint, glow)

func _cable(points: PackedVector3Array, tint := INK, radius := 0.015) -> void:
	for i in range(1, points.size()):
		var length := points[i] - points[i - 1]
		var wire := _drum((points[i] + points[i - 1]) * 0.5, radius, length.length() + radius, tint)
		wire.mesh.radial_segments = 6
		wire.quaternion = Quaternion(Vector3.UP, length.normalized())

func _fan(at: Vector3, radius: float) -> void:
	_drum(at, radius, 0.018, INK).rotation.x = PI / 2
	var rotor := Node3D.new()
	rotor.position = at + Vector3(0, 0, 0.012)
	add_child(rotor)
	_rotors.append(rotor)
	for i in 7:
		var angle := i * TAU / 7
		var blade := box(rotor, Vector3(0.65, 0.25, 0.06) * radius, Vector3.RIGHT.rotated(Vector3.BACK, angle) * radius * 0.54, STEEL)
		blade.rotation.z = angle + 0.4
	_drum(at + Vector3(0, 0, 0.02), radius * 0.24, 0.012, GOLD, 0.6).rotation.x = PI / 2

func _toaster() -> void:
	# A broad, pill-shaped enamel shell with rolled chrome edges.
	for row in [[0.037, 0.065, 0.18, INK], [0.158, 0.21, 0.182, STEEL], [0.257, 0.078, 0.18, CHROME], [0.308, 0.036, 0.165, "697478"]]:
		box(self, Vector3(0.35, row[1], row[2] * 2), Vector3(0, row[0], 0), row[3])
		for x in [-0.175, 0.175]:
			_drum(Vector3(x, row[0], 0), row[2], row[1], row[3])
	for z in [-0.075, 0.075]:
		box(self, Vector3(0.5, 0.016, 0.102), Vector3(0, 0.328, z), INK)
		box(self, Vector3(0.472, 0.015, 0.074), Vector3(0, 0.335, z), "ff4d08", 1.6)
	# The chrome lip catches a narrow highlight above a darker seam.
	box(self, Vector3(0.36, 0.014, 0.009), Vector3(0, 0.216, 0.184), "46555b")
	for x in [-0.175, 0.175]:
		_drum(Vector3(x, 0.216, 0), 0.185, 0.014, "46555b")
	box(self, Vector3(0.49, 0.235, 0.02), Vector3(0, 0.47, -0.084), "247553")
	box(self, Vector3(0.46, 0.196, 0.065), Vector3(0, 0.472, -0.045), "394048")
	box(self, Vector3(0.022, 0.285, 0.104), Vector3(-0.246, 0.465, -0.053), CHROME)
	for x in [-0.105, 0.105]:
		_fan(Vector3(x, 0.47, -0.004), 0.095)
	for i in 9:
		box(self, Vector3(0.016, 0.027, 0.048), Vector3(i * 0.026, 0.58, -0.045), GOLD)
	box(self, Vector3(0.024, 0.16, 0.028), Vector3(0.35, 0.16, 0), INK)
	box(self, Vector3(0.1, 0.04, 0.104), Vector3(0.38, 0.21, 0), RED)
	_drum(Vector3(0.1, 0.14, 0.19), 0.052, 0.041, INK).rotation.x = PI / 2
	box(self, Vector3(0.012, 0.037, 0.01), Vector3(0.1, 0.164, 0.215), CHROME)
	_bulbs.append(box(self, Vector3(0.104, 0.033, 0.016), Vector3(-0.108, 0.145, 0.19), RED if _fault else GOLD, 2))

func _cart() -> void:
	var cart := _model("GroceryStore/shopping_cart.glb", Vector3.ZERO, PI / 2)
	if cart:
		cart.scale *= 1.1
	# Beef up the thin rails and the handle so the cart reads at a distance.
	for z in [-0.28, 0.28]:
		_cable([Vector3(-0.39, 0.13, z), Vector3(-0.462, 1.106, z)], STEEL, 0.022)
		box(self, Vector3(0.89, 0.034, 0.034), Vector3(0.037, 0.99, z), STEEL)
	_drum(Vector3(-0.462, 1.106, 0), 0.038, 0.62, "c63119").rotation.x = PI / 2
	_tower(Vector3(-0.195, 0.912, -0.015), 0.14, false, 0.81)
	_tower(Vector3(0.047, 0.969, -0.015), -0.01, true, 0.81)
	_tower(Vector3(0.268, 0.865, -0.015), -0.19, false, 0.81)
	_cable([
		Vector3(-0.25, 1.24, 0.18), Vector3(-0.33, 1.21, 0.35),
		Vector3(-0.28, 0.84, 0.4), Vector3(-0.19, 0.75, 0.4),
		Vector3(-0.08, 0.78, 0.38), Vector3(0.12, 1.24, 0.34), Vector3(0.22, 1.24, 0.18)
	], INK, 0.023)
	_cable([
		Vector3(-0.43, 1.12, 0.18), Vector3(-0.3, 1.15, 0.36),
		Vector3(-0.03, 0.96, 0.39), Vector3(0.2, 0.98, 0.39), Vector3(0.33, 1.21, 0.23)
	], "d54822")
	_cable([
		Vector3(0.34, 1.18, 0), Vector3(0.47, 1.37, 0), Vector3(0.39, 1.49, 0),
		Vector3(0.16, 1.42, 0), Vector3(0.08, 1.21, 0)
	], INK, 0.023)

func _arcade() -> void:
	const PURPLE := "4b266a"
	const PINK := "ff397e"
	box(self, Vector3(0.79, 0.13, 0.77), Vector3(0, 0.065, 0), INK)
	box(self, Vector3(0.76, 1.84, 0.62), Vector3(0, 1.04, -0.078), PURPLE)
	for side in [-1, 1]:
		var x: float = side * 0.39
		box(self, Vector3(0.068, 1.87, 0.71), Vector3(x, 1.04, -0.04), INK)
		box(self, Vector3(0.035, 1.87, 0.033), Vector3(x, 1.04, 0.322), PINK, 0.65)
		box(self, Vector3(0.03, 0.7, 0.08), Vector3(side * 0.43, 1.29, 0.04), GOLD).rotation.x = -0.5
	box(self, Vector3(0.84, 0.258, 0.48), Vector3(0, 1.87, 0.208), INK)
	box(self, Vector3(0.774, 0.195, 0.022), Vector3(0, 1.87, 0.452), "822258", 0.65)
	letters(self, "CORN OP", Vector3(0, 1.87, 0.47), Vector2(0.66, 0.132), "ffcc37")
	box(self, Vector3(0.71, 0.68, 0.09), Vector3(0, 1.406, 0.236), INK)
	box(self, Vector3(0.605, 0.51, 0.04), Vector3(0, 1.405, 0.276), "153384", 0.7)
	for y in [1.19, 1.62]:
		box(self, Vector3(0.54, 0.012, 0.01), Vector3(0, y, 0.3), MINT, 1.4)
	# The player fires at a little pixel invader.
	for x in [-0.236, 0.236]:
		for i in 3:
			box(self, Vector3(0.018, 0.019, 0.008), Vector3(x, 1.31 + 0.1 * i, 0.3), "abc2ff", 0.9)
	var sprite := ["0100010", "0011100", "1111111", "1011101", "0111110", "0100010"]
	for y in sprite.size():
		for x in sprite[y].length():
			if sprite[y][x] == "1":
				box(self, Vector3(0.044, 0.044, 0.016), Vector3((x - 3) * 0.043, 1.56 - y * 0.043, 0.306), MINT, 1.4)
	box(self, Vector3(0.13, 0.035, 0.016), Vector3(0.06, 1.23, 0.31), PINK, 1.5)
	_bulbs.append(box(self, Vector3(0.018, 0.058, 0.02), Vector3(0.06, 1.287, 0.31), GOLD, 2))
	box(self, Vector3(0.86, 0.165, 0.45), Vector3(0, 0.951, 0.332), INK)
	box(self, Vector3(0.84, 0.036, 0.45), Vector3(0, 1.04, 0.332), GOLD)
	_drum(Vector3(-0.22, 1.13, 0.44), 0.015, 0.15, CHROME)
	_ball(Vector3(-0.22, 1.213, 0.44), 0.055, RED, 0.55)
	for i in 3:
		_drum(Vector3(0.064 + 0.1 * i, 1.072, 0.44), 0.04, 0.034, [PINK, MINT, RED][i], 0.55)
	box(self, Vector3(0.33, 0.42, 0.075), Vector3(0, 0.56, 0.25), INK)
	for x in [-0.065, 0.065]:
		box(self, Vector3(0.068, 0.085, 0.03), Vector3(x, 0.644, 0.296), RED, 0.8)
		box(self, Vector3(0.014, 0.06, 0.014), Vector3(x, 0.644, 0.312), INK)
	_fan(Vector3(0, 0.465, 0.293), 0.09)

func _ball(at: Vector3, radius: float, tint: String, glow: float) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = 2 * radius
	mesh.radial_segments = 10
	mesh.rings = 5
	return _part(self, mesh, at, tint, glow)

func _fridge() -> void:
	var fridge := _model("KITCHEN/Fridge/Fridge.glb", Vector3.ZERO)
	if fridge:
		var door := fridge.find_child("Fridge_Door", true, false) as Node3D
		if door:
			door.rotate_y(1.37)
	for y in [0.42, 0.86, 1.28]:
		box(self, Vector3(0.73, 0.043, 0.15), Vector3(0, y, 0.29), INK)
		box(self, Vector3(0.69, 0.024, 0.03), Vector3(0, y, 0.37), "34ff57", 1.4)
		for x in [-0.195, 0.14]:
			_fan(Vector3(x, y + 0.17, 0.28), 0.135)
	_cable([
		Vector3(-0.24, 1.29, 0.25), Vector3(-0.28, 1.24, 0.51),
		Vector3(-0.42, 0.58, 0.56), Vector3(-0.54, 0.37, 0.48),
		Vector3(-0.59, 0.39, 0.27), Vector3(-0.56, 1.52, -0.35), Vector3(0, 1.55, -0.4)
	], INK, 0.027)
	_cable([
		Vector3(-0.06, 0.86, 0.34), Vector3(-0.04, 0.8, 0.54),
		Vector3(-0.19, 0.48, 0.55), Vector3(-0.46, 0.15, 0.56),
		Vector3(-0.55, 0.07, 0.53), Vector3(-0.64, 0.1, 0.29), Vector3(-0.31, 0.3, -0.28)
	], "b42b14", 0.021)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.04, 0.51)
	light.omni_range = 1.42
	light.light_color = Color("43ff66")
	light.shadow_enabled = false
	light.light_energy = 0.81
	add_child(light)

func _tub() -> void:
	_drum(Vector3(0, 0.32, 0), 0.659, 0.64, "52351f")
	for i in 24:
		var angle := i * TAU / 24
		var stave := box(self, Vector3(0.168, 0.74, 0.067), Vector3(0, 0.37, 0.661).rotated(Vector3.UP, angle), ["98572b", "b2743a", "804121", "a96330"][i % 4])
		stave.rotation.y = angle
	for y in [0.14, 0.56]:
		_drum(Vector3(0, y, 0), 0.71, 0.065, INK)
		_drum(Vector3(0, y, 0), 0.713, 0.033, STEEL)
	_drum(Vector3(0, 0.657, 0), 0.638, 0.039, "086dda", 0.8)
	for i in 3:
		var ripple := TorusMesh.new()
		ripple.inner_radius = 0.12 + i * 0.026
		ripple.outer_radius = ripple.inner_radius + 0.014
		ripple.rings = 16
		ripple.ring_segments = 6
		_part(self, ripple, Vector3(-0.24 + i * 0.24, 0.676, 0.323 - i * 0.022), "50cfff", 0.8)
	_tower(Vector3(-0.205, 0.54, -0.026), 0.19, true)
	_tower(Vector3(0.191, 0.52, 0), -0.13)
	if _fault:
		return
	for i in 18:
		var angle := i * TAU / 18
		var bubble := _ball(Vector3(0, 0.67, 0.47).rotated(Vector3.UP, angle), 0.037 + (i % 3) * 0.014, "8afaff", 1.15)
		_bubbles.append(bubble)
		bubble.ready.connect(_bubble.bind(bubble, i), CONNECT_ONE_SHOT)

func _bubble(bubble: Node3D, i: int) -> void:
	var rise := bubble.create_tween().set_loops()
	rise.tween_property(bubble, "position:y", 0.88 + i % 4 * 0.055, 0.61 + i * 0.041).from(0.65)
	rise.parallel().tween_property(bubble, "scale", Vector3.ZERO, 0.61 + i * 0.041).from(Vector3.ONE)

func _silo() -> void:
	_drum(Vector3(0, 1.035, 0), 0.487, 2.07, "899297")
	for y in [0.09, 0.45, 0.79, 1.18, 1.59, 2.02]:
		_drum(Vector3(0, y, 0), 0.51, 0.058, "49555c")
		_drum(Vector3(0, y + 0.031, 0), 0.51, 0.014, CHROME)
	_drum(Vector3(0, 2.26, 0), 0.594, 0.406, "b94325", 0.0, 0.06)
	_drum(Vector3(0, 2.48, 0), 0.109, 0.084, INK)
	_bulbs.append(_ball(Vector3(0, 2.55, 0), 0.066, RED, 2))
	for x in [0.289, 0.513]:
		_drum(Vector3(x, 1.11, 0.447), 0.024, 2.18, "373e40")
	for i in 10:
		_drum(Vector3(0.401, 0.18 + 0.208 * i, 0.447), 0.018, 0.25, CHROME).rotation.z = PI / 2
	for y in [0.2, 1.86]:
		box(self, Vector3(0.27, 0.043, 0.23), Vector3(0.39, y, 0.32), INK)
	box(self, Vector3(0.45, 0.78, 0.16), Vector3(-0.066, 1.21, 0.469), INK)
	box(self, Vector3(0.38, 0.68, 0.024), Vector3(-0.066, 1.21, 0.549), "99561b")
	for row in 8:
		for col in 5:
			var at := Vector3(-0.211 + 0.071 * col + 0.009 * (row % 2), 0.928 + row * 0.079, 0.568)
			var kernel := _ball(at, 0.041, ["ffae12", "ffd832", "e67b0c"][(row + col * 2) % 3], 0.24)
			kernel.rotation.z = sin(row * 7.0 + col * 2.0) * 0.48
			kernel.scale = Vector3(0.87, 1.07, 0.69)
	for y in [0.856, 1.565]:
		box(self, Vector3(0.46, 0.044, 0.064), Vector3(-0.066, y, 0.568), GOLD)
	_fan(Vector3(0, 0.596, 0.51), 0.123)
