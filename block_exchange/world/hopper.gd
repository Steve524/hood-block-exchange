extends Node3D

const Rigs := preload("rigs.gd")
const GREEN := "285949"
const STEEL := "708182"
const INK := "192327"
var _grain: MultiMesh
var _readout: Label3D

func build() -> void:
	name = "CornHopper"
	Rigs.box(self, Vector3(1.03, 0.15, 0.79), Vector3(0, 0.075, 0), INK)
	Rigs.box(self, Vector3(0.94, 1.79, 0.69), Vector3(0, 1.015, 0), GREEN)
	Rigs.box(self, Vector3(0.87, 1, 0.08), Vector3(0, 1.37, 0.349), INK)
	Rigs.box(self, Vector3(1.04, 0.246, 0.79), Vector3(0, 2, 0), INK)
	Rigs.letters(self, "COLLECT", Vector3(0, 2, 0.421), Vector2(0.807, 0.138), "ffdf79")
	for x in [-0.448, 0.448]:
		Rigs.box(self, Vector3(0.053, 1.12, 0.147), Vector3(x, 1.35, 0.39), STEEL)
	for y in [0.858, 1.86]:
		Rigs.box(self, Vector3(0.94, 0.062, 0.148), Vector3(0, y, 0.39), STEEL)
	for i in 9:
		var size := 0.105 if i % 2 == 0 else 0.06
		Rigs.box(self, Vector3(size, 0.012, 0.014), Vector3(0.416 - size / 2, 0.946 + i * 0.104, 0.475), "fff3c5", 0.65)
	_window()
	var funnel := CylinderMesh.new()
	funnel.top_radius = 0.42
	funnel.bottom_radius = 0.12
	funnel.height = 0.34
	funnel.radial_segments = 10
	var spout := Rigs._part(self, funnel, Vector3(0, 0.662, 0.401), STEEL, 0)
	spout.scale.z = 0.39
	Rigs.box(self, Vector3(0.28, 0.093, 0.28), Vector3(0, 0.494, 0.452), INK)
	Rigs.box(self, Vector3(0.55, 0.051, 0.27), Vector3(0, 0.215, 0.46), STEEL)
	for x in [-0.268, 0.268]:
		Rigs.box(self, Vector3(0.037, 0.131, 0.27), Vector3(x, 0.255, 0.46), STEEL)
	Rigs.box(self, Vector3(0.71, 0.122, 0.04), Vector3(0, 0.236, 0.612), INK)
	_readout = Label3D.new()
	_readout.font_size = 48
	_readout.pixel_size = 0.0016
	_readout.double_sided = false
	_readout.modulate = Color("86ffd8")
	_readout.position = Vector3(0, 0.236, 0.642)
	add_child(_readout)
	Rigs.Batch.merge(self)

func _window() -> void:
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.42, 0.83, 0.93, 0.17)
	glass.roughness = 0.21
	var pane := Rigs.box(self, Vector3(0.84, 0.98, 0.012), Vector3(0, 1.36, 0.46), STEEL)
	pane.material_override = glass
	# Draw a single batch of kernels. The visible prefix fills bottom to top.
	var kernel := SphereMesh.new()
	kernel.radius = 0.037
	kernel.height = 0.084
	kernel.radial_segments = 8
	kernel.rings = 4
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color("a04b04")
	kernel.material = mat
	_grain = MultiMesh.new()
	_grain.mesh = kernel
	_grain.transform_format = MultiMesh.TRANSFORM_3D
	_grain.use_colors = true
	_grain.instance_count = 14 * 13
	for i in _grain.instance_count:
		var x := (i % 13 - 6) * 0.063 + 0.006 * sin(i)
		var y := 0.916 + floori(i / 13.0) * 0.067 + 0.009 * cos(i)
		var tilt := Basis(Vector3.BACK, sin(7 * i) * 0.63)
		_grain.set_instance_transform(i, Transform3D(tilt, Vector3(x, y, 0.416)))
		_grain.set_instance_color(i, Color(["ffdb49", "f28e15", "ffb82d"][i % 3]))
	var bin := MultiMeshInstance3D.new()
	bin.multimesh = _grain
	add_child(bin)

func refresh(stats: Dictionary) -> void:
	var coin := float(stats.silo)
	var capacity := float(stats.capacity)
	var ratio := clampf(coin / capacity, 0, 1) if capacity > 0 else 0.0
	_grain.visible_instance_count = ceili(ratio * _grain.instance_count)
	_readout.text = "%.4f BCRST" % coin if coin > 0 else "EMPTY"
