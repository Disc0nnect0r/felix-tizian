extends SceneTree

## Generate low-poly vegetation/rock prop scenes for the Terrain3D instancer.
## Each prop is a PackedScene with one MeshInstance3D (merged ArrayMesh + material).
## Run: godot --headless -s scripts/tools/gen_props.gd

const OUT_DIR := "res://assets/props"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_save(_make_pine(), "pine")
	_save(_make_broadleaf(), "broadleaf")
	_save(_make_bush(), "bush")
	_save(_make_rock(), "rock")
	print("DONE props")
	quit()

func _save(mesh: ArrayMesh, name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = name
	var scene := PackedScene.new()
	scene.pack(mi)
	var path := "%s/%s.tscn" % [OUT_DIR, name]
	var err := ResourceSaver.save(scene, path)
	print("saved ", path, " : ", error_string(err), "  surfaces=", mesh.get_surface_count())

# --- mesh building helpers -------------------------------------------------

func _mat(color: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.vertex_color_use_as_albedo = false
	return m

# Add a cone (for pine layers) into a SurfaceTool
func _add_cone(st: SurfaceTool, base_y: float, top_y: float, radius: float, segments: int) -> void:
	var apex := Vector3(0, top_y, 0)
	for i in range(segments):
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var p0 := Vector3(cos(a0) * radius, base_y, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, base_y, sin(a1) * radius)
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(apex)
	# base cap
	var center := Vector3(0, base_y, 0)
	for i in range(segments):
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var p0 := Vector3(cos(a0) * radius, base_y, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, base_y, sin(a1) * radius)
		st.add_vertex(center); st.add_vertex(p1); st.add_vertex(p0)

func _add_cylinder(st: SurfaceTool, y0: float, y1: float, r0: float, r1: float, segments: int) -> void:
	for i in range(segments):
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var b0 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
		var t1 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
		st.add_vertex(b0); st.add_vertex(t0); st.add_vertex(t1)
		st.add_vertex(b0); st.add_vertex(t1); st.add_vertex(b1)

# Icosphere-ish blob via subdivided box, jittered — for canopy/bush/rock
func _add_blob(st: SurfaceTool, center: Vector3, radius: float, jitter: float, rng: RandomNumberGenerator) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 6
	sphere.rings = 4
	var arrays := sphere.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# jitter verts for organic look (deterministic per vertex)
	var jv := PackedVector3Array()
	for v in verts:
		var j := Vector3(rng.randf_range(-jitter, jitter), rng.randf_range(-jitter, jitter), rng.randf_range(-jitter, jitter))
		jv.append(center + v + j)
	for i in range(0, idx.size(), 3):
		st.add_vertex(jv[idx[i]]); st.add_vertex(jv[idx[i + 1]]); st.add_vertex(jv[idx[i + 2]])

func _finish(st: SurfaceTool, mat: Material) -> ArrayMesh:
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh

func _make_pine() -> ArrayMesh:
	var rng := RandomNumberGenerator.new(); rng.seed = 1
	# trunk
	var tst := SurfaceTool.new(); tst.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(tst, 0.0, 2.2, 0.16, 0.10, 6)
	var trunk := _finish(tst, _mat(Color("5a3a1e")))
	# foliage: 3 stacked cones on same mesh
	var fst := SurfaceTool.new(); fst.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cone(fst, 1.4, 3.2, 1.3, 8)
	_add_cone(fst, 2.6, 4.4, 1.0, 8)
	_add_cone(fst, 3.8, 5.6, 0.7, 8)
	var foliage := _finish(fst, _mat(Color("2f5d34")))
	# merge into one ArrayMesh with 2 surfaces
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk.surface_get_arrays(0))
	out.surface_set_material(0, trunk.surface_get_material(0))
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, foliage.surface_get_arrays(0))
	out.surface_set_material(1, foliage.surface_get_material(0))
	return out

func _make_broadleaf() -> ArrayMesh:
	var rng := RandomNumberGenerator.new(); rng.seed = 2
	var tst := SurfaceTool.new(); tst.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(tst, 0.0, 2.4, 0.18, 0.13, 6)
	var trunk := _finish(tst, _mat(Color("6b4a2a")))
	var cst := SurfaceTool.new(); cst.begin(Mesh.PRIMITIVE_TRIANGLES)
	# clustered blobs for a leafy crown
	_add_blob(cst, Vector3(0, 3.2, 0), 1.3, 0.18, rng)
	_add_blob(cst, Vector3(0.8, 2.9, 0.3), 0.9, 0.16, rng)
	_add_blob(cst, Vector3(-0.7, 3.0, -0.4), 0.9, 0.16, rng)
	_add_blob(cst, Vector3(0.1, 3.9, -0.2), 0.8, 0.14, rng)
	var crown := _finish(cst, _mat(Color("3f7a3a")))
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk.surface_get_arrays(0))
	out.surface_set_material(0, trunk.surface_get_material(0))
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, crown.surface_get_arrays(0))
	out.surface_set_material(1, crown.surface_get_material(0))
	return out

func _make_bush() -> ArrayMesh:
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_blob(st, Vector3(0, 0.5, 0), 0.7, 0.15, rng)
	_add_blob(st, Vector3(0.5, 0.4, 0.2), 0.5, 0.13, rng)
	_add_blob(st, Vector3(-0.4, 0.45, -0.3), 0.55, 0.13, rng)
	return _finish(st, _mat(Color("4a7d3f")))

func _make_rock() -> ArrayMesh:
	var rng := RandomNumberGenerator.new(); rng.seed = 4
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# angular rock: low-seg sphere with strong jitter, flattened
	var sphere := SphereMesh.new()
	sphere.radius = 0.8; sphere.height = 1.1
	sphere.radial_segments = 5; sphere.rings = 3
	var arrays := sphere.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var jv := PackedVector3Array()
	for v in verts:
		var j := Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.12, 0.12), rng.randf_range(-0.2, 0.2))
		jv.append(v + j)
	for i in range(0, idx.size(), 3):
		st.add_vertex(jv[idx[i]]); st.add_vertex(jv[idx[i + 1]]); st.add_vertex(jv[idx[i + 2]])
	return _finish(st, _mat(Color("6e6a63"), 1.0))
