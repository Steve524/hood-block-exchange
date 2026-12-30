extends Node3D

## Bitcorn Depot lives inside the vacant map storage unit. The unit's walls and
## door belong to HOOD. This script only furnishes the shop and its interactions.
const DEPOT_AT := Vector3(-25.7, 0.1, 23.7)
const Cage := preload("cage.gd")
const Rigs := preload("rigs.gd")
const PROP_ROOT := "res://scenes/props/"
var _ctx
var _world: Node
var _root: Node3D
var _cage: Cage
var _kev: Node3D
var _line_index := 0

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
	refresh()
	call_deferred("_open_storage_door")

func refresh() -> void:
	if _ctx != null:
		_cage.refresh(_ctx.farm_slots())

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
	_warm_light(Vector3(0.35, 2.64, -0.93), 4.8, 1.4)
	Rigs.box(_root, Vector3(3.5, 0.06, 0.18), Vector3(0, 3.45, 0), "ffd98b", 1.5)

func _build_counter() -> void:
	# Leave a full standing bay behind the register and a space for the hopper.
	var counter := StaticBody3D.new()
	counter.position = Vector3(0.6, 0.5, -1.57)
	_root.add_child(counter)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(3.38, 1.0, 0.66)
	counter.add_child(shape)
	Rigs.box(counter, shape.shape.size, Vector3.ZERO, "573625")
	for i in 14:
		Rigs.box(counter, Vector3(0.23, 0.84, 0.04), Vector3(-1.56 + i * 0.24, 0, 0.34), ["91603a", "815335", "754830"][i % 3])
	Rigs.box(counter, Vector3(3.42, 0.11, 0.74), Vector3(0, -0.435, 0), Rigs.INK)
	Rigs.box(counter, Vector3(3.47, 0.09, 0.79), Vector3(0, 0.48, 0), "bd8b56")
	Rigs.box(counter, Vector3(1.06, 0.24, 0.056), Vector3(-0.09, 0.25, 0.394), Rigs.INK)
	Rigs.letters(counter, "KERNEL KEV", Vector3(-0.09, 0.25, 0.435), Vector2(0.91, 0.12), "ffce60")
	_prop("cash_register.tscn", Vector3(-0.62, 1.025, -1.55), 0.87, PI)
	_prop_path("res://assets/Furniture/OFFICE/computers/computer_monitor.glb", Vector3(1.47, 1.025, -1.6), 0.78, PI)
	_prop_path("res://assets/Furniture/OFFICE/computers/computer_tower.glb", Vector3(1.97, 1.025, -1.6), 0.76, 0.0)
	_build_kev()

func _build_kev() -> void:
	const VISUAL := "res://scripts/characters/character_visual.gd"
	if not ResourceLoader.exists(VISUAL):
		return
	_kev = load(VISUAL).new()
	_kev.name = "KernelKev"
	_kev.position = Vector3(0.51, 0, -2.24)
	_kev.rotation.y = PI
	_root.add_child(_kev)
	var clothes = load("res://scripts/props/clothing_catalog.gd")
	_kev.set_worn_pieces(clothes.worn_pieces("hat:baseball_cap,body:flannel_green,pants:jeans_dark,gloves:work_gloves"))
	var bubble = load("res://scripts/npc/dialogue_bubble.gd").new()
	bubble.position.y = 1.99
	bubble.text_size = 37
	bubble.max_width = 560.0
	_kev.add_child(bubble)
	var talk := _interactable("Kernel Kev", "Talk", Vector3(0.51, 1.44, -1.76), 2.85)
	talk.interacted.connect(func(_player):
		bubble.say(_next_line()))

func _process(delta: float) -> void:
	if not is_instance_valid(_kev):
		return
	var customer := _ctx.hood.player() as Node3D
	var yaw := PI
	if is_instance_valid(customer):
		var offset := customer.global_position - _kev.global_position
		if offset.length() < 4.2 and offset.z > 0:
			yaw += atan2(offset.x, offset.z)
	_kev.rotation.y = lerp_angle(_kev.rotation.y, yaw, 1.0 - exp(-delta * 4.0))

func _next_line() -> String:
	var lines := [
		_ctx.hood.t("Electricity? Never seen one. Seen plenty of corn."),
		_ctx.hood.t("Keep it down. The meter reads lips."),
		_ctx.hood.t("Grew that first kernel in a two-slot toaster."),
		_ctx.hood.t("Power company sent a man. I sold him a fridge."),
		_ctx.hood.t("See those fans? Hand pollination."),
		_ctx.hood.t("They call it a grid so you forget it's a field."),
		_ctx.hood.t("My crop came in overnight. No rain. No witnesses."),
		_ctx.hood.t("That hum is the corn thinking."),
		_ctx.hood.t("I know a scarecrow when I see a utility pole."),
		_ctx.hood.t("Every ear in here reports to me."),
	]
	var line := String(lines[_line_index])
	_line_index = (_line_index + 1) % lines.size()
	return line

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
	_cage = Cage.new()
	_cage.position = Vector3(0, 0, 1.48)
	_root.add_child(_cage)
	_cage.build()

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
