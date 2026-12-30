extends Node3D

const LOT := Vector3(-18.0, 0.15, 42.0)
const TIERS := ["toaster", "cart", "arcade", "fridge", "hottub", "silo"]
var _ctx
var _root: Node3D
var _owned_root: Node3D

func build(_world: Node, ctx) -> void:
	_ctx = ctx
	global_position = LOT
	_root = Node3D.new()
	_root.name = "DepotStorefront"
	add_child(_root)
	_build_shell()
	_build_sign()
	_build_counter()
	_build_cage()
	_build_displays()
	_add_collect_silo()
	if is_instance_valid(_ctx.hood) and _ctx.hood.has_method("get_autoload"):
		var map_window: Variant = _ctx.hood.get_autoload("MapWindow")
		if map_window != null and map_window.has_method("set_marker"):
			map_window.set_marker(global_position)
	refresh()

func _build_shell() -> void:
	_box(Vector3(10, 0.25, 7), Vector3(0, 0, 0), Color("363b42"), true)
	_box(Vector3(10, 4.5, 0.25), Vector3(0, 2.25, 3.5), Color("26313b"), true)
	_box(Vector3(0.25, 4.5, 7), Vector3(-5, 2.25, 0), Color("26313b"), true)
	_box(Vector3(0.25, 4.5, 7), Vector3(5, 2.25, 0), Color("26313b"), true)
	_box(Vector3(3.25, 0.35, 0.25), Vector3(-3.35, 0.2, -3.5), Color("26313b"), true)
	_box(Vector3(3.25, 0.35, 0.25), Vector3(3.35, 0.2, -3.5), Color("26313b"), true)
	_box(Vector3(10, 0.25, 7), Vector3(0, 4.5, 0), Color("1a232a"), true)
	_box(Vector3(3.2, 0.25, 0.2), Vector3(0, 3.7, -3.55), Color("c18a3d"), true)
	for x in [-1.5, 1.5]:
		_box(Vector3(0.12, 3.2, 0.12), Vector3(x, 2.0, -3.6), Color("c18a3d"), true)
	_box(Vector3(7.8, 1.0, 0.7), Vector3(0, 1.05, -1.9), Color("714d31"), true)
	_build_npc(Vector3(0, 0.0, -2.35))

func _build_sign() -> void:
	_box(Vector3(8.2, 1.25, 0.22), Vector3(0, 4.0, -3.45), Color("161c22"), true)
	_label("BITCORN DEPOT", Vector3(0, 4.0, -3.59), 30, Color("ffd34e"), false)
	_label("KERNEL KEV", Vector3(0, 2.2, -2.3), 14, Color("fff0c4"), true)

func _build_counter() -> void:
	_box(Vector3(7.8, 1.0, 0.7), Vector3(0, 1.05, -1.9), Color("714d31"), true)
	_box(Vector3(0.55, 0.85, 0.45), Vector3(-2.8, 1.95, -1.95), Color("dbb65f"), true)
	_box(Vector3(0.3, 0.3, 0.3), Vector3(-2.8, 2.45, -1.95), Color("67e8f9"), false)

func _build_cage() -> void:
	_box(Vector3(4.0, 0.16, 2.2), Vector3(2.5, 0.1, 0.9), Color("25282b"), true)
	for x in [-1.7, -0.85, 0.0, 0.85, 1.7]:
		_cage_bar(Vector3(2.5 + x, 1.3, -0.15))
		_cage_bar(Vector3(2.5 + x, 1.3, 1.95))
	for z in [0.0, 0.6, 1.2, 1.8]:
		_cage_bar(Vector3(0.8, 1.3, 0.9 + z))
		_cage_bar(Vector3(4.2, 1.3, 0.9 + z))
	_label("YOUR CAGE / 12 SLOTS", Vector3(2.5, 2.75, 0.9), 12, Color("ffdf67"), true)
	_owned_root = Node3D.new()
	_owned_root.name = "OwnedRigs"
	_root.add_child(_owned_root)

func _build_displays() -> void:
	for i in TIERS.size():
		var x := -4.0 + float(i % 3) * 1.55
		var z := -0.4 + float(i / 3) * 1.55
		_box(Vector3(1.25, 0.12, 1.15), Vector3(x, 0.15, z), Color("50433a"), true)
		_build_rig(TIERS[i], Vector3(x, 0.52, z), i)
		_label(TIERS[i].to_upper(), Vector3(x, 0.95, z - 0.45), 9, Color("f4e7c6"), true)
		_add_buy(Vector3(x, 0.25, z), TIERS[i])

func refresh() -> void:
	if not is_instance_valid(_owned_root):
		return
	for child in _owned_root.get_children():
		child.queue_free()
	for row: Dictionary in _ctx.farm_slots():
		var slot := int(row.slot)
		var x := 1.15 + float(slot % 4) * 0.9
		var z := 0.25 + float(slot / 4) * 0.7
		_build_rig(String(row.id), Vector3(x, 0.55, z), slot, _owned_root, bool(row.broken))

func _build_rig(id: String, at: Vector3, index: int, parent: Node3D = null, broken := false) -> void:
	var holder := parent if parent != null else _root
	var rig := Node3D.new()
	rig.position = at
	rig.name = "Rig_" + id
	holder.add_child(rig)
	var colors: Array[Color] = [Color("d16b37"), Color("8095a1"), Color("b25cce"), Color("d7edf0"), Color("3d9d8b"), Color("c5a14c")]
	var color: Color = colors[index % 6]
	var body: MeshInstance3D = MeshInstance3D.new()
	var mesh: Mesh
	if id == "cart":
		mesh = BoxMesh.new()
		(mesh as BoxMesh).size = Vector3(0.7, 0.35, 0.5)
	elif id == "fridge":
		mesh = BoxMesh.new()
		(mesh as BoxMesh).size = Vector3(0.48, 0.85, 0.48)
	elif id == "arcade":
		mesh = PrismMesh.new()
		(mesh as PrismMesh).size = Vector3(0.5, 0.9, 0.45)
	else:
		mesh = BoxMesh.new()
		(mesh as BoxMesh).size = Vector3(0.55, 0.55, 0.55)
	body.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("4c4c4c") if broken else color
	body.material_override = material
	rig.add_child(body)
	var light := MeshInstance3D.new()
	var lamp := SphereMesh.new()
	lamp.radius = 0.07
	lamp.height = 0.14
	light.mesh = lamp
	light.position = Vector3(0, 0.38, 0.28)
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color("5b1f1f") if broken else Color("6aff9a")
	lamp_mat.emission_enabled = not broken
	lamp_mat.emission = Color("1d9b45")
	lamp.material_override = lamp_mat
	rig.add_child(light)
	if broken:
		_label("SMOKE", Vector3(0, 0.8, 0), 8, Color("8b8b8b"), true, rig)

func _add_entry() -> void:
	return

func _add_buy(at: Vector3, tier_id: String) -> void:
	var area := _interactable(tier_id.capitalize() + " Rig", "Buy", at + Vector3(0, 0.5, 0), 2.2)
	area.prompt_provider = func(_p):
		var row := {}
		for item: Dictionary in _ctx.farm_rigs():
			if String(item.id) == tier_id:
				row = item
				break
		return "E  Buy %s  $%d" % [String(row.get("name", tier_id)), int(row.get("cost", 0))]
	area.interacted.connect(func(_player):
		var result: Dictionary = _ctx.buy_farmer(tier_id)
		if result.get("ok", false):
			refresh()
		if is_instance_valid(_ctx.hood):
			_ctx.hood.ui.toast("Rig installed in the cage." if result.get("ok", false) else String(result.get("error", "Purchase failed.")), 1 if result.get("ok", false) else 2, 3.0))

func _add_collect_silo() -> void:
	var area := _interactable("Corn Silo", "Collect", Vector3(4.3, 0.9, 2.7), 2.8)
	area.interacted.connect(func(_player):
		var result: Dictionary = _ctx.farm_collect()
		if is_instance_valid(_ctx.hood):
			_ctx.hood.ui.toast("Collected %.4f BCRST." % float(result.get("coin", 0.0)) if result.get("ok", false) else String(result.get("error", "The silo is empty.")), 1 if result.get("ok", false) else 2, 3.0))

func _interactable(name: String, verb: String, at: Vector3, distance: float) -> Area3D:
	var area := Area3D.new()
	area.name = name.replace(" ", "")
	area.set_script(load("res://scripts/gameplay/interactable.gd"))
	area.display_name = name
	area.verb = verb
	area.max_distance = distance
	area.interact_priority = 8
	area.position = at
	area.collision_layer = 8
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2, 1.4, 1.2)
	shape.shape = box
	area.add_child(shape)
	_root.add_child(area)
	return area

func _build_npc(at: Vector3) -> void:
	var body := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.3
	mesh.height = 1.5
	body.mesh = mesh
	body.position = at + Vector3(0, 0.9, 0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("e8a23d")
	mesh.material = material
	_root.add_child(body)

func _cage_bar(at: Vector3) -> void:
	_box(Vector3(0.06, 2.5, 0.06), at, Color("9ba6aa"), false)

func _label(text: String, at: Vector3, size: int, color: Color, billboard := false, parent: Node3D = null) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.modulate = color
	label.outline_size = 4
	label.outline_modulate = Color("101419")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED if billboard else BaseMaterial3D.BILLBOARD_DISABLED
	label.pixel_size = 0.002
	label.position = at
	(parent if parent != null else _root).add_child(label)

func _box(size: Vector3, at: Vector3, color: Color, solid: bool) -> void:
	var node: Node3D = StaticBody3D.new() if solid else MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	node.add_child(visual)
	node.position = at
	_root.add_child(node)
	if solid:
		var shape := CollisionShape3D.new()
		var bounds := BoxShape3D.new()
		bounds.size = size
		shape.shape = bounds
		node.add_child(shape)
