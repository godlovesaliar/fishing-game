extends SceneTree
## Headless logic tests. Run from the repo root:
##   godot --headless -s tests/run_tests.gd
## Exits with code 1 if any check fails.

var failures := 0
var checks := 0


func _initialize() -> void:
	var lmb: FishSpecies = load("res://data/species/largemouth_bass.tres")
	var smb: FishSpecies = load("res://data/species/smallmouth_bass.tres")
	var crp: FishSpecies = load("res://data/species/black_crappie.tres")
	var spin: LureData = load("res://data/lures/spinnerbait.tres")
	var jig: LureData = load("res://data/lures/crappie_jig.tres")
	var worm: LureData = load("res://data/lures/texas_worm.tres")
	var crank: LureData = load("res://data/lures/squarebill_crank.tres")
	var mumpers: LureData = load("res://data/lures/mumpers.tres")
	var mono6: LineData = load("res://data/lines/mono_6.tres")
	var braid: LineData = load("res://data/lines/braid_20.tres")
	var rod: RodData = load("res://data/rods/medium_spinning.tres")

	print("-- bait fit")
	var f_spin_lmb := BaitFit.score(lmb, spin, mono6, 0.8, 0.75, 0.8, 0.0)
	var f_spin_crp := BaitFit.score(crp, spin, mono6, 0.8, 0.75, 0.8, 0.0)
	check(f_spin_lmb > f_spin_crp, "spinnerbait suits largemouth more than crappie (%.2f vs %.2f)" % [f_spin_lmb, f_spin_crp])
	var f_jig_crp := BaitFit.score(crp, jig, mono6, 0.6, 0.75, 0.5, 0.0)
	var f_jig_lmb := BaitFit.score(lmb, jig, mono6, 0.6, 0.75, 0.5, 0.0)
	check(f_jig_crp > f_jig_lmb, "crappie jig suits crappie more than largemouth (%.2f vs %.2f)" % [f_jig_crp, f_jig_lmb])
	var f_crank_smb := BaitFit.score(smb, crank, mono6, 0.6, 0.75, 0.6, 0.0)
	check(f_crank_smb > 0.55, "crawfish crank is a good smallmouth lure (%.2f)" % f_crank_smb)
	check(BaitFit.score(lmb, spin, mono6, 0.8, 0.75, 0.8, 4.0) < f_spin_lmb, "lure far above the fish scores lower")
	var slow := BaitFit.score(lmb, worm, mono6, 0.2, 0.75, 0.15, 0.0)
	var fast := BaitFit.score(lmb, worm, mono6, 0.2, 0.75, 0.95, 0.0)
	check(slow > fast, "sluggish fish prefer a slow worm (%.2f vs %.2f)" % [slow, fast])
	check(BaitFit.score(smb, crank, braid, 0.6, 0.9, 0.6, 0.0) < BaitFit.score(smb, crank, mono6, 0.6, 0.9, 0.6, 0.0), "visible braid puts off wary smallmouth in clear water")
	var live_cold := BaitFit.score(lmb, mumpers, mono6, 0.15, 0.75, 0.1, 0.0)
	var lure_cold := BaitFit.score(lmb, spin, mono6, 0.15, 0.75, 0.8, 0.0)
	check(live_cold > lure_cold, "live mumpers beat a burned spinnerbait in tough conditions (%.2f vs %.2f)" % [live_cold, lure_cold])

	print("-- activity")
	check(lmb.activity_at(6.5, &"overcast", 72.0) > lmb.activity_at(13.0, &"sunny", 72.0), "bass are more active at an overcast dawn than sunny midday")
	check(lmb.activity_at(6.5, &"cold_front", 72.0) < lmb.activity_at(6.5, &"overcast", 72.0), "a cold front lowers activity")

	print("-- fight")
	var res := _sim(lmb, 3.0, rod, mono6, 0.7, "sensible", 200)
	check(res.landed > 150, "sensible play lands most 3 lb largemouth on 6 lb mono: %s" % res)
	var res2 := _sim(lmb, 6.0, rod, mono6, 1.3, "crank", 200)
	check(res2.snap > 60, "cranking with drag locked down snaps on big bass: %s" % res2)
	var res3 := _sim(crp, 1.2, rod, mono6, 1.0, "crank", 200)
	check(res3.torn > 40, "horsing crappie tears the hook out: %s" % res3)
	var res4 := _sim(lmb, 3.0, rod, mono6, 0.7, "none", 100)
	check(res4.landed == 0, "never reeling never lands a fish: %s" % res4)
	var res6 := _sim(smb, 5.5, rod, mono6, 0.7, "skilled", 200)
	check(res6.landed > 120 and res6.avg_time < 75.0, "a 5.5 lb smallmouth on 6 lb line is landable with drag set right and the rod worked: %s" % res6)
	var res7 := _sim(lmb, 3.0, rod, mono6, 0.7, "skilled", 200)
	print("    3 lb bass, reel only: %s  /  working the rod: %s" % [res, res7])
	check(res.avg_time > 25.0, "a 3 lb bass isn't a pushover on reel alone (avg %.1f s)" % res.avg_time)
	check(res7.landed >= res.landed and res7.avg_time < res.avg_time * 0.8, "working the rod against the fish lands it faster: %.1f s vs %.1f s" % [res7.avg_time, res.avg_time])
	var res5 := _sim(lmb, 3.0, rod, mono6, 0.7, "sensible_no_jump", 200)
	check(res5.thrown > res.thrown, "ignoring jumps throws more hooks (%d vs %d)" % [res5.thrown, res.thrown])

	print("-- line on the reel")
	var spin_r: ReelData = load("res://data/reels/basic_spinning.tres")
	var cast_r: ReelData = load("res://data/reels/basic_baitcast.tres")
	var braid10: LineData = load("res://data/lines/braid_10.tres")
	var mono10: LineData = load("res://data/lines/mono_10.tres")
	check(ReelView.capacity_for(spin_r, mono6) > ReelView.capacity_for(cast_r, mono6), "a spinning reel holds more line than a baitcaster")
	check(ReelView.capacity_for(spin_r, mono6) > ReelView.capacity_for(spin_r, mono10), "heavier line fills the reel sooner")
	check(ReelView.capacity_for(spin_r, braid10) > ReelView.capacity_for(spin_r, mono10), "a reel holds more braid than mono of the same strength")
	var gs = root.get_node("GameState")
	var full: float = gs.spooled_m()
	gs.wear_line(0.3)
	check(gs.knot() < 1.0 and gs.line_strength_lb() < gs.line().strength_lb, "worn line is weaker")
	gs.retie()
	check(gs.knot() == 1.0 and gs.spooled_m() < full, "a retie cuts a little line and freshens the knot")
	var before: float = gs.spooled_m()
	gs.lose_rig(gs.equipped_lure)
	check(gs.spooled_m() < before, "a break-off costs line")
	gs.cash = 100
	gs.spool_line(&"mono_10")
	check(is_equal_approx(gs.spooled_m(), gs.line_capacity()), "new line fills the reel from the roll")
	check(gs.line_rolls[&"mono_10"] > 0.0, "the roll has line left over for a respool")
	gs.cut_line(40.0)
	check(gs.can_respool() and gs.respool() and is_equal_approx(gs.spooled_m(), gs.line_capacity()), "respooling refills the reel from the roll")

	print("\n%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _sim(sp: FishSpecies, w: float, rod: RodData, line: LineData, drag: float, style: String, n: int) -> Dictionary:
	var out := {"landed": 0, "snap": 0, "thrown": 0, "torn": 0, "timeout": 0, "avg_time": 0.0}
	var total_t := 0.0
	for i in n:
		var f := FightLogic.new()
		f.rng.seed = 1000 + i
		f.setup(sp, w, rod, line, "treble", drag, 12.0)
		var dt := 1.0 / 60.0
		var ev := ""
		var t := 0.0
		while t < 90.0 and ev in ["", "jump", "surge", "charge"]:
			var reel := 0.0
			var rod_act := false
			match style:
				"sensible", "sensible_no_jump":
					reel = 0.8 if f.tension_frac() < 0.55 else (0.3 if f.tension_frac() < 0.75 else 0.0)
					rod_act = style == "sensible" and f.is_jumping() and f.jump_window < 0.4 and not f.jump_saved
				"crank":
					reel = 1.0
				"skilled":
					# work the rod against the fish, ease off a hard run, bow to jumps
					reel = 0.8 if f.tension_frac() < 0.55 else (0.3 if f.tension_frac() < 0.75 else 0.0)
					var h: Vector2 = f.heading
					if f.is_jumping():
						f.rod_in = Vector2(0, -1)
					elif f.mode == FightLogic.Mode.CHARGE:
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
		if ev in ["", "jump", "surge", "charge"]:
			out.timeout += 1
		else:
			out[ev] += 1
			if ev == "landed":
				total_t += t
	out.avg_time = snappedf(total_t / maxf(1.0, out.landed), 0.1)
	return out


func check(ok: bool, msg: String) -> void:
	checks += 1
	if ok:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
