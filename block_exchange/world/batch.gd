extends RefCounted

## Bake rigid props in their parent's local space. Each material contributes
## one surface. Labels, lights, collisions and moving nodes stay independent.
static var _fallback_material: StandardMaterial3D

static func merge(root: Node3D, separate: Array = []) -> void:
	var groups := {}
	_gather(root, Transform3D.IDENTITY, separate, groups)
	if groups.is_empty():
		return
	var mesh := ArrayMesh.new()
	for material: Material in groups:
		var surface: SurfaceTool = groups[material]
		surface.set_material(material)
		surface.commit(mesh)
	var fixed := MeshInstance3D.new()
	fixed.name = "StaticParts"
	fixed.mesh = mesh
	fixed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fixed)

static func _gather(parent: Node3D, transform: Transform3D, separate: Array, groups: Dictionary) -> void:
	for child in parent.get_children():
		if not child is Node3D or child in separate:
			continue
		var local: Transform3D = transform * child.transform
		_gather(child, local, separate, groups)
		if not child is MeshInstance3D or child.mesh == null:
			continue
		var mesh: Mesh = child.mesh
		var had_null_material := false
		for i in mesh.get_surface_count():
			var material: Material = child.get_active_material(i)
			if material == null:
				had_null_material = true
				material = _fallback()
			if not groups.has(material):
				var surface := SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[material] = surface
			groups[material].append_from(mesh, i, local)
		if had_null_material:
			child.material_override = _fallback()
		child.free()

static func _fallback() -> StandardMaterial3D:
	if _fallback_material == null:
		_fallback_material = StandardMaterial3D.new()
		_fallback_material.albedo_color = Color(0.72, 0.72, 0.72)
		_fallback_material.roughness = 0.82
	return _fallback_material
