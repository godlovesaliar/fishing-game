class_name PackMenu
extends MenuBase
## What you carry and what you wear, in one 3D scene (PackView).
##
## Pack: your bag (the Big Pack once you wear it, a canvas tote before) stands open on a groundsheet with what's in it laid out around it:
## stones, sticks and logs in piles as big as what you have, the axe, the junk you're
## hauling, your kept fish, food and gear. The thing picked out gets a pencil ring and
## lifts up; a taped note says what it is and how many. Cross takes a meal or a drink in
## hand and closes the pack (Camp.hold; EatPose has the bites). Your watch is in the
## corner, with what the food picked out would do to it.
##
## Gear: L1 / R1 lifts the camera to your angler. Up / Down goes through the places you
## can wear something (back, torso, waist, legs) and the angler turns to show it; Left /
## Right (or Cross) goes through the gear you own for it (Wear) and they put it on. The
## right stick turns them by hand.

## Lines with voice are Booker's to write; these stand in until then.
const TEXT := {
	"stones": "Could also be a rock, I guess.",
	"sticks": "A great firestarter.",
	"logs": "Good for fires and building. Heavy as hell.",
	"axe": "Older than, tougher than, and covered in, dirt.",
	"junk": "Can you believe the crap some people leave behind?",
	"fish": "Fish to sell. Or eat.",
	"antler": "Looked pretty cool I guess.",
}
## The small things' places, filled in order, in front of the bag. A big load is laid out
## on the sheet opened out (WIDE times its size), with more and roomier places.
const WIDE := 1.25
const GRID_X := [-0.185, -0.055, 0.075, 0.205]
const GRID_Z := [0.0, 0.165, 0.33]
const CELL := Vector3(0.112, 0.10, 0.112)
const WIDE_GRID_X := [-0.32, -0.16, 0.0, 0.16, 0.32]
const WIDE_GRID_Z := [0.0, 0.155, 0.31]
const WIDE_CELL := Vector3(0.138, 0.12, 0.138)
## Bigger gear, at its real size: [place, room it's fitted in, ring, turn]. The first four go
## either side of the bag, the rest in front of the small things (on the opened-out sheet).
const BIG := {
	&"cook_kit": [Vector2(-0.33, -0.275), Vector3(0.40, 0.20, 0.27), Vector2(0.14, 0.20), PI / 2.0],
	&"headlamp": [Vector2(0.325, -0.29), Vector3(0.24, 0.14, 0.20), Vector2(0.135, 0.115), 0.0],
	&"tent": [Vector2(-0.565, -0.27), Vector3.ZERO, Vector2(0.1, 0.25), 0.0],
	&"sleeping_bag": [Vector2(0.56, -0.27), Vector3(0.42, 0.21, 0.21), Vector2(0.115, 0.225), PI / 2.0],
	&"seine": [Vector2(0.0, 0.675), Vector3(0.62, 0.16, 0.13), Vector2(0.32, 0.075), 0.0],
	&"cooler": [Vector2(-0.19, 0.5), Vector3(0.28, 0.21, 0.17), Vector2(0.155, 0.1), 0.0],
	&"minnow_trap": [Vector2(0.17, 0.5), Vector3(0.28, 0.16, 0.15), Vector2(0.16, 0.1), 0.0],
}
const FRONT := [&"seine", &"cooler", &"minnow_trap"]
## The piles and long things down the two sides, and which side each would rather be on.
const LEFT := ["logs", "sticks", "axe"]
const COOKED := "food:cooked_fish"
const RIGHT := ["stones", "junk", "fish", COOKED]
const SIDE_X := 0.46
const SIDE_Z := [-0.285, 0.02, 0.33]
const SIDE_Z_LOW := [0.125, 0.365]       # (with gear beside the bag)
const WIDE_SIDE_X := 0.61
const WIDE_SIDE_Z := [0.125, 0.38, 0.625]
## All seven piles: four down the right, on the sheet opened out further.
const FULL := 1.42
const FULL_SIDE_Z := [0.10, 0.35, 0.58, 0.80]
## (these are built with their faces to the side: turned to look at you)
const FACE_FRONT := ["food:trail_mix", "gear:depth_finder"]
## Gear kept in the pack, in the order it's laid out.
const GEAR_ORDER := [&"tent", &"sleeping_bag", &"cook_kit", &"coffee_pot", &"coffee_grounds", &"headlamp", &"cooler", &"depth_finder", &"wire_leader", &"heavy_leader", &"firestarter", &"seine", &"minnow_trap"]
const SLOTS := Wear.SLOTS
const TURN_SPEED := 2.4

var view: PackView
var player: Player          # (set by main: waders stay on while you stand in the water)
var _entries := {}          # key -> {name, n, cap, desc, res, act}
var _sel := ""
var _wide := false          # the sheet's opened out for a big load
var _side_at := {}          # pile -> its place down a side
var _gear := false
var _slot := 1
var _note: Control
var _note_n := 0            # (only the latest rebuild of the note finishes)
var _marks: Control


func title() -> String:
	return "Pack"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


func build() -> void:
	_gear = false
	_sel = ""
	_slot = 1
	view = PackView.new()
	canvas.add_child(view)   # (the angler needs to be in the tree to start moving)
	view.setup(page_size())
	_lay_out()
	_marks = Control.new()
	_marks.size = page_size()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	_note = Control.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_note)
	canvas.add_child(_marks)
	_cash_tag()
	for k in ["axe", "sticks", "stones", "logs"]:
		if _entries.has(k):
			_sel = k
	if _sel == "" and not _entries.is_empty():
		_sel = _entries.keys()[0]
	_update()


## Your cash on a tag, top left (the HUD only shows it after a while standing still).
func _cash_tag() -> void:
	var tag := Control.new()
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.position = Vector2(12, 12)
	tag.rotation = -0.02
	canvas.add_child(tag)
	var s := "$%d" % GameState.cash
	var w := UiTheme.body_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 18.0
	Paper.panel(tag, Rect2(0, 0, w, 20), Paper.box(Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	Paper.text(tag, Vector2(9, 2), s, 12, Gauges.DARK, true)


# ------------------------------------------------------------ what's in the pack

func _add(key: String, title_text: String, n: int, cap: int, desc: String, act := "") -> void:
	_entries[key] = {"name": title_text, "n": n, "cap": cap, "desc": desc, "act": act}


func _lay_out() -> void:
	_entries.clear()
	var pk := HomeBase.pack
	_plan_sides()
	if int(pk.logs) > 0:
		_add("logs", "Logs", pk.logs, HomeBase.carry("logs"), TEXT.logs)
		view.lay("logs", view.logs(pk.logs), _side_at.logs, Vector2(0.215, 0.135))
	if int(pk.sticks) > 0:
		_add("sticks", "Sticks", pk.sticks, HomeBase.carry("sticks"), TEXT.sticks)
		view.lay("sticks", view.sticks(pk.sticks), _side_at.sticks, Vector2(0.21, 0.105))
	if HomeBase.has_axe:
		_add("axe", "Wood Axe", 1, 0, TEXT.axe)
		var axe := view.part("PK_Axe")
		axe.scale = Vector3.ONE * 0.66
		axe.rotation.y = 0.5
		view.lay("axe", axe, _side_at.axe, Vector2(0.2, 0.15))
	if int(pk.stones) > 0:
		_add("stones", "Stones", pk.stones, HomeBase.carry("stones"), TEXT.stones)
		view.lay("stones", view.stones(pk.stones), _side_at.stones, Vector2(0.175, 0.155))
	if not HomeBase.haul.is_empty():
		var kinds: Array = HomeBase.haul.map(func(h): return String(h.kind))
		_add("junk", "Junk", kinds.size(), HomeBase.haul_max(), TEXT.junk)
		view.lay("junk", view.junk(kinds), _side_at.junk, Vector2(0.23, 0.155))
	if not GameState.creel.is_empty():
		_add("fish", "Kept Fish", GameState.creel.size(), GameState.CREEL_LIMIT, TEXT.fish)
		view.lay("fish", _fish(), _side_at.fish, Vector2(0.2, 0.12))
	# the small things, in rows in front of the bag
	var cell := 0
	for id in DB.food:
		if int(Camp.food.get(id, 0)) > 0:
			var f: FoodData = DB.food[id]
			_add("food:" + String(id), f.display_name, int(Camp.food[id]), 0, f.description, "Drink" if f.drink else "Eat")
			if id == &"cooked_fish":   # (a pile like the kept fish, not one of the small things)
				view.lay(COOKED, _cooked(), _side_at[COOKED], Vector2(0.2, 0.12))
			else:
				cell = _lay_small("food:" + String(id), ItemView.model_for(f), cell)
	for id in GEAR_ORDER:
		if not _carrying(id):
			continue
		var g: GearData = DB.gear.get(id)
		if g == null:
			continue
		_add("gear:" + String(id), g.display_name, Camp.traps_loose() if id == &"minnow_trap" else int(GameState.gear[id]), 0, g.description, "")
		if BIG.has(id):
			view.lay("gear:" + String(id), _big_model(id, g), BIG[id][0], BIG[id][2])
		else:
			cell = _lay_small("gear:" + String(id), ItemView.model_for(g), cell)
	if GameState.finds.has("antler"):
		_add("antler", "Antler", 1, 0, TEXT.antler)
		cell = _lay_small("antler", view.part("PK_Antler"), cell)


## Whether a piece of gear is with you (a pitched tent isn't, nor a bag laid out in it, nor
## traps in the water).
func _carrying(id: StringName) -> bool:
	if not GameState.has_gear(id) or not DB.gear.has(id):
		return false
	match id:
		&"tent": return not Camp.has_camp()
		&"sleeping_bag": return Camp.bag_loose()
		&"minnow_trap": return Camp.traps_loose() > 0
	return true


## Finds each pile a place down one side or the other, and opens the sheet out if they don't
## all fit, or if there's gear to go along the front.
func _plan_sides() -> void:
	var have := {
		"logs": int(HomeBase.pack.logs) > 0, "sticks": int(HomeBase.pack.sticks) > 0, "axe": HomeBase.has_axe,
		"stones": int(HomeBase.pack.stones) > 0, "junk": not HomeBase.haul.is_empty(), "fish": not GameState.creel.is_empty(),
		COOKED: int(Camp.food.get(&"cooked_fish", 0)) > 0,
	}
	var left := LEFT.filter(func(k): return have[k])
	var right := RIGHT.filter(func(k): return have[k])
	var left_z: Array = SIDE_Z_LOW if _carrying(&"tent") or _carrying(&"cook_kit") else SIDE_Z
	var right_z: Array = SIDE_Z_LOW if _carrying(&"sleeping_bag") or _carrying(&"headlamp") else SIDE_Z
	_wide = left.size() + right.size() > left_z.size() + right_z.size() or FRONT.any(_carrying)
	var full := left.size() + right.size() > 6
	if _wide:
		left_z = WIDE_SIDE_Z
		right_z = FULL_SIDE_Z if full else WIDE_SIDE_Z
	# one side too full: its last things go across
	while left.size() > left_z.size():
		right.append(left.pop_back())
	while right.size() > right_z.size():
		left.append(right.pop_back())
	view.widen(FULL if full else WIDE if _wide else 1.0)
	var x := WIDE_SIDE_X if _wide else SIDE_X
	_side_at.clear()
	for i in left.size():
		_side_at[left[i]] = Vector2(-x, left_z[i])
	for i in right.size():
		_side_at[right[i]] = Vector2(x, right_z[i])


## A bigger piece of gear at its real size. The tent's rolled up in its sack, and a second
## minnow trap sits on the first.
func _big_model(id: StringName, g: GearData) -> Node3D:
	if id == &"tent":
		return PackView.tent_sack()
	var root := Node3D.new()
	for i in (mini(Camp.traps_loose(), 2) if id == &"minnow_trap" else 1):
		var f := PackView.fitted(ItemView.model_for(g), BIG[id][1])
		f.position = Vector3(0.02, 0.10, -0.05) * i
		f.rotation.y = BIG[id][3] + 0.12 * i
		root.add_child(f)
	return root


func _lay_small(key: String, model: Node3D, cell: int) -> int:
	var xs: Array = WIDE_GRID_X if _wide else GRID_X
	var zs: Array = WIDE_GRID_Z if _wide else GRID_Z
	if cell >= xs.size() * zs.size():
		_entries.erase(key)
		return cell
	var f := PackView.fitted(model, (WIDE_CELL if _wide else CELL) * ({"antler": 1.3, "gear:coffee_pot": 1.4, "food:fish_sandwich": 1.25}.get(key, 1.0) as float))
	f.rotation.y = 0.2 * sin(cell * 2.1) + (-PI / 2.0 if key in FACE_FRONT else 0.0)
	view.lay(key, f, Vector2(xs[cell % xs.size()], zs[cell / xs.size()]), Vector2.ONE * (0.08 if _wide else 0.066))
	return cell + 1


## Up to four of the fish you kept, side by side, longest catch first.
func _fish() -> Node3D:
	return _pile(GameState.creel.map(func(c): return [DB.species.get(StringName(c.species)), float(c.length)]), false)


## The fish you've cooked, laid out just as the kept fish are.
func _cooked() -> Node3D:
	Camp._sync_cooked()
	return _pile(Camp.cooked.map(func(e): return [CookedFish.species(e), CookedFish.length(e)]), true)


## `fish`: [species, length] of each.
func _pile(fish: Array, cooked: bool) -> Node3D:
	var root := Node3D.new()
	fish.sort_custom(func(a, b): return a[1] > b[1])
	var shown := mini(fish.size(), 4)
	for i in shown:
		var sp: FishSpecies = fish[i][0]
		if sp == null:
			continue
		var m := CookedFish.whole(sp) if cooked else ItemView.model_for(sp)
		var side := Node3D.new()       # laid on its side
		side.add_child(m)
		m.rotation.x = -PI / 2.0
		var long := clampf(0.34 * float(fish[i][1]) / maxf(float(fish[0][1]), 1.0), 0.14, 0.34)
		var f := PackView.fitted(side, Vector3(long, 0.1, 0.2))
		f.position = Vector3(0.012 * sin(i * 2.0), 0.004 * i, (i - (shown - 1) * 0.5) * 0.052)
		f.rotation.y = 0.08 * sin(i * 3.1)
		root.add_child(f)
	return root


# ------------------------------------------------------------ input

func _process(dt: float) -> void:
	if not visible or view == null:
		return
	if _gear:
		var t := 0.0
		var rs := GameInput.right_stick()
		if absf(rs.x) > 0.25:
			t += rs.x
		view.turn = wrapf(view.turn + t * TURN_SPEED * dt, -PI, PI)
	_marks.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pack"):
		get_viewport().set_input_as_handled()
		close()
		return
	var dir := GameInput.nav_dir(event)
	if dir != Vector2i.ZERO:
		_move(dir)
	elif event.is_action_pressed("drag_down") or event.is_action_pressed("drag_up"):
		flip()
	elif event.is_action_pressed("ui_accept"):
		_press()
	else:
		super._unhandled_input(event)
		return
	get_viewport().set_input_as_handled()


## Between the groundsheet and the angler.
func flip() -> void:
	_gear = not _gear
	view.gear = _gear
	view.turn = 0.0
	Sfx.play("ui_select_01", 0.35)
	_update()


func _move(dir: Vector2i) -> void:
	if _gear:
		if dir.y != 0:
			_slot = clampi(_slot + dir.y, 0, SLOTS.size() - 1)
			Sfx.play("ui_move_01", 0.25)
			view.turn = 0.0
		else:
			_change(dir.x)
	elif _sel != "":
		# the nearest thing that way, counting distance off to the side double
		var from := view.place_of(_sel)
		var best := ""
		var best_d := INF
		for key in view.keys():
			var d: Vector2 = view.place_of(key) - from
			var ahead := d.dot(Vector2(dir))
			var off := absf(d.dot(Vector2(dir).orthogonal()))
			if ahead < 0.04 or off > ahead * 2.5:
				continue
			if ahead + off * 2.0 < best_d:
				best_d = ahead + off * 2.0
				best = key
		if best != "":
			_sel = best
			Sfx.play("ui_move_01", 0.25)
	_update()


## What can go in the slot picked: nothing, then each thing you own for it.
func _choices() -> Array:
	return [&""] + Wear.choices(SLOTS[_slot][0], GameState.gear)


func _stuck() -> bool:
	return SLOTS[_slot][0] == "legs" and GameState.wearing(&"waders") and player != null and player.needs_waders()


func _change(dir: int) -> void:
	var slot: String = SLOTS[_slot][0]
	var all := _choices()
	if all.size() < 2 or _stuck():
		return
	var i := all.find(StringName(GameState.worn.get(slot, &"")))
	GameState.put_on(slot, all[(i + dir + all.size()) % all.size()])
	WornGear.dress(view.angler, GameState.worn)
	Sfx.play("ui_select_01", 0.35)


func _press() -> void:
	if _gear:
		_change(1)
		_update()
		return
	if not _entries.has(_sel):
		return
	var e: Dictionary = _entries[_sel]
	match e.act:
		"Eat", "Drink":
			if Camp.hold(StringName(_sel.trim_prefix("food:"))):
				close()
				return
	_update()


# ------------------------------------------------------------ the note

func _update() -> void:
	view.selected = _sel
	view.slot = SLOTS[_slot][0]
	_build_note()


func _build_note() -> void:
	_note_n += 1
	var mine := _note_n
	for ch in _note.get_children():
		ch.queue_free()
	_note.modulate.a = 0.0   # (until it's been measured)
	var w := 128.0
	var paper := Paper.panel(_note, Rect2(0, 0, w, 10), Paper.box(Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	var col := VBoxContainer.new()
	col.position = Vector2(8, 7)
	col.custom_minimum_size = Vector2(w - 16, 0)
	col.add_theme_constant_override("separation", 1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_child(col)
	var ink := Gauges.DARK
	var soft := Color("4f463a")
	var picked: Label
	if _gear:
		var look := AnglerLook.current()
		for i in SLOTS.size():
			var lab := Paper.text(col, Vector2.ZERO, SLOTS[i][1], 10, ink, true, w - 16)
			var on := _worn(SLOTS[i][0], look)
			if i == _slot:
				picked = lab
				if _choices().size() > 1 and not _stuck():
					on = "<  %s  >" % on
			Paper.text(col, Vector2.ZERO, on, 8, soft, false, w - 16)
			var id := StringName(GameState.worn.get(SLOTS[i][0], &""))
			if i == _slot and DB.gear.has(id):
				Paper.text(col, Vector2.ZERO, DB.gear[id].description, 7, soft, false, w - 16)
			if i == _slot and _stuck():
				Paper.text(col, Vector2.ZERO, "In water", 7, soft)
	elif _entries.has(_sel):
		var e: Dictionary = _entries[_sel]
		Paper.text(col, Vector2.ZERO, e.name, 11, ink, true, w - 16)
		if e.cap > 0:
			Paper.text(col, Vector2.ZERO, "%d / %d" % [e.n, e.cap], 9, soft, true)
		elif e.n > 1:
			Paper.text(col, Vector2.ZERO, "x%d" % e.n, 9, soft, true)
		if _sel == "fish":
			Paper.text(col, Vector2.ZERO, "Worth $%d" % GameState.creel_value(), 9, soft, true)
		if e.act in ["Eat", "Drink"]:
			Paper.text(col, Vector2.ZERO, "Meals %d / %d" % [Camp.food_count(), Camp.food_capacity()], 8, soft)
		elif _sel == "gear:headlamp":   # (R3 switches it)
			Paper.text(col, Vector2.ZERO, "On" if GameState.headlamp_on else "Off", 9, soft, true)
		if _sel == "gear:seine":
			Paper.text(col, Vector2.ZERO, "Condition %d%%" % roundi((1.0 - float(GameState.gear_wear.get(&"seine", 0.0))) * 100.0), 8, soft)
		if _sel == "junk":
			for h in HomeBase.haul:
				Paper.text(col, Vector2.ZERO, PondContent.JUNK_NAMES.get(String(h.kind), "Junk"), 8, soft)
		Paper.text(col, Vector2.ZERO, e.desc, 7, soft, false, w - 16)
	else:
		Paper.text(col, Vector2.ZERO, "Empty", 11, ink, true, w - 16)
	await get_tree().process_frame
	if mine != _note_n or not is_instance_valid(col):
		return
	paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
	_note.position = Vector2(480 - w - 10, clampf(128 - paper.size.y * 0.5, 8, 250 - paper.size.y))
	_note.rotation = 0.015
	_note.modulate.a = 1.0
	if picked:
		var u := ColorRect.new()
		u.color = Gauges.DARK
		u.mouse_filter = Control.MOUSE_FILTER_IGNORE
		u.position = col.position + picked.position + Vector2(0, picked.size.y - 2)
		u.size = Vector2(picked.get_theme_font("font").get_string_size(picked.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x, 1.2)
		_note.add_child(u)
	var tape := ColorRect.new()
	tape.color = Color(0.86, 0.82, 0.69, 0.75)
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tape.position = Vector2(w * 0.5 - 16, -5)
	tape.size = Vector2(32, 10)
	tape.rotation = -0.05
	_note.add_child(tape)


## What's on in a slot now: gear, or the clothes picked in Create an Angler.
func _worn(slot: String, look: Dictionary) -> String:
	var g: GearData = DB.gear.get(StringName(GameState.worn.get(slot, &"")))
	if g:
		return g.display_name
	match slot:
		"torso":
			for k in ["vest", "top"]:
				if look[k] != "":
					return _label(k, look[k])
		"legs":
			return _label("bottom", look.bottom)
	return "Empty"


func _label(key: String, value: String) -> String:
	for o in AnglerLook.row(key).options:
		if o[0] == value:
			return o[1]
	return value


## Your watch, bottom left as on the HUD but bigger. With a food picked out, a paler
## stretch of each ring shows what it would put back (or, for coffee, take off).
const WATCH_AT := Vector2(40, 218)
const WATCH_SIZE := 1.7

func _draw_watch() -> void:
	_marks.draw_set_transform(WATCH_AT, 0.0, Vector2.ONE * WATCH_SIZE)
	Hud.draw_watch(_marks, Vector2.ZERO)
	if Camp.enabled and _sel.begins_with("food:"):
		var w := Camp.worth(StringName(_sel.trim_prefix("food:")))
		var pulse := 0.65 + 0.25 * sin(Time.get_ticks_msec() * 0.004)
		for up in [[Camp.energy, float(w.energy), 1.0], [Camp.fullness, float(w.fullness), -1.0]]:
			var to: float = clampf(up[0] + up[1], 0.0, 100.0)
			var bottom := deg_to_rad(180.0 + 10.0 * up[2])
			var span: float = deg_to_rad(160.0) * up[2]
			var a := bottom + span * minf(up[0], to) / 100.0
			var b := bottom + span * maxf(up[0], to) / 100.0
			var gain: bool = up[1] > 0.0
			Gauges.arc(_marks, Vector2.ZERO, 16.5, minf(a, b), maxf(a, b), Color(Gauges.INK if gain else Gauges.DARK, pulse), 2.0)
	_marks.draw_set_transform(Vector2.ZERO)


func _draw_marks() -> void:
	if not _gear:
		_draw_watch()
	var pairs := []
	if _gear:
		pairs = [["move", "pick"]]
		if _choices().size() > 1 and not _stuck():
			pairs.append(["accept", "change"])
		pairs.append_array([["cam_left", "turn"], ["drag_down", ""], ["drag_up", "pack"]])
	else:
		pairs = [["move", "pick"]]
		var act: String = _entries[_sel].act if _entries.has(_sel) else ""
		if act != "":
			pairs.append(["accept", act.to_lower()])
		pairs.append_array([["drag_down", ""], ["drag_up", "gear"]])
	pairs.append(["cancel", "close"])
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	if view:
		view.stop()
	super.close()
