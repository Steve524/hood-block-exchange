extends Node3D
## Builds one cutscene shot from data: a set, its people, props, light and moves.
## The words are listed in docs/m4/scenes.md. Anything unknown is left out.

const Cast := preload("cast.gd")
const Rigs := preload("../world/rigs.gd")
const KIT := "res://assets/Furniture/ApartmentFurniturePSX/geometry/Materials/%s.tres"
const FOLDERS := [
	"Furniture/ApartmentFurniturePSX/props/", "Furniture/OFFICE/desks/", "Furniture/OFFICE/chairs/",
	"Furniture/OFFICE/computers/", "Furniture/OFFICE/extras/", "Furniture/OFFICE/couches/",
	"Furniture/OFFICE/file_cabinets/", "Furniture/KITCHEN/", "Furniture/KITCHEN/Fridge/",
	"Furniture/GroceryStore/", "Furniture/GasStation/", "Furniture/CASINO/", "Furniture/Racks/",
	"Buildings/Buildings_Interior/", "Buildings/Buildings_Urban/", "Clothing/Hats/",
]
## Hats are modelled on a head: this puts them back on the ground.
const HAT_DROP := {"TrafficCone": 1.77, "CardboardBox": 1.64, "HardHat": 1.72, "ChickenHat": 1.73, "ChefHat": 1.76}
const LIGHTS := {
	"day": {"ambient": "9aa4b4", "level": 0.75, "sun": "ffe9c6", "power": 1.1, "angle": [-48, 32], "sky": "8fa9bf"},
	"dusk": {"ambient": "7a5a68", "level": 0.7, "sun": "ff9a4c", "power": 1.3, "angle": [-18, 38], "sky": "d9754a"},
	"night": {"ambient": "3a4a70", "level": 0.6, "sun": "7f9ce0", "power": 0.45, "angle": [-52, -30], "sky": "0b1226"},
	"room": {"ambient": "5a5460", "level": 0.6, "sun": "ffd9a8", "power": 0.4, "angle": [-60, 25], "sky": "0a0a0e"},
	"dim": {"ambient": "38405a", "level": 0.5, "sun": "8ea2d8", "power": 0.2, "angle": [-60, -20], "sky": "06070c"},
	"dark": {"ambient": "20283c", "level": 0.3, "sun": "4a5a8a", "power": 0.06, "angle": [-60, 0], "sky": "020306"},
}

var camera: Camera3D
var _bodies: Dictionary = {}
var _nodes: Dictionary = {}
var _acts: Array[Dictionary] = []
var _moves: Array = []
var _mouths: Array = []
var _view: Dictionary = {}
var _clock := 0.0
var _length := 3.0
var _shake := 0.0
## Off while the people take their places; the player starts the shot.
var running := false


func build(shot: Dictionary, sets: Dictionary) -> void:
	_length = maxf(0.1, float(shot.get("s", 3.0)))
	_moves = shot.get("moves", [])
	var place: Dictionary = sets.get(String(shot.get("set", "")), {})
	_light(String(shot.get("light", place.get("light", "room"))), String(shot.get("sky", place.get("sky", ""))))
	_room(place)
	for row: Array in place.get("lamps", []) + shot.get("lamps", []):
		_lamp(row)
	for row: Array in place.get("props", []) + shot.get("props", []):
		_prop(row)
	for row: Dictionary in shot.get("people", []):
		_person(row)
	_view = shot.get("cam", {})
	_shake = float(_view.get("shake", 0.0))
	camera = Camera3D.new()
	camera.fov = float(_view.get("fov", 45.0))
	add_child(camera)
	camera.current = true
	_show(0.0)


func _process(delta: float) -> void:
	if not running:
		return
	_clock += delta
	_show(clampf(_clock / _length, 0.0, 1.0))


func _show(k: float) -> void:
	_aim(k)
	for act in _acts:
		_perform(act, k)
	for row: Array in _moves:
		_move(row, k)
	for pair: Array in _mouths:
		var head: Transform3D = pair[1].head_global_transform()
		var ahead: Vector3 = -pair[1].global_basis.z.normalized()
		pair[0].global_position = head.origin + Vector3.UP * 0.015 + ahead * 0.14
		pair[0].global_rotation = Vector3(0, atan2(ahead.x, ahead.z), 0)


func _aim(k: float) -> void:
	var ease_k := k * k * (3.0 - 2.0 * k)
	var from := _v(_view.get("from", [0, 1.5, 5]))
	var look := _v(_view.get("look", [0, 1.2, 0]))
	var at := from.lerp(_v(_view.get("to", _view.get("from", [0, 1.5, 5]))), ease_k)
	look = look.lerp(_v(_view.get("look2", _view.get("look", [0, 1.2, 0]))), ease_k)
	if _shake > 0.0:
		at += Vector3(sin(_clock * 41.0), cos(_clock * 33.0), 0.0) * _shake
	if not at.is_equal_approx(look):
		camera.look_at_from_position(at, look, Vector3.UP)


# --- light and room ---------------------------------------------------------

func _light(preset: String, sky: String) -> void:
	var values: Dictionary = LIGHTS.get(preset, LIGHTS.room)
	var world := WorldEnvironment.new()
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(sky if sky != "" else String(values.sky))
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(String(values.ambient))
	air.ambient_light_energy = values.level
	world.environment = air
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(String(values.sun))
	sun.light_energy = values.power
	sun.rotation_degrees = Vector3(values.angle[0], values.angle[1], 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)


## [x, y, z, colour, energy, range, id]
func _lamp(row: Array) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(row[0], row[1], row[2])
	lamp.light_color = Color(String(row[3]))
	lamp.light_energy = row[4]
	lamp.omni_range = row[5]
	add_child(lamp)
	if row.size() > 6:
		_nodes[String(row[6])] = lamp


## `room` [width, depth, height] has three walls and is open to the camera.
## Without it the set is outdoors on a wide floor.
func _room(place: Dictionary) -> void:
	var floor_look := String(place.get("floor", "floorStone"))
	if not place.has("room"):
		_slab(Vector3(70, 0.2, 70), Vector3(0, -0.1, 0), floor_look)
		return
	var size := _v(place.room)
	var wall := String(place.get("wall", "wallPlaster"))
	_slab(Vector3(size.x, 0.2, size.y + 8.0), Vector3(0, -0.1, 4.0), floor_look)
	_slab(Vector3(size.x, size.z, 0.2), Vector3(0, size.z / 2, -size.y / 2), wall)
	for side in [-1, 1]:
		_slab(Vector3(0.2, size.z, size.y + 8.0), Vector3(side * size.x / 2, size.z / 2, 4.0), wall)
	_slab(Vector3(size.x, 0.2, size.y + 8.0), Vector3(0, size.z, 4.0), String(place.get("ceil", "ceilingConcrete")))


func _slab(size: Vector3, at: Vector3, look: String) -> MeshInstance3D:
	if look.is_valid_html_color():
		return Rigs.box(self, size, at, look)
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.position = at
	part.material_override = _surface(look)
	add_child(part)
	return part


## A wall or floor of the game's building kit, tiled by position. "name*hex" tints it.
func _surface(look: String) -> Material:
	var path := KIT % look.get_slice("*", 0)
	if not ResourceLoader.exists(path):
		return null
	var kit := load(path).duplicate() as StandardMaterial3D
	kit.uv1_triplanar = true
	kit.uv1_world_triplanar = true
	kit.uv1_scale = Vector3.ONE * 0.5
	if look.contains("*"):
		kit.albedo_color = Color(look.get_slice("*", 1))
	return kit


# --- props ------------------------------------------------------------------

## [what, x, y, z, yaw, scale, id]
func _prop(row: Array) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.position = Vector3(row[1], row[2], row[3])
	_make(holder, String(row[0]))
	if row.size() > 4:
		holder.rotation_degrees.y = row[4]
	if row.size() > 5:
		holder.scale = Vector3.ONE * float(row[5])
	if row.size() > 6 and String(row[6]) != "":
		_remember(String(row[6]), holder)


func _remember(id: String, node: Node3D) -> void:
	_nodes[id] = node
	node.set_meta("home", node.transform)


## Shapes are written "box:w,h,d:colour:glow", "cyl:radius,height,top:colour:glow",
## "ball:radius:colour:glow", "text:words:w,h:colour:glow", "fx:kind", "rig:id".
func _make(parent: Node3D, what: String) -> void:
	# No colon: a model of the game by its file name.
	if not what.contains(":"):
		_model(parent, what)
		return
	var part := what.split(":")
	var tint := part[2] if part.size() > 2 else "888888"
	var glow := float(part[3]) if part.size() > 3 else 0.0
	match part[0]:
		"box":
			var size := part[1].split_floats(",")
			Rigs.box(parent, Vector3(size[0], size[1], size[2]), Vector3(0, size[1] / 2, 0), tint, glow)
		"cyl":
			var size := part[1].split_floats(",")
			var drum := CylinderMesh.new()
			drum.bottom_radius = size[0]
			drum.top_radius = size[2] if size.size() > 2 else size[0]
			drum.height = size[1]
			drum.radial_segments = 14
			Rigs._part(parent, drum, Vector3(0, size[1] / 2, 0), tint, glow)
		"ball":
			_ball(parent, float(part[1]), Vector3.ZERO, tint, glow)
		"text":
			var size := part[2].split_floats(",")
			Rigs.letters(parent, part[1], Vector3.ZERO, Vector2(size[0], size[1]), part[3] if part.size() > 3 else "ffffff", float(part[4]) if part.size() > 4 else 1.2)
		"rig":
			parent.add_child(Rigs.build(part[1], part.size() > 2 and part[2] == "broken"))
		"fx":
			_burst(parent, part[1])
		"pigeon":
			_pigeon(parent, part[1] if part.size() > 1 else "76808e")
		"sock":
			_sock(parent, part[1] if part.size() > 1 else "e8dccb")
		"scooter":
			_scooter(parent)
		"rocket":
			_rocket(parent)
		"screen":
			_screen(parent, part[1])
		"window":
			_window(parent, part[1])
		"tower":
			_mast(parent)
		"barge":
			_barge(parent)
		"fish":
			_fish(parent, part[1])


func _model(parent: Node3D, file: String) -> void:
	for folder: String in FOLDERS:
		var path: String = "res://assets/" + folder + file + ".glb"
		if ResourceLoader.exists(path):
			var model := load(path).instantiate() as Node3D
			model.position.y -= float(HAT_DROP.get(file, 0.0))
			parent.add_child(model)
			return


func _ball(parent: Node3D, radius: float, at: Vector3, tint: String, glow := 0.0) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2
	mesh.radial_segments = 12
	mesh.rings = 7
	return Rigs._part(parent, mesh, at, tint, glow)


## Faces +Z. The most trusted name in finance.
func _pigeon(parent: Node3D, tint: String) -> void:
	_ball(parent, 0.13, Vector3(0, 0.2, 0), tint).scale = Vector3(0.85, 0.85, 1.35)
	_ball(parent, 0.075, Vector3(0, 0.36, 0.12), Color(tint).darkened(0.15).to_html(false))
	_ball(parent, 0.078, Vector3(0, 0.29, 0.1), "3f8f72").scale = Vector3(0.9, 0.7, 0.9)
	Rigs.box(parent, Vector3(0.025, 0.02, 0.07), Vector3(0, 0.35, 0.21), "e6a23c")
	for side in [-1, 1]:
		_ball(parent, 0.022, Vector3(side * 0.055, 0.38, 0.16), "ff7a2a", 0.7)
		_ball(parent, 0.011, Vector3(side * 0.068, 0.382, 0.176), "101010")
		_ball(parent, 0.1, Vector3(side * 0.1, 0.21, -0.03), Color(tint).darkened(0.3).to_html(false)).scale = Vector3(0.3, 0.7, 1.4)
		Rigs.box(parent, Vector3(0.02, 0.1, 0.02), Vector3(side * 0.05, 0.05, 0), "d9684a")
		Rigs.box(parent, Vector3(0.05, 0.015, 0.09), Vector3(side * 0.05, 0.008, 0.03), "d9684a")
	Rigs.box(parent, Vector3(0.12, 0.02, 0.18), Vector3(0, 0.19, -0.23), Color(tint).darkened(0.4).to_html(false))


## A standing sock with a face. Foot forward, very polite.
func _sock(parent: Node3D, tint: String) -> void:
	var leg := CylinderMesh.new()
	leg.bottom_radius = 0.1
	leg.top_radius = 0.115
	leg.height = 0.5
	leg.radial_segments = 12
	Rigs._part(parent, leg, Vector3(0, 0.33, 0), tint, 0.0)
	_ball(parent, 0.105, Vector3(0, 0.1, 0.06), tint).scale = Vector3(1, 0.85, 1.9)
	_ball(parent, 0.1, Vector3(0, 0.1, 0.2), "c8463c").scale = Vector3(0.95, 0.8, 0.8)
	for y in [0.46, 0.53]:
		var band := CylinderMesh.new()
		band.bottom_radius = 0.119
		band.top_radius = 0.119
		band.height = 0.035
		Rigs._part(parent, band, Vector3(0, y, 0), "c8463c", 0.0)
	for side in [-1, 1]:
		_ball(parent, 0.032, Vector3(side * 0.045, 0.36, 0.1), "ffffff", 0.3)
		_ball(parent, 0.015, Vector3(side * 0.045, 0.36, 0.13), "101010")
	Rigs.box(parent, Vector3(0.08, 0.014, 0.02), Vector3(0, 0.28, 0.105), "3a1a1a")


func _scooter(parent: Node3D) -> void:
	Rigs.box(parent, Vector3(0.16, 0.05, 0.75), Vector3(0, 0.14, 0), "2c3a40")
	Rigs.box(parent, Vector3(0.12, 0.012, 0.6), Vector3(0, 0.17, -0.02), "e2463a")
	Rigs.box(parent, Vector3(0.04, 0.95, 0.04), Vector3(0, 0.6, 0.38), "b8c2c8").rotation.x = 0.12
	Rigs.box(parent, Vector3(0.5, 0.04, 0.04), Vector3(0, 1.06, 0.43), "2c3a40")
	for z in [-0.36, 0.38]:
		var wheel := CylinderMesh.new()
		wheel.bottom_radius = 0.1
		wheel.top_radius = 0.1
		wheel.height = 0.05
		Rigs._part(parent, wheel, Vector3(0, 0.1, z), "16181a", 0.0).rotation.z = PI / 2


## A water heater with dreams.
func _rocket(parent: Node3D) -> void:
	_make(parent, "cyl:0.42,1.9:d8d4c8")
	for y in [0.35, 1.0, 1.6]:
		var ring := CylinderMesh.new()
		ring.bottom_radius = 0.435
		ring.top_radius = 0.435
		ring.height = 0.05
		Rigs._part(parent, ring, Vector3(0, y, 0), "8a8478", 0.0)
	var nose := CylinderMesh.new()
	nose.bottom_radius = 0.42
	nose.top_radius = 0.02
	nose.height = 0.7
	Rigs._part(parent, nose, Vector3(0, 2.25, 0), "b98a55", 0.0)
	for i in 4:
		var fin := Rigs.box(parent, Vector3(0.04, 0.7, 0.45), Vector3(0, 0.3, 0.6).rotated(Vector3.UP, i * PI / 2 + PI / 4), "b98a55")
		fin.rotation.y = i * PI / 2 + PI / 4
	Rigs.box(parent, Vector3(0.3, 0.2, 0.04), Vector3(0, 1.3, 0.42), "3a3f44")
	_ball(parent, 0.05, Vector3(0.07, 1.33, 0.44), "ff4a2a", 2.0)
	Rigs.letters(parent, "MOON", Vector3(0, 0.75, 0.45), Vector2(0.5, 0.2), "c8372c", 0.2)


## An old computer whose whole face is its screen. Faces: smile, frown, flat, blank.
func _screen(parent: Node3D, mood: String) -> void:
	Rigs.box(parent, Vector3(1.0, 0.82, 0.12), Vector3(0, 0.55, 0), "c9c2ae")
	Rigs.box(parent, Vector3(0.78, 0.66, 0.4), Vector3(0, 0.55, -0.24), "b3ac98")
	Rigs.box(parent, Vector3(0.84, 0.66, 0.02), Vector3(0, 0.57, 0.062), "0c1f1c")
	Rigs.box(parent, Vector3(0.24, 0.12, 0.24), Vector3(0, 0.1, -0.1), "a39c88")
	Rigs.box(parent, Vector3(0.56, 0.05, 0.4), Vector3(0, 0.025, -0.08), "b3ac98")
	Rigs.box(parent, Vector3(0.05, 0.03, 0.02), Vector3(0.4, 0.19, 0.065), "59e070", 2.0)
	var faces := {
		"smile": ["..............", "...##....##...", "...##....##...", "...##....##...", "..............", ".#..........#.", ".##........##.", "..##########..", "...########..."],
		"frown": ["..............", "...##....##...", "...##....##...", "...##....##...", "..............", "...########...", "..##########..", ".##........##.", ".#..........#."],
		"flat": ["..............", "..............", "..####..####..", "...##....##...", "..............", "..............", "..##########..", "..............", ".............."],
	}
	for each: String in ["smile", "frown"] if mood == "sulk" else [mood]:
		var face := Node3D.new()
		face.name = each
		parent.add_child(face)
		var rows: Array = faces.get(each, [])
		for y in rows.size():
			for x in 14:
				if rows[y][x] == "#":
					Rigs.box(face, Vector3(0.052, 0.062, 0.015), Vector3((x - 6.5) * 0.053, 0.835 - y * 0.064, 0.076), "ffe45c", 2.4)
		if mood == "sulk":
			_nodes["mood_" + each] = face
			face.visible = each == "smile"
	var glow := OmniLight3D.new()
	glow.light_color = Color("ffe48a")
	glow.light_energy = 0.9
	glow.omni_range = 2.6
	glow.position = Vector3(0, 0.6, 0.6)
	parent.add_child(glow)


## A window from inside: "window:w,h" with the night city behind it.
func _window(parent: Node3D, size_text: String) -> void:
	var size := size_text.split_floats(",")
	Rigs.box(parent, Vector3(size[0], size[1], 0.03), Vector3.ZERO, "1b2c4e", 0.5)
	for i in int(size[0] * size[1] * 5):
		var at := Vector3(fposmod(i * 0.619, 1.0) - 0.5, fposmod(i * 0.377, 0.72) - 0.45, 0) * Vector3(size[0], size[1], 0) * 0.92
		Rigs.box(parent, Vector3(0.05, 0.08, 0.02), at + Vector3(0, 0, 0.02), ["ffd070", "ffe8b0", "8fc0ff"][i % 3], 1.6)
	for x in [-0.5, 0.0, 0.5]:
		Rigs.box(parent, Vector3(0.07, size[1] + 0.07, 0.09), Vector3(x * size[0], 0, 0.03), "54402e")
	for y in [-0.5, 0.5]:
		Rigs.box(parent, Vector3(size[0] + 0.12, 0.08, 0.1), Vector3(0, y * size[1], 0.03), "54402e")


func _mast(parent: Node3D) -> void:
	for side: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var leg := Rigs.box(parent, Vector3(0.08, 5.0, 0.08), Vector3(side.x * 0.35, 2.5, side.y * 0.35), "a9b2b8")
		leg.rotation = Vector3(-side.y * 0.06, 0, side.x * 0.06)
	for y in 9:
		Rigs.box(parent, Vector3(1.0 - y * 0.07, 0.05, 0.05), Vector3(0, 0.4 + y * 0.55, 0.4 - y * 0.03), "c84a3c" if y % 2 else "d8d8d8")
	for i in 3:
		var dish := Rigs.box(parent, Vector3(0.3, 0.9, 0.12), Vector3(0, 4.4, 0.45).rotated(Vector3.UP, i * TAU / 3), "e4e4e0")
		dish.rotation.y = i * TAU / 3
	_ball(parent, 0.1, Vector3(0, 5.15, 0), "ff3020", 3.0)


func _barge(parent: Node3D) -> void:
	Rigs.box(parent, Vector3(5.0, 0.8, 2.0), Vector3(0, 0.3, 0), "7a3328")
	Rigs.box(parent, Vector3(5.1, 0.14, 2.1), Vector3(0, 0.74, 0), "3a3230")
	Rigs.box(parent, Vector3(1.1, 1.0, 1.3), Vector3(-1.8, 1.3, 0), "e8e0cc")
	Rigs.box(parent, Vector3(0.6, 0.35, 0.03), Vector3(-1.8, 1.5, 0.66), "20344a", 0.3)
	for i in 6:
		_make_at(parent, "cyl:0.32,0.8:e2b52c", Vector3(-0.6 + (i % 3) * 0.85, 0.8, -0.4 + (i / 3) * 0.8))
	Rigs.letters(parent, "FRY OIL", Vector3(0.6, 0.36, 1.02), Vector2(1.7, 0.42), "ffd84a", 0.7)


## Leaps to the right. The goggles were its own idea.
func _fish(parent: Node3D, tint: String) -> void:
	_ball(parent, 0.17, Vector3.ZERO, tint, 0.9).scale = Vector3(1.7, 0.95, 0.6)
	var tail := Rigs.box(parent, Vector3(0.2, 0.2, 0.04), Vector3(-0.34, 0, 0), tint, 0.9)
	tail.rotation.z = PI / 4
	Rigs.box(parent, Vector3(0.12, 0.12, 0.03), Vector3(0, 0.17, 0), tint, 0.9).rotation.z = PI / 4
	Rigs.box(parent, Vector3(0.05, 0.05, 0.23), Vector3(0.1, 0.04, 0), "20242a")
	for side in [-1, 1]:
		_ball(parent, 0.055, Vector3(0.13, 0.04, side * 0.1), "20242a")
		_ball(parent, 0.042, Vector3(0.135, 0.04, side * 0.125), "d8f4ff", 0.8)
		_ball(parent, 0.016, Vector3(0.14, 0.04, side * 0.165), "101010")


func _make_at(parent: Node3D, what: String, at: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = at
	parent.add_child(holder)
	_make(holder, what)


## Particles: kind -> [colours, amount, life, speed, spread, gravity, size, glow]
const FX := {
	"smoke": [["6a6a70", "8c8c92"], 22, 2.2, 0.9, 16.0, 0.35, 0.13, 0.0],
	"fire": [["ff7a1c", "ffb52a", "ff3c14"], 46, 0.8, 1.7, 18.0, 0.9, 0.15, 3.0],
	"spark": [["ffe27a", "ffffff"], 40, 0.7, 3.4, 60.0, -6.0, 0.028, 4.0],
	"money": [["6fae6a", "8cc488"], 60, 2.4, 3.2, 48.0, -3.2, 0.09, 0.2],
	"confetti": [["ff4a5a", "ffd23c", "4ac0ff", "7ae070"], 90, 2.6, 3.4, 55.0, -2.6, 0.055, 0.8],
	"feather": [["c8ccd4", "8a94a2"], 34, 2.2, 1.6, 70.0, -0.9, 0.05, 0.0],
	"steam": [["d8dee4"], 26, 2.0, 0.8, 14.0, 0.25, 0.1, 0.15],
	"bubble": [["7ae0ff", "c8f4ff"], 30, 1.6, 0.9, 20.0, 0.5, 0.04, 1.6],
	"splash": [["9ccdf0", "e0f2ff"], 60, 0.9, 4.2, 34.0, -8.0, 0.055, 0.5],
	"corn": [["ffd84a", "ffb52a"], 70, 2.0, 3.0, 50.0, -5.0, 0.05, 0.6],
	"coin": [["d8dce0", "b87a48"], 90, 2.0, 3.0, 40.0, -7.0, 0.045, 0.4],
	"paper": [["f0ece0", "dcd6c6"], 60, 2.6, 2.4, 60.0, -1.8, 0.08, 0.1],
	"rain": [["8fb4e0"], 160, 0.7, 9.0, 3.0, -4.0, 0.03, 0.4],
}


func _burst(parent: Node3D, kind: String) -> void:
	if not FX.has(kind):
		return
	var spec: Array = FX[kind]
	var dust := CPUParticles3D.new()
	dust.amount = spec[1]
	dust.lifetime = spec[2]
	dust.preprocess = 0.6
	dust.direction = Vector3.DOWN if kind == "rain" else Vector3.UP
	dust.spread = spec[4]
	dust.initial_velocity_min = spec[3] * 0.6
	dust.initial_velocity_max = spec[3]
	dust.gravity = Vector3(0, spec[5], 0)
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(6, 0.1, 4) if kind == "rain" else Vector3(0.16, 0.05, 0.16)
	dust.angular_velocity_max = 240.0
	dust.angle_max = 180.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(spec[6], spec[6] * (9.0 if kind == "rain" else 1.0), spec[6] * (0.12 if kind in ["money", "paper", "confetti", "feather"] else 1.0))
	var skin := StandardMaterial3D.new()
	skin.vertex_color_use_as_albedo = true
	skin.vertex_color_is_srgb = true
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if spec[7] > 0.1 else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mesh.material = skin
	dust.mesh = mesh
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var tints: Array = spec[0]
	ramp.offsets = PackedFloat32Array(range(tints.size()).map(func(i): return float(i) / tints.size()))
	ramp.colors = PackedColorArray(tints.map(func(hex): return Color(String(hex))))
	dust.color_initial_ramp = ramp
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 0.7))
	shrink.add_point(Vector2(0.4, 1.0))
	shrink.add_point(Vector2(1, 0.1))
	dust.scale_amount_curve = shrink
	parent.add_child(dust)


# --- people -----------------------------------------------------------------

## {who, at [x, z] or [x, y, z], yaw (0 faces the camera, 90 right), do, to, when [a, b],
## then, turn (yaw after arriving), hold (a prop), hold_scale, mouth (a prop), seat (a chair under them), id, scale}
func _person(row: Dictionary) -> void:
	var who := String(row.get("who", ""))
	var body := Cast.build(who)
	var mark := Node3D.new()
	add_child(mark)
	mark.position = _spot(row.get("at", [0, 0]))
	mark.rotation_degrees.y = 180.0 + float(row.get("yaw", 0.0))
	mark.scale = Vector3.ONE * float(row.get("scale", 1.0))
	_remember(String(row.get("id", who)), mark)
	if body == null:
		return
	if row.has("seat"):
		var chair := Node3D.new()
		add_child(chair)
		chair.position = Vector3(mark.position.x, 0, mark.position.z)
		chair.rotation.y = mark.rotation.y
		_make(chair, String(row.seat))
		# The flat's dining chairs are modelled the other way round.
		if String(row.seat).trim_prefix("chair").is_valid_int():
			chair.rotate_y(PI)
	mark.add_child(body)
	Cast.dress(body, who)
	_bodies[String(row.get("id", who))] = body
	if row.has("hold"):
		var thing := Node3D.new()
		_make(thing, String(row.hold))
		thing.scale = Vector3.ONE * float(row.get("hold_scale", 1.0))
		body.add_child(thing)
		body.set_carry_prop(thing)
	if row.has("mouth"):
		var bite := Node3D.new()
		add_child(bite)
		_make(bite, String(row.mouth))
		_mouths.append([bite, body])
	var act := {"body": body, "mark": mark, "row": row, "from": mark.position}
	_acts.append(act)
	_perform(act, 0.0)


func _perform(act: Dictionary, k: float) -> void:
	var row: Dictionary = act.row
	var body = act.body
	if not row.has("to"):
		_pose(body, String(row.get("do", "idle")))
		return
	var when: Array = row.get("when", [0.0, 1.0])
	var goal := _spot(row.to)
	var way: Vector3 = goal - act.from
	var t := clampf(inverse_lerp(when[0], when[1], k), 0.0, 1.0)
	act.mark.position = act.from + way * t
	if t <= 0.0 or t >= 1.0:
		_pose(body, String(row.get("then" if t >= 1.0 else "do", "idle")))
		if t >= 1.0 and row.has("turn"):
			act.mark.rotation_degrees.y = 180.0 + float(row.turn)
		return
	if not row.get("back", false):
		act.mark.rotation.y = PI + atan2(way.x, way.z)
	body.set_locomotion(maxf(1.0, way.length() / ((when[1] - when[0]) * _length)))


func _pose(body, pose: String) -> void:
	match pose:
		"sit":
			body.set_seated(true)
		"talk":
			body.play_talk()
		"cheer":
			body.play_body_loop(&"hands_up")
		"phone":
			body.set_using_phone(true)
		"crouch":
			body.set_locomotion(0.0, true)
		"march":
			body.set_locomotion(1.4)
		"jog":
			body.set_locomotion(4.0)
		"fall":
			body.play_fall()
		"smoke", "homeless", "sleep_position":
			body.play_body_loop(StringName(pose))
		_:
			body.play_idle()


# --- moves ------------------------------------------------------------------

## [id, what, start, end, x, y, z]. Times are shares of the shot.
func _move(row: Array, k: float) -> void:
	var node: Node3D = _nodes.get(String(row[0]))
	if node == null:
		return
	var what := String(row[1])
	var t := clampf(inverse_lerp(row[2], row[3], k), 0.0, 1.0)
	var amount := Vector3(row[4] if row.size() > 4 else 0.0, row[5] if row.size() > 5 else 0.0, row[6] if row.size() > 6 else 0.0)
	var home: Transform3D = node.get_meta("home", node.transform)
	match what:
		"move":
			node.position = home.origin + amount * (t * t * (3.0 - 2.0 * t))
		"go":
			node.position = home.origin + amount * t
		"fall":
			node.position = home.origin + amount * t * t
		"rise":
			node.position = home.origin + amount * t * t * t
		"tip":
			node.basis = home.basis * Basis.from_euler(amount * (PI / 180.0) * t * t)
		"spin":
			node.basis = home.basis * Basis(Vector3.UP, amount.x * TAU * t)
		"shake":
			if t > 0.0 and t < 1.0:
				node.position = home.origin + Vector3(sin(_clock * 47.0), 0, cos(_clock * 39.0)) * amount.x
		"bob":
			node.position = home.origin + Vector3(0, absf(sin(_clock * amount.y)) * amount.x, 0)
		"grow":
			node.scale = home.basis.get_scale() * lerpf(1.0, amount.x, t)
		"show":
			node.visible = k >= row[2]
		"hide":
			node.visible = k < row[2]


func _spot(value: Array) -> Vector3:
	return Vector3(value[0], 0, value[1]) if value.size() == 2 else _v(value)


func _v(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])
