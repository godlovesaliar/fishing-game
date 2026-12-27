class_name ShopMenu
extends MenuBase
## The bait shop, over the counter (ShopView). The wall is a row of bays: hard baits in
## clear boxes, jigs and plastics in bags and pouches, line, live bait, rods and reels,
## camp gear and food, and clothing once there is some. L1 / R1 goes along the bays, the
## D-pad picks, Cross takes one to the counter (or puts it back, if it's the counter
## you're pointing at). Triangle goes to the register: Cross pays, and new lures go into
## your tackle box. Square sells your fish.
##
## To sell something new, drop its .tres in data/: lures, lines, rods, reels and food find
## their own bay; GearData goes by its category (see BAYS).

## name, how the bay is fitted out (ShopView.stock)
const BAYS := [["Hard Baits", "pegs"], ["Jigs & Plastics", "pegs"], ["Line", "shelves"], ["Live Bait", "shelves"],
	["Rods & Reels", "rods"], ["Camp & Food", "shelves"], ["Tools", "shelves"], ["Clothing", "rail"]]
## Food sold off the counter, by the coffee machine (the rest of it is on the shelves).
const ON_COUNTER := [&"coffee", &"sandwich"]
const STACK_MAX := 4            # of one thing on the counter
enum { WALL, REGISTER, STOWING, TALK }

## Renting a boat at another lake's boatyard (main.gd does it: the boat, or a reload).
signal rent_requested(kind: StringName, price: int)

var shop_name := "Bruce's Baits"
var bays: Array = []            # names of the bays that have something in them
var view: ShopView
var mode := WALL
var cart := {}                  # key -> how many, in the order you took them
var _entries := {}              # key -> {res, bay, price, once, have}
var _sel := ""
var _on_counter := false
var _bay := 0
var _note: Control
var _wanted: Control            # the slip with today's wanted fish
var _note_n := 0
var _marks: Control
var _box: TackleBoxView
var _stow_n := 0
var _says := ""                 # why the last press did nothing
var _says_t := 0.0
## Talking with the shopkeeper (story mode): lines to read, then what you can say.
var _talk: Control
var _lines: Array = []          # [speaker, text, then: Callable or null]
var _spoken: Array = []         # the line last mumbled out loud
var _greeting := false          # the next thing the shopkeeper says is hello
## Whose mumble you hear at each lake (assets/audio/vo_<name>_hello/talk/bye_NN.ogg).
## Danny, Wayne, Kyle, Glenn and McMillan go here when their lakes are built.
const VOICES := {&"turner_pond": "bruce", &"agawam_mill_pond": "harry", &"long_pond": "ralph", &"onota_lake": "wayne"}
const VOICE_LEVEL := 0.8
## Everything you can say here: [label, Callable], plus the submenu it goes in, if any.
## A submenu only shows when something is in it (see _rows).
var _choices: Array = []
var _choice := 0                # which row of the open menu
var _sub := ""                  # the open submenu ("" = the first menu)
const ASK := "Ask About..."
const RENTALS := "Rentals"
const BOATS := "Boats"
const CAMPSITES := "Campsites"
const SUBMENUS := {ASK: "", RENTALS: "", BOATS: RENTALS, CAMPSITES: RENTALS}   # name -> the menu it's in


func _init() -> void:
	open_sound = "place_shop_door" if Sfx.has("place_shop_door_01") else "ui_select"


func title() -> String:
	return shop_name


func page_size() -> Vector2:
	return Vector2(480, 270)


func _layout() -> void:
	reset_size()
	size = page_size()
	position = Vector2.ZERO


func build() -> void:
	shop_name = "Bruce's Baits" if GameState.at_home() else String(Story.counter(Story.GLEN).shop)
	mode = WALL
	cart.clear()
	_on_counter = false
	_bay = 0
	_says = ""
	_box = null
	_stow_n += 1
	_stock_list()
	Story.on_shop_open()
	view = ShopView.new()
	canvas.add_child(view)
	view.setup(page_size())
	for i in bays.size():
		var style := ""
		for b in BAYS:
			if b[0] == bays[i]:
				style = b[1]
		var stuff := []
		for key in _entries:
			if _entries[key].bay == i:
				stuff.append({"key": key, "res": _entries[key].res, "tag": _tag(key), "last": _entries[key].once})
		view.stock(stuff, style)
	view.stock_counter(_entries.keys().filter(_off_counter).map(func(k): return {"key": k, "res": _entries[k].res, "tag": _tag(k)}))
	ShopPacks.bake(self)
	_note = Control.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_note)
	_wanted = Control.new()
	_wanted.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_wanted)
	_marks = Control.new()
	_marks.size = page_size()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	canvas.add_child(_marks)
	_sel = _first_in(0)
	_talk = Control.new()
	_talk.size = page_size()
	_talk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_talk)
	Sfx.loop("place_shop_loop", 0.18)
	Music.shop_enter(GameState.map_id)
	if _talks():
		_start_talk()
	_update()


# ------------------------------------------------------------ what's for sale

func _stock_list() -> void:
	_entries.clear()
	bays.clear()
	var by_bay := {}
	for l in DB.sorted_lures():
		if not l.sold:
			continue   # (crayfish: you trap your own)
		if not _carries(l.home_shop, l.id):
			continue
		var kind := ShopPacks.kind_for(l)
		var b := "Live Bait" if l.is_live_bait else ("Hard Baits" if kind in ["clam", "blister"] else "Jigs & Plastics")
		_list(by_bay, b, "lure", l, l.price, false)
	for ln in DB.by_price(DB.lines):
		if ln.needs_flag != "" and Story.active() and not Story.flag(ln.needs_flag):
			continue   # (the heavy line comes in once Bruce has told you about Bampy's snapped lines)
		_list(by_bay, "Line", "line", ln, ln.price, false)
	for r in DB.by_price(DB.rods):
		if r.sold:   # (not the princess rod)
			_list(by_bay, "Rods & Reels", "rod", r, r.price, true)
	for rl in DB.by_price(DB.reels):
		if not rl.basic:
			_list(by_bay, "Rods & Reels", "reel", rl, rl.price, true)
	for g in DB.by_price(DB.gear):
		if g.story_only and (not Story.active() or (g.needs_flag != "" and not Story.flag(g.needs_flag))):
			continue   # (the cleanup's tools: story mode, and some only once you need them)
		if not _carries(g.home_shop, g.id):
			continue
		if HomeBase.indoors() and g.id in HomeBase.LEVELS[HomeBase.INDOORS].gear:
			continue   # (the shack's up: no use for another door)
		var b: String = {"terminal": "Jigs & Plastics", "clothing": "Clothing", "tool": "Tools"}.get(g.category, "Camp & Food")
		_list(by_bay, b, "gear", g, g.price, not g.consumable and g.max_owned == 1)
	for f in DB.by_price(DB.food):
		if not f.sold:
			continue   # (a fish sandwich: you make it at camp)
		_list(by_bay, "Counter" if f.id in ON_COUNTER else "Camp & Food", "food", f, f.price, false)
	# one kind of packaging to a row: boxes above cards, boxed line above bulk spools
	for b in ["Hard Baits", "Jigs & Plastics", "Line"]:
		if by_bay.has(b):
			by_bay[b].sort_custom(func(x, y): return _rank(x) < _rank(y))
	for b in BAYS:
		if by_bay.has(b[0]):
			for e in by_bay[b[0]]:
				e.bay = bays.size()
				_entries[e.key] = e
			bays.append(b[0])
	for e in by_bay.get("Counter", []):
		e.bay = ShopView.ON_COUNTER
		_entries[e.key] = e


## A shop's own tackle (Wayne's pike and trout gear): the others order it in once you've
## bought some there. Free Fish shops carry everything.
func _carries(home: StringName, id: StringName) -> bool:
	return home == &"" or home == GameState.map_id or not Story.active() or Story.flag("bought_" + String(id))


## Sold off the counter, not the wall.
func _off_counter(key: String) -> bool:
	return _entries.has(key) and _entries[key].bay == ShopView.ON_COUNTER


func _list(by_bay: Dictionary, b: String, kind: String, res: Resource, price: int, once: bool) -> void:
	if not by_bay.has(b):
		by_bay[b] = []
	by_bay[b].append({"key": "%s:%s" % [kind, res.get("id")], "kind": kind, "res": res, "price": price, "once": once, "n": by_bay[b].size()})


func _rank(e: Dictionary) -> int:
	var res: Resource = e.res
	if res is LineData:
		return {"mono": 0, "fluorocarbon": 100, "braid": 200}.get(res.line_type, 300) + int(res.strength_lb)
	return (0 if ShopPacks.kind_for(res) in ["clam", "pouch"] else 100) + int(e.n)


func _owned(key: String) -> bool:
	var e: Dictionary = _entries[key]
	var id: StringName = e.res.get("id")
	match e.kind:
		"rod": return id in GameState.owned_rods
		"reel": return id in GameState.owned_reels
		"gear": return GameState.gear_full(id)
	return false


## What the register charges (a reel you own already goes on for nothing).
func price_of(key: String) -> int:
	return 0 if _entries[key].kind == "reel" and _owned(key) else int(_entries[key].price)


func _tag(key: String) -> String:
	return "Owned" if _owned(key) else "$%d" % int(_entries[key].price)


func total() -> int:
	var t := 0
	for key in cart:
		t += price_of(key) * int(cart[key])
	return t


## The kind of rod you'd have in hand once everything on the counter is paid for (a new
## rod comes to hand, and a reel goes on the rod in hand).
func _rod_type() -> String:
	var t: String = GameState.rod().rod_type if GameState.has_rod() else ""
	for key in cart:
		if _entries[key].kind == "rod":
			t = _entries[key].res.rod_type
	return t


## Why you can't take one ("" if you can).
func refusal(key: String) -> String:
	var e: Dictionary = _entries[key]
	var n := int(cart.get(key, 0))
	if e.kind == "reel":
		if n > 0:
			return "Only one"
		if e.res.reel_type != _rod_type():
			return "Wrong rod"
		if GameState.reel().id == e.res.id and not cart.keys().any(func(k): return _entries[k].kind == "rod"):
			return "On your rod"
	elif _owned(key):
		return "Owned"
	elif e.once and n > 0:
		return "Only one"
	if e.kind == "food":
		var eats := 0
		for k in cart:
			if _entries[k].kind == "food":
				eats += int(cart[k])
		if Camp.food_count() + eats >= Camp.food_capacity():
			return "Pack full"
	if e.kind == "gear" and not e.res.consumable and not e.once and GameState.gear_count(e.res.id) + n >= e.res.max_owned:
		return "That's all you need"
	if n >= STACK_MAX:
		return "That's all"
	if n == 0 and e.kind != "rod" and view.free_spot() < 0:
		return "Counter full"
	return ""


# ------------------------------------------------------------ input

func _process(dt: float) -> void:
	if not visible or _marks == null:
		return
	if _says_t > 0.0:
		_says_t -= dt
		if _says_t <= 0.0:
			_says = ""
			_build_note()
	_marks.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or view == null:
		return
	if mode == TALK:
		_talk_input(event)
		return
	var dir := GameInput.nav_dir(event)
	if dir != Vector2i.ZERO:
		var was := _sel
		var bay_was := _bay
		_move(dir)
		if _sel != was and _bay == bay_was:   # (go_to has its own)
			Sfx.play("ui_move_01", 0.25)
	elif event.is_action_pressed("drag_up"):
		go_to(_bay + 1)
	elif event.is_action_pressed("drag_down"):
		go_to(_bay - 1)
	elif event.is_action_pressed("ui_accept"):
		press()
	elif event.is_action_pressed("tackle"):
		if mode == WALL:
			to_register()
	elif event.is_action_pressed("interact"):
		sell_fish()
	elif event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
		match mode:
			WALL:
				if _talks():
					_start_talk(true)   # (back to the counter to talk, or leave from there)
				else:
					close()
			REGISTER: to_wall()
			STOWING: _done_stowing()
	else:
		return
	get_viewport().set_input_as_handled()


func _first_in(b: int) -> String:
	for key in _entries:
		if _entries[key].bay == b:
			return key
	return ""


## Slides the wall to another bay (round to the other end past the last).
func go_to(b: int) -> void:
	if mode != WALL:
		return
	_bay = wrapi(b, 0, bays.size())
	_on_counter = false
	_sel = _first_in(_bay)
	Sfx.play("ui_move_01", 0.25)
	_update()


func pick(key: String) -> void:
	if _entries.has(key):
		if not _off_counter(key):
			_bay = _entries[key].bay
		_sel = key
		_on_counter = false
		_update()


func _move(dir: Vector2i) -> void:
	if mode != WALL:
		return
	var goods := view.wall_keys(ShopView.ON_COUNTER)      # (left to right, at the counter's left end)
	goods.sort_custom(func(a, b): return view.place_of(a).x < view.place_of(b).x)
	if not _on_counter and _off_counter(_sel):
		var i := goods.find(_sel) + dir.x
		if dir.y < 0:
			_sel = _nearest_low(view.place_of(_sel).x)
		elif dir.x != 0 and i < goods.size():
			_sel = goods[maxi(i, 0)]
		elif (dir.x > 0 or dir.y > 0) and not cart.is_empty():
			_on_counter = true
			_sel = view.counter_keys()[0]
	elif _on_counter:
		var keys := view.counter_keys()
		var i := keys.find(_sel) + dir.x
		if dir.x < 0 and i < 0 and not goods.is_empty():      # (past your things: the coffee end)
			_on_counter = false
			_sel = goods[-1]
		elif dir.x != 0:
			_sel = keys[clampi(i, 0, keys.size() - 1)]
		elif dir.y < 0:
			_on_counter = false
			_sel = _nearest_low(view.wall_x(view.counter_x(_sel)))
	else:
		# the nearest thing that way, counting distance off to the side double
		var from := view.place_of(_sel)
		var best := ""
		var best_d := INF
		for key in view.wall_keys(_bay):
			var d: Vector2 = (view.place_of(key) - from) * Vector2(1, -1)
			var ahead := d.dot(Vector2(dir))
			var off := absf(d.dot(Vector2(dir).orthogonal()))
			if ahead < 0.04 or off > ahead * 2.5:
				continue
			if ahead + off * 2.0 < best_d:
				best_d = ahead + off * 2.0
				best = key
		if best != "":
			_sel = best
		elif dir.x != 0:
			var y := from.y          # off the end of the wall: on to the next bay
			go_to(_bay + dir.x)
			var edge := view.wall_keys(_bay)
			edge.sort_custom(func(a, b): return view.place_of(a).x * dir.x + absf(view.place_of(a).y - y) * 3.0 < view.place_of(b).x * dir.x + absf(view.place_of(b).y - y) * 3.0)
			_sel = edge[0]
		elif dir.y > 0:           # down onto the counter: your things, or what's sold off it
			var spots := goods.map(func(k): return [k, view.place_of(k).x, false])
			if not cart.is_empty():
				spots.append_array(view.counter_keys().map(func(k): return [k, view.wall_x(view.counter_x(k)), true]))
			spots.sort_custom(func(a, b): return absf(a[1] - from.x) < absf(b[1] - from.x))
			if not spots.is_empty():
				_sel = spots[0][0]
				_on_counter = spots[0][2]
	_update()


func _nearest_low(x: float) -> String:
	var best := ""
	for key in view.wall_keys(_bay):
		var p := view.place_of(key)
		if best == "" or absf(p.x - x) + p.y * 2.0 < absf(view.place_of(best).x - x) + view.place_of(best).y * 2.0:
			best = key
	return best


func press() -> void:
	match mode:
		WALL:
			if _on_counter:
				put_back(_sel)
			else:
				take(_sel)
		REGISTER:
			pay()
		STOWING:
			_done_stowing()


func _say(s: String) -> void:
	_says = s
	_says_t = 1.6


# ------------------------------------------------------------ the counter

func _count_tag(key: String) -> String:
	var n := int(cart.get(key, 0))
	return "$%d" % price_of(key) if n <= 1 else "%d x $%d" % [n, price_of(key)]


func take(key: String) -> void:
	var why := refusal(key)
	if why != "":
		_say(why)
		Sfx.play("ui_deny_01", 0.35)
	else:
		cart[key] = int(cart.get(key, 0)) + 1
		view.take(key, cart[key], _count_tag(key))
		Sfx.play("ui_select_01", 0.35)
	_update()


func put_back(key: String) -> void:
	if not cart.has(key):
		return
	cart[key] = int(cart[key]) - 1
	var n := int(cart[key])
	if n <= 0:
		cart.erase(key)
	view.put_back(key, n, _count_tag(key) if n > 0 else "")
	Sfx.play("ui_back_01", 0.35)
	_drop_misfits()
	if not cart.has(_sel):
		var left := view.counter_keys()
		if left.is_empty():
			_on_counter = false
			_sel = key
			if not _off_counter(key):
				_bay = _entries[key].bay
		else:
			_sel = left[0]
	_update()


## A reel that only fitted a rod you've just put back goes back too.
func _drop_misfits() -> void:
	var t: String = GameState.rod().rod_type if GameState.has_rod() else ""
	for key in cart.keys():
		if _entries[key].kind == "rod":
			t = _entries[key].res.rod_type
		elif _entries[key].kind == "reel" and _entries[key].res.reel_type != t:
			cart.erase(key)
			view.put_back(key, 0, "")


func sell_fish() -> void:
	if mode == STOWING or GameState.creel.is_empty():
		return
	view.show_fish(GameState.creel.map(func(c): return DB.species.get(StringName(c.species))).filter(func(s): return s != null))
	GameState.sell_creel()
	Story.on_sold_fish()
	Sfx.play("ui_sell_01" if Sfx.has("ui_sell_01") else "splash_lure_small_01", 0.4 if Sfx.has("ui_sell_01") else 0.25)
	_update()


# ------------------------------------------------------------ the register

func to_register() -> void:
	if cart.is_empty():
		_say("Counter's empty")
		Sfx.play("ui_deny_01", 0.35)
		_update()
		return
	mode = REGISTER
	_on_counter = false
	Sfx.play("ui_select_01", 0.35)
	_update()


func to_wall() -> void:
	if mode == REGISTER:
		Sfx.play("ui_back_01", 0.35)
	mode = WALL
	view.shut_till()
	_update()


func pay() -> void:
	if total() > GameState.cash:
		_say("Short $%d" % (total() - GameState.cash))
		Sfx.play("ui_deny_01", 0.35)
		_update()
		return
	var before := {}
	for l in DB.lures.values():
		before[l.id] = GameState.lure_count(l.id)
	for key in cart.keys():
		for i in int(cart[key]):
			_buy(_entries[key])
	cart.clear()
	view.ring_up()
	for key in _entries:
		view.retag(key, _tag(key))
	Sfx.play("shop_register_01", 0.5)
	var fresh: Array = DB.sorted_lures().filter(func(l): return GameState.lure_count(l.id) > int(before[l.id]))
	mode = STOWING
	_stow_n += 1
	var mine := _stow_n
	_update()
	await get_tree().create_timer(1.1).timeout
	if mine != _stow_n or not visible:
		return
	if fresh.is_empty():
		_done_stowing()
	else:
		_stow(fresh, before, mine)


func _buy(e: Dictionary) -> void:
	var id: StringName = e.res.get("id")
	var home = e.res.get("home_shop")
	if home != null and home != &"" and Story.active():
		Story.set_flag("bought_" + String(id))
	match e.kind:
		"lure":
			if GameState.spend(e.price):
				GameState.add_tackle(id, e.res.pack_count)
				if e.res.is_live_bait:
					Story.on_live_bait()
		"line": GameState.spool_line(id)
		"rod": GameState.buy_rod(id)
		"reel": GameState.buy_reel(id)
		"gear": GameState.buy_gear(id)
		"food":
			if Camp.food_count() < Camp.food_capacity() and GameState.spend(e.price):
				Camp.add_food(id)


## Your tackle box opens over the counter and what you bought drops into its places.
func _stow(fresh: Array, before: Dictionary, mine: int) -> void:
	_box = TackleBoxView.new()
	_box.setup(page_size())
	_box.modulate.a = 0.0
	canvas.add_child(_box)
	canvas.move_child(_box, view.get_index() + 1)
	var dim := create_tween().set_parallel()
	dim.tween_property(_box, "modulate:a", 1.0, 0.25)
	dim.tween_property(view, "modulate", Color(0.42, 0.40, 0.37), 0.25)
	var spots := TackleMenu.spots_for(DB.sorted_lures().filter(func(l): return GameState.lure_count(l.id) > 0))
	var late := []
	for s in spots:
		if spots[s] in fresh and int(before[spots[s].id]) == 0:
			late.append(s)
		else:
			_box.place(s, spots[s])
	ShopPacks.bake(self)
	_box.target = 2.0 if spots.keys().any(func(s): return spots[s] in fresh and (s.x < 0 or s.x in [TackleBoxView.FAR_LOWER, TackleBoxView.NEAR_LOWER])) else 1.0
	await get_tree().create_timer(0.9 if _box.target < 1.5 else 1.4).timeout
	for s in late:
		if mine != _stow_n or not is_instance_valid(_box):
			return
		_box.place(s, spots[s], true)
		ShopPacks.bake(self)
		Sfx.play("rod_bail_close_01", 0.3)
		await get_tree().create_timer(0.22).timeout


func _done_stowing() -> void:
	_stow_n += 1
	if _box:
		_box.queue_free()
		_box = null
	view.modulate = Color.WHITE
	_sel = _first_in(_bay)
	to_wall()


# ------------------------------------------------------------ the note

func _update() -> void:
	_build_talk()
	view.bay = _bay
	view.selected = _sel
	view.on_counter = _on_counter
	view.paying = mode != WALL
	view.set_total("$%d" % total() if not cart.is_empty() else "")
	_build_note()
	_build_wanted()


func _specs(res: Resource) -> String:
	if res is LureData:
		return "%s, %s" % [String(res.depth_zone).capitalize(), ShopLabel.weight_text(res.weight_oz)] if not res.is_live_bait else ""
	if res is LineData:
		return "Visibility %d%%, stretch %d%%" % [int(res.visibility * 100), int(res.stretch * 100)]
	if res is RodData:
		return "%s, %.2f-%.2f oz\nPower %d%%, feel %d%%" % [String(res.rod_type).capitalize(), res.lure_weight_min_oz, res.lure_weight_max_oz, int(res.power * 100), int(res.sensitivity * 100)]
	if res is ReelData:
		return "%s, speed x%.2f\nDrag %d%%" % [String(res.reel_type).capitalize(), res.retrieve_mult, int(res.drag_quality * 100)]
	if res is GearData and res.id == &"coffee_grounds":
		return "Makes %d cups at your fire" % res.pack_count
	if res is FoodData and res.fullness < 0.0:
		return "Energy +%d, hunger +%d\nMeals %d / %d" % [int(res.energy), int(-res.fullness), Camp.food_count(), Camp.food_capacity()]
	if res is FoodData:
		return "Fills %d%%, energy +%d\nMeals %d / %d" % [int(res.fullness), int(res.energy), Camp.food_count(), Camp.food_capacity()]
	return ""


func _have(e: Dictionary) -> int:
	var id: StringName = e.res.get("id")
	match e.kind:
		"lure": return GameState.lure_count(id)
		"food": return int(Camp.food.get(id, 0))
		"gear": return int(GameState.gear.get(id, 0)) if not e.once else 0
	return 0


## "A .......... B" across the note.
func _pair(col: Control, a: String, b: String, px: int, color: Color, bold := true, w := 112.0) -> void:
	var row := Control.new()
	row.custom_minimum_size = Vector2(w, px + 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	var l := Paper.text(row, Vector2.ZERO, a, px, color, bold)
	l.clip_text = true
	l.size.x = w - 26
	var r := Paper.text(row, Vector2.ZERO, b, px, color, bold)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r.size.x = w


## Today's wanted fish (Bounty), on a slip pinned up at the top right (clear of the
## open bay) while you look around
## or talk.
func _build_wanted() -> void:
	for ch in _wanted.get_children():
		ch.queue_free()
	var sp := Bounty.fish()
	if sp == null or mode == REGISTER or mode == STOWING:
		return
	var w := 104.0
	var paper := Paper.panel(_wanted, Rect2(480 - w - 8, 6, w, 43), Paper.box(Color("ddd3b8"), Color(0, 0, 0, 0), 0, 1, true))
	paper.rotation = -0.015
	Paper.text(paper, Vector2(8, 4), "Wanted today", 7, Color("4f463a"), true)
	Paper.text(paper, Vector2(8, 14), sp.display_name, 10, Gauges.DARK, true)
	var done := Bounty.sold() >= Bounty.LIMIT
	Paper.text(paper, Vector2(8, 28), "All %d sold" % Bounty.LIMIT if done
		else "+$%d each   %d of %d sold" % [Bounty.extra(sp), Bounty.sold(), Bounty.LIMIT], 7, Color("4f463a"), true)
	Paper.print_type(_wanted, UiTheme.slab_font(), UiTheme.slab_font(true))


func _build_note() -> void:
	_note_n += 1
	var mine := _note_n
	for ch in _note.get_children():
		ch.queue_free()
	_note.modulate.a = 0.0   # (until it's been measured)
	if mode == STOWING or mode == TALK:
		return
	var w := 128.0
	var till := mode == REGISTER
	var paper := Paper.panel(_note, Rect2(0, 0, w, 10), Paper.box(Color("ddd3b8") if till else Gauges.KRAFT, Color(0, 0, 0, 0), 0, 1, true))
	var col := VBoxContainer.new()
	col.position = Vector2(8, 7)
	col.custom_minimum_size = Vector2(w - 16, 0)
	col.add_theme_constant_override("separation", 1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_child(col)
	var ink := Gauges.DARK
	var soft := Color("4f463a")
	if till:
		Paper.text(col, Vector2.ZERO, shop_name, 9, ink, true, w - 16)
		for key in cart:
			var n := int(cart[key])
			_pair(col, _entries[key].res.display_name + (" x%d" % n if n > 1 else ""), "$%d" % (price_of(key) * n), 8, soft, false)
		_pair(col, "Total", "$%d" % total(), 10, ink)
		_pair(col, "Cash", "$%d" % GameState.cash, 8, soft)
	elif _entries.has(_sel):
		var e: Dictionary = _entries[_sel]
		Paper.text(col, Vector2.ZERO, e.res.display_name, 11, ink, true, w - 16)
		var by := ShopBrands.name_of(e.res)
		if by != "":
			Paper.text(col, Vector2.ZERO, by, 7, soft, false, w - 16)
		var pack = e.res.get("pack_count")
		_pair(col, "Pack of %d" % pack if pack != null and int(pack) > 1 and e.res.id != &"coffee_grounds" else "", _tag(_sel), 10, ink)
		var sp := _specs(e.res)
		if sp != "":
			Paper.text(col, Vector2.ZERO, sp, 7, soft, true, w - 16)
		var desc: String = e.res.get("description") if e.res.get("description") != null else ""
		if desc != "":
			Paper.text(col, Vector2.ZERO, desc, 7, soft, false, w - 16)
		if _have(e) > 0:
			Paper.text(col, Vector2.ZERO, "Have %d" % _have(e), 8, soft, true)
		_pair(col, "Cash $%d" % GameState.cash, "", 8, ink)
		if not cart.is_empty():
			_pair(col, "Counter $%d" % total(), "", 8, ink if total() <= GameState.cash else Paper.RED)
	if _says != "":
		Paper.text(col, Vector2.ZERO, _says, 10, Paper.RED, true, w - 16)
	Paper.print_type(_note, UiTheme.slab_font(), UiTheme.slab_font(true))   # (printed, not handwritten)
	await get_tree().process_frame
	if mine != _note_n or not is_instance_valid(col):
		return
	paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
	if till:
		_note.position = Vector2(12, 10)
		_note.rotation = -0.012
	else:
		_note.position = Vector2(480 - w - 8, 246 - paper.size.y)
		_note.rotation = 0.012
	_note.modulate.a = 1.0


func _draw_marks() -> void:
	var pairs := []
	match mode:
		WALL:
			pairs = [["drag_down", ""], ["drag_up", bays[_bay]], ["accept", "put back" if _on_counter else "take"]]
			if not cart.is_empty():
				pairs.append(["tackle", "register"])
			if not GameState.creel.is_empty():
				pairs.append(["interact", "sell fish $%d" % GameState.creel_value()])
			pairs.append(["cancel", "leave"])
		REGISTER:
			pairs = [["accept", "pay $%d" % total()]]
			if not GameState.creel.is_empty():
				pairs.append(["interact", "sell fish $%d" % GameState.creel_value()])
			pairs.append(["cancel", "back"])
		STOWING:
			pairs = [["accept", "done"]] if _box else []
		TALK:
			pairs = [["accept", "next" if not _lines.is_empty() else "say"]]
			if _lines.is_empty():
				pairs.append(["cancel", "leave" if _sub == "" else "back"])
	if pairs.is_empty():
		return
	var w := Gauges.prompt_row_width(pairs)
	Gauges.prompt_row(_marks, Vector2(240.0 - w * 0.5, 261.0), pairs)


func close() -> void:
	Music.shop_leave()
	Sfx.loop("place_shop_loop", 0.0)
	_stow_n += 1
	if view:
		view.stop()
	super.close()


# ------------------------------------------------------------ talk (story mode)

## Over the counter with the shopkeeper. The first time, he sees you've got no rod and
## gives you his granddaughter's old one. After that: look around, ask him things, leave.
## Over the counter: Bruce in story mode; away from Turner, that lake's bait shop (Glen
## Charlie Baits at the 'Gwam), in any mode, since that's where you rent a pup tent.
func _talks() -> bool:
	return Story.talks and (Story.active() or not GameState.at_home())


func _start_talk(returning := false) -> void:
	mode = TALK
	_sub = ""
	_choice = 0
	_lines.clear()
	_greeting = not returning
	var S: Dictionary = Story.SHOP
	if not GameState.at_home():
		if not returning:
			_lines = [[Story.counter(Story.GLEN).keeper, Story.counter(Story.GLEN).hello, null]]
		if Story.active() and GameState.map_id == &"agawam_mill_pond":
			Story.set_flag("met_harry")   # (now Bruce can be asked about him)
		_make_choices()
		_update()
		return
	if not Story.met_keeper and not GameState.has_rod():
		_lines = [[S.keeper, S.first_hello, null], [S.keeper, S.no_rod, null],
			[S.keeper, S.gift, func(): Story.on_rod_gift()], [S.keeper, S.gift_after, null]]
	elif not returning:
		_lines = [[S.keeper, S.hello, null]]
	_make_choices()
	_update()


func _make_choices() -> void:
	var S: Dictionary = Story.SHOP
	if not GameState.at_home():
		_glen_choices()
		return
	_choices = [["Browse the Shop", func(): _end_talk()]]
	_choices.append(["Ask about the shop", func(): _say_lines([[S.you, S.shop_ask, null], [S.keeper, S.shop_reply, null]]), ASK])
	if Story.goal_open("ask_water") or Story.goal_done("ask_water"):
		var wt := Story.water_talk()
		_choices.append(["Ask about the water", func(): _say_lines([[S.you, wt[0], null], [S.keeper, wt[1], func(): Story.on_asked_water()]]), ASK])
	if Story.swap_turn() == "bruce":
		var first := Story.harry_swap == 0
		_choices.append([S.harry_choice if first else S.harry_more, func():
			var said := [[S.keeper, Story.swap_line(), func(): Story.on_swap_told()]]
			if first:
				said.push_front([S.you, S.harry_ask, null])
			_say_lines(said), ASK])
	elif Story.active() and Story.swap_done():
		_choices.append([S.harry_choice, func(): _say_lines([[S.keeper, S.harry_done, null]]), ASK])
	if Story.old_finds_value() > 0:
		_choices.append(["Sell old finds ($%d)" % Story.old_finds_value(), func(): _say_lines([[S.keeper, S.sell_finds, func(): Story.sell_old_finds()]])])
	if Story.found.has("hoax_proof") and Story.goal_open("hoax"):
		_choices.append(["Show the proof", func(): _say_lines([[S.you, S.proof_show, null], [S.keeper, S.proof_reply, func(): Story.on_showed_proof()]])])
	var rung := Story.bampy_next()
	if rung != "":
		_choices.append([S.bampy_ask, func(): _say_lines([[S.keeper, S[rung], func(): Story.tell_bampy(rung)]] if Story.lead_free()
			else [[S.keeper, S.bampy_none, null]]), ASK])
	if Story.jon_boat_ready():
		_choices.append([S.jon_choice, func():
			if Story.jon_boat_jammed():
				_say_lines([[S.you, S.jon_ask, null], [S.keeper, S.jon_jammed, null]])
			else:
				_ask_lead([[S.you, S.jon_ask, null], [S.keeper, S.jon_reply, null],
					[S.unlocked, DB.maps[&"agawam_mill_pond"].display_name, func(): Story.on_asked_jon_boat()]]), ASK])
	if Story.truck_ask_ready():
		_choices.append([S.truck_choice, func(): _say_lines([[S.you, S.truck_ask, null],
			[S.keeper, S.truck_reply_seen if Story.flag("saw_truck") else S.truck_reply, func(): Story.on_asked_truck()]]), ASK])
	if Story.joe_ready():
		_choices.append(["%s ($%d)" % [S.joe_choice, Story.JOE_PRICE], func():
			if GameState.cash < Story.JOE_PRICE:
				_say_lines([[S.you, S.joe_ask, null], [S.keeper, S.joe_broke, null]])
			else:
				_say_lines([[S.you, S.joe_ask, null], [S.keeper, S.joe_reply, func(): Story.pay_joe()]])])
	elif Story.truck == "towed":
		_choices.append(["Ask about the truck", func(): _say_lines([[S.keeper, S.joe_waiting, null]]), ASK])
	if Story.trailer_ask_ready():
		_choices.append([S.trailer_choice, func(): _say_lines([[S.you, S.trailer_ask, null], [S.keeper, S.trailer_reply, func(): Story.on_asked_trailer()]]), ASK])
	if Story.weld_ready():
		_choices.append(["%s ($%d)" % [S.weld_choice, Story.WELD_PRICE], func():
			if GameState.cash < Story.WELD_PRICE:
				_say_lines([[S.you, S.weld_ask, null], [S.keeper, S.weld_broke, null]])
			else:
				_say_lines([[S.you, S.weld_ask, null], [S.keeper, S.weld_reply, func(): Story.pay_weld()]])])
	elif Story.trailer == "welding":
		_choices.append(["Ask about the trailer", func(): _say_lines([[S.keeper, S.weld_waiting, null]]), ASK])
	if Story.axe_ask_ready():
		_choices.append([S.axe_choice, func(): _ask_lead([[S.you, S.axe_ask, null], [S.keeper, S.axe_reply, func(): Story.on_asked_axe()]]), ASK])
	if Story.boat_ask_ready():
		_choices.append(["Ask about a boat", func(): _ask_lead([[S.you, S.boat_ask, null], [S.keeper, S.boat_reply, func(): Story.on_asked_boat()]], Story.rumors.has("canoe")), ASK])
	if not GameState.creel.is_empty():
		_choices.append(["Sell fish ($%d)" % GameState.creel_value(), func(): sell_fish(); _make_choices(); _update()])
	_choices.append(["Leave", func(): _say_lines([[S.keeper, S.bye, func(): close()]])])
	_settle()


## Glen Charlie Baits' counter (Harry, in the boathouse): look at the wall, rent a boat for
## the day, rent a pup tent for the night, sell fish, leave.
func _glen_choices() -> void:
	var G: Dictionary = Story.counter(Story.GLEN)
	var Y: Dictionary = Story.counter(Story.YARD)
	var T: Dictionary = Story.counter(Story.TOW)
	_choices = [["Browse the Shop", func(): _end_talk()]]
	if Story.fine_here() > 0:
		_choices.append(["%s ($%d)" % [T.fine_choice, Story.fine_here()], func():
			if GameState.cash < Story.fine_here():
				_say_lines([[G.keeper, T.fine_broke, null]])
			else:
				_say_lines([[G.keeper, T.fine_paid, func():
					Story.pay_fine()
					GameState.save_game()]])])
	var A: Dictionary = Story.counter(Story.BASS)
	if Story.bass_for_sale() and Story.at_gwam() and Story.flag("longpond_unlocked"):
		_choices.append(["%s ($%d%s)" % [A.buy_choice, Story.bass_price(), " and your jon boat" if Story.jon != "" else ""], func():
			if not Story.can_buy_bass():
				_say_lines([[G.keeper, A.buy_trailer, null]])
			elif GameState.cash < Story.bass_price():
				_say_lines([[G.keeper, A.buy_broke, null]])
			else:
				_say_lines([[G.keeper, A.buy, func():
					Story.buy_bass()
					GameState.save_game()]])])
	if Story.active() and Story.prop != "":
		_choices.append(["%s ($%d)" % [A.prop_choice, Story.PROP_PRICE], func():
			if not Story.boat_at_shop():
				_say_lines([[G.keeper, A.prop_bring, null]])
			elif GameState.cash < Story.PROP_PRICE:
				_say_lines([[G.keeper, A.prop_broke, null]])
			else:
				_say_lines([[G.keeper, A.prop, func():
					Story.fix_prop()
					GameState.save_game()]])])
	if Story.active() and Story.trailer == "ready" and Story.jon == "":
		_choices.append(["%s ($%d)" % [T.buy_choice, Story.JON_PRICE], func():
			if not (Story.trailer_here() and Story.towing()):
				_say_lines([[G.keeper, T.buy_trailer, null]])
			elif GameState.cash < Story.JON_PRICE:
				_say_lines([[G.keeper, T.buy_broke, null]])
			else:
				_say_lines([[G.keeper, T.buy, func():
					Story.buy_jon()
					GameState.save_game()]])])
	for kind in ([] if Story.lake_ice(GameState.map_id) else [&"jon", &"canoe"]):   # (nothing to rent on a frozen lake)
		var price: int = Story.RENT_PRICE[kind]
		var label := "Jon boat ($%d)" % price if kind == &"jon" else "Canoe ($%d)" % price
		var k: StringName = kind
		_choices.append([label, func():
			if Story.fine_here() > 0:
				_say_lines([[G.keeper, T.fine_block, null]])
			elif GameState.has_rental() and GameState.rental == k:
				_say_lines([[G.keeper, Y.rented, null]])
			elif GameState.cash < price:
				_say_lines([[G.keeper, G.broke, null]])
			else:
				_say_lines([[G.keeper, Y.rent_jon if k == &"jon" else Y.rent_canoe, func():
					close()
					rent_requested.emit(k, price)]]), BOATS])
	if Camp.pup_rented():
		_choices.append(["Pup tent (you've got one)", func(): _say_lines([[G.keeper, G.pup_have, null]]), CAMPSITES])
	else:
		_choices.append(["Pup tent for the night ($%d)" % Camp.PUP_PRICE, func():
			if Camp.rent_pup():
				GameState.save_game()
				_say_lines([[G.keeper, G.pup_rent, func(): _make_choices(); _update()]])
			else:
				_say_lines([[G.keeper, G.broke, null]]), CAMPSITES])
	if Story.long_pond_ready():
		_choices.append([G.lp_choice, func(): _say_lines([[G.you, G.lp_ask, null], [G.keeper, G.lp_reply, null],
			[Story.SHOP.unlocked, DB.maps[Story.LONG_POND].display_name, func(): Story.on_asked_long_pond()]]), ASK])
	if Story.onota_ready():
		_choices.append([G.pike_choice, func(): _say_lines([[G.you, G.pike_ask, null], [G.keeper, G.pike_reply, null],
			[Story.SHOP.unlocked, DB.maps[Story.ONOTA].display_name, func():
				Story.on_asked_onota()
				GameState.save_game()]]), ASK])
	if Story.at_gwam() and Story.swap_turn() == "harry":
		var first := Story.harry_swap == 1
		_choices.append([G.bruce_choice if first else G.bruce_more, func():
			_say_lines([[G.you, G.bruce_ask, null], [G.keeper, Story.swap_line(), func(): Story.on_swap_told()]]), ASK if first else ""])
	elif Story.at_gwam() and Story.swap_done():
		_choices.append([G.bruce_choice, func(): _say_lines([[G.keeper, G.bruce_done, null]]), ASK])
	# the herring run: ask about the choked ladder once you've seen it, then the Grindle
	if Story.ladder_ask_ready():
		_choices.append([G.ladder_choice, func(): _say_lines([[G.you, G.ladder_ask, null], [G.keeper, G.ladder_reply, func(): Story.on_asked_ladder()]]), ASK])
	elif Story.at_gwam() and Story.goal_open("herring"):
		_choices.append([G.ladder_choice, func(): _say_lines([[G.keeper, G.ladder_open, null]]), ASK])
	var rung := Story.grindle_next() if Story.at_gwam() else ""
	if rung != "":
		var said := [[G.keeper, G[rung], func(): Story.tell_grindle(rung)]]
		if rung == "grindle1":
			said.push_front([G.keeper, G.ladder_thanks, null])   # (thanks for the ladder, then the story)
		_choices.append([G.news_choice, func(): _say_lines(said), ASK])
	# Long Pond's survey: Ralph gives it, points you at spots, and pays for the finished chart
	if Story.survey_ask_ready():
		_choices.append([G.survey_choice, func():
			var talk := [[G.you, G.survey_ask, null], [G.keeper, G.survey_reply, null]]
			if Story.fine_here() > 0:
				talk.append([G.keeper, G.survey_ticket, null])
			talk[-1][2] = func(): Story.on_asked_survey(); GameState.save_game()
			_say_lines(talk), ASK])
	elif Story.survey_ready() and GameState.map_id == Story.LONG_POND:
		_choices.append([G.survey_show, func(): _say_lines([[G.keeper, G.survey_done, func():
			Story.on_survey_shown()
			GameState.save_game()]])])
	elif Story.goal_open("survey") and GameState.map_id == Story.LONG_POND:
		_choices.append([G.survey_more, func(): _say_lines([[G.keeper, G[Story.survey_hint()], null]]), ASK])
	var milton := Story.milton_next()
	if milton != "":
		_choices.append([G.news_choice, func(): _say_lines([[G.keeper, G[milton], func(): Story.tell_milton(milton)]]), ASK])
	# Onota's drawdown: Wayne on the old road, then the big pike
	if Story.road_ask_ready():
		_choices.append([G.road_choice, func(): _say_lines([[G.you, G.road_ask, null], [G.keeper, G.road_reply, func():
			Story.on_asked_road()
			GameState.save_game()]]), ASK])
	elif Story.road_tell_ready():
		_choices.append([G.road_show, func(): _say_lines([[G.keeper, G.road_done, func():
			Story.on_road_told()
			GameState.save_game()]])])
	elif Story.at_onota() and Story.goal_open("drawdown"):
		_choices.append([G.road_choice, func(): _say_lines([[G.keeper, G.road_open, null]]), ASK])
	var pike := Story.pike_next()
	if pike != "":
		_choices.append([G.news_choice, func(): _say_lines([[G.keeper, G[pike], func(): Story.tell_pike(pike)]]), ASK])
	if not GameState.creel.is_empty():
		_choices.append(["Sell fish ($%d)" % GameState.creel_value(), func(): sell_fish(); _make_choices(); _update()])
	_choices.append(["Leave", func(): _say_lines([[G.keeper, G.bye, func(): close()]])])
	_settle()


## Keeps the cursor on a row, and backs out of a submenu that has just run out of things.
func _settle() -> void:
	while _sub != "" and not _has_any(_sub):
		_leave_sub()
	_choice = clampi(_choice, 0, _rows().size() - 1)


func _sub_of(c: Array) -> String:
	return c[2] if c.size() > 2 else ""


func _has_any(sub: String) -> bool:
	return _choices.any(func(c): return _sub_of(c) == sub) or SUBMENUS.keys().any(func(s): return SUBMENUS[s] == sub and _has_any(s))


## The rows of the open menu, [label, Callable]: its submenus go right under "Browse the
## Shop", then its own choices.
func _rows() -> Array:
	var rows := _choices.filter(func(c): return _sub_of(c) == _sub)
	var at := 1 if _sub == "" else 0
	for s in SUBMENUS:
		if SUBMENUS[s] == _sub and _has_any(s):
			rows.insert(at, [s, func(): _open_sub(s)])
			at += 1
	if _sub != "":
		rows.append(["Back", _leave_sub])
	return rows


## Under "Ask About...", "Ask about the truck" is just "The truck".
func _row_text(label: String) -> String:
	if _sub != ASK:
		return label
	var s := label.trim_prefix("Ask about ").trim_prefix("Ask ")
	return s.left(1).to_upper() + s.substr(1)


func _open_sub(sub: String) -> void:
	_sub = sub
	_choice = 0


## Up a menu, with the cursor on the one you were in.
func _leave_sub() -> void:
	var was := _sub
	_sub = SUBMENUS[_sub]
	_choice = maxi(_rows().map(func(r): return r[0]).find(was), 0)


## Asking Bruce for a big lead: one a day (Story.lead_free), else your question and "tomorrow".
func _ask_lead(lines: Array, had := false) -> void:
	_say_lines(lines if had or Story.lead_free() else [lines[0], [Story.SHOP.keeper, Story.SHOP.lead_wait, null]])


func _say_lines(lines: Array) -> void:
	_lines = lines
	_update()


func _end_talk() -> void:
	mode = WALL
	_lines.clear()
	_update()


func _talk_input(event: InputEvent) -> void:
	var dir := GameInput.nav_dir(event)
	if event.is_action_pressed("ui_accept"):
		if not _lines.is_empty():
			var line: Array = _lines.pop_front()
			Sfx.play("ui_select_01", 0.2)
			if line[2] is Callable:
				(line[2] as Callable).call()
				if not visible:
					get_viewport().set_input_as_handled()
					return
			_make_choices()
		elif not _choices.is_empty():
			Sfx.play("ui_select_01", 0.35)
			(_rows()[_choice][1] as Callable).call()
		_update()
	elif dir.y != 0 and _lines.is_empty():
		_choice = wrapi(_choice + dir.y, 0, _rows().size())
		Sfx.play("ui_move_01", 0.25)
		_update()
	elif event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
		if _lines.is_empty() and _sub != "":
			_leave_sub()
			Sfx.play("ui_back_01", 0.35)
			_update()
		elif _lines.is_empty():
			close()
		else:
			# skip ahead (anything a line does still happens)
			for line in _lines:
				if line[2] is Callable:
					(line[2] as Callable).call()
			_lines.clear()
			if visible:
				_make_choices()
				_update()
	else:
		return
	get_viewport().set_input_as_handled()


## The shopkeeper mumbles along with each new line of theirs; your own lines are silent.
func _mumble() -> void:
	if _lines.is_empty():
		_spoken = []
		return
	var line: Array = _lines[0]
	if is_same(line, _spoken):
		return
	_spoken = line
	var S: Dictionary = Story.SHOP if GameState.at_home() else Story.counter(Story.GLEN)
	if String(line[0]) != String(S.keeper) or not VOICES.has(GameState.map_id):
		Sfx.hush()
		return
	var kind := "talk"
	if _greeting:
		kind = "hello"
	elif String(line[1]) == String(S.bye):
		kind = "bye"
	_greeting = false
	Sfx.speak("vo_%s_%s" % [VOICES[GameState.map_id], kind], VOICE_LEVEL)


## The shopkeeper's words on a slip of paper, top left, and what you can say under them.
func _build_talk() -> void:
	if _talk == null:
		return
	for ch in _talk.get_children():
		ch.queue_free()
	if mode != TALK:
		return
	_mumble()
	var w := 214.0
	var col := VBoxContainer.new()
	col.position = Vector2(18, 16)
	col.custom_minimum_size = Vector2(w - 16, 0)
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var paper := Paper.panel(_talk, Rect2(10, 10, w, 40), Paper.box(Paper.PAPER, Color("b9ad8f"), 1, 2, true))
	paper.rotation = -0.01
	_talk.add_child(col)
	if not _lines.is_empty():
		var line: Array = _lines[0]
		Paper.text(col, Vector2.ZERO, String(line[0]), 8, Paper.RED, true)
		Paper.text(col, Vector2.ZERO, String(line[1]), 9, Paper.INK, false, w - 16)
	else:
		if _sub != "":
			Paper.text(col, Vector2.ZERO, _sub, 8, Paper.RED, true)
		var rows := _rows()
		for i in rows.size():
			var on := i == _choice
			Paper.text(col, Vector2.ZERO, ("> " if on else "   ") + _row_text(rows[i][0]), 9, Paper.INK if on else Paper.INK_SOFT, on)
	await get_tree().process_frame
	if is_instance_valid(col) and is_instance_valid(paper):
		paper.size = Vector2(w, col.get_combined_minimum_size().y + 14)
