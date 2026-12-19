extends Node
## Wires the two views together: overworld -> cast -> underwater -> result.

enum Mode { OVERWORLD, UNDERWATER, MENU }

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
## What the paper map remembers: where you've been, your pins and pencil.
var explore: ExploreMap
var _menu_return: Mode = Mode.OVERWORLD
## The main menu, while it's up (over the pond, with the camera drifting).
var title: TitleScreen
var _loaded := false
var _grace := 0.0
const MAP_HOLD := 0.4   # seconds on Select that make it a hold (the camp menu, not the map)
var _map_held := -1.0    # how long Select has been down, -1 when it isn't

# Isometric 3D prototype: the same simulation drawn as a 3D scene.
const LOOK_NAMES := ["Plain 3D", "Painterly", "Soft pixel"]
const LOOK_ORDER := [1, 0]   # Painterly is the chosen look; Plain 3D kept for comparison
var iso: IsoWorld
var slice: IsoSlice
var population: FishPopulation
var camp_menu: CampMenu
var _motor_on := false
var _motor_warmup := 0.0
var fade: ColorRect
var post_layer: CanvasLayer
var actor_vp: SubViewport
var actor_cam: Camera3D
var actor_rect: TextureRect
var post: ColorRect
var power_meter: Control
var view_label: Label
var view_3d := true
var look := 1


func _ready() -> void:
	process_priority = 10   # after the 3D world has placed its camera this frame
	map_data = DB.maps[GameState.map_id]
	WorldClock.weather_table = map_data.weather_table
	WorldClock.base_water_temp = map_data.base_water_temp_f
	var loaded := GameState.load_game()
	WorldClock.sync_season()   # (the world below is built in this season's colors)

	overworld = Overworld.new()
	add_child(overworld)
	overworld.setup(map_data)
	overworld.cast_landed.connect(_on_cast_landed)
	overworld.toast.connect(func(t): hud.toast(t))
	overworld.shop_requested.connect(func(): _open_menu(shop))
	# the home base loop: what lies about to gather, the island's fire ring, the water's health
	HomeBase.setup(overworld.map)
	HomeBase.apply_water(map_data)
	Ambience.setup(overworld.map)
	overworld.player.world_action = func() -> Dictionary:
		var at: Vector2 = overworld.player.position / LakeMap.TILE
		var st := Story.nearest(at)   # (story mode's dam jam and barrel come first)
		return st if not st.is_empty() else HomeBase.nearest(at)
	overworld.player.set_down_barrel = Story.set_barrel_down
	Story.boat_ref = overworld.boat
	_place_story_canoe()
	overworld.player.world_do = _world_do
	HomeBase.milestone.connect(func(t): hud.toast(t, 6.0))
	HomeBase.stage_card.connect(func(k: int):
		var st: Array = Story.LINES.water[clampi(k - 1, 0, 4)]
		hud.stage_card(st[0], st[1]))
	explore = ExploreMap.new()
	explore.setup(map_data.id, overworld.map)
	if loaded:
		explore.load_state()   # (a new game starts with a blank sheet)
	Story.thought.connect(func(t: String): hud.thought(t, 6.0))
	Story.map_hint.connect(func(pos: Vector2, label: String):
		explore.add_hint_pin(pos, label)
		hud.toast("Marked on your map", 3.0))

	iso = IsoWorld.new()
	add_child(iso)
	iso.build(overworld)
	Camp.camp_moved.connect(iso.refresh_camp)
	Camp.traps_changed.connect(iso.refresh_traps)
	Camp.acted.connect(func(kind):
		if view_3d and not _quiet_act:
			overworld.player.busy_t = minf(iso.player_model.act(kind), 4.5))
	iso.refresh_camp()
	iso.refresh_traps()
	slice = IsoSlice.new()
	add_child(slice)
	slice.build(iso)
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
	# The angler, rendered again on its own over the filtered world so it stays crisp.
	if Angler.CRISP:
		_build_actor_pass()

	var uw_layer := CanvasLayer.new()
	uw_layer.layer = 1
	add_child(uw_layer)
	underwater = UnderwaterView.new()
	uw_layer.add_child(underwater)
	underwater.finished.connect(_on_underwater_finished)
	# The lake's fish live in the map, so every cast along the same line shows the same ones.
	population = FishPopulation.new()
	population.generate(overworld.map, map_data, WorldClock.day, WorldClock.season)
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
	help.request.connect(_on_pause_request)
	camp_menu = CampMenu.new()
	camp_menu.map = overworld.map
	camp_menu.map_data = map_data
	camp_menu.message.connect(func(t): hud.toast(t, 5.0))
	camp_menu.slept.connect(_on_slept)
	camp_menu.place.connect(_start_placing)
	fade = ColorRect.new()
	fade.color = Color(0.02, 0.02, 0.05, 0.0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fps := preload("res://scripts/ui/fps_counter.gd").new()
	fps.look_name = func() -> String: return LOOK_NAMES[look]
	ui_layer.add_child(fps)
	for m in [shop, tackle, pack_menu, journal, catch_popup, help, camp_menu, map_menu]:
		ui_root.add_child(m)
		m.closed.connect(_on_menu_closed.bind(m))
	ui_root.add_child(fade)

	overworld.set_active(true)
	set_view_3d(true)
	set_look(1)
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
	Story.entry_added.connect(func(_tab, _id): hud.journal_cue())
	Music.set_mode("menu" if GameState.show_title else "game")
	if GameState.wake_at_camp:
		_wake_into_season()
	elif GameState.show_title:
		_show_title()
	elif GameState.free_fish:
		hud.toast("Free Fish: %s, %s" % [map_data.display_name, WorldClock.season_text()])
	elif loaded:
		hud.toast("Welcome back to %s." % map_data.display_name)
	elif Story.auto_intro and not Story.intro_seen:
		play_opening()
	else:
		_open_menu(help)


func _process(dt: float) -> void:
	_grace = maxf(0.0, _grace - dt)
	_motor_sound(dt)
	_ambience()
	if mode != Mode.MENU:
		if Input.is_action_just_pressed("cycle_look"):
			set_look(LOOK_ORDER[(LOOK_ORDER.find(look) + 1) % LOOK_ORDER.size()])
			hud.toast("Look: " + LOOK_NAMES[look], 2.0)
		elif Input.is_action_just_pressed("time_skip"):
			WorldClock.minutes += 180.0
			hud.toast("Skipped ahead to " + WorldClock.time_text(), 2.0)
	WorldClock.fishing = mode == Mode.UNDERWATER
	_watch_chop()
	_apply_views()
	if view_3d and actor_vp:
		_sync_actor_camera()
	match mode:
		Mode.OVERWORLD:
			explore.update(overworld.player.position, overworld.player.in_boat, dt)
			_story_tick()
			if not overworld.player.in_boat and HomeBase.unload_at(LakeMap.to_tile(overworld.player.position)):
				hud.toast("Woodpile", 2.0)
			hud.set_prompts(overworld.prompts() if _placing == "" else PLACE_PROMPTS)
			hud.depth_label.text = _depth_readout()
			hud.show_tag = overworld.player.state == Player.State.AIM
			hud.fishing = false
			hud.anchor = iso.angler_screen_pos() if view_3d else Vector2.INF
			var idle := overworld.player.state in [Player.State.WALK, Player.State.BOAT]
			var map_btn := ""
			if idle and _grace <= 0.0 and _placing == "":
				map_btn = _map_button(dt)
			else:
				_map_held = -1.0
			if _placing != "":
				_update_placing()
			elif idle and _grace <= 0.0:
				if Input.is_action_just_pressed("tackle"):
					_open_menu(tackle)
				elif Input.is_action_just_pressed("pack"):
					_open_menu(pack_menu)
				elif Input.is_action_just_pressed("swap_rod") and overworld.player.state == Player.State.WALK and GameState.wearing(&"rod_quiver") and GameState.rod_choices().size() > 1:
					GameState.next_rod()
					iso.player_model.refresh_rod()
					Sfx.play("rod_bail_close_01", 0.5)
					hud.toast(GameState.rod().display_name, 2.0)
				elif map_btn == "map":
					_open_menu(map_menu)
				elif Input.is_action_just_pressed("fish_log") or (Input.is_action_just_pressed("cancel") and overworld.player.state == Player.State.WALK):   # (Circle on foot: nothing else uses it there)
					_open_menu(journal)   # the journal: goals, rumors, tips, finds and the fish log
				elif Input.is_action_just_pressed("help"):
					_open_menu(help)
				elif map_btn == "camp" or Input.is_action_just_pressed("camp"):
					camp_menu.tile = LakeMap.to_tile(overworld.player.position)
					camp_menu.in_boat = overworld.player.in_boat
					_open_menu(camp_menu)
				elif Input.is_action_just_pressed("drag_up"):
					GameState.set_drag(GameState.drag + 0.1)
				elif Input.is_action_just_pressed("drag_down"):
					GameState.set_drag(GameState.drag - 0.1)
			if mode == Mode.OVERWORLD:   # (a menu opened just above keeps the player locked)
				overworld.player.locked = _grace > 0.0
		Mode.UNDERWATER:
			hud.set_prompts(underwater.prompts())
			hud.depth_label.text = ""
			hud.show_tag = false
			hud.fishing = true
			hud.anchor = Vector2.INF
		Mode.MENU:
			hud.set_prompts([])
			if title:
				iso.yaw = wrapf(iso.yaw + dt * TitleScreen.CAM_DRIFT, -PI, PI)


## What the map button asks for this frame: "map", "camp" or "". On a pad a tap (as it
## comes up) is the map and a hold is the camp menu, for pads with no touchpad. The
## keyboard has its own camp key, so M opens the map straight away.
func _map_button(dt: float) -> String:
	if Input.is_action_just_pressed("map"):
		_map_held = 0.0 if GameInput.using_pad else -1.0
		return "" if GameInput.using_pad else "map"
	if _map_held < 0.0:
		return ""
	_map_held += dt
	if not Input.is_action_pressed("map"):
		_map_held = -1.0
		return "map"
	if _map_held >= MAP_HOLD:
		_map_held = -1.0
		return "camp"
	return ""


## The game always plays in 3D. The 2D top-down render stays only for test scripts
## (the player can no longer switch to it).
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
	(post.material as ShaderMaterial).set_shader_parameter("mode", m)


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
	get_viewport().disable_3d = not view_3d
	if iso.visible != view_3d:
		iso.visible = view_3d
	var iso_cam := view_3d and lake_shown
	if iso.camera.current != iso_cam:
		iso.camera.current = iso_cam
	slice.set_active(view_3d and not lake_shown)
	post_layer.visible = view_3d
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


## The jon boat's little outboard: a pull-start when you climb in, idle while you sit,
## the running loop rising in pitch and volume with speed. It goes quiet while you
## fish (the motor's cut) and when you step ashore.
func _motor_sound(dt: float) -> void:
	var p := overworld.player
	var aboard: bool = p.in_boat and overworld.boat.motor   # a paddled canoe has no motor to hear
	if aboard and not _motor_on:
		_motor_on = true
		_motor_warmup = 1.1
		Sfx.play("motor_small_start_01", 0.9, 0.02)
	elif not aboard:
		_motor_on = false
	_motor_warmup = maxf(0.0, _motor_warmup - dt)
	var running := _motor_on and mode != Mode.UNDERWATER and _motor_warmup <= 0.0
	var k := clampf(absf(overworld.boat.speed) / overworld.boat.max_speed, 0.0, 1.0) if running else 0.0
	Sfx.loop("motor_small_idle_loop", (1.0 - k) * 0.55 if running else 0.0)
	Sfx.loop("motor_small_run_loop", k * 0.4 if running else 0.0, 0.85 + 0.35 * k)   # open throttle no louder than idle


## The pond's ambience (autoload Ambience): off on the title, softer while fishing or
## in a menu, and told where the angler is so the riffle, frogs and fire carry.
func _ambience() -> void:
	var m := "game"
	if GameState.show_title:
		m = "off"
	elif mode == Mode.UNDERWATER:
		m = "fishing"
	elif mode == Mode.MENU:
		m = "menu"
	Ambience.set_mode(m)
	Ambience.update(overworld.player.position / LakeMap.TILE, overworld.player.in_boat)


## Placing a tent or a fire ring: a ghost of it stands a step ahead of the angler, green
## where it can go and red where it can't. Walk to move it, L1 / R1 to turn it, Cross to
## put it there, Circle to think better of it.
const PLACE_PROMPTS := [["move", "Move"], ["drag_up", "Turn"], ["cast", "Place"], ["cancel", "Back"]]
const PLACE_AHEAD := {"tent": 1.25, "ring": 1.0}   # tiles in front of the angler
const PLACE_TURN := PI / 8.0
var _placing := ""
var _place_yaw := 0.4


func _start_placing(kind: String) -> void:
	_placing = kind
	_place_yaw = Camp.camp_yaw if kind == "tent" else 0.0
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
	elif Input.is_action_just_pressed("cast"):
		if ok:
			place_here(spot)
		else:
			hud.toast("Not here", 1.5)


## Puts the thing being placed at `spot` (map tiles).
func place_here(spot: Vector2) -> void:
	var kind := _placing
	_stop_placing()
	if kind == "tent":
		if HomeBase.has_home() and HomeBase.home_level >= 1 and spot.distance_to(HomeBase.home_at()) < 1.2:
			Camp.pitch(HomeBase.home_tile)   # onto the platform at home
			Camp.acted.emit("place")
		else:
			Camp.pitch_at(spot, _place_yaw)
		hud.toast("Tent up", 2.0)
	else:
		HomeBase.build_ring_at(spot, _place_yaw)
	_grace = 0.3
	GameState.save_game()


## A thing to do in the world (Square): walk up to it and face it, play the chore, and
## let it happen at the right moment of the swing or the grab (the tree comes down on
## the last swing, a pickup goes from the ground as the hand gets there).
const CHORE_FOR := {"tree": "chop", "culvert": "chop", "dam_tree": "chop", "dam_log": "chop", "barrel_dig": "dig"}
const STAND_OFF := {"tree": 0.42, "dump": 0.8, "culvert": 0.0, "dam_tree": 0.42, "dam_log": 0.5, "barrel_dig": 0.5}   # tiles back from it
const HAPPEN_AT := {"chop": 0.92, "pickup": 0.45, "dig": 0.8}
const BAMPY_FREEZE := 5.0   # seconds the Bampy photo holds before the catch card
const STORY_KINDS := ["look", "dam_junk", "dam_tree", "dam_log", "barrel_dig", "barrel_wrap", "barrel_load"]   # how far into the chore it happens
var _quiet_act := false
## A chop under way (walking up, then swinging): Square must stay held until the tree
## comes down, or it's called off (_watch_chop). Bumped to cancel a pending one.
var _chop_n := 0
var _chopping := false


func _world_do(t: Dictionary) -> void:
	var p := overworld.player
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
		var length := iso.player_model.act(chore)
		p.busy_t = length
		get_tree().create_timer(length * float(HAPPEN_AT[chore])).timeout.connect(_world_happen.bind(t, mine if chopping else -1)))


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
	if String(t.kind) in STORY_KINDS:
		said = Story.act(t)
		if Story.barrel == "carried":
			overworld.player.carrying = "barrel"
	else:
		said = HomeBase.act(t)
	_quiet_act = false
	if said != "":
		hud.toast(said, 2.5)


## Sleeping: fade to night and back, then say how long and what time it is.
func _on_slept(hours: float) -> void:
	fade.color.a = 1.0
	if WorldClock.season_for_day(WorldClock.day) != WorldClock.season:
		# a new season while you slept: redraw the world in its colors (a reload, under
		# the black), then wake by the tent (_wake_into_season)
		GameState.save_game()
		explore.save_state()
		GameState.wake_at_camp = true
		get_tree().reload_current_scene.call_deferred()
		return
	var tw := create_tween()
	tw.tween_interval(0.2)
	tw.tween_property(fade, "color:a", 0.0, 0.6)   # quick, so you see yourself still lying there
	hud.toast("You sleep %.0f hours. It's %s, day %d." % [hours, WorldClock.time_text(), WorldClock.day], 5.0)
	if view_3d:
		# wake by the tent: a moment lying there, then getting up
		if Camp.has_camp():
			overworld.player.position = LakeMap.tile_center(Camp.camp_tile) + Vector2(6, 6)
		overworld.player.busy_t = minf(iso.player_model.wake_up(), 6.0)
	_rescue_canoe()
	GameState.save_game()


## Back from the reload a new season needs: fade in by the tent, waking up.
func _wake_into_season() -> void:
	GameState.wake_at_camp = false
	fade.color.a = 1.0
	if Camp.has_camp():
		overworld.player.position = LakeMap.tile_center(Camp.camp_tile) + Vector2(6, 6)
	if view_3d:
		overworld.player.busy_t = minf(iso.player_model.wake_up(), 6.0)
	create_tween().tween_property(fade, "color:a", 0.0, 0.8).set_delay(0.3)
	hud.toast("%s. It's %s, day %d." % [WorldClock.season_text(), WorldClock.time_text(), WorldClock.day], 5.0)


## What you wear, on the angler out in the world and the one in the side view.
func _dress_anglers() -> void:
	WornGear.dress(iso.player_model, GameState.worn)
	WornGear.dress(slice.angler, GameState.worn)


func _open_menu(m: MenuBase) -> void:
	if mode == Mode.MENU:
		return
	if m == help:
		help.view_text = LOOK_NAMES[look].to_lower()
	_map_held = -1.0
	_menu_return = mode
	mode = Mode.MENU
	hud.visible = false   # the menus are full pages; the HUD would peek over them
	overworld.player.locked = true
	WorldClock.paused = true
	m.open()


func _on_menu_closed(m: MenuBase) -> void:
	mode = _menu_return
	hud.visible = true
	WorldClock.paused = false
	_grace = 0.2   # don't let the button that closed the menu also cast
	if m == shop or m == catch_popup:
		GameState.save_game()


func _on_cast_landed(origin: Vector2, landing: Vector2, in_boat: bool) -> void:
	mode = Mode.UNDERWATER
	overworld.set_active(false)
	underwater.render_3d = view_3d
	underwater.start(overworld.map, map_data, origin, landing, in_boat)
	if view_3d:
		slice.begin(underwater)
	_apply_views()


func _on_underwater_finished(r: Dictionary) -> void:
	overworld.set_active(true)
	mode = Mode.OVERWORLD
	_grace = 0.25
	if r.result == "landed" and view_3d:
		iso.player_model.act("land")   # lifting the fish out while the catch card shows
	if r.result == "landed":
		var sp: FishSpecies = r.species
		var lure: LureData = r.lure
		var pb := FishLog.record_catch(sp.id, float(r.weight), float(r.length), lure.display_name)
		Story.on_catch(String(sp.id), String(r.get("legend", "")))
		catch_popup.species = sp
		catch_popup.weight = float(r.weight)
		catch_popup.length = float(r.length)
		catch_popup.lure_name = lure.display_name
		catch_popup.personal_best = pb and FishLog.caught_count(sp.id) > 1
		catch_popup.legend = String(r.get("legend", ""))
		if r.has("legend") and Story.active():
			# the moment stops like a photo, with the angler's line under it, then the card
			overworld.player.locked = true
			get_tree().create_timer(0.7).timeout.connect(func():   # (as the fish comes up out of the water)
				hud.freeze_frame(Story.LINES.bampy, BAMPY_FREEZE, func():
					overworld.player.locked = false
					_open_menu(catch_popup)))
			return
		_open_menu(catch_popup)
		if r.has("legend"):
			hud.toast("You caught %s, the legend of the Swimming Hole!" % r.legend, 6.0)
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
			get_tree().reload_current_scene()


# ------------------------------------------------------------ main menu

func _show_title() -> void:
	title = TitleScreen.new()
	title.has_save = _loaded
	title.save_summary = "Day %d  ·  $%d" % [WorldClock.day, GameState.cash]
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
			_leave_title()
			hud.toast("Welcome back to %s." % map_data.display_name)
		"new":
			GameState.show_title = false
			if _loaded:
				# start over: the save is erased and everything goes back to day one
				GameState.new_game()
				GameState.reset_progress()
				GameState.show_title = false
				get_tree().reload_current_scene()
			else:
				_leave_title()
				if Story.auto_intro and not Story.intro_seen:
					play_opening()
				else:
					_open_menu(help)
		"free":
			GameState.career_camp_enabled = Camp.enabled
			GameState.enter_free_fish()   # (story-only rods go away: the default rods come out)
			Camp.set_enabled(false)
			GameState.show_title = false
			WorldClock.season_override = GameState.free_season
			if StringName(arg) != GameState.map_id or WorldClock.season_for_day(WorldClock.day) != WorldClock.season:
				GameState.map_id = StringName(arg)   # (a reload builds the lake in that season)
				WorldClock.paused = false
				get_tree().reload_current_scene()
			else:
				_leave_title()
				hud.toast("Free Fish: %s, %s" % [map_data.display_name, WorldClock.season_text()])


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
	if not Story.active():
		return
	if not Story.flag("canoe_found"):
		b.position = Story.CANOE_AT * LakeMap.TILE
		b.heading = 0.4
		b.ashore = true
	elif Story.canoe_spot != Vector2.INF:
		b.position = Story.canoe_spot
		b.heading = Story.canoe_heading
		b.ashore = Story.canoe_ashore
	_rescue_canoe.call_deferred()   # (once the angler is where the load puts them)


## Story mode: a canoe you can't walk to (left on the water off an island, say, and the
## game reloaded with you back on shore) comes back to the dock, or to the water nearest
## you if the dock is out of reach too. Otherwise the save would be stuck.
func _rescue_canoe() -> void:
	var b := overworld.boat
	var p := overworld.player
	if not Story.active() or not Story.flag("canoe_found") or p.in_boat or b.carried:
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
	hud.toast("Canoe back at the dock" if to == m.boat_start else "Canoe brought round", 4.0)


func _story_tick() -> void:
	if not Story.active():
		return
	Story.player_tile = overworld.player.position / LakeMap.TILE
	var thought := Story.poll()
	if thought != "":
		hud.thought(thought)


## The opening (a new story): the note on the kitchen table, the newspapers, the deeds
## counter, then the walk in at the culvert and the camera up over the pond.
func play_opening() -> void:
	opening = Opening.new()
	ui_root.add_child(opening)
	ui_root.move_child(fade, -1)
	mode = Mode.MENU
	hud.visible = false
	overworld.player.locked = true
	WorldClock.paused = true
	opening.arrive.connect(_arrival)
	opening.finished.connect(_opening_done)
	opening.play()


## The scenes are done: back in the world, the camera rises over the pond and comes
## back down to the angler on the path.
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
