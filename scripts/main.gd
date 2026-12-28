extends Node
## Wires the two views together: overworld -> cast -> underwater -> result.

enum Mode { OVERWORLD, UNDERWATER, MENU, INSIDE }

var mode: Mode = Mode.OVERWORLD
var map_data: MapData
var overworld: Overworld
var underwater: UnderwaterView
var hud: Hud
var ui_root: Control
var shop: ShopMenu
var tackle: TackleMenu
var pack_menu: PackMenu
var fish_log: JournalMenu   # (the journal: its Fish log tab; one book)
var journal: JournalMenu
var opening: Opening
var catch_popup: CatchPopup
var help: HelpMenu
var map_menu: MapMenu
var bus_menu: BusMenu
var herring_count: HerringCount
var lakehouse: LakehouseMenu
var yard_menu: YardMenu
var angler_talk: AnglerTalk
var truck_menu: TruckMenu
var drive_menu: DriveMenu
var truck: Truck          # the truck on the map you can drive (story mode, when it's on this lake)
var _no_road_t := 0.0     # (the "nothing that way" note, not every frame)
## What the paper map remembers: where you've been, your pins and pencil.
var explore: ExploreMap
var _menu_return: Mode = Mode.OVERWORLD
## The main menu, while it's up (over the pond, with the camera drifting).
var title: TitleScreen
var _loaded := false
var _grace := 0.0
var _bite_from := -1   # when Cross went down beside something heavy (msec; _bite_button)

# Isometric 3D prototype: the same simulation drawn as a 3D scene.
const LOOK_NAMES := ["Plain 3D", "Painterly", "Soft pixel", "Hybrid"]
const LOOK_ORDER := [1, 3, 0]   # the Look key cycles Painterly -> Hybrid -> Plain 3D (Soft pixel left out)
const LOOK_HYBRID := 3
## Hybrid look tuning (post_look.gdshader mode 3). Zoom 0 = all the way in, 1 = all the way out.
const HYBRID_BRUSH := Vector2(1.6, 0.7)    # brush step in screen pixels, zoomed in -> out
const HYBRID_PAINT := Vector2(1.0, 0.3)    # how much of the brush shows, zoomed in -> out
const HYBRID_HAZE := Vector2(0.03, 0.14)   # haze toward the far side, zoomed in -> out
const HYBRID_FISHING_ZOOM := 0.25          # the fishing view counts as fairly close in
const HYBRID_SHADOW_BLUR := 3.0            # softer sun shadows in the Hybrid look
const HYBRID_SHADOW_OPACITY := 0.75
var iso: IsoWorld
var slice: IsoSlice
var population: FishPopulation
var camp_menu: CampMenu
var cook_menu: CookMenu
var tent_menu: TentMenu
var home_in: HomeInterior    # inside your shack: the room, while you're in it
var home_layer: CanvasLayer
var home_list: HomeList
var lessons: Lessons       # a new story's button cards
var _goal_news: Array = [] # goals opened since the last "New goal" message
var _motor_on := false
var _motor_warmup := 0.0
var _motor_stop := ""    # the sound for this motor cutting off
var _slap_t := 0.0
var fade: ColorRect
var post_layer: CanvasLayer
var actor_vp: SubViewport
var actor_cam: Camera3D
var actor_rect: TextureRect
var mask_vp: SubViewport   # the Hybrid look's crisp mask (only what LookMask tags)
var mask_cam: Camera3D
var _shadow_blur := -1.0   # the sun's own shadow blur, before the Hybrid look softened it
var post: ColorRect
var power_meter: Control
var view_label: Label
var view_3d := true
var look := LOOK_HYBRID


## Builds the lake a piece at a time when a load screen is up (Loading: the intros at
## boot, the drive card, the dark screen), so the screen keeps moving; in one go otherwise.
func _ready() -> void:
	process_priority = 10   # after the 3D world has placed its camera this frame
	if Loading.start_build():
		await get_tree().process_frame   # (let the screen over the top draw first)
	map_data = DB.maps[GameState.map_id]
	WorldClock.weather_table = map_data.weather_table
	WorldClock.base_water_temp = map_data.base_water_temp_f
	var loaded := GameState.load_game()
	WorldClock.sync_season()   # (the world below is built in this season's colors)
	if Story.jon_here() and not _canoe_was_nearer():
		if map_data.boat_kind != Story.hull:
			map_data = map_data.duplicate()   # (your own boat, left in the water here)
			map_data.boat_kind = Story.hull
	elif not GameState.at_home() and GameState.has_rental() and GameState.rental != map_data.boat_kind:
		map_data = map_data.duplicate()   # (the boat you rented, not the lake's own)
		map_data.boat_kind = GameState.rental
	elif not GameState.at_home() and not GameState.has_rental() and Story.truck_here() \
			and (Story.canoe_in_bed or _own_canoe_was_out()) and map_data.boat_kind != &"canoe":
		map_data = map_data.duplicate()   # (your own canoe, in the truck bed)
		map_data.boat_kind = &"canoe"

	overworld = Overworld.new()
	add_child(overworld)
	overworld.setup(map_data)
	await Loading.step(0.03)
	overworld.cast_landed.connect(_on_cast_landed)
	overworld.toast.connect(func(t): hud.toast(t))
	overworld.shop_requested.connect(func(): _open_menu(shop))
	# the home base loop: what lies about to gather, the island's fire ring, the water's health
	await HomeBase.setup(overworld.map)
	HomeBase.apply_water(map_data)
	Ambience.setup(overworld.map)
	await Loading.step(0.06)
	overworld.player.world_action = _pick
	overworld.player.cart_use = _cart_use
	overworld.choice_count = func() -> int: return _choices().size()
	overworld.player.haul_action = _haul_near
	overworld.player.haul_do = _haul_do
	Story.boat_ref = overworld.boat
	overworld.boat.struck.connect(_on_struck)
	Story.boat_map = map_data.id
	Story.old_ramp_at = Vector2.INF
	Story.read_survey(overworld.map)
	Story.read_lake(overworld.map)
	overworld.player.boat_action = _boat_pick
	for r in RampLot.ramps(overworld.map):
		if r.old:
			Story.old_ramp_at = r.pos
	_place_story_canoe()
	_sync_truck()
	GameState.player_ref = overworld.player
	if loaded and GameState.arrive_at == "" and not GameState.wake_at_camp:
		_restore_spot()   # (back where you were, with the boat you were in)
	_refloat()
	_restore_cart()   # (still pushing the hand cart if the save was made pushing it)
	overworld.player.world_do = _world_do
	HomeBase.milestone.connect(func(t): hud.toast(t, 6.0))
	HomeBase.stage_card.connect(func(k: int):
		var st: Array = Story.LINES.water[clampi(k - 1, 0, 4)]
		hud.stage_card(st[0], st[1]))
	explore = ExploreMap.new()
	explore.setup(map_data.id, overworld.map)
	if loaded:
		explore.load_state()   # (a new game starts with a blank sheet)
		if GameState.at_home() and Story.flags.erase("beach_launch"):   # (a save from when the beach had a map pin)
			for i in range(explore.pins.size() - 1, -1, -1):
				if String(explore.pins[i].note) == "Boat launch":
					explore.remove_pin(i)
	Story.thought.connect(func(t: String): hud.thought(t, 6.0))
	Story.map_hint.connect(func(pos: Vector2, label: String):
		explore.add_hint_pin(pos, label)
		hud.toast("Marked on your map", 3.0))
	if GameState.at_home():
		for bp in Story.bed_pins():   # (the beds left to plant, on every load: no toast)
			explore.add_hint_pin(bp[0], bp[1])
	Story.map_unhint.connect(func(label: String):
		for i in range(explore.pins.size() - 1, -1, -1):
			if String(explore.pins[i].note) == label:
				explore.remove_pin(i))

	await Loading.step(0.08)
	iso = IsoWorld.new()
	add_child(iso)
	await iso.build(overworld)
	iso.anglers.said.connect(func(t): hud.toast(t, 4.0))
	Camp.camp_moved.connect(iso.refresh_camp)
	Camp.traps_changed.connect(iso.refresh_traps)
	Camp.acted.connect(func(kind):
		if view_3d and not _quiet_act:
			if kind == "dig":
				Sfx.play("dig_shovel_01", 0.6)
			if kind == "cook" and overworld.player.resting:
				return   # (seeing to the fire from the log: stay sitting)
			overworld.player.busy_t = minf(iso.player_model.act(kind), 4.5))
	iso.refresh_camp()
	iso.refresh_traps()
	await Loading.step(0.94)
	slice = IsoSlice.new()
	add_child(slice)
	slice.build(iso)
	await Loading.step(0.96)
	if Loading.active:
		await slice.precompile()
	post_layer = CanvasLayer.new()
	post_layer.layer = 0
	add_child(post_layer)
	post = ColorRect.new()
	post.set_anchors_preset(Control.PRESET_FULL_RECT)
	post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pm := ShaderMaterial.new()
	pm.shader = load("res://assets/shaders/post_look.gdshader")
	post.material = pm
	post_layer.add_child(post)
	_build_mask_pass()
	# The angler, rendered again on its own over the filtered world so it stays crisp.
	if Angler.CRISP:
		_build_actor_pass()

	var uw_layer := CanvasLayer.new()
	uw_layer.layer = 1
	add_child(uw_layer)
	underwater = UnderwaterView.new()
	uw_layer.add_child(underwater)
	underwater.finished.connect(_on_underwater_finished)
	home_layer = CanvasLayer.new()
	home_layer.layer = 2
	add_child(home_layer)
	# The lake's fish live in the map, so every cast along the same line shows the same ones.
	population = FishPopulation.new()
	population.generate(overworld.map, map_data, WorldClock.day, WorldClock.season)
	await Loading.step(0.98)
	underwater.population = population
	overworld.cues.set("population", population)
	WorldClock.day_changed.connect(func(d): population.generate(overworld.map, map_data, d, WorldClock.season))

	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.theme = UiTheme.make()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)
	hud = Hud.new()
	ui_root.add_child(hud)
	hud.spot_on_screen = _on_screen
	lessons = Lessons.new()
	lessons.main = self
	hud.add_child(lessons)
	power_meter = Control.new()
	power_meter.set_anchors_preset(Control.PRESET_FULL_RECT)
	power_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	power_meter.draw.connect(_draw_power_meter)
	ui_root.add_child(power_meter)
	view_label = UiTheme.shadow_label("", 7)   # prototype keys, tucked above the prompts
	view_label.position = Vector2(4, 2)
	view_label.size = Vector2(300, 10)
	view_label.add_theme_color_override("font_color", UiTheme.MUTED)
	ui_root.add_child(view_label)
	shop = ShopMenu.new()
	shop.rent_requested.connect(func(kind: StringName, price: int): rent_boat(kind, price))
	tackle = TackleMenu.new()
	pack_menu = PackMenu.new()
	pack_menu.player = overworld.player
	journal = JournalMenu.new()
	journal.map_data = map_data
	fish_log = journal
	catch_popup = CatchPopup.new()
	help = HelpMenu.new()
	map_menu = MapMenu.new()
	map_menu.explore = explore
	map_menu.map = overworld.map
	map_menu.map_data = map_data
	map_menu.player = overworld.player
	map_menu.boat = overworld.boat
	map_menu.spare = _spare_boat
	help.request.connect(_on_pause_request)
	camp_menu = CampMenu.new()
	camp_menu.map = overworld.map
	camp_menu.map_data = map_data
	camp_menu.message.connect(func(t): hud.toast(t, 5.0))
	camp_menu.slept.connect(_on_slept)
	camp_menu.place.connect(_start_placing)
	camp_menu.seine.connect(_toss_seine)
	cook_menu = CookMenu.new()
	cook_menu.message.connect(func(t): hud.toast(t, 5.0))
	tent_menu = TentMenu.new()
	tent_menu.message.connect(func(t): hud.toast(t, 5.0))
	tent_menu.slept.connect(_on_slept)
	home_list = HomeList.new()
	angler_talk = AnglerTalk.new()
	yard_menu = YardMenu.new()
	yard_menu.rent_requested.connect(func(kind: StringName, price: int): rent_boat(kind, price))
	bus_menu = BusMenu.new()
	bus_menu.ride.connect(_ride_bus)
	bus_menu.doze.connect(func(): _on_slept(Camp.sleep_until("dawn", Camp.BENCH_SHELTER)))
	herring_count = HerringCount.new()
	herring_count.counted.connect(func(pay: int): hud.toast("Herring count: +$%d" % pay, 4.0))
	lakehouse = LakehouseMenu.new()
	lakehouse.slept.connect(func(h: float):
		GameState.woke_at = overworld.player.position
		_on_slept(h))
	lakehouse.boat_wanted.connect(_boat_to_lakehouse)
	truck_menu = TruckMenu.new()
	truck_menu.drive.connect(_drive)
	truck_menu.get_in.connect(func(): overworld.player.get_in())
	truck_menu.unload.connect(_unload_canoe)
	drive_menu = DriveMenu.new()
	drive_menu.drive.connect(func(): _drive(_pending_route, _pending_gate, false))
	drive_menu.skip.connect(_skip_route)
	fade = ColorRect.new()
	fade.color = Color(0.02, 0.02, 0.05, 0.0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fps := preload("res://scripts/ui/fps_counter.gd").new()
	fps.look_name = func() -> String: return LOOK_NAMES[look]
	ui_layer.add_child(fps)
	for m in [shop, tackle, pack_menu, journal, catch_popup, help, camp_menu, cook_menu, tent_menu, home_list, map_menu, bus_menu, yard_menu, angler_talk, truck_menu, drive_menu, herring_count, lakehouse]:
		ui_root.add_child(m)
		m.closed.connect(_on_menu_closed.bind(m))
	ui_root.add_child(fade)

	overworld.set_active(true)
	set_view_3d(true)
	# whatever was built and tagged so far joins the crisp layer; anything added later joins as it comes
	LookMask.sweep(iso)
	LookMask.sweep(slice)
	get_tree().node_added.connect(func(n: Node):
		if LookMask.wants(n):
			(n as VisualInstance3D).layers |= LookMask.BIT)
	set_look(Settings.look if Settings.look in LOOK_ORDER else LOOK_HYBRID)
	GameState.worn_changed.connect(_dress_anglers)
	GameState.equipment_changed.connect(func():
		iso.player_model.refresh_rod()   # (a rod in hand that wasn't: the shopkeeper's gift)
		if GameState.wearing(&"rod_quiver"):   # (the rods on your back changed)
			_dress_anglers())
	_dress_anglers()
	WorldClock.day_changed.connect(func(_d): GameState.save_game())
	_loaded = loaded
	if not loaded:
		Story.begin()
	Story.entry_added.connect(func(tab, id):
		hud.journal_cue()
		if tab == "Goals" and Story.goal_open(id):
			_goal_news.append(id))
	if not StudioIntro.running():   # (the intros keep it quiet and start it themselves when they end)
		Music.set_mode("menu" if GameState.show_title else "game")
	Loading.built()   # (lifts the screen once the last shaders have compiled out of sight)
	if GameState.arrive_at != "":
		_arrive()
	elif GameState.wake_at_camp:
		_wake_into_season()
	elif GameState.show_title:
		_show_title()
	elif GameState.free_fish:
		hud.toast("Free Fish: %s, %s" % [map_data.display_name, WorldClock.season_text()])
	elif loaded and (Story.intro_seen or not Story.auto_intro):
		_welcome_back()
	elif Story.auto_intro and not Story.intro_seen:
		play_opening()
	else:
		_open_menu(help)
	_rescue_canoe()   # (last: the HUD is up and the angler is where the load or the arrival puts them)


var _prefetch_t := 0.0

func _process(dt: float) -> void:
	_grace = maxf(0.0, _grace - dt)
	_prefetch_t -= dt
	if _prefetch_t <= 0.0:
		_prefetch_t = 1.0
		if overworld and overworld.player.driving:
			Loading.prefetch(_road_dests())   # (the next map gets ready while you drive)
	_motor_sound(dt)
	_travel_music(dt)
	_ambience()
	if mode != Mode.MENU:
		if Input.is_action_just_pressed("cycle_look"):
			set_look(LOOK_ORDER[(LOOK_ORDER.find(look) + 1) % LOOK_ORDER.size()])
			hud.toast("Look: " + LOOK_NAMES[look], 2.0)
		elif Input.is_action_just_pressed("time_skip"):
			WorldClock.minutes += 180.0
			hud.toast("Skipped ahead to " + WorldClock.time_text(), 2.0)
	WorldClock.fishing = mode == Mode.UNDERWATER
	if home_in:
		home_in.active = mode == Mode.INSIDE and _grace <= 0.0
	_watch_chop()
	_apply_views()
	if view_3d and actor_vp:
		_sync_actor_camera()
	if view_3d and look == LOOK_HYBRID:
		_sync_hybrid()
	match mode:
		Mode.OVERWORLD:
			explore.update(overworld.player.position, overworld.player.in_boat, dt)
			_story_tick()
			_goal_news_tick()
			if not overworld.player.in_boat and HomeBase.unload_at(LakeMap.to_tile(overworld.player.position)):
				hud.toast("Woodpile", 2.0)
			hud.set_prompts(overworld.prompts() if _placing == "" else PLACE_PROMPTS, _placing != "")
			hud.holding = overworld.player.holding()
			hud.depth_label.text = _depth_readout()
			hud.show_tag = overworld.player.state == Player.State.AIM
			hud.fishing = false
			hud.anchor = iso.angler_screen_pos() if view_3d else Vector2.INF
			var idle := overworld.player.state in [Player.State.WALK, Player.State.BOAT]
			if _placing != "":
				_update_placing()
			elif idle and _grace <= 0.0:
				_bite_button()
				if overworld.player.resting and _resting_buttons():
					pass
				elif _menu_buttons() or _lamp_button():
					pass
				elif Input.is_action_just_pressed("swap_rod") and overworld.player.can_swap_rod():
					_next_rod()   # (in a boat with the rod stowed L2 is reverse)
				elif Input.is_action_just_pressed("pick_prev") or Input.is_action_just_pressed("pick_next"):
					_cycle(1 if Input.is_action_just_pressed("pick_next") else -1)
			elif overworld.player.state == Player.State.DRIVE and _grace <= 0.0:
				_driving_buttons()
			if mode == Mode.OVERWORLD:   # (a menu opened just above keeps the player locked)
				overworld.player.locked = _grace > 0.0
		Mode.UNDERWATER:
			hud.set_prompts(underwater.prompts(), underwater.prompts_all())
			hud.holding = {}
			if not underwater.phase in [UnderwaterView.Phase.BITE, UnderwaterView.Phase.FIGHT]:   # (R3 gets clicked by accident in a fight)
				_lamp_button()
			hud.depth_label.text = ""
			hud.show_tag = false
			hud.fishing = true
			hud.anchor = Vector2.INF
		Mode.INSIDE:
			_inside_tick()
		Mode.MENU:
			hud.set_prompts([])
			if title:
				iso.yaw = wrapf(iso.yaw + dt * TitleScreen.CAM_DRIFT, -PI, PI)


## Sitting by the fire: Square sees to it (you stay sitting), D-pad left/right goes through the idles,
## moving gets up. True when it took the press; the rest of the buttons are as on foot.
func _resting_buttons() -> bool:
	var p := overworld.player
	if Input.is_action_just_pressed("interact"):
		if p.rest_t > 0.25:   # (not the press that sat you down)
			_open_cooking(HomeBase.ring_spot(p.rest_ring))
		return true
	var step := int(Input.is_action_just_pressed("pick_next")) - int(Input.is_action_just_pressed("pick_prev"))
	if step != 0:   # (D-pad left/right; R3 stays the headlamp)
		iso.next_idle(step)
		return true
	return _lamp_button()


## A tap of Cross: the next bite of what's in your hand. Beside something heavy the same
## button held moves it, so there the bite waits for the button to come up again.
func _bite_button() -> void:
	var can := not Camp.bite_prompt().is_empty()
	if Input.is_action_just_pressed("bite") and can:
		if mode == Mode.OVERWORLD and not overworld.player.haul_target().is_empty():
			_bite_from = Time.get_ticks_msec()
		else:
			Camp.next_bite()
	elif Input.is_action_just_released("bite"):
		if can and _bite_from >= 0 and Time.get_ticks_msec() - _bite_from < 300:
			Camp.next_bite()
		_bite_from = -1


## The menus, the same buttons on foot, in a boat and at the wheel: Triangle the tackle box,
## Circle the pack, L3 the journal, Create the map, the touchpad camp, Options the pause card.
## True when one opened.
func _menu_buttons() -> bool:
	var p := overworld.player
	if Input.is_action_just_pressed("tackle"):
		_open_menu(tackle)
	elif Input.is_action_just_pressed("pack") and p.cancelled_frame != Engine.get_process_frames():   # (Circle also calls off a cast)
		_open_menu(pack_menu)
	elif Input.is_action_just_pressed("fish_log"):
		_open_menu(journal)   # goals, rumors, tips, finds and the fish log
	elif Input.is_action_just_pressed("map"):
		_open_menu(map_menu)
	elif Input.is_action_just_pressed("help"):
		_open_menu(help)
	elif Input.is_action_just_pressed("camp"):
		camp_menu.tile = LakeMap.to_tile(p.position)
		camp_menu.in_boat = p.in_boat
		camp_menu.in_truck = p.driving
		_open_menu(camp_menu)
	else:
		return false
	return true


## R3: the headlamp on or off, once you own one (it lights after dark).
func _lamp_button() -> bool:
	if not Input.is_action_just_pressed("lamp") or not GameState.has_gear(&"headlamp"):
		return false
	GameState.headlamp_on = not GameState.headlamp_on
	Sfx.play("ui_select_01", 0.35)
	hud.toast("Headlamp on" if GameState.headlamp_on else "Headlamp off", 1.5)
	return true


func _open_cooking(ring: Vector2) -> void:
	cook_menu.tile = LakeMap.to_tile(overworld.player.position)
	cook_menu.world = iso if view_3d else null
	cook_menu.spot = ring
	cook_menu.from = Vector2(iso.player_model.global_position.x, iso.player_model.global_position.z) if iso and iso.player_model else ring + Vector2(0, 1)
	_open_menu(cook_menu)


## At the wheel of the truck: R3 is the horn, and the menus open as they do on foot. The
## truck rolls to a stop behind any of them.
func _driving_buttons() -> void:
	if not _menu_buttons() and Input.is_action_just_pressed("horn"):
		Sfx.play("car_horn_01", 0.5, 0.0)


## The next rod out of the quiver, into your hands.
func _next_rod() -> void:
	GameState.next_rod()
	iso.player_model.refresh_rod()
	Sfx.play("ui_equip_rod_01", 0.5)
	hud.toast(GameState.rod().display_name, 2.0)


# ------------------------------------------------------------ what's in reach

## On foot, Square goes to one thing at a time: what you're facing, then what's closest
## (_pick). D-pad left / right switches to another (_cycle), the rod among them, and that
## choice stays until you walk away from it. With nothing in reach Square is the rod.
const FACE_WEIGHT := 0.8     # tiles nearer a thing straight ahead counts than one off to the side
const PICK_STICKY := 0.2     # and the one that's picked already
const ROD_PICK_FOR := 1.5    # tiles you can wander before the rod isn't your choice any more
const ROD := "rod"

var _pick_key := ""          # what the D-pad chose, "" when it's the game's pick
var _pick_from := Vector2.ZERO
var _auto_key := ""
var _boat_key := ""
var _target_list: Array = []
var _target_when: Array = []


## Everything Square could do from where you stand: {kind, label, pos, d (tiles off), ...}.
func _targets() -> Array:
	var p := overworld.player
	var when := [Engine.get_process_frames(), p.position, p.carrying, p.state]
	if when != _target_when:
		_target_when = when
		_target_list = _find_targets()
	return _target_list


func _find_targets() -> Array:
	var p := overworld.player
	if p.in_boat or p.driving or p.carrying == "canoe":
		return []
	var at := p.position / LakeMap.TILE
	var out: Array = []
	var add := func(t: Dictionary, d := -1.0) -> void:
		if not t.is_empty():
			t["d"] = d if d >= 0.0 else at.distance_to(t.pos)
			out.append(t)
	add.call(Story.nearest(at))   # (the dam jam, the barrel...)
	add.call(HomeBase.nearest(at))
	if p.pushing_cart():   # hands on the cart: only what goes on it
		out = out.filter(func(t): return String(t.kind) in CART_TAP)
		if p.carrying == "cart" and Story.barrel == "canoe" and Story.canoe_by(Story.cart_spot):
			add.call({"kind": "barrel_out", "label": "Load barrel", "pos": overworld.boat.position / LakeMap.TILE}, 0.0)
		return out
	add.call(_bus_stop_near(at))
	add.call(_yard_near(at))
	add.call(_trap_near(at))
	var route := _route_near(at)
	add.call(route)
	var tr := _truck_near(at)
	var truck_d := _truck_gap(at) / LakeMap.TILE
	if tr.is_empty():
		tr = _trailer_near(at)
		truck_d = _trailer_gap(at) / LakeMap.TILE
	if not tr.is_empty() and String(route.get("kind", "")) != "truck_tire":   # (a flat gets changed first)
		add.call(tr, truck_d)
	if iso and iso.anglers:
		var ang := iso.anglers.nearest(at, false)
		if not ang.is_empty():
			add.call(ang, minf(at.distance_to(ang.pos), 1.2))   # (you can call to them from yards off)
	for t in _fires_near(at):
		add.call(t)
	if p.near_shop():
		add.call({"kind": "shop", "label": "Bait shop", "pos": LakeMap.tile_center(overworld.map.shop_door) / LakeMap.TILE})
	if p.near_boat() and String(tr.get("trailer", "")) != "board":
		add.call({"kind": "board", "label": "Board", "pos": overworld.boat.position / LakeMap.TILE}, p.boat_gap() / LakeMap.TILE)
	return out


## The name a target goes by from one frame to the next.
func _target_key(t: Dictionary) -> String:
	if t.has("i"):
		return "%s:%s" % [t.kind, t.i]
	if String(t.get("id", "")) != "":
		return "%s:%s" % [t.kind, t.id]
	if String(t.kind) in ["board", "truck", "trailer"]:
		return String(t.kind)
	return "%s:%s" % [t.kind, (t.pos as Vector2).snapped(Vector2(0.1, 0.1))]


## How far a thing `d` tiles off at `pos` counts as being: further when you're not facing it.
func _reach_score(d: float, pos: Vector2) -> float:
	var p := overworld.player
	var way := pos - p.position / LakeMap.TILE
	return d + FACE_WEIGHT * (1.0 - p.facing.normalized().dot(way.normalized())) * clampf((d - 0.2) / 0.8, 0.0, 1.0)


## What Square goes to now, {} for nothing in reach (the rod), {"kind": "rod"} when the
## D-pad chose the rod over what is.
func _pick() -> Dictionary:
	var p := overworld.player
	var list := _targets()
	if list.is_empty():
		_pick_key = ""
		_auto_key = ""
		return {}
	if _pick_key == ROD:
		if p.carrying == "" and p.position.distance_to(_pick_from) <= ROD_PICK_FOR * LakeMap.TILE:
			return {"kind": ROD}
		_pick_key = ""
	var best := {}
	var best_s := INF
	for t in list:
		var key := _target_key(t)
		if key == _pick_key:
			return t
		var s := _reach_score(float(t.d), t.pos)
		if String(t.kind) == "barrel_canoe":
			s -= 0.6   # (before boarding the canoe it goes into)
		if key == _auto_key:
			s -= PICK_STICKY
		if s < best_s:
			best_s = s
			best = t
	_pick_key = ""   # (what you'd chose is out of reach)
	_auto_key = _target_key(best)
	return best


## In the boat, held: a job (a rock to mark, plants to dig), someone to talk to, or the bank.
func _boat_targets() -> Array:
	var p := overworld.player
	var at := overworld.boat.position / LakeMap.TILE
	var out: Array = []
	var ashore := p.near_shore_from_boat()
	var job := Story.boat_nearest(at, overworld.boat.speed)
	if not job.is_empty():
		out.append(job)
	if iso and iso.anglers:
		var ang := iso.anglers.nearest(at, true, ashore)
		if not ang.is_empty():
			out.append(ang)
	if ashore:
		out.append({"kind": "ashore", "label": "Ashore"})
	return out


## The one Square does, {} for stepping ashore (or nothing).
func _boat_pick() -> Dictionary:
	var list := _boat_targets()
	for t in list:
		if String(t.kind) == "ashore" and _boat_key == "ashore":
			return {}
		if t.has("pos") and _target_key(t) == _boat_key:
			return t
	_boat_key = ""
	return {} if list.is_empty() or String(list[0].kind) == "ashore" else list[0]


## Everything the D-pad goes through, left to right as it is on the screen, the rod last.
func _choices() -> Array:
	var p := overworld.player
	if p.state == Player.State.BOAT:
		return _boat_targets().map(func(t): return "ashore" if String(t.kind) == "ashore" else _target_key(t))
	if p.state != Player.State.WALK or p.resting or p.placing:
		return []
	var list := _targets().duplicate()
	list.sort_custom(func(a, b): return _on_screen([a.pos, 0.0]).x < _on_screen([b.pos, 0.0]).x)
	var keys := list.map(_target_key)
	if not keys.is_empty() and GameState.has_rod() and p.carrying == "":
		keys.append(ROD)
	return keys


func _cycle(dir: int) -> void:
	var keys := _choices()
	if keys.size() < 2:
		return
	var boat := overworld.player.state == Player.State.BOAT
	var now := _boat_pick() if boat else _pick()
	var key := ROD
	if boat and now.is_empty():
		key = "ashore"
	elif String(now.get("kind", "")) != ROD:
		key = _target_key(now)
	var next: String = keys[wrapi(keys.find(key) + dir, 0, keys.size())]
	if boat:
		_boat_key = next
	else:
		_pick_key = next
		_pick_from = overworld.player.position
	Sfx.play("ui_move_01", 0.3)
	if Lessons.on():
		lessons.learn("pick")


## Where a spot in the world shows ([map tiles, height over the ground]), in HUD units.
func _on_screen(at: Array) -> Vector2:
	var t: Vector2 = at[0]
	if iso == null or not view_3d:
		return t * LakeMap.TILE
	return iso.camera.unproject_position(Vector3(t.x, iso.ground_h(t.x, t.y) + float(at[1]), t.y))


func set_view_3d(on: bool) -> void:
	view_3d = on
	overworld.render_2d = not on
	GameInput.move_rotation = -PI / 4.0 if on else 0.0
	overworld.player.aim_target = iso.mouse_ground_px if on else Callable()
	overworld.player.cut_to_side = on
	overworld.player.release_gate = iso.player_model.at_release_point if on else Callable()
	_apply_views()


func set_look(m: int) -> void:
	look = m
	if home_in:
		home_in.set_look(m, post.material)
	(post.material as ShaderMaterial).set_shader_parameter("mode", m)
	var hybrid := m == LOOK_HYBRID
	RenderingServer.global_shader_parameter_set("paint_amount", 1.0 if hybrid else 0.0)
	mask_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if hybrid else SubViewport.UPDATE_DISABLED
	if _shadow_blur < 0.0:
		_shadow_blur = iso.sun.shadow_blur
	iso.sun.shadow_blur = HYBRID_SHADOW_BLUR if hybrid else _shadow_blur
	iso.sun.shadow_opacity = HYBRID_SHADOW_OPACITY if hybrid else 1.0
	if hybrid:
		_sync_hybrid()
	if Settings.look != m:   # (the game opens in whichever look you left it on)
		Settings.look = m
		Settings.save_settings()


## The Hybrid look's mask pass: only the crisp layer (LookMask), drawn flat at half size.
## The post pass skips the brush wherever it has drawn something.
func _build_mask_pass() -> void:
	mask_vp = SubViewport.new()
	mask_vp.transparent_bg = true
	mask_vp.world_3d = get_viewport().find_world_3d()
	mask_vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED   # coverage is all it needs
	mask_vp.positional_shadow_atlas_size = 0
	mask_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	mask_vp.size = Vector2i(get_window().size) / 2
	mask_cam = Camera3D.new()
	mask_cam.cull_mask = LookMask.BIT
	mask_cam.environment = Environment.new()
	mask_cam.environment.background_mode = Environment.BG_CLEAR_COLOR
	mask_vp.add_child(mask_cam)
	add_child(mask_vp)
	(post.material as ShaderMaterial).set_shader_parameter("crisp_mask", mask_vp.get_texture())


## Hybrid look, each frame: the mask camera follows the camera that's showing, and the
## brush shrinks (and the haze thickens) as you zoom out.
func _sync_hybrid() -> void:
	var src: Camera3D = slice.camera if slice.active else iso.camera
	mask_cam.projection = src.projection
	mask_cam.size = src.size
	mask_cam.near = src.near
	mask_cam.far = src.far
	mask_cam.global_transform = src.global_transform
	var want := Vector2i(get_window().size) / 2
	if mask_vp.size != want:
		mask_vp.size = want
	var t := HYBRID_FISHING_ZOOM if slice.active else \
			clampf(inverse_lerp(IsoWorld.ZOOM_MIN, IsoWorld.ZOOM_MAX, iso.camera.size), 0.0, 1.0)
	var pm := post.material as ShaderMaterial
	pm.set_shader_parameter("brush", lerpf(HYBRID_BRUSH.x, HYBRID_BRUSH.y, t))
	pm.set_shader_parameter("paint", lerpf(HYBRID_PAINT.x, HYBRID_PAINT.y, smoothstep(0.1, 0.8, t)))
	pm.set_shader_parameter("haze", lerpf(HYBRID_HAZE.x, HYBRID_HAZE.y, t))


## The unfiltered angler pass follows whichever 3D camera is showing.
func _sync_actor_camera() -> void:
	var src: Camera3D = slice.camera if slice.active else iso.camera
	actor_cam.projection = src.projection
	actor_cam.size = src.size
	actor_cam.near = src.near
	actor_cam.far = src.far
	actor_cam.global_transform = src.global_transform
	actor_cam.environment.ambient_light_color = iso.env.ambient_light_color
	actor_cam.environment.ambient_light_energy = iso.env.ambient_light_energy
	var want := Vector2i(get_window().size)
	if actor_vp.size != want:
		actor_vp.size = want


func _apply_views() -> void:
	var lake_shown := not underwater.visible
	overworld.visible = lake_shown and not view_3d
	overworld.tint.visible = overworld.visible
	# The 3D world stays up while fishing in 3D: its sun, sky and fog light the slice.
	# (nothing of it shows from inside the shack, which is a little world of its own)
	get_viewport().disable_3d = not view_3d or home_in != null
	if iso.visible != view_3d:
		iso.visible = view_3d
	var iso_cam := view_3d and lake_shown
	if iso.camera.current != iso_cam:
		iso.camera.current = iso_cam
	slice.set_active(view_3d and not lake_shown)
	post_layer.visible = view_3d and home_in == null
	mask_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if look == LOOK_HYBRID and home_in == null else SubViewport.UPDATE_DISABLED
	view_label.text = "%s  [%s] Look  [%s] +3 h" % [
		LOOK_NAMES[look], GameInput.name_of("cycle_look"), GameInput.name_of("time_skip")]
	view_label.visible = lake_shown and mode != Mode.MENU and hud.peek > 0.01
	view_label.modulate.a = hud.peek
	power_meter.queue_redraw()


func _draw_power_meter() -> void:
	var p := overworld.player
	if not view_3d or underwater.visible or p.state != Player.State.AIM:
		return
	var c: Vector2 = iso.angler_screen_pos()
	var bar := Rect2(c + Vector2(-12, -4), Vector2(24, 4))
	power_meter.draw_rect(bar, Color(0, 0, 0, 0.7))
	power_meter.draw_rect(Rect2(bar.position + Vector2(1, 1), Vector2(22 * p.power, 2)), Color(1.0, 0.85, 0.3).lerp(Color(1, 0.4, 0.3), p.power))


## Depth finder: depth and bottom cover under the boat, or where an aimed cast will land.
func _depth_readout() -> String:
	if not GameState.has_gear(&"depth_finder"):
		return ""
	var p := overworld.player
	var map := overworld.map
	var at := Vector2.INF
	var what := ""
	if p.state == Player.State.AIM:
		at = p.position + p.aim_dir * p.cast_distance(p.power)
		what = "Cast lands in"
	elif p.in_boat:
		at = overworld.boat.position
		what = "Under the boat"
	if at == Vector2.INF:
		return ""
	var t := LakeMap.to_tile(at)
	if not map.is_water(t):
		return "%s: no water" % what
	var cover := map.cover_at_tile(t)
	return "%s: %.1f m (%d ft)%s" % [what, map.depth_at(at), int(round(map.depth_at(at) * 3.28)), ("  " + cover) if cover != "" else ""]


## The travel song plays while a boat or the truck is really going somewhere. In a boat, the
## rod out means you are fishing, even adrift; putting it away and moving off is travel.
func _travel_music(dt: float) -> void:
	var p := overworld.player
	var moving: bool = (p.driving and truck != null and absf(truck.speed) > Truck.MAX_SPEED * 0.2) \
		or (p.in_boat and absf(overworld.boat.speed) > overworld.boat.max_speed * 0.3)
	var rod_out: bool = p.in_boat and not p.rod_stowed
	Music.travel(moving and not rod_out, dt, mode == Mode.UNDERWATER or rod_out, p.in_boat)


## The boat's outboard: it starts when you climb in, idles while you sit, and the running
## loop rises in pitch and volume with speed. The jon boat has a little pull-start motor,
## the bass boat a big one (with its prop sheared off, only the electric trolling motor).
## It goes quiet while you fish (the motor's cut) and stops when you step ashore.
var _cranked := false
func _motor_sound(dt: float) -> void:
	var p := overworld.player
	var b := overworld.boat
	var big := b.skeg and not p.driving
	var trolling := big and Story.prop == "sheared"
	var aboard: bool = (p.in_boat and b.motor) or p.driving   # a paddled canoe has no motor to hear
	if aboard and not _motor_on:
		_motor_on = true
		_motor_stop = "" if p.driving or trolling else "motor_big_stop_01" if big else "motor_small_stop_01"
		_motor_warmup = 0.0 if trolling or p.driving else 2.2 if big else 1.1
		if p.driving:
			if _cranked:   # (you just climbed in; rolling onto a new map it's already running)
				_motor_warmup = 1.6
				Sfx.play_any("truck_start", 0.5, 0.02)
			_cranked = false
		elif not trolling:
			Sfx.play("motor_big_start_01" if big else "motor_small_start_01", 0.35 if big else 0.9, 0.02)
	elif not aboard:
		if _motor_on and _motor_stop != "":
			Sfx.play(_motor_stop, 0.3, 0.02)
		_motor_on = false
	_motor_warmup = maxf(0.0, _motor_warmup - dt)
	var running := _motor_on and mode != Mode.UNDERWATER and _motor_warmup <= 0.0
	var k := clampf(absf(b.speed) / b.max_speed, 0.0, 1.0) if running else 0.0
	_hull_sound(dt)
	# the big outboard, rattling on a bent prop
	var big_on := running and big and not trolling
	var rattle := sin(Time.get_ticks_msec() * 0.03) * 0.05 if big and Story.prop == "bent" else 0.0
	Sfx.loop("motor_big_idle_loop", (1.0 - k) * 0.25 if big_on else 0.0, 1.0 + rattle)
	Sfx.loop("motor_big_run_loop", k * 0.35 if big_on else 0.0, 0.8 + 0.3 * k + rattle)
	Sfx.loop("motor_trolling_loop", 0.3 if running and trolling and absf(b.speed) > 2.0 else 0.0)
	# the truck: idling, then the engine working as it gets going
	var truck_on := running and p.driving and truck != null
	var tk := clampf(absf(truck.speed) / Truck.MAX_SPEED, 0.0, 1.0) if truck_on else 0.0
	Sfx.loop("truck_idle_loop", (1.0 - tk) * 0.35 if truck_on else 0.0)
	Sfx.loop("truck_drive_loop", (0.12 + tk * 0.28) if truck_on and tk > 0.02 else 0.0, 0.8 + 0.35 * tk)
	_cart_sound(dt)
	var small_on := running and not big and not p.driving
	Sfx.loop("motor_small_idle_loop", (1.0 - k) * 0.55 if small_on else 0.0)
	Sfx.loop("motor_small_run_loop", k * 0.4 if small_on else 0.0, 0.85 + 0.35 * k)   # open throttle no louder than idle


## The hand cart's wheels, while it's rolling.
var _cart_was := Vector2.ZERO
func _cart_sound(dt: float) -> void:
	var p := overworld.player
	var v := p.position.distance_to(_cart_was) / maxf(dt, 0.001)
	_cart_was = p.position
	Sfx.loop("cart_roll_loop", 0.3 if p.pushing_cart() and v > 4.0 and mode == Mode.OVERWORLD else 0.0)


## Water along the hull, louder with speed, and the bass boat slapping over the chop flat out.
func _hull_sound(dt: float) -> void:
	var b := overworld.boat
	var v := absf(b.speed) if overworld.player.in_boat and mode != Mode.UNDERWATER else 0.0
	Sfx.loop("boat_wake_loop", clampf((v - 6.0) / 70.0, 0.0, 1.0) * 0.35, 0.9 + 0.2 * clampf(v / 124.0, 0.0, 1.0))
	_slap_t -= dt
	if b.skeg and v > b.max_speed * 0.7 and _slap_t <= 0.0:
		_slap_t = randf_range(1.2, 3.5)
		Sfx.play("boat_slap_01", randf_range(0.25, 0.5), 0.1)


## The pond's ambience (autoload Ambience): off on the title, softer while fishing or
## in a menu, and told where the angler is so the riffle, frogs and fire carry.
func _ambience() -> void:
	var m := "game"
	if GameState.show_title:
		m = "off"
	elif mode == Mode.UNDERWATER:
		m = "fishing"
	elif mode == Mode.MENU or home_in:   # (through the walls)
		m = "menu"
	Ambience.set_mode(m)
	Ambience.update(overworld.player.position / LakeMap.TILE, overworld.player.in_boat)


## Placing a tent or a fire ring: a ghost of it stands a step ahead of the angler, green
## where it can go and red where it can't. Walk to move it, L1 / R1 to turn it, Cross to
## put it there, Circle to think better of it.
const PLACE_PROMPTS := [["move", "Move"], ["drag_down", ""], ["drag_up", "Turn"], ["confirm", "Place"], ["cancel", "Back"]]
const PLACE_AHEAD := {"tent": 1.25, "pup": 1.25, "ring": 1.0}   # tiles in front of the angler
const PLACE_TURN := PI / 8.0
var _placing := ""
var _place_yaw := 0.4


func _start_placing(kind: String) -> void:
	_placing = kind
	_place_yaw = Camp.camp_yaw if kind == "tent" else (float(Camp.pup.get("yaw", 0.4)) if kind == "pup" else 0.0)
	overworld.player.placing = true


func _stop_placing() -> void:
	_placing = ""
	overworld.player.placing = false
	if iso and iso.home:
		iso.home.hide_ghost()


## Where the ghost stands now (map tiles).
func place_spot() -> Vector2:
	var p := overworld.player
	return p.position / LakeMap.TILE + p.facing.normalized() * float(PLACE_AHEAD[_placing])


func _update_placing() -> void:
	var p := overworld.player
	if p.in_boat or p.state != Player.State.WALK:
		_stop_placing()
		return
	var spot := place_spot()
	var ok := HomeBase.can_place(_placing, spot)
	if view_3d:
		iso.home.show_ghost(_placing, spot, _place_yaw, ok)
	if _grace > 0.0:
		return
	if Input.is_action_just_pressed("drag_up"):
		_place_yaw -= PLACE_TURN
	elif Input.is_action_just_pressed("drag_down"):
		_place_yaw += PLACE_TURN
	elif Input.is_action_just_pressed("cancel"):
		_stop_placing()
	elif Input.is_action_just_pressed("confirm"):
		if ok:
			place_here(spot)
		else:
			hud.toast("Not here", 1.5)


## Puts the thing being placed at `spot` (map tiles).
func place_here(spot: Vector2) -> void:
	var kind := _placing
	_stop_placing()
	if kind == "pup":
		Camp.pitch_pup(spot, _place_yaw)
		Sfx.play("camp_tent_pitch_01", 0.55)
		hud.toast("Tent up", 2.0)
	elif kind == "tent":
		Sfx.play("camp_tent_pitch_01", 0.55)
		if GameState.at_home() and HomeBase.has_home() and HomeBase.home_level == 1 and spot.distance_to(HomeBase.home_at()) < 1.2:
			Camp.pitch(HomeBase.home_tile)   # onto the platform at home
			Camp.acted.emit("place")
		else:
			Camp.pitch_at(spot, _place_yaw)
		hud.toast("Tent up", 2.0)
	else:
		HomeBase.build_ring_at(spot, _place_yaw)
		Sfx.play("gather_stones_01", 0.5)
	_grace = 0.3
	GameState.save_game()


## A thing to do in the world (Square): walk up to it and face it, play the chore, and
## let it happen at the right moment of the swing or the grab (the tree comes down on
## the last swing, a pickup goes from the ground as the hand gets there).
const CHORE_FOR := {"tree": "chop", "culvert": "chop", "dam_tree": "chop", "dam_log": "chop", "barrel_dig": "dig", "plant_dig": "dig", "shell_dig": "dig", "stump": "dig", "ice_drill": "crank"}
const STAND_OFF := {"trap": 0.35, "tree": 0.42, "dump": 0.8, "culvert": 0.0, "dam_tree": 0.42, "dam_log": 0.5, "barrel_dig": 0.5, "stump": 0.35, "ice_drill": 0.217}   # tiles back from it
const TRAP_REACH := 1.3   # tiles from a minnow trap stake that Square picks it up
const HAPPEN_AT := {"chop": 0.92, "pickup": 0.45, "dig": 0.8, "crank": 0.95}
const BAMPY_FREEZE := 5.0   # seconds the Bampy photo holds before the catch card
const STORY_KINDS := ["look", "truck_look", "truck_part", "trailer_part", "dam_junk", "dam_tree", "dam_log", "barrel_dig", "barrel_wrap", "barrel_load", "barrel_canoe",
	"ladder_junk", "ladder_bin", "ladder_plank", "ladder_baffle", "ladder_grate", "plant_dig", "plant_set", "rock_mark", "clam_map", "shell_dig", "shell_spread",
	"gate_junk", "gate_wheel", "gate_open", "ice_drill"]   # how far into the chore it happens
var _quiet_act := false
## A chop under way (walking up, then swinging): Square must stay held until the tree
## comes down, or it's called off (_watch_chop). Bumped to cancel a pending one.
var _chop_n := 0
var _chopping := false


func _world_do(t: Dictionary) -> void:
	var p := overworld.player
	if String(t.kind) == "bus":
		_open_menu(bus_menu)   # (the timetable on the post: nothing to walk up and do)
		return
	if String(t.kind) == "home_door":
		_enter_home()
		return
	if String(t.kind) == "herring_count":
		_open_menu(herring_count)   # (the 'Gwam's spring herring count, at the ladder)
		return
	if String(t.kind) == "lakehouse":
		lakehouse.boat_here = _boat_on_lake()
		_open_menu(lakehouse)
		return
	if String(t.kind) == "ice_shack":
		_fish_in_shack()
		return
	if String(t.kind) == "plant_dig" and p.in_boat:   # (from the boat: over the side with the shovel)
		Sfx.play("dig_shovel_01", 0.6)
		_world_happen(t)
		return
	if String(t.kind) == "rock_mark":   # (from the boat: a buoy over the side)
		Sfx.play("splash_lure_big_01", 0.6)
		_world_happen(t)
		return
	if String(t.kind) == "truck":   # (tap: in; hold: what's at the trailer)
		if bool(t.get("hold", false)):
			_trailer_do(String(t.trailer))
		else:
			p.get_in()
			_cranked = true
			Sfx.play("truck_door_01", 0.6)
		return
	if String(t.kind) == "trailer":   # (held)
		_trailer_do(String(t.trailer))
		return
	if String(t.kind) == "cart_grab":   # (walk round behind it and take the handle)
		var grip := Story.cart_grip()
		p.approach(grip * LakeMap.TILE, func():
			if not Story.cart_here():
				return
			p.position = grip * LakeMap.TILE if p._feet_ok(grip * LakeMap.TILE) else p.position
			p.facing = Vector2.from_angle(Story.cart_yaw)
			Story.grab_cart()
			p.carrying = Story.cart_carry_kind()
			p.rod_stowed = true)
		return
	if String(t.kind) == "barrel_out":   # (out of the canoe)
		hud.toast(Story.barrel_from_canoe(p.position / LakeMap.TILE, p.pushing_cart()), 2.5)
		if Story.cart_held:
			p.carrying = Story.cart_carry_kind()
		return
	if p.pushing_cart():   # (hands on the cart: it just happens, no walk-up and no chore clip)
		_world_happen(t)
		return
	if String(t.kind) == "truck_tire":
		_fix_flat()
		return
	if String(t.kind).begins_with("route_"):
		_route_do(t)
		return
	if String(t.kind) == "rest":   # (round to the front of the log, and down)
		var face: Vector2 = t.face
		p.approach((t.pos + face * 0.12) * LakeMap.TILE, func(): p.sit_down(t.pos, face, t.ring))
		return
	if String(t.kind) == "fire":
		_open_cooking(t.pos)
		return
	if String(t.kind) == "tent":
		tent_menu.tile = LakeMap.to_tile(p.position)
		tent_menu.world = iso if view_3d else null
		tent_menu.spot = t.pos
		tent_menu.yaw = float(t.get("yaw", 0.0))
		_open_menu(tent_menu)
		return
	if String(t.kind) == "yard":
		_open_menu(yard_menu)
		return
	if String(t.kind) == "angler_wave":   # (someone after your spot, or mad at you: wave them off)
		p.wave_dir = (t.pos as Vector2) - p.position / LakeMap.TILE
		p._face(p.wave_dir)
		if view_3d:
			p.busy_t = iso.player_model.act(OtherAnglers.GESTURES.pick_random())
		iso.anglers.wave_off(int(t.i))
		return
	if String(t.kind) == "angler":
		iso.anglers.face_player(iso.anglers.npcs[int(t.i)])
		angler_talk.open_for(iso.anglers.npcs[int(t.i)])
		_open_menu(angler_talk)
		return
	var chopping: bool = CHORE_FOR.get(String(t.kind), "") == "chop"
	_chop_n += 1
	var mine := _chop_n
	_chopping = chopping
	var at: Vector2 = t.pos
	var me := p.position / LakeMap.TILE
	var off: float = STAND_OFF.get(String(t.kind), 0.3)
	var spot := p.position
	if off > 0.0 and me.distance_to(at) > off:
		spot = (at - (at - me).normalized() * off) * LakeMap.TILE
	p.approach(spot, func():
		if chopping and mine != _chop_n:
			return   # (let go on the way there)
		p._face(at * LakeMap.TILE - p.position)
		t["from"] = p.position / LakeMap.TILE
		var chore: String = CHORE_FOR.get(String(t.kind), "pickup")
		if not view_3d:
			_world_happen(t)
			return
		if chore == "dig":
			Sfx.play("dig_shovel_01", 0.6)
		var length := iso.player_model.act(chore)
		p.busy_t = length
		if String(t.kind) == "ice_drill":
			iso.story_props.auger(at, length * float(HAPPEN_AT[chore]))
			Sfx.play("dig_shovel_01", 0.4)
		get_tree().create_timer(length * float(HAPPEN_AT[chore])).timeout.connect(_world_happen.bind(t, mine if chopping else -1)))


## Into Wayne's shack on the ice, and a line down the hole he keeps open in there.
func _fish_in_shack() -> void:
	if not GameState.has_rod():
		hud.toast("No rod", 2.0)
		return
	if GameState.lure_count(GameState.equipped_lure) <= 0:
		hud.toast("No bait", 2.0)
		return
	Story.think_once("ice_shack")
	var at := Story.SHACK_AT * LakeMap.TILE
	underwater.in_shack = true
	Sfx.play("truck_door_01", 0.3)
	_on_cast_landed(at, at + Vector2(6, 0), false)


## The seine: slung out over the shallows, hauled back in, and then what came up.
func _toss_seine(bait: StringName) -> void:
	var p := overworld.player
	var t := LakeMap.to_tile(p.position)
	var n := Camp.seine_catch(overworld.map, t)
	if not view_3d:
		hud.toast(Camp.seine(n, bait), 5.0)
		return
	# the nearest water, and a point in it a throw away
	var me := p.position / LakeMap.TILE
	var out := Vector2.ZERO
	var edge := 9.0
	for i in 16:
		var d := Vector2.from_angle(TAU * i / 16.0)
		for k in range(1, 16):
			if overworld.map.is_water(Vector2i((me + d * k * 0.1).floor())):
				if k * 0.1 < edge - 0.05:
					edge = k * 0.1
					out = d
				break
	if out == Vector2.ZERO:
		hud.toast(Camp.seine(n, bait), 5.0)
		return
	p._face(out)
	p.busy_t = iso.player_model.act("net")
	var net := NetThrow.new()
	iso.add_child(net)
	get_tree().create_timer(AnglerPose.NET_RELEASE).timeout.connect(func(): Sfx.play("seine_throw_01", 0.6))
	get_tree().create_timer(AnglerPose.NET_IN - 1.0).timeout.connect(func(): Sfx.play("seine_lift_01", 0.6))
	net.landed.connect(func(): Sfx.play("splash_lure_big_01", 0.5))
	net.done.connect(func():
		hud.toast(Camp.seine(n, bait), 5.0)
		GameState.save_game())
	net.throw(iso.player_model, me + out * edge, me + out * (edge + 0.95), iso.ground_h(me.x, me.y), n)


## Square let go part way through a chop: stop walking up or swinging, nothing falls.
func _watch_chop() -> void:
	if not _chopping or overworld.player.holding_interact():
		return
	_chopping = false
	_chop_n += 1
	var p := overworld.player
	p.cancel_approach()
	p.busy_t = 0.0
	if view_3d:
		iso.player_model.cancel_chore()


func _world_happen(t: Dictionary, n := -1) -> void:
	if n >= 0:
		if n != _chop_n:
			return   # called off (see _watch_chop)
		_chopping = false
	_quiet_act = true
	var said := ""
	if String(t.kind) == "trap":
		var at: Vector2 = t.pos
		var ti: int = Camp.trap_near(Vector2i(at.floor()), 0)
		if ti >= 0:
			said = Camp.check_trap(ti, map_data.trap_bait)
	elif String(t.kind) in STORY_KINDS:
		said = Story.act(t)
		if Story.cart_held:
			overworld.player.carrying = Story.cart_carry_kind()
	else:
		said = HomeBase.act(t)
	_quiet_act = false
	if said != "":
		hud.toast(said, 2.5)


## Sleeping: fade to night and back, then say how long and what time it is.
func _on_slept(hours: float) -> void:
	fade.color.a = 1.0
	if WorldClock.season_for_day(WorldClock.day) != WorldClock.season or Story.lake_state(GameState.map_id) != Story.lake_now:
		# (or Onota's water dropped or came back up overnight) a new season while you slept: redraw the world in its colors (a reload, under
		# the black), then wake by the tent (_wake_into_season)
		GameState.save_game()
		explore.save_state()
		GameState.wake_at_camp = true
		Loading.show_fade(get_tree().reload_current_scene, true)   # (already black)
		return
	var tw := create_tween()
	tw.tween_interval(0.2)
	tw.tween_property(fade, "color:a", 0.0, 0.6)   # quick, so you see yourself still lying there
	hud.toast("You sleep %.0f hours. It's %s, day %d.%s" % [hours, WorldClock.time_text(), WorldClock.day,
			" Well rested: you'll tire less today." if Camp.is_well_rested() else ""] + Bounty.line(), 6.0)
	if home_in:
		home_in.wake()
	elif view_3d:
		# wake by the tent: a moment lying there, then getting up
		if GameState.woke_at != Vector2.INF:
			GameState.woke_at = Vector2.INF   # (at the lakehouse: right where you are)
		elif Camp.has_camp():
			overworld.player.position = LakeMap.tile_center(Camp.camp_tile) + Vector2(6, 6)
		overworld.player.busy_t = minf(iso.player_model.wake_up(), 6.0)
	_rescue_canoe()
	GameState.save_game()


## Back from the reload a new season needs: fade in by the tent, waking up.
func _wake_into_season() -> void:
	GameState.wake_at_camp = false
	fade.color.a = 1.0
	if GameState.inside:
		_go_inside()
		home_in.wake()
	elif GameState.woke_at != Vector2.INF:
		overworld.player.position = LakeMap.tile_center(_dry_tile(LakeMap.to_tile(GameState.woke_at)))
	elif Camp.has_camp():
		overworld.player.position = LakeMap.tile_center(Camp.camp_tile) + Vector2(6, 6)
	GameState.woke_at = Vector2.INF
	if view_3d and not home_in:
		overworld.player.busy_t = minf(iso.player_model.wake_up(), 6.0)
	create_tween().tween_property(fade, "color:a", 0.0, 0.8).set_delay(0.3)
	hud.toast("%s. It's %s, day %d.%s" % [WorldClock.season_text(), WorldClock.time_text(), WorldClock.day,
			" Well rested." if Camp.is_well_rested() else ""] + Bounty.line(), 6.0)


## What you wear, on the angler out in the world and the one in the side view.
func _dress_anglers() -> void:
	WornGear.dress(iso.player_model, GameState.worn)
	WornGear.dress(slice.angler, GameState.worn)
	if home_in:
		home_in.dress()


func _open_menu(m: MenuBase) -> void:
	if mode == Mode.MENU:
		return
	if m == help:
		help.view_text = LOOK_NAMES[look].to_lower()
	_menu_return = mode
	mode = Mode.MENU
	hud.visible = false   # the menus are full pages; the HUD would peek over them
	overworld.player.locked = true
	WorldClock.paused = true
	m.open()
	lessons.menu_opened(m)


func _on_menu_closed(m: MenuBase) -> void:
	mode = _menu_return
	hud.visible = true
	WorldClock.paused = false
	_grace = 0.2   # don't let the button that closed the menu also cast
	if m == cook_menu:
		Story.on_fire_menu()
	if m == shop or m == catch_popup:
		GameState.save_game()


func _on_cast_landed(origin: Vector2, landing: Vector2, in_boat: bool) -> void:
	mode = Mode.UNDERWATER
	overworld.set_active(false)
	underwater.render_3d = view_3d
	underwater.start(overworld.map, map_data, origin, landing, in_boat)
	if not in_boat and not overworld.map.frozen and Story.far_bass_due() and origin.distance_to(landing) >= overworld.player.cast_distance(1.0) * 0.6:
		underwater.stage_far_bass()
	if view_3d:
		slice.begin(underwater)
	_apply_views()


## The catch card, with the fish flopping in hand once it's out of the water.
func _show_catch() -> void:
	_open_menu(catch_popup)
	get_tree().create_timer(0.9).timeout.connect(func():
		if catch_popup.visible:
			Sfx.play("catch_flop_01", 0.8))
	# the little tune: a fish you've never had before, or your biggest of its kind
	var tune := "ui_new_species_01" if FishLog.caught_count(catch_popup.species.id) == 1 else "ui_personal_best_01" if catch_popup.personal_best else ""
	if tune != "":
		get_tree().create_timer(0.4).timeout.connect(func(): Sfx.play(tune, 0.45, 0.0))


func _on_underwater_finished(r: Dictionary) -> void:
	overworld.set_active(true)
	mode = Mode.OVERWORLD
	underwater.in_shack = false
	_grace = 0.25
	if r.result == "landed" and view_3d:
		iso.player_model.act("land")   # lifting the fish out while the catch card shows
	if r.result == "landed" and (r.species as FishSpecies).bait_lure != &"":
		# a baitfish caught on bread: into the bait bucket, not the creel or the fish log
		var bsp: FishSpecies = r.species
		GameState.add_tackle(bsp.bait_lure, 1)
		Story.on_live_bait()
		hud.toast("%s +1   (%d)" % [bsp.display_name, GameState.lure_count(bsp.bait_lure)], 3.0)
		return
	if r.result == "landed":
		var sp: FishSpecies = r.species
		var lure: LureData = r.lure
		var pb := FishLog.record_catch(sp.id, float(r.weight), float(r.length), lure.display_name)
		Story.on_catch(String(sp.id), String(r.get("legend", "")))
		if iso and iso.anglers:
			iso.anglers.note_catch()
		catch_popup.species = sp
		catch_popup.weight = float(r.weight)
		catch_popup.length = float(r.length)
		catch_popup.lure_name = lure.display_name
		catch_popup.personal_best = pb and FishLog.caught_count(sp.id) > 1
		catch_popup.legend = String(r.get("legend", ""))
		if r.has("legend") and Story.active() and GameState.at_home():
			# the moment stops like a photo, with the angler's line under it, then the card
			overworld.player.locked = true
			get_tree().create_timer(0.7).timeout.connect(func():   # (as the fish comes up out of the water)
				hud.freeze_frame(Story.LINES.bampy, BAMPY_FREEZE, func():
					overworld.player.locked = false
					_show_catch()))
			return
		_show_catch()
		if r.has("legend"):
			hud.toast(("You caught %s, the legend of the Swimming Hole!" if GameState.at_home() else "You caught %s!") % r.legend, 6.0)
	elif r.has("message"):
		hud.toast(String(r.message))
	if r.result == "snap" and r.has("weight"):
		Story.on_snap(float(r.weight))
	if r.result == "junk" and r.has("id"):
		Ambience.play("fish_jump", 0.8)   # it comes up out of the water
		# reeled-in junk goes in your haul for the dumpster (or onto the bank if the haul's full)
		if not HomeBase.pulled_from_water(String(r.id), String(r.junk), overworld.player.position / LakeMap.TILE):
			hud.toast("Haul full", 3.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if GameState.show_title or opening:
			return   # (nothing's happened since the last save, or the story hasn't started)
		GameState.save_game()
		explore.save_state()


## The angler, rendered again on its own over the filtered world so it stays crisp.
func _build_actor_pass() -> void:
	actor_vp = SubViewport.new()
	actor_vp.transparent_bg = true
	actor_vp.world_3d = get_viewport().find_world_3d()
	actor_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	actor_cam = Camera3D.new()
	actor_cam.cull_mask = Angler.LAYER | Angler.OCCLUDER
	# no fog on the angler: up close the haze only washes him out
	actor_cam.environment = Environment.new()
	actor_cam.environment.background_mode = Environment.BG_CLEAR_COLOR
	actor_cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	actor_cam.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	actor_vp.add_child(actor_cam)
	add_child(actor_vp)
	actor_rect = TextureRect.new()
	actor_rect.texture = actor_vp.get_texture()
	actor_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	actor_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	actor_rect.stretch_mode = TextureRect.STRETCH_SCALE
	actor_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actor_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# trees and buildings come through in pure magenta: cut them out, leaving only the
	# parts of the angler that nothing stands in front of
	var key := ShaderMaterial.new()
	key.shader = Shader.new()
	key.shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV);\n\tif (c.g < 0.03 && c.r > 0.25 && c.b > 0.25) { c.a = 0.0; }\n\tCOLOR = c;\n}\n"
	actor_rect.material = key
	post_layer.add_child(actor_rect)


## The pause menu's choices.
func _on_pause_request(what: String) -> void:
	match what:
		"journal":
			help.close()
			await get_tree().process_frame
			_open_menu(journal)
		"fish_log":
			help.close()
			await get_tree().process_frame
			_open_menu(fish_log)
		"look":
			set_look(LOOK_ORDER[(LOOK_ORDER.find(look) + 1) % LOOK_ORDER.size()])
			help.view_text = LOOK_NAMES[look].to_lower()
			help.refresh()
		"angler":
			help.close()
			await get_tree().process_frame
			_change_angler()
		"quit":
			GameState.save_game()
			explore.save_state()
			get_tree().quit()
		"menu":
			GameState.save_game()
			explore.save_state()
			if GameState.free_fish:
				Camp.set_enabled(GameState.career_camp_enabled)
				GameState.leave_free_fish()
				WorldClock.season_override = -1   # (back on the calendar)
			GameState.show_title = true
			Loading.show_fade(get_tree().reload_current_scene)


# ------------------------------------------------------------ main menu

func _show_title() -> void:
	title = TitleScreen.new()
	for id in GameState.unlocked_maps:
		if DB.maps.has(id):
			title.lakes.append([String(id), DB.maps[id].display_name])
	title.chosen.connect(_on_title_chosen)
	ui_root.add_child(title)
	ui_root.move_child(fade, -1)
	mode = Mode.MENU
	hud.visible = false
	overworld.player.locked = true
	WorldClock.paused = true
	iso.zoom = TitleScreen.CAM_ZOOM


func _on_title_chosen(what: String, arg: String) -> void:
	match what:
		"quit":
			get_tree().quit()
		"continue":
			if int(arg) != GameState.file:
				_open_file(int(arg))
				return
			_leave_title()
			if Story.auto_intro and not Story.intro_seen:
				play_opening()
			else:
				_welcome_back()
		"erased":
			_open_file(GameState.last_file(), true)
		"new":
			GameState.erase_file(int(arg))   # (an angler left from a story that never got going)
			if _loaded:
				_open_file(int(arg))   # (the pond behind the menu is another story's)
			else:
				GameState.inside = false
				GameState.use_file(int(arg))
				get_tree().call_group("angler", "restyle")
				_leave_title()
				if Story.auto_intro and not Story.intro_seen:
					play_opening()
				else:
					_open_menu(help)
		"free":
			GameState.career_camp_enabled = Camp.enabled
			GameState.inside = false
			GameState.enter_free_fish()   # (story-only rods go away: the default rods come out)
			Camp.set_enabled(false)
			GameState.show_title = false
			WorldClock.season_override = GameState.free_season
			if StringName(arg) != GameState.map_id or WorldClock.season_for_day(WorldClock.day) != WorldClock.season:
				GameState.map_id = StringName(arg)   # (a reload builds the lake in that season)
				WorldClock.paused = false
				Loading.show_fade(get_tree().reload_current_scene)
			else:
				_leave_title()
				hud.toast("Free Fish: %s, %s" % [map_data.display_name, WorldClock.season_text()])


## Switches to another save file: everything goes back to day one in memory, and the reload
## picks up what's in the file (nothing: a new story).
func _open_file(n: int, to_title := false) -> void:
	Loading.show_fade(func():
		GameState.reset_progress()
		GameState.use_file(n)
		GameState.show_title = to_title
		get_tree().reload_current_scene())


func _welcome_back() -> void:
	hud.toast("Welcome back to %s." % map_data.display_name + Bounty.line(), 5.0)
	if GameState.inside:
		_go_inside()


## Create an Angler from the pause menu: this story's angler, changed on the spot.
func _change_angler() -> void:
	if mode == Mode.MENU:
		return
	_menu_return = mode
	mode = Mode.MENU
	hud.visible = false
	overworld.player.locked = true
	WorldClock.paused = true
	_edit_angler(func(): _on_menu_closed(null))


func _edit_angler(then: Callable, must := false) -> void:
	var ed := AnglerEditor.new()
	ed.name = "AnglerEditor"
	ed.must = must
	ed.closed.connect(func():
		_dress_anglers()   # (gear is fitted to the build)
		then.call())
	ui_root.add_child(ed)
	ui_root.move_child(fade, -1)


func _leave_title() -> void:
	GameState.show_title = false
	title.leave()
	title = null
	_dress_anglers()   # (Create an Angler may have changed the build the gear is fitted to)
	Music.set_mode("game")
	mode = Mode.OVERWORLD
	hud.visible = true
	WorldClock.paused = false
	_grace = 0.4   # the button that picked shouldn't also cast
	create_tween().tween_property(iso, "zoom", 12.0, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# ------------------------------------------------------------ story mode

## Story thoughts: the first time you walk up to a story spot, a line in italics.
## Story mode: the canoe starts hidden in the woods (CANOE_AT) until it's found, then
## stays wherever it was left (on the water, or set down ashore).
func _place_story_canoe() -> void:
	var b := overworld.boat
	if not GameState.at_home():
		_place_rental()   # (another lake: the boatyard's boat, if you've rented one)
		return
	if not Story.active():
		return
	if b.kind != &"canoe":   # (your own boat's in the water at Turner; the canoe's the spare: _spare_boat)
		b.position = Story.jon_spot
		b.heading = Story.jon_heading
		b.ashore = false
		return
	if Story.canoe_in_bed:
		_canoe_off_map()   # (strapped in the truck bed, wherever the truck is)
		return
	if not Story.flag("canoe_found"):
		b.position = Story.CANOE_AT * LakeMap.TILE
		b.heading = 0.4
		b.ashore = true
	elif Story.canoe_spot != Vector2.INF:
		b.position = Story.canoe_spot
		b.heading = Story.canoe_heading
		b.ashore = Story.canoe_ashore


## A load puts you back where the save was made (GameState.saved_spot): on foot, in the
## boat, or with the canoe up on your shoulders. The boat goes back where it was too:
## a rental (still today's), or your own canoe taken out of the truck at another lake.
func _restore_spot() -> void:
	var s := GameState.saved_spot
	GameState.inside = false
	if s.is_empty() or StringName(s.get("map", "")) != GameState.map_id:
		return
	GameState.inside = bool(s.get("inside", false)) and GameState.at_home() and HomeBase.indoors() and not GameState.free_fish
	var p := overworld.player
	var b := overworld.boat
	var m := overworld.map
	var pos := Vector2(float(s.get("x", 0.0)), float(s.get("y", 0.0)))
	if not m.in_bounds(LakeMap.to_tile(pos)):
		return
	var bs: Array = s.get("boat", [])
	var boat_ok := bs.size() >= 5 and StringName(bs[4]) == b.kind
	if boat_ok and not GameState.at_home():
		if Story.jon_here():
			pass   # (your own jon boat, in the water here)
		elif GameState.has_rental():
			boat_ok = bool(s.get("rental", false)) and b.position.x > -1000.0
		elif _own_canoe_was_out():
			Story.canoe_in_bed = false   # (_place_rental put it back in the bed: it was out on the water)
		else:
			boat_ok = false
	elif boat_ok and b.position.x <= -1000.0:
		boat_ok = false   # (home: the canoe's in the truck bed)
	if boat_ok:
		b.position = Vector2(float(bs[0]), float(bs[1]))
		b.heading = float(bs[2])
		b.ashore = bool(bs[3])
		b.carried = false
		b.speed = 0.0
	if bool(s.get("in_boat", false)) and boat_ok and not b.ashore and not m.frozen:
		p.in_boat = true
		p.state = Player.State.BOAT
		p.position = b.position
	elif bool(s.get("carry_canoe", false)) and boat_ok and b.kind == &"canoe" and p.carrying == "":
		p.position = pos
		b.position = pos
		b.carried = true
		b.ashore = false
		p.carrying = "canoe"
		p.rod_stowed = true
	else:
		if boat_ok and not b.ashore and not _boardable(b.position):
			_to_berth(b)   # (left out of reach: back to the dock)
		p.position = LakeMap.tile_center(_dry_tile(LakeMap.to_tile(pos))) if not m.is_walkable(LakeMap.to_tile(pos)) else pos
		if not m.is_walkable(LakeMap.to_tile(p.position)):   # (saved out on ice that isn't there now)
			p.position = LakeMap.tile_center(m.player_start)


## The save was made at this lake with your own canoe out of the truck (not a rental).
func _own_canoe_was_out() -> bool:
	var s := GameState.saved_spot
	var bs: Array = s.get("boat", [])
	return Story.active() and not GameState.at_home() and StringName(s.get("map", "")) == GameState.map_id \
			and bs.size() >= 5 and StringName(bs[4]) == &"canoe" and not bool(s.get("rental", false))


## The nearest walkable tile to `t` (itself if it is), within four tiles.
func _dry_tile(t: Vector2i) -> Vector2i:
	var m := overworld.map
	if m.is_walkable(t):
		return t
	var best := t
	var bd := INF
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var n := t + Vector2i(dx, dy)
			if m.in_bounds(n) and m.is_walkable(n) and Vector2(dx, dy).length() < bd:
				bd = Vector2(dx, dy).length()
				best = n
	return best


## Away from home the lake's boat is the boatyard's: it waits at the ramp only on the day
## you've rented it, and is out of reach (off the map) otherwise.
func _place_rental() -> void:
	var b := overworld.boat
	if Story.jon_here():
		b.position = Story.jon_spot
		b.heading = Story.jon_heading
		b.ashore = false
	elif GameState.has_rental():
		_to_berth(b)
	else:
		b.position = Vector2(-4000, -4000)   # (or your own canoe, in the truck bed)
		if Story.active() and Story.truck_here() and not Story.canoe_in_bed and b.kind == &"canoe":
			Story.canoe_in_bed = true   # (taken out here, then the game reloaded: back in the bed)
	b.speed = 0.0


## The boat at the lake's dock (the map's boat_start), turned so the hull floats clear.
func _to_berth(b: Boat) -> void:
	b.position = LakeMap.tile_center(overworld.map.boat_start)
	b.ashore = false
	for h in [b.heading, PI, 0.0, PI * 0.5, -PI * 0.5]:
		if b._hull_ok(b.position, h):
			b.heading = h
			break


## Is there a boat of yours on the lake that Wayne could bring round to his dock?
func _boat_on_lake() -> bool:
	var b := overworld.boat
	return b.position.x > -1000.0 and not b.carried and not overworld.player.in_boat and not overworld.map.frozen


## The boat, waiting off the end of the lakehouse dock.
func _boat_to_lakehouse() -> void:
	var b := overworld.boat
	if not _boat_on_lake():
		return
	var at := Story.LAKEHOUSE_BERTH * LakeMap.TILE
	b.ashore = false
	b.speed = 0.0
	for h in [PI * 0.5, -PI * 0.5, 0.0, PI]:
		if b._hull_ok(at, h):
			b.position = at
			b.heading = h
			break
	if b.position != at:
		_nose_in(b, at)
	if Story.jon_here():
		Story.jon_spot = b.position
		Story.jon_heading = b.heading
	hud.toast("Boat's at the dock", 3.0)
	GameState.save_game()


## Left somewhere that's dry now the lake's been let down (or came back up): off the ramp.
func _refloat() -> void:
	var b := overworld.boat
	if GameState.map_id != Story.ONOTA or b.position.x <= -1000.0 or b.carried:
		return
	if b.ashore and not overworld.map.frozen and overworld.map.is_water(LakeMap.to_tile(b.position)):
		b.ashore = false   # (the canoe, set down on the ice, now it's gone)
	if b.ashore:
		return
	if not b._hull_ok(b.position, b.heading):
		_to_berth(b)
		if overworld.player.in_boat:
			overworld.player.position = b.position


## Turner is the one lake that can have two boats of yours on it: the canoe, and your own
## boat once you've launched it off the beach. `overworld.boat` is the one you're using or
## standing nearer; the other is the spare, a model left where it lies (IsoWorld.show_spare).
## {"kind", "pos" (map px), "heading", "ashore"}, or {} when there's no spare.
func _spare_boat() -> Dictionary:
	if not GameState.at_home() or not Story.jon_here():
		return {}
	if overworld.boat.kind == &"canoe":
		return {"kind": Story.hull, "pos": Story.jon_spot, "heading": Story.jon_heading, "ashore": false}
	if Story.canoe_in_bed:
		return {}
	if not Story.flag("canoe_found") or Story.canoe_spot == Vector2.INF:
		return {"kind": &"canoe", "pos": Story.CANOE_AT * LakeMap.TILE, "heading": 0.4, "ashore": true}
	return {"kind": &"canoe", "pos": Story.canoe_spot, "heading": Story.canoe_heading, "ashore": Story.canoe_ashore}


## Writes down where the live boat is, before it becomes the other one.
func _note_boat() -> void:
	var b := overworld.boat
	if not GameState.at_home() or not Story.active() or b.position.x <= -1000.0:
		return
	if b.kind == &"canoe":
		if Story.flag("canoe_found") and not Story.canoe_in_bed:
			Story.canoe_spot = b.position
			Story.canoe_heading = b.heading
			Story.canoe_ashore = b.ashore
	elif Story.jon_here():
		Story.jon_spot = b.position
		Story.jon_heading = b.heading


## Loading at Turner with your boat in the water: was the canoe the one in use at the save?
func _canoe_was_nearer() -> bool:
	var s := GameState.saved_spot
	var bs: Array = s.get("boat", [])
	return GameState.at_home() and not Story.canoe_in_bed and bs.size() >= 5 and StringName(bs[4]) == &"canoe" \
			and StringName(s.get("map", "")) == GameState.map_id


const SPARE_NEARER := 16.0   # px nearer the spare has to be before it becomes the live one
const SPARE_REACH := 112.0

func _spare_tick() -> void:
	var p := overworld.player
	var b := overworld.boat
	var s := _spare_boat()
	if not s.is_empty() and not p.in_boat and not p.driving and p.carrying == "" and not b.carried \
			and p.state == Player.State.WALK and mode == Mode.OVERWORLD:
		var d := p.position.distance_to(s.pos)
		if d < SPARE_REACH and d + SPARE_NEARER < p.position.distance_to(b.position):
			_swap_boat(s.kind)
			b.position = s.pos
			b.heading = s.heading
			b.ashore = s.ashore
			s = _spare_boat()
	if iso.show_spare(s) and Story.barrel == "canoe":
		Story.changed.emit()   # (the barrel riding in the canoe is drawn again in the right boat)


## Floats boat `b` in the nearest water to `at` (map px) that you can climb in from.
func _nose_in(b: Boat, at: Vector2) -> void:
	var best := INF
	var axle := Story.axle_spot() * LakeMap.TILE
	for y in range(-12, 13):
		for x in range(-12, 13):
			var q := at + Vector2(x, y) * 4.0
			var d := q.distance_to(at)
			if d >= best or q.distance_to(axle) < 18.0 or not _boardable(q):
				continue
			for h in [b.heading, b.heading + PI * 0.5, b.heading - PI * 0.5]:
				if b._hull_ok(q, h):
					best = d
					b.position = q
					b.heading = wrapf(h, -PI, PI)
					break


## Is there anywhere to stand that you could climb into a boat at `pos` (map px) from?
func _boardable(pos: Vector2) -> bool:
	return overworld.player.landing_spot(pos, Player.LANDING_REACH) != Vector2.INF


## Renting at the boatyard: the boat floats at the ramp straight away. Another kind than
## the one on the water (a canoe, or back to the jon boat) is swapped in place, and you
## can switch boats the same day (each rental is paid for).
func rent_boat(kind: StringName, price: int) -> bool:
	if GameState.has_rental() and GameState.rental == kind:
		hud.toast("You've already got the %s" % ("canoe" if kind == &"canoe" else "jon boat"), 2.5)
		return false
	if Story.fine_here() > 0:
		return false   # (Harry's said why)
	if Story.jon_here():
		hud.toast("Your own boat's in the water", 2.5)
		return false
	if overworld.player.in_boat or overworld.boat.carried:
		hud.toast("Bring the boat back first", 2.5)
		return false
	var own_canoe := Story.active() and not GameState.has_rental() and Story.truck_here() \
			and not Story.canoe_in_bed and overworld.boat.kind == &"canoe"
	if not GameState.rent_boat(kind, price):
		hud.toast("You need $%d" % price, 2.5)
		return false
	if own_canoe:
		Story.canoe_in_bed = true   # (your own canoe goes back in the truck bed)
	if kind != overworld.boat.kind:
		_swap_boat(kind)
	_place_rental()
	hud.toast("%s waiting at the ramp" % ("Canoe" if kind == &"canoe" else "Jon boat"), 4.0)
	GameState.save_game()
	return true


## The lake's boat becomes another kind, in place: the overworld boat and both 3D models.
func _swap_boat(kind: StringName) -> void:
	_note_boat()
	var b := overworld.boat
	b.setup(kind)
	b.carried = false
	b.ashore = false
	b.speed = 0.0
	iso.rebuild_boat()
	slice.rebuild_boat()


func _reload_under_fade() -> void:
	GameState.save_game()
	explore.save_state()
	Loading.show_fade(get_tree().reload_current_scene)


# ------------------------------------------------------------ the hand cart

## The parked cart, for a hold of Cross: from behind it, by the grip (story mode, any lake).
func _cart_near(at: Vector2) -> Dictionary:
	var p := overworld.player
	if p.in_boat or p.driving or p.carrying != "" or not Story.cart_here():
		return {}
	var grip := Story.cart_grip()
	if at.distance_to(grip) <= Story.CART_REACH or at.distance_to(Story.cart_spot) <= Story.CART_REACH * 0.8:
		return {"kind": "cart_grab", "label": "Push cart", "pos": grip}
	return {}


## Things you can do with your hands on the cart (Square): load it, gather, build.
const CART_TAP := ["barrel_load", "truck_part", "log", "stones", "sticks", "junk", "dump"]

func _cart_by_truck() -> bool:
	var p := overworld.player
	return Story.truck_here() and p.position.distance_to(Story.truck_spot() * LakeMap.TILE) <= (Story.TRUCK_REACH + 0.4) * LakeMap.TILE


func _facing_truck() -> bool:
	var p := overworld.player
	return p.facing.normalized().dot((Story.truck_spot() * LakeMap.TILE - p.position).normalized()) > 0.35


## Square while pushing the cart: what's there goes on it.
func _cart_use() -> void:
	var t := _pick()
	if not t.is_empty():
		_world_do(t)


## What holding Cross does while pushing, away from the truck: the load off (into the canoe
## beside it), or park it.
func _cart_down_label() -> String:
	match overworld.player.carrying:
		"logs":
			return "Unload"
		"barrel":
			return "Into canoe" if Story.canoe_by(Story.cart_spot) else "Set down"
		"cart_part":
			return "To truck" if Story.truck == "wreck" and Story.cart_spot.distance_to(Story.TRUCK_WRECK_AT) <= Story.DELIVER_REACH else "Set down"
	return "Park"


func _cart_down() -> void:
	var p := overworld.player
	var at := Story.cart_spot if Story.cart_spot != Vector2.INF else p.position / LakeMap.TILE
	match p.carrying:
		"logs":
			_logs_off(at)
		"barrel", "cart_part":
			hud.toast(Story.set_barrel_down(at), 2.5)
			p.carrying = Story.cart_carry_kind()
		_:
			Story.park_cart(at, p.facing.angle())
			p.carrying = ""
			hud.toast("Cart parked", 2.0)


## Tips the logs that won't fit in the pack off the cart, onto the ground beside it.
func _logs_off(at: Vector2) -> void:
	var p := overworld.player
	var n := HomeBase.cart_logs()
	if n <= 0:
		return
	var side := p.facing.orthogonal()
	for k in n:
		HomeBase._drop("log", at + side * (0.5 + 0.12 * (k % 3)) + p.facing * (0.15 * floorf(k / 3.0) - 0.15))
	HomeBase.pack.logs = int(HomeBase.pack.logs) - n
	HomeBase.changed.emit()
	HomeBase.world_changed.emit()
	p.carrying = Story.cart_carry_kind()
	hud.toast("%d logs off" % n, 2.0)


## Pushing the cart up to the truck: it goes in its slot (the barrel on it into the bed).
func _cart_into_truck() -> String:
	var p := overworld.player
	if p.carrying == "logs":
		return "Tip the logs off first"
	if p.carrying == "cart_part":
		return "Set the part down first"
	var said := "Cart in the truck"
	if p.carrying == "barrel":
		if Story.canoe_in_bed:
			return "The canoe's in the bed"
		Story.barrel_to_bed()
		said = "Barrel and cart in the truck"
	Story.cart_held = false
	Story.cart_in_truck = true
	p.carrying = ""
	Story.changed.emit()
	GameState.save_game()
	return said


## Out of its slot in the bed: your hands on it, ready to push.
func _cart_out_of_truck() -> void:
	var p := overworld.player
	Story.cart_in_truck = false
	Story.cart_moved(p.position / LakeMap.TILE + p.facing * Story.CART_AHEAD, p.facing.angle())
	Story.grab_cart()
	p.carrying = Story.cart_carry_kind()
	p.rod_stowed = true
	hud.toast("Cart out", 2.0)


## The barrel out of the bed (at home): down onto the cart with it if the cart's in its
## slot too, else onto the ground behind the tailgate.
func _barrel_out_of_bed() -> void:
	var p := overworld.player
	if Story.cart_in_truck:
		_cart_out_of_truck()
		hud.toast(Story.barrel_from_bed(_tailgate(), true), 2.5)
		p.carrying = Story.cart_carry_kind()
	else:
		hud.toast(Story.barrel_from_bed(_tailgate(), false), 2.5)


## Just behind the truck's tailgate (tiles).
func _tailgate() -> Vector2:
	var fwd := Vector2.from_angle(truck.heading) if truck else Vector2.from_angle(-Story.truck_yaw())
	return Story.truck_spot() - fwd * 1.3


## After a load: still pushing the cart if the save was made pushing it and you're back
## where it is; otherwise it (and anything on it) stays put where it was.
func _restore_cart() -> void:
	if not Story.active():
		return
	Story.ensure_cart()
	var p := overworld.player
	if not Story.cart_held:
		return
	var here: StringName = Story.cart_map if Story.cart_map != &"" else GameState.map_id
	var me := p.position / LakeMap.TILE
	if Story.cart_spot == Vector2.INF and here == GameState.map_id:
		Story.cart_moved(me + p.facing * Story.CART_AHEAD, p.facing.angle())   # (an old save)
	if here == GameState.map_id and not p.in_boat and not p.driving and me.distance_to(Story.cart_spot) < 1.6:
		p.carrying = Story.cart_carry_kind()
		p.rod_stowed = true
		return
	_let_go_cart(here == GameState.map_id)


## Not pushing it any more (a load somewhere else, the bus...): the cart stays where it
## stood and its load comes off there.
func _let_go_cart(here := true) -> void:
	Story.cart_held = false
	if here and Story.cart_spot != Vector2.INF:
		if Story.barrel == "carried":
			Story.set_barrel_down(Story.cart_spot)
		elif Story.cart_part != "":
			Story._set_part_down(Story.cart_spot)
		if HomeBase.cart_logs() > 0 and GameState.at_home():
			var n := HomeBase.cart_logs()
			for k in n:
				HomeBase._drop("log", Story.cart_spot + Vector2(0.3 + 0.12 * (k % 3), 0.15 * floorf(k / 3.0)))
			HomeBase.pack.logs = int(HomeBase.pack.logs) - n
			HomeBase.world_changed.emit()
	Story.changed.emit()


# ------------------------------------------------------------ the truck

## The drivable truck follows the story: on the map while it runs and is parked on this
## lake, gone otherwise (still a wreck, towed, or left at another lake). While you drive,
## where it is goes into the save.
func _sync_truck() -> void:
	var p := overworld.player
	if not Story.truck_here():
		if truck:
			if p.driving:
				p.get_out(true)   # (the truck is going away: out whatever)
			truck.queue_free()
			truck = null
			p.truck = null
		return
	if truck == null:
		truck = Truck.new()
		truck.map = overworld.map
		truck.position = Story.truck_spot() * LakeMap.TILE
		truck.heading = -Story.truck_yaw()
		truck.off_edge = _truck_off_edge
		truck.trailer_heading = Story.trailer_heading
		overworld.add_child(truck)
		p.truck = truck
	truck.grip = 0.72 if WorldClock.weather == &"rain" else 1.0
	var tr: Dictionary = Story.trip
	if Story.is_route(GameState.map_id) and tr.get("route", "") == String(GameState.map_id):
		if not bool(tr.flat) and float(tr.flat_x) > 0.0 and p.driving and _along_route() >= float(tr.flat_x):
			tr.flat = true   # (the tire goes partway along the road)
			hud.toast("Flat tire", 3.0)
			Story.thought.emit(Story.ROUTE_TEXT.flat)
			Story.changed.emit()
		truck.flat = bool(tr.flat) and not bool(tr.fixed)
	else:
		truck.flat = false
	if Story.towing() and not truck.towing:
		truck.trailer_heading = Story.trailer_heading   # (just hitched)
	truck.towing = Story.towing()
	if p.driving or absf(truck.speed) > 0.5:
		Story.park_truck(truck.position / LakeMap.TILE, -truck.heading)
		if truck.towing:
			Story.trailer_heading = truck.trailer_heading
	_lot_gate_tick()
	if truck.jackknifed:
		truck.jackknifed = false
		if _jack_t <= 0.0:
			hud.toast("Jackknifed. Pull forward", 2.0)
			_jack_t = 2.5
	_jack_t = maxf(0.0, _jack_t - get_process_delta_time())
	if p.driving != _was_driving:   # (climbing out starts the parking clock, driving off stops it)
		_was_driving = p.driving
		if p.driving:
			Story.on_drove_off()
		else:
			Story.on_parked()
	var tk := Story.ticket_tick(overworld.map)
	if tk != "":
		hud.toast(tk, 4.0)
	_no_road_t = maxf(0.0, _no_road_t - get_process_delta_time())


## Rolled off the map on a road: drive on to the lake that road leads to, or, if you
## don't know anywhere that way yet, the truck stops at the edge and you turn around.
func _truck_off_edge(edge: String) -> void:
	var dest := Story.truck_route(edge)
	if dest == &"" or not DB.maps.has(dest):
		truck.speed = 0.0
		truck.position -= Vector2.from_angle(truck.heading) * 4.0
		if _no_road_t <= 0.0:
			hud.toast("Nowhere you know out that way", 3.0)
			_no_road_t = 3.0
		return
	var gate: String = Story.OPPOSITE[edge]   # (you come in on the far side)
	if Story.is_route(GameState.map_id):
		Story.set_flag("drove_" + String(GameState.map_id))   # (driven it: skippable now)
		_drive(dest, gate, false)
		return
	if Story.is_route(dest):
		if Story.flag("drove_" + String(dest)):
			truck.speed = 0.0
			truck.position -= Vector2.from_angle(truck.heading) * 6.0
			_pending_route = dest
			_pending_gate = gate
			drive_menu.road_name = DB.maps[dest].display_name
			drive_menu.to_name = DB.maps[Story.ROUTES[dest][edge]].display_name
			_open_menu(drive_menu)
		else:
			_drive(dest, gate, false)
		return
	_drive(dest, gate)


## How far along a route map the truck is, in tiles from its Turner end (west, south, or
## east on the Mass Pike).
func _along_route() -> float:
	var t := truck.position / LakeMap.TILE
	if Story.ROUTES.get(GameState.map_id, {}).get("east", &"") == GameState.HOME_MAP:
		return overworld.map.width - t.x
	return t.x if overworld.map.width >= overworld.map.height else overworld.map.height - t.y


## The maps the roads off this one lead to (where the truck can drive off the edge).
func _road_dests() -> Array:
	var out: Array = []
	for edge in ["north", "south", "east", "west"]:
		var d := Story.truck_route(edge)
		if d != &"" and d != GameState.map_id and DB.maps.has(d) and not out.has(d):
			out.append(d)
	return out


var _pending_route: StringName = &""
var _pending_gate := ""

## "Skip the drive": straight to the lake at the end of the route on the drawn card. A
## flat tire can still happen on the way (it costs the time).
func _skip_route() -> void:
	var route := _pending_route
	var dest: StringName = Story.ROUTES[route][Story.OPPOSITE[_pending_gate]]
	var flat := randf() < float(Story.ROUTE_EVENTS.flat_tire[0]) * 0.3
	_drive(dest, _pending_gate, true, flat)


## The state ramp lot's gates: a warning before they shut on your truck, and word when
## you're at them and they're shut.
var _gate_said := -1
func _lot_gate_tick() -> void:
	var g := RampLot.gate(overworld.map)
	if g == Vector2.INF or not Story.active():
		return
	var h := WorldClock.hour()
	var inside := Story.truck_here() and RampLot.in_gated_lot(overworld.map, Story.truck_spot())
	if inside and h >= Story.LOT_HOURS.y - Story.LOT_WARN and h < Story.LOT_HOURS.y and _gate_said != WorldClock.day:
		_gate_said = WorldClock.day
		hud.toast("The ramp lot closes at 8", 4.0)
	if Story.lot_shut() and overworld.player.position.distance_to(g * LakeMap.TILE) < 3.5 * LakeMap.TILE:
		Story.think_once("lot_shut")


var _jack_t := 0.0
var _was_driving := false

## What holding Cross would move from where you stand: {what, label, pos}, or {}. Heavy
## things only: up with it, and down again the same way. The canoe (or the barrel in it),
## the cart, your boat off or onto the trailer, or what's in the truck bed, one thing at a
## time. In the water the boat goes off or on from anywhere beside the truck or trailer
## (you may not be able to wade back to the axle), and from beside the boat.
func _haul_near() -> Dictionary:
	var p := overworld.player
	if p.carrying == "canoe":   # (into the truck if that's what you're facing)
		if _load_canoe(true) and _facing_truck():
			return {"what": "canoe_in", "label": "Load", "pos": Story.truck_spot()}
		return {"what": "canoe_down", "label": "Launch" if p._launch_spot() != Vector2.INF else "Set down"}
	if p.pushing_cart():
		if p.carrying in ["cart", "barrel"] and _cart_by_truck() and _facing_truck():
			return {"what": "cart_in", "label": "Load", "pos": Story.truck_spot()}
		return {"what": "cart_down", "label": _cart_down_label()}
	if p.carrying != "":
		return {}
	var at: Vector2 = p.position / LakeMap.TILE
	var boat_at := overworld.boat.position / LakeMap.TILE
	var by_canoe := p.near_beached() or (p.near_boat() and overworld.boat.kind == &"canoe")
	var by_truck := _truck_gap(at) <= Truck.REACH
	var cart := _cart_near(at)
	if not cart.is_empty():
		var other := INF
		if by_canoe:
			other = _reach_score(p.boat_gap() / LakeMap.TILE, boat_at)
		elif by_truck:
			other = _reach_score(_truck_gap(at) / LakeMap.TILE, Story.truck_spot())
		if _reach_score(at.distance_to(cart.pos), Story.cart_spot) <= other:
			return {"what": "cart_grab", "label": cart.label, "pos": Story.cart_spot}
	if by_canoe:
		return {"what": "barrel_out", "label": "Barrel", "pos": boat_at} if Story.barrel == "canoe" else {"what": "canoe_up", "label": "Carry", "pos": boat_at}
	if _trailer_wet() and (by_truck or _trailer_gap(at) <= Truck.REACH or p.near_boat()):
		if Story.jon == "trailer":
			return {"what": "launch", "label": "Launch", "pos": Story.axle_spot()}
		if _load_boat(true):
			return {"what": "winch", "label": "Load boat", "pos": Story.axle_spot()}
	if by_truck:
		if Story.barrel == "bed" and GameState.at_home():
			return {"what": "bed_barrel", "label": "Barrel", "pos": _tailgate()}
		if TruckMenu.can_unload():
			return {"what": "bed_canoe", "label": "Canoe", "pos": _tailgate()}
		if Story.cart_in_truck:
			return {"what": "bed_cart", "label": "Cart", "pos": _tailgate()}
	return {}


func _haul_do(what: String) -> void:
	var p := overworld.player
	match what:
		"canoe_in":
			if _load_canoe():
				overworld.boat.carried = false
				p.carrying = ""
				Sfx.play("canoe_board_01", 0.5)
		"canoe_down":
			p._put_down_canoe()
		"cart_grab":
			_world_do({"kind": "cart_grab"})
		"cart_down":
			_cart_down()
		"cart_in":
			hud.toast(_cart_into_truck(), 2.5)
		"barrel_out":
			_world_do({"kind": "barrel_out"})
		"canoe_up":
			p._lift_canoe()
		"launch":
			_launch_boat()
		"winch":
			_load_boat()
		"bed_barrel":
			_barrel_out_of_bed()
		"bed_canoe":
			_unload_canoe()
		"bed_cart":
			_cart_out_of_truck()


## What holding Square does by the trailer: "board" your boat floating off the back of it
## (from anywhere beside the truck or trailer: they fill the ramp, so you may not get any
## nearer), "unhitch" or "hitch" (never with it under water), or "".
func _trailer_hold(at: Vector2) -> String:
	if not Story.trailer_here():
		return ""
	var gap := _trailer_gap(at)
	if minf(gap, _truck_gap(at)) <= Truck.REACH and _load_boat(true):
		return "board"
	if gap > Truck.REACH:
		return ""
	if Story.trailer_hitched:
		return "" if _trailer_wet() else "unhitch"
	return "hitch" if Story.can_hitch() else ""


## From a spot (tiles) to the side of the trailer, and of the truck (map px).
func _trailer_gap(at: Vector2) -> float:
	var mid := Story.tongue_spot() * LakeMap.TILE - Vector2.from_angle(Story.trailer_heading) * Truck.TRAILER_HALF_LEN
	return Truck.box_gap(at * LakeMap.TILE, mid, Story.trailer_heading, Truck.TRAILER_HALF_LEN, Truck.TRAILER_HALF_W)


func _truck_gap(at: Vector2) -> float:
	if not Story.truck_here():
		return INF
	return Truck.box_gap(at * LakeMap.TILE, Story.truck_spot() * LakeMap.TILE, -Story.truck_yaw(), Truck.HALF_LEN, Truck.HALF_W)


## The trailer's Square prompt, on foot beside it and away from the truck: all of it held.
func _trailer_near(at: Vector2) -> Dictionary:
	var p := overworld.player
	if p.in_boat or p.driving or p.carrying != "":
		return {}
	var hold := _trailer_hold(at)
	return {} if hold == "" else {"kind": "trailer", "label": hold.capitalize(), "trailer": hold, "pos": Story.axle_spot()}


## Is the trailer's axle far enough down a launch ramp, or out off any bank, to float the boat?
func _trailer_wet() -> bool:
	return Story.trailer_here() and (not overworld.map.frozen or Story.jon_here()) and (_on_launch_ramp() \
			or overworld.map.water_over(Story.axle_spot() * LakeMap.TILE) >= Story.LAUNCH_DEPTH)


func _on_launch_ramp() -> bool:
	return RampLot.past_shore(RampLot.ramps(overworld.map), Story.axle_spot()) >= Story.LAUNCH_WET


func _trailer_do(what: String) -> void:
	if what == "board":
		overworld.player._board()
		return
	if what == "":
		return
	if Story.trailer_hitched:
		Story.unhitch()
		hud.toast("Unhitched", 2.0)
	elif Story.can_hitch():
		Story.hitch()
		hud.toast("Trailer hitched", 2.0)
	else:
		return
	Sfx.play("rod_bail_close_01", 0.5)
	GameState.save_game()


## The boat ran onto a rock: a thump, and the prop pays for it if you were moving.
func _on_struck(_at: Vector2, hard: bool) -> void:
	var said := Story.on_rock(hard)
	if hard:
		Sfx.play("prop_strike_01", 0.9, 0.02)
		PadFX.rumble(0.6, 1.0, 0.45)
	else:
		Sfx.play("boat_aground_01", 0.5)
		PadFX.rumble(0.3, 0.2, 0.25)
	if said != "":
		hud.toast(said, 3.5)


## Your own boat slides off the trailer into the water behind it.
func _launch_boat() -> void:
	var b := overworld.boat
	if Story.fine_here() > 0:
		hud.toast("Pay your parking ticket first ($%d)" % Story.fine_here(), 3.0)
		return
	if not GameState.at_home() and b.kind == &"canoe" and not GameState.has_rental() and b.position.x > -1000.0:
		hud.toast("Put the canoe back in the truck first", 3.0)
		return
	if b.carried:
		hud.toast("Put the canoe down first", 2.5)
		return
	var h := Story.trailer_heading
	var spot := Vector2.INF
	var was_kind := b.kind
	if was_kind != Story.hull:
		_swap_boat(Story.hull)
	for k in [1.2, 1.5, 1.0, 1.8, 2.2]:   # (tiles back from the axle, clear of it but close enough to board)
		var q: Vector2 = (Story.axle_spot() - Vector2.from_angle(h) * k) * LakeMap.TILE
		if b._hull_ok(q, h):
			spot = q
			break
	if spot == Vector2.INF:
		if was_kind != Story.hull:
			_swap_boat(was_kind)
			if GameState.at_home():
				_place_story_canoe()   # (just as it lay)
		hud.toast("Not enough water behind it", 2.5)
		return
	GameState.rental = &""   # (a rental out today goes back to Harry)
	b.position = spot
	b.heading = h
	b.speed = 0.0
	b.ashore = false
	b.carried = false
	var docked := not _boardable(spot)
	if docked and (GameState.at_home() or not _on_launch_ramp()):   # (a beach has no dock: it's pulled in to the sand beside the trailer)
		docked = false
		_nose_in(b, spot)
	elif docked:
		_to_berth(b)   # (backed in deep: it would float off out of reach, so it's tied up at the dock)
	Story.jon = "water"
	Story.jon_map = GameState.map_id
	Story.jon_spot = b.position
	Story.jon_heading = b.heading
	Story.tick_step("trailer", "launch")
	if Story.hull == &"bass":
		Story.tick_step("bassboat", "launch")
	else:
		Story.think_once("jon_launched")
	Story.changed.emit()
	hud.toast("Boat's at the dock" if docked else "Boat's in", 2.5)
	GameState.save_game()


## Back on the trailer: it's on a ramp, in the water, with the boat floating behind it.
func _load_boat(dry := false) -> bool:
	var b := overworld.boat
	if not Story.jon_here() or b.kind != Story.hull or overworld.player.in_boat or not _trailer_wet():
		return false
	if b.position.distance_to(Story.axle_spot() * LakeMap.TILE) > Story.LOAD_REACH * LakeMap.TILE:
		return false
	if dry:
		return true
	Story.jon = "trailer"
	Story.jon_map = &""
	_canoe_off_map()   # (either boat: it's off the water now)
	if GameState.at_home() and not Story.canoe_in_bed:
		_swap_boat(&"canoe")   # (Turner: the canoe's still wherever you left it)
		_place_story_canoe()
	Story.changed.emit()
	Sfx.play("rod_bail_close_01", 0.5)
	hud.toast("Boat's on the trailer", 2.5)
	GameState.save_game()
	return true


## The truck's Square prompt, when you're on foot beside it (story mode, once it runs).
func _truck_near(at: Vector2) -> Dictionary:
	var p := overworld.player
	if p.in_boat or p.driving or p.carrying != "" or not Story.truck_here():
		return {}
	if _truck_gap(at) <= Truck.REACH:
		var hold := _trailer_hold(at)
		return {"kind": "truck", "label": "Get in", "pos": Story.truck_spot(), "trailer": hold}
	return {}


## On a drive (route map): a stand, a hitchhiker or something on the shoulder at a
## pull-off, or the flat tire to change beside the truck.
const ROUTE_REACH := 2.0

func _route_near(at: Vector2) -> Dictionary:
	var p := overworld.player
	if not Story.is_route(GameState.map_id) or p.driving or p.in_boat or p.carrying != "":
		return {}
	var tr: Dictionary = Story.trip
	if truck and bool(tr.get("flat", false)) and not bool(tr.get("fixed", false)):
		if at.distance_to(truck.position / LakeMap.TILE) <= Story.TRUCK_REACH:
			return {"kind": "truck_tire", "label": "Change tire", "pos": truck.position / LakeMap.TILE}
	var slot := 0
	for sp in overworld.map.spots:
		if sp.kind != "pulloff":
			continue
		var e := Story.trip_event_at(slot)
		var c := Story.route_stand_at(sp)
		slot += 1
		if e.is_empty() or e.kind == "flat_tire" or at.distance_to(c) > ROUTE_REACH:
			continue
		return {"kind": "route_" + String(e.kind), "label": Story.ROUTE_LABELS.get(e.kind, "Look"), "pos": c, "slot": slot - 1}
	return {}



func _route_do(t: Dictionary) -> void:
	var e := Story.trip_event_at(int(t.slot))
	if e.is_empty():
		return
	match String(e.kind):
		"bait_stand":
			var b: Array = Story.BAIT_STAND
			if not GameState.spend(int(b[2])):
				hud.toast("Can't afford it", 2.5)
				return
			GameState.add_tackle(b[0], int(b[1]))
			hud.thought(Story.ROUTE_TEXT.bait_sign, 5.0)
			hud.toast("Bought %d %s ($%d)" % [b[1], DB.lure(b[0]).display_name if DB.lure(b[0]) else String(b[0]), b[2]], 3.0)
		"farm_stand":
			var f: Array = Story.FARM_STAND
			if not GameState.spend(int(f[1])):
				hud.toast("Can't afford it", 2.5)
				return
			if not Camp.add_food(f[0]):
				GameState.add_cash(int(f[1]))
				hud.toast("No room for it", 2.5)
				return
			hud.thought(Story.ROUTE_TEXT.farm_sign, 5.0)
			hud.toast("Bought apples ($%d)" % f[1], 3.0)
		"hitchhiker":
			hud.thought(Story.ROUTE_TEXT.hitch_hello + " " + Story.ROUTE_TEXT.hitch_gift, 7.0)
			GameState.add_tackle(&"nightcrawlers", 3)
			e.done = true
		"find":
			Story.add_find("hubcap")
			e.done = true
	Story.changed.emit()
	GameState.save_game()


## Changing the flat on the shoulder: a quarter hour on your knees with the jack.
func _fix_flat() -> void:
	var p := overworld.player
	p.busy_t = 4.0
	WorldClock.advance(Story.FLAT_MIN)
	Story.trip.fixed = true
	get_tree().create_timer(4.0).timeout.connect(func():
		Story.thought.emit(Story.ROUTE_TEXT.flat_fixed)
		Story.changed.emit())


func _canoe_off_map() -> void:
	var b := overworld.boat
	b.position = Vector2(-4000, -4000)
	b.ashore = true
	b.carried = false
	b.speed = 0.0


## Square while carrying the canoe up to the truck: into the bed. (Not a boatyard canoe.)
func _load_canoe(dry := false) -> bool:
	var p := overworld.player
	if not Story.truck_here() or overworld.boat.kind != &"canoe":
		return false
	if p.position.distance_to(Story.truck_spot() * LakeMap.TILE) > (Story.TRUCK_REACH + 0.5) * LakeMap.TILE:
		return false
	if GameState.has_rental():
		if not dry:
			hud.toast("That's the boatyard's canoe", 2.5)
		return dry   # (trying says whose it is)
	if Story.barrel == "bed":
		if not dry:
			hud.toast("The barrel's in the bed", 2.5)
		return dry
	if dry:
		return true
	Story.canoe_in_bed = true
	_canoe_off_map()
	Story.changed.emit()
	hud.toast("Canoe in the truck", 2.5)
	GameState.save_game()
	return true


## The truck menu's "Take the canoe out": up on your shoulders, ready to carry to the water.
func _unload_canoe() -> void:
	if not TruckMenu.can_unload():
		return
	if overworld.boat.kind != &"canoe":
		_swap_boat(&"canoe")   # (the jon boat was the one out here last)
	var p := overworld.player
	Story.canoe_in_bed = false
	overworld.boat.position = p.position
	p._lift_canoe()
	Story.changed.emit()


## Driving to another lake: a short drive on the drawn card, and out by the truck there.
## Away from home the canoe can't stay behind, so it goes back in the bed.
func _drive(dest: StringName, gate := "", card_on := true, flat := false) -> void:
	if not Story.truck_here() or not DB.maps.has(dest):
		return
	if overworld.player.driving:
		overworld.player.get_out()   # (the reload puts you back at the wheel at the other end)
	var b := overworld.boat
	if not GameState.at_home() and not Story.canoe_in_bed and b.kind == &"canoe" and not GameState.has_rental():
		Story.canoe_in_bed = true
		overworld.player.carrying = ""
		overworld.player.in_boat = false
	mode = Mode.MENU
	overworld.player.locked = true
	var go := func():
		explore.save_state()
		GameState.save_game()   # (the home canoe's spot, while this is still home)
		GameState.travel_by_truck(dest)
		if gate != "":
			GameState.arrive_at = "truck_gate:" + gate   # (rolling in on that road, at the wheel)
		Story.drove_to(dest)
		GameState.save_game()
		get_tree().reload_current_scene()
	if not card_on:   # (onto or off a route map: the clock already ran while you drove)
		Loading.show_fade(go, false, true)
		return
	var card := BusRide.new()
	card.by_truck = true
	var far := BusMenu.far(GameState.map_id, dest)
	card.trip_text = ("About three hours in the truck" if far else "About half an hour in the truck") + (", plus a flat tire" if flat else "")
	card.from_end = BusMenu.END_OF.get(GameState.map_id, "New Bedford")
	card.stops = BusMenu.line_of(GameState.map_id, dest)
	card.to_name = DB.maps[dest].display_name
	WorldClock.advance((TruckMenu.FAR_MIN if far else TruckMenu.DRIVE_MIN) + (Story.FLAT_MIN if flat else 0.0))
	Loading.show_card(card, go)   # (the card is the loading screen: the truck rolls as the lake loads)


# ------------------------------------------------------------ the bus

const BUS_REACH := 1.6   # tiles from the stop's post

## The bus stop's timetable, when you're standing by one ("# spot bus_stop" in the map).
## The boatyard office's counter (the 'Gwam): rent a boat.
## A fire ring or your shelter beside you (on foot, hands free): Square opens cooking at
## the fire (CookMenu), a rest on the log beside it, or camp at the tent, rented tent or
## home (TentMenu). The nearer wins.
const FIRE_REACH := 1.4
const TENT_REACH := 1.6
const LOG_REACH := 0.75

## The fires, the nearest seat by one, the tents and your door: all of them in reach.
func _fires_near(at: Vector2) -> Array:
	if overworld.player.in_boat or overworld.player.carrying != "":
		return []
	var out: Array = []
	if GameState.at_home():
		var seat := {}
		var seat_d := LOG_REACH
		for g in HomeBase.all_rings():
			var c := HomeBase.ring_spot(g)
			if at.distance_to(c) <= FIRE_REACH:
				out.append({"kind": "fire", "label": "Fire", "pos": c})
			for s in HomeBase.log_seats(g):
				if at.distance_to(s.pos) <= seat_d:
					seat_d = at.distance_to(s.pos)
					seat = {"kind": "rest", "label": "Rest", "pos": s.pos, "face": s.face, "ring": g}
		if not seat.is_empty():
			out.append(seat)
	if Camp.has_camp() and at.distance_to(Camp.tent_spot()) <= TENT_REACH:
		var tent_home := HomeBase.has_home() and GameState.at_home() and Camp.camp_tile == HomeBase.home_tile and HomeBase.home_level >= 1
		out.append({"kind": "tent", "label": "Camp", "pos": Camp.tent_spot(), "yaw": HomeBase.home_yaw if tent_home else Camp.camp_yaw})
	if Camp.pup_pitched() and at.distance_to(Camp.pup_spot()) <= TENT_REACH:
		out.append({"kind": "tent", "label": "Camp", "pos": Camp.pup_spot(), "yaw": float(Camp.pup.get("yaw", 0.4))})
	if GameState.at_home() and HomeBase.indoors() and at.distance_to(HomeBase.home_at()) <= TENT_REACH:
		out = out.filter(func(t): return t.kind != "tent" or (t.pos as Vector2).distance_to(HomeBase.home_at()) > 0.6)
		out.append({"kind": "home_door", "label": "Inside", "pos": HomeBase.home_at()})
	return out


# ------------------------------------------------------------ inside your home

const DOOR_FADE := 0.18

## In at the door: a quick dip to black while the room is set up.
func _enter_home() -> void:
	if home_in or mode != Mode.OVERWORLD:
		return
	mode = Mode.MENU   # (nothing else starts while the door swings)
	overworld.player.locked = true
	Sfx.play("place_shop_door_01", 0.4)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, DOOR_FADE)
	tw.tween_callback(func():
		_go_inside()
		GameState.save_game())
	tw.tween_property(fade, "color:a", 0.0, DOOR_FADE * 1.6).set_delay(0.05)


func _go_inside() -> void:
	overworld.player.locked = true
	GameState.inside = true
	home_in = HomeInterior.new()
	home_layer.add_child(home_in)
	home_in.build(look, post.material)
	home_in.message.connect(func(t): hud.toast(t, 3.0))
	home_in.left.connect(_leave_home)
	home_in.slept.connect(_on_slept)
	home_in.changed.connect(GameState.save_game)
	home_in.list_wanted.connect(func(page: Callable):
		home_list.show_page(page)
		_open_menu(home_list))
	mode = Mode.INSIDE
	hud.show_tag = false
	hud.fishing = false
	hud.depth_label.text = ""
	_grace = 0.25
	_apply_views()


## Out of the door: standing in front of the shack, or where you went in if that's blocked.
func _leave_home() -> void:
	if mode != Mode.INSIDE:
		return
	mode = Mode.MENU
	Sfx.play("place_shop_door_01", 0.4)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, DOOR_FADE)
	tw.tween_callback(func():
		home_in.queue_free()
		home_in = null
		GameState.inside = false
		var p := overworld.player
		var out := Vector2(sin(HomeBase.home_yaw), cos(HomeBase.home_yaw))
		var step := HomeBase.home_at() + out * 1.15
		if overworld.map.is_walkable(LakeMap.to_tile(step * LakeMap.TILE)):
			p.position = step * LakeMap.TILE
		p.facing = out
		mode = Mode.OVERWORLD
		_grace = 0.3
		HomeBase.world_changed.emit()   # (the lantern in the window)
		_apply_views()
		GameState.save_game())
	tw.tween_property(fade, "color:a", 0.0, DOOR_FADE * 1.6).set_delay(0.05)


func _inside_tick() -> void:
	overworld.player.locked = true
	hud.set_prompts(home_in.prompts(), home_in.doing != HomeInterior.WALKING)
	hud.holding = {}
	hud.anchor = home_in.anchor()
	if _grace <= 0.0:
		_bite_button()
	if _grace > 0.0 or not home_in.idle():
		return
	if Input.is_action_just_pressed("tackle"):
		_open_menu(tackle)
	elif Input.is_action_just_pressed("pack"):
		_open_menu(pack_menu)
	elif Input.is_action_just_pressed("fish_log"):
		_open_menu(journal)
	elif Input.is_action_just_pressed("help"):
		_open_menu(help)


func _yard_near(at: Vector2) -> Dictionary:
	if overworld.player.in_boat or overworld.player.carrying != "":
		return {}
	for sp in overworld.map.spots:
		if sp.kind == "yard_office" and at.distance_to(sp.pos + Vector2(0, 1.9)) <= 1.4:
			return {"kind": "yard", "label": "Boatyard", "pos": sp.pos + Vector2(0, 1.5)}
	return {}


## A minnow trap's stake beside you (on foot, hands free): Square pulls it up and
## takes what's in it, same as Check in the camp menu.
func _trap_near(at: Vector2) -> Dictionary:
	if overworld.player.in_boat or overworld.player.carrying != "":
		return {}
	for tr in Camp.traps_here():
		var c: Vector2 = Vector2(tr.tile) + Vector2(0.5, 0.5)
		if at.distance_to(c) <= TRAP_REACH:
			return {"kind": "trap", "label": "Pick up", "pos": c}
	return {}


func _bus_stop_near(at: Vector2) -> Dictionary:
	if overworld.player.in_boat or overworld.player.carrying != "":
		return {}
	for sp in overworld.map.spots:
		if sp.kind == "bus_stop" and at.distance_to(sp.pos) <= BUS_REACH:
			return {"kind": "bus", "label": "Bus stop", "pos": sp.pos}
	return {}


## Where a lake's bus stop is (tiles), or the start tile when it has none.
func _bus_stop_at() -> Vector2:
	for sp in overworld.map.spots:
		if sp.kind == "bus_stop":
			return sp.pos
	return Vector2(overworld.map.player_start) + Vector2(0.5, 0.5)


## Catching the bus: wait for it, pay, an hour's ride on the drawn card, and off at the
## other lake's stop (a reload, since it's another map).
func _ride_bus(dest: StringName, depart: float) -> void:
	if depart < 0.0 or not GameState.spend(GameState.BUS_FARE):
		hud.toast("No bus for you right now", 2.5)
		return
	mode = Mode.MENU
	overworld.player.locked = true
	var card := BusRide.new()
	card.from_end = BusMenu.END_OF.get(GameState.map_id, "New Bedford")
	card.stops = BusMenu.line_of(GameState.map_id, dest)
	card.to_name = DB.maps[dest].display_name
	if BusMenu.far(GameState.map_id, dest):
		card.trip_text = "About four hours on the bus"
	Loading.show_card(card, func():   # (the card is the loading screen: the bus rolls as the lake loads)
		WorldClock.minutes = depart + BusMenu.ride_min(GameState.map_id, dest)
		explore.save_state()
		GameState.travel_to(dest)
		GameState.save_game()
		get_tree().reload_current_scene())


## Just off the bus (or back from renting a boat that needed the world rebuilt).
func _arrive() -> void:
	var how := GameState.arrive_at
	GameState.arrive_at = ""
	var m := overworld.map
	var gates: Dictionary = Story.TRUCK_GATES.get(GameState.map_id, {})
	var gate := how.trim_prefix("truck_gate:") if how.begins_with("truck_gate:") else ""
	if gate != "":
		how = "truck"
	var at := _bus_stop_at() if how == "bus" else Vector2(m.boat_start) + Vector2(0.5, 0.5)
	if how == "truck" and Story.truck_here():   # (out the driver's door)
		at = Story.truck_spot() + Vector2(0.0, -0.75).rotated(-Story.truck_yaw())
	if gate != "" and gates.has(gate) and Story.truck_here() and truck:
		# driving in on the road from that side of the map
		Story.park_truck(gates[gate][0], gates[gate][1])
		truck.position = Vector2(gates[gate][0]) * LakeMap.TILE
		truck.heading = -float(gates[gate][1])
		truck.trailer_heading = truck.heading   # (straight behind)
		Story.trailer_heading = truck.heading if Story.towing() else Story.trailer_heading
		at = gates[gate][0]
	var t := _dry_tile(LakeMap.to_tile(at * LakeMap.TILE))   # (nearest dry ground)
	overworld.player.position = LakeMap.tile_center(t)
	fade.color.a = 1.0
	create_tween().tween_property(fade, "color:a", 0.0, 0.8).set_delay(0.2)
	if gate != "" and gates.has(gate) and truck:
		overworld.player.get_in()
		truck.speed = 45.0
	if Story.is_route(GameState.map_id):   # onto the road: roll this drive's events
		var n := 0
		for sp in m.spots:
			if sp.kind == "pulloff":
				n += 1
		if Story.trip.get("route", "") != String(GameState.map_id) or gate != "":
			Story.roll_trip(GameState.map_id, n, float(maxi(m.width, m.height)))
		var w := String(Story.trip.weather)
		if w != "":
			WorldClock.set_weather(StringName(w))
			Story.thought.emit(Story.ROUTE_TEXT.fog if w == "foggy" else Story.ROUTE_TEXT.rain)
		hud.toast("%s. It's %s." % [map_data.display_name, WorldClock.time_text()], 4.0)
	elif how == "bus" or how == "truck":
		hud.toast("%s. It's %s." % [map_data.display_name, WorldClock.time_text()] + Bounty.line(), 6.0)
		if Story.active():
			Story.on_arrived(GameState.map_id)
	else:
		hud.toast("Your %s is at the ramp" % ("canoe" if overworld.boat.kind == &"canoe" else "jon boat"), 4.0)
	GameState.save_game()


## Story mode: a canoe you can't walk to (left on the water off an island, say, and the
## game reloaded with you back on shore) comes back to the dock, or to the water nearest
## you if the dock is out of reach too. Otherwise the save would be stuck.
func _rescue_canoe() -> void:
	var b := overworld.boat
	var p := overworld.player
	if not Story.active() or not Story.flag("canoe_found") or Story.canoe_in_bed or p.in_boat or b.carried or not GameState.at_home():
		return
	var m := overworld.map
	var start := LakeMap.to_tile(p.position)
	var seen := {start: true}
	var order: Array[Vector2i] = [start]
	var k := 0
	while k < order.size():
		var t: Vector2i = order[k]
		k += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = t + d
			if not seen.has(n) and m.in_bounds(n) and m.is_walkable(n):
				seen[n] = true
				order.append(n)
	var near := func(at: Vector2i) -> bool:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if seen.has(at + Vector2i(dx, dy)):
					return true
		return false
	if near.call(LakeMap.to_tile(b.position)):
		return   # you can get to it
	var to := Vector2i(-1, -1)
	if near.call(m.boat_start):
		to = m.boat_start
	else:
		for t in order:   # nearest shore you can walk to, by path
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if m.is_water(t + d) and m.depth_at_tile(t + d) >= b.draft_m:
					to = t + d
					break
			if to.x >= 0:
				break
	if to.x < 0:
		return
	b.position = LakeMap.tile_center(to)
	b.ashore = false
	b.speed = 0.0
	hud.toast(("%s back at the dock" if to == m.boat_start else "%s brought round") % ("Canoe" if b.kind == &"canoe" else "Boat"), 4.0)


## New goals, said one after another once you're back in the world: the goal and what to
## do first.
func _goal_news_tick() -> void:
	if _goal_news.is_empty() or hud.toasting() or _grace > 0.0:
		return
	var id: String = _goal_news.pop_front()
	if Story.goal_open(id):
		var next := Story.goal_next(id)
		hud.toast("New goal: " + Story.goal_label(id) + (" (%s)" % next if next != "" else ""), 5.0)


func _story_tick() -> void:
	if not Story.active():
		return
	Story.player_tile = overworld.player.position / LakeMap.TILE
	if overworld.player.in_boat and GameState.map_id == Story.LONG_POND:
		Story.tick_step("longpond", "launch")
	if overworld.player.in_boat and GameState.map_id == Story.ONOTA:
		Story.tick_step("onota", "launch")
	_sync_truck()
	_spare_tick()
	_cart_logs_tick()
	var thought := Story.poll()
	if thought != "":
		hud.thought(thought)


## More logs than the pack holds ride on the hand cart while you push it (slow, no
## casting, no boats) until you build with them or tip them off (Square-hold). And where
## the cart is while you push it goes into Story (for the save, and to leave it there).
func _cart_logs_tick() -> void:
	var p := overworld.player
	if not p.pushing_cart():
		if Story.cart_held and not p.driving:
			_let_go_cart()   # (let go some other way: it stays where it was)
		return
	var over := HomeBase.cart_logs() > 0
	if over and p.carrying == "cart":
		p.carrying = "logs"
	elif not over and p.carrying == "logs":
		p.carrying = "cart"
	Story.cart_moved(p.position / LakeMap.TILE + p.facing * Story.CART_AHEAD, p.facing.angle())


## The opening (a new story): the note on the kitchen table, the newspapers, the deeds
## counter, then Create an Angler, then the camera up over the pond and down to the bus stop
## you got off at.
func play_opening() -> void:
	overworld.player.position = LakeMap.tile_center(_dry_tile(LakeMap.to_tile(Story.START_AT * LakeMap.TILE)))
	overworld.player.facing = Vector2.DOWN
	opening = Opening.new()
	ui_root.add_child(opening)
	ui_root.move_child(fade, -1)
	mode = Mode.MENU
	hud.visible = false
	overworld.player.locked = true
	WorldClock.paused = true
	opening.make_angler.connect(func(): _edit_angler(opening.resume, true))
	opening.arrive.connect(_arrival)
	opening.finished.connect(_opening_done)
	opening.play()


## The scenes are done: back in the world, the camera rises over the pond and comes
## back down to the angler at the bus stop.
func _arrival() -> void:
	var c := iso.to3(Vector2(70, 160) * LakeMap.TILE)
	iso.cam_override = c
	iso.zoom = 62.0
	iso.camera.size = 62.0
	iso.yaw = -0.5
	var tw := create_tween()
	tw.tween_property(iso, "yaw", 0.25, 6.0).set_trans(Tween.TRANS_SINE)


func _opening_done() -> void:
	Story.intro_seen = true
	Story.set_flag("tips")   # (Lessons: only for stories begun with it)
	explore.add_hint_pin(Story.SHOP_AT, Story.SHOP_PIN)
	iso.cam_override = Vector3.INF
	if opening:
		opening.queue_free()
		opening = null
	iso.yaw = 0.0
	mode = Mode.OVERWORLD
	hud.visible = true
	WorldClock.paused = false
	_grace = 0.4
	create_tween().tween_property(iso, "zoom", 12.0, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	hud.toast("Goal: " + Story.goal_label(Story.current_goal()), 6.0)
	GameState.save_game()
