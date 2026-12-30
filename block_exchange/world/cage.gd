extends Node3D

const Rigs := preload("rigs.gd")
const WIDTH := 4.44
const BAY := WIDTH / 6.0
const IRON := "384044"
const RUST := "84502e"
const ZINC := "83908b"
const AMBER := "ffae20"
# Each bay has 70 cm of width, 1.21 m of height and 92 cm of depth.
const FIT := {"toaster": 0.85, "cart": 0.66, "arcade": 0.59, "fridge": 0.56, "hottub": 0.48, "silo": 0.45}
var _bays: Array[Node3D] = []
var _rows: Array[Dictionary] = []

func build() -> void:
	name = "OwnedRigs"
	for y in [0.14, 1.46, 2.78]:
		Rigs.box(self, Vector3(WIDTH, 0.102, 1.02), Vector3(0, y, 0), IRON)
		Rigs.box(self, Vector3(WIDTH, 0.021, 0.04), Vector3(0, y + 0.043, -0.52), ZINC)
	Rigs.box(self, Vector3(WIDTH, 2.71, 0.04), Vector3(0, 1.42, 0.49), "242f30")
	for col in 7:
		var x := (col - 3) * BAY
		Rigs.box(self, Vector3(0.053, 2.84, 0.058), Vector3(x, 1.42, 0.45), RUST)
		_post(x, -0.518, 0.058)
		for i in range(1, 3):
			if col < 6:
				_post(x + BAY * i / 3.0, -0.51, 0.014)
	for side in [-1, 1]:
		for i in range(1, 7):
			_post(side * WIDTH / 2, -0.52 + i * 0.17, 0.025)
		for y in [0.42, 1.13, 1.76, 2.45]:
			Rigs.box(self, Vector3(0.025, 0.023, 1.03), Vector3(side * WIDTH / 2, y, 0), ZINC)
	for y in [0.42, 1.13, 1.76, 2.45]:
		Rigs.box(self, Vector3(WIDTH, 0.012, 0.019), Vector3(0, y, -0.515), ZINC)
	for i in 12:
		var bay := Node3D.new()
		bay.name = "Bay%02d" % (i + 1)
		bay.position = Vector3((i % 6 - 2.5) * BAY, 1.516 if i < 6 else 0.196, 0)
		bay.rotation.y = PI
		add_child(bay)
		_bays.append(bay)
		var plate := Vector3(bay.position.x, bay.position.y - 0.074, -0.559)
		Rigs.box(self, Vector3(0.22, 0.104, 0.02), plate, "131c1d")
		var number := Label3D.new()
		number.text = "%02d" % (i + 1)
		number.font_size = 46
		number.pixel_size = 0.002
		number.modulate = Color("dfbf7d")
		number.double_sided = false
		number.rotation.y = PI
		number.position = plate + Vector3(0, 0, -0.016)
		add_child(number)
	_gate()
	Rigs.box(self, Vector3(2.05, 0.38, 0.11), Vector3(0, 2.85, -0.57), IRON)
	for y in [2.69, 3.01]:
		Rigs.box(self, Vector3(1.98, 0.018, 0.025), Vector3(0, y, -0.628), AMBER, 0.6)
	var sign := Node3D.new()
	sign.rotation.y = PI
	add_child(sign)
	Rigs.letters(sign, "YOUR RIGS", Vector3(0, 2.85, 0.64), Vector2(1.74, 0.206), "ffd865")
	for y in [1.36, 2.68]:
		Rigs.box(self, Vector3(WIDTH - 0.1, 0.02, 0.065), Vector3(0, y, -0.36), "ffdfad", 1.4)
		for x in [-1.35, 1.35]:
			var light := OmniLight3D.new()
			light.position = Vector3(x, y - 0.08, -0.34)
			light.light_color = Color("ffefcc")
			light.omni_range = 1.69
			light.light_energy = 0.62
			add_child(light)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(WIDTH, 2.84, 1.07)
	shape.position.y = 1.42
	body.add_child(shape)
	add_child(body)
	Rigs.Batch.merge(self)

func _post(x: float, z: float, width: float) -> void:
	Rigs.box(self, Vector3(width, 2.82, width), Vector3(x, 1.41, z), ZINC if width < 0.04 else IRON)

func _gate() -> void:
	for x in [-BAY, BAY]:
		_post(x, -0.57, 0.071)
	for y in [0.026, 2.64]:
		Rigs.box(self, Vector3(1.54, 0.05, 0.075), Vector3(0, y, -0.57), RUST)
	for y in [0.3, 2.36]:
		Rigs.box(self, Vector3(0.18, 0.16, 0.056), Vector3(BAY, y, -0.636), ZINC)
		Rigs.box(self, Vector3(0.05, 0.2, 0.06), Vector3(BAY, y, -0.664), RUST)
	Rigs.box(self, Vector3(0.39, 0.086, 0.054), Vector3(-BAY, 1.42, -0.632), ZINC)
	for x in [-0.808, -0.672]:
		Rigs.box(self, Vector3(0.032, 0.147, 0.04), Vector3(x, 1.38, -0.674), "c7cbc3")
	Rigs.box(self, Vector3(0.164, 0.032, 0.04), Vector3(-BAY, 1.46, -0.674), "c7cbc3")
	Rigs.box(self, Vector3(0.237, 0.186, 0.089), Vector3(-BAY, 1.27, -0.68), AMBER, 0.22)
	Rigs.box(self, Vector3(0.041, 0.077, 0.014), Vector3(-BAY, 1.27, -0.732), "302b21")

func refresh(rows: Array) -> void:
	# Account switches and network updates may repeat an identical snapshot.
	for i in _bays.size():
		var row: Dictionary = rows[i] if i < rows.size() else {}
		if i < _rows.size() and _rows[i] == row:
			continue
		var bay := _bays[i]
		for child in bay.get_children():
			# Detach per-instance overrides before retiring an imported mesh.
			# Otherwise the renderer retains the freed cart's material RID.
			for part in child.find_children("*", "MeshInstance3D", true, false):
				if part.material_override != null:
					part.material_override = null
			bay.remove_child(child)
			child.queue_free()
		if row.is_empty():
			continue
		var id := String(row.id)
		var model := Rigs.build(id, bool(row.broken))
		model.scale *= float(FIT.get(id, 0.45))
		if id == "fridge":
			model.position.z = -0.21
		bay.add_child(model)
		if row.broken:
			for x in [-0.17, 0.17]:
				Rigs.box(bay, Vector3(0.078, 0.048, 0.028), Vector3(x, -0.074, 0.558), "ff421e", 1.8)
	_rows.assign(rows)
