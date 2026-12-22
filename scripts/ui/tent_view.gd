class_name TentView
extends StageView
## The camp menu's 3D scene: looking in at the open flap of your tent (or your shack or
## cabin once it's built, or the rented pup tent), standing where it really is, so the
## lake, trees and sky round it are the real ones (StageView). The bedroll inside is
## where you sleep; your pack in the corner is packing up; outside on the right a plan
## is staked in the ground for the next thing to build, with the woodpile beside it.
## Picking something lifts it and rings it in pencil, as in the Pack view.
##
## Stage metres: X across, Z toward the camera (the door at z 0, the back wall at -DEPTH),
## the ground at y 0. The pack, stones, logs and sticks come from assets/models/pack/pack.glb.

## Low and a little to the right of the door: you see in, and the camp round it.
const CAM := [Vector3(0.45, 1.0, 2.75), Vector3(0.3, 0.35, -0.55)]
const FOV := 44.0
## The tent's colors and size, as the world's model (tools/blender/build_tent.py).
const FABRIC := Color("3e6648")
const FLOOR := Color("4a4437")
const RENTED := Color(0.85, 0.45, 0.18)
const WOOD := Color(0.5, 0.36, 0.23)
const WIDTH := 1.5
const HEIGHT := 1.05
const DEPTH := 2.1

var floor_y := 0.0           # the tent's floor, level over the real ground
var _lamp: OmniLight3D


## `shelter`: "tent", "rented", "platform" (the tent up on boards), "shack" or "cabin".
## `at`: the shelter on the map (its middle); `yaw`: its turn (the door faces +Z by it).
func setup(px: Vector2, shelter: String, at := Vector2.ZERO, yaw := 0.0) -> void:
	# (the stage's origin is the door: the shelter's middle is half its depth behind)
	var door := at + Vector2(sin(yaw), cos(yaw)) * DEPTH * 0.5 * M
	var big := shelter in ["platform", "shack", "cabin"]
	open_stage(px, door, yaw, CAM, FOV, 0.75 if big else 0.4, at)
	floor_y = 0.0
	for p in [Vector2(-0.75, 0.0), Vector2(0.75, 0.0), Vector2(-0.75, -DEPTH), Vector2(0.75, -DEPTH), Vector2(0, -DEPTH * 0.5)]:
		floor_y = maxf(floor_y, gy(p.x, p.y))
	_ground()
	match shelter:
		"shack", "cabin":
			_hut(shelter == "cabin")
		"platform":
			_platform()
			_tent(FABRIC, 0.12)
		"rented":
			_tent(RENTED, 0.0)
		_:
			_tent(FABRIC, 0.0)
	# a lantern inside, lit when it's dark out
	_lamp = OmniLight3D.new()
	_lamp.light_color = Color(1.0, 0.78, 0.48)
	_lamp.shadow_enabled = true
	_lamp.visible = WorldClock.daylight() < 0.6
	add_light(_lamp, Vector3(-0.1, floor_y + 0.75, -0.6), 2.6)
	if _lamp.visible:
		_lantern(Vector3(-0.1, floor_y + 0.86, -0.6))


func _box(sz: Vector3, at: Vector3, col: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.position = at + Vector3(0, floor_y, 0)
	mi.rotation = rot
	mi.material_override = _mat(col)
	stage.add_child(mi)
	return mi


func _ground() -> void:
	var worn := pal_col("path").lerp(pal_col("grass"), 0.35)
	if snow() > 0.5:
		worn = Color(0.7, 0.7, 0.72)   # trodden snow
	ground_patch(Vector2(0.4, 0.35), Vector2(1.3, 0.8), worn, worn.lerp(pal_col("grass"), 0.6))   # the trodden bit by the door
	scatter(Vector2(-2.8, -3.6), Vector2(3.0, 1.3), [
		[Vector2(0, -DEPTH * 0.5), 1.25], [Vector2(0.0, 0.25), 0.4], [Vector2(1.35, 0.25), 0.22],
		[Vector2(1.05, 0.55), 0.22], [Vector2(1.6, 0.6), 0.18], [Vector2(1.75, 0.2), 0.16], [Vector2(0.45, 2.0), 1.0]],
		50, 16, 10, 30)


## An A-frame tent with its door toward you, flaps tied back. `lift` raises it (a platform).
func _tent(col: Color, lift: float) -> void:
	var w := WIDTH
	var h := HEIGHT
	var d := DEPTH
	var slope := atan2(h, w * 0.5)
	var side := sqrt(h * h + w * w * 0.25)
	for s in [-1.0, 1.0]:
		_box(Vector3(side, 0.015, d), Vector3(s * w * 0.25, lift + h * 0.5, -d * 0.5), col, Vector3(0, 0, -s * slope))
	# the back wall: a thin triangle
	var back := PrismMesh.new()
	back.size = Vector3(w, h, 0.015)
	var bm := MeshInstance3D.new()
	bm.mesh = back
	bm.position = Vector3(0, floor_y + lift + h * 0.5, -d)
	bm.material_override = _mat(col.darkened(0.25))
	stage.add_child(bm)
	# the floor (a tub that turns up a little at the sides), and the flaps rolled up over the door
	_box(Vector3(w - 0.04, 0.012, d), Vector3(0, lift + 0.008, -d * 0.5), FLOOR)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.012, 0.1, d), Vector3(s * (w * 0.5 - 0.09), lift + 0.05, -d * 0.5), FLOOR.darkened(0.1), Vector3(0, 0, -s * 0.5))
		var roll := CylinderMesh.new()
		roll.top_radius = 0.035
		roll.bottom_radius = 0.035
		roll.height = side * 0.55
		var rm := MeshInstance3D.new()
		rm.mesh = roll
		rm.position = Vector3(s * w * 0.14, floor_y + lift + h * 0.72, 0.02)
		rm.rotation.z = s * (PI / 2.0 - slope)
		rm.material_override = _mat(col.lightened(0.1))
		stage.add_child(rm)
	# the ridge pole, poles at either end, and guy lines out to stakes
	_box(Vector3(0.025, 0.025, d + 0.1), Vector3(0, lift + h, -d * 0.5), Color(0.54, 0.54, 0.52))
	_box(Vector3(0.022, h + lift, 0.022), Vector3(0, (h + lift) * 0.5, -d - 0.02), Color(0.54, 0.54, 0.52))
	if lift <= 0.0:
		for s in [-1.0, 1.0]:
			for z in [-0.15, -d + 0.15]:
				var stake := Vector3(s * (w * 0.5 + 0.35), 0.0, z)
				stake.y = gy(stake.x, stake.z) - floor_y
				var top := Vector3(s * w * 0.32, lift + h * 0.42, z)
				var mid := (stake + top) * 0.5
				var lm := _box(Vector3(0.006, stake.distance_to(top), 0.006), mid, Color(0.89, 0.86, 0.8))
				lm.basis = Basis(Quaternion(Vector3.UP, (top - stake).normalized()))
				_box(Vector3(0.015, 0.08, 0.015), stake + Vector3(0, 0.03, 0), Color(0.66, 0.64, 0.6))


func _platform() -> void:
	for i in 11:
		_box(Vector3(1.9, 0.04, 0.2), Vector3(0, 0.08, -DEPTH - 0.1 + i * 0.215), WOOD.lightened(0.05 * (i % 2)))
	for x in [-0.85, 0.85]:
		for z in [-DEPTH, 0.0]:
			_box(Vector3(0.1, 0.1, 0.1), Vector3(x, 0.05, z), WOOD.darkened(0.3))


## The shack or cabin: three plank walls and a roof, the front left open so you can see in.
func _hut(cabin: bool) -> void:
	var w := 2.0
	var d := 1.9
	var h := 1.3
	var wall := Color(0.55, 0.42, 0.28) if not cabin else Color(0.46, 0.32, 0.2)
	_box(Vector3(w, 0.05, d), Vector3(0, 0.03, -d * 0.5), WOOD.lightened(0.1))
	_box(Vector3(w, h, 0.06), Vector3(0, h * 0.5, -d), wall)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.06, h, d), Vector3(s * w * 0.5, h * 0.5, -d * 0.5), wall.darkened(0.1))
	for i in 6:   # plank seams on the back wall
		_box(Vector3(w - 0.02, 0.012, 0.004), Vector3(0, 0.2 + i * 0.2, -d + 0.034), wall.darkened(0.3))
	for s in [-1.0, 1.0]:
		_box(Vector3(w * 0.62, 0.05, d + 0.3), Vector3(s * w * 0.25, h + 0.22, -d * 0.5 + 0.05), Color(0.3, 0.26, 0.22), Vector3(0, 0, -s * 0.45))
	if cabin:   # stone footing
		for i in 8:
			var s := part("PK_Stone_%d" % (i % 3))
			s.scale = Vector3.ONE * 1.6
			s.position = Vector3(-w * 0.5 + i * w / 7.0, floor_y, 0.05)
			stage.add_child(s)


## A little lantern hung from the ridge, glowing.
func _lantern(at: Vector3) -> void:
	var glass := CylinderMesh.new()
	glass.top_radius = 0.03
	glass.bottom_radius = 0.035
	glass.height = 0.08
	_mesh(glass, at, Color(1.0, 0.85, 0.55), null, 2.5).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cap := CylinderMesh.new()
	cap.top_radius = 0.012
	cap.bottom_radius = 0.04
	cap.height = 0.025
	_mesh(cap, at + Vector3(0, 0.052, 0), Color(0.2, 0.2, 0.2)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ------------------------------------------------------------ things to pick

## Inside the shelter `at.y` is above its floor; outside, above the real ground.
func lay(key: String, thing: Node3D, at: Vector3, r: Vector2) -> void:
	lay_thing(key, thing, at + Vector3(0, _base(at), 0), r)


## Something only to look at (the woodpile).
func put(thing: Node3D, at: Vector3, yaw := 0.0) -> void:
	super.put(thing, at + Vector3(0, _base(at), 0), yaw)


func _base(at: Vector3) -> float:
	var inside := absf(at.x) < WIDTH * 0.55 and at.z < 0.1 and at.z > -DEPTH - 0.1
	return floor_y if inside else gy(at.x, at.z)


## Where you sleep: your sleeping bag laid out if it's here, else just the tent floor with
## a jacket folded up for a pillow.
func bedroll(bag: bool) -> Node3D:
	var root := Node3D.new()
	if not bag:
		_soft(root, Vector3(0.36, 0.05, 0.24), Vector3(0, 0.025, -0.46), Color(0.55, 0.22, 0.2))
		_soft(root, Vector3(0.33, 0.045, 0.21), Vector3(0.01, 0.07, -0.465), Color(0.49, 0.19, 0.18))
		_soft(root, Vector3(0.05, 0.02, 0.2), Vector3(-0.08, 0.095, -0.46), Color(0.8, 0.77, 0.68))   # (the collar)
		return root
	var blue := Color(0.2, 0.32, 0.5)
	_soft(root, Vector3(0.55, 0.09, 1.2), Vector3(0, 0.045, 0), blue)
	for i in 5:   # quilted across
		_soft(root, Vector3(0.53, 0.035, 0.19), Vector3(0, 0.095, -0.12 + i * 0.165), blue.lightened(0.06))
	_soft(root, Vector3(0.56, 0.03, 0.22), Vector3(0, 0.105, -0.27), Color(0.75, 0.62, 0.3))   # its top turned back
	_soft(root, Vector3(0.36, 0.08, 0.17), Vector3(0, 0.12, -0.48), Color(0.8, 0.77, 0.68))    # a pillow
	return root


## A soft-edged slab `sz` big, its middle at `at`.
func _soft(root: Node3D, sz: Vector3, at: Vector3, col: Color) -> void:
	var c := CapsuleMesh.new()
	c.radius = 0.5
	c.height = 2.0
	c.radial_segments = 20
	c.rings = 6
	var b := BoxMesh.new()
	b.size = Vector3(sz.x * 0.96, sz.y * 0.5, sz.z * 0.96)
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.position = at
	mi.material_override = _mat(col)
	root.add_child(mi)
	# rolled edges all round
	for s in [-1.0, 1.0]:
		for e in [[Vector3(s * sz.x * 0.47, 0, 0), sz.z, Vector3(PI / 2.0, 0, 0)], [Vector3(0, 0, s * sz.z * 0.47), sz.x, Vector3(0, 0, PI / 2.0)]]:
			var tube := MeshInstance3D.new()
			tube.mesh = c
			tube.scale = Vector3(sz.y, float(e[1]) * 0.5, sz.y)
			tube.rotation = e[2]
			tube.position = at + e[0]
			tube.material_override = mi.material_override
			root.add_child(tube)


## The building plan, pinned to a board on a stake.
func plan() -> Node3D:
	var root := Node3D.new()
	var stake := BoxMesh.new()
	stake.size = Vector3(0.04, 0.5, 0.04)
	var sm := MeshInstance3D.new()
	sm.mesh = stake
	sm.material_override = _mat(WOOD)
	sm.position.y = 0.25
	root.add_child(sm)
	var board := BoxMesh.new()
	board.size = Vector3(0.34, 0.26, 0.02)
	var bm := MeshInstance3D.new()
	bm.mesh = board
	bm.material_override = _mat(WOOD.lightened(0.15))
	bm.position = Vector3(0, 0.55, 0.02)
	bm.rotation.x = -0.25
	root.add_child(bm)
	var paper := BoxMesh.new()
	paper.size = Vector3(0.28, 0.2, 0.004)
	var pm := MeshInstance3D.new()
	pm.mesh = paper
	pm.material_override = _mat(Color(0.93, 0.92, 0.86))
	pm.position = Vector3(0, 0.555, 0.034)
	pm.rotation.x = -0.25
	root.add_child(pm)
	for i in 3:   # pencilled lines on the plan
		var ln := BoxMesh.new()
		ln.size = Vector3(0.2 - i * 0.04, 0.008, 0.002)
		var lm := MeshInstance3D.new()
		lm.mesh = ln
		lm.material_override = _mat(Color(0.3, 0.35, 0.55))
		lm.position = Vector3(-0.02, 0.6 - i * 0.04, 0.038 - i * 0.01)
		lm.rotation.x = -0.25
		root.add_child(lm)
	return root


func stones(n: int) -> Node3D:
	var root := Node3D.new()
	for i in mini(n, 12):
		var s := part("PK_Stone_%d" % (i % 3))
		var a := i * 2.4
		s.position = Vector3(cos(a), 0, sin(a)) * (0.03 + 0.012 * i) + Vector3(0, 0.04 * (i / 6), 0)
		s.rotation.y = i * 1.7
		root.add_child(s)
	return root


func logs(n: int) -> Node3D:
	var root := Node3D.new()
	for i in mini(n, 6):
		var s := part("PK_Log")
		var row := i / 3
		s.position = Vector3(0, row * 0.083, (i % 3 - 1) * 0.102 + row * 0.05)
		s.rotation.y = (PI if i % 2 == 0 else 0.0) + 0.05 * sin(i * 1.9)
		root.add_child(s)
	return root


func sticks(n: int) -> Node3D:
	var root := Node3D.new()
	for i in mini(n, 12):
		var s := part("PK_Stick_%d" % (i % 3))
		s.position = Vector3(0.018 * sin(i * 2.7), 0.010 + (i / 5) * 0.017, (i % 5 - 2) * 0.024)
		s.rotation = Vector3(i * 1.9, 0.09 * sin(i * 3.3) + (PI if i % 2 else 0.0), 0.0)
		root.add_child(s)
	return root


# ------------------------------------------------------------ moving

func _process(dt: float) -> void:
	_t += dt
	if _lamp and _lamp.visible:
		_lamp.light_energy = lerpf(1.3, 0.0, WorldClock.daylight()) * light_k() * (1.0 + 0.04 * sin(_t * 7.0))
	_tick_things(dt, 0.025)
