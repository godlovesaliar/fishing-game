class_name TentMenu
extends MenuBase
## Your camp (Square by the tent or the rented tent; the shack has an inside of its own,
## HomeInterior). A 3D scene
## looking in at the door (TentView): the bedroll inside, your pack in the corner, and
## a plan staked outside with the woodpile beside it.
##   Bedroll: Cross sleeps; Triangle turns the watch to when you'll wake (dawn, noon,
##     dusk or night).
##   Sleeping bag: once you've bought one it's inside the door, rolled up; Cross lays it out,
##     and it stays with the tent. No bag, no bedding: a folded jacket on the floor.
##   Pack: Cross packs up camp (or takes down the rented tent; at home, rolls up the bag).
##   Plan: Cross makes this camp your home, or builds the next thing on it.
## The watch in the corner shows the time you'll wake, energy and fed.

signal message(text: String)
signal slept(hours: float)

const WAKE := ["dawn", "noon", "dusk", "night"]
const WAKE_NAMES := {"dawn": "Dawn", "noon": "Noon", "dusk": "Dusk", "night": "Night"}

var tile := Vector2i.ZERO    # where you stand (set by main)
var world: IsoWorld          # the lake world, to draw the scene in (set by main)
var spot := Vector2.ZERO     # the shelter on the map (world x/z), and its turn
var yaw := 0.0

var view: TentView
var _entries := {}           # key -> {name, sub, act, alt, ok, why}
var _sel := "bed"
var _wake := 0
var _sure := false           # the shack: asked once already (home stays put from then on)
var _note: Control
var _note_n := 0
var _marks: Control


func _init() -> void:
	open_sound = "camp_tent_zip"
	close_sound = "camp_tent_zip"


func title() -> String:
	return "Camp"


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO
	_add_backdrop()


## Where you are: at your home (the tent, on its platform or not yet), in the
## rented tent, or at your own tent.
func _home_here() -> bool:
	return GameState.at_home() and not HomeBase.indoors() and HomeBase.near_home(tile) and HomeBase.can_sleep_at(tile)


func _rented() -> bool:
	if not Camp.near_pup(tile):
		return false
	return not Camp.has_camp() or absi(tile.x - Camp.camp_tile.x) > 3 or absi(tile.y - Camp.camp_tile.y) > 3


func _shelter() -> String:
	if _home_here():
		match HomeBase.home_level:
			1: return "platform"
			2: return "shack"
			3: return "cabin"
	if _rented():
		return "rented"
	return "tent"


## The same, as Camp keeps the sleeping bag: "tent", "rented" or "home".
func _bag_place() -> String:
	var s := _shelter()
	return s if s in ["tent", "rented"] else "home"


func build() -> void:
	close_sound = "camp_tent_zip"
	_sure = false
	# wake at the next of dawn / noon / dusk / night
	var h := WorldClock.hour()
	_wake = 0 if h >= 19.0 or h < 5.0 else (1 if h < 11.0 else (2 if h < 17.0 else 3))
	view = TentView.new()
	view.world = world
	canvas.add_child(view)
	var home := _home_here() and HomeBase.home_level >= 1
	view.setup(page_size(), _shelter(), HomeBase.home_at() if home else spot, HomeBase.home_yaw if home else yaw)
	_note = Control.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_note)
	_marks = Control.new()
	_marks.size = page_size()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	canvas.add_child(_marks)
	_lay_out()
	_sel = "bed"
	_update()


func _lay_out() -> void:
	_entries.clear()
	view.clear_things()
	var shelter := _shelter()
	var inside_y := 0.12 if shelter == "platform" else (0.05 if shelter in ["shack", "cabin"] else 0.0)
	var lvl: String = HomeBase.LEVELS[HomeBase.home_level].name if _home_here() else ("Rented Tent" if shelter == "rented" else "Tent")
	view.lay("bed", view.bedroll(Camp.bag_here(_bag_place())), Vector3(-0.15, inside_y + 0.015, -0.9), Vector2(0.38, 0.68))
	_entries["bed"] = {"name": lvl, "sub": "Wake: %s" % WAKE_NAMES[WAKE[_wake]], "act": "sleep", "alt": "wake", "ok": true, "why": ""}
	if Camp.bag_loose():
		var roll := PackView.fitted(ItemView.model_for(DB.gear[&"sleeping_bag"]), Vector3(0.4, 0.24, 0.24))
		roll.rotation.y = 0.15
		view.lay("bag", roll, Vector3(-0.12, inside_y + 0.015, -0.2), Vector2(0.24, 0.15))
		_entries["bag"] = {"name": "Sleeping Bag", "sub": "", "act": "lay_bag", "alt": "", "ok": true, "why": ""}
	# the pack in the corner: packing up (not a home built round the tent, not the cabin)
	var pack: Node3D = view.part("PK_Bag") if GameState.wearing(&"big_pack") else ToteBag.make()
	pack.scale = Vector3.ONE * 0.6
	pack.rotation.y = -0.5
	view.lay("pack", pack, Vector3(0.42, inside_y + 0.015, -0.45), Vector2(0.2, 0.17))
	if shelter == "rented":
		_entries["pack"] = {"name": "Pack", "sub": "", "act": "take_down", "alt": "", "ok": true, "why": ""}
	elif shelter in ["tent"] and Camp.has_camp() and Camp.near_camp(tile):
		_entries["pack"] = {"name": "Pack", "sub": "", "act": "pack_up", "alt": "", "ok": true, "why": ""}
	elif _home_here() and Camp.bag_here("home"):
		_entries["pack"] = {"name": "Pack", "sub": "", "act": "roll_bag", "alt": "", "ok": true, "why": ""}
	else:
		_entries["pack"] = {"name": "Pack", "sub": "", "act": "", "alt": "", "ok": false, "why": "Home" if _home_here() else ""}
	# the plan outside, and the woodpile beside it (Turner Pond's home base)
	if GameState.at_home() and shelter != "rented" and HomeBase.can_move():
		view.lay("plan", view.plan(), Vector3(1.35, 0.0, 0.25), Vector2(0.2, 0.16))
		if not HomeBase.has_home() or (not HomeBase.near_home(tile, 1)):
			var can := Camp.has_camp() and Camp.near_camp(tile)
			_entries["plan"] = {"name": "Home", "sub": "", "act": "home", "alt": "", "ok": can, "why": ""}
		else:
			var nl := HomeBase.next_level()
			if nl.is_empty():
				_entries["plan"] = {"name": "Home", "sub": HomeBase.LEVELS[HomeBase.home_level].name, "act": "", "alt": "", "ok": false, "why": "All built"}
			else:
				var cost: Array = []
				for k in ["logs", "sticks", "stones"]:
					if int(nl[k]) > 0:
						cost.append("%s %d/%d" % [k.capitalize(), HomeBase.have(k, tile), int(nl[k])])
				for id in nl.get("gear", []):
					cost.append("%s %d/1" % [DB.gear[id].display_name, 1 if GameState.has_gear(id) else 0])
				_entries["plan"] = {"name": String(nl.name), "sub": "\n".join(cost), "act": "build", "alt": "", "ok": HomeBase.can_build(tile), "why": HomeBase.TEXT.stay_put if _sure else ""}
		var lg := HomeBase.have("logs", tile)
		var st := HomeBase.have("sticks", tile)
		var sn := HomeBase.have("stones", tile)
		if lg > 0:
			view.put(view.logs(lg), Vector3(1.05, 0.0, 0.55), 0.3)
		if st > 0:
			view.put(view.sticks(st), Vector3(1.6, 0.0, 0.6), -0.4)
		if sn > 0:
			view.put(view.stones(sn), Vector3(1.75, 0.0, 0.2))
	if not _entries.has(_sel):
		_sel = "bed"


func _act_label(act: String) -> String:
	match act:
		"sleep": return "sleep"
		"wake": return "wake time"
		"pack_up": return "pack up"
		"take_down": return "take down"
		"lay_bag": return "lay out"
		"roll_bag": return "take sleeping bag"
		"home": return "make home"
		"build": return "build here" if _sure else "build"
	return ""


# ------------------------------------------------------------ input

func _process(_dt: float) -> void:
	if visible and _marks:
		_marks.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	var dir := GameInput.nav_dir(event)
	if dir != Vector2i.ZERO:
		_move(dir)
	elif event.is_action_pressed("ui_accept"):
		_do(false)
	elif event.is_action_pressed("tackle"):
		_do(true)
	else:
		super._unhandled_input(event)
		return
	get_viewport().set_input_as_handled()


func _move(dir: Vector2i) -> void:
	if not view.keys().has(_sel):
		return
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
		if _sure:
			_sure = false
			_lay_out()
		Sfx.play("ui_move_01", 0.25)
	_update()


func _do(alt: bool) -> void:
	if not _entries.has(_sel):
		return
	var e: Dictionary = _entries[_sel]
	var act: String = e.alt if alt else e.act
	if act != "" and not alt and not e.ok:
		Sfx.play("ui_deny_01", 0.35)
	if act == "" or (not alt and not e.ok):
		return
	match act:
		"sleep":
			var shelter := HomeBase.sleep_mult(tile) if _home_here() else 1.0
			var h := Camp.sleep_until(WAKE[_wake], shelter, Camp.bag_here(_bag_place()))
			Sfx.play("sleep_transition_01", 0.5, 0.0)
			slept.emit(h)
			close()
		"wake":
			_wake = (_wake + 1) % WAKE.size()
			Sfx.play("ui_move_01", 0.25)
			_relay()
		"pack_up":
			Camp.pack_up()
			_down()
			close()
			message.emit("Camp packed up.")
		"take_down":
			Camp.pack_pup()
			_down()
			close()
			message.emit("Tent down.")
		"lay_bag", "roll_bag":
			if act == "lay_bag":
				Camp.lay_bag(_bag_place())
				_sel = "bed"
			else:
				Camp.roll_bag()
				_sel = "bag"
			Sfx.play("camp_sleepbag_01", 0.5)
			_relay()
		"home":
			HomeBase.make_home(Camp.camp_tile)
			Sfx.play("ui_select_01", 0.35)
			message.emit(HomeBase.TEXT.home)
			_relay()
		"build":
			if HomeBase.home_level + 1 == HomeBase.INDOORS and not _sure:
				_sure = true   # (say so before it's for good; Cross again builds)
				Sfx.play("ui_select_01", 0.35)
				_relay()
			elif HomeBase.build(tile):
				if Camp.bag_at == "tent":
					Camp.bag_at = "home"   # (what was the tent's is the home's now)
				message.emit(HomeBase.TEXT.built)
				close()


## The tent comes down: the poles and cloth, not the zipper.
func _down() -> void:
	Sfx.play("camp_tent_pack_01", 0.5)
	close_sound = ""


func _relay() -> void:
	var keep := _sel
	_lay_out()
	_sel = keep if _entries.has(keep) else "bed"
	_update()


# ------------------------------------------------------------ the note

func _update() -> void:
	view.selected = _sel
	_build_note()


func _build_note() -> void:
	_note_n += 1
	var mine := _note_n
	for ch in _note.get_children():
		ch.queue_free()
	_note.modulate.a = 0.0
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
	if _entries.has(_sel):
		var e: Dictionary = _entries[_sel]
		Paper.text(col, Vector2.ZERO, e.name, 11, ink, true, w - 16)
		if e.sub != "":
			Paper.text(col, Vector2.ZERO, e.sub, 8, soft, true, w - 16)
		if _sel == "bed":
			var shelter := HomeBase.sleep_mult(tile) if _home_here() else 1.0
			if shelter > 1.0:
				Paper.text(col, Vector2.ZERO, "Rest +%d%%" % roundi((shelter - 1.0) * 100.0), 8, soft)
			if Camp.bag_here(_bag_place()):
				Paper.text(col, Vector2.ZERO, "Sleeping bag: rest +%d%%" % roundi((Camp.BAG_REST - 1.0) * 100.0), 8, soft)
			if Camp.enabled and Camp.fullness < 30.0:
				Paper.text(col, Vector2.ZERO, "Hungry: less rest", 8, Paper.RED)
		if e.why != "":
			Paper.text(col, Vector2.ZERO, e.why, 8, soft, false, w - 16)
	await get_tree().process_frame
	if mine != _note_n or not is_instance_valid(col):
		return
	paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
	_note.position = Vector2(480 - w - 10, 12)
	_note.rotation = 0.015
	_note.modulate.a = 1.0
	var tape := ColorRect.new()
	tape.color = Color(0.86, 0.82, 0.69, 0.75)
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tape.position = Vector2(w * 0.5 - 16, -5)
	tape.size = Vector2(32, 10)
	tape.rotation = -0.05
	_note.add_child(tape)


func _draw_marks() -> void:
	# the watch: now, with a red tick where you'll wake
	var c := Vector2(24, 233)
	var e := Camp.energy / 100.0 if Camp.enabled else -1.0
	var f := Camp.fullness / 100.0 if Camp.enabled else -1.0
	Gauges.watch(_marks, c, WorldClock.minutes, WorldClock.day, e, f, Gauges.SLATE if Camp.is_well_rested() else Gauges.MOSS,
		Gauges.SLATE if Camp.is_well_fed() else Gauges.RUST)
	if _sel == "bed":
		var wake_h: float = Camp.SLEEP_TIMES[WAKE[_wake]]
		var a := TAU * fmod(wake_h, 12.0) / 12.0
		var d := Vector2(sin(a), -cos(a))
		_marks.draw_line(c + d * 6.0, c + d * 11.0, Paper.RED, 1.6, true)
	var pairs := [["move", "pick"]]
	if _entries.has(_sel):
		var en: Dictionary = _entries[_sel]
		if en.act != "" and en.ok:
			pairs.append(["accept", _act_label(en.act)])
		if en.alt != "":
			pairs.append(["tackle", _act_label(en.alt)])
	pairs.append(["cancel", "close"])
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	if view:
		view.stop()
	super.close()
