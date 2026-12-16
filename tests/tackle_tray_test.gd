extends SceneTree
## The tackle box's trays must pass over the hinge and under the carry handle as they
## open, without touching either. Sizes match tools/blender/build_tackle_box.py.
##   godot --headless -s tests/tackle_tray_test.gd

const HINGE_R := 0.005
const WALL := Rect2(0.0, 0.105, 0.13, 0.0075)       # (y, |z|): the long wall and its lip
const GRIP := Rect2(0.166, 0.0, 0.02, 0.011)        # the fat middle of the handle


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var v = load("res://scripts/ui/tackle_box_view.gd").new()
	root.add_child(v)
	v.setup(Vector2(320, 180))
	var bad := 0
	for i in 4:
		var gap := 1.0
		for k in 1001:
			var at: Vector2 = v._tray_at(i, k / 1000.0)
			var tray := Rect2(at.x, at.y - v.TRAY.z * 0.5, v.TRAY.y, v.TRAY.z)
			var hinge: Vector2 = v.HINGE
			gap = minf(gap, hinge.distance_to(hinge.clamp(tray.position, tray.end)) - HINGE_R)
			if tray.intersects(WALL) or tray.intersects(GRIP):
				bad += 1
				print("tray %d hits the box at %.3f: %s" % [i, k / 1000.0, at])
		print("tray %d clears the hinge by %.1f mm" % [i, gap * 1000.0])
		if gap < 0.0005:
			bad += 1
	v.free()
	print("FAIL" if bad else "PASS")
	quit(1 if bad else 0)
