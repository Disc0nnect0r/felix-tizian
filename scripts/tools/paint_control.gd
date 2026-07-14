extends SceneTree

## Paint a uniform control map so the terrain shows real textures (not checker):
## base = grass (id 0), overlay = rock (id 1), auto-bit ON so the auto-shader blends
## grass->rock by slope automatically. Imports one control image over all regions.
##
## Run: godot --headless -s scripts/tools/paint_control.gd

const TERR_DIR := "res://terr"
const REGION_SIZE := 1024
const VSPACING := 1.0

var _root: Node
var _frames := 0

func _initialize() -> void:
	var scene := load("res://scenes/zugspiel_2_0.tscn") as PackedScene
	_root = scene.instantiate()
	get_root().add_child(_root)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	var terrain := _root.find_child("Terrain3D", true, false) as Terrain3D
	var data := terrain.data

	# encode one control value: base grass(0), overlay rock(1), auto on
	var ctrl_val: int = Terrain3DUtil.enc_base(0) | Terrain3DUtil.enc_overlay(1) | Terrain3DUtil.enc_auto(true) | Terrain3DUtil.enc_blend(0)
	var ctrl_color := Color(0, 0, 0, 0)
	# pack uint32 bits into an RF float pixel
	var f: float = _u32_to_float(ctrl_val)

	# cover the same 4096x4096 area at origin (-2048,-2048) used by the height bake
	var ox := -2048.0
	var oz := -2048.0
	var w := 4096
	var h := 4096
	var img := Image.create(w, h, false, Image.FORMAT_RF)
	img.fill(Color(f, 0, 0, 0))

	var imgs: Array[Image] = []
	imgs.resize(Terrain3DRegion.TYPE_MAX)
	imgs[Terrain3DRegion.TYPE_CONTROL] = img
	data.import_images(imgs, Vector3(ox, 0, oz), 0.0, 1.0)
	print("control painted (base=grass, overlay=rock, auto on)")

	data.save_directory(TERR_DIR)
	print("saved. DONE.")
	quit(0)
	return true

func _u32_to_float(u: int) -> float:
	# reinterpret the low 32 bits as a float (control map storage)
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, u)
	return bytes.decode_float(0)
