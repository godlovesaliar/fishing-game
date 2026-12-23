class_name HomeKit
extends RefCounted
## Builds the inside of your home out of boards, logs and hardware, in real metres: the
## room's shell (floor, three walls, the front cut low so you see in) and each piece of
## furniture (HomeRoom.PIECES). A floor piece stands on the origin facing +Z; a wall
## piece has its back to the wall at z 0 and its height built in.

const BOARD := Color(0.56, 0.42, 0.28)
const FLOOR := Color(0.47, 0.35, 0.24)
const LOG := Color(0.42, 0.32, 0.23)
const CUT := Color(0.74, 0.6, 0.41)
const SAWN := Color(0.63, 0.48, 0.31)
const TAR := Color(0.13, 0.13, 0.14)
const IRON := Color(0.2, 0.2, 0.21)
const GLOW := Color(1.0, 0.74, 0.42)
## What's out of the window by season: grass, trees.
const VIEW := [[Color(0.42, 0.58, 0.28), Color(0.3, 0.48, 0.24)], [Color(0.36, 0.52, 0.24), Color(0.2, 0.38, 0.18)],
	[Color(0.55, 0.48, 0.26), Color(0.72, 0.36, 0.14)], [Color(0.86, 0.89, 0.93), Color(0.36, 0.38, 0.38)]]

static var _grain := {}
static var _mats := {}


# ------------------------------------------------------------ boards

## Wood grain running along the texture's width (or its height).
static func _grain_tex(upright: bool) -> Texture2D:
	if _grain.has(upright):
		return _grain[upright]
	var n := FastNoiseLite.new()
	n.seed = 12
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 1.0
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			# (blended across the seam, so it tiles)
			var a := _grain_at(n, x, y)
			var u := x / 256.0
			var v := lerpf(a, _grain_at(n, x - 256, y), smoothstep(0.8, 1.0, u))
			img.set_pixel(y if upright else x, x if upright else y, Color(v, v, v))
	img.generate_mipmaps()
	_grain[upright] = ImageTexture.create_from_image(img)
	return _grain[upright]


static func _grain_at(n: FastNoiseLite, x: int, y: int) -> float:
	var a := TAU * y / 256.0
	var ring := Vector2(cos(a), sin(a))
	var broad := n.get_noise_3d(x * 0.006, ring.x * 1.6, ring.y * 1.6)
	var fine := n.get_noise_3d(x * 0.02, ring.x * 11.0 + 40.0, ring.y * 11.0)
	return clampf(0.88 + broad * 0.13 + fine * 0.15, 0.5, 1.0)


static func wood(c: Color, upright := false) -> StandardMaterial3D:
	var key := [c, upright]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.albedo_texture = _grain_tex(upright)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 1.6
		m.roughness = 0.92
		_mats[key] = m
	return _mats[key]


static func plain(c: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var key := [c, rough, metal]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_mats[key] = m
	return _mats[key]


static func put(root: Node3D, mesh: Mesh, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.rotation = rot
	mi.material_override = mat
	root.add_child(mi)
	return mi


static func box(root: Node3D, sz: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = sz
	return put(root, b, at, mat, rot)


static func tube(root: Node3D, r0: float, r1: float, h: float, at: Vector3, mat: Material, rot := Vector3.ZERO, sides := 12) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r0
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return put(root, c, at, mat, rot)


## A peeled log lying along X, its cut ends pale.
static func log_x(root: Node3D, r: float, length: float, at: Vector3, yaw := 0.0, c := LOG) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = yaw
	root.add_child(holder)
	tube(holder, r, r * 0.94, length, Vector3.ZERO, wood(c, true), Vector3(0, 0, PI / 2.0), 10)
	for s in [-1.0, 1.0]:
		tube(holder, r * 0.9, r * 0.9, 0.004, Vector3(s * length * 0.5, 0, 0), plain(CUT), Vector3(0, 0, PI / 2.0), 10)


# ------------------------------------------------------------ the room

## The shell. `pane` in the answer is the window's view (lit by the hour), `glass` where the window is.
static func shell(room: Dictionary, season: int) -> Dictionary:
	var root := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var w: float = room.cols * HomeRoom.CELL
	var d: float = room.rows * HomeRoom.CELL
	var h: float = room.height
	# the floor: rough boards the width of the room, in two runs that don't line up
	var rows := int(round(d / 0.2))
	for i in rows:
		var z := -d * 0.5 + (i + 0.5) * d / rows
		var cut := rng.randf_range(-0.9, 0.9)
		for part in [[-w * 0.5, cut], [cut, w * 0.5]]:
			var c := FLOOR.lerp(FLOOR.darkened(0.3), rng.randf())
			box(root, Vector3(part[1] - part[0] - 0.006, 0.04, d / rows - 0.008), Vector3((part[0] + part[1]) * 0.5, -0.02 + rng.randf_range(-0.002, 0.002), z), wood(c.lerp(BOARD, rng.randf() * 0.25)))
			for x in [part[0] + 0.04, part[1] - 0.04]:
				tube(root, 0.006, 0.006, 0.003, Vector3(x, 0.002, z), plain(IRON), Vector3.ZERO, 6)
	box(root, Vector3(w + 0.2, 0.12, d + 0.2), Vector3(0, -0.11, 0), plain(TAR))
	# the window's hole, in the back wall's own x
	var win_x := Vector2(room.window[0] - room.rows, room.window[1] - room.rows) * HomeRoom.CELL + Vector2.ONE * -w * 0.5
	win_x += Vector2(0.06, -0.06)
	var win_y := Vector2(1.0, 1.72)
	_boards(root, Transform3D(Basis.IDENTITY, Vector3(0, 0, -d * 0.5)), w, h, rng, win_x, win_y)
	_boards(root, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-w * 0.5, 0, 0)), d, h, rng)
	_boards(root, Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(w * 0.5, 0, 0)), d, h, rng)
	# corner posts and the plate the roof sits on
	for x in [-w * 0.5, w * 0.5]:
		for z in [-d * 0.5, d * 0.5]:
			box(root, Vector3(0.1, h + 0.06, 0.1), Vector3(x + signf(x) * 0.0, h * 0.5, z), wood(LOG, true))
	log_x(root, 0.06, w + 0.3, Vector3(0, h + 0.03, -d * 0.5 - 0.03))
	for x in [-w * 0.5 - 0.03, w * 0.5 + 0.03]:
		log_x(root, 0.06, d + 0.25, Vector3(x, h + 0.08, 0), PI / 2.0)
	# the front, cut down to its sill, with the doorway and a mat
	var door := Vector2(room.door[0], room.door[1]) * HomeRoom.CELL + Vector2.ONE * -w * 0.5
	for run in [Vector2(-w * 0.5, door.x), Vector2(door.y, w * 0.5)]:
		box(root, Vector3(run.y - run.x, 0.12, 0.09), Vector3((run.x + run.y) * 0.5, 0.06, d * 0.5 + 0.02), wood(LOG))
	box(root, Vector3(door.y - door.x, 0.025, 0.14), Vector3((door.x + door.y) * 0.5, 0.004, d * 0.5 + 0.03), wood(CUT.darkened(0.2)))
	var mat := box(root, Vector3(0.52, 0.012, 0.32), Vector3((door.x + door.y) * 0.5, 0.008, d * 0.5 - 0.22), wood(Color(0.42, 0.38, 0.27)))
	for i in 6:
		box(mat, Vector3(0.5, 0.004, 0.014), Vector3(0, 0.007, -0.13 + i * 0.052), plain(Color(0.33, 0.29, 0.2)))
	# the window: a sash of four panes, and what's outside
	var at := Vector3((win_x.x + win_x.y) * 0.5, (win_y.x + win_y.y) * 0.5, -d * 0.5)
	var sz := Vector2(win_x.y - win_x.x, win_y.y - win_y.x)
	var frame := wood(SAWN.lightened(0.12))
	var frame_up := wood(SAWN.lightened(0.12), true)
	for s in [-1.0, 1.0]:
		box(root, Vector3(0.07, sz.y + 0.14, 0.05), at + Vector3(s * (sz.x * 0.5 + 0.02), 0, 0.03), frame_up)
		box(root, Vector3(sz.x + 0.18, 0.07, 0.05), at + Vector3(0, s * (sz.y * 0.5 + 0.02), 0.032), frame)
	box(root, Vector3(sz.x + 0.22, 0.03, 0.12), at + Vector3(0, -sz.y * 0.5 - 0.025, 0.06), frame)
	box(root, Vector3(0.028, sz.y, 0.03), at + Vector3(0, 0, 0.0), frame_up)
	box(root, Vector3(sz.x, 0.028, 0.03), at, frame)
	var q := QuadMesh.new()
	q.size = sz * 1.5
	var pane := ShaderMaterial.new()
	pane.shader = preload("res://assets/shaders/window_view.gdshader")
	pane.set_shader_parameter("ground", VIEW[season % 4][0])
	pane.set_shader_parameter("trees", VIEW[season % 4][1])
	put(root, q, at + Vector3(0, 0, -0.12), pane).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"root": root, "pane": pane, "glass": at}


## Upright boards nailed over tar paper, no two alike; `hole_x`, `hole_y` leaves a window.
static func _boards(root: Node3D, t: Transform3D, wide: float, h: float, rng: RandomNumberGenerator, hole_x := Vector2.ZERO, hole_y := Vector2.ZERO) -> void:
	var wall := Node3D.new()
	wall.transform = t
	root.add_child(wall)
	var spans := [[-wide * 0.5, wide * 0.5, 0.0, h]]
	if hole_x != Vector2.ZERO:
		spans = [[-wide * 0.5, hole_x.x, 0.0, h], [hole_x.y, wide * 0.5, 0.0, h], [hole_x.x, hole_x.y, 0.0, hole_y.x], [hole_x.x, hole_x.y, hole_y.y, h]]
	for s in spans:
		var paper: float = s[1] - s[0]
		box(wall, Vector3(paper, s[3] - s[2], 0.02), Vector3((s[0] + s[1]) * 0.5, (s[2] + s[3]) * 0.5, -0.035), plain(TAR))
		var n := maxi(1, int(round(paper / 0.19)))
		for i in n:
			var bw := paper / n
			var c := BOARD.lerp(BOARD.darkened(0.32), rng.randf()).lerp(Color(0.5, 0.46, 0.4), rng.randf() * 0.35)
			box(wall, Vector3(bw - rng.randf_range(0.005, 0.014), s[3] - s[2], 0.024), Vector3(s[0] + (i + 0.5) * bw, (s[2] + s[3]) * 0.5, -0.012 + rng.randf_range(-0.004, 0.004)), wood(c, true))


# ------------------------------------------------------------ the furniture

## `p` is the piece (HomeRoom.pieces). Some models have a named part that moves or lights.
static func make(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	match String(p.kind):
		"cot": _cot(root)
		"lantern": _lantern(root)
		"stool": _stool(root)
		"chair": _chair(root)
		"table": _table(root)
		"chest": _chest(root)
		"pegs": _pegs(root)
		"shelf": _shelf(root, p.get("show", []))
		"rug": _rug(root)
	return root


const SEAT := {"stool": 0.42, "chair": 0.43}
const COT_TOP := 0.46


static func _cot(root: Node3D) -> void:
	for x in [-0.4, 0.4]:
		log_x(root, 0.045, 2.02, Vector3(x, 0.33, 0), PI / 2.0)
		for z in [-0.92, 0.92]:
			tube(root, 0.045, 0.04, 0.62 if z < 0.0 else 0.44, Vector3(x, 0.31 if z < 0.0 else 0.22, z), wood(LOG.darkened(0.1), true), Vector3.ZERO, 10)
	log_x(root, 0.035, 0.8, Vector3(0, 0.55, -0.92))
	for z in [-0.92, 0.92]:
		log_x(root, 0.04, 0.8, Vector3(0, 0.33, z))
	for i in 7:
		box(root, Vector3(0.78, 0.02, 0.2), Vector3(0, 0.36, -0.78 + i * 0.26), wood(SAWN.darkened(0.1 * (i % 2))))
	# a tick mattress, a wool blanket with its stripes, a pillow
	_pad(root, Vector3(0.74, 0.1, 1.84), Vector3(0, 0.41, 0.0), Color(0.78, 0.72, 0.6))
	if Camp.bag_here("home"):
		var blue := Color(0.2, 0.32, 0.5)
		_pad(root, Vector3(0.62, 0.09, 1.5), Vector3(0, 0.49, 0.14), blue)
		for i in 7:
			_pad(root, Vector3(0.6, 0.035, 0.18), Vector3(0, 0.535, -0.3 + i * 0.18), blue.lightened(0.06))
		_pad(root, Vector3(0.63, 0.03, 0.22), Vector3(0, 0.545, -0.5), Color(0.75, 0.62, 0.3))
	else:
		_pad(root, Vector3(0.8, 0.05, 1.22), Vector3(0, 0.465, 0.32), Color(0.5, 0.16, 0.13))
		for z in [0.62, 0.72, 0.82]:
			box(root, Vector3(0.785, 0.004, 0.05), Vector3(0, 0.4915, z), plain(Color(0.86, 0.8, 0.66) if z != 0.72 else Color(0.16, 0.15, 0.15), 1.0))
		_pad(root, Vector3(0.8, 0.03, 0.14), Vector3(0, 0.49, -0.24), Color(0.62, 0.24, 0.18))
	_pad(root, Vector3(0.5, 0.1, 0.3), Vector3(0, 0.51, -0.72), Color(0.86, 0.83, 0.74))


## Something soft: a slab with rolled edges.
static func _pad(root: Node3D, sz: Vector3, at: Vector3, c: Color) -> void:
	var m := plain(c, 1.0)
	var r := sz.y * 0.5
	box(root, Vector3(sz.x - sz.y, sz.y, sz.z - sz.y), at, m)
	for s in [-1.0, 1.0]:
		for e in [[Vector3(s * (sz.x * 0.5 - r), 0, 0), sz.z, Vector3(PI / 2.0, 0, 0)], [Vector3(0, 0, s * (sz.z * 0.5 - r)), sz.x, Vector3(0, 0, PI / 2.0)]]:
			var cap := CapsuleMesh.new()
			cap.radius = r
			cap.height = e[1]
			cap.radial_segments = 12
			cap.rings = 4
			put(root, cap, at + e[0], m, e[2])


static func _lantern(root: Node3D) -> void:
	var iron := plain(IRON, 0.5, 0.6)
	box(root, Vector3(0.09, 0.16, 0.02), Vector3(0, 1.86, 0.01), wood(SAWN, true))
	box(root, Vector3(0.015, 0.015, 0.2), Vector3(0, 1.9, 0.1), iron)
	box(root, Vector3(0.015, 0.05, 0.015), Vector3(0, 1.88, 0.195), iron)
	var red := plain(Color(0.45, 0.13, 0.1), 0.45, 0.3)
	tube(root, 0.075, 0.07, 0.05, Vector3(0, 1.6, 0.19), red)
	tube(root, 0.05, 0.065, 0.03, Vector3(0, 1.64, 0.19), red)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(1.0, 0.93, 0.8)
	glass.emission_enabled = true
	glass.emission = GLOW
	tube(root, 0.045, 0.045, 0.11, Vector3(0, 1.705, 0.19), glass).name = "Glass"
	tube(root, 0.055, 0.03, 0.05, Vector3(0, 1.785, 0.19), red)
	for x in [-0.062, 0.062]:
		box(root, Vector3(0.008, 0.2, 0.008), Vector3(x, 1.71, 0.19), iron)
	(root.get_node("Glass") as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in root.get_children():   # (the light's inside it: only its bracket throws a shadow)
		(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _stool(root: Node3D) -> void:
	tube(root, 0.18, 0.165, 0.4, Vector3(0, 0.2, 0), wood(LOG, true), Vector3.ZERO, 14)
	tube(root, 0.155, 0.155, 0.02, Vector3(0, 0.41, 0), plain(CUT), Vector3.ZERO, 14)
	for r in [0.12, 0.08, 0.04]:
		tube(root, r, r, 0.002, Vector3(0, 0.42 + 0.0006 * (0.12 - r) * 40.0, 0), plain(CUT.darkened(0.18 if r != 0.08 else 0.04)), Vector3.ZERO, 14)


static func _chair(root: Node3D) -> void:
	var up := wood(LOG, true)
	for x in [-0.2, 0.2]:
		tube(root, 0.027, 0.025, 0.42, Vector3(x, 0.21, 0.19), up, Vector3.ZERO, 8)
		tube(root, 0.027, 0.022, 0.92, Vector3(x, 0.45, -0.2), up, Vector3(-0.06, 0, 0), 8)
		log_x(root, 0.017, 0.4, Vector3(x, 0.18, 0), PI / 2.0)
	for z in [-0.19, 0.19]:
		log_x(root, 0.017, 0.4, Vector3(0, 0.25, z))
	for i in 4:
		box(root, Vector3(0.46, 0.025, 0.105), Vector3(0, 0.42, -0.165 + i * 0.112), wood(SAWN.darkened(0.08 * (i % 2))))
	for y in [0.62, 0.8]:
		box(root, Vector3(0.42, 0.09, 0.018), Vector3(0, y, -0.205 - (y - 0.45) * 0.06), wood(SAWN), Vector3(-0.06, 0, 0))


static func _table(root: Node3D) -> void:
	for x in [-0.5, 0.5]:
		for z in [-0.2, 0.2]:
			tube(root, 0.038, 0.034, 0.7, Vector3(x, 0.35, z), wood(LOG, true), Vector3.ZERO, 8)
		log_x(root, 0.022, 0.4, Vector3(x, 0.24, 0), PI / 2.0)
	log_x(root, 0.022, 1.0, Vector3(0, 0.24, 0))
	for i in 3:
		box(root, Vector3(1.18, 0.035, 0.185), Vector3(0, 0.72, -0.19 + i * 0.19), wood(SAWN.darkened(0.07 * (i % 2))))
	# a tin mug and a plate
	var tin := plain(Color(0.78, 0.8, 0.82), 0.4, 0.3)
	tube(root, 0.035, 0.038, 0.08, Vector3(0.32, 0.78, 0.06), tin)
	tube(root, 0.03, 0.03, 0.004, Vector3(0.32, 0.815, 0.06), plain(Color(0.2, 0.12, 0.07)))
	tube(root, 0.075, 0.1, 0.014, Vector3(-0.2, 0.745, 0.05), tin)


static func _chest(root: Node3D) -> void:
	for y in 3:
		for z in [-0.235, 0.235]:
			box(root, Vector3(0.82, 0.125, 0.025), Vector3(0, 0.09 + y * 0.13, z), wood(BOARD.darkened(0.06 * (y % 2))))
		for x in [-0.4, 0.4]:
			box(root, Vector3(0.45, 0.125, 0.025), Vector3(x, 0.09 + y * 0.13, 0), wood(BOARD.darkened(0.06 * (y % 2))), Vector3(0, PI / 2.0, 0))
	box(root, Vector3(0.8, 0.02, 0.45), Vector3(0, 0.05, 0), wood(FLOOR.darkened(0.2)))
	var iron := plain(IRON, 0.5, 0.5)
	for x in [-0.3, 0.3]:
		box(root, Vector3(0.045, 0.4, 0.006), Vector3(x, 0.22, 0.25), iron)
	var lid := Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0, 0.42, -0.245)
	root.add_child(lid)
	for i in 3:
		box(lid, Vector3(0.86, 0.03, 0.168), Vector3(0, 0.015, 0.082 + i * 0.17), wood(SAWN.darkened(0.08 * (i % 2))))
	for x in [-0.3, 0.3]:
		box(lid, Vector3(0.045, 0.006, 0.5), Vector3(x, 0.034, 0.25), iron)
	box(lid, Vector3(0.09, 0.09, 0.012), Vector3(0, -0.02, 0.505), iron)


## Two uprights with pegs; the rods lie across them, one over another.
static func _pegs(root: Node3D) -> void:
	for x in [-0.62, 0.62]:
		box(root, Vector3(0.09, 0.62, 0.025), Vector3(x, 1.55, 0.0125), wood(SAWN, true))
		for y in 3:
			tube(root, 0.013, 0.011, 0.13, Vector3(x, 1.33 + y * 0.2, 0.08), wood(LOG, true), Vector3(PI / 2.0 - 0.2, 0, 0), 8)


## Lays rods (ids) across the pegs, bottom to top.
static func hang_rods(root: Node3D, ids: Array) -> void:
	for i in ids.size():
		var id := StringName(ids[i])
		var r := DB.rod(id)
		if r == null:
			continue
		var fr := FishingRod.make(r, DB.reel(GameState.rod_reels.get(id, &"")), DB.line(GameState.rod_lines.get(id, &"mono_6")))
		var mid := fr.butt + fr.length * 0.42
		fr.basis = Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))   # (butt to the left; a spinning reel hangs under, the others sit on top)
		fr.position = Vector3(-mid, 1.37 + i * 0.2, 0.09)
		root.add_child(fr)


static func _shelf(root: Node3D, show: Array) -> void:
	box(root, Vector3(0.86, 0.028, 0.22), Vector3(0, 1.42, 0.115), wood(SAWN))
	for x in [-0.3, 0.3]:
		box(root, Vector3(0.03, 0.16, 0.025), Vector3(x, 1.33, 0.015), wood(LOG, true))
		box(root, Vector3(0.026, 0.026, 0.22), Vector3(x, 1.345, 0.09), wood(LOG), Vector3(-0.75, 0, 0))
	for i in show.size():
		var res: Resource = DB.gear.get(StringName(show[i]))
		if res == null:
			continue
		var m := Node3D.new()
		m.add_child(ItemView.model_for(res))
		var f := PackView.fitted(m, Vector3(0.23, 0.24, 0.18))
		var holder := Node3D.new()
		holder.add_child(f)
		holder.position = Vector3((i - 1) * 0.27, 1.436, 0.115)
		root.add_child(holder)


## A rag rug: rings of braid, no two colors running.
static func _rug(root: Node3D) -> void:
	var cols := [Color(0.5, 0.2, 0.17), Color(0.75, 0.66, 0.48), Color(0.24, 0.33, 0.42), Color(0.62, 0.5, 0.3), Color(0.33, 0.4, 0.28)]
	for i in 11:
		var k := 1.0 - i / 11.0
		var m := tube(root, 0.5, 0.5, 0.01, Vector3(0, 0.005 + i * 0.0007, 0), plain(cols[i % 5].darkened(0.08 * (i % 2)), 1.0), Vector3.ZERO, 40)
		m.scale = Vector3(lerpf(0.3, 1.44, k), 1, lerpf(0.06, 1.14, k))
