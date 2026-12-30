extends Node3D

## Bitcorn Depot lives inside the vacant map storage unit. The unit's walls and
## door belong to HOOD. This script only furnishes the shop and its interactions.
const DEPOT_AT := Vector3(-25.7, 0.1, 23.7)
const TIERS := ["toaster", "cart", "arcade", "fridge", "hottub", "silo"]
const PROP_ROOT := "res://scenes/props/"
var _ctx
var _world: Node
var _root: Node3D
var _owned_root: Node3D
var _fans: Array[Node3D] = []
var _lamps: Array[MeshInstance3D] = []
var _phase := 0.0
const Rigs := preload("rigs.gd")

func build(world: Node, ctx) -> void:
	_world = world
	_ctx = ctx
	if is_inside_tree(): global_position = DEPOT_AT
	else: position = DEPOT_AT
	_root = Node3D.new()
	_root.name = "BitcornDepotFurnishing"
	add_child(_root)
	_build_lighting()
	_build_street_sign()
	_build_counter()
	_build_displays()
	_build_cage()
	_build_silo()
	_refresh_owned()
	set_process(true)
	_add_map_marker()
	call_deferred("_open_storage_door")

func _process(delta: float) -> void:
	_phase += delta
	for fan: Node3D in _fans:
		if is_instance_valid(fan): fan.rotation.z = _phase * 9.0
	for i in _lamps.size():
		var lamp := _lamps[i]
		if is_instance_valid(lamp):
			var mat := lamp.material_override as StandardMaterial3D
			if mat != null: mat.emission_energy_multiplier = 1.0 if fmod(_phase * 4.0 + i, 2.0) < 1.35 else 0.15

func refresh() -> void:
	_refresh_owned()

func _refresh_owned() -> void:
	if not is_instance_valid(_owned_root) or _ctx == null: return
	for child in _owned_root.get_children(): child.queue_free()
	var rows: Array = _ctx.farm_slots()
	for row: Dictionary in rows:
		var slot := int(row.get("slot", 0))
		var at := Vector3(-1.65 + float(slot % 4) * 1.1, 0.35 + float(slot / 4) * 0.84, 3.35)
		_build_rig(String(row.get("id", "toaster")), at, slot, _owned_root, bool(row.get("broken", false)))

func _build_street_sign() -> void:
	var sign := Node3D.new()
	sign.position = Vector3(-3.84, 3.38, -0.016)
	sign.rotation.y = -PI / 2.0
	_root.add_child(sign)
	Rigs.box(sign, Vector3(4.95, 0.98, 0.26), Vector3.ZERO, "303332")
	Rigs.box(sign, Vector3(4.83, 0.87, 0.04), Vector3(0, 0, 0.14), "10332d")
	for side in [-1, 1]:
		Rigs.box(sign, Vector3(4.8, 0.027, 0.03), Vector3(0, side * 0.40, 0.17), "ffae29", 0.7)
		for x in [-2.35, 2.35]:
			Rigs.box(sign, Vector3(0.044, 0.044, 0.032), Vector3(x, side * 0.31, 0.17), "a79973")
	Rigs.letters(sign, "BITCORN", Vector3(-0.94, 0, 0.2), Vector2(2.64, 0.58), "ffb822")
	Rigs.letters(sign, "DEPOT", Vector3(1.42, 0, 0.2), Vector2(1.71, 0.58), "fff0af")
	for x in [-1.3, 1.3]:
		Rigs.box(sign, Vector3(0.60, 0.064, 0.16), Vector3(x, -0.52, 0), "ffad45", 2.0)
	_warm_light(Vector3(-3.95, 2.52, 0), 3.5, 2.0)
	_warm_light(Vector3(-2.45, 2.1, 0), 4.0, 1.6)

func _warm_light(at: Vector3, radius: float, energy: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color("ffb25e")
	light.light_energy = energy
	light.omni_range = radius
	_root.add_child(light)

func _build_lighting() -> void:
	for at in [Vector3(-1.7, 2.9, -2.0), Vector3(1.8, 2.8, 2.7), Vector3(-1.5, 2.7, 5.4)]:
		var light := OmniLight3D.new()
		light.position = at
		light.light_color = Color("ffd79a")
		light.light_energy = 2.1
		light.omni_range = 6.0
		_root.add_child(light)
	var strip := MeshInstance3D.new()
	var mesh := BoxMesh.new(); mesh.size = Vector3(3.5, 0.06, 0.18)
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color("ffd98b"); mat.emission_enabled = true; mat.emission = Color("ff9e3d"); mat.emission_energy_multiplier = 2.0
	mesh.material = mat; strip.mesh = mesh; strip.position = Vector3(0, 3.45, 0.0); _root.add_child(strip)

func _build_counter() -> void:
	_box(Vector3(4.65, 1.05, 0.78), Vector3(0, 0.64, -1.65), Color("69472e"), true)
	_box(Vector3(4.7, 0.08, 0.86), Vector3(0, 1.19, -1.65), Color("c68d4d"), false)
	_prop("cash_register.tscn", Vector3(-0.95, 1.25, -1.7), 0.75, PI)
	_prop_path("res://assets/Furniture/OFFICE/computers/computer_monitor.glb", Vector3(-0.2, 1.55, -1.65), 0.38, PI)
	_prop_path("res://assets/Furniture/OFFICE/computers/computer_tower.glb", Vector3(0.42, 1.3, -1.55), 0.32, 0.0)
	_build_kev(Vector3(1.15, 0.0, -1.3))
	_label("KERNEL KEV", Vector3(1.15, 2.18, -1.28), 46, Color("fff0c4"))

func _build_kev(at: Vector3) -> void:
	if not ResourceLoader.exists("res://assets/Characters/BaseCharacterPSX.glb"): return
	var packed := load("res://assets/Characters/BaseCharacterPSX.glb") as PackedScene
	if packed == null: return
	var kev := packed.instantiate() as Node3D
	if kev == null: return
	kev.name = "KernelKev"
	kev.position = at
	kev.rotation.y = PI
	kev.scale = Vector3.ONE * 0.92
	_root.add_child(kev)

func _build_displays() -> void:
	var positions := [Vector3(-1.8, 0.2, -3.4), Vector3(-0.6, 0.2, -3.4), Vector3(0.6, 0.2, -3.4), Vector3(-1.8, 1.42, -3.4), Vector3(-0.6, 1.42, -3.4), Vector3(0.6, 1.42, -3.4)]
	for i in TIERS.size():
		var at: Vector3 = positions[i]
		_box(Vector3(0.98, 0.09, 0.82), at, Color("504035"), false)
		_build_rig(TIERS[i], at + Vector3(0, 0.42, 0), i)
		var tier := _tier(TIERS[i])
		_label(String(tier.get("name", TIERS[i])), at + Vector3(0, 0.85, -0.44), 10, Color("f7e7bd"), PI)
		_label("$%d / %d GH/s" % [int(tier.get("price", 0)), int(tier.get("hash", 0))], at + Vector3(0, 0.68, -0.44), 9, Color("ffcf59"), PI)
		_add_buy(at + Vector3(0, 0.42, 0), TIERS[i])

func _build_cage() -> void:
	_box(Vector3(4.5, 0.12, 4.9), Vector3(0, 0.08, 3.05), Color("24272b"), true)
	for x in [-2.15, -1.43, -0.71, 0.0, 0.71, 1.43, 2.15]:
		_cage_bar(Vector3(x, 1.55, 0.65)); _cage_bar(Vector3(x, 1.55, 5.45))
	for z in [0.65, 1.85, 3.05, 4.25, 5.45]:
		_cage_bar(Vector3(-2.15, 1.55, z)); _cage_bar(Vector3(2.15, 1.55, z))
	_label("ACTIVE CAGE  /  12 SLOTS", Vector3(0, 3.0, 5.32), 13, Color("ffdf67"), PI)
	_owned_root = Node3D.new(); _owned_root.name = "OwnedRigs"; _root.add_child(_owned_root)

func _build_silo() -> void:
	var at := Vector3(1.55, 0.8, 6.2)
	_prop("money_printer_rack_medium.tscn", at, 0.8, 0.0)
	_box(Vector3(1.05, 0.06, 0.78), at + Vector3(0, -0.7, 0), Color("4d3a2e"), false)
	_label("CORN SILO", at + Vector3(0, 1.05, -0.25), 12, Color("ffcf59"), PI)
	_label("COLLECT", at + Vector3(0, 0.82, -0.25), 9, Color("a9e9cb"), PI)
	var area := _interactable("Corn Silo", "Collect", at, 2.8)
	if area.has_signal("interacted"): area.connect("interacted", func(_player):
		var result: Dictionary = _ctx.farm_collect()
		if is_instance_valid(_ctx.hood): _ctx.hood.ui.toast("Collected %.4f BCRST." % float(result.get("coin", 0.0)) if result.get("ok", false) else String(result.get("error", "The silo is empty.")), 1 if result.get("ok", false) else 2, 3.0))

func _build_rig(id: String, at: Vector3, index: int, parent: Node3D = null, broken := false) -> void:
	var holder := parent if parent != null else _root
	var rig := Node3D.new(); rig.position = at; rig.name = "Rig_" + id; holder.add_child(rig)
	var colors: Array[Color] = [Color("d16b37"), Color("8095a1"), Color("b25cce"), Color("d7edf0"), Color("3d9d8b"), Color("c5a14c")]
	var color: Color = colors[index % 6]
	var scene_name: String = String({"cart":"shopping_cart.tscn", "fridge":"fridge.tscn", "arcade":"store_computer.tscn"}.get(id, ""))
	if not String(scene_name).is_empty():
		_prop_to(rig, String(scene_name), Vector3.ZERO, 0.42 if id == "cart" else 0.55, PI if id == "cart" else 0.0)
	else:
		var body := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = Vector3(0.62, 0.52, 0.58) if id != "hottub" else Vector3(0.78, 0.45, 0.78); body.mesh = mesh
		var mat := StandardMaterial3D.new(); mat.albedo_color = Color("3b3b3c") if broken else color; mat.roughness = 0.8; mesh.material = mat; rig.add_child(body)
		if id == "silo":
			var cylinder := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.32; cm.bottom_radius = 0.38; cm.height = 0.9; cylinder.mesh = cm; cylinder.position.y = 0.28; cm.material = mat; rig.add_child(cylinder)
	var lamp := MeshInstance3D.new(); var sphere := SphereMesh.new(); sphere.radius = 0.075; sphere.height = 0.15; lamp.mesh = sphere; lamp.position = Vector3(0, 0.42, 0.3)
	var lamp_mat := StandardMaterial3D.new(); lamp_mat.albedo_color = Color("6d2525") if broken else Color("6aff9a"); lamp_mat.emission_enabled = true; lamp_mat.emission = Color("b23838") if broken else Color("24d96b"); lamp_mat.emission_energy_multiplier = 1.2; sphere.material = lamp_mat; rig.add_child(lamp); _lamps.append(lamp)
	if broken: _add_smoke(rig)
	if not broken:
		var fan := MeshInstance3D.new(); var fm := BoxMesh.new(); fm.size = Vector3(0.46, 0.035, 0.08); fan.mesh = fm; fan.position = Vector3(0, 0.34, -0.32); fm.material = _mat(Color("2a3034")); rig.add_child(fan); _fans.append(fan)

func _add_smoke(parent: Node3D) -> void:
	var smoke := CPUParticles3D.new(); smoke.name = "FaultVapor"; smoke.amount = 14; smoke.lifetime = 1.8; smoke.one_shot = false; smoke.position = Vector3(0, 0.58, 0); smoke.direction = Vector3(0, 1, 0); smoke.spread = 25.0; smoke.gravity = Vector3(0, 0.25, 0); smoke.color = Color(0.34, 0.34, 0.36, 0.42); smoke.scale_amount_min = 0.04; smoke.scale_amount_max = 0.13; parent.add_child(smoke)

func _add_buy(at: Vector3, tier_id: String) -> void:
	var area := _interactable(String(_tier(tier_id).get("name", tier_id)), "Buy", at, 2.1)
	if area.get_script() != null:
		area.set("prompt_provider", func(_player):
			var tier := _tier(tier_id)
			return "Buy %s  $%d" % [String(tier.get("name", tier_id)), int(tier.get("price", 0))])
	if area.has_signal("interacted"): area.connect("interacted", func(_player):
		var result: Dictionary = _ctx.buy_farmer(tier_id)
		if result.get("ok", false): refresh()
		if is_instance_valid(_ctx.hood): _ctx.hood.ui.toast("Rig installed in the cage." if result.get("ok", false) else String(result.get("error", "Purchase failed.")), 1 if result.get("ok", false) else 2, 3.0))

func _interactable(name: String, verb: String, at: Vector3, distance: float) -> Area3D:
	var area := Area3D.new(); area.name = name.replace(" ", "")
	var interact_script := load("res://scripts/gameplay/interactable.gd") as Script if ResourceLoader.exists("res://scripts/gameplay/interactable.gd") else null
	if interact_script == null:
		_root.add_child(area)
		return area
	area.set_script(interact_script); area.display_name = name; area.verb = verb; area.max_distance = distance; area.interact_priority = 8; area.position = at; area.collision_layer = 8; area.collision_mask = 0
	var shape := CollisionShape3D.new(); var box := BoxShape3D.new(); box.size = Vector3(0.95, 1.1, 0.95); shape.shape = box; area.add_child(shape); _root.add_child(area); return area

func _add_map_marker() -> void:
	var map_script := load("res://scripts/ui/map_window.gd") if ResourceLoader.exists("res://scripts/ui/map_window.gd") else null
	if map_script != null and map_script.has_method("set_marker"): map_script.call("set_marker", global_position + Vector3(0, 0.1, -4.5))

func _open_storage_door() -> void:
	# Several shops have a StorageDoor. Only use this unit's normal swing
	# action, once per world. Players remain free to close and reopen it.
	var door := _world.get_node_or_null("City/Interiors/storage_unit/Shell/StorageDoor")
	if door == null or not door.has_method("server_toggle_open") or door.get("locked"):
		return
	if not door.is_multiplayer_authority():
		return
	door.set("auto_close", false)
	if not door.get("is_open"):
		door.call("server_toggle_open", self)

func _prop(file_name: String, at: Vector3, scale_factor: float, yaw: float) -> Node3D:
	return _prop_to(_root, file_name, at, scale_factor, yaw)
func _prop_to(parent: Node3D, file_name: String, at: Vector3, scale_factor: float, yaw: float) -> Node3D:
	return _prop_path_to(parent, PROP_ROOT + file_name, at, scale_factor, yaw)
func _prop_path(path: String, at: Vector3, scale_factor: float, yaw: float) -> Node3D:
	return _prop_path_to(_root, path, at, scale_factor, yaw)
func _prop_path_to(parent: Node3D, path: String, at: Vector3, scale_factor: float, yaw: float) -> Node3D:
	if not ResourceLoader.exists(path): return null
	var packed := load(path) as PackedScene
	if packed == null: return null
	var node := packed.instantiate() as Node3D
	if node == null: return null
	node.position = at; node.rotation.y = yaw; node.scale = Vector3.ONE * scale_factor; parent.add_child(node); return node

func _tier(id: String) -> Dictionary:
	if _ctx != null:
		for tier: Dictionary in _ctx.farm_rigs():
			if String(tier.get("id", "")) == id: return tier
	return {"id":id, "name":id.capitalize(), "price":0, "hash":0}

func _cage_bar(at: Vector3) -> void: _box(Vector3(0.045, 2.8, 0.045), at, Color("a9b2b5"), false)
func _mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new(); mat.albedo_color = color; mat.roughness = 0.8; return mat
func _label(text: String, at: Vector3, size: int, color: Color, yaw := 0.0) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.modulate = color
	label.outline_size = 4
	label.outline_modulate = Color("101419")
	label.double_sided = false
	label.pixel_size = 0.002
	label.position = at
	label.rotation.y = yaw
	_root.add_child(label)

func _box(size: Vector3, at: Vector3, color: Color, solid: bool) -> void:
	var node: Node3D = StaticBody3D.new() if solid else MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size; mesh.material = _mat(color); var visual := MeshInstance3D.new(); visual.mesh = mesh; node.add_child(visual); node.position = at; _root.add_child(node)
	if solid:
		var shape := CollisionShape3D.new(); var bounds := BoxShape3D.new(); bounds.size = size; shape.shape = bounds; node.add_child(shape)
