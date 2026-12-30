extends Node3D

## Standalone shipping-container storefront. The chosen lot is the paved open pad
## west of downtown hardware, clear of the road, doors and Southbank's bounds.
const LOT := Vector3(-18.0, 0.15, 42.0)
const TIERS := ["toaster", "cart", "arcade", "fridge", "hottub", "silo"]
var _ctx
var _root: Node3D

func build(_world: Node, ctx) -> void:
	_ctx = ctx
	global_position = LOT
	_root = Node3D.new(); _root.name = "DepotStorefront"; add_child(_root)
	_box(Vector3(10, 0.25, 7), Vector3(0, 0, 0), Color("363b42"), true)
	_box(Vector3(10, 4.5, 0.25), Vector3(0, 2.25, 3.5), Color("26313b"), true)
	_box(Vector3(0.25, 4.5, 7), Vector3(-5, 2.25, 0), Color("26313b"), true)
	_box(Vector3(0.25, 4.5, 7), Vector3(5, 2.25, 0), Color("26313b"), true)
	_box(Vector3(10, 0.25, 7), Vector3(0, 4.5, 0), Color("1a232a"), true)
	_box(Vector3(8.4, 2.8, 0.18), Vector3(0, 1.55, -3.5), Color("152028"), true)
	_box(Vector3(7.2, 2.1, 0.12), Vector3(0, 1.45, -3.62), Color("1b252b"), false)
	_label("BITCORN DEPOT", Vector3(0, 4.1, -3.72), 30, Color("ffd34e"))
	_label("KERNEL KEV  /  ASK ABOUT ELECTRICITY", Vector3(0, 2.8, -3.72), 12, Color("d2e8ff"))
	_box(Vector3(7.8, 1.0, 0.7), Vector3(0, 1.05, -1.9), Color("714d31"), true)
	_label("KERNEL KEV", Vector3(0, 2.1, -1.95), 14, Color("fff0c4"))
	_build_npc(Vector3(0, 0.0, -2.3))
	_build_cage()
	_build_displays()
	_add_entry()
	if is_instance_valid(_ctx.hood) and _ctx.hood.has_method("t"):
		_ctx.hood.ui.toast(_ctx.hood.t("BITCORN DEPOT is open."), 0, 2.0)
	var map_window: Variant = _ctx.hood.get_autoload("MapWindow") if is_instance_valid(_ctx.hood) and _ctx.hood.has_method("get_autoload") else null
	if map_window != null and map_window.has_method("set_marker"): map_window.set_marker(global_position)

func _build_cage() -> void:
	_box(Vector3(4.0, 2.4, 2.2), Vector3(2.5, 1.3, 0.9), Color("25282b"), true)
	for x in [-1.7, -0.85, 0.0, 0.85, 1.7]:
		for z in [0.0, 1.8]: _cage_bar(Vector3(2.5 + x, 1.3, 0.9 + z))
	for x in range(3):
		for z in range(4):
			var marker := MeshInstance3D.new(); var mesh := CylinderMesh.new(); mesh.top_radius=0.08; mesh.bottom_radius=0.08; mesh.height=0.16; marker.mesh=mesh; marker.position=Vector3(1.55 + x*0.8, 0.22, 0.2 + z*0.42); var mat:=StandardMaterial3D.new(); mat.albedo_color=Color("6aff9a"); mat.emission_enabled=true; mat.emission=Color("1d9b45"); mesh.material=mat; _root.add_child(marker)
	_label("YOUR CAGE  /  12 SLOTS", Vector3(2.5, 2.75, 0.9), 12, Color("ffdf67"))

func _build_displays() -> void:
	for i in TIERS.size():
		var x := -4.0 + float(i % 3) * 1.55; var z := -0.4 + float(i / 3) * 1.55
		_box(Vector3(1.25, 0.12, 1.15), Vector3(x, 0.15, z), Color("50433a"), true)
		var rig := MeshInstance3D.new(); var mesh:=BoxMesh.new(); mesh.size=Vector3(0.65,0.55,0.65); rig.mesh=mesh; rig.position=Vector3(x,0.52,z); var mat:=StandardMaterial3D.new(); mat.albedo_color=[Color("d16b37"),Color("8095a1"),Color("b25cce"),Color("d7edf0"),Color("3d9d8b"),Color("c5a14c")][i]; mesh.material=mat; _root.add_child(rig)
		_label(TIERS[i].to_upper(), Vector3(x, 0.95, z-0.45), 9, Color("f4e7c6"))
		_add_buy(Vector3(x, 0.25, z), TIERS[i])

func _add_entry() -> void:
	var area := _interactable("Bitcorn Depot", "Enter", Vector3(0, 1.0, -4.0), 4.0)
	area.interacted.connect(func(_player): _ctx.open_depot())

func _add_buy(at: Vector3, tier_id: String) -> void:
	var area := _interactable(tier_id.capitalize()+" Rig", "Buy", at + Vector3(0, 0.5, 0), 2.2)
	area.prompt_provider = func(_p):
		var row := {}; for item in _ctx.farm_rigs():
			if String(item.id) == tier_id: row = item; break
		return "E  Buy %s  $%d" % [String(row.get("name", tier_id)), int(row.get("cost", 0))]
	area.interacted.connect(func(_player):
		var result: Dictionary = _ctx.buy_farmer(tier_id)
		if is_instance_valid(_ctx.hood): _ctx.hood.ui.toast(String(result.get("error", "Rig installed.")) if not result.get("ok", false) else "Rig installed in the cage.", 1 if result.get("ok", false) else 2, 3.0))

func _interactable(name: String, verb: String, at: Vector3, distance: float) -> Area3D:
	var area:=Area3D.new(); area.name=name.replace(" ",""); area.set_script(load("res://scripts/gameplay/interactable.gd")); area.display_name=name; area.verb=verb; area.max_distance=distance; area.interact_priority=8; area.position=at; area.collision_layer=8; area.collision_mask=0; var shape:=CollisionShape3D.new(); var box:=BoxShape3D.new(); box.size=Vector3(1.2,1.4,1.2); shape.shape=box; area.add_child(shape); _root.add_child(area); return area
func _build_npc(at: Vector3) -> void:
	var body:=MeshInstance3D.new(); var mesh:=CapsuleMesh.new(); mesh.radius=0.3; mesh.height=1.5; body.mesh=mesh; body.position=at+Vector3(0,0.9,0); var mat:=StandardMaterial3D.new(); mat.albedo_color=Color("e8a23d"); mesh.material=mat; _root.add_child(body)
func _cage_bar(at: Vector3) -> void: _box(Vector3(0.06,2.5,0.06), at, Color("9ba6aa"), false)
func _label(text: String, at: Vector3, size: int, color: Color) -> void:
	var label:=Label3D.new(); label.text=text; label.font_size=size; label.modulate=color; label.outline_size=4; label.outline_modulate=Color("101419"); label.billboard=BaseMaterial3D.BILLBOARD_ENABLED; label.pixel_size=0.002; label.position=at; _root.add_child(label)
func _box(size: Vector3, at: Vector3, color: Color, solid: bool) -> void:
	var node: Node3D = StaticBody3D.new() if solid else MeshInstance3D.new(); var mesh:=BoxMesh.new(); mesh.size=size; var mat:=StandardMaterial3D.new(); mat.albedo_color=color; mesh.material=mat; var visual:=MeshInstance3D.new(); visual.mesh=mesh; node.add_child(visual); node.position=at; _root.add_child(node); if solid: var shape:=CollisionShape3D.new(); var bounds:=BoxShape3D.new(); bounds.size=size; shape.shape=bounds; node.add_child(shape)



