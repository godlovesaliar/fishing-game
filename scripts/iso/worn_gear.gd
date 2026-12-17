class_name WornGear
extends RefCounted
## Puts what you wear (GameState.worn) on an angler: waders and the rain jacket through
## the angler's own fitted meshes, the quiver, big pack and fanny pack as models hung on
## the skeleton. Straps and belts are measured off the body and clothes under them, so
## they fit every build. Call dress() again whenever what's worn, the look or the rods
## change.

const DIR := "res://assets/models/items/gear/"
const SIDE := 0.075                         # between the quiver's sleeves
const PACK_AT := 1.02                       # the big pack's bottom, up from the feet
const WAIST_AT := 1.03
const PACK_STOW := Vector3(-0.02, 0.0, -0.21)   # the stowed rod rides outside the big pack
const STRAP := Color(0.33, 0.22, 0.14)


static func dress(angler: Angler, worn: Dictionary) -> void:
	angler.restyle({}, Wear.look_gear(worn))
	if angler.skeleton == null or angler.back_mount == null or angler.model == null:
		return
	for n in angler.skeleton.find_children("Worn*", "Node3D", true, false):
		n.get_parent().remove_child(n)
		n.queue_free()
	angler.pose.stow_shift = Vector3.ZERO
	match StringName(worn.get("back", &"")):
		&"rod_quiver":
			_quiver(angler)
		&"big_pack":
			_pack(angler)
	if StringName(worn.get("waist", &"")) == &"fanny_pack":
		_fanny(angler)


## A holder that rides on `bone` but is placed in the skeleton's rest frame (metres, feet
## at y 0, facing +Z).
static func _holder(angler: Angler, mount: BoneAttachment3D, n: String) -> Node3D:
	var h := Node3D.new()
	h.name = n
	mount.add_child(h)
	var b := angler.skeleton.find_bone(mount.bone_name)
	h.transform = angler.skeleton.get_bone_global_rest(b).affine_inverse()
	return h


## A built model, turned to face +X (the files face +Z, for the shop wall).
static func _model(id: String) -> Node3D:
	var root := Node3D.new()
	var m := (load(DIR + id + ".glb") as PackedScene).instantiate() as Node3D
	m.rotation.y = PI / 2.0
	root.add_child(m)
	return root


static func _quiver(angler: Angler) -> void:
	var h := _holder(angler, angler.back_mount, "WornBack")
	var sk := angler.skeleton
	var d := AnglerPose.STOW_DIR.normalized()
	var out := Vector3(0, 0, -1)
	out = (out - d * out.dot(d)).normalized()
	# the same line the stowed rod lies on; the sleeves stand 3 cm off the panel
	var at := sk.get_bone_global_rest(sk.find_bone("mixamorig_Spine2")).origin + AnglerPose.STOW_AT
	var frame := Transform3D(Basis(out, d, out.cross(d)), at)
	var q := _model("rod_quiver")
	q.transform = frame * Transform3D(Basis.IDENTITY, Vector3(-0.030, 0, 0))
	h.add_child(q)
	# your other rods, one each side of the one you're using
	var others: Array = GameState.rod_choices().filter(func(id): return id != GameState.equipped_rod)
	for i in mini(others.size(), 2):
		var rd := DB.rod(others[i])
		if rd == null:
			continue
		var r := FishingRod.make(rd, DB.reel(GameState.rod_reels.get(others[i], &"")), DB.line(GameState.rod_lines.get(others[i], &"mono_6")))
		h.add_child(r)
		var z := -out if r.spinning else out
		var side := (SIDE if i == 0 else -SIDE) * frame.basis.z
		r.transform = Transform3D(Basis(d.cross(z), d, z), at + side - d * (0.03 + 0.03 * i))
	_strap(angler, h, 0.12, -0.12)
	angler._set_layer(h)


static func _pack(angler: Angler) -> void:
	var h := _holder(angler, angler.back_mount, "WornBack")
	var cloud := _cloud(angler)
	var back := _face(cloud, 0.0, 0.12, PACK_AT + 0.15, PACK_AT + 0.35, -1.0)
	var p := _model("big_pack")
	p.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(0, PACK_AT, back + 0.012))   # its front (+X) away from the back
	h.add_child(p)
	for x in [-0.10, 0.10]:
		_strap(angler, h, x, x, cloud)
	angler.pose.stow_shift = PACK_STOW
	angler._set_layer(h)


static func _fanny(angler: Angler) -> void:
	var mount := BoneAttachment3D.new()
	mount.name = "WornHips"
	angler.skeleton.add_child(mount)
	mount.bone_name = "mixamorig_Hips"
	var h := _holder(angler, mount, "WornWaist")
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for v in _cloud(angler):
		if absf(v.y - WAIST_AT) < 0.035 and absf(v.x) < 0.32:
			lo = Vector3(minf(lo.x, v.x), 0, minf(lo.z, v.z))
			hi = Vector3(maxf(hi.x, v.x), 0, maxf(hi.z, v.z))
	if lo.x == INF:
		lo = Vector3(-0.17, 0, -0.12)
		hi = Vector3(0.17, 0, 0.12)
	var f := _model("fanny_pack")
	# the belt's loop is 0.13 deep (its +X) and 0.17 wide: stretched over the hips
	var kx := ((hi.z - lo.z) * 0.5 + 0.012) / 0.13
	var kz := ((hi.x - lo.x) * 0.5 + 0.012) / 0.17
	f.transform = Transform3D(Basis(Vector3.UP, -PI / 2.0) * Basis.from_scale(Vector3(kx, 1.0, kz)), Vector3((lo.x + hi.x) * 0.5, WAIST_AT, (lo.z + hi.z) * 0.5))
	h.add_child(f)
	angler._set_layer(h)


# ------------------------------------------------------------ fitting

## Every point of the body and clothes showing, in the rest frame.
static func _cloud(angler: Angler) -> PackedVector3Array:
	var out := PackedVector3Array()
	for key in angler.model.parts:
		var mi: MeshInstance3D = angler.model.parts[key]
		if mi.visible and AnglerModel.slot_of(key) in ["Top", "Vest", "Jacket", "Bottom"] or key == "Body_Torso" and mi.visible:
			for v in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				if v.y > 0.85 and absf(v.x) < 0.34:
					out.append(v)
	return out


## How far the body comes out (dir 1 front, -1 back) round `x`, between two heights.
static func _face(cloud: PackedVector3Array, x: float, half: float, y0: float, y1: float, dir: float) -> float:
	var best := -INF
	for v in cloud:
		if absf(v.x - x) < half and v.y >= y0 and v.y <= y1:
			best = maxf(best, v.z * dir)
	return best * dir if best > -INF else 0.12 * dir


## A strap over the shoulder: up the back at `x_back`, over the top and down the front to
## `x_front` at the ribs (the same side for a pack, the other for a quiver), then round
## under the arm.
static func _strap(angler: Angler, parent: Node3D, x_back: float, x_front: float, cloud := PackedVector3Array()) -> void:
	if cloud.is_empty():
		cloud = _cloud(angler)
	var top := 0.0
	for v in cloud:
		if absf(v.x - x_back) < 0.02:
			top = maxf(top, v.y)
	var pts: Array[Vector3] = []
	for k in 7:          # up the back
		var y := lerpf(1.14, top - 0.04, k / 6.0)
		pts.append(Vector3(x_back, y, _face(cloud, x_back, 0.025, y - 0.02, y + 0.02, -1.0) - 0.006))
	var zb: float = pts[-1].z
	var front: Array[Vector3] = []
	for k in 9:          # down the front
		var f := k / 8.0
		var y := lerpf(top - 0.04, 1.14, f)
		var x := lerpf(x_back, x_front, smoothstep(0.0, 1.0, f))
		front.append(Vector3(x, y, _face(cloud, x, 0.025, y - 0.02, y + 0.02, 1.0) + 0.006))
	for k in range(1, 4):   # over the top
		var f := k / 4.0
		pts.append(Vector3(x_back, top + 0.008 - 0.012 * absf(f - 0.5) * 2.0, lerpf(zb, front[0].z, f)))
	pts.append_array(front)
	# under the arm and back to where it started
	var side := signf(x_front)
	var wide := 0.0
	for v in cloud:
		if absf(v.y - 1.12) < 0.03 and absf(v.x) < 0.26:
			wide = maxf(wide, v.x * side)
	var zf: float = pts[-1].z
	var z0: float = pts[0].z
	for k in range(1, 8):
		var a := PI * k / 8.0
		pts.append(Vector3(side * lerpf(absf(x_front), wide + 0.008, sin(a)), 1.12, lerpf(zf, z0, (1.0 - cos(a)) * 0.5)))
	if x_back != x_front:
		for k in range(1, 4):   # (across the small of the back to the other side)
			pts.append(Vector3(lerpf(x_front, x_back, k / 4.0), 1.13, z0 - 0.004))
	pts.append(pts[0])
	parent.add_child(_band(pts, 0.034))


## A flat band along a path, facing away from the body's middle line.
static func _band(pts: Array[Vector3], width: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := []
	for i in pts.size():
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var out := pts[i] - Vector3(pts[i].x * 0.6, 1.25, 0.0)
		out = (out - d * out.dot(d)).normalized()
		var s := d.cross(out).normalized() * width * 0.5
		rows.append([pts[i] - s, pts[i] + s, out])
	for i in rows.size() - 1:
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		for v in [[a[0], a[2]], [b[0], b[2]], [b[1], b[2]], [a[0], a[2]], [b[1], b[2]], [a[1], a[2]]]:
			st.set_normal(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = STRAP
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi
