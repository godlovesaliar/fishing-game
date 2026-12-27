class_name RouteProps
extends Node3D
## The drive's roadside (route maps only): green town-line signs, and whatever this drive
## rolled at its pull-offs (Story.trip): a bait stand, a farm stand, a hitchhiking angler,
## a hubcap in the weeds. Rebuilt when the story moves (a find picked up, a stand used).

const TOWN_NAMES := ["FAIRHAVEN", "MATTAPOISETT", "MARION", "WAREHAM", "ACUSHNET", "FREETOWN",
		"WORCESTER", "STURBRIDGE", "PALMER", "SPRINGFIELD", "WESTFIELD", "LEE", "PITTSFIELD"]

var w: IsoWorld
var _rng := RandomNumberGenerator.new()


func build(world: IsoWorld) -> void:
	w = world
	Story.changed.connect(refresh)
	refresh()


func refresh() -> void:
	for ch in get_children():
		ch.queue_free()
	if not Story.is_route(GameState.map_id):
		return
	var slot := 0
	for sp in w.ow.map.spots:
		if sp.kind == "town_sign":
			_town_sign(sp.pos, int(sp.args[1]) if sp.args.size() > 1 else 0, sp.args[0] if sp.args.size() > 0 else 0.0)
		elif sp.kind == "pulloff":
			var e := Story.trip_event_at(slot)
			var yaw: float = sp.args[0] if sp.args.size() > 0 else 0.0
			var at: Vector2 = Story.route_stand_at(sp)
			match String(e.get("kind", "")):
				"bait_stand": _bait_stand(at, yaw)
				"farm_stand": _farm_stand(at, yaw)
				"hitchhiker": _hitchhiker(at, yaw, slot)
				"find": _hubcap(at)
			slot += 1


func _place(n: Node3D, p: Vector2, yaw: float) -> void:
	n.position = Vector3(p.x, w.ground_h(p.x, p.y), p.y)
	n.rotation.y = -yaw
	add_child(n)
	w.seat(n)   # (its far legs down to the ground on a slope)


func _town_sign(p: Vector2, i: int, yaw := 0.0) -> void:
	var n := Node3D.new()
	TruckProps._box_mesh(n, Vector3(0.05, 0.9, 0.05), Vector3(0, 0.45, -0.35), Vector3.ZERO, Color("8a8a86"))
	TruckProps._box_mesh(n, Vector3(0.05, 0.9, 0.05), Vector3(0, 0.45, 0.35), Vector3.ZERO, Color("8a8a86"))
	TruckProps._box_mesh(n, Vector3(0.04, 0.32, 0.95), Vector3(0, 0.82, 0), Vector3.ZERO, Color("1f6a3c"))
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = TOWN_NAMES[clampi(i, 0, TOWN_NAMES.size() - 1)]
		l.font_size = 28
		l.pixel_size = 0.0035
		l.modulate = Color.WHITE
		l.outline_size = 0
		l.position = Vector3(0.025 * side, 0.82, 0)
		l.rotation.y = PI * 0.5 * side
		n.add_child(l)
	_place(n, p + (Vector2(0, -2.2) if yaw == 0.0 else Vector2.ZERO), yaw)


func _bait_stand(p: Vector2, yaw: float) -> void:
	var n := Node3D.new()
	TruckProps._box_mesh(n, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.28, 0), Vector3.ZERO, Color("8b6a45"))   # shed
	TruckProps._box_mesh(n, Vector3(0.8, 0.05, 0.62), Vector3(0, 0.58, 0), Vector3(0.12, 0, 0), Color("5b5f63"))   # roof
	TruckProps._box_mesh(n, Vector3(0.34, 0.2, 0.22), Vector3(0.1, 0.1, 0.42), Vector3.ZERO, Color("d8d8d0"))   # cooler
	TruckProps._box_mesh(n, Vector3(0.36, 0.04, 0.24), Vector3(0.1, 0.22, 0.42), Vector3.ZERO, Color("2f6fb0"))
	var l := Label3D.new()
	l.text = "BAIT"
	l.font_size = 40
	l.pixel_size = 0.004
	l.modulate = Color("c23a2a")
	l.position = Vector3(0, 0.38, 0.26)
	n.add_child(l)
	_place(n, p, yaw)


func _farm_stand(p: Vector2, yaw: float) -> void:
	var n := Node3D.new()
	TruckProps._box_mesh(n, Vector3(0.9, 0.05, 0.4), Vector3(0, 0.36, 0), Vector3.ZERO, Color("a07a4c"))   # table
	for x in [-0.4, 0.4]:
		TruckProps._box_mesh(n, Vector3(0.05, 0.36, 0.36), Vector3(x, 0.18, 0), Vector3.ZERO, Color("7a5a36"))
	var cols := [Color("b3261e"), Color("c9a227"), Color("b3261e")]
	for i in 3:   # crates of apples (and corn)
		TruckProps._box_mesh(n, Vector3(0.24, 0.1, 0.24), Vector3(-0.28 + i * 0.28, 0.44, 0), Vector3.ZERO, Color("9b7b52"))
		TruckProps._box_mesh(n, Vector3(0.2, 0.04, 0.2), Vector3(-0.28 + i * 0.28, 0.5, 0), Vector3.ZERO, cols[i])
	TruckProps._box_mesh(n, Vector3(0.03, 0.9, 0.03), Vector3(0.48, 0.45, -0.15), Vector3.ZERO, Color("dddddd"))   # umbrella
	var um := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 0.5
	cone.height = 0.18
	um.mesh = cone
	um.position = Vector3(0.48, 0.95, -0.15)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("e05b3a")
	um.material_override = m
	n.add_child(um)
	_place(n, p, yaw)


func _hitchhiker(p: Vector2, yaw: float, slot: int) -> void:
	_rng.seed = hash(str(Story.trip.get("route", "")) + str(slot) + str(WorldClock.day))
	var a := Angler.new()
	add_child(a)
	a.remove_from_group("angler")
	a.restyle(AnglerLook.random(_rng), {})
	a.set_lamp(0.0)
	a.position = Vector3(p.x, w.ground_h(p.x, p.y), p.y)
	a.rotation.y = -yaw + PI * 0.5   # (facing the road)


func _hubcap(p: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.13
	c.bottom_radius = 0.15
	c.height = 0.03
	mi.mesh = c
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("c9cdd1")
	m.metallic = 0.8
	m.roughness = 0.35
	mi.material_override = m
	mi.rotation = Vector3(0.3, 0, 0.2)
	_place(mi, p, 0.0)
	mi.position.y += 0.03
