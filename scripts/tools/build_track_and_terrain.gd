extends SceneTree

## One-shot authoring tool: rebuilds the Path3D curve into the new "Route B" loop
## and regenerates the Terrain3D heightmap from scratch so the ground conforms to the
## track (corridor graded to rail height) with procedural mountains elsewhere.
##
## Run headless from the CLI:
##   godot --headless -s scripts/tools/build_track_and_terrain.gd
## It loads and edits the scene file directly, then saves it and the terrain data.
##
## Safe to re-run: it fully rebuilds the curve and terrain each time.

const SCENE_PATH := "res://scenes/zugspiel_2_0.tscn"
const TERR_DIR := "res://terr"

# --- Route B control points (x, y, z) in Path3D LOCAL space, generated offline. ---
# 64 points, closed loop, ~9.5 km, elevation 8..187 m, max grade ~7.5%, min radius ~52 m.
const CPS: Array = [
	Vector3(1617.1415, 162.6838, 269.4920), Vector3(1539.2728, 173.8991, 397.1542),
	Vector3(1441.8589, 185.1456, 511.1569), Vector3(1345.0305, 187.1256, 625.6688),
	Vector3(1250.1934, 184.3856, 741.8245), Vector3(1140.9869, 180.7598, 834.8576),
	Vector3(1001.8487, 176.5383, 888.9112), Vector3(852.9240, 172.1934, 904.8091),
	Vector3(703.0721, 167.8290, 910.0000), Vector3(567.8372, 163.4522, 966.8659),
	Vector3(487.5019, 158.7268, 1092.7964), Vector3(416.7465, 153.6169, 1224.9873),
	Vector3(329.8528, 148.4545, 1339.4065), Vector3(209.1372, 143.1266, 1427.0511),
	Vector3(64.1765, 138.3658, 1460.7268), Vector3(-81.2820, 134.8097, 1429.4988),
	Vector3(-202.2841, 133.0852, 1342.3678), Vector3(-290.4292, 133.6600, 1221.5393),
	Vector3(-352.1880, 136.6786, 1085.0299), Vector3(-399.6596, 141.8613, 942.7752),
	Vector3(-458.4172, 148.4797, 805.3057), Vector3(-569.8897, 155.1913, 716.9025),
	Vector3(-684.8267, 161.5015, 623.0543), Vector3(-752.1341, 166.0342, 489.2586),
	Vector3(-864.6625, 167.8086, 394.0854), Vector3(-1002.5112, 166.3679, 335.0270),
	Vector3(-1132.2721, 161.6292, 260.5237), Vector3(-1225.8295, 154.0918, 145.3435),
	Vector3(-1250.0262, 144.8770, 4.5343), Vector3(-1248.2919, 134.0758, -145.3729),
	Vector3(-1278.0586, 123.0887, -291.9526), Vector3(-1330.8988, 112.6306, -432.2863),
	Vector3(-1384.3208, 103.1718, -572.4168), Vector3(-1427.7653, 94.7833, -715.9126),
	Vector3(-1455.8735, 87.1988, -863.1479), Vector3(-1464.6426, 79.9412, -1012.7426),
	Vector3(-1448.6728, 72.4895, -1161.6403), Vector3(-1401.5784, 64.7856, -1297.2416),
	Vector3(-1309.0338, 56.0602, -1413.9619), Vector3(-1176.1138, 46.7478, -1480.7929),
	Vector3(-1027.2560, 37.2341, -1492.5473), Vector3(-880.0965, 28.1622, -1465.0395),
	Vector3(-739.5357, 20.2409, -1413.0527), Vector3(-605.4606, 14.0673, -1345.9406),
	Vector3(-481.2437, 10.1172, -1273.1592), Vector3(-354.1980, 8.1092, -1193.4524),
	Vector3(-228.3859, 8.0000, -1111.8186), Vector3(-109.6669, 9.3137, -1020.3865),
	Vector3(-10.3770, 11.4934, -908.3491), Vector3(67.6900, 14.0737, -780.4092),
	Vector3(152.1753, 16.7842, -658.2944), Vector3(288.2824, 19.5981, -701.5297),
	Vector3(417.2509, 29.1167, -777.8988), Vector3(553.7449, 39.8657, -821.6001),
	Vector3(699.6851, 50.9518, -798.1337), Vector3(818.4639, 62.1519, -707.6223),
	Vector3(923.4288, 73.4001, -600.4989), Vector3(1030.2603, 84.6475, -495.2535),
	Vector3(1145.3163, 95.8908, -399.1533), Vector3(1268.1062, 107.1382, -313.0595),
	Vector3(1386.1764, 117.9359, -230.6773), Vector3(1501.0827, 129.1758, -134.4694),
	Vector3(1594.8839, 140.3915, -18.0032), Vector3(1641.9590, 151.5447, 123.0588),
]

# Terrain corridor + mountain params
const CORRIDOR_HALF := 55.0     # meters each side fully graded to track height
const CORRIDOR_FALL := 120.0    # meters of blend falloff beyond corridor into natural terrain
const BASE_HEIGHT := 4.0        # ground baseline where no mountains
const MTN_AMP := 220.0          # mountain amplitude away from track
# Grade the corridor floor this far BELOW the track so rails always sit proud of the
# ground (like a ballast bed) even after path_3d.gd re-smooths the curve at runtime,
# which can pull the rails slightly off the graded centerline on tight/convex sections.
const BALLAST_DROP := 0.8
const REGION_SIZE := 1024
const VSPACING := 1.0

var _terrain: Terrain3D
var _samples: Array
var _frames := 0

func _initialize() -> void:
	var scene := load(SCENE_PATH) as PackedScene
	var root := scene.instantiate()
	# add to the tree so Terrain3D initializes its data and transforms resolve
	get_root().add_child(root)

	var path := root.find_child("Path3D", true, false) as Path3D
	var terrain := root.find_child("Terrain3D", true, false) as Terrain3D
	if path == null or terrain == null:
		push_error("Path3D or Terrain3D not found")
		quit(1)
		return
	_terrain = terrain

	# Build the same curve the scene now uses, to derive world-space centerline
	# samples for terrain grading. (The .tscn curve was already updated separately;
	# this script's job is only the terrain.)
	var curve := Curve3D.new()
	curve.closed = true
	curve.bake_interval = 5.0
	for p in CPS:
		curve.add_point(p)
	_auto_tangents(curve)

	# World transform of the path (curve points are local). World (root) is identity,
	# so the Path3D's own local `transform` is its world transform.
	var path_xform: Transform3D = path.transform
	print("path.transform basis=", path_xform.basis, " origin=", path_xform.origin)

	var blen := curve.get_baked_length()
	var step := 4.0
	var d := 0.0
	while d < blen:
		var lp := curve.sample_baked(d)
		_samples.append(path_xform * lp)
		d += step
	print("Terrain grading samples: ", _samples.size())
	# Terrain regen deferred to _process so Terrain3D.data is fully initialized.

func _process(_delta: float) -> bool:
	# Give the tree a couple of frames so Terrain3D initializes its data.
	_frames += 1
	if _frames < 3:
		return false
	print("data initialized? checking regions: ", _terrain.data.get_regions_active().size())
	_regen_terrain(_terrain, _samples)
	_terrain.data.save_directory(TERR_DIR)
	print("Terrain saved to ", TERR_DIR)
	print("DONE.")
	quit(0)
	return true

func _print_curve_block(curve: Curve3D) -> void:
	# Godot's Curve3D _data.points is a flat PackedVector3Array of triples:
	# [in_handle(relative), position(absolute), out_handle(relative)] per point.
	var nums := PackedStringArray()
	for i in range(curve.point_count):
		var pin := curve.get_point_in(i)
		var pos := curve.get_point_position(i)
		var pout := curve.get_point_out(i)
		for v in [pin.x, pin.y, pin.z, pos.x, pos.y, pos.z, pout.x, pout.y, pout.z]:
			nums.append(str(v))
	var tilts := PackedStringArray()
	for i in range(curve.point_count):
		tilts.append("0")
	print("===CURVE_BLOCK_START===")
	print("_data_points=", ", ".join(nums))
	print("_data_tilts=", ", ".join(tilts))
	print("point_count=", curve.point_count)
	print("closed=", curve.closed)
	print("===CURVE_BLOCK_END===")

func _auto_tangents(curve: Curve3D) -> void:
	var n := curve.point_count
	for i in range(n):
		var prev := curve.get_point_position((i - 1 + n) % n)
		var next := curve.get_point_position((i + 1) % n)
		var tangent := (next - prev) * 0.25
		curve.set_point_in(i, -tangent)
		curve.set_point_out(i, tangent)

func _regen_terrain(terrain: Terrain3D, samples: Array) -> void:
	var data := terrain.data

	# clear existing regions
	var active := data.get_regions_active()
	var cleared := 0
	for region in active:
		data.remove_region(region, false)
		cleared += 1
	data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	print("Cleared ", cleared, " regions")

	# world bounds to cover (track bbox + margin), snapped to region grid
	var reg_span := REGION_SIZE * VSPACING
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	for s in samples:
		minx = min(minx, s.x); maxx = max(maxx, s.x)
		minz = min(minz, s.z); maxz = max(maxz, s.z)
	var margin := 400.0
	var ox: float = floor((minx - margin) / reg_span) * reg_span
	var oz: float = floor((minz - margin) / reg_span) * reg_span
	var ex: float = ceil((maxx + margin) / reg_span) * reg_span
	var ez: float = ceil((maxz + margin) / reg_span) * reg_span
	var w := int(ex - ox)
	var h := int(ez - oz)
	print("Terrain image: ", w, "x", h, " at origin (", ox, ",", oz, ")")

	# mountains elsewhere
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = 0.0009
	noise.fractal_octaves = 5
	var noise2 := FastNoiseLite.new()
	noise2.noise_type = FastNoiseLite.TYPE_PERLIN
	noise2.frequency = 0.0032
	noise2.fractal_octaves = 3

	# spatial hash of samples for faster nearest lookups
	var grid := _build_sample_grid(samples)

	# control values (packed uint32 -> RF float):
	#  - grass base + rock overlay + auto-bit: auto-shader blends grass->rock by slope
	#  - dirt base near the track corridor for a track-bed look
	var ctrl_grass: float = _u32f(Terrain3DUtil.enc_base(0) | Terrain3DUtil.enc_overlay(1) \
		| Terrain3DUtil.enc_auto(true) | Terrain3DUtil.enc_blend(0))
	var ctrl_dirt: float = _u32f(Terrain3DUtil.enc_base(2) | Terrain3DUtil.enc_overlay(2) \
		| Terrain3DUtil.enc_auto(false) | Terrain3DUtil.enc_blend(0))

	var img := Image.create(w, h, false, Image.FORMAT_RF)
	var cimg := Image.create(w, h, false, Image.FORMAT_RF)
	for py in range(h):
		var wz: float = oz + py * VSPACING
		for px in range(w):
			var wx: float = ox + px * VSPACING
			var hh := _height_at(wx, wz, grid, noise, noise2)
			img.set_pixel(px, py, Color(hh, 0, 0))
			# dirt within the track bed, grass/auto elsewhere
			var dist := _dist_to_track(wx, wz, grid)
			cimg.set_pixel(px, py, Color(ctrl_dirt if dist <= CORRIDOR_HALF else ctrl_grass, 0, 0))
		if py % 256 == 0:
			print("  row ", py, "/", h)

	var imgs: Array[Image] = []
	imgs.resize(Terrain3DRegion.TYPE_MAX)
	imgs[Terrain3DRegion.TYPE_HEIGHT] = img
	imgs[Terrain3DRegion.TYPE_CONTROL] = cimg
	data.import_images(imgs, Vector3(ox, 0, oz), 0.0, 1.0)
	data.calc_height_range(true)

func _u32f(u: int) -> float:
	var b := PackedByteArray(); b.resize(4); b.encode_u32(0, u); return b.decode_float(0)

# --- spatial hash grid over track samples so nearest-lookup is O(few cells) ---
const GRID_CELL := 64.0   # meters per bucket

func _build_sample_grid(samples: Array) -> Dictionary:
	var grid := {}
	grid["_min"] = Vector2(INF, INF)
	for s in samples:
		var cx := int(floor(s.x / GRID_CELL))
		var cz := int(floor(s.z / GRID_CELL))
		var key := Vector2i(cx, cz)
		if not grid.has(key):
			grid[key] = []
		grid[key].append(s)
	return grid

func _dist_to_track(wx: float, wz: float, grid: Dictionary) -> float:
	var reach := CORRIDOR_HALF + 4.0
	var cells := int(ceil(reach / GRID_CELL)) + 1
	var ccx := int(floor(wx / GRID_CELL))
	var ccz := int(floor(wz / GRID_CELL))
	var best_d := INF
	for gx in range(ccx - cells, ccx + cells + 1):
		for gz in range(ccz - cells, ccz + cells + 1):
			var key := Vector2i(gx, gz)
			if not grid.has(key):
				continue
			for s in grid[key]:
				var dx: float = wx - s.x
				var dz: float = wz - s.z
				var dsq: float = dx * dx + dz * dz
				if dsq < best_d:
					best_d = dsq
	return sqrt(best_d) if best_d < INF else 1e9

func _height_at(wx: float, wz: float, grid: Dictionary, noise: FastNoiseLite, noise2: FastNoiseLite) -> float:
	# search the sample buckets within the corridor+falloff radius
	var reach := CORRIDOR_HALF + CORRIDOR_FALL
	var cells := int(ceil(reach / GRID_CELL)) + 1
	var ccx := int(floor(wx / GRID_CELL))
	var ccz := int(floor(wz / GRID_CELL))
	var best_d := INF
	var best_h := BASE_HEIGHT
	for gx in range(ccx - cells, ccx + cells + 1):
		for gz in range(ccz - cells, ccz + cells + 1):
			var key := Vector2i(gx, gz)
			if not grid.has(key):
				continue
			for s in grid[key]:
				var dx: float = wx - s.x
				var dz: float = wz - s.z
				var dsq: float = dx * dx + dz * dz
				if dsq < best_d:
					best_d = dsq
					best_h = s.y
	var dist := sqrt(best_d) if best_d < INF else 1e9

	# natural mountain height at this point
	var m := BASE_HEIGHT + (noise.get_noise_2d(wx, wz) * 0.5 + 0.5) * MTN_AMP
	m += noise2.get_noise_2d(wx, wz) * 30.0

	# corridor floor sits BALLAST_DROP below the rail so rails always show above ground
	var floor_h := best_h - BALLAST_DROP
	if dist <= CORRIDOR_HALF:
		return floor_h
	elif dist <= CORRIDOR_HALF + CORRIDOR_FALL:
		var t := (dist - CORRIDOR_HALF) / CORRIDOR_FALL
		t = t * t * (3.0 - 2.0 * t)  # smoothstep
		return lerp(floor_h, m, t)
	else:
		return m
