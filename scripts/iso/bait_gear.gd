class_name BaitGear
extends RefCounted
## Models of the bait gear the shop sells, built in code: the seine rolled up on its two
## poles, and a wire minnow trap. NetThrow uses the same netting for the seine in the air.

const TWINE := Color(0.86, 0.83, 0.72)
const CORK := Color(0.82, 0.42, 0.16)

static var _net_tex: ImageTexture


## Diamond mesh, clear between the strands; tiles.
static func net_texture() -> ImageTexture:
	if _net_tex:
		return _net_tex
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var a := minf(absf(fposmod(x + y + 0.5, n) - n * 0.5), absf(fposmod(x - y + 0.5, n) - n * 0.5))
			img.set_pixel(x, y, Color(1, 1, 1, clampf(3.4 - a, 0.10, 1.0)))
	img.generate_mipmaps()
	_net_tex = ImageTexture.create_from_image(img)
	return _net_tex


static func net_material(col := TWINE, tile := Vector2(8, 5)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.albedo_texture = net_texture()
	m.uv1_scale = Vector3(tile.x, tile.y, 1)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	return m


## Lying along X, about a metre long.
static func seine_rolled() -> Node3D:
	var n := Node3D.new()
	var flat := Vector3(0, 0, PI / 2.0)
	for z in [-0.045, 0.05]:   # its two poles
		ItemView._add(n, ItemView._cyl(0.022, 0.022, 1.15), Vector3(0, 0.03 * signf(z), z), Color(0.62, 0.46, 0.28), Vector3.ONE, flat)
	ItemView._add(n, ItemView._cyl(0.115, 0.115, 0.82), Vector3.ZERO, Color(0.46, 0.45, 0.37), Vector3.ONE, flat)
	var skin := ItemView._add(n, ItemView._cyl(0.123, 0.123, 0.84), Vector3.ZERO, TWINE, Vector3.ONE, flat)
	skin.material_override = net_material(TWINE, Vector2(14, 14))
	for i in 7:   # the float line, wound round
		var a := 0.5 + i * 0.42
		ItemView._add(n, ItemView._sph(0.035), Vector3(-0.36 + i * 0.12, cos(a) * 0.135, sin(a) * 0.135), CORK, Vector3(1.5, 1, 1))
	for x in [-0.25, 0.25]:   # tied up
		ItemView._add(n, ItemView._cyl(0.131, 0.131, 0.025), Vector3(x, 0, 0), Color(0.3, 0.24, 0.17), Vector3.ONE, flat)
	return n


## A wire cylinder with a funnel in at each end, lying along X.
static func minnow_trap() -> Node3D:
	var n := Node3D.new()
	var flat := Vector3(0, 0, PI / 2.0)
	var wire := Color(0.62, 0.64, 0.64)
	var tube := ItemView._cyl(0.2, 0.2, 0.8)
	tube.cap_top = false
	tube.cap_bottom = false
	var net := net_material(wire, Vector2(20, 12))
	ItemView._add(n, tube, Vector3.ZERO, wire, Vector3.ONE, flat).material_override = net
	for s in [-1.0, 1.0]:
		var funnel := ItemView._cyl(0.2, 0.05, 0.22)
		funnel.cap_top = false
		funnel.cap_bottom = false
		ItemView._add(n, funnel, Vector3(s * 0.29, 0, 0), wire, Vector3.ONE, Vector3(0, 0, -s * PI / 2.0)).material_override = net
	for x in [-0.4, 0.0, 0.4]:   # its rims
		var rim := TorusMesh.new()
		rim.inner_radius = 0.195
		rim.outer_radius = 0.212
		ItemView._add(n, rim, Vector3(x, 0, 0), wire.darkened(0.25), Vector3.ONE, flat)
	ItemView._add(n, ItemView._box(Vector3(0.03, 0.05, 0.03)), Vector3(0, 0.22, 0), wire.darkened(0.4))
	return n
