extends Node3D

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

static func letters(parent: Node3D, caption: String, at: Vector3, size: Vector2, tint: String) -> void:
	var mesh := TextMesh.new()
	if ResourceLoader.exists(BOLD):
		mesh.font = load(BOLD)
	mesh.font_size = 96
	mesh.text = caption
	mesh.depth = 0.06
	var bounds := mesh.get_aabb()
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var text := _part(parent, mesh, at, tint, 1.5)
	text.scale = Vector3(size.x / bounds.size.x, size.y / bounds.size.y, 1.0)
	text.position -= bounds.get_center() * text.scale

