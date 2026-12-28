class_name RestPose
extends SkeletonModifier3D
## Resting on the log by the fire: runs after AnglerPose (which seats the angler, hands on
## the thighs) and gives the hands something to do now and then: winding fresh line onto
## the reel, toasting a marshmallow (only over a lit fire), whittling a stick. Between
## them the angler just sits and looks into the fire. The D-pad (main) goes through them by hand:
## the one going now, just sitting, the next one, just sitting...
##
## IsoWorld sets `resting`, `fire_at` and `lit` every frame. Space: the skeleton's own
## (metres, the angler faces +Z, +X is their left).

const SIT_FIRST := 2.5                       # seconds of just sitting before the first one
const SIT_BETWEEN := Vector2(3.5, 7.0)
const ORDER := ["line", "mallow", "whittle"]
const LENGTHS := {"line": 13.0, "mallow": 19.0, "whittle": 15.0}
const EASE := 0.55                           # seconds in and out of each
const STICK_LEN := 0.78
const MALLOW_EAT := 3.6                      # the last seconds: lifted off the fire and eaten
const STROKE := 0.95                         # seconds a knife stroke takes
const WOOD := Color(0.5, 0.37, 0.24)
const PEELED := Color(0.88, 0.76, 0.56)

var resting := false
var lit := false
var busy := false            # something to eat in hand: just sit
var fire_at := Vector3(0, 0, 0.95)
var pose: AnglerPose
var angler: Angler
var doing := ""
var _t := 0.0
var _wait := SIT_FIRST
var _last := ""
var _w := 0.0
var _stick: Node3D
var _mallow: MeshInstance3D
var _mallow_mat: StandardMaterial3D
var _knife: Node3D
var _carving: Node3D
var _chips: CPUParticles3D
var _eaten := false
var _cut := -1.0         # broken off early: hold what it was doing at this second and ease out
var _then := ""          # asked for while the last one was still easing out
var _stroke_k := 0.0


static func on(a: Angler) -> RestPose:
	var r := RestPose.new()
	r.name = "RestPose"
	r.angler = a
	r.pose = a.pose
	a.skeleton.add_child(r)
	r._make_props()
	return r


## Starts one of them now (or "" to just sit): the tests use it, and _pick does.
func start(kind: String) -> void:
	doing = kind
	_t = 0.0
	_cut = -1.0
	_then = ""
	_eaten = false
	_stroke_k = 0.0
	if kind != "":
		_last = kind
	if kind == "mallow":
		_mallow.visible = true


## D-pad left/right: leaves what the hands are doing and just sits (till the next press), or from just
## sitting starts the next one along.
func next(step := 1) -> void:
	if busy:
		return
	if doing != "" and _cut < 0.0:
		_break_off()
		_wait = INF
		return
	var can := _can()
	var i := ORDER.find(_last)
	for k in ORDER.size():
		var kind: String = ORDER[posmod(i + step * (1 + k), ORDER.size())]
		if kind in can:
			if doing != "":
				_then = kind
				_last = kind
			else:
				start(kind)
			return


## Eases out of it from wherever it's got to.
func _break_off() -> void:
	if doing == "" or _cut >= 0.0:
		return
	_cut = _t
	_t = maxf(_t, float(LENGTHS[doing]) - minf(_t, EASE))


## What there is to do here: the marshmallow needs a fire, the line a rod.
func _can() -> Array:
	var can: Array = ["whittle"]
	if lit:
		can.append("mallow")
	if GameState.has_rod():
		can.append("line")
	return can


func _pick() -> void:
	var can := _can()
	if can.size() > 1:
		can.erase(_last)
	start(can[randi() % can.size()])


func _process(dt: float) -> void:
	if not resting:
		_break_off()   # (up you get)
		_then = ""
		_wait = SIT_FIRST
	elif busy:
		_break_off()
		_then = ""
		_wait = maxf(_wait, SIT_FIRST)
	if doing == "":
		if resting:
			_wait -= dt
			if _wait <= 0.0:
				_pick()
	else:
		_t += dt
		if _t >= float(LENGTHS[doing]):
			if _cut < 0.0:
				_wait = randf_range(SIT_BETWEEN.x, SIT_BETWEEN.y)
			doing = ""
			if _then != "":
				start(_then)
	_w = 0.0
	if doing != "":
		_w = smoothstep(0.0, 1.0, clampf(minf(_t, float(LENGTHS[doing]) - _t) / EASE, 0.0, 1.0))
	# the rod comes off the back for the line; AnglerPose holds it and turns the handle
	angler.rest_line = doing == "line" and resting and _t < float(LENGTHS["line"]) - EASE
	angler.rest_reel = 0.0
	if angler.rest_line and _t > 1.2:
		var turn := fmod(_t - 1.2, 4.0)      # wind, stop and look it over, wind again
		angler.rest_reel = 1.5 * smoothstep(0.0, 0.3, turn) * (1.0 - smoothstep(2.7, 3.0, turn))
	_stick.visible = doing == "mallow" and _w > 0.15
	_knife.visible = doing == "whittle" and _w > 0.15
	_carving.visible = _knife.visible


func _process_modification_with_delta(_dt: float) -> void:
	var sk := get_skeleton()
	if sk == null or doing == "" or _w <= 0.0:
		return
	match doing:
		"line":
			pose._rot_global(sk, "Neck", Vector3.RIGHT, 0.14 * _w)   # eyes on the reel
			pose._rot_global(sk, "Head", Vector3.RIGHT, 0.2 * _w)
		"mallow":
			_toast(sk)
		"whittle":
			_whittle(sk)


func _between(sk: Skeleton3D) -> Vector3:
	return (_at(sk, "LeftArm") + _at(sk, "RightArm")) * 0.5


func _at(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_pose(pose._bone(bone)).origin


## The marshmallow on a stick, held to the side of the flames and turned, browning as it
## goes; then up to the mouth.
func _toast(sk: Skeleton3D) -> void:
	var t := _cut if _cut >= 0.0 else _t
	var left := float(LENGTHS["mallow"]) - t
	var eat := smoothstep(MALLOW_EAT, MALLOW_EAT - 1.3, left)
	pose._rot_global(sk, "Spine1", Vector3.RIGHT, 0.16 * _w * (1.0 - eat))
	var sh := _at(sk, "RightArm")
	var head := _at(sk, "Head")
	var tip := fire_at + Vector3(-0.1, 0.52, -0.2) + Vector3(sin(t * 0.9) * 0.015, sin(t * 1.3) * 0.015, 0)
	var grip := sh + Vector3(0.06, -0.30, 0.34)
	var mouth := head + Vector3(-0.02, 0.07, 0.17) * AnglerStyle.SIZE
	grip = grip.lerp(sh + Vector3(-0.1, -0.12, 0.42), eat)
	tip = tip.lerp(mouth, eat)
	var dir := (tip - grip).normalized()
	_hold(sk, "Right", grip, dir)
	# the stick: from a little behind the hand out to its tip (sliding in the hand to reach)
	var y := dir
	var x := y.cross(Vector3.UP).normalized()
	_stick.transform = Transform3D(Basis(x, y, x.cross(y)), tip - dir * STICK_LEN) * Transform3D(Basis(Vector3.UP, t * 0.8), Vector3.ZERO)
	var brown := clampf((t - 2.0) / (float(LENGTHS["mallow"]) - MALLOW_EAT - 2.0), 0.0, 1.0)
	_mallow_mat.albedo_color = Color(0.97, 0.95, 0.91).lerp(Color(0.86, 0.62, 0.33), smoothstep(0.15, 0.7, brown)).lerp(Color(0.52, 0.31, 0.15), smoothstep(0.7, 1.0, brown) * 0.6)
	if not _eaten and left < MALLOW_EAT - 1.5:
		_eaten = true
		_mallow.visible = false
		if resting:
			Sfx.play("cook_eat_01", 0.25)
	pose._rot_global(sk, "Head", Vector3.RIGHT, 0.12 * _w * (1.0 - eat))


## A stick in the left hand, the knife in the right drawn away down it, over and over, a
## curl of wood coming off each stroke.
func _whittle(sk: Skeleton3D) -> void:
	pose._rot_global(sk, "Spine1", Vector3.RIGHT, 0.12 * _w)
	pose._rot_global(sk, "Neck", Vector3.RIGHT, 0.16 * _w)
	pose._rot_global(sk, "Head", Vector3.RIGHT, 0.24 * _w)
	var mid := _between(sk)
	var dir := Vector3(-0.28, 0.1, 0.95).normalized()
	var hold := mid + Vector3(0.1, -0.27, 0.27)
	_hold(sk, "Left", hold, dir)
	_carving.transform = _along(hold - dir * 0.07, dir)
	# away down the stick, then lifted off and back
	var k := fmod(_cut if _cut >= 0.0 else _t, STROKE) / STROKE
	var out := smoothstep(0.0, 1.0, k / 0.55) if k < 0.55 else 1.0 - smoothstep(0.0, 1.0, (k - 0.55) / 0.45)
	var off := 0.0 if k < 0.55 else sin((k - 0.55) / 0.45 * PI) * 0.045
	var edge := hold + dir * lerpf(0.1, 0.27, out) + Vector3(0, 0.025 + off, 0)
	var blade := Vector3(0.95, 0.12, 0.25).normalized()     # across the stick, handle to the right
	var grip := edge - blade * 0.13
	_hold(sk, "Right", grip, blade)
	_knife.transform = _along(grip - blade * 0.05, blade)
	if k >= 0.42 and _stroke_k < 0.42 and _w > 0.8:
		_chips.position = edge
		_chips.restart()
	_stroke_k = k


static func _along(from: Vector3, dir: Vector3) -> Transform3D:
	var x := dir.cross(Vector3.UP).normalized()
	return Transform3D(Basis(x, dir, x.cross(dir)), from)


func _hold(sk: Skeleton3D, side: String, at: Vector3, along: Vector3) -> void:
	var s := 1.0 if side == "Left" else -1.0
	pose._arm(sk, side, pose._on_shaft(sk, side, at, along), Vector3(0.45 * s, -0.8, -0.25), _w)
	pose._curl(sk, side, _w)


# ------------------------------------------------------------ props (rig metres)

func _make_props() -> void:
	var sk := angler.skeleton
	_stick = _prop(sk)
	_rod(_stick, 0.009, 0.013, STICK_LEN, 0.0, WOOD)
	_mallow = MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.036
	mm.bottom_radius = 0.036
	mm.height = 0.066
	mm.radial_segments = 12
	_mallow.mesh = mm
	_mallow_mat = StandardMaterial3D.new()
	_mallow_mat.roughness = 0.9
	_mallow.material_override = _mallow_mat
	_mallow.position.y = STICK_LEN - 0.015
	_stick.add_child(_mallow)
	_carving = _prop(sk)
	_rod(_carving, 0.014, 0.017, 0.2, 0.0, WOOD)
	_rod(_carving, 0.003, 0.0135, 0.19, 0.2, PEELED)     # (the end already worked, down to a point)
	_knife = _prop(sk)
	_rod(_knife, 0.014, 0.016, 0.11, 0.0, Color(0.42, 0.16, 0.1))
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.022, 0.12, 0.004)
	blade.mesh = bm
	blade.position.y = 0.17
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.75, 0.77, 0.8)
	steel.metallic = 0.5
	steel.roughness = 0.35
	blade.material_override = steel
	_knife.add_child(blade)
	_chips = CPUParticles3D.new()
	_chips.emitting = false
	_chips.one_shot = true
	_chips.amount = 3
	_chips.lifetime = 0.7
	_chips.explosiveness = 0.9
	_chips.direction = Vector3(0, 0.6, 1)
	_chips.spread = 35.0
	_chips.initial_velocity_min = 0.25
	_chips.initial_velocity_max = 0.55
	_chips.gravity = Vector3(0, -3.2, 0)
	_chips.angular_velocity_min = -400.0
	_chips.angular_velocity_max = 400.0
	var curl := BoxMesh.new()
	curl.size = Vector3(0.012, 0.004, 0.034)
	var pale := StandardMaterial3D.new()
	pale.albedo_color = PEELED
	curl.material = pale
	_chips.mesh = curl
	sk.add_child(_chips)
	for n in [_stick, _carving, _knife, _chips]:
		angler._set_layer(n)


func _prop(sk: Skeleton3D) -> Node3D:
	var n := Node3D.new()
	n.visible = false
	sk.add_child(n)
	return n


func _rod(parent: Node3D, top: float, bottom: float, length: float, from: float, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = length
	cm.radial_segments = 8
	mi.mesh = cm
	mi.position.y = from + length * 0.5
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	mi.material_override = m
	parent.add_child(mi)
