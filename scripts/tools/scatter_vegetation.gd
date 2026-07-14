extends SceneTree

## Scatter low-poly props (pine, broadleaf, bush, rock) across the whole terrain
## using the Terrain3D instancer. Avoids the track corridor and grounds everything on
## the heightmap. Registers the prop scenes as mesh assets and saves both the assets
## resource and the terrain data (instances persist in region files).
##
## Run: godot --headless -s scripts/tools/scatter_vegetation.gd

const SCENE_PATH := "res://scenes/zugspiel_2_0.tscn"
const ASSETS_PATH := "res://assets/terrain_assets.tres"
const TERR_DIR := "res://terr"

const PROPS := ["pine", "broadleaf", "bush", "rock"]   # mesh ids 0..3
const MESH_PINE := 0
const MESH_BROADLEAF := 1
const MESH_BUSH := 2
const MESH_ROCK := 3

# scatter params
const CORRIDOR_CLEAR := 14.0    # keep props at least this far from track centerline
const AREA_MARGIN := 300.0      # scatter within track bbox + this margin
const TREE_COUNT := 9000
const BUSH_COUNT := 4000
const ROCK_COUNT := 2500

var _root: Node
var _frames := 0

func _initialize() -> void:
	var scene := load(SCENE_PATH) as PackedScene
	_root = scene.instantiate()
	get_root().add_child(_root)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false

	var terrain := _root.find_child("Terrain3D", true, false) as Terrain3D
	var path := _root.find_child("Path3D", true, false) as Path3D
	if terrain == null or path == null:
		push_error("missing Terrain3D or Path3D")
		quit(1)
		return true
	var data := terrain.data

	# --- register prop meshes on the assets resource ---
	var assets: Terrain3DAssets = terrain.assets
	var mesh_list: Array = []
	for i in range(PROPS.size()):
		var ma := Terrain3DMeshAsset.new()
		ma.name = PROPS[i]
		ma.id = i
		ma.scene_file = load("res://assets/props/%s.tscn" % PROPS[i])
		ma.height_offset = 0.0
		mesh_list.append(ma)
	assets.set_mesh_list(mesh_list)
	print("registered ", assets.get_mesh_count(), " mesh assets")

	var instancer := terrain.get_instancer()
	# clear any previous instances
	for i in range(PROPS.size()):
		instancer.clear_by_mesh(i)

	# --- build track centerline samples (world space) for corridor avoidance ---
	var curve := path.curve
	var xform := path.transform
	var blen := curve.get_baked_length()
	var centers := []
	var d := 0.0
	while d < blen:
		centers.append(xform * curve.sample_baked(d))
		d += 6.0
	var grid := _grid(centers)

	# --- area bounds ---
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	for c in centers:
		minx = min(minx, c.x); maxx = max(maxx, c.x)
		minz = min(minz, c.z); maxz = max(maxz, c.z)
	minx -= AREA_MARGIN; maxx += AREA_MARGIN; minz -= AREA_MARGIN; maxz += AREA_MARGIN

	var rng := RandomNumberGenerator.new()
	rng.seed = 12345

	var tf_pine := []
	var tf_broad := []
	var tf_bush := []
	var tf_rock := []
	var col_pine := PackedColorArray()
	var col_broad := PackedColorArray()
	var col_bush := PackedColorArray()
	var col_rock := PackedColorArray()

	var placed := 0
	var target := TREE_COUNT + BUSH_COUNT + ROCK_COUNT
	var attempts := 0
	var max_attempts := target * 6

	while placed < target and attempts < max_attempts:
		attempts += 1
		var wx := rng.randf_range(minx, maxx)
		var wz := rng.randf_range(minz, maxz)
		var wp := Vector3(wx, 0, wz)
		var hh: float = data.get_height(wp)
		if is_nan(hh):
			continue
		# distance to track
		if _near_track(wx, wz, grid) < CORRIDOR_CLEAR:
			continue
		# slope from terrain normal
		var nrm: Vector3 = data.get_normal(wp)
		var slope := 1.0 - clampf(nrm.y, 0.0, 1.0)   # 0 flat .. up to ~1 steep

		var pos := Vector3(wx, hh, wz)
		var yaw := rng.randf_range(0.0, TAU)

		# choose prop by slope/height
		var choose := placed % 100
		if slope > 0.55:
			# steep -> rocks only
			if tf_rock.size() < ROCK_COUNT:
				tf_rock.append(_xform(pos, yaw, rng.randf_range(0.6, 1.6), 0.0))
				col_rock.append(_tint(rng, Color(1,1,1), 0.12))
				placed += 1
			continue
		if slope > 0.35:
			# mid slope -> bushes and occasional rock
			if rng.randf() < 0.6 and tf_bush.size() < BUSH_COUNT:
				tf_bush.append(_xform(pos, yaw, rng.randf_range(0.7, 1.4), 0.0))
				col_bush.append(_tint(rng, Color(1,1,1), 0.15))
				placed += 1
			elif tf_rock.size() < ROCK_COUNT:
				tf_rock.append(_xform(pos, yaw, rng.randf_range(0.5, 1.3), 0.0))
				col_rock.append(_tint(rng, Color(1,1,1), 0.12))
				placed += 1
			continue
		# flatter ground -> trees (mix pine/broadleaf by a noise-ish rule) + some bush
		var r := rng.randf()
		if r < 0.45 and tf_pine.size() < TREE_COUNT:
			tf_pine.append(_xform(pos, yaw, rng.randf_range(0.8, 1.5), 0.0))
			col_pine.append(_tint(rng, Color(1,1,1), 0.12))
			placed += 1
		elif r < 0.8 and tf_broad.size() < TREE_COUNT:
			tf_broad.append(_xform(pos, yaw, rng.randf_range(0.8, 1.5), 0.0))
			col_broad.append(_tint(rng, Color(1,1,1), 0.14))
			placed += 1
		elif tf_bush.size() < BUSH_COUNT:
			tf_bush.append(_xform(pos, yaw, rng.randf_range(0.7, 1.3), 0.0))
			col_bush.append(_tint(rng, Color(1,1,1), 0.15))
			placed += 1

	print("placed: pine=%d broad=%d bush=%d rock=%d (attempts %d)" % [
		tf_pine.size(), tf_broad.size(), tf_bush.size(), tf_rock.size(), attempts])

	if tf_pine.size() > 0: instancer.add_transforms(MESH_PINE, tf_pine, col_pine, false)
	if tf_broad.size() > 0: instancer.add_transforms(MESH_BROADLEAF, tf_broad, col_broad, false)
	if tf_bush.size() > 0: instancer.add_transforms(MESH_BUSH, tf_bush, col_bush, false)
	if tf_rock.size() > 0: instancer.add_transforms(MESH_ROCK, tf_rock, col_rock, true)

	# --- save ---
	ResourceSaver.save(assets, ASSETS_PATH)
	print("assets saved")
	data.save_directory(TERR_DIR)
	print("terrain saved")
	print("DONE.")
	quit(0)
	return true

func _xform(pos: Vector3, yaw: float, scl: float, _tilt: float) -> Transform3D:
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(scl, scl, scl))
	return Transform3D(b, pos)

func _tint(rng: RandomNumberGenerator, base: Color, amt: float) -> Color:
	var f := 1.0 + rng.randf_range(-amt, amt)
	return Color(base.r * f, base.g * f, base.b * f, 1.0)

# --- spatial grid for track-distance queries ---
const CELL := 48.0
func _grid(centers: Array) -> Dictionary:
	var g := {}
	for c in centers:
		var k := Vector2i(int(floor(c.x / CELL)), int(floor(c.z / CELL)))
		if not g.has(k): g[k] = []
		g[k].append(c)
	return g

func _near_track(wx: float, wz: float, g: Dictionary) -> float:
	var reach := int(ceil(CORRIDOR_CLEAR / CELL)) + 1
	var cx := int(floor(wx / CELL)); var cz := int(floor(wz / CELL))
	var best := INF
	for gx in range(cx - reach, cx + reach + 1):
		for gz in range(cz - reach, cz + reach + 1):
			var k := Vector2i(gx, gz)
			if not g.has(k): continue
			for c in g[k]:
				var dx: float = wx - c.x
				var dz: float = wz - c.z
				var dsq: float = dx * dx + dz * dz
				if dsq < best: best = dsq
	return sqrt(best) if best < INF else 1e9
