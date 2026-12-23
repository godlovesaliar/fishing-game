extends RefCounted
## Models for the built-up world around a lake, made in code so each one can differ: the
## boats in a boatyard (center consoles, express and flybridge cruisers, small sailboats)
## on trailers or jack stands, empty trailers, chain-link fence, the cars and trucks on
## the roads, and New England houses (cape, saltbox, ranch, colonial).
## Every model is one vertex-coloured surface, so a street of them stays cheap to draw.
## Boats and cars are in real metres (scale them by IsoWorld.BOAT_SCALE like the canoe and
## the jon boat), nose down +Z, y 0 on the ground. Houses are in tiles (compressed like the
## map), front door facing +Z.
## Used through a preload: const TownKit := preload("res://scripts/iso/town_kit.gd")

static var _vc_mat: StandardMaterial3D
static var _fence_mat: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _vc_mat == null:
		_vc_mat = StandardMaterial3D.new()
		_vc_mat.vertex_color_use_as_albedo = true
		_vc_mat.vertex_color_is_srgb = true
		_vc_mat.roughness = 0.9
		_vc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _vc_mat


static func _mi(m: MB, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m.commit()
	mi.material_override = material()
	if parent:
		parent.add_child(mi)
	return mi


# ------------------------------------------------------------ mesh builder

## Collects flat- or smooth-shaded triangles with vertex colours into one surface.
## Points go through `xf` first, so a part can be drawn in its own frame.
class MB:
	var st := SurfaceTool.new()
	var xf := Transform3D.IDENTITY
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func commit() -> ArrayMesh:
		if count == 0:
			tri(Vector3.ZERO, Vector3(0.001, 0, 0), Vector3(0, 0, 0.001), Color.BLACK)
		return st.commit()

	# a b c counter-clockwise from outside, already transformed (Godot wants clockwise)
	func _emit(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
		st.set_color(col)
		st.set_normal(na)
		st.add_vertex(a)
		st.set_normal(nc)
		st.add_vertex(c)
		st.set_normal(nb)
		st.add_vertex(b)
		count += 1

	## A flat triangle; `out` (local) says which way it faces, else the winding does.
	func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, out := Vector3.ZERO) -> void:
		var A := xf * a
		var B := xf * b
		var C := xf * c
		var n := (B - A).cross(C - A)
		if n.length_squared() < 1e-14:
			return
		if out != Vector3.ZERO and n.dot(xf.basis * out) < 0.0:
			var t := B
			B = C
			C = t
			n = -n
		n = n.normalized()
		_emit(A, B, C, n, n, n, col)

	## A smooth triangle with normals at its corners (local), facing the way they point.
	func tri_s(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
		var A := xf * a
		var B := xf * b
		var C := xf * c
		var NA := (xf.basis * na).normalized()
		var NB := (xf.basis * nb).normalized()
		var NC := (xf.basis * nc).normalized()
		var n := (B - A).cross(C - A)
		if n.length_squared() < 1e-14:
			return
		if n.dot(NA + NB + NC) < 0.0:
			_emit(A, C, B, NA, NC, NB, col)
		else:
			_emit(A, B, C, NA, NB, NC, col)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out := Vector3.ZERO) -> void:
		if out == Vector3.ZERO:
			out = (b - a).cross(c - a)
		tri(a, b, c, col, out)
		tri(a, c, d, col, out)

	func quad_c(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, center: Vector3) -> void:
		quad(a, b, c, d, col, (a + b + c + d) * 0.25 - center)

	## A box centred at `c`, turned by `basis`.
	func box(c: Vector3, s: Vector3, col: Color, basis := Basis.IDENTITY) -> void:
		var h := s * 0.5
		var p: Array[Vector3] = []
		for i in 8:
			p.append(c + basis * Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z))
		for f in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
			quad_c(p[f[0]], p[f[1]], p[f[2]], p[f[3]], col, c)

	## A box between two points (a beam, a rail, a post) with a square section.
	func beam(a: Vector3, b: Vector3, w: float, h: float, col: Color) -> void:
		var d := b - a
		if d.length() < 0.0001:
			return
		var z := d.normalized()
		var x := Vector3.UP.cross(z)
		if x.length() < 0.01:
			x = Vector3.RIGHT
		x = x.normalized()
		var y := z.cross(x)
		box((a + b) * 0.5, Vector3(w, h, d.length()), col, Basis(x, y, z))

	## A box whose top is a smaller rectangle (cabins, glass, cowlings), base at c.y.
	func frustum(c: Vector3, bot: Vector2, top: Vector2, h: float, col: Color, top_off := Vector3.ZERO, bottom := true) -> void:
		var b := [c + Vector3(-bot.x, 0, -bot.y) * 0.5, c + Vector3(bot.x, 0, -bot.y) * 0.5, c + Vector3(bot.x, 0, bot.y) * 0.5, c + Vector3(-bot.x, 0, bot.y) * 0.5]
		var tc := c + Vector3(0, h, 0) + top_off
		var t := [tc + Vector3(-top.x, 0, -top.y) * 0.5, tc + Vector3(top.x, 0, -top.y) * 0.5, tc + Vector3(top.x, 0, top.y) * 0.5, tc + Vector3(-top.x, 0, top.y) * 0.5]
		var mid := c + Vector3(0, h * 0.5, 0) + top_off * 0.5
		for i in 4:
			var j := (i + 1) % 4
			quad_c(b[i], b[j], t[j], t[i], col, mid)
		quad_c(t[0], t[1], t[2], t[3], col, mid)
		if bottom:
			quad_c(b[0], b[1], b[2], b[3], col, mid)

	## A round bar from a to b (posts, rails, masts, axles); r2 tapers it.
	func cyl(a: Vector3, b: Vector3, r: float, col: Color, segs := 8, caps := true, r2 := -1.0) -> void:
		if r2 < 0.0:
			r2 = r
		var d := b - a
		if d.length() < 0.0001:
			return
		var dir := d.normalized()
		var u := dir.cross(Vector3.UP)
		if u.length() < 0.01:
			u = dir.cross(Vector3.RIGHT)
		u = u.normalized()
		var v := dir.cross(u)
		var ra: Array[Vector3] = []
		var rb: Array[Vector3] = []
		var nn: Array[Vector3] = []
		for i in segs:
			var ang := TAU * float(i) / float(segs)
			var o := u * cos(ang) + v * sin(ang)
			nn.append(o)
			ra.append(a + o * r)
			rb.append(b + o * r2)
		for i in segs:
			var j := (i + 1) % segs
			tri_s(ra[i], ra[j], rb[j], nn[i], nn[j], nn[j], col)
			tri_s(ra[i], rb[j], rb[i], nn[i], nn[j], nn[i], col)
		if caps:
			for i in segs:
				var j := (i + 1) % segs
				tri(a, ra[i], ra[j], col, -dir)
				tri(b, rb[i], rb[j], col, dir)

	## A flat polygon (convex or star-shaped round its centroid) facing `out`.
	func fan(pts: Array, col: Color, out: Vector3) -> void:
		var c := Vector3.ZERO
		for p in pts:
			c += p
		c /= float(pts.size())
		for i in pts.size():
			tri(c, pts[i], pts[(i + 1) % pts.size()], col, out)

	## Skins a row of rings (each the same number of points). `cols` is one colour or one
	## per segment of the ring. Faces point away from each ring's centre, or along `out`.
	func loft(rings: Array, cols, closed := false, smooth := true, out := Vector3.ZERO) -> void:
		var n: int = rings[0].size()
		var segs := n if closed else n - 1
		var centers: Array[Vector3] = []
		for r in rings:
			var c := Vector3.ZERO
			for p in r:
				c += p
			centers.append(c / float(n))
		var norms := []
		if smooth:
			for r in rings:
				var row: Array[Vector3] = []
				row.resize(n)
				row.fill(Vector3.ZERO)
				norms.append(row)
		var faces := []
		for i in rings.size() - 1:
			var mid: Vector3 = (centers[i] + centers[i + 1]) * 0.5
			for j in segs:
				var k := (j + 1) % n
				var a: Vector3 = rings[i][j]
				var b: Vector3 = rings[i][k]
				var c: Vector3 = rings[i + 1][k]
				var d: Vector3 = rings[i + 1][j]
				var fc := (a + b + c + d) * 0.25
				var o := out if out != Vector3.ZERO else fc - mid
				var fn := (b - a).cross(d - a) + (c - b).cross(c - d)
				if fn.length_squared() < 1e-14:
					fn = (c - a).cross(d - b)
				if fn.dot(o) < 0.0:
					fn = -fn
				fn = fn.normalized() if fn.length_squared() > 1e-14 else Vector3.UP
				faces.append([i, j, k, fn])
				if smooth:
					norms[i][j] += fn
					norms[i][k] += fn
					norms[i + 1][k] += fn
					norms[i + 1][j] += fn
		for f in faces:
			var i: int = f[0]
			var j: int = f[1]
			var k: int = f[2]
			var col: Color = cols[j] if cols is Array else cols
			var a: Vector3 = rings[i][j]
			var b: Vector3 = rings[i][k]
			var c: Vector3 = rings[i + 1][k]
			var d: Vector3 = rings[i + 1][j]
			if smooth:
				tri_s(a, b, c, norms[i][j], norms[i][k], norms[i + 1][k], col)
				tri_s(a, c, d, norms[i][j], norms[i + 1][k], norms[i + 1][j], col)
			else:
				tri(a, b, c, col, f[3])
				tri(a, c, d, col, f[3])


# ------------------------------------------------------------ colours

const WHITE := Color(0.93, 0.93, 0.91)
const OFFWHITE := Color(0.86, 0.85, 0.80)
const GLASS := Color(0.13, 0.17, 0.21)
const TRIM := Color(0.09, 0.09, 0.1)
const STEEL := Color(0.72, 0.74, 0.75)
const GALV := Color(0.66, 0.68, 0.68)
const RUBBER := Color(0.07, 0.07, 0.075)
const CARPET := Color(0.27, 0.24, 0.2)
const TAIL := Color(0.72, 0.06, 0.05)
const WOOD := Color(0.5, 0.37, 0.24)
const TEAK := Color(0.55, 0.38, 0.22)
const CUSHION := Color(0.88, 0.85, 0.76)

const BOAT_HULLS := [Color(0.93, 0.93, 0.91), Color(0.93, 0.93, 0.91), Color(0.92, 0.9, 0.84), Color(0.18, 0.23, 0.38),
	Color(0.56, 0.12, 0.12), Color(0.86, 0.87, 0.85), Color(0.25, 0.42, 0.5)]
const BOAT_BANDS := [Color(0.13, 0.18, 0.32), Color(0.42, 0.08, 0.1), Color(0.1, 0.1, 0.11), Color(0.15, 0.36, 0.42),
	Color(0.5, 0.52, 0.55), Color(0.62, 0.5, 0.3)]
const BOTTOM_PAINT := [Color(0.15, 0.2, 0.4), Color(0.5, 0.12, 0.1), Color(0.12, 0.12, 0.13), Color(0.22, 0.3, 0.42)]
const CANVAS := [Color(0.16, 0.22, 0.36), Color(0.82, 0.78, 0.66), Color(0.12, 0.13, 0.15), Color(0.28, 0.4, 0.5), Color(0.86, 0.86, 0.84)]
const WRAPS := [Color(0.93, 0.94, 0.95), Color(0.93, 0.94, 0.95), Color(0.3, 0.46, 0.72), Color(0.85, 0.86, 0.84)]


# ------------------------------------------------------------ hulls

## A planing hull: L long, B beam, D sheer height over the keel amidships, `dead` chine
## height (deadrise), `rise` sheer spring at the bow, `rake` how far the forefoot sweeps
## back. Returns the parameters, which hull_at reads for placing parts on the boat.
static func hull_spec(L: float, B: float, D: float, dead: float, rise: float, rake: float, wl: float) -> Dictionary:
	return {"L": L, "B": B, "D": D, "dead": dead, "rise": rise, "rake": rake, "wl": wl, "chine": 0.86}


## The section at t (0 stern, 1 bow): z, half beam at the sheer hb and chine cb, sheer
## height hs, chine height ch, keel height k.
static func hull_at(h: Dictionary, t: float) -> Dictionary:
	var L: float = h.L
	var B: float = h.B
	var D: float = h.D
	var hb: float
	if t < 0.55:
		hb = B * 0.5 * (0.9 + 0.1 * t / 0.55)
	else:
		var s := (t - 0.55) / 0.45
		hb = B * 0.5 * sqrt(maxf(1.0 - s * s, 0.0))
	hb = maxf(hb, 0.012)
	var hs: float = D + float(h.rise) * pow(t, 2.2)
	var k := 0.0
	if t > 0.66:
		k = D * 0.78 * pow((t - 0.66) / 0.34, 1.7)
	var ch: float = float(h.dead) * lerpf(1.0, 2.1, smoothstep(0.4, 1.0, t))
	ch = clampf(maxf(ch, k + 0.03), 0.0, hs - 0.08)
	var cb := hb * lerpf(float(h.chine), float(h.chine) * 0.55, smoothstep(0.45, 1.0, t))
	return {"z": -L * 0.5 + t * L, "hb": hb, "hs": hs, "k": k, "ch": ch, "cb": cb}


## A point on the right side of section `s` at height y (between the chine and the sheer),
## with the forefoot raked back near the bow.
static func _side(h: Dictionary, s: Dictionary, t: float, y: float, side := 1.0) -> Vector3:
	var f := clampf((y - float(s.ch)) / maxf(float(s.hs) - float(s.ch), 0.001), 0.0, 1.0)
	var x := lerpf(float(s.cb), float(s.hb), pow(f, 0.75))
	return Vector3(x * side, y, _rake_z(h, s, t, y))


static func _rake_z(h: Dictionary, s: Dictionary, t: float, y: float) -> float:
	return float(s.z) - float(h.rake) * smoothstep(0.55, 1.0, t) * (1.0 - clampf(y / float(s.hs), 0.0, 1.0))


## Draws the hull: topsides with an optional band, boot top and bottom paint, the V bottom,
## transom, deck (dropped `drop` below the sheer aft of `bow_t`, `bow_drop` forward of it),
## gunwale cap and rub rail.
static func hull(m: MB, h: Dictionary, top: Color, band: Color, bottom: Color, deck: Color, drop: float, bow_drop: float, bow_t: float) -> void:
	var N := 16
	var ts: Array[float] = []
	for i in N:
		var u := float(i) / float(N - 1)
		ts.append(1.0 - pow(1.0 - u, 1.5))
	var wl: float = h.wl
	var right := []
	var left := []
	var bot := []
	var deck_r := []
	var cap_r := []
	var cap_l := []
	for t: float in ts:
		var s := hull_at(h, t)
		var hs: float = s.hs
		var ch: float = s.ch
		var span := hs - ch
		var ys := [hs, clampf(lerpf(wl, hs, 0.62), ch + span * 0.5, hs - 0.02), clampf(lerpf(wl, hs, 0.45), ch + span * 0.35, hs - 0.03), clampf(wl, ch + 0.01, hs - 0.05), ch]
		for q in range(1, ys.size()):
			ys[q] = minf(ys[q], ys[q - 1] - 0.001)
		var r := PackedVector3Array()
		var l := PackedVector3Array()
		for y in ys:
			r.append(_side(h, s, t, y, 1.0))
			l.append(_side(h, s, t, y, -1.0))
		right.append(r)
		left.append(l)
		var kz := _rake_z(h, s, t, float(s.k))
		bot.append(PackedVector3Array([r[r.size() - 1], Vector3(0, float(s.k), kz), l[l.size() - 1]]))
		var dd := drop if t < bow_t else bow_drop
		var dy := hs - dd
		var dx := lerpf(float(s.cb), float(s.hb), pow(clampf((dy - ch) / maxf(span, 0.001), 0.0, 1.0), 0.75)) - 0.02
		deck_r.append(PackedVector3Array([Vector3(-dx, dy, float(s.z)), Vector3(dx, dy, float(s.z))]))
		var hb: float = s.hb
		var w := minf(0.07, hb * 0.5)
		cap_r.append(PackedVector3Array([Vector3(hb, hs, float(s.z)), Vector3(hb - w, hs, float(s.z))]))
		cap_l.append(PackedVector3Array([Vector3(-hb, hs, float(s.z)), Vector3(-hb + w, hs, float(s.z))]))
	var cols := [top, band, top, bottom]
	m.loft(right, cols, false, true, Vector3(1, 0, 0))
	m.loft(left, cols, false, true, Vector3(-1, 0, 0))
	# (the bottom faces down and out: orient by the ring's centre above it)
	var brings := []
	for r in bot:
		brings.append(r)
	_loft_down(m, brings, bottom)
	m.loft(deck_r, deck, false, false, Vector3.UP)
	m.loft(cap_r, top.lightened(0.05), false, false, Vector3.UP)
	m.loft(cap_l, top.lightened(0.05), false, false, Vector3.UP)
	# transom (two-tone like the topsides)
	var r0: PackedVector3Array = right[0]
	var l0: PackedVector3Array = left[0]
	var k0: Vector3 = bot[0][1]
	var tr := [r0[0], r0[1], r0[2], r0[3], l0[3], l0[2], l0[1], l0[0]]
	m.fan(tr, top, Vector3(0, 0, -1))
	m.fan([r0[3], r0[4], k0, l0[4], l0[3]], bottom, Vector3(0, 0, -1))
	# rub rail along the sheer
	for i in N - 1:
		var a: Vector3 = right[i][0]
		var b: Vector3 = right[i + 1][0]
		m.cyl(a + Vector3(0.02, -0.04, 0), b + Vector3(0.02, -0.04, 0), 0.03, Color(0.2, 0.2, 0.21), 4, false)
		a = left[i][0]
		b = left[i + 1][0]
		m.cyl(a + Vector3(-0.02, -0.04, 0), b + Vector3(-0.02, -0.04, 0), 0.03, Color(0.2, 0.2, 0.21), 4, false)


static func _loft_down(m: MB, rings: Array, col: Color) -> void:
	# each bottom quad faces away from the hull's inside: below and outboard
	for i in rings.size() - 1:
		for j in 2:
			var a: Vector3 = rings[i][j]
			var b: Vector3 = rings[i][j + 1]
			var c: Vector3 = rings[i + 1][j + 1]
			var d: Vector3 = rings[i + 1][j]
			var o := Vector3(1.0 if j == 0 else -1.0, -1.0, 0.0)
			m.quad(a, b, c, d, col, o)


## A point on the hull's sheer at t, on side `side` (+1 right), pulled in by `inset`.
static func sheer(h: Dictionary, t: float, side: float, inset := 0.0) -> Vector3:
	var s := hull_at(h, t)
	return Vector3((float(s.hb) - inset) * side, float(s.hs), float(s.z))


## Bow rail: stanchions and a top rail from t0 to the bow on both sides.
static func bow_rail(m: MB, h: Dictionary, t0: float, height: float) -> void:
	var prev_r := Vector3.ZERO
	var prev_l := Vector3.ZERO
	var n := 6
	for i in n + 1:
		var t := lerpf(t0, 0.985, float(i) / float(n))
		var r := sheer(h, t, 1.0, 0.06)
		var l := sheer(h, t, -1.0, 0.06)
		var up := Vector3(0, height, 0)
		if i % 2 == 0:
			m.cyl(r, r + up, 0.014, STEEL, 5, false)
			m.cyl(l, l + up, 0.014, STEEL, 5, false)
		if i > 0:
			m.cyl(prev_r + up, r + up, 0.016, STEEL, 5, false)
			m.cyl(prev_l + up, l + up, 0.016, STEEL, 5, false)
		prev_r = r
		prev_l = l
	m.cyl(prev_r + Vector3(0, height, 0), prev_l + Vector3(0, height, 0), 0.016, STEEL, 5, false)


## An outboard hung on the transom at `at` (top of the transom), `hp` sets its size.
static func outboard(m: MB, at: Vector3, size: float, cowl: Color) -> void:
	var s := size
	var c := at + Vector3(0, 0, -0.18 * s)
	m.box(at + Vector3(0, -0.05 * s, -0.06 * s), Vector3(0.2, 0.22, 0.14) * s, Color(0.2, 0.2, 0.22))   # clamp bracket
	# cowling: rounded block, a little narrower on top
	m.frustum(c + Vector3(0, 0.05 * s, -0.22 * s), Vector2(0.42, 0.62) * s, Vector2(0.34, 0.5) * s, 0.5 * s, cowl, Vector3(0, 0, -0.03 * s))
	m.frustum(c + Vector3(0, 0.55 * s, -0.24 * s), Vector2(0.34, 0.5) * s, Vector2(0.2, 0.34) * s, 0.1 * s, cowl.lightened(0.05))
	m.box(c + Vector3(0, 0.28 * s, -0.22 * s), Vector3(0.43, 0.04, 0.63) * s, cowl.darkened(0.35))   # the seam line
	# midsection and lower unit
	m.frustum(c + Vector3(0, -0.75 * s, -0.22 * s), Vector2(0.14, 0.28) * s, Vector2(0.26, 0.42) * s, 0.8 * s, Color(0.15, 0.15, 0.16))
	m.box(c + Vector3(0, -0.6 * s, -0.24 * s), Vector3(0.38, 0.025, 0.5) * s, Color(0.16, 0.16, 0.17))   # cavitation plate
	m.cyl(c + Vector3(0, -0.8 * s, -0.02 * s), c + Vector3(0, -0.8 * s, -0.5 * s), 0.07 * s, Color(0.15, 0.15, 0.16), 8, true)
	m.box(c + Vector3(0, -0.92 * s, -0.24 * s), Vector3(0.025, 0.2, 0.2) * s, Color(0.15, 0.15, 0.16))   # skeg
	var hub := c + Vector3(0, -0.8 * s, -0.53 * s)
	for k in 3:
		var a := TAU * k / 3.0
		m.box(hub + Vector3(cos(a), sin(a), 0) * 0.08 * s, Vector3(0.05, 0.16, 0.015) * s, STEEL.darkened(0.2), Basis(Vector3(0, 0, 1), a + PI / 2) * Basis(Vector3(0, 1, 0), 0.5))


# ------------------------------------------------------------ boats

## A center-console fishing boat (about 6-7.5 m): T-top, leaning post, outboards.
static func center_console(m: MB, rng: RandomNumberGenerator, L := 6.8) -> Dictionary:
	var B := L * 0.37
	var h := hull_spec(L, B, 1.2, 0.32, 0.3, 0.9, 0.42)
	var top: Color = BOAT_HULLS[rng.randi() % BOAT_HULLS.size()]
	var band := top
	if rng.randf() < 0.4:
		band = BOAT_BANDS[rng.randi() % BOAT_BANDS.size()]
	var bottom: Color = BOTTOM_PAINT[rng.randi() % BOTTOM_PAINT.size()] if rng.randf() < 0.6 else WHITE.darkened(0.06)
	hull(m, h, top, band, bottom, OFFWHITE, 0.5, 0.32, 0.8)
	var deck_y: float = hull_at(h, 0.5).hs - 0.5
	var cz: float = hull_at(h, 0.5).z + 0.2
	# console with a windshield and dash
	m.frustum(Vector3(0, deck_y, cz), Vector2(0.95, 0.8), Vector2(0.9, 0.62), 1.0, WHITE, Vector3(0, 0, -0.06))
	m.frustum(Vector3(0, deck_y + 1.0, cz - 0.02), Vector2(0.9, 0.5), Vector2(0.84, 0.16), 0.38, Color(0.3, 0.36, 0.4), Vector3(0, 0, -0.12))
	m.box(Vector3(0, deck_y + 0.95, cz - 0.26), Vector3(0.6, 0.12, 0.12), TRIM)   # dash
	m.cyl(Vector3(0.12, deck_y + 1.0, cz - 0.36), Vector3(0.12, deck_y + 1.05, cz - 0.45), 0.12, TRIM, 10, true)   # wheel
	m.box(Vector3(0, deck_y + 0.25, cz + 0.62), Vector3(0.8, 0.5, 0.45), WHITE)    # cooler seat
	m.box(Vector3(0, deck_y + 0.53, cz + 0.62), Vector3(0.82, 0.08, 0.47), CUSHION)
	m.box(Vector3(0, deck_y + 0.45, cz - 0.95), Vector3(0.75, 0.9, 0.45), WHITE)   # leaning post
	m.box(Vector3(0, deck_y + 0.95, cz - 1.0), Vector3(0.8, 0.14, 0.35), CUSHION)
	if rng.randf() < 0.65:
		var canvas: Color = CANVAS[rng.randi() % CANVAS.size()]
		var tt := deck_y + 2.25
		for x: float in [-0.48, 0.48]:
			for z: float in [cz + 0.3, cz - 0.95]:
				m.cyl(Vector3(x, deck_y + 0.9 if z > cz else deck_y + 0.4, z), Vector3(x * 0.92, tt, z - 0.1), 0.028, STEEL, 6, false)
		m.box(Vector3(0, tt + 0.04, cz - 0.38), Vector3(1.25, 0.07, 1.7), canvas)
		for x: float in [-0.4, -0.15, 0.15, 0.4]:
			m.cyl(Vector3(x, tt + 0.05, cz - 1.15), Vector3(x, tt + 0.3, cz - 1.25), 0.022, STEEL, 5, true)   # rocket launchers
	if rng.randf() < 0.7:
		bow_rail(m, h, 0.72, 0.42)
	var s0 := hull_at(h, 0.0)
	var cowl: Color = [WHITE, Color(0.12, 0.12, 0.13), Color(0.55, 0.57, 0.6), Color(0.15, 0.2, 0.35)][rng.randi() % 4]
	var twin := L > 7.0 or rng.randf() < 0.3
	for x: float in ([-0.32, 0.32] if twin else [0.0]):
		outboard(m, Vector3(x, float(s0.hs) - 0.05, float(s0.z)), 1.25 if twin else 1.4, cowl)
	return h


## An express cruiser (8-10 m): white topsides with a band, cabin, wraparound windshield,
## radar arch, swim platform, sterndrives. `bridge` makes it a flybridge sedan instead.
static func cruiser(m: MB, rng: RandomNumberGenerator, L := 8.8, bridge := false) -> Dictionary:
	var B := L * 0.34
	var h := hull_spec(L, B, 1.75, 0.42, 0.28, 1.4, 0.62)
	var top := WHITE if rng.randf() < 0.8 else OFFWHITE
	var band: Color = BOAT_BANDS[rng.randi() % BOAT_BANDS.size()]
	var bottom: Color = BOTTOM_PAINT[rng.randi() % BOTTOM_PAINT.size()]
	hull(m, h, top, band, bottom, OFFWHITE, 0.62, 0.04, 0.42)
	# hull-side ports
	for t: float in [0.62, 0.7]:
		for sd: float in [1.0, -1.0]:
			var p := _side(h, hull_at(h, t), t, float(hull_at(h, t).hs) - 0.3, sd)
			m.box(p + Vector3(0.012 * sd, 0, 0), Vector3(0.03, 0.09, 0.32), GLASS)
	var deck_y: float = hull_at(h, 0.3).hs - 0.62
	var t0 := 0.42
	var t1 := 0.8
	var z0: float = hull_at(h, t0).z
	var z1: float = hull_at(h, t1).z
	var ch_h := 1.0 if bridge else 0.42
	# the cabin top, lofted so it narrows with the bow
	var rings := []
	for i in 7:
		var t := lerpf(t0, t1, float(i) / 6.0)
		var s := hull_at(h, t)
		var w: float = float(s.hb) - 0.14
		var y0: float = s.hs
		var y1: float = float(hull_at(h, t0).hs) + ch_h - 0.18 * pow(float(i) / 6.0, 2.0)
		rings.append(PackedVector3Array([Vector3(w, y0, s.z), Vector3(w * 0.9, y1, s.z), Vector3(-w * 0.9, y1, s.z), Vector3(-w, y0, s.z)]))
	m.loft(rings, [top, top, top], false, true)
	var cap: PackedVector3Array = rings[rings.size() - 1]
	m.fan([cap[0], cap[1], cap[2], cap[3]], top, Vector3(0, 0, 1))
	var back: PackedVector3Array = rings[0]
	var cab_top: float = back[1].y
	if bridge:
		# a band of windows round the saloon, then the flybridge on top
		for sd: float in [1.0, -1.0]:
			var a: Vector3 = rings[1][0 if sd > 0 else 3]
			var b: Vector3 = rings[4][0 if sd > 0 else 3]
			m.beam(Vector3(a.x * 0.97, cab_top - 0.32, a.z), Vector3(b.x * 0.97, cab_top - 0.36, b.z), 0.05, 0.28, GLASS)
		m.box(Vector3(0, cab_top - 0.35, z0 - 0.01), Vector3(float(back[1].x) * 1.6, 0.4, 0.04), GLASS)   # saloon doors
		m.box(Vector3(0, deck_y + 0.5, z0 - 0.02), Vector3(float(back[1].x) * 1.9, 1.0 + (cab_top - deck_y - 1.0), 0.06), top)   # aft bulkhead
		var bw := float(back[1].x) * 1.7
		m.frustum(Vector3(0, cab_top, z0 + 0.9), Vector2(bw, 1.6), Vector2(bw * 0.95, 1.4), 0.45, top)   # bridge
		m.frustum(Vector3(0, cab_top + 0.45, z0 + 1.45), Vector2(bw * 0.7, 0.5), Vector2(bw * 0.6, 0.2), 0.3, GLASS, Vector3(0, 0, -0.1))
		var canvas: Color = CANVAS[rng.randi() % CANVAS.size()]
		for x: float in [-bw * 0.45, bw * 0.45]:
			for z: float in [z0 + 0.2, z0 + 1.6]:
				m.cyl(Vector3(x, cab_top + 0.45, z), Vector3(x, cab_top + 1.4, z), 0.02, STEEL, 5, false)
		m.box(Vector3(0, cab_top + 1.42, z0 + 0.9), Vector3(bw + 0.1, 0.06, 1.6), canvas)   # bimini
		m.cyl(Vector3(-0.5, cab_top + 1.45, z0 + 0.5), Vector3(-0.5, cab_top + 1.62, z0 + 0.5), 0.18, WHITE, 10, true)   # radar dome
		# ladder down to the cockpit
		for x: float in [-0.22, 0.22]:
			m.cyl(Vector3(x, deck_y, z0 - 0.7), Vector3(x, cab_top + 0.45, z0 - 0.05), 0.018, STEEL, 4, false)
	else:
		# wraparound windshield rising off the cabin's aft end, with a frame
		var wz := z0 + 0.15
		var ww: float = float(back[1].x) * 2.0
		m.frustum(Vector3(0, cab_top - 0.02, wz + 0.25), Vector2(ww, 0.6), Vector2(ww * 0.93, 0.2), 0.42, GLASS, Vector3(0, 0, -0.22), false)
		m.cyl(Vector3(-ww * 0.46, cab_top + 0.4, wz + 0.03), Vector3(ww * 0.46, cab_top + 0.4, wz + 0.03), 0.02, STEEL, 5, false)
		# radar arch from the gunwales over the helm
		var ay := deck_y + 2.1
		var az: float = hull_at(h, 0.3).z
		for sd: float in [1.0, -1.0]:
			var foot := sheer(h, 0.26, sd, 0.12)
			m.beam(foot, Vector3(0.62 * sd, ay, az + 0.35), 0.1, 0.42, top)
		m.box(Vector3(0, ay, az + 0.35), Vector3(1.36, 0.14, 0.45), top)
		m.cyl(Vector3(0, ay + 0.07, az + 0.35), Vector3(0, ay + 0.26, az + 0.35), 0.2, WHITE, 10, true)   # radome
		m.cyl(Vector3(0.5, ay + 0.07, az + 0.3), Vector3(0.5, ay + 0.9, az + 0.3), 0.012, WHITE, 4, false)   # antenna
		# helm seat, cockpit seating, wet bar
		m.box(Vector3(0.45, deck_y + 0.5, z0 - 0.5), Vector3(0.55, 0.3, 0.5), CUSHION)
	var cz0: float = hull_at(h, 0.04).z
	m.box(Vector3(0, deck_y + 0.25, cz0 + 0.25), Vector3(float(hull_at(h, 0.04).hb) * 1.8, 0.5, 0.45), CUSHION)   # aft bench
	m.box(Vector3(-float(hull_at(h, 0.2).hb) + 0.3, deck_y + 0.25, hull_at(h, 0.22).z), Vector3(0.45, 0.5, 1.3), CUSHION)
	bow_rail(m, h, 0.5, 0.55)
	# anchor pulpit
	var bow := sheer(h, 0.99, 0.0)
	m.box(bow + Vector3(0, 0.0, 0.25), Vector3(0.22, 0.06, 0.7), top)
	m.box(bow + Vector3(0, -0.12, 0.5), Vector3(0.14, 0.2, 0.12), STEEL)
	# swim platform and ladder; the sterndrives under it
	var s0 := hull_at(h, 0.0)
	var py: float = h.wl + 0.12
	m.box(Vector3(0, py, float(s0.z) - 0.42), Vector3(float(s0.hb) * 1.9, 0.08, 0.8), TEAK if rng.randf() < 0.5 else top)
	for x: float in [0.45, 0.6]:
		m.cyl(Vector3(x, py, float(s0.z) - 0.8), Vector3(x, py - 0.55, float(s0.z) - 0.85), 0.012, STEEL, 4, false)
	for x: float in ([-0.4, 0.4] if L > 9.0 else [0.0]):
		var d := Vector3(x, py - 0.1, float(s0.z) - 0.1)
		m.frustum(d + Vector3(0, -0.55, -0.15), Vector2(0.14, 0.3), Vector2(0.24, 0.42), 0.55, Color(0.15, 0.15, 0.16))
		m.cyl(d + Vector3(0, -0.6, 0), d + Vector3(0, -0.6, -0.48), 0.07, Color(0.15, 0.15, 0.16), 8, true)
	return h


## A small sailboat (a daysailer, about 5-6 m): little cuddy, cockpit, rudder and tiller,
## mast stepped with its rigging, or lowered onto a crutch for storage.
static func sailboat(m: MB, rng: RandomNumberGenerator, L := 5.4, mast_up := true, keel := false) -> Dictionary:
	var B := L * 0.38
	var h := hull_spec(L, B, 0.95, 0.22, 0.22, 0.6, 0.32)
	h["chine"] = 0.95
	var top: Color = [WHITE, WHITE, Color(0.2, 0.32, 0.5), Color(0.26, 0.44, 0.32), Color(0.9, 0.8, 0.45), Color(0.6, 0.16, 0.14)][rng.randi() % 6]
	var bottom: Color = BOTTOM_PAINT[rng.randi() % BOTTOM_PAINT.size()]
	hull(m, h, top, top, bottom, OFFWHITE, 0.38, 0.04, 0.55)
	if keel:
		var s := hull_at(h, 0.5)
		m.frustum(Vector3(0, -0.85, float(s.z) + 0.1), Vector2(0.12, 0.7), Vector2(0.14, 1.0), 0.86, Color(0.18, 0.18, 0.2))
	# cuddy
	var t0 := 0.55
	var t1 := 0.82
	var rings := []
	for i in 5:
		var t := lerpf(t0, t1, float(i) / 4.0)
		var s := hull_at(h, t)
		var w: float = float(s.hb) - 0.1
		var y0: float = s.hs
		var y1: float = float(hull_at(h, t0).hs) + 0.34 - 0.1 * float(i) / 4.0
		rings.append(PackedVector3Array([Vector3(w, y0, s.z), Vector3(w * 0.85, y1, s.z), Vector3(-w * 0.85, y1, s.z), Vector3(-w, y0, s.z)]))
	m.loft(rings, [WHITE, WHITE, WHITE], false, true)
	m.fan(Array(rings[0]), WHITE, Vector3(0, 0, -1))
	m.fan(Array(rings[4]), WHITE, Vector3(0, 0, 1))
	for sd: float in [1.0, -1.0]:
		var a: Vector3 = rings[1][0 if sd > 0 else 3]
		m.box(Vector3(a.x * 0.96, a.y + 0.17, a.z + 0.12), Vector3(0.03, 0.08, 0.35), GLASS)
	m.box(Vector3(0, float(rings[0][1].y) - 0.15, float(rings[0][1].z) - 0.01), Vector3(0.4, 0.25, 0.03), WOOD)   # hatch boards
	# rudder and tiller
	var s0 := hull_at(h, 0.0)
	m.box(Vector3(0, float(s0.hs) - 0.45, float(s0.z) - 0.08), Vector3(0.04, 0.9, 0.4), WHITE.darkened(0.05))
	m.beam(Vector3(0, float(s0.hs) + 0.08, float(s0.z) - 0.05), Vector3(0, float(s0.hs) + 0.25, float(s0.z) + 1.0), 0.04, 0.05, TEAK)
	var mz: float = hull_at(h, 0.72).z
	var deck_top: float = rings[1][1].y
	var mast_h := L * 1.3
	var boom_c: Color = CANVAS[rng.randi() % 3]
	if mast_up:
		var foot := Vector3(0, deck_top, mz)
		m.cyl(foot, foot + Vector3(0, mast_h, 0), 0.05, STEEL, 6, true, 0.035)
		m.cyl(foot + Vector3(0, 0.9, 0), foot + Vector3(0, 0.95, -2.4), 0.04, STEEL, 6, true)   # boom
		m.cyl(foot + Vector3(0, 1.0, -0.15), foot + Vector3(0, 1.02, -2.2), 0.11, boom_c, 8, true, 0.07)   # sail cover
		var tip := foot + Vector3(0, mast_h, 0)
		m.cyl(tip, sheer(h, 0.99, 0.0) + Vector3(0, 0.05, 0), 0.006, STEEL, 3, false)   # forestay
		for sd: float in [1.0, -1.0]:
			m.cyl(tip + Vector3(0, -0.4, 0), sheer(h, 0.66, sd), 0.006, STEEL, 3, false)   # shrouds
			m.cyl(foot + Vector3(0, mast_h * 0.55, 0), foot + Vector3(0.35 * sd, mast_h * 0.55, 0), 0.015, STEEL, 3, false)   # spreaders
		m.cyl(tip, Vector3(0, float(s0.hs) + 0.1, float(s0.z) + 0.1), 0.005, STEEL, 3, false)   # backstay
	else:
		# mast down along the deck: a crutch aft, the bow pulpit forward
		var y := deck_top + 0.25
		m.cyl(Vector3(0, float(s0.hs), float(s0.z) + 0.2), Vector3(0, y, float(s0.z) + 0.2), 0.025, WOOD, 4, false)
		m.cyl(Vector3(0, y, float(s0.z) - 0.8), Vector3(0, y, float(s0.z) - 0.8 + mast_h), 0.05, STEEL, 6, true, 0.035)
		m.cyl(Vector3(0.15, y - 0.05, float(s0.z) - 0.2), Vector3(0.15, y - 0.05, float(s0.z) + 2.2), 0.08, boom_c, 8, true)
	return h


## A boat stored under shrink-wrap: the hull and a white or blue tent over its deck.
static func wrapped(m: MB, rng: RandomNumberGenerator, L: float, cruiser_hull: bool) -> Dictionary:
	var B := L * (0.34 if cruiser_hull else 0.37)
	var h := hull_spec(L, B, 1.75 if cruiser_hull else 1.2, 0.42 if cruiser_hull else 0.32, 0.28, 1.2, 0.5)
	var wrap: Color = WRAPS[rng.randi() % WRAPS.size()]
	var bottom: Color = BOTTOM_PAINT[rng.randi() % BOTTOM_PAINT.size()]
	hull(m, h, wrap, wrap, bottom, wrap, 0.0, 0.0, 0.5)
	var rings := []
	var hgt := 1.7 if cruiser_hull else 1.4
	for i in 12:
		var t := float(i) / 11.0 * 0.97
		var s := hull_at(h, t)
		var hb: float = float(s.hb) + 0.03
		var y0: float = float(s.hs) - 0.15
		var ridge: float = float(hull_at(h, 0.4).hs) + hgt * (1.0 - pow(maxf(t - 0.5, 0.0) * 2.0, 1.6) * 0.85)
		ridge = maxf(ridge, float(s.hs) + 0.1)
		rings.append(PackedVector3Array([Vector3(hb, y0, s.z), Vector3(hb * 0.9, lerpf(y0, ridge, 0.6), s.z), Vector3(hb * 0.45, ridge - 0.08, s.z), Vector3(0, ridge, s.z),
			Vector3(-hb * 0.45, ridge - 0.08, s.z), Vector3(-hb * 0.9, lerpf(y0, ridge, 0.6), s.z), Vector3(-hb, y0, s.z)]))
	m.loft(rings, wrap, false, true)
	m.fan(Array(rings[0]), wrap.darkened(0.05), Vector3(0, 0, -1))
	# strapping bands round it
	for i in [2, 5, 8]:
		var r: PackedVector3Array = rings[i]
		for j in r.size() - 1:
			m.cyl(r[j] * Vector3(1.01, 1.0, 1.0) + Vector3(0, 0.01, 0), r[j + 1] * Vector3(1.01, 1.0, 1.0) + Vector3(0, 0.01, 0), 0.02, wrap.darkened(0.25), 3, false)
	return h


# ------------------------------------------------------------ trailers and stands

## A boat trailer for a hull L long: galvanised (or black) frame, bunks, winch post,
## fenders, one or two axles, tail lights, a tongue jack. Returns the keel height on it.
static func trailer(m: MB, rng: RandomNumberGenerator, L: float, B: float) -> float:
	var frame := GALV.darkened(rng.randf() * 0.12) if rng.randf() < 0.75 else Color(0.1, 0.1, 0.11)
	var fy := 0.48
	var rail_x := clampf(B * 0.24, 0.38, 0.62)
	var z0 := -L * 0.5 + 0.2
	var z1 := L * 0.38
	for sd: float in [1.0, -1.0]:
		m.box(Vector3(rail_x * sd, fy, (z0 + z1) * 0.5), Vector3(0.08, 0.14, z1 - z0), frame)
		m.beam(Vector3(rail_x * sd, fy, z1), Vector3(0.0, fy, z1 + 1.7), 0.08, 0.13, frame)   # A-frame tongue
		# bunks: carpeted boards on brackets, tilted to the hull's V
		var bx := rail_x * 0.85 * sd
		m.box(Vector3(bx, fy + 0.2, (z0 + z1) * 0.5 - 0.2), Vector3(0.12, 0.06, (z1 - z0) * 0.85), CARPET, Basis(Vector3(0, 0, 1), -0.25 * sd))
		for z: float in [z0 + 0.5, (z0 + z1) * 0.5, z1 - 0.8]:
			m.box(Vector3(bx, fy + 0.1, z), Vector3(0.06, 0.18, 0.06), frame)
	for z in range(int(ceil(z0)), int(floor(z1)) + 1):
		m.box(Vector3(0, fy - 0.02, float(z)), Vector3(rail_x * 2.0 + 0.1, 0.08, 0.07), frame)   # crossmembers
	m.box(Vector3(0, fy, z0 + 0.04), Vector3(rail_x * 2.0 + 0.5, 0.07, 0.07), frame)   # light bar
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((rail_x + 0.25) * sd, fy + 0.07, z0 + 0.04), Vector3(0.16, 0.1, 0.06), TAIL)
	var tongue := Vector3(0, fy, z1 + 1.7)
	m.beam(Vector3(0, fy, z1 - 0.3), tongue + Vector3(0, 0, 0.6), 0.09, 0.12, frame)
	m.box(tongue + Vector3(0, 0.02, 0.7), Vector3(0.14, 0.1, 0.24), STEEL.darkened(0.2))   # coupler
	m.cyl(tongue + Vector3(0.14, -0.45, 0.1), tongue + Vector3(0.14, 0.35, 0.1), 0.035, STEEL.darkened(0.1), 6, true)   # jack
	m.cyl(tongue + Vector3(0.08, -0.4, 0.1), tongue + Vector3(0.2, -0.4, 0.1), 0.07, RUBBER, 8, true)
	# winch post with the winch and the bow stop roller
	var wp := Vector3(0, fy, z1 + 0.55)
	m.beam(wp, wp + Vector3(0, 0.75, -0.15), 0.07, 0.07, frame)
	m.cyl(wp + Vector3(-0.1, 0.45, 0.02), wp + Vector3(0.1, 0.45, 0.02), 0.06, STEEL, 8, true)
	m.box(wp + Vector3(0.15, 0.45, 0.06), Vector3(0.03, 0.03, 0.2), TRIM)   # crank handle
	m.cyl(wp + Vector3(-0.08, 0.74, -0.15), wp + Vector3(0.08, 0.74, -0.15), 0.05, RUBBER, 8, true)
	# axles, wheels and fenders
	var axles := 2 if L > 6.5 else 1
	var az := -L * 0.08
	for a in axles:
		var z := az + (float(a) - 0.5 * float(axles - 1)) * 0.85
		m.cyl(Vector3(-rail_x - 0.4, 0.34, z), Vector3(rail_x + 0.4, 0.34, z), 0.035, frame, 6, false)
		for sd: float in [1.0, -1.0]:
			wheel(m, Vector3((rail_x + 0.48) * sd, 0.34, z), sd, 0.34, 0.2, STEEL if frame != Color(0.1, 0.1, 0.11) else WHITE)
	for sd: float in [1.0, -1.0]:
		var fz := az
		var fl := 0.85 * float(axles) + 0.2
		m.box(Vector3((rail_x + 0.48) * sd, 0.74, fz), Vector3(0.3, 0.035, fl), frame.lightened(0.05))
		m.box(Vector3((rail_x + 0.33) * sd, 0.6, fz), Vector3(0.03, 0.28, fl), frame)
		m.box(Vector3((rail_x + 0.2) * sd, fy, fz), Vector3(0.3, 0.06, 0.08), frame)
	return fy + 0.24


## A tyre with a rim on an axle along X (`side` +1 for the right, so the rim faces out).
static func wheel(m: MB, c: Vector3, side: float, r: float, w: float, rim: Color) -> void:
	var hw := w * 0.5
	m.cyl(c + Vector3(-hw, 0, 0), c + Vector3(hw, 0, 0), r, RUBBER, 12, true)
	m.cyl(c + Vector3(hw * side, 0, 0), c + Vector3((hw + 0.012) * side, 0, 0), r * 0.62, rim, 10, true)
	m.cyl(c + Vector3((hw + 0.012) * side, 0, 0), c + Vector3((hw + 0.04) * side, 0, 0), r * 0.2, rim.darkened(0.15), 6, true)


## Jack stands and keel blocks holding a hull up off the gravel with its keel at `ky`.
static func stands(m: MB, h: Dictionary, ky: float) -> void:
	for t: float in [0.18, 0.45, 0.62]:
		var s := hull_at(h, t)
		m.box(Vector3(0, ky * 0.5, float(s.z)), Vector3(0.3, ky, 0.35), WOOD.darkened(0.1 * t))   # keel blocks
		for k in 3:
			m.box(Vector3(0, ky * float(k + 1) / 3.0 - 0.02, float(s.z)), Vector3(0.36, 0.015, 0.4), WOOD.darkened(0.3))
	for t: float in [0.25, 0.6]:
		var s := hull_at(h, t)
		for sd: float in [1.0, -1.0]:
			var on := _side(h, s, t, float(s.ch) + (float(s.hs) - float(s.ch)) * 0.25, sd) + Vector3(0, ky, 0)
			var base := Vector3(on.x + 0.35 * sd, 0, on.z)
			m.cyl(base + Vector3(0, 0.05, 0), on, 0.025, Color(0.25, 0.27, 0.3), 5, false)
			m.box(on, Vector3(0.05, 0.12, 0.12), Color(0.15, 0.15, 0.15), Basis(Vector3(0, 0, 1), 0.4 * sd))
			for k in 3:
				var a := TAU * float(k) / 3.0
				m.cyl(base + Vector3(0, 0.45, 0), base + Vector3(cos(a) * 0.3, 0, sin(a) * 0.3), 0.018, Color(0.25, 0.27, 0.3), 4, false)


## Builds a whole stored boat as a MeshInstance (in boat metres): `kind` is "console",
## "cruiser", "flybridge", "sail", "wrap" or "trailer" (an empty one); `on_trailer`
## puts it on a trailer, else on stands. Returns [mesh_instance, length].
static func yard_boat(kind: String, rng: RandomNumberGenerator, on_trailer: bool) -> Array:
	var m := MB.new()
	var L := 6.5
	var ky := 0.55
	match kind:
		"console":
			L = rng.randf_range(5.8, 7.6)
		"cruiser":
			L = rng.randf_range(8.2, 10.0)
		"flybridge":
			L = rng.randf_range(9.0, 10.5)
		"sail":
			L = rng.randf_range(5.0, 6.2)
		"wrap":
			L = rng.randf_range(6.5, 9.5)
		"trailer":
			L = rng.randf_range(5.0, 8.0)
	var B := L * 0.37
	if on_trailer or kind == "trailer":
		ky = trailer(m, rng, L, B)
	if kind == "trailer":
		return [_mi(m), L + 2.4]
	var keel := kind == "sail" and not on_trailer
	if keel:
		ky = 0.95
	m.xf = Transform3D(Basis.IDENTITY, Vector3(0, ky, 0))
	var h: Dictionary
	match kind:
		"console":
			h = center_console(m, rng, L)
		"cruiser":
			h = cruiser(m, rng, L, false)
		"flybridge":
			h = cruiser(m, rng, L, true)
		"sail":
			h = sailboat(m, rng, L, rng.randf() < 0.45, keel)
		_:
			h = wrapped(m, rng, L, L > 8.0)
	m.xf = Transform3D.IDENTITY
	if not on_trailer:
		stands(m, h, ky if not keel else 0.1)
		if keel:
			m.box(Vector3(0, 0.05, float(hull_at(h, 0.5).z) + 0.1), Vector3(0.5, 0.1, 1.2), WOOD)
	return [_mi(m), L + (2.4 if on_trailer else 0.0)]


# ------------------------------------------------------------ chain-link fence

## A chain-link fence in tiles from a to b (local points on the ground, `ground` gives
## the height at a point): galvanised posts, a top rail and see-through mesh.
static func fence(parent: Node3D, pts: Array, ground: Callable, height := 0.8, post_every := 1.0) -> void:
	var m := MB.new()
	var mesh_st := SurfaceTool.new()
	mesh_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mesh_n := 0
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n := maxi(1, int(ceil(a.distance_to(b) / post_every)))
		var prev := Vector3.ZERO
		for k in n + 1:
			var p := a.lerp(b, float(k) / float(n))
			var g := Vector3(p.x, float(ground.call(p)), p.y)
			m.cyl(g + Vector3(0, -0.05, 0), g + Vector3(0, height + 0.03, 0), 0.022 if k in [0, n] else 0.016, GALV, 6, true)
			if k > 0:
				m.cyl(prev + Vector3(0, height, 0), g + Vector3(0, height, 0), 0.012, GALV, 5, false)
				m.cyl(prev + Vector3(0, 0.04, 0), g + Vector3(0, 0.04, 0), 0.004, GALV, 3, false)   # bottom wire
				for q in [[prev, g + Vector3(0, 0, 0)]]:
					var a3: Vector3 = q[0] + Vector3(0, 0.03, 0)
					var b3: Vector3 = q[1] + Vector3(0, 0.03, 0)
					var c3 := b3 + Vector3(0, height - 0.03, 0)
					var d3 := a3 + Vector3(0, height - 0.03, 0)
					for v in [a3, b3, c3, a3, c3, d3]:
						mesh_st.set_normal(Vector3.UP)
						mesh_st.add_vertex(v)
					mesh_n += 1
			prev = g
	_mi(m, parent)
	if mesh_n > 0:
		if _fence_mat == null:
			_fence_mat = StandardMaterial3D.new()
			_fence_mat.albedo_color = Color(0.62, 0.64, 0.65, 0.32)
			_fence_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_fence_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_fence_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var mi := MeshInstance3D.new()
		mi.mesh = mesh_st.commit()
		mi.material_override = _fence_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


# ------------------------------------------------------------ cars and trucks

const CAR_PAINT := [Color(0.72, 0.1, 0.1), Color(0.9, 0.9, 0.9), Color(0.13, 0.13, 0.15), Color(0.2, 0.3, 0.52),
	Color(0.55, 0.57, 0.6), Color(0.28, 0.4, 0.3), Color(0.8, 0.72, 0.55), Color(0.42, 0.12, 0.14), Color(0.35, 0.36, 0.38)]


## A car body skinned through stations (z, bottom y, top y, half width), with rounded
## upper corners. Returns nothing; the greenhouse goes on top separately.
static func _body(m: MB, st: Array, paint: Color) -> void:
	var rings := []
	for s in st:
		var z: float = s[0]
		var y0: float = s[1]
		var y1: float = s[2]
		var w: float = s[3]
		var r := minf(0.12, (y1 - y0) * 0.3)
		rings.append(PackedVector3Array([Vector3(w - 0.04, y0, z), Vector3(w, y0 + 0.08, z), Vector3(w, y1 - r, z), Vector3(w - r * 0.7, y1, z),
			Vector3(-w + r * 0.7, y1, z), Vector3(-w, y1 - r, z), Vector3(-w, y0 + 0.08, z), Vector3(-w + 0.04, y0, z)]))
	m.loft(rings, paint, true, true)
	m.fan(Array(rings[0]), paint, Vector3(0, 0, -1))
	m.fan(Array(rings[rings.size() - 1]), paint, Vector3(0, 0, 1))


## The cabin: windshield from za (at the belt) up to the roof at zb, roof to zc, back
## glass down to zd. `belt` and `roof` heights, `wb`/`wr` half widths there.
static func _cabin(m: MB, za: float, zb: float, zc: float, zd: float, belt: float, roof: float, wb: float, wr: float, paint: Color, c_pillar := false) -> void:
	var A := [Vector3(wb, belt, za), Vector3(-wb, belt, za)]
	var Bv := [Vector3(wr, roof, zb), Vector3(-wr, roof, zb)]
	var C := [Vector3(wr, roof, zc), Vector3(-wr, roof, zc)]
	var D := [Vector3(wb, belt, zd), Vector3(-wb, belt, zd)]
	var mid := Vector3(0, (belt + roof) * 0.5, (za + zd) * 0.5)
	m.quad_c(A[0], A[1], Bv[1], Bv[0], GLASS, mid)                  # windshield
	m.quad_c(Bv[0], Bv[1], C[1], C[0], paint, mid)                   # roof
	m.quad_c(C[0], C[1], D[1], D[0], GLASS, mid)                     # back glass
	for k in 2:
		m.quad_c(A[k], Bv[k], C[k], D[k], GLASS, mid)                 # side glass
	# pillars and the roof's edge
	for k in 2:
		var sd := 1.0 if k == 0 else -1.0
		m.cyl(A[k] + Vector3(0.01 * sd, 0, 0), Bv[k] + Vector3(0.01 * sd, 0, 0), 0.04, paint, 4, false)
		m.cyl(C[k] + Vector3(0.01 * sd, 0, 0), D[k] + Vector3(0.01 * sd, 0, 0), 0.07 if c_pillar else 0.04, paint, 4, false)
		var bz := (za + zd) * 0.5 - 0.05
		var top_z := clampf(bz, zc, zb)
		m.cyl(Vector3(lerpf(wb, wr, 0.0) * sd, belt, bz), Vector3(wr * sd, roof, top_z), 0.04, paint, 4, false)   # B pillar
		m.cyl(Bv[k], C[k], 0.035, paint, 4, false)
		if c_pillar:
			var cpt: Vector3 = C[k].lerp(D[k], 0.5)
			m.quad(C[k] + Vector3(0.012 * sd, 0, 0), cpt + Vector3(0.012 * sd, 0, 0) + (D[k] - C[k]) * 0.15, D[k] + Vector3(0.012 * sd, 0, 0), D[k] + Vector3(0.012 * sd, 0, (C[k].z - D[k].z) * 0.5), paint, Vector3(sd, 0, 0))


## Bumpers, grille, plate, mirrors and taillights at the two ends of a car body.
static func _car_trim(m: MB, front_z: float, rear_z: float, y: float, w: float, belt: float, mirror_z: float, chrome: bool) -> void:
	var bump := STEEL if chrome else Color(0.16, 0.16, 0.17)
	m.box(Vector3(0, y, front_z + 0.04), Vector3(w * 2.0 + 0.04, 0.16, 0.12), bump)
	m.box(Vector3(0, y, rear_z - 0.04), Vector3(w * 2.0 + 0.04, 0.16, 0.12), bump)
	m.box(Vector3(0, y + 0.17, front_z + 0.01), Vector3(w * 0.9, 0.14, 0.04), TRIM)    # grille
	m.box(Vector3(0, y + 0.02, rear_z - 0.11), Vector3(0.32, 0.12, 0.02), Color(0.92, 0.92, 0.88))   # plate
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((w - 0.12) * sd, y + 0.22, rear_z + 0.005), Vector3(0.22, 0.12, 0.03), TAIL)
		m.box(Vector3((w + 0.07) * sd, belt + 0.06, mirror_z), Vector3(0.1, 0.09, 0.06), TRIM)


static func _lights(n: Node3D, pts: Array, size: Vector3, col: Color, name: String) -> void:
	var m := MB.new()
	for p in pts:
		m.box(p, size, Color.WHITE)
	var mi := MeshInstance3D.new()
	mi.mesh = m.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	mi.name = name
	n.add_child(mi)


## A car or truck (metres, nose +Z, on the ground): "sedan", "wagon", "pickup" or
## "box". Head- and taillights are children named Lights and Tail (night glow).
static func car(kind: String, rng: RandomNumberGenerator, paint := Color(0, 0, 0, 0)) -> Node3D:
	if paint.a == 0.0:
		paint = CAR_PAINT[rng.randi() % CAR_PAINT.size()]
	var n := Node3D.new()
	var m := MB.new()
	var fz := 2.3
	var rz := -2.3
	var w := 0.88
	var wr := 0.32
	var wheel_z := [1.4, -1.4]
	var head_y := 0.75
	match kind:
		"pickup":
			fz = 2.55
			rz = -2.55
			w = 0.92
			wr = 0.38
			wheel_z = [1.65, -1.55]
			head_y = 0.92
			_body(m, [[fz, 0.5, 0.9, w - 0.06], [fz - 0.12, 0.45, 1.02, w], [1.2, 0.45, 1.08, w], [-0.3, 0.45, 1.08, w]], paint)
			_cabin(m, 1.15, 0.65, -0.1, -0.28, 1.08, 1.75, w - 0.06, w - 0.14, paint)
			# the bed: floor, sides and tailgate, open on top
			var by := 0.55
			m.box(Vector3(0, by + 0.05, (rz - 0.3) * 0.5), Vector3(w * 2.0, 0.1, -0.3 - rz), paint.darkened(0.15))
			for sd: float in [1.0, -1.0]:
				m.box(Vector3((w - 0.04) * sd, (by + 1.05) * 0.5 + 0.02, (rz - 0.3) * 0.5), Vector3(0.08, 1.05 - by, -0.3 - rz), paint)
				m.box(Vector3((w - 0.04) * sd, 1.075, (rz - 0.3) * 0.5), Vector3(0.1, 0.03, -0.3 - rz), paint.darkened(0.2))
			m.box(Vector3(0, (by + 1.05) * 0.5 + 0.02, rz + 0.04), Vector3(w * 2.0, 1.05 - by, 0.08), paint)
			m.box(Vector3(0, (by + 1.05) * 0.5 + 0.02, -0.32), Vector3(w * 2.0, 1.05 - by, 0.06), paint)
			_car_trim(m, fz, rz, 0.5, w, 1.08, 0.9, true)
		"wagon":
			_body(m, [[fz, 0.36, 0.72, w - 0.08], [fz - 0.1, 0.3, 0.84, w], [1.3, 0.3, 0.96, w], [0.9, 0.3, 1.0, w], [-2.0, 0.3, 1.02, w], [rz + 0.08, 0.3, 0.98, w], [rz, 0.36, 0.86, w - 0.06]], paint)
			_cabin(m, 0.9, 0.2, -1.95, -2.15, 1.0, 1.55, w - 0.06, w - 0.16, paint)
			for sd: float in [1.0, -1.0]:
				m.cyl(Vector3((w - 0.22) * sd, 1.6, 0.0), Vector3((w - 0.22) * sd, 1.6, -1.8), 0.025, TRIM, 4, true)   # roof rails
			_car_trim(m, fz, rz, 0.4, w, 1.0, 0.75, false)
		"box":
			fz = 3.3
			rz = -3.4
			w = 1.1
			wr = 0.42
			wheel_z = [2.35, -1.9]
			head_y = 1.0
			_body(m, [[fz, 0.55, 1.0, w - 0.08], [fz - 0.12, 0.5, 1.25, w], [1.6, 0.5, 1.35, w], [1.2, 0.5, 1.35, w]], paint)
			_cabin(m, 2.25, 1.85, 1.25, 1.2, 1.35, 2.35, w - 0.05, w - 0.1, paint)
			var box_c := WHITE if rng.randf() < 0.7 else OFFWHITE
			m.box(Vector3(0, 1.85, (1.15 + rz) * 0.5), Vector3(2.4, 2.7, 1.15 - rz), box_c)
			m.box(Vector3(0, 0.62, (1.15 + rz) * 0.5), Vector3(1.6, 0.25, 1.15 - rz - 0.2), Color(0.2, 0.2, 0.21))
			m.box(Vector3(1.205, 2.2, (1.15 + rz) * 0.5), Vector3(0.01, 0.35, (1.15 - rz) * 0.8), paint)   # stripe on the box
			m.box(Vector3(-1.205, 2.2, (1.15 + rz) * 0.5), Vector3(0.01, 0.35, (1.15 - rz) * 0.8), paint)
			m.box(Vector3(0, 1.85, rz - 0.01), Vector3(2.2, 2.4, 0.02), box_c.darkened(0.12))   # roll door
			for k in 8:
				m.box(Vector3(0, 0.75 + k * 0.3, rz - 0.025), Vector3(2.2, 0.02, 0.01), box_c.darkened(0.25))
			_car_trim(m, fz, rz, 0.55, w, 1.35, 1.6, false)
		_:   # sedan
			_body(m, [[fz, 0.36, 0.66, w - 0.08], [fz - 0.1, 0.3, 0.8, w], [1.6, 0.3, 0.88, w], [0.95, 0.3, 0.95, w], [-1.5, 0.3, 0.96, w], [-1.9, 0.3, 0.94, w], [rz + 0.08, 0.3, 0.9, w], [rz, 0.36, 0.78, w - 0.06]], paint)
			_cabin(m, 0.95, 0.25, -0.95, -1.5, 0.95, 1.42, w - 0.05, w - 0.17, paint, true)
			_car_trim(m, fz, rz, 0.4, w, 0.95, 0.8, rng.randf() < 0.4)
	var rim := STEEL if rng.randf() < 0.7 else Color(0.2, 0.2, 0.22)
	for z: float in wheel_z:
		for sd: float in [1.0, -1.0]:
			wheel(m, Vector3((w - 0.1) * sd, wr, z), sd, wr, 0.22, rim)
			if kind == "box" and z < 0:
				wheel(m, Vector3((w - 0.36) * sd, wr, z), sd, wr, 0.2, rim)
			m.box(Vector3((w - 0.17) * sd, wr + 0.05, z), Vector3(0.12, wr * 1.7, wr * 2.3), Color(0.05, 0.05, 0.05))   # wheel well shadow
	_mi(m, n)
	_lights(n, [Vector3(w - 0.2, head_y, fz + 0.01), Vector3(-w + 0.2, head_y, fz + 0.01)], Vector3(0.26, 0.12, 0.04), Color(0.95, 0.93, 0.85), "Lights")
	return n


# ------------------------------------------------------------ houses

const SIDING := [Color(0.93, 0.92, 0.88), Color(0.93, 0.92, 0.88), Color(0.9, 0.86, 0.72), Color(0.92, 0.84, 0.56),
	Color(0.56, 0.64, 0.71), Color(0.44, 0.5, 0.56), Color(0.55, 0.19, 0.15), Color(0.6, 0.66, 0.52),
	Color(0.58, 0.5, 0.4), Color(0.76, 0.77, 0.75), Color(0.24, 0.3, 0.4), Color(0.82, 0.78, 0.7)]
const ROOFS := [Color(0.22, 0.22, 0.24), Color(0.3, 0.3, 0.31), Color(0.36, 0.28, 0.22), Color(0.42, 0.41, 0.39), Color(0.27, 0.3, 0.33)]
const SHUTTERS := [Color(0.1, 0.1, 0.11), Color(0.14, 0.26, 0.18), Color(0.14, 0.18, 0.3), Color(0.38, 0.1, 0.1), Color(0.3, 0.3, 0.3)]
const DOORS := [Color(0.6, 0.1, 0.09), Color(0.1, 0.1, 0.11), Color(0.14, 0.2, 0.34), Color(0.16, 0.3, 0.2), Color(0.45, 0.3, 0.18), Color(0.93, 0.92, 0.88)]
const BRICK := Color(0.52, 0.27, 0.2)
const FOUNDATION := Color(0.56, 0.55, 0.52)
const HOUSE_STYLES := ["cape", "saltbox", "ranch", "colonial"]


## Walls and a gable roof: W wide (x), D deep (z), front eaves at hf, back eaves at hb,
## ridge at (rz, ry). Front wall at +z. Gable ends get the wall colour.
static func _shell(m: MB, W: float, D: float, hf: float, hb: float, rz: float, ry: float, wall: Color, roof: Color, trim: Color, o := 0.12) -> void:
	var y0 := 0.12
	var hw := W * 0.5
	var hd := D * 0.5
	m.box(Vector3(0, (y0 - 0.4) * 0.5, 0), Vector3(W + 0.04, y0 + 0.4, D + 0.04), FOUNDATION)   # (deep, for sloped lots)
	var c := Vector3(0, (hf + hb) * 0.25 + y0, 0)
	m.quad_c(Vector3(-hw, y0, hd), Vector3(hw, y0, hd), Vector3(hw, hf, hd), Vector3(-hw, hf, hd), wall, c)
	m.quad_c(Vector3(-hw, y0, -hd), Vector3(hw, y0, -hd), Vector3(hw, hb, -hd), Vector3(-hw, hb, -hd), wall, c)
	# clapboard lines (shingled walls get fewer, wider courses)
	var lap := wall.darkened(0.1)
	var y := y0 + 0.09
	while y < maxf(hf, hb) - 0.04:
		if y < hf - 0.02:
			m.quad(Vector3(-hw, y, hd + 0.004), Vector3(hw, y, hd + 0.004), Vector3(hw, y + 0.012, hd + 0.004), Vector3(-hw, y + 0.012, hd + 0.004), lap, Vector3(0, 0, 1))
		if y < hb - 0.02:
			m.quad(Vector3(-hw, y, -hd - 0.004), Vector3(hw, y, -hd - 0.004), Vector3(hw, y + 0.012, -hd - 0.004), Vector3(-hw, y + 0.012, -hd - 0.004), lap, Vector3(0, 0, -1))
		for sd: float in [1.0, -1.0]:
			var x: float = (hw + 0.004) * sd
			var zf := hd if y < hf else lerpf(rz, hd, (ry - y) / maxf(ry - hf, 0.01))
			var zb := -hd if y < hb else lerpf(rz, -hd, (ry - y) / maxf(ry - hb, 0.01))
			if y < ry - 0.05:
				m.quad(Vector3(x, y, zb), Vector3(x, y, zf), Vector3(x, y + 0.012, zf), Vector3(x, y + 0.012, zb), lap, Vector3(sd, 0, 0))
		y += 0.09
	for sd: float in [1.0, -1.0]:
		var x: float = hw * sd
		m.fan([Vector3(x, y0, hd), Vector3(x, hf, hd), Vector3(x, ry, rz), Vector3(x, hb, -hd), Vector3(x, y0, -hd)], wall, Vector3(sd, 0, 0))
		# corner boards
		m.box(Vector3(x, (y0 + hf) * 0.5, hd), Vector3(0.06, hf - y0, 0.06), trim)
		m.box(Vector3(x, (y0 + hb) * 0.5, -hd), Vector3(0.06, hb - y0, 0.06), trim)
	# roof slabs with overhangs, fascia and rake boards
	var th := 0.05
	var sf := (ry - hf) / maxf(hd - rz, 0.01)
	var sb := (ry - hb) / maxf(hd + rz, 0.01)
	var fe := Vector3(0, hf - sf * o, hd + o)
	var be := Vector3(0, hb - sb * o, -hd - o)
	var rg := Vector3(0, ry + 0.02, rz)
	var xo := hw + o * 0.7
	for e: Vector3 in [fe, be]:
		var out := Vector3(0, 1, 0.3 if e.z > 0 else -0.3)
		m.quad(Vector3(-xo, e.y, e.z), Vector3(xo, e.y, e.z), Vector3(xo, rg.y, rg.z), Vector3(-xo, rg.y, rg.z), roof, out)
		m.quad(Vector3(-xo, e.y - th, e.z), Vector3(xo, e.y - th, e.z), Vector3(xo, rg.y - th, rg.z), Vector3(-xo, rg.y - th, rg.z), trim, -out)
		m.quad(Vector3(-xo, e.y - th - 0.04, e.z), Vector3(xo, e.y - th - 0.04, e.z), Vector3(xo, e.y, e.z), Vector3(-xo, e.y, e.z), trim, Vector3(0, 0, signf(e.z)))
		for sd: float in [1.0, -1.0]:
			var x: float = xo * sd
			m.quad(Vector3(x, e.y - th - 0.03, e.z), Vector3(x, rg.y - th - 0.03, rg.z), Vector3(x, rg.y, rg.z), Vector3(x, e.y, e.z), trim, Vector3(sd, 0, 0))
	m.box(Vector3(0, rg.y + 0.01, rg.z), Vector3(xo * 2.0, 0.04, 0.08), roof.darkened(0.15))   # ridge cap


## Where the roof is at depth z (for dormers and chimneys).
static func _roof_y(D: float, hf: float, hb: float, rz: float, ry: float, z: float) -> float:
	var hd := D * 0.5
	if z >= rz:
		return lerpf(ry, hf, (z - rz) / maxf(hd - rz, 0.01))
	return lerpf(ry, hb, (rz - z) / maxf(hd + rz, 0.01))


## A double-hung window on a wall: `xf` puts its centre on the wall, facing +Z.
static func _window(m: MB, xf: Transform3D, w: float, h: float, trim: Color, shutter: Color, shutters: bool) -> void:
	var keep := m.xf
	m.xf = keep * xf
	var f := 0.035
	m.box(Vector3(0, 0, 0.005), Vector3(w, h, 0.01), GLASS)
	m.box(Vector3(0, h * 0.5 + f * 0.5, 0.02), Vector3(w + f * 2.0, f, 0.04), trim)
	m.box(Vector3(0, -h * 0.5 - f * 0.5, 0.025), Vector3(w + f * 3.0, f * 1.2, 0.05), trim)   # sill
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((w * 0.5 + f * 0.5) * sd, 0, 0.02), Vector3(f, h, 0.04), trim)
		if shutters:
			m.box(Vector3((w * 0.5 + f + w * 0.27) * sd, 0, 0.015), Vector3(w * 0.5, h + f, 0.03), shutter)
	m.box(Vector3(0, 0, 0.015), Vector3(w, f * 0.6, 0.02), trim)          # meeting rail
	m.box(Vector3(0, 0, 0.012), Vector3(f * 0.4, h, 0.015), trim)          # muntins
	for y: float in [-h * 0.25, h * 0.25]:
		m.box(Vector3(0, y, 0.012), Vector3(w, f * 0.4, 0.015), trim)
	m.xf = keep


## A front door with its trim, a light beside it and stone steps out to the walk.
static func _door(m: MB, xf: Transform3D, door: Color, trim: Color, steps: int) -> void:
	var keep := m.xf
	m.xf = keep * xf
	var w := 0.34
	var h := 0.68
	m.box(Vector3(0, h * 0.5, 0.01), Vector3(w, h, 0.02), door)
	for k in 2:
		m.box(Vector3(0, h * (0.3 + 0.4 * k), 0.022), Vector3(w * 0.7, h * 0.28, 0.006), door.darkened(0.15))   # panels
	m.box(Vector3(w * 0.36, h * 0.47, 0.03), Vector3(0.025, 0.025, 0.02), Color(0.7, 0.6, 0.3))   # knob
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((w * 0.5 + 0.025) * sd, h * 0.5 + 0.02, 0.02), Vector3(0.05, h + 0.04, 0.04), trim)
	m.box(Vector3(0, h + 0.06, 0.025), Vector3(w + 0.16, 0.07, 0.05), trim)
	m.box(Vector3(w * 0.5 + 0.12, h * 0.72, 0.03), Vector3(0.04, 0.07, 0.04), TRIM)   # porch light
	for k in steps:
		var top := -k * 0.06   # (solid stone, on down into the ground)
		m.box(Vector3(0, (top - 0.4) * 0.5, 0.09 + k * 0.1), Vector3(w + 0.22 + k * 0.06, top + 0.4, 0.18), FOUNDATION.lightened(0.05))
	m.xf = keep


static func _chimney(m: MB, x: float, z: float, y0: float, y1: float, w := 0.24) -> void:
	m.box(Vector3(x, (y0 + y1) * 0.5, z), Vector3(w, y1 - y0, w), BRICK)
	m.box(Vector3(x, y1 + 0.02, z), Vector3(w + 0.05, 0.05, w + 0.05), BRICK.darkened(0.25))
	m.box(Vector3(x, y1 + 0.06, z), Vector3(w * 0.4, 0.06, w * 0.4), TRIM)


## A house (tiles, front door +Z, on the ground). `style` is one of HOUSE_STYLES; the rng
## picks its colours, shutters, porch, dormers, chimney and garage. `winter` frosts roofs.
static func house(style: String, rng: RandomNumberGenerator, winter := false) -> Node3D:
	var n := Node3D.new()
	var m := MB.new()
	var wall: Color = SIDING[rng.randi() % SIDING.size()]
	var roof: Color = ROOFS[rng.randi() % ROOFS.size()]
	if winter:
		roof = roof.lerp(Color(0.9, 0.92, 0.95), 0.75)
	var trim := WHITE if wall.get_luminance() < 0.8 else Color(0.97, 0.97, 0.95)
	var shutter: Color = SHUTTERS[rng.randi() % SHUTTERS.size()]
	if wall.get_luminance() < 0.35:
		shutter = WHITE
	var shutters := rng.randf() < 0.7
	var door: Color = DOORS[rng.randi() % DOORS.size()]
	var ww := 0.26
	var wh := 0.4
	var D := 1.7
	var W := 2.4
	var drive_x := 0.0
	var garage := false
	var porch := false
	match style:
		"saltbox":
			W = 2.3
			D = 1.9
			var hf := 1.95
			var hb := 1.0
			var rz := 0.2
			var ry := 2.62
			_shell(m, W, D, hf, hb, rz, ry, wall, roof, trim)
			var fz := D * 0.5
			_door(m, Transform3D(Basis.IDENTITY, Vector3(0, 0.12, fz)), door, trim, 2)
			for x: float in [-0.75, -0.42, 0.42, 0.75]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 0.62, fz)), ww, wh, trim, shutter, shutters)
			for x: float in [-0.75, -0.38, 0.0, 0.38, 0.75]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 1.5, fz)), ww, wh * 0.9, trim, shutter, shutters)
			for sd: float in [1.0, -1.0]:
				var b := Basis(Vector3.UP, PI / 2 * sd)
				_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 0.62, 0.35)), ww, wh, trim, shutter, false)
				_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 1.5, 0.4)), ww, wh * 0.9, trim, shutter, false)
				_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 0.62, -0.5)), ww, wh, trim, shutter, false)
			_chimney(m, 0.0, rz, _roof_y(D, hf, hb, rz, ry, rz) - 0.3, ry + 0.45, 0.32)
		"ranch":
			W = 2.9
			D = 1.5
			var h := 1.0
			var ry := h + 0.45
			_shell(m, W, D, h, h, 0.0, ry, wall, roof, trim, 0.16)
			var fz := D * 0.5
			_door(m, Transform3D(Basis.IDENTITY, Vector3(0.35, 0.12, fz)), door, trim, 1)
			# picture window with flanking panes, then a pair of bedroom windows
			var pw := Transform3D(Basis.IDENTITY, Vector3(-0.35, 0.54, fz))
			m.box(pw.origin + Vector3(0, 0, 0.005), Vector3(0.7, 0.42, 0.01), GLASS)
			for y: float in [0.23, -0.23]:
				m.box(pw.origin + Vector3(0, y, 0.02), Vector3(0.76, 0.04, 0.04), trim)
			for x: float in [-0.36, -0.12, 0.12, 0.36]:
				m.box(pw.origin + Vector3(x, 0, 0.02), Vector3(0.035, 0.46, 0.04), trim)
			for x: float in [0.85, 1.2]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 0.56, fz)), ww, wh * 0.8, trim, shutter, shutters)
			_chimney(m, W * 0.5 + 0.14, -0.1, 0.0, ry + 0.3, 0.28)
			if rng.randf() < 0.6:
				# attached garage, set back a little, with a paneled door and a driveway lamp
				var g := Transform3D(Basis.IDENTITY, Vector3(-W * 0.5 - 0.6, 0, -0.08))
				drive_x = -W * 0.5 - 0.6
				garage = true
				var keep := m.xf
				m.xf = g
				_shell(m, 1.2, D - 0.15, 0.9, 0.9, 0.0, 0.9 + 0.4, wall, roof, trim, 0.12)
				var gd := Color(0.95, 0.95, 0.93) if wall.get_luminance() < 0.75 else Color(0.78, 0.78, 0.76)
				m.box(Vector3(0, 0.46, (D - 0.15) * 0.5 + 0.01), Vector3(0.9, 0.68, 0.02), gd)
				for k in 4:
					m.box(Vector3(0, 0.17 + k * 0.17, (D - 0.15) * 0.5 + 0.022), Vector3(0.9, 0.012, 0.006), gd.darkened(0.3))
				m.xf = keep
			for sd: float in [1.0, -1.0]:
				_window(m, Transform3D(Basis(Vector3.UP, PI / 2 * sd), Vector3(W * 0.5 * sd, 0.62, 0.3)), ww, wh * 0.85, trim, shutter, false)
		"colonial":
			W = 2.5
			D = 1.7
			var h := 1.95
			var ry := h + 0.7
			_shell(m, W, D, h, h, 0.0, ry, wall, roof, trim)
			var fz := D * 0.5
			_door(m, Transform3D(Basis.IDENTITY, Vector3(0, 0.12, fz)), door, trim, 2)
			for x: float in [-0.85, -0.45, 0.45, 0.85]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 0.62, fz)), ww, wh, trim, shutter, shutters)
			for x: float in [-0.85, -0.45, 0.0, 0.45, 0.85]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 1.52, fz)), ww, wh, trim, shutter, shutters)
			for sd: float in [1.0, -1.0]:
				var b := Basis(Vector3.UP, PI / 2 * sd)
				for z: float in [0.4, -0.4]:
					_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 1.52, z)), ww, wh, trim, shutter, false)
				_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 2.25, 0.0)), ww * 0.8, wh * 0.6, trim, shutter, false)
			for k in 3:
				_window(m, Transform3D(Basis(Vector3.UP, PI), Vector3(-0.7 + k * 0.7, 1.52, -fz)), ww, wh, trim, shutter, false)
			# portico over the door: two columns and a little gable
			for x: float in [-0.28, 0.28]:
				m.cyl(Vector3(x, 0.12, fz + 0.32), Vector3(x, 0.95, fz + 0.32), 0.035, trim, 8, true)
			m.box(Vector3(0, 0.97, fz + 0.18), Vector3(0.72, 0.06, 0.4), trim)
			m.fan([Vector3(-0.38, 1.0, fz + 0.38), Vector3(0.38, 1.0, fz + 0.38), Vector3(0, 1.22, fz + 0.38)], trim, Vector3(0, 0, 1))
			for sd: float in [1.0, -1.0]:
				m.quad(Vector3(0.38 * sd, 1.0, fz + 0.4), Vector3(0, 1.22, fz + 0.4), Vector3(0, 1.22, fz), Vector3(0.38 * sd, 1.0, fz), roof, Vector3(0.5 * sd, 1, 0))
			if rng.randf() < 0.6:
				_chimney(m, W * 0.5 + 0.13, 0.0, 0.0, ry + 0.25, 0.3)
			else:
				_chimney(m, 0.0, -0.15, ry - 0.4, ry + 0.4, 0.3)
		_:   # cape
			var h := 1.12
			var ry := h + 0.88
			_shell(m, W, D, h, h, 0.0, ry, wall, roof, trim)
			var fz := D * 0.5
			_door(m, Transform3D(Basis.IDENTITY, Vector3(0, 0.12, fz)), door, trim, 2)
			for x: float in [-0.85, -0.48, 0.48, 0.85]:
				_window(m, Transform3D(Basis.IDENTITY, Vector3(x, 0.56, fz)), ww, wh * 0.9, trim, shutter, shutters)
			for sd: float in [1.0, -1.0]:
				var b := Basis(Vector3.UP, PI / 2 * sd)
				for z: float in [0.32, -0.32]:
					_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 1.42, z)), ww * 0.9, wh * 0.8, trim, shutter, false)
				_window(m, Transform3D(b, Vector3(W * 0.5 * sd, 0.56, 0.0)), ww, wh * 0.9, trim, shutter, false)
			if rng.randf() < 0.6:
				# two dormers on the front slope
				# (low enough on the slope that the dormer's own roof stays under the ridge)
				for x: float in [-0.6, 0.6]:
					var dz := 0.5
					var dy := _roof_y(D, h, h, 0.0, ry, dz)
					var top := minf(dy + 0.36, ry - 0.16)
					var back := dz - 0.3   # (where the dormer meets the main roof)
					m.box(Vector3(x, (dy - 0.1 + top) * 0.5, (dz + 0.2 + back) * 0.5), Vector3(0.44, top - dy + 0.1, dz + 0.2 - back), wall)
					m.fan([Vector3(x - 0.22, top, dz + 0.2), Vector3(x + 0.22, top, dz + 0.2), Vector3(x, top + 0.13, dz + 0.2)], wall, Vector3(0, 0, 1))
					for sd: float in [1.0, -1.0]:
						m.quad(Vector3(x + 0.27 * sd, top - 0.03, dz + 0.25), Vector3(x, top + 0.14, dz + 0.25), Vector3(x, top + 0.14, back - 0.05), Vector3(x + 0.27 * sd, top - 0.03, back - 0.05), roof, Vector3(0.6 * sd, 1, 0))
					_window(m, Transform3D(Basis.IDENTITY, Vector3(x, (dy + top) * 0.5 + 0.02, dz + 0.2)), 0.2, 0.24, trim, shutter, false)
			_chimney(m, 0.0 if rng.randf() < 0.6 else W * 0.5 - 0.35, -0.05, ry - 0.3, ry + 0.4, 0.3)
			if rng.randf() < 0.35:
				porch = true
				# a farmer's porch across the front
				var pz := fz + 0.28
				m.box(Vector3(0, 0.13, pz), Vector3(W - 0.1, 0.06, 0.56), WOOD.lightened(0.1))
				for x: float in [-W * 0.46, -0.4, 0.4, W * 0.46]:
					m.cyl(Vector3(x, 0.16, pz + 0.24), Vector3(x, 0.92, pz + 0.24), 0.028, trim, 6, true)
				m.quad(Vector3(-W * 0.5, 0.96, pz + 0.32), Vector3(W * 0.5, 0.96, pz + 0.32), Vector3(W * 0.5, 1.03, fz), Vector3(-W * 0.5, 1.03, fz), roof, Vector3(0, 1, 0.2))
				m.box(Vector3(0, 0.93, pz + 0.3), Vector3(W, 0.05, 0.04), trim)
	if drive_x == 0.0:
		drive_x = (W * 0.5 + 0.45) * (1.0 if rng.randf() < 0.5 else -1.0)
	# a lamp post by the walk sometimes
	if rng.randf() < 0.5:
		m.cyl(Vector3(0.55, -0.3, D * 0.5 + 0.9), Vector3(0.55, 0.48, D * 0.5 + 0.9), 0.02, Color(0.15, 0.15, 0.15), 5, false)
		m.box(Vector3(0.55, 0.53, D * 0.5 + 0.9), Vector3(0.08, 0.1, 0.08), Color(0.95, 0.9, 0.7))
	_mi(m, n)
	n.set_meta("size", Vector2(W, D))
	n.set_meta("drive_x", drive_x)
	# its whole ground plan, steps, porch, garage, chimney and driveway lane included
	var x0 := -W * 0.5 - 0.35
	var x1 := W * 0.5 + 0.35
	if garage:
		x0 = -W * 0.5 - 1.25
	var z1 := D * 0.5 + (0.7 if porch else 0.45)
	n.set_meta("extent_core", Rect2(x0, -D * 0.5 - 0.2, x1 - x0, z1 + D * 0.5 + 0.2))   # (no driveway)
	x0 = minf(x0, drive_x - 0.4)
	x1 = maxf(x1, drive_x + 0.4)
	n.set_meta("extent", Rect2(x0, -D * 0.5 - 0.2, x1 - x0, z1 + D * 0.5 + 0.2))
	return n


# ------------------------------------------------------------ church and bait shop

## Clapboard lines on one face of a box (a tower, a porch wall): centre c, the face's
## outward normal n (an axis), its width along `along`, from y0 to y1.
static func _laps(m: MB, c: Vector3, n: Vector3, along: Vector3, w: float, y0: float, y1: float, col: Color, step := 0.09) -> void:
	var y := y0 + step
	while y < y1 - 0.03:
		var a := c + n * 0.004 - along * w * 0.5
		var b := c + n * 0.004 + along * w * 0.5
		m.quad(Vector3(a.x, y, a.z), Vector3(b.x, y, b.z), Vector3(b.x, y + 0.012, b.z), Vector3(a.x, y + 0.012, a.z), col, n)
		y += step


## A lancet window (pointed head) with a heavy dark frame and diamond leading:
## `xf` puts its sill centre on the wall, facing +Z. `flower_box` hangs a box under it.
static func _lancet(m: MB, xf: Transform3D, w: float, h: float, frame: Color, flower_box := false) -> void:
	var keep := m.xf
	m.xf = keep * xf
	var f := 0.05
	var peak := h + w * 0.75
	m.box(Vector3(0, h * 0.5, 0.005), Vector3(w, h, 0.01), GLASS)
	m.fan([Vector3(-w * 0.5, h, 0.006), Vector3(w * 0.5, h, 0.006), Vector3(0, peak, 0.006)], GLASS, Vector3(0, 0, 1))
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((w * 0.5 + f * 0.5) * sd, h * 0.5, 0.02), Vector3(f, h, 0.04), frame)
		m.beam(Vector3((w * 0.5 + f * 0.5) * sd, h - 0.02, 0.02), Vector3(0, peak + f * 0.7, 0.02), f, 0.04, frame)
	m.box(Vector3(0, -f * 0.5, 0.025), Vector3(w + f * 2.6, f, 0.05), frame)   # sill
	var lead := Color(0.32, 0.3, 0.27)
	var y := 0.0
	while y < h:   # diamond panes
		m.beam(Vector3(-w * 0.5, y, 0.012), Vector3(w * 0.5, y + w * 0.9, 0.012), 0.008, 0.006, lead)
		m.beam(Vector3(w * 0.5, y, 0.012), Vector3(-w * 0.5, y + w * 0.9, 0.012), 0.008, 0.006, lead)
		y += w * 0.9
	m.box(Vector3(0, h * 0.5, 0.012), Vector3(0.012, h, 0.01), frame)
	if flower_box:
		m.box(Vector3(0, -0.1, 0.06), Vector3(w + 0.12, 0.09, 0.12), frame)
		for sd: float in [1.0, -1.0]:
			m.box(Vector3(w * 0.4 * sd, -0.18, 0.04), Vector3(0.02, 0.08, 0.06), frame)
	m.xf = keep


## The little white chapel on New Plainville Rd (Booker's street view and top view,
## /mnt/project-files/town-kit/refs/church_*.png), in tiles at house size, front +Z:
## clapboard with black trim, a steep gable to the street, a small gabled entry porch
## with an X brace, pointed white double doors on black strap hinges and a lamp, lancet
## windows (flower boxes on the front two), concrete steps with iron railings, a chimney
## at the back. Out front: a notice board on white posts, a flagpole, a memorial stone,
## the walk, and granite curb blocks along the road. Metas "size", "extent", "extent_core".
static func church(winter := false) -> Node3D:
	var n := Node3D.new()
	var m := MB.new()
	var wall := WHITE
	var black := Color(0.06, 0.06, 0.065)
	var roof := Color(0.28, 0.28, 0.3)
	if winter:
		roof = roof.lerp(Color(0.9, 0.92, 0.95), 0.75)
	var W := 1.9
	var D := 3.4
	var h := 1.25
	var ry := h + 1.55
	# (the kit's shell puts its gables at the sides, so build it turned a quarter)
	m.xf = Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO)
	_shell(m, D, W, h, h, 0.0, ry, wall, roof, black, 0.14)
	m.xf = Transform3D.IDENTITY
	var fz := D * 0.5
	# windows: two on the front, three down each side, one at the back
	for sd: float in [1.0, -1.0]:
		_lancet(m, Transform3D(Basis.IDENTITY, Vector3(0.69 * sd, 0.42, fz)), 0.22, 0.5, black, true)
		var b := Basis(Vector3.UP, PI / 2 * sd)
		for z: float in [-1.05, 0.0, 1.05]:
			_lancet(m, Transform3D(b, Vector3(W * 0.5 * sd, 0.4, z)), 0.26, 0.52, black)
	_lancet(m, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.45, -fz)), 0.24, 0.5, black)
	m.cyl(Vector3(0, 2.35, fz), Vector3(0, 2.35, fz + 0.03), 0.07, black, 8)   # (iron ornament up in the gable)
	m.cyl(Vector3(0, 2.35, fz + 0.03), Vector3(0, 2.35, fz + 0.035), 0.045, wall, 8)
	# the entry porch: steep little gable, black rakes and corner boards, an X brace
	var pw := 0.8
	var pd := 0.5
	var ph := 0.98
	var pr := 1.62
	var pz := fz + pd
	m.box(Vector3(0, -0.14, fz + pd * 0.5), Vector3(pw + 0.04, 0.52, pd + 0.02), FOUNDATION)
	m.box(Vector3(0, (0.12 + ph) * 0.5, fz + pd * 0.5), Vector3(pw, ph - 0.12, pd), wall)
	m.fan([Vector3(-pw * 0.5, ph, pz), Vector3(pw * 0.5, ph, pz), Vector3(0, pr, pz)], wall, Vector3(0, 0, 1))
	_laps(m, Vector3(0, 0, pz), Vector3(0, 0, 1), Vector3.RIGHT, pw, 0.12, ph, wall.darkened(0.1))
	for sd: float in [1.0, -1.0]:
		_laps(m, Vector3(pw * 0.5 * sd, 0, fz + pd * 0.5), Vector3(sd, 0, 0), Vector3(0, 0, 1), pd, 0.12, ph, wall.darkened(0.1))
		m.box(Vector3(pw * 0.5 * sd, (0.12 + ph) * 0.5, pz), Vector3(0.05, ph - 0.12, 0.05), black)
		var eave := Vector3((pw * 0.5 + 0.1) * sd, ph - 0.07, 0)
		var top := Vector3(0, pr + 0.03, 0)
		m.quad(eave + Vector3(0, 0, pz + 0.12), top + Vector3(0, 0, pz + 0.12), top + Vector3(0, 0, fz - 0.1), eave + Vector3(0, 0, fz - 0.1), roof, Vector3(sd, 0.6, 0))
		m.beam(eave + Vector3(0, -0.02, pz + 0.1), top + Vector3(0, -0.02, pz + 0.1), 0.06, 0.07, black)   # rake board
	m.beam(Vector3(-pw * 0.5, ph, pz + 0.02), Vector3(pw * 0.5, ph, pz + 0.02), 0.04, 0.04, black)
	m.beam(Vector3(-0.3, ph + 0.03, pz + 0.025), Vector3(0.13, pr - 0.14, pz + 0.025), 0.035, 0.03, black)   # X brace
	m.beam(Vector3(0.3, ph + 0.03, pz + 0.025), Vector3(-0.13, pr - 0.14, pz + 0.025), 0.035, 0.03, black)
	# pointed double doors, white with black strap hinges, a black frame and a lamp
	var dw := 0.42
	var dh := 0.6
	var d0 := 0.12
	var dc := Color(0.95, 0.95, 0.93)
	m.box(Vector3(0, d0 + dh * 0.5, pz + 0.01), Vector3(dw, dh, 0.02), dc)
	m.fan([Vector3(-dw * 0.5, d0 + dh, pz + 0.01), Vector3(dw * 0.5, d0 + dh, pz + 0.01), Vector3(0, d0 + dh + dw * 0.5, pz + 0.01)], dc, Vector3(0, 0, 1))
	m.box(Vector3(0, d0 + (dh + dw * 0.5) * 0.5, pz + 0.024), Vector3(0.01, dh + dw * 0.5, 0.006), dc.darkened(0.3))
	for sd: float in [1.0, -1.0]:
		m.box(Vector3((dw * 0.5 + 0.03) * sd, d0 + dh * 0.5, pz + 0.025), Vector3(0.06, dh, 0.05), black)
		m.beam(Vector3((dw * 0.5 + 0.03) * sd, d0 + dh - 0.02, pz + 0.025), Vector3(0, d0 + dh + dw * 0.5 + 0.05, pz + 0.025), 0.06, 0.05, black)
		for y: float in [d0 + 0.13, d0 + dh - 0.1]:
			m.box(Vector3(dw * 0.25 * sd, y, pz + 0.026), Vector3(dw * 0.36, 0.025, 0.008), black)   # strap hinge
	m.box(Vector3(0, d0 + dh + dw * 0.5 + 0.17, pz + 0.07), Vector3(0.07, 0.1, 0.07), Color(0.92, 0.9, 0.8))   # lamp
	m.box(Vector3(0, d0 + dh + dw * 0.5 + 0.24, pz + 0.05), Vector3(0.03, 0.06, 0.06), black)
	# concrete steps with iron railings
	for k in 2:
		m.box(Vector3(0, 0.06 - k * 0.07, pz + 0.12 + k * 0.14), Vector3(dw + 0.32, 0.07, 0.26), FOUNDATION.lightened(0.12))
	for sd: float in [1.0, -1.0]:
		var rx := (dw * 0.5 + 0.12) * sd
		m.cyl(Vector3(rx, 0.1, pz + 0.04), Vector3(rx, 0.38, pz + 0.04), 0.01, black, 4, false)
		m.cyl(Vector3(rx, -0.05, pz + 0.36), Vector3(rx, 0.24, pz + 0.36), 0.01, black, 4, false)
		m.beam(Vector3(rx, 0.38, pz + 0.04), Vector3(rx, 0.24, pz + 0.36), 0.02, 0.02, black)
		m.beam(Vector3(rx, 0.2, pz + 0.04), Vector3(rx, 0.07, pz + 0.36), 0.01, 0.01, black)
	# chimney at the back on the ridge
	_chimney(m, 0.0, -fz + 0.35, ry - 0.35, ry + 0.32, 0.24)
	# the front yard: walk, notice board, flagpole, memorial stone, granite curb
	var curb_z := pz + 1.15
	m.box(Vector3(0, 0.0, (pz + 0.42 + curb_z) * 0.5), Vector3(0.38, 0.06, curb_z - pz - 0.42), FOUNDATION.lightened(0.15))
	var sb := Vector3(1.22, 0, fz + 0.3)
	for sd: float in [1.0, -1.0]:
		m.box(sb + Vector3(0.24 * sd, 0.32, 0), Vector3(0.05, 0.64, 0.05), WHITE)
	m.box(sb + Vector3(0, 0.46, 0), Vector3(0.44, 0.3, 0.04), Color(0.93, 0.93, 0.9))
	m.box(sb + Vector3(0, 0.46, 0.022), Vector3(0.38, 0.24, 0.01), Color(0.2, 0.22, 0.24))
	m.cyl(Vector3(0.55, 0.0, pz + 0.75), Vector3(0.55, 3.0, pz + 0.75), 0.025, WHITE, 6, false, 0.015)   # flagpole
	m.cyl(Vector3(0.55, 3.0, pz + 0.75), Vector3(0.55, 3.06, pz + 0.75), 0.035, Color(0.75, 0.65, 0.3), 6)
	m.box(Vector3(1.05, 0.08, pz + 0.8), Vector3(0.34, 0.2, 0.1), Color(0.5, 0.36, 0.32), Basis(Vector3.RIGHT, -0.25))   # memorial stone
	for sd: float in [1.0, -1.0]:   # (out from a gap for the walk)
		var x := 0.3
		var k2 := 0
		while x < (1.6 if sd > 0.0 else 1.3):
			var bl := 0.36 + 0.08 * ((k2 * 7 + (1 if sd > 0.0 else 0)) % 3)
			var gc := Color(0.62, 0.61, 0.57).darkened(0.05 * ((k2 * 5) % 3))
			m.box(Vector3((x + bl * 0.5) * sd, 0.04, curb_z), Vector3(bl - 0.03, 0.16, 0.2), gc)
			x += bl
			k2 += 1
	_mi(m, n)
	n.set_meta("size", Vector2(W, D + pd))
	n.set_meta("extent_core", Rect2(-W * 0.5 - 0.25, -fz - 0.25, W + 0.5, pz + 0.45 + fz + 0.25))
	n.set_meta("extent", Rect2(-1.35, -fz - 0.25, 1.6 + 1.35, curb_z + 0.15 + fz + 0.25))
	return n


## The bait shop at the size of its tiles (Bruce's at Turner, Harry's boathouse at the
## 'Gwam), front wall at z = d/2 - 0.1, on the ground, centred. Walls are cedar
## shingles and the roof asphalt, drawn in white and grey so `wall_mat` and `roof_mat`
## tint them (Story.shop_level fades and patches them); `glow_mat` lights the windows at
## night. Window centres at x = ±(w/2 - 0.8), 0.75 up, as the story props expect.
static func bait_shop(w: float, d: float, door_x: float, wall_mat: Material, roof_mat: Material, glow_mat: Material) -> Node3D:
	var n := Node3D.new()
	var mw := MB.new()   # walls (tinted)
	var mr := MB.new()   # roof (tinted)
	var md := MB.new()   # trim and fittings
	var mg := MB.new()   # window glass (glows)
	var W := w - 0.1
	var D := d - 0.2
	var hw := W * 0.5
	var hd := D * 0.5
	var hf := 1.3
	var ry := 2.2
	var y0 := 0.08
	var trim := Color(0.93, 0.92, 0.88)
	var course := Color(0.8, 0.8, 0.8)
	md.box(Vector3(0, (y0 - 0.4) * 0.5, 0), Vector3(W + 0.04, y0 + 0.4, D + 0.04), FOUNDATION)
	# walls with shingle courses (staggered butt lines)
	var c := Vector3(0, 0.7, 0)
	mw.quad_c(Vector3(-hw, y0, hd), Vector3(hw, y0, hd), Vector3(hw, hf, hd), Vector3(-hw, hf, hd), Color.WHITE, c)
	mw.quad_c(Vector3(-hw, y0, -hd), Vector3(hw, y0, -hd), Vector3(hw, hf, -hd), Vector3(-hw, hf, -hd), Color.WHITE, c)
	for sd: float in [1.0, -1.0]:
		mw.fan([Vector3(hw * sd, y0, hd), Vector3(hw * sd, hf, hd), Vector3(hw * sd, ry, 0), Vector3(hw * sd, hf, -hd), Vector3(hw * sd, y0, -hd)], Color.WHITE, Vector3(sd, 0, 0))
	var y := y0 + 0.11
	var row := 0
	while y < ry - 0.06:
		if y < hf - 0.03:
			for z: float in [hd + 0.004, -hd - 0.004]:
				mw.quad(Vector3(-hw, y, z), Vector3(hw, y, z), Vector3(hw, y + 0.016, z), Vector3(-hw, y + 0.016, z), course, Vector3(0, 0, signf(z)))
				# a few joints between the shingles of this course
				var x := -hw + 0.07 + 0.09 * (row % 2)
				while x < hw - 0.05:
					mw.quad(Vector3(x, y + 0.016, z), Vector3(x + 0.008, y + 0.016, z), Vector3(x + 0.008, y + 0.11, z), Vector3(x, y + 0.11, z), Color(0.88, 0.88, 0.88), Vector3(0, 0, signf(z)))
					x += 0.18 + 0.05 * ((row + int(x * 7.0)) % 3)
		var zh := hd if y < hf else lerpf(0.0, hd, (ry - y) / (ry - hf))
		for sd: float in [1.0, -1.0]:
			var xx: float = (hw + 0.004) * sd
			mw.quad(Vector3(xx, y, -zh), Vector3(xx, y, zh), Vector3(xx, y + 0.016, zh), Vector3(xx, y + 0.016, -zh), course, Vector3(sd, 0, 0))
		y += 0.11
		row += 1
	for sd: float in [1.0, -1.0]:
		for z: float in [hd, -hd]:
			md.box(Vector3(hw * sd, (y0 + hf) * 0.5, z), Vector3(0.07, hf - y0, 0.07), trim)   # corner boards
	md.box(Vector3(0, hf - 0.12, hd + 0.02), Vector3(W + 0.06, 0.08, 0.04), trim)   # frieze
	# roof: asphalt slabs with shingle courses, fascia, rake boards, ridge cap, a gutter
	var o := 0.16
	var sl := (ry - hf) / hd
	var xo := hw + 0.12
	for sz: float in [1.0, -1.0]:
		var ez := (hd + o) * sz
		var ey := hf - sl * o
		var out := Vector3(0, 1, 0.6 * sz)
		mr.quad(Vector3(-xo, ey, ez), Vector3(xo, ey, ez), Vector3(xo, ry + 0.02, 0), Vector3(-xo, ry + 0.02, 0), Color.WHITE, out)
		md.quad(Vector3(-xo, ey - 0.05, ez), Vector3(xo, ey - 0.05, ez), Vector3(xo, ry - 0.03, 0), Vector3(-xo, ry - 0.03, 0), trim, -out)
		md.quad(Vector3(-xo, ey - 0.1, ez), Vector3(xo, ey - 0.1, ez), Vector3(xo, ey, ez), Vector3(-xo, ey, ez), trim, Vector3(0, 0, sz))
		for k in range(1, 9):
			var t := float(k) / 9.0
			var p := Vector3(0, lerpf(ey, ry + 0.02, t) + 0.004, lerpf(ez, 0.0, t))
			mr.quad(Vector3(-xo, p.y, p.z), Vector3(xo, p.y, p.z), Vector3(xo, p.y + 0.01, p.z - 0.018 * sz), Vector3(-xo, p.y + 0.01, p.z - 0.018 * sz), course, out)
		for sd: float in [1.0, -1.0]:
			md.quad(Vector3(xo * sd, ey - 0.09, ez), Vector3(xo * sd, ry - 0.07, 0), Vector3(xo * sd, ry + 0.02, 0), Vector3(xo * sd, ey, ez), trim, Vector3(sd, 0, 0))
	mr.box(Vector3(0, ry + 0.035, 0), Vector3(xo * 2.0, 0.04, 0.12), course)   # ridge cap
	md.box(Vector3(0, hf - sl * o - 0.12, hd + o + 0.03), Vector3(xo * 2.0, 0.05, 0.06), Color(0.85, 0.85, 0.83))   # gutter
	md.box(Vector3(hw - 0.06, (y0 + hf) * 0.5 - 0.05, hd + o - 0.04), Vector3(0.04, hf - y0 - 0.1, 0.04), Color(0.85, 0.85, 0.83))   # downspout
	# gable vents
	for sd: float in [1.0, -1.0]:
		var vb := Basis(Vector3.UP, PI / 2 * sd)
		var vc := Vector3((hw + 0.01) * sd, 1.78, 0)
		md.box(vc, Vector3(0.04, 0.26, 0.32), trim)
		for k in 4:
			md.box(vc + Vector3(0.02 * sd, -0.09 + k * 0.06, 0), Vector3(0.02, 0.02, 0.26), Color(0.35, 0.33, 0.3))
		_window(md, Transform3D(vb, Vector3(hw * sd, 0.75, -0.1)), 0.34, 0.36, trim, TRIM, false)
	# front windows (big shop panes: four lights each) that glow at night
	var fz := hd
	for wx: float in [-hw + 0.75, hw - 0.75]:
		var ww := 0.55
		var wh := 0.4
		mg.box(Vector3(wx, 0.75, fz + 0.012), Vector3(ww, wh, 0.02), Color.WHITE)
		for sd: float in [1.0, -1.0]:
			md.box(Vector3(wx + (ww * 0.5 + 0.025) * sd, 0.75, fz + 0.025), Vector3(0.05, wh + 0.04, 0.05), trim)
		md.box(Vector3(wx, 0.75 + wh * 0.5 + 0.03, fz + 0.03), Vector3(ww + 0.14, 0.06, 0.06), trim)   # head
		md.box(Vector3(wx, 0.75 - wh * 0.5 - 0.025, fz + 0.04), Vector3(ww + 0.16, 0.04, 0.08), trim)   # sill
		md.box(Vector3(wx, 0.75, fz + 0.026), Vector3(ww, 0.02, 0.012), trim)
		md.box(Vector3(wx, 0.75, fz + 0.026), Vector3(0.02, wh, 0.012), trim)
	# the door: screen door over a half-glass door, frame, step, a light over it
	var dx := door_x
	var dw := 0.5
	var dh := 0.85
	md.box(Vector3(dx, y0 + dh * 0.5 - 0.04, fz + 0.01), Vector3(dw, dh, 0.02), Color(0.3, 0.2, 0.13))
	mg.box(Vector3(dx, y0 + dh * 0.68, fz + 0.022), Vector3(dw * 0.6, dh * 0.3, 0.01), Color.WHITE)
	var scr := Color(0.32, 0.4, 0.3)
	for sd: float in [1.0, -1.0]:
		md.box(Vector3(dx + (dw * 0.5 - 0.02) * sd, y0 + dh * 0.5 - 0.04, fz + 0.04), Vector3(0.04, dh, 0.02), scr)
		md.box(Vector3(dx + (dw * 0.5 + 0.03) * sd, y0 + dh * 0.5, fz + 0.02), Vector3(0.06, dh + 0.06, 0.05), trim)
	for yy: float in [y0 - 0.02, y0 + dh * 0.45, y0 + dh - 0.06]:
		md.box(Vector3(dx, yy, fz + 0.04), Vector3(dw, 0.04, 0.02), scr)
	md.box(Vector3(dx + dw * 0.32, y0 + dh * 0.45, fz + 0.06), Vector3(0.05, 0.02, 0.02), STEEL)   # handle
	md.box(Vector3(dx, y0 + dh + 0.03, fz + 0.03), Vector3(dw + 0.16, 0.06, 0.06), trim)
	md.box(Vector3(dx, y0 - 0.05, fz + 0.14), Vector3(dw + 0.3, 0.1, 0.26), WOOD.darkened(0.1))   # step
	# sign brackets at the middle (the board itself stays the world's, for its name)
	for sd: float in [1.0, -1.0]:
		md.box(Vector3(0.66 * sd, 1.1, fz + 0.03), Vector3(0.04, 0.3, 0.04), trim)
	# by the door: a live bait cooler on legs; on the back slope a stovepipe
	var cx := dx + 0.85
	md.box(Vector3(cx, 0.38, fz + 0.24), Vector3(0.52, 0.3, 0.3), Color(0.92, 0.93, 0.92))
	md.box(Vector3(cx, 0.545, fz + 0.24), Vector3(0.54, 0.04, 0.32), Color(0.2, 0.42, 0.66))
	md.box(Vector3(cx, 0.4, fz + 0.395), Vector3(0.36, 0.1, 0.01), Color(0.2, 0.42, 0.66))
	for sx: float in [1.0, -1.0]:
		md.box(Vector3(cx + 0.22 * sx, 0.12, fz + 0.24), Vector3(0.03, 0.24, 0.26), STEEL)
	var px := -hw + 0.9
	var pz := -hd * 0.5
	var py := hf + sl * (hd - absf(pz))
	md.cyl(Vector3(px, py - 0.1, pz), Vector3(px, ry + 0.4, pz), 0.05, Color(0.2, 0.2, 0.21), 8, false)
	md.cyl(Vector3(px, ry + 0.4, pz), Vector3(px, ry + 0.46, pz), 0.08, Color(0.2, 0.2, 0.21), 8)
	# a propane tank on the side and a stack of minnow buckets
	md.cyl(Vector3(hw + 0.25, 0.0, -0.3), Vector3(hw + 0.25, 0.5, -0.3), 0.13, Color(0.9, 0.9, 0.88), 10)
	md.cyl(Vector3(hw + 0.25, 0.5, -0.3), Vector3(hw + 0.25, 0.56, -0.3), 0.06, Color(0.6, 0.6, 0.6), 6)
	for mi: Array in [[mw, wall_mat], [mr, roof_mat], [md, material()], [mg, glow_mat]]:
		var inst := MeshInstance3D.new()
		inst.mesh = (mi[0] as MB).commit()
		inst.material_override = mi[1]
		n.add_child(inst)
	n.set_meta("roof", Vector4(hd + o, hf - sl * o, 0.0, ry + 0.02))   # eave z, eave y, ridge z, ridge y
	return n
