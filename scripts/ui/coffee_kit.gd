class_name CoffeeKit
extends RefCounted
## Everything coffee, built in code at life size (metres): the enamel camp pot and its mug,
## a bag of grounds, and the bait shops' old drip machine with half a pot stewing on the
## hot plate. Also the plastic wrap the shops put round their sandwiches. All stand on y 0
## with their fronts toward +Z.

const PLASTIC := Color("cbbf9f")       # was white once
const BLACK := Color("1d1b1a")
const BREW := Color("1c0e07")
const BAG := Color("8e2a22")
const CREAM := Color("e6d9b8")
const ROUND := 32

static var _mats := {}


# ------------------------------------------------------------ the things

## The camp pot: blue speckled enamel, black rims, a glass knob to watch it perk. Its spout
## points to -X and its handle to +X.
static func pot() -> Node3D:
	var n := Node3D.new()
	var blue := _enamel()
	_put(n, _lathe([[0.0, 0.0], [0.058, 0.0], [0.063, 0.004], [0.066, 0.02], [0.065, 0.05], [0.058, 0.10], [0.051, 0.140], [0.050, 0.146]]), blue)
	_put(n, _lathe([[0.050, 0.143], [0.0535, 0.145], [0.0535, 0.149], [0.050, 0.151]]), _mat(BLACK, 0.4))
	_put(n, _lathe([[0.050, 0.150], [0.046, 0.158], [0.032, 0.167], [0.013, 0.171], [0.0, 0.171]]), blue)
	_put(n, _lathe([[0.011, 0.170], [0.011, 0.176], [0.015, 0.182], [0.014, 0.193], [0.008, 0.199], [0.0, 0.200]]), _mat(Color("b9a07c"), 0.1))
	_put(n, _tube([Vector3(-0.050, 0.072, 0), Vector3(-0.074, 0.094, 0), Vector3(-0.088, 0.122, 0), Vector3(-0.106, 0.143, 0)], [0.021, 0.015, 0.011, 0.009]), blue)
	_put(n, _tube([Vector3(0.050, 0.132, 0), Vector3(0.080, 0.137, 0), Vector3(0.101, 0.122, 0), Vector3(0.103, 0.088, 0), Vector3(0.088, 0.055, 0), Vector3(0.062, 0.044, 0)], [0.0065]), _mat(BLACK, 0.4))
	return n


## The mug that goes with it; "Coffee" is what's in it (hidden until it's poured).
static func mug() -> Node3D:
	var n := Node3D.new()
	_put(n, _lathe([[0.0, 0.0], [0.034, 0.0], [0.037, 0.004], [0.039, 0.068], [0.036, 0.068], [0.034, 0.006], [0.0, 0.006]]), _enamel())
	_put(n, _lathe([[0.036, 0.066], [0.040, 0.067], [0.040, 0.070], [0.036, 0.071]]), _mat(BLACK, 0.4))
	_put(n, _tube([Vector3(0.037, 0.056, 0), Vector3(0.058, 0.055, 0), Vector3(0.062, 0.036, 0), Vector3(0.054, 0.018, 0), Vector3(0.037, 0.016, 0)], [0.0045]), _enamel())
	var c := _put(n, _lathe([[0.0, 0.054], [0.0355, 0.054]]), _mat(BREW, 0.12))
	c.name = "Coffee"
	c.visible = false
	return n


## A cheap paper bag of grounds, its top rolled down and pinned with a tin tie.
static func grounds() -> Node3D:
	var n := Node3D.new()
	var red := []
	for r in [[0.000, 0.040, 0.025, 0.006], [0.003, 0.043, 0.028, 0.008], [0.040, 0.045, 0.031, 0.010], [0.100, 0.045, 0.031, 0.010], [0.118, 0.044, 0.026, 0.010], [0.134, 0.0435, 0.015, 0.008], [0.146, 0.043, 0.008, 0.005]]:
		red.append(_rect(r[1], r[2], r[3], r[0]))
	_put(n, _skin(red), _mat(BAG, 0.75))
	var roll := _put(n, _slab(0.088, 0.020, 0.018, 0.006, 0.003), _mat(BAG.darkened(0.12), 0.75))
	roll.position = Vector3(0, 0.143, 0.003)
	for x in [-1, 1]:              # the tie's ends, folded round
		var tie := _put(n, _slab(0.012, 0.007, 0.0215, 0.002, 0.001), _mat(Color("d8cfae"), 0.5))
		tie.position = Vector3(x * 0.0405, 0.150, 0.003)
	_put(n, _skin([_rect(0.0453, 0.0313, 0.010, 0.045), _rect(0.0453, 0.0313, 0.010, 0.092)]), _mat(CREAM, 0.8))
	var word := TextMesh.new()
	word.text = "COFFEE"
	word.font = UiTheme.slab_font(true)
	word.font_size = 64
	word.pixel_size = 0.00031
	word.depth = 0.0
	var w := _put(n, word, _mat(Color("4a1712"), 0.8))
	w.position = Vector3(0, 0.0775, 0.0318)
	for i in 3:                    # a few beans under it
		var bean := SphereMesh.new()
		bean.radius = 0.006
		bean.height = 0.012
		bean.radial_segments = 12
		bean.rings = 6
		var b := _put(n, bean, _mat(Color("4a2a18"), 0.5))
		b.position = Vector3((i - 1) * 0.015, 0.0565, 0.0315)
		b.scale = Vector3(1.0, 0.68, 0.18)
		b.rotation.z = 0.5 - i * 0.4
	return n


## The shop's coffee maker: yellowed plastic, a black basket, and a glass pot half full of
## whatever was made this morning.
static func machine() -> Node3D:
	var n := Node3D.new()
	var shell := _mat(PLASTIC, 0.45)
	var black := _mat(BLACK, 0.4)
	var base := _put(n, _slab(0.190, 0.040, 0.235, 0.022, 0.005), shell)
	base.position = Vector3(0, 0, 0.010)
	var tower := _put(n, _slab(0.184, 0.250, 0.078, 0.018, 0.004), shell)
	tower.position = Vector3(0, 0.030, -0.066)
	var top := _put(n, _slab(0.190, 0.066, 0.215, 0.024, 0.007), shell)
	top.position = Vector3(0, 0.262, 0.0)
	var lid := _put(n, _slab(0.150, 0.007, 0.090, 0.012, 0.002), _mat(PLASTIC.darkened(0.10), 0.5))
	lid.position = Vector3(0, 0.327, -0.045)
	_put(n, _lathe([[0.064, 0.266], [0.063, 0.250], [0.050, 0.212], [0.046, 0.209], [0.0, 0.209]]), black).position.z = 0.032
	_put(n, _lathe([[0.071, 0.039], [0.071, 0.044], [0.067, 0.046], [0.0, 0.046]]), _mat(Color("2b2725"), 0.35)).position.z = 0.032
	var trim := _put(n, _slab(0.150, 0.030, 0.004, 0.0015, 0.0008), _mat(Color("6d4a2c"), 0.5))
	trim.position = Vector3(0, 0.281, 0.1065)
	var switch := _put(n, _slab(0.022, 0.013, 0.006, 0.002, 0.001), _mat(Color("ff5a2c"), 0.3, 1.3))
	switch.position = Vector3(0.064, 0.0135, 0.1265)
	# this morning's drips, down the front of the base and off the plate
	for d in [[-0.030, 0.017, 0.004], [-0.018, 0.025, 0.003], [0.021, 0.013, 0.0035]]:
		var drip := _put(n, _slab(d[2] * 2.0, d[1], 0.0012, 0.0005, 0.0003), _mat(Color("6b4424"), 0.6))
		drip.position = Vector3(d[0], 0.036 - d[1], 0.1278)
	var c := carafe()
	c.position = Vector3(0, 0.046, 0.032)
	n.add_child(c)
	return n


static func carafe() -> Node3D:
	var n := Node3D.new()
	# the coffee first (the glass draws over it), a tide mark above where it's cooked down
	_put(n, _lathe([[0.0, 0.003], [0.052, 0.003], [0.059, 0.012], [0.0622, 0.032], [0.0615, 0.056], [0.0, 0.056]]), _mat(Color("40200e"), 0.12))
	var ring := _put(n, _lathe([[0.0614, 0.056], [0.0602, 0.063]]), _mat(Color(0.23, 0.12, 0.05, 0.55), 0.6))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glass := _put(n, _lathe([[0.0, 0.0], [0.054, 0.0], [0.061, 0.010], [0.0645, 0.040], [0.0615, 0.072], [0.052, 0.104], [0.046, 0.122], [0.048, 0.130]]), _glass())
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var black := _mat(BLACK, 0.4)
	_put(n, _lathe([[0.0478, 0.112], [0.0505, 0.112], [0.0505, 0.127], [0.0478, 0.127]]), black)
	_put(n, _lathe([[0.049, 0.129], [0.049, 0.135], [0.044, 0.140], [0.0, 0.141]]), black)
	var h := _put(n, _tube([Vector3(0, 0.121, 0.048), Vector3(0, 0.123, 0.076), Vector3(0, 0.108, 0.094), Vector3(0, 0.070, 0.096), Vector3(0, 0.036, 0.088)], [0.0085, 0.009, 0.009, 0.009, 0.007]), black)
	h.rotation.y = 0.75            # (off to the side, so you can see the coffee)
	return n


## Plastic wrap over a thing `size` big, its middle at `mid`: pulled tight, the ends
## gathered underneath.
static func wrap(size: Vector3, mid := Vector3.ZERO) -> MeshInstance3D:
	var rings := []
	var h := size.y * 0.5
	var r := size.x * 0.17
	for row in [[-1.02, 0.55], [-1.04, 0.90], [-0.86, 1.00], [-0.40, 1.025], [0.10, 1.03], [0.60, 1.02], [0.94, 0.985], [1.05, 0.90], [1.07, 0.55], [1.07, 0.02]]:
		var ring := _rect(size.x * 0.47 * row[1], size.z * 0.47 * row[1], r * row[1], h * row[0])
		for i in ring.size():
			var a := TAU * i / ring.size()
			var pull := 1.0 + 0.010 * sin(a * 11.0 + row[0] * 3.0) + 0.007 * sin(a * 23.0 - row[0] * 5.0)
			ring[i] = Vector3(ring[i].x * pull, ring[i].y + size.y * 0.012 * sin(a * 7.0), ring[i].z * pull) + mid
		rings.append(ring)
	var mi := MeshInstance3D.new()
	mi.mesh = _skin(rings)
	if not _mats.has("wrap"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/cling_wrap.gdshader")
		_mats["wrap"] = m
	mi.material_override = _mats["wrap"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ------------------------------------------------------------ materials

static func _mat(col: Color, rough: float, glow := 0.0) -> StandardMaterial3D:
	var key := "%s %.2f %.1f" % [col.to_html(), rough, glow]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if col.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = glow
		_mats[key] = m
	return _mats[key]


static func _enamel() -> ShaderMaterial:
	if not _mats.has("enamel"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/enamel.gdshader")
		_mats["enamel"] = m
	return _mats["enamel"]


static func _glass() -> ShaderMaterial:
	if not _mats.has("glass"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/shop_clear.gdshader")
		m.set_shader_parameter("glint", 0.22)
		_mats["glass"] = m
	return _mats["glass"]


# ------------------------------------------------------------ building

static func _put(n: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	n.add_child(mi)
	return mi


## A shape turned on a lathe: `side` is [radius, height] from one end to the other.
static func _lathe(side: Array) -> ArrayMesh:
	var rings := []
	for p in side:
		var ring := PackedVector3Array()
		for i in ROUND:
			var a := TAU * i / ROUND
			ring.append(Vector3(cos(a) * p[0], p[1], sin(a) * p[0]))
		rings.append(ring)
	return _skin(rings, false)


## A box with rounded corners (`r`) and its top and bottom edges taken off (`edge`).
static func _slab(w: float, h: float, d: float, r: float, edge: float) -> ArrayMesh:
	var x := w * 0.5
	var z := d * 0.5
	return _skin([_rect(x - edge, z - edge, r, 0.0), _rect(x, z, r, edge), _rect(x, z, r, h - edge), _rect(x - edge, z - edge, r, h)])


## A rounded rectangle lying at height `y` (half sizes `x` and `z`).
static func _rect(x: float, z: float, r: float, y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	r = minf(r, minf(x, z) * 0.98)
	for c in 4:
		var mid := Vector2((x - r) * [1, -1, -1, 1][c], (z - r) * [1, 1, -1, -1][c])
		for i in 5:
			var a := PI * 0.5 * (c + i / 4.0)
			out.append(Vector3(mid.x + cos(a) * r, y, mid.y + sin(a) * r))
		# points along the straight, so its shading stays flat
		var a1 := PI * 0.5 * (c + 1)
		var from := Vector3(mid.x + cos(a1) * r, y, mid.y + sin(a1) * r)
		var to := Vector3((x - r) * [-1, -1, 1, 1][c] + cos(a1) * r, y, (z - r) * [1, -1, -1, 1][c] + sin(a1) * r)
		for t in [0.04, 0.35, 0.65, 0.96]:
			out.append(from.lerp(to, t))
	return out


## A round bar through `path`; `r` is its thickness at each point (or one for all).
static func _tube(path: Array, r: Array) -> ArrayMesh:
	var rings := []
	var steps := (path.size() - 1) * 5
	var flat_x := path.all(func(p): return absf(p.x - path[0].x) < 0.001)    # (it bends in the y-z plane)
	for s in steps + 1:
		var f := float(s) / 5.0
		var i := mini(int(f), path.size() - 2)
		var t := f - i
		var a: Vector3 = path[maxi(i - 1, 0)]
		var b: Vector3 = path[i]
		var c: Vector3 = path[i + 1]
		var d: Vector3 = path[mini(i + 2, path.size() - 1)]
		var at := b.cubic_interpolate(c, a, d, t)
		var ahead := (b.cubic_interpolate(c, a, d, minf(t + 0.05, 1.0)) - b.cubic_interpolate(c, a, d, maxf(t - 0.05, 0.0))).normalized()
		var side := Vector3.RIGHT if flat_x else Vector3.BACK
		var up := side.cross(ahead)
		var thick: float = r[0] if r.size() == 1 else lerpf(r[i], r[i + 1], t)
		var ring := PackedVector3Array()
		for k in 10:
			var g := TAU * k / 10.0
			ring.append(at + (side * cos(g) + up * sin(g)) * thick)
		rings.append(ring)
	return _skin(rings)


## Skins a run of rings (all with as many points), smooth but for sharp turns. `cap`
## closes the ends.
static func _skin(rings: Array, cap := true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = rings[0].size()
	var group := 0
	var was := Vector3.ZERO
	for r in rings.size() - 1:
		var way: Vector3 = (rings[r + 1][0] - rings[r][0]).normalized()
		if r > 0 and way.dot(was) < 0.80:
			group += 1
		was = way
		st.set_smooth_group(group)
		for i in n:
			var j := (i + 1) % n
			for v in [[r, i], [r, j], [r + 1, j], [r, i], [r + 1, j], [r + 1, i]]:
				st.set_uv(Vector2(float(v[1]) / n, float(v[0]) / rings.size()))
				st.add_vertex(rings[v[0]][v[1]])
	if cap:
		for e in [0, rings.size() - 1]:
			st.set_smooth_group(group + 1 + e)
			var mid := Vector3.ZERO
			for p in rings[e]:
				mid += p
			mid /= n
			for i in n:
				var j := (i + 1) % n
				for v in ([mid, rings[e][i], rings[e][j]] if e > 0 else [mid, rings[e][j], rings[e][i]]):
					st.set_uv(Vector2.ZERO)
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()
