extends Node3D
## The detailed underwater half of the fishing view (IsoSlice): the bottom, what lies and
## grows on it, the water's light, and what can be made out behind the cast line.
##
## Only the lakes in MAPS look like this so far (`here`), and not under ice; the rest keep
## the plain version. The background is the real lake: the
## depths and cover on the map behind the cast, so it can be read like the rest of the slice.
##
## Everything that repeats is batched, and moves in its shader. Frame: IsoSlice's.

const MAPS := [&"turner_pond"]
const M := 0.6                 # slice units per meter for logs, stumps and rocks
const BACK := -4.9             # the open water at the very back
const ROWS := [0.69, 0.35, -0.05, -0.5, -1.0, -1.6, -2.3]   # z of the near bottom's rows
## The background: tiles behind the cast line, z, how far it climbs toward eye level, haze, size
const RIDGES := [[1.8, -2.7, 0.2, 0.42, 0.75], [3.4, -3.5, 0.38, 0.64, 0.52], [5.6, -4.3, 0.54, 0.8, 0.36]]
const COL := 10.0              # px between columns
const PARALLAX := 0.16
const SILT_CLOUDS := 8         # more than a lure can raise in the time one takes to fade

var sl: IsoSlice
var uw: UnderwaterView
var map: LakeMap
var _rng := RandomNumberGenerator.new()
var _lumps := FastNoiseLite.new()
var _line := Vector2.RIGHT
var _back := Vector2.UP
var _tiles_per_px := 0.0
var _mats: Array[ShaderMaterial] = []
var _weed_mat: ShaderMaterial
var _wood_mats := {}            # haze -> material
var _rock_mats := {}
var _ridges: Array[Node3D] = []
var _sheets: Array = []         # [x, depth slot] of every plant on the near bottom
var _batches := {}              # [mesh name, ridge] -> [[Transform3D], [Color], [Color custom]]
var _silt: Array[CPUParticles3D] = []   # taken in turn, so each cloud gets to fade on its own
var _silt_next := 0
var _wakes := {}               # fish -> where the water it moves has got to, and how hard
var _lure_down := false
static var _meshes := {}
static var on := true           # (tests turn it off to compare with the plain view)


static func here(uw_: UnderwaterView) -> bool:
	return on and not uw_.ice and GameState.map_id in MAPS


func build(slice: IsoSlice) -> void:
	sl = slice
	uw = slice.uw
	map = slice.iso.map
	_rng.seed = hash([Vector2i(uw._origin.round()), int(round(uw._line_dir.angle() * 20.0)), 21])
	_lumps.seed = 5
	_lumps.frequency = 0.55
	_line = uw._line_dir * uw.dir
	_back = Vector2(_line.y, -_line.x)
	_tiles_per_px = 1.0 / (LakeMap.TILE_METERS * uw.hppm)
	for i in RIDGES.size():
		var n := Node3D.new()
		add_child(n)
		_ridges.append(n)
	_build_column()
	_build_bed()
	for i in RIDGES.size():
		_build_ridge(i)
	_dress_line()
	_litter()
	_spawn_batches()
	_build_bubbles()
	_build_school()
	_build_silt()


# ------------------------------------------------------------ reading the lake

func _at(x: float, v: float) -> Vector2:
	return uw._origin / LakeMap.TILE + _line * ((x - uw.start_x) * _tiles_per_px) + _back * v


func _char(x: float, v: float) -> String:
	var q := _at(x, v)
	return map.char_at(Vector2i(floori(q.x), floori(q.y)))


func _depth(x: float, v: float) -> float:
	var q := _at(x, v)
	return map.depth_at(q * LakeMap.TILE) if map.is_water(Vector2i(floori(q.x), floori(q.y))) else 0.0


func _is_land(x: float) -> bool:
	return uw.depth_at_x(x) <= 0.05


## 1 right at a bank .. 0 a little way out from it.
func _by_land(x: float) -> float:
	for k in 16:
		if _is_land(x - k * 8.0) or _is_land(x + k * 8.0):
			return 1.0 - k / 16.0
	return 0.0


## How high the grass stands on the bank nearest here (its soil is banded by depth below that).
func _bank_top(x: float) -> float:
	for k in 17:
		for q: float in [x - k * 8.0, x + k * 8.0]:
			if _is_land(q):
				return sl.bank.near_y(q, IsoSlice.Z_FRONT)
	return 0.0


## The bottom's height on the cast line itself (what the lure lands on).
func _line_y(x: float) -> float:
	return IsoSlice.px(Vector2(x, sl._bed_top(clampf(x, 0.0, uw.world_w)))).y


## The near bottom: exactly the cast line's at z 0, and toward the real bottom behind it,
## without rising far enough to hide a fish back there.
func _bed_y(x: float, z: float) -> float:
	var y := _line_y(x)
	var k := smoothstep(0.1, 2.3, -z)
	if k > 0.0:
		y += clampf(-_depth(x, -z / 2.52) * uw.vppm * IsoSlice.S - y, -0.5, 0.3) * k
	return y + _lumps.get_noise_2d(x * 0.09, z * 2.4) * 0.07 * smoothstep(0.02, 0.4, absf(z - 0.0))


# ------------------------------------------------------------ materials

func _mat(file: String, more := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/%s.gdshader" % file)
	m.set_shader_parameter("shallow_color", uw.map_data.water_shallow.lightened(0.04))
	m.set_shader_parameter("deep_color", uw.map_data.water_deep)
	m.set_shader_parameter("floor_y", -(uw.world_h - 24.0 - UnderwaterView.SURF_Y) * IsoSlice.S)
	for k in more:
		m.set_shader_parameter(k, more[k])
	_mats.append(m)
	return m


func _add(mesh: Mesh, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ------------------------------------------------------------ water and bottom

func _build_column() -> void:
	var S := IsoSlice.S
	var x0 := -400.0 * S
	var x1 := (uw.world_w + 400.0) * S
	var bottom := -(uw.world_h + 40.0 - UnderwaterView.SURF_Y) * S
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(x0, 0, BACK), Vector3(x1, 0, BACK), Vector3(x1, bottom, BACK), Vector3(x0, 0, BACK), Vector3(x1, bottom, BACK), Vector3(x0, bottom, BACK)]:
		st.add_vertex(v)
	_add(st.commit(), _mat("slice_column"))
	# the water in front, down to the bottom's cut edge
	var ft := SurfaceTool.new()
	ft.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z := IsoSlice.Z_FRONT - 0.02
	var x := -IsoSlice.STEP * 20.0
	while x < uw.world_w + IsoSlice.STEP * 20.0:
		var x2 := x + COL
		if not _is_land(x) or not _is_land(x2):
			var a := Vector3(x * S, 0, z)
			var b := Vector3(x2 * S, 0, z)
			var c := Vector3(x2 * S, minf(_line_y(x2), 0.0), z)
			var d := Vector3(x * S, minf(_line_y(x), 0.0), z)
			for v in [a, b, c, a, c, d]:
				ft.set_uv(Vector2(0, 0.0 if v.y == 0.0 else 1.0))
				ft.add_vertex(v)
		x = x2
	_add(ft.commit(), _mat("slice_front", {"murk": lerpf(0.42, 0.2, clampf(uw.clarity, 0.0, 1.0))}))
	# the waterline along the cut
	var line := BoxMesh.new()
	line.size = Vector3((uw.world_w + 48.0) * S, 0.012, 0.01)
	var lmat := sl._water_mat(0.5, true)
	lmat.vertex_color_use_as_albedo = false
	lmat.albedo_color = Color(0.85, 0.92, 0.9, 0.5)
	_add(line, lmat).position = Vector3(uw.world_w * 0.5 * S, 0.0, IsoSlice.Z_FRONT)


func _build_bed() -> void:
	var S := IsoSlice.S
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom := -(uw.world_h + 40.0 - UnderwaterView.SURF_Y) * S
	var x := -IsoSlice.STEP * 20.0
	var step := IsoSlice.STEP * 2.0
	var next: Array = []      # the far side of one column is the near side of the next
	while x < uw.world_w + IsoSlice.STEP * 20.0:
		var x2 := x + step
		if not _is_land(x) or not _is_land(x2):   # (up to and behind the bank on either side)
			var ya := []
			var yb := []
			for z: float in ROWS:
				if next.is_empty():
					ya.append(Vector3(x * S, _bed_y(x, z), z))
				yb.append(Vector3(x2 * S, _bed_y(x2, z), z))
			if not next.is_empty():
				ya = next
			next = yb
			for r in ROWS.size() - 1:
				var h := Color(0, 0.4 * smoothstep(0.0, 2.3, -ROWS[r]), 0)
				var h2 := Color(0, 0.4 * smoothstep(0.0, 2.3, -ROWS[r + 1]), 0)
				for v in [[ya[r + 1], h2], [yb[r + 1], h2], [yb[r], h], [ya[r + 1], h2], [yb[r], h], [ya[r], h]]:
					st.set_color(v[1])
					st.set_uv(Vector2.ZERO)
					st.add_vertex(v[0])
			var a: Vector3 = ya[0]
			var b: Vector3 = yb[0]
			var top_a := _bank_top(x)
			var top_b := _bank_top(x2)
			for v: Vector3 in [a, b, Vector3(b.x, bottom, b.z), a, Vector3(b.x, bottom, b.z), Vector3(a.x, bottom, a.z)]:
				st.set_color(Color(1, 0, _by_land(v.x / S)))
				st.set_uv(Vector2(top_a if v.x == a.x else top_b, (a.y if v.x == a.x else b.y) - v.y))
				st.add_vertex(v)
		else:
			next = []
		x = x2
	st.generate_normals()
	_add(st.commit(), _mat("slice_bed"))


## One layer of the bottom farther back, with its own weeds and wood, half lost in the water.
func _build_ridge(i: int) -> void:
	var S := IsoSlice.S
	var r: Array = RIDGES[i]
	var bottom := -(uw.world_h + 40.0 - UnderwaterView.SURF_Y) * S
	var from := -240.0
	var n := int((uw.world_w + 480.0) / COL) + 1
	var raw := PackedFloat32Array()
	for k in n + 1:
		raw.append(-_depth(from + k * COL, r[0]) * uw.vppm * S)
	var ys := PackedFloat32Array()
	for k in n + 1:
		var sum := 0.0
		for j in range(-4, 5):
			sum += raw[clampi(k + j, 0, n)]
		var y := lerpf(sum / 9.0, -0.55, r[2])
		ys.append(minf(y + _lumps.get_noise_2d(k * 0.55, i * 40.0) * 0.16, -0.1))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hz := Color(0, r[3], 0)
	var hz2 := Color(0, minf(float(r[3]) + 0.12, 0.96), 0)
	for k in n:
		var x0 := (from + k * COL) * S
		var x1 := (from + (k + 1) * COL) * S
		var a := Vector3(x0, ys[k], r[1])
		var b := Vector3(x1, ys[k + 1], r[1])
		var c := Vector3(x1, ys[k + 1] - 1.0, float(r[1]) + 0.55)
		var d := Vector3(x0, ys[k] - 1.0, float(r[1]) + 0.55)
		for v in [[a, hz], [b, hz], [c, hz2], [a, hz], [c, hz2], [d, hz2]]:
			st.set_color(v[1])
			st.set_uv(Vector2.ZERO)
			st.add_vertex(v[0])
		for v in [d, c, Vector3(x1, bottom, c.z), d, Vector3(x1, bottom, c.z), Vector3(x0, bottom, d.z)]:
			st.set_color(hz2)
			st.set_uv(Vector2.ZERO)
			st.add_vertex(v)
		# what the map has growing or lying there
		var x := from + (k + 0.5) * COL
		var y := (ys[k] + ys[k + 1]) * 0.5
		var size: float = r[4]
		var room := -y - 0.12
		match _char(x, r[0]):
			"v", "g":
				for j in 2:
					_weed(i, Vector3(x * S + _rng.randf_range(-0.1, 0.1), y - 0.03, float(r[1]) + _rng.randf_range(0.0, 0.12)), room, size, r[3])
			"l":
				if k % 2 == 0:
					_weed(i, Vector3(x * S, y - 0.03, r[1]), room, size, r[3], "ribbon2")
			"q":
				if k % 4 == 0:
					_wood(_ridges[i], "brush%d" % (k % 3), Vector3(x * S, y - 0.04, r[1]), _rng.randf_range(-0.3, 0.3), size * minf(1.0, room / (1.5 * size)), r[3])
			"x":
				if k % 6 == 0:
					_wood(_ridges[i], "stump%d" % (k % 2), Vector3(x * S, y - 0.03, r[1]), _rng.randf() * TAU, size, r[3])
			"o":
				if k % 11 == 0:
					_wood(_ridges[i], "log%d" % (k % 2), Vector3(x * S, y + 0.02, r[1]), _rng.randf_range(-0.4, 0.4), size, r[3])
			"r", "k":
				if k % 2 == 0:
					_rock(_ridges[i], Vector3(x * S, y, r[1]), _rng.randf_range(0.12, 0.3) * size, r[3])
			_:
				if _rng.randf() < 0.22 + 0.7 * _lumps.get_noise_2d(k * 0.35, 90.0 + i * 30.0):   # (thin patches the map is too coarse to show)
					_weed(i, Vector3(x * S, y - 0.03, r[1]), minf(room, _rng.randf_range(0.35, 1.1) * size * 1.6), size, r[3])
	st.generate_normals()
	_add(st.commit(), _mat("slice_bed"), _ridges[i])


# ------------------------------------------------------------ on the cast line

func _dress_line() -> void:
	var S := IsoSlice.S
	var x := 0.0
	var run := 0       # steps since this kind of cover began
	var last := ""
	while x <= uw.world_w:
		var cv := uw.cover_at_x(x)
		var ch := _char(x, 0.0)
		var kind := cv if cv != "wood" else (ch if ch in ["q", "o", "x"] else "o")
		run = run + 1 if kind == last else 0
		last = kind
		if _is_land(x):
			x += IsoSlice.STEP
			continue
		match kind:
			"weeds":
				for k in 2:
					var z := _sheet(x * S)
					var y := _bed_y(x, z)
					_weed(-1, Vector3((x + _rng.randf_range(-4, 4)) * S, y - 0.02, z), -y - _rng.randf_range(0.1, 0.45), 1.0, 0.0)
			"lily":
				if run % 2 == 0:
					_lily(x)
			"rock":
				if run % 2 == 0:
					var z := _rng.randf_range(-1.5, 0.35)
					_rock(self, Vector3(x * S, _bed_y(x, z), z), _rng.randf_range(0.1, 0.27), 0.0)
			"q":
				if run % 14 == 1:
					var z := _rng.randf_range(-1.1, -0.45)
					var y := _bed_y(x, z)
					# (its trunk end is toward the bank it fell from, and it lies along the slope)
					var shore := 1.0 if uw.dir < 0.0 else -1.0
					var tree := _wood(self, "brush%d" % _rng.randi_range(0, 2), Vector3(x * S, y - 0.02, z), 0.0, clampf(-y / 1.35, 0.35, 1.3), 0.0)
					var slope := clampf(atan2(_bed_y(x + 45.0, z) - _bed_y(x - 45.0, z), 90.0 * S), -0.6, 0.6)
					tree.basis = Basis(Vector3(0, 0, 1), slope) * Basis(Vector3.UP, (0.0 if shore > 0.0 else PI) + _rng.randf_range(-0.3, 0.3)) * Basis.from_scale(tree.scale)
			"o":
				if run % 24 == 2:
					var z := _rng.randf_range(-1.0, -0.35)
					var tilt := atan2(_bed_y(x + 30.0, z) - _bed_y(x - 30.0, z), 60.0 * S)
					var log := _wood(self, "log%d" % _rng.randi_range(0, 1), Vector3(x * S, _bed_y(x, z) + 0.06, z), _rng.randf_range(-0.3, 0.3), 1.0, 0.0)
					log.rotation.z = tilt
			"x":
				if run % 13 == 2:
					var z := _rng.randf_range(-1.2, -0.1)
					_wood(self, "stump%d" % _rng.randi_range(0, 1), Vector3(x * S, _bed_y(x, z) - 0.03, z), _rng.randf() * TAU, _rng.randf_range(0.8, 1.2), 0.0)
		x += IsoSlice.STEP


## Small things on any bottom: low plants, a few stones and lost sticks.
func _litter() -> void:
	var S := IsoSlice.S
	var x := 0.0
	while x <= uw.world_w:
		if not _is_land(x):
			if _rng.randf() < 0.42:
				var z := _rng.randf_range(-1.9, 0.62)
				_low(Vector3((x + _rng.randf_range(-3, 3)) * S, _bed_y(x, z) - 0.01, z), _rng.randf_range(0.6, 1.5))
			if _rng.randf() < 0.05:
				var z := _rng.randf_range(-1.7, 0.45)
				_rock(self, Vector3(x * S, _bed_y(x, z), z), _rng.randf_range(0.04, 0.13), 0.0)
			if _rng.randf() < 0.025:
				var z := _rng.randf_range(-1.6, 0.3)
				_wood(self, "stick", Vector3(x * S, _bed_y(x, z) + 0.02, z), _rng.randf() * TAU, _rng.randf_range(0.6, 1.1), 0.0)
			if _rng.randf() < 0.035 and uw.cover_at_x(x) == "":   # a lone plant out on the flat
				var z := _sheet(x * S)
				var y := _bed_y(x, z)
				_weed(-1, Vector3(x * S, y - 0.02, z), minf(-y - 0.3, _rng.randf_range(0.5, 1.2)), 1.0, 0.0)
		x += 6.0


## A depth for a plant that none of its neighbours stand at, so they sway and get shoved
## past each other without touching. Never the cast line's own depth, where the fish swim.
func _sheet(x: float) -> float:
	var order := range(12)
	for i in 12:
		var j := _rng.randi_range(i, 11)
		var o = order[i]
		order[i] = order[j]
		order[j] = o
	var best: int = order[0]
	var best_d := -1.0
	for s: int in order:
		var d := 9.0
		for q in _sheets:
			if q[1] == s:
				d = minf(d, absf(float(q[0]) - x))
		if d > best_d:
			best_d = d
			best = s
		if d >= 0.9:
			break
	_sheets.append([x, best])
	return 0.24 + best * 0.15 if best < 2 else -0.22 - (best - 2) * 0.16


const WEED_COLORS := {
	"coon": Color(0.21, 0.34, 0.09), "ribbon": Color(0.27, 0.39, 0.1), "leafy": Color(0.36, 0.34, 0.1)}

## A water plant `room` tall at most, rooted at `p`.
func _weed(ridge: int, p: Vector3, room: float, size: float, haze: float, only := "") -> void:
	if room < 0.12:
		return
	# the kinds grow in patches, not evenly mixed
	var patch := _lumps.get_noise_2d(p.x * 1.1, 200.0 + p.z * 0.6) + _rng.randf_range(-0.25, 0.25)
	var kind := "coon" if patch < -0.08 else ("ribbon" if patch < 0.16 else "leafy")
	var want := room / size
	var tall := 1 if want < 1.4 else (2 if want < 2.4 else 3)
	var name := "%s%d" % [kind, tall] if only == "" else only
	if only != "":
		kind = "ribbon"
	var s := minf(want / float(name.right(1).to_int()), 1.25) * _rng.randf_range(0.72, 1.0)
	var w := size * _rng.randf_range(0.85, 1.2)
	var tint: Color = WEED_COLORS[kind]
	tint = tint.lerp(Color(0.33, 0.24, 0.09), _rng.randf() * 0.35).lightened(_rng.randf() * 0.08)
	_put(name, ridge, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(w, s * size, w)), p), tint, Color(_rng.randf(), 1.0 * size, haze, 0))


func _low(p: Vector3, s: float) -> void:
	_put("low", -1, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p),
			Color(0.17, 0.23, 0.07).lerp(Color(0.27, 0.2, 0.08), _rng.randf() * 0.7), Color(_rng.randf(), 0.25, clampf(-p.z * 0.12, 0.0, 0.3), 0))


## A pad on top, its stem curving down to the bottom, and sometimes a flower.
func _lily(x: float) -> void:
	var S := IsoSlice.S
	for k in 2:
		var z := _rng.randf_range(-2.2, 0.55)
		var px := (x + _rng.randf_range(-6, 6)) * S
		var r := _rng.randf_range(0.12, 0.23)
		var y := _bed_y(x, z)
		var turn := _rng.randf() * TAU
		_put("pad", -1, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(r, r, r)), Vector3(px, 0.012 + _rng.randf() * 0.012, z)),
				Color(0.2, 0.34, 0.09).lerp(Color(0.34, 0.33, 0.1), _rng.randf() * 0.5), Color(_rng.randf(), 0, 0, 0))
		if y < -0.15:
			_put("stem", -1, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(minf(-y, 1.0), -y, minf(-y, 1.0))), Vector3(px, y, z)), Color(0.3, 0.2, 0.1), Color(0, 0, 0, 0))
		if _rng.randf() < 0.14:
			_put("flower", -1, Transform3D(Basis(Vector3.UP, turn), Vector3(px + r * 0.8, 0.02, z + 0.05)), Color(0.86, 0.84, 0.78), Color(0, 0, 0, 0))


func _put(mesh: String, ridge: int, t: Transform3D, tint: Color, custom: Color) -> void:
	var key := [mesh, ridge]
	if not _batches.has(key):
		_batches[key] = [[], [], []]
	var b: Array = _batches[key]
	b[0].append(t)
	b[1].append(tint)
	b[2].append(custom)


func _multi(mesh: Mesh, b: Array, mat: Material, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = b[0].size()
	for i in b[0].size():
		mm.set_instance_transform(i, b[0][i])
		mm.set_instance_color(i, b[1][i])
		mm.set_instance_custom_data(i, b[2][i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _spawn_batches() -> void:
	_weed_mat = _mat("slice_weed")
	for key in _batches:
		_multi(_mesh(key[0]), _batches[key], _weed_mat, self if key[1] < 0 else _ridges[key[1]])
	_batches.clear()


func _wood(parent: Node3D, mesh: String, p: Vector3, yaw: float, size: float, haze: float) -> MeshInstance3D:
	if not _wood_mats.has(haze):
		_wood_mats[haze] = _mat("slice_cover", {"haze": haze})
	var mi := _add(_mesh(mesh), _wood_mats[haze], parent)
	mi.position = p
	mi.rotation.y = yaw
	mi.scale = Vector3.ONE * size
	if haze == 0.0:
		LookMask.tag(mi)
	return mi


func _rock(parent: Node3D, p: Vector3, r: float, haze: float) -> void:
	if not _rock_mats.has(haze):
		_rock_mats[haze] = _mat("slice_cover", {"haze": haze, "rock": 1.0})
	var mi := _add(_mesh("rock%d" % _rng.randi_range(0, 2)), _rock_mats[haze], parent)
	mi.position = p + Vector3(0, r * 0.2, 0)
	mi.rotation.y = _rng.randf() * TAU
	mi.scale = Vector3.ONE * r


# ------------------------------------------------------------ what moves

func _build_bubbles() -> void:
	var b := [[], [], []]
	for v in clampi(int(uw.world_w / 130.0), 3, 8):
		var x := _rng.randf_range(20.0, uw.world_w - 20.0)
		if _is_land(x):
			continue
		var z := _rng.randf_range(-1.5, 0.4)
		var y := _bed_y(x, z)
		for k in 7:
			b[0].append(Transform3D(Basis.IDENTITY, Vector3(x * IsoSlice.S + _rng.randf_range(-0.05, 0.05), y, z)))
			b[1].append(Color.WHITE)
			b[2].append(Color(k * 0.045 + _rng.randf() * 0.02, -y, _rng.randf_range(0.012, 0.032), float(v)))
	if b[0].is_empty():
		return
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	# (they climb far from where they start: always draw them)
	_multi(q, b, _mat("slice_bubbles"), self).extra_cull_margin = 10.0


## A school of small fry and a couple of bigger shapes, far back between the ridges.
func _build_school() -> void:
	var b := [[], [], []]
	var S := IsoSlice.S
	var wide := uw.world_w * S + 6.0
	var low := -(uw.world_h - 24.0 - UnderwaterView.SURF_Y) * S
	for sc in 2:
		var mid := low * _rng.randf_range(0.22, 0.4)
		var z: float = [-2.5, -3.2][sc]
		var go := _rng.randf_range(0.12, 0.2) * (1.0 if sc == 0 else -1.0)
		var off := _rng.randf_range(-2.0, 2.0)
		for k in 11:
			var s := _rng.randf_range(0.13, 0.2) * (1.0 - 0.25 * sc)
			b[0].append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), Vector3(uw.world_w * 0.5 * S + off + _rng.randf_range(-0.8, 0.8), mid + _rng.randf_range(-0.28, 0.28), z)))
			b[1].append(Color.WHITE)
			b[2].append(Color(_rng.randf(), go, wide, 0.45 + 0.2 * sc))
	for k in 2:
		b[0].append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.42, 0.55)), Vector3(uw.world_w * 0.5 * S + _rng.randf_range(-3, 3), low * _rng.randf_range(0.45, 0.6), -3.3)))
		b[1].append(Color.WHITE)
		b[2].append(Color(_rng.randf(), _rng.randf_range(0.07, 0.11) * (1.0 if k == 0 else -1.0), wide, 0.72))
	_multi(_mesh("fish"), b, _mat("slice_school"), self).extra_cull_margin = 20.0


func _build_silt() -> void:
	_silt.clear()
	var puff := CPUParticles3D.new()
	puff.emitting = false
	puff.one_shot = true
	puff.amount = 16
	puff.lifetime = 2.6
	puff.explosiveness = 0.92
	puff.direction = Vector3.UP
	puff.spread = 78.0
	puff.gravity = Vector3(0.02, -0.015, 0)
	puff.initial_velocity_min = 0.08
	puff.initial_velocity_max = 0.3
	puff.damping_min = 0.14
	puff.damping_max = 0.24
	puff.scale_amount_min = 0.5
	puff.scale_amount_max = 1.1
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(1, 1.0))
	puff.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.5))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	puff.color_ramp = fade
	var q := QuadMesh.new()
	q.size = Vector2(0.24, 0.24)
	q.material = silt_mat()
	puff.mesh = q
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.visible = false
	for i in SILT_CLOUDS:
		var p := puff if i == 0 else puff.duplicate() as CPUParticles3D
		add_child(p)
		_silt.append(p)


static func silt_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 0.9))
	gr.set_color(1, Color(1, 1, 1, 0.0))
	g.gradient = gr
	g.width = 32
	g.height = 32
	m.albedo_texture = g
	return m


## Each frame: the hour's light, fish brushing through the weeds, a puff where the lure lands.
func tick(lum: float) -> void:
	var sun := clampf(sl.iso.sun.light_energy, 0.0, 1.0) * WorldClock.daylight()
	if WorldClock.weather in [&"overcast", &"rain", &"foggy"]:
		sun *= 0.25
	for m in _mats:
		m.set_shader_parameter("lum", lum)
		m.set_shader_parameter("sun", sun)
	# (the water follows a fish a little late, so one hanging there twitching doesn't shake the weeds)
	var push := PackedVector4Array()
	var dt := get_process_delta_time()
	var ease := 1.0 - exp(-dt * 7.0) if dt > 0.0 else 1.0
	for f in uw.fish:
		if push.size() < 7 and is_instance_valid(f) and sl.fish_models.has(f):
			var p: Vector3 = (sl.fish_models[f] as Node3D).position + IsoSlice.HOME
			var w: Vector4 = _wakes.get(f, Vector4(p.x, p.y, p.z, 0.0))
			w = w.lerp(Vector4(p.x, p.y, p.z, 1.0), ease)
			_wakes[f] = w
			push.append(w)
	var lp := IsoSlice.px(uw.lure_pos) + IsoSlice.HOME
	push.append(Vector4(lp.x, lp.y, lp.z, 0.5))
	while push.size() < 8:
		push.append(Vector4(0, 50, 0, 0))
	_weed_mat.set_shader_parameter("pushers", push)
	# the layers behind slide a little slower than the view does
	var off := (sl._mid_px.x - uw.world_w * 0.5) * IsoSlice.S * PARALLAX
	for i in _ridges.size():
		_ridges[i].position.x = off * float(i + 1) / _ridges.size()
	if uw.phase != UnderwaterView.Phase.CAST:
		var gap := uw.bottom_y(uw.lure_pos.x) - uw.lure_pos.y
		if gap < 6.0 and not _lure_down:
			var puff := _silt[_silt_next]
			_silt_next = (_silt_next + 1) % _silt.size()
			puff.visible = true
			puff.position = IsoSlice.px(Vector2(uw.lure_pos.x, uw.bottom_y(uw.lure_pos.x)), 0.05)
			puff.color = (uw.map_data.water_shallow as Color).lightened(0.12) * Color(lum, lum, lum, 1.0)
			puff.restart()
		_lure_down = gap < (12.0 if _lure_down else 6.0)


# ------------------------------------------------------------ meshes (built once, then shared)

const NAMES := ["coon1", "coon2", "coon3", "ribbon1", "ribbon2", "ribbon3", "leafy1", "leafy2", "leafy3", "low", "pad", "stem", "flower",
		"fish", "log0", "log1", "stump0", "stump1", "brush0", "brush1", "brush2", "stick", "rock0", "rock1", "rock2"]

## Called as the world loads, so the first cast doesn't pay for them.
static func warm() -> void:
	if GameState.map_id in MAPS:
		for n: String in NAMES:
			_mesh(n)

static func _mesh(name: String) -> Mesh:
	if _meshes.has(name):
		return _meshes[name]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var kind := name.rstrip("0123456789")
	var num := name.right(1).to_int()
	match kind:
		"coon": _coontail(st, rng, float(num))
		"ribbon": _ribbons(st, rng, float(num))
		"leafy": _leafy(st, rng, float(num))
		"low": _low_tuft(st, rng)
		"pad": _pad(st)
		"stem": _stem(st)
		"flower": _flower(st)
		"fish": _fish(st)
		"log": _log(st, rng)
		"stump": _stump(st, rng)
		"brush": _brush(st, rng)
		"stick": _limb(st, rng, Vector3(-0.35, 0, 0), Vector3(1, 0.06, 0.1).normalized(), 0.7, 0.022, 1)
		"rock": _boulder(st, rng, num)
	_meshes[name] = st.commit()
	return _meshes[name]


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ta: float, tb: float, tc: float, shade := 1.0) -> void:
	st.set_color(Color(shade, shade, shade))
	st.set_normal(Vector3.UP)
	for v in [[a, ta], [b, tb], [c, tc]]:
		st.set_uv(Vector2(0, v[1]))
		st.add_vertex(v[0])


## Coontail: a limp stem ringed all the way up with fine forked leaves, thickest at the tip.
static func _coontail(st: SurfaceTool, rng: RandomNumberGenerator, tall: float) -> void:
	for s in 4:
		var a0 := TAU * s / 4.0 + rng.randf()
		var out := Vector3(cos(a0), 0, sin(a0)) * rng.randf_range(0.06, 0.2)
		var h := tall * rng.randf_range(0.5, 1.0)
		var n := int(h / 0.062)
		var prev := out * 0.3
		for k in range(1, n + 1):
			var t := float(k) / n
			var at := out * (0.3 + t) + Vector3(sin(t * (2.5 + s) + a0) * 0.075, t * h + rng.randf_range(-0.012, 0.012), cos(t * 4.0 + a0) * 0.05)
			var ty := at.y / tall
			_tri(st, prev + Vector3(-0.007, 0, 0), prev + Vector3(0.007, 0, 0), at, ty, ty, ty, 0.6)
			var r := 0.078 * (0.7 + 0.45 * t) * rng.randf_range(0.75, 1.15) * (1.0 - smoothstep(0.93, 1.02, t) * 0.4)
			for j in 8:
				var a := TAU * j / 8.0 + k * 0.7
				var d := Vector3(cos(a), 0, sin(a))
				var side := Vector3(-d.z, 0, d.x) * 0.009
				_tri(st, at - side, at + side, at + d * r * rng.randf_range(0.8, 1.15) + Vector3(0, r * rng.randf_range(0.5, 1.5), 0), ty, ty, minf(ty + 0.05, 1.0), rng.randf_range(0.8, 1.25))
			prev = at


## Tape grass: long flat ribbons from one crown.
static func _ribbons(st: SurfaceTool, rng: RandomNumberGenerator, tall: float) -> void:
	for k in 8:
		var a := TAU * k / 8.0 + rng.randf() * 0.5
		var d := Vector3(cos(a), 0, sin(a))
		var h := tall * rng.randf_range(0.5, 1.0)
		var reach := rng.randf_range(0.05, 0.24)
		var w := rng.randf_range(0.014, 0.022)
		var shade := rng.randf_range(0.75, 1.25)
		var turn := rng.randf_range(-1.2, 1.2)
		var pa := Vector3.ZERO
		var pb := Vector3.ZERO
		var n := 5 + int(tall) * 2
		for j in n + 1:
			var t := float(j) / n
			var c := d * reach * t * t + Vector3(sin(t * 4.0 + a) * 0.03, t * h, 0)
			var sd := Vector3(cos(a + PI / 2 + turn * t), 0, sin(a + PI / 2 + turn * t)) * w * (1.0 - pow(t, 5.0) * 0.8)
			if j > 0:
				var t0 := (t - 1.0 / n) * h / tall
				var t1 := t * h / tall
				_tri(st, pa, pb, c + sd, t0, t0, t1, shade)
				_tri(st, pa, c + sd, c - sd, t0, t1, t1, shade)
			pa = c - sd
			pb = c + sd


## Pondweed ("cabbage"): broad wavy leaves up a stem.
static func _leafy(st: SurfaceTool, rng: RandomNumberGenerator, tall: float) -> void:
	for s in 2:
		var a0 := rng.randf() * TAU
		var out := Vector3(cos(a0), 0, sin(a0)) * rng.randf_range(0.03, 0.12)
		var h := tall * rng.randf_range(0.75, 1.0)
		var n := int(h / 0.12)
		var prev := Vector3.ZERO
		for k in range(1, n + 1):
			var t := float(k) / n
			var at := out * t + Vector3(sin(t * 4.0 + a0) * 0.04, t * h, 0)
			var ty := at.y / tall
			_tri(st, prev + Vector3(-0.007, 0, 0), prev + Vector3(0.007, 0, 0), at, ty, ty, ty, 0.55)
			var a := k * 2.4 + a0
			var d := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-d.z, 0, d.x)
			var l := rng.randf_range(0.13, 0.2) * (1.0 - 0.35 * t)
			var mid := at + d * l * 0.5 + Vector3(0, l * 0.42, 0)
			var tip := at + d * l + Vector3(0, l * 0.3, 0)
			var w := side * l * 0.2
			var sh := rng.randf_range(0.8, 1.2)
			_tri(st, at, mid - w, mid, ty, ty, ty, sh * 0.85)
			_tri(st, at, mid, mid + w, ty, ty, ty, sh * 1.1)
			_tri(st, mid - w, tip, mid, ty, ty, ty, sh * 0.9)
			_tri(st, mid, tip, mid + w, ty, ty, ty, sh * 1.15)
			prev = at


static func _low_tuft(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	for k in 13:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x) * 0.009
		var h := rng.randf_range(0.05, 0.15)
		var base := d * rng.randf() * 0.05
		_tri(st, base - side, base + side, base + d * rng.randf_range(0.03, 0.09) + Vector3(0, h, 0), 0.2, 0.2, 1.0, rng.randf_range(0.75, 1.3))


static func _pad(st: SurfaceTool) -> void:
	var n := 18
	for k in n:
		var a := lerpf(0.16, TAU - 0.16, float(k) / n)
		var b := lerpf(0.16, TAU - 0.16, float(k + 1) / n)
		var ra := 1.0 + 0.035 * sin(a * 5.0)
		var rb := 1.0 + 0.035 * sin(b * 5.0)
		var pa := Vector3(cos(a), 0.03 * sin(a * 3.0), sin(a))
		var pb := Vector3(cos(b), 0.03 * sin(b * 3.0), sin(b))
		var shade := 1.0 if k % 2 == 0 else 0.88   # the veins
		_tri(st, Vector3.ZERO, pa * 0.7, pb * 0.7, 0.5, 0.75, 0.75, shade)
		_tri(st, pa * 0.7, pa * ra, pb * rb, 0.75, 1.0, 1.0, shade)
		_tri(st, pa * 0.7, pb * rb, pb * 0.7, 0.75, 1.0, 0.75, shade)


static func _stem(st: SurfaceTool) -> void:
	var prev := Vector3(0.28, 0, 0.1)
	for k in range(1, 9):
		var t := k / 8.0
		var at := Vector3(0.28 * pow(1.0 - t, 2.0) + 0.03 * sin(t * 6.0), t, 0.1 * (1.0 - t))
		for s in [Vector3(0.008, 0, 0), Vector3(0, 0, 0.008)]:
			_tri(st, prev - s, prev + s, at + s, t, t, t)
			_tri(st, prev - s, at + s, at - s, t, t, t)
		prev = at


static func _flower(st: SurfaceTool) -> void:
	for ring in 2:
		for k in 8:
			var a := TAU * k / 8.0 + ring * 0.4
			var d := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-d.z, 0, d.x) * 0.018
			var tip := d * (0.075 - ring * 0.025) + Vector3(0, 0.04 + ring * 0.025, 0)
			_tri(st, d * 0.01 - side, d * 0.01 + side, tip, 0.8, 0.8, 1.0, 1.0 - ring * 0.05)


static func _fish(st: SurfaceTool) -> void:
	var top := [Vector2(0.5, 0.0), Vector2(0.3, 0.1), Vector2(0.05, 0.15), Vector2(-0.2, 0.08), Vector2(-0.34, 0.025)]
	for k in top.size() - 1:
		var a: Vector2 = top[k]
		var b: Vector2 = top[k + 1]
		for q in [[a, b, Vector2(b.x, -b.y * 0.9)], [a, Vector2(b.x, -b.y * 0.9), Vector2(a.x, -a.y * 0.9)]]:
			_tri(st, Vector3(q[0].x, q[0].y, 0), Vector3(q[1].x, q[1].y, 0), Vector3(q[2].x, q[2].y, 0), 0, 0, 0)
	_tri(st, Vector3(-0.32, 0, 0), Vector3(-0.52, 0.12, 0), Vector3(-0.44, 0, 0), 0, 0, 0)
	_tri(st, Vector3(-0.32, 0, 0), Vector3(-0.44, 0, 0), Vector3(-0.52, -0.12, 0), 0, 0, 0)


## A round length of wood along `pts`, knobbly and tapering, its end broken off ragged.
static func _tube(st: SurfaceTool, rng: RandomNumberGenerator, pts: Array, radii: Array, segs: int, snapped := true) -> void:
	var rings: Array = []
	var norms: Array = []
	var up := Vector3.UP
	var run := 0.0
	var along: Array = []
	var ph := rng.randf() * 10.0
	for i in pts.size():
		var d: Vector3 = ((pts[mini(i + 1, pts.size() - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		if absf(d.dot(up)) > 0.9:
			up = Vector3.RIGHT
		var sx := d.cross(up).normalized()
		var sy := sx.cross(d).normalized()
		var ring: Array = []
		var nr: Array = []
		if i > 0:
			run += (pts[i] as Vector3).distance_to(pts[i - 1])
		along.append(run)
		for k in segs + 1:
			var a := TAU * (k % segs) / segs
			var o := sx * cos(a) + sy * sin(a)
			var r: float = radii[i] * (1.0 + 0.13 * sin(a * 3.0 + run * 4.0 + ph) + 0.08 * sin(a * 5.0 - run * 9.0))
			ring.append((pts[i] as Vector3) + o * r)
			nr.append(o)
		rings.append(ring)
		norms.append(nr)
	for i in pts.size() - 1:
		for k in segs:
			for v in [[i, k], [i + 1, k], [i + 1, k + 1], [i, k], [i + 1, k + 1], [i, k + 1]]:
				st.set_color(Color(0, 0, 0))
				st.set_normal(norms[v[0]][v[1]])
				st.set_uv(Vector2(float(v[1]) / segs, along[v[0]]))
				st.add_vertex(rings[v[0]][v[1]])
	if not snapped:
		return
	for e in [0, pts.size() - 1]:
		var d: Vector3 = ((pts[e] as Vector3) - (pts[1 if e == 0 else e - 1] as Vector3)).normalized()
		var mid: Vector3 = pts[e] - d * float(radii[e]) * 0.25
		for k in segs:
			var jag := d * float(radii[e]) * (0.9 if k % 3 == 0 else 0.25)
			for v in [[mid, 0.0], [rings[e][k] + jag, 1.0], [rings[e][k + 1], 1.0]]:
				st.set_color(Color(1, 0, 0))
				st.set_normal(d)
				st.set_uv(Vector2(float(k) / segs, v[1]))
				st.add_vertex(v[0])


## A branch that wanders, thins and splits `splits` more times.
static func _limb(st: SurfaceTool, rng: RandomNumberGenerator, from: Vector3, dir: Vector3, length: float, r: float, splits: int) -> void:
	var pts: Array = [from]
	var radii: Array = [r]
	var d := dir
	var n := 5
	for k in range(1, n + 1):
		d = (d + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.8, 0.9), rng.randf_range(-1, 1)) * 0.17).normalized()
		pts.append((pts[-1] as Vector3) + d * length / n)
		radii.append(r * lerpf(1.0, 0.35, float(k) / n))
	_tube(st, rng, pts, radii, 9 if r > 0.06 else (6 if r > 0.02 else 4), r > 0.018)
	if splits <= 0:
		return
	for k in rng.randi_range(2, 4):
		var i := rng.randi_range(1, n - 1)
		var out := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1.0), rng.randf_range(-1, 1)).normalized()
		_limb(st, rng, pts[i], (d * 0.7 + out).normalized(), length * rng.randf_range(0.35, 0.6), float(radii[i]) * 0.62, splits - 1)


static func _log(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	var pts: Array = []
	var radii: Array = []
	for k in 13:
		var t := k / 12.0
		pts.append(Vector3(lerpf(-1.25, 1.25, t), sin(t * 3.0) * 0.05, sin(t * 4.2 + 1.0) * 0.05))
		radii.append(lerpf(0.15, 0.095, t))
	_tube(st, rng, pts, radii, 14)
	for k in 5:   # the stubs of its limbs
		var i := rng.randi_range(3, 11)
		_limb(st, rng, pts[i], Vector3(rng.randf_range(0.2, 0.8), rng.randf_range(0.3, 1.0), rng.randf_range(-0.8, 0.8)).normalized(), rng.randf_range(0.18, 0.55), 0.04, 1 if k < 2 else 0)


static func _stump(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(0.42, 0.62)
	var pts: Array = []
	var radii: Array = []
	for k in 8:
		var t := k / 7.0
		pts.append(Vector3(0.03 * sin(t * 3.0), t * h, 0.02 * t))
		radii.append(0.15 + 0.13 * pow(1.0 - t, 3.0))
	_tube(st, rng, pts, radii, 14)
	for k in 7:   # roots gripping the bottom
		var a := TAU * k / 7.0 + rng.randf() * 0.5
		var d := Vector3(cos(a), 0, sin(a))
		var l := rng.randf_range(0.3, 0.55)
		_tube(st, rng, [d * 0.1 + Vector3(0, 0.16, 0), d * 0.24 + Vector3(0, 0.07, 0), d * (0.24 + l * 0.5) + Vector3(0, 0.03, 0), d * (0.24 + l) + Vector3(0, -0.06, 0)], [0.075, 0.06, 0.04, 0.015], 7, false)


## The top of a tree that went over into the water: a trunk with its branches standing up off it.
static func _brush(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	var pts: Array = []
	var radii: Array = []
	for k in 11:
		var t := k / 10.0
		pts.append(Vector3(lerpf(1.35, -1.25, t), lerpf(0.2, 0.03, t) + sin(t * 5.0) * 0.05, sin(t * 3.0) * 0.12))
		radii.append(lerpf(0.13, 0.035, t))
	_tube(st, rng, pts, radii, 12)
	for k in 9:
		var i := clampi(2 + k, 2, 10)
		var out := Vector3(rng.randf_range(-0.9, 0.1), rng.randf_range(0.25, 1.0), rng.randf_range(-0.9, 0.7)).normalized()
		_limb(st, rng, pts[i], out, rng.randf_range(0.5, 0.95), float(radii[i]) * 0.62, 2)


static func _boulder(st: SurfaceTool, rng: RandomNumberGenerator, num: int) -> void:
	var nz := FastNoiseLite.new()
	nz.seed = num * 31 + 4
	nz.frequency = 0.75
	var squash := Vector3(rng.randf_range(1.0, 1.35), rng.randf_range(0.6, 0.8), rng.randf_range(0.85, 1.1))
	var p := func(i: int, j: int) -> Vector3:
		var a := TAU * (i % 16) / 16.0
		var b := PI * j / 10.0
		var d := Vector3(cos(a) * sin(b), cos(b), sin(a) * sin(b))
		return d * squash * (1.0 + 0.55 * nz.get_noise_3dv(d) + 0.2 * nz.get_noise_3dv(d * 2.6))
	for j in 10:
		for i in 16:
			var a: Vector3 = p.call(i, j)
			var b: Vector3 = p.call(i + 1, j)
			var c: Vector3 = p.call(i + 1, j + 1)
			var d: Vector3 = p.call(i, j + 1)
			for v: Vector3 in [a, b, c, a, c, d]:
				st.set_color(Color(0, 0, 0))
				st.set_normal(v.normalized())
				st.set_uv(Vector2(float(i) / 16.0, float(j) / 10.0))
				st.add_vertex(v)
