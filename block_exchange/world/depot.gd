extends Node3D

## Bitcorn Depot lives inside the vacant map storage unit. The unit's walls and
## door belong to HOOD. This script only furnishes the shop and its interactions.
const DEPOT_AT := Vector3(-25.7, 0.1, 23.7)
const Rigs := preload("rigs.gd")
const PROP_ROOT := "res://scenes/props/"
var _ctx
var _world: Node
var _root: Node3D
var _owned_root: Node3D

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
	_add_map_marker()
	call_deferred("_open_storage_door")

func refresh() -> void:
	_refresh_owned()

func _refresh_owned() -> void:
	if not is_instance_valid(_owned_root) or _ctx == null: return
	for child in _owned_root.get_children(): child.queue_free()
	var rows: Array = _ctx.farm_slots()
	for row: Dictionary in rows:
		var slot := int(row.get("slot", 0))
		var at := Vector3(-1.65 + float(slot % 4) * 1.1, 0.35 + float(slot / 4) * 0.84, 3.35)
		var rig := Rigs.build(String(row.get("id", "toaster")), bool(row.get("broken", false)))
		rig.position = at
		_owned_root.add_child(rig)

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
	# The west entrance looks down +X. Keep a clear aisle to the back row.
	_display("toaster", Vector3(-2.88, 0, 1.61), PI, 0.4, 1.54)
	_display("cart", Vector3(3.0, 0, -1.23), 0, 0.40, 1.49)
	_display("arcade", Vector3(5.19, 0, -0.05), -PI / 2, 0.52, 2.0)
	_display("fridge", Vector3(5.33, 0, 1.53), -PI / 2, 0.65, 1.87)
	_display("hottub", Vector3(3.18, 0, 1.76), PI, 0.76, 1.18)
	_display("silo", Vector3(5.37, 0, -1.32), -1.29, 0.63, 2.52)
	_warm_light(Vector3(3.9, 2.7, -0.86), 5.0, 1.1)
	_warm_light(Vector3(3.95, 2.7, 1.15), 4.5, 0.8)

func _display(id: String, at: Vector3, yaw: float, depth: float, height: float) -> void:
	var stand := Node3D.new()
	stand.name = "Display_" + id
	stand.position = at
	stand.rotation.y = yaw
	_root.add_child(stand)
	var rig := Rigs.build(id, false)
	stand.add_child(rig)
	if id == "toaster":
		for x in [-0.45, 0.45]:
			for z in [-0.26, 0.26]:
				Rigs.box(stand, Vector3(0.076, 0.84, 0.076), Vector3(x, 0.42, z), "394747")
		Rigs.box(stand, Vector3(0.98, 0.06, 0.59), Vector3(0, 0.15, 0), "394747")
		Rigs.box(stand, Vector3(1.12, 0.104, 0.74), Vector3(0, 0.88, 0), "ab7039")
		rig.position.y = 0.932
	var tag_height := 0.52 if id == "toaster" else 0.18
	if id == "cart":
		tag_height = 0.42
	var tag_x := -0.09 if id == "fridge" else 0.0
	_price_tag(stand, _tier(id), Vector3(tag_x, tag_height, depth))
	# Aiming at the price card should select the same miner as the case.
	var center := Vector3(0, height / 2, 0.08).rotated(Vector3.UP, yaw)
	_add_buy(at + center, id, yaw, Vector3(0.97, height, depth * 2))

func _price_tag(stand: Node3D, tier: Dictionary, at: Vector3) -> void:
	var tag := Node3D.new()
	stand.add_child(tag)
	tag.position = at
	tag.rotation.x = -0.58 if at.y < 0.4 else -0.28
	if tier.id == "cart":
		Rigs.box(stand, Vector3(0.47, 0.056, 0.12), Vector3(0, 0.49, 0.34), "303332")
	else:
		Rigs.box(stand, Vector3(0.06, at.y, 0.05), Vector3(at.x, at.y / 2, at.z - 0.05), "303332")
	Rigs.box(tag, Vector3(0.8, 0.296, 0.044), Vector3.ZERO, "172329")
	Rigs.box(tag, Vector3(0.77, 0.11, 0.01), Vector3(0, 0.078, 0.024), "ffbd39", 0.54)
	var price := "$%d / %d GH/s"
	if _ctx.hood != null:
		price = _ctx.hood.t("$%d / %d GH/s")
	for line in 2:
		var label := Label3D.new()
		label.double_sided = false
		label.font_size = 64
		if ResourceLoader.exists(Rigs.BOLD):
			label.font = load(Rigs.BOLD)
		label.text = tier.name if line == 0 else price % [tier.price, tier.hash]
		label.pixel_size = 0.001
		if label.font:
			var width := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
			label.pixel_size = minf(0.00165, 0.71 / width)
		label.modulate = Color("161612") if line == 0 else Color("fff3ce")
		label.outline_size = 0
		label.position = Vector3(0, 0.078 if line == 0 else -0.063, 0.034)
		tag.add_child(label)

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

func _add_buy(at: Vector3, tier_id: String, yaw: float, size: Vector3) -> void:
	var area := _interactable(String(_tier(tier_id).get("name", tier_id)), "Buy", at, 2.1, size)
	area.rotation.y = yaw
	if area.get_script() != null:
		area.set("prompt_provider", func(_player):
			var tier := _tier(tier_id)
			return "Buy %s  $%d" % [String(tier.get("name", tier_id)), int(tier.get("price", 0))])
	if area.has_signal("interacted"): area.connect("interacted", func(_player):
		var result: Dictionary = _ctx.buy_farmer(tier_id)
		if result.get("ok", false): refresh()
		if is_instance_valid(_ctx.hood): _ctx.hood.ui.toast("Rig installed in the cage." if result.get("ok", false) else String(result.get("error", "Purchase failed.")), 1 if result.get("ok", false) else 2, 3.0))

func _interactable(name: String, verb: String, at: Vector3, distance: float, size := Vector3(0.95, 1.1, 0.95)) -> Area3D:
	var area := Area3D.new()
	area.name = name.replace(" ", "")
	var interact_script := load("res://scripts/gameplay/interactable.gd") as Script if ResourceLoader.exists("res://scripts/gameplay/interactable.gd") else null
	if interact_script == null:
		_root.add_child(area)
		return area
	area.set_script(interact_script)
	area.display_name = name
	area.verb = verb
	area.max_distance = distance
	area.interact_priority = 8
	area.position = at
	area.collision_layer = 8
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	_root.add_child(area)
	return area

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
