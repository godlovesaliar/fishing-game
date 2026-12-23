extends SceneTree
## Finds props that float: every mesh on a map whose underside isn't on the ground (or on
## something that is). Prints the worst, by gap. Heights in tiles (a tile is about 2.5 m).
##   MAP=agawam_mill_pond godot --headless -s tests/float_audit.gd

const TOUCH := 0.012
const SHOW := 0.03

var w


func _initialize() -> void:
	_run.call_deferred()


func _under(x: float, z: float) -> float:
	return maxf(w.surface_h(x, z), 0.0 if w.map.is_water(Vector2i(floori(x), floori(z))) else -9.0)


func _run() -> void:
	var gs = root.get_node("GameState")
	gs.new_game()
	gs.reset_progress()
	gs.map_id = StringName(OS.get_environment("MAP") if OS.get_environment("MAP") else "turner_pond")
	root.get_node("WorldClock").minutes = 11.0 * 60.0
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 4000:
		await process_frame
		if main.iso and main.iso.landmarks and main.iso.player_model:
			break
	for i in 30:
		await process_frame
	w = main.iso
	print("built ", Time.get_ticks_msec())
	var items := []
	_collect(w, items)
	print("collected ", items.size(), " ", Time.get_ticks_msec())
	# what's on the ground, then whatever touches that, and so on
	var grid := {}
	for i in items.size():
		var b: AABB = items[i].box
		for gx in range(floori(b.position.x / 2.0), floori(b.end.x / 2.0) + 1):
			for gz in range(floori(b.position.z / 2.0), floori(b.end.z / 2.0) + 1):
				grid.get_or_add(Vector2i(gx, gz), []).append(i)
	var held := {}
	var todo := []
	for i in items.size():
		if items[i].low <= TOUCH:
			held[i] = true
			todo.append(i)
	while not todo.is_empty():
		var i: int = todo.pop_back()
		var b: AABB = (items[i].box as AABB).grow(0.015)
		for gx in range(floori(b.position.x / 2.0), floori(b.end.x / 2.0) + 1):
			for gz in range(floori(b.position.z / 2.0), floori(b.end.z / 2.0) + 1):
				for j in grid.get(Vector2i(gx, gz), []):
					if not held.has(j) and b.intersects(items[j].box):
						held[j] = true
						todo.append(j)
	var rows := []
	for i in items.size():
		var it: Dictionary = items[i]
		if not held.has(i):
			rows.append([it.low, "FLOATS", it])
		elif it.low <= TOUCH and it.base > SHOW:
			rows.append([it.base, "tilted", it])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var groups := {}
	for r in rows:
		var k: String = r[1] + " " + r[2].name
		var g: Array = groups.get_or_add(k, [0, 0.0, []])
		g[0] += 1
		g[1] = maxf(g[1], r[0])
		if g[2].size() < 4:
			g[2].append("(%.1f, %.1f) gap %.3f size %s" % [r[2].box.get_center().x, r[2].box.get_center().z, r[0], r[2].box.size.snappedf(0.01)])
	print("AUDIT %s: %d meshes, %d flagged" % [gs.map_id, items.size(), rows.size()])
	for k in groups:
		print("  %s x%d, worst %.3f" % [k, groups[k][0], groups[k][1]])
		for s in groups[k][2]:
			print("      ", s)
	quit()


func _collect(n: Node, out: Array) -> void:
	for ch in n.get_children():
		if ch is Node3D and not (ch as Node3D).visible:
			continue
		if ch == w.lines_mesh or ch == w.player_model or ch == w.trees or ch == w.boat_model:
			continue
		if ch is MeshInstance3D and ch.mesh:
			_add(ch.mesh, ch.global_transform, _path(ch), out)
		elif ch is MultiMeshInstance3D and ch.multimesh and ch.multimesh.mesh:
			var mm: MultiMesh = ch.multimesh
			for i in mini(mm.instance_count, 60):
				_add(mm.mesh, ch.global_transform * mm.get_instance_transform(i), _path(ch), out)
		_collect(ch, out)


func _path(n: Node) -> String:
	var s := ""
	var p := n
	while p and p != w:
		if p.get_script():
			s = (p.get_script() as Script).resource_path.get_file() + s
			break
		p = p.get_parent()
	return (s if s else "iso_world.gd") + " " + (n.mesh.get_class() if n is MeshInstance3D else "multi " + n.multimesh.mesh.get_class())


var _verts := {}

func _add(mesh: Mesh, t: Transform3D, name: String, out: Array) -> void:
	if not _verts.has(mesh):
		var seen := {}
		for v in mesh.get_faces():
			seen[v.snappedf(0.001)] = true
		var ks: Array = seen.keys()
		if ks.size() > 40:   # (the box's corners and an even sample are plenty)
			var step: int = ceili(ks.size() / 40.0)
			ks = range(0, ks.size(), step).map(func(i): return ks[i])
		_verts[mesh] = ks
	var vs: Array = _verts[mesh]
	if vs.is_empty():
		return
	var box := AABB(t * (vs[0] as Vector3), Vector3.ZERO)
	var pts := []
	for v: Vector3 in vs:
		var p: Vector3 = t * v
		box = box.expand(p)
		pts.append(p)
	if box.size.x > 12.0 or box.size.z > 12.0:
		return
	var low := INF
	var base := 0.0
	for p: Vector3 in pts:
		var gap := p.y - _under(p.x, p.z)
		low = minf(low, gap)
		if p.y < box.position.y + 0.012:
			base = maxf(base, gap)
	out.append({"box": box, "low": low, "base": base, "name": name})
