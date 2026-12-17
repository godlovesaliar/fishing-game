extends SceneTree
## Fight tuning table: reel-only vs working the rod, per species and size.
## godot --headless -s tests/fight_tune.gd

func _init() -> void:
	var rod = load("res://data/rods/medium_spinning.tres")
	var mono6 = load("res://data/lines/mono_6.tres")
	var cases := [["largemouth_bass", 1.5], ["largemouth_bass", 3.0], ["largemouth_bass", 6.0], ["smallmouth_bass", 5.5], ["black_crappie", 1.0], ["chain_pickerel", 2.0], ["yellow_perch", 0.6], ["brown_bullhead", 1.5]]
	for c in cases:
		var path := "res://data/species/%s.tres" % c[0]
		if not ResourceLoader.exists(path):
			continue
		var sp = load(path)
		var line := "%-16s %4.1f lb" % [c[0], c[1]]
		for style in ["sensible", "skilled"]:
			var r := _sim(sp, c[1], rod, mono6, 0.7, style, 100)
			line += "  | %-8s land %3d snap %2d thrown %2d torn %2d to %2d  %5.1fs  stam@end %.2f" % [style, r.landed, r.snap, r.thrown, r.torn, r.timeout, r.avg_time, r.end_stam]
		print(line)
	quit()


func _sim(sp, w: float, rod, line, drag: float, style: String, n: int) -> Dictionary:
	var out := {"landed": 0, "snap": 0, "thrown": 0, "torn": 0, "timeout": 0, "avg_time": 0.0, "end_stam": 0.0}
	var total_t := 0.0
	var st := 0.0
	for i in n:
		var f = load("res://scripts/core/fight_logic.gd").new()
		f.rng.seed = 1000 + i
		f.setup(sp, w, rod, line, "treble", drag, 12.0)
		var dt := 1.0 / 60.0
		var ev := ""
		var t := 0.0
		while t < 120.0 and ev in ["", "jump", "surge", "charge"]:
			var reel: float = 0.8 if f.tension_frac() < 0.55 else (0.3 if f.tension_frac() < 0.75 else 0.0)
			var rod_act: bool = f.is_jumping() and f.jump_window < 0.4 and not f.jump_saved
			if style == "skilled":
				rod_act = false
				var h: Vector2 = f.heading
				if f.is_jumping():
					f.rod_in = Vector2(0, -1)
				elif f.mode == 5:
					reel = 1.0
					f.rod_in = Vector2(0.3, 1.0)
				elif f.tension_frac() > 0.8:
					f.rod_in = Vector2(0, -0.8)
				elif h.y < -0.4:
					f.rod_in = Vector2(0, 1)
				elif h.x > 0.0:
					f.rod_in = Vector2(1, 0.2)
				else:
					f.rod_in = Vector2(0.2, 0.6)
			ev = f.step(dt, reel, rod_act)
			t += dt
		st += f.stamina
		if ev in ["", "jump", "surge", "charge"]:
			out.timeout += 1
		else:
			out[ev] += 1
			if ev == "landed":
				total_t += t
	out.avg_time = total_t / maxf(1.0, out.landed)
	out.end_stam = st / n
	return out
