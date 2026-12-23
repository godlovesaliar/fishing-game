extends CanvasLayer
## Loading screens, and the world built a slice at a time behind them.
##
## main.gd builds the lake over several frames (`await Loading.step(f)` between pieces,
## `await Loading.breathe()` inside the long loops), so whatever is on screen keeps
## moving while it loads:
##   boot  the studio intros play over the top (StudioIntro); if they end first, a
##         black screen with a thin progress line waits for the rest
##   card  the drive / bus card: the little truck or bus rolls along the towns as the
##         lake loads, and arrives when it's ready (BusRide follows `progress`)
##   fade  a dark screen with the progress line (sleep into a new season, the main
##         menu, a route map, a rental that rebuilds the world)
## The tree is paused while a screen is up, so nothing in the half-built world runs.
## Tests never see any of this: no screen, no waiting, the world builds in one go.
##
## Heavy resources (the angler body and its textures, the animation clips, fish models,
## trees, boats) are kept loaded here once they've been loaded, so a reload doesn't read
## them off disk again; at boot they start loading on worker threads under the intros.
## `cache` keeps map-only results (ground heights, roads) between reloads of the same lake.

signal finished

const SHADE := Color(0.02, 0.02, 0.05)
const FADE_IN := 0.3
const FADE_OUT := 0.35
const QUICK := 0.5        # (fade times on a drive across a map edge: a quick dip, not a pause)
var _quick := false
## Milliseconds of building per frame before letting a frame draw. Under the intros
## less, so the video stays smooth; under a card or the dark screen, more.
const BUDGET_BOOT := 20
const BUDGET := 60
const BUDGET_DARK := 250   # (the boot after the intros: only the dark screen and its line to draw)
## Loaded on worker threads at boot and then kept: whole folders of the big models.
const WARM_DIRS := [
	"res://assets/models/angler/tex/",
	"res://assets/models/items/species/",
	"res://assets/models/trees/",
	"res://assets/models/boat/",
	"res://assets/models/reels/",
]

var active := false
var kind := ""            # "boot", "card" or "fade"
var progress := 0.0       # 0..1, how much of the world is built
## Results that depend only on the map, kept between reloads (IsoWorld fills it).
var cache := {}

var _is_test := OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script")
var _booted := false
var _root: Control
var _shade: ColorRect
var _bar: Control
var _card: Control
var _last_yield := 0
var _budget := BUDGET
var _keep := {}           # path -> Resource: never freed, so reloads are quick
var _warming: Array = []  # paths requested on threads, not yet collected
var _built := false


func _ready() -> void:
	layer = 120   # (under StudioIntro's 128, over everything in the game)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.make()   # (the drive card's lettering, as it had in the game's UI)
	add_child(_root)
	_shade = ColorRect.new()
	_shade.color = SHADE
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade.visible = false
	_root.add_child(_shade)
	_bar = Control.new()
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	_shade.add_child(_bar)
	if not _is_test and DisplayServer.get_name() != "headless":
		_boot_log()
		_warm_later()


## main.gd, first thing in _ready: is a load screen up (or is this the game starting)?
## Pauses the tree while it is. Returns true when the build should take its time.
func start_build() -> bool:
	_mark("main scene starts building")
	_built = false
	_flush_disk()   # (what was got ready ahead of time while you drove, now the screen is dark)
	_drop_prefetch()   # (the real build takes over; what's done so far stays in the cache)
	if _is_test:
		return false
	if not _booted:
		_booted = true
		_begin("boot")
		_shade.color = Color.BLACK
		_shade.visible = true
		_shade.modulate.a = 1.0
	if not active:
		return false
	progress = 0.0
	_last_yield = Time.get_ticks_msec()
	_budget = BUDGET_BOOT if kind == "boot" else BUDGET
	get_tree().paused = true
	get_tree().root.disable_3d = true   # (nothing to see under the screen; frames stay cheap)
	return true


## True while the world is still being built behind a screen.
func building() -> bool:
	return active and not _built


## Covers the screen with `card` (a BusRide), then calls `then` (which reloads).
func show_card(card: Control, then: Callable) -> void:
	if _is_test:
		card.queue_free()
		then.call()
		return
	_begin("card")
	if card.get_parent():
		card.get_parent().remove_child(card)
	_card = card
	_root.add_child(card)
	card.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(card, "modulate:a", 1.0, FADE_IN)
	tw.tween_callback(then)


## Covers the screen with the dark shade (at once if `now`, e.g. already faded to
## black), then calls `then` (which reloads).
func show_fade(then: Callable, now := false, quick := false) -> void:
	if _is_test:
		then.call()
		return
	_begin("fade")
	_quick = quick
	_shade.color = SHADE
	_shade.visible = true
	if now:
		_shade.modulate.a = 1.0
		then.call_deferred()
		return
	_shade.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_shade, "modulate:a", 1.0, FADE_IN * (QUICK if quick else 1.0))
	tw.tween_callback(then)


## Between two pieces of the build: note how far along it is, and let a frame draw
## if this frame has had its share.
func step(at: float) -> void:
	_mark("  step %.2f  (work so far %d ms)" % [at, _work_ms])
	progress = maxf(progress, clampf(at, 0.0, 1.0))
	_bar.queue_redraw()
	await breathe()


## Inside a long loop: lets a frame draw once this frame's share of time is used up.
## Returns at once (no frame) when nothing is loading.
func breathe() -> void:
	var budget := _budget
	var ahead := false
	if not active or _built:
		if not _prefetch_running:
			return
		budget = PREFETCH_BUDGET   # (getting the next lake ready while you drive: a sliver a frame)
		ahead = true
	elif kind == "boot" and not _intro_on():
		budget = BUDGET_DARK
	var spent := Time.get_ticks_msec() - _last_yield
	if spent < budget:
		return
	if not ahead:
		_work_ms += spent
	var gen := _prefetch_gen
	await get_tree().process_frame
	if ahead and gen != _prefetch_gen:
		await _never   # (a lake got ready ahead, dropped for a real load: it stops here for good)
	_last_yield = Time.get_ticks_msec()


## main.gd, once the world is built: a couple of frames for the new shaders to compile
## out of sight, then the screen lifts (the card first finishes its trip).
func built() -> void:
	_mark("world built (work %d ms; the rest was frames drawn in between)" % _work_ms)
	_built = true
	if not _is_test:
		_prefetched["%s:%d" % [GameState.map_id, WorldClock.season]] = true
	progress = 1.0
	_bar.queue_redraw()
	_collect_warm(false)
	if not active:
		return
	_flush_disk()   # (still under the load screen)
	get_tree().root.disable_3d = false   # (the warm-up frames below draw it, out of sight)
	var si := get_node_or_null("/root/StudioIntro")
	var intro_on: bool = si != null and si.has_method("running") and si.running()
	get_tree().paused = intro_on   # (the intros keep it paused till they end)
	for i in 3:
		await get_tree().process_frame
	if kind == "card" and is_instance_valid(_card) and _card.has_signal("done"):
		if not _card.get("arrived"):
			await _card.done
	if kind == "boot" and intro_on:
		_shade.visible = false   # (StudioIntro is on top; it lifts itself when it ends)
		_end()
		return
	var what: CanvasItem = _card if kind == "card" and is_instance_valid(_card) else _shade
	var tw := create_tween()
	tw.tween_property(what, "modulate:a", 0.0, FADE_OUT * (QUICK if _quick and kind == "fade" else 1.0))
	await tw.finished
	_end()


var _work_ms := 0
var _intro_node: Node = null
var _intro_was := false


## Whether the studio intros are still playing (the boot's budget is small under them).
func _intro_on() -> bool:
	if _intro_node == null:
		_intro_node = get_node_or_null("/root/StudioIntro")
	var on: bool = _intro_node != null and _intro_node.has_method("running") and _intro_node.running()
	if _intro_was and not on:
		_mark("intros ended")
	_intro_was = on
	return on


func _begin(k: String) -> void:
	kind = k
	_work_ms = 0
	_quick = false
	active = true
	progress = 0.0
	if is_instance_valid(_card):
		_card.queue_free()
	_card = null


func _end() -> void:
	active = false
	kind = ""
	_shade.visible = false
	_shade.modulate.a = 1.0
	if is_instance_valid(_card):
		_card.queue_free()
	_card = null
	finished.emit()


## The thin progress line along the bottom of the dark screen.
func _draw_bar() -> void:
	var s := _bar.size
	if s.x <= 0.0:
		return
	var w := s.x * 0.3
	var r := Rect2(s.x * 0.5 - w * 0.5, s.y - 22.0, w, 2.0)
	_bar.draw_rect(r, Color(1, 1, 1, 0.12))
	_bar.draw_rect(Rect2(r.position, Vector2(w * progress, r.size.y)), Color(1, 1, 1, 0.55))


func _process(_dt: float) -> void:
	if active:
		_bar.queue_redraw()
	if not _warming.is_empty():
		_collect_warm(false)


# ------------------------------------------------------------ keeping resources

## Once the first frames (and the first intro frame) are up: nothing competes with them.
func _warm_later() -> void:
	while not _booted:   # (wait for main.tscn: its scripts compile on a thread under the intros)
		await get_tree().process_frame
	for i in 3:
		await get_tree().process_frame
	_warm()


## Starts the big models loading on worker threads (they finish under the intros).
func _warm() -> void:
	var paths: Array = []
	for dir in WARM_DIRS:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for f in ResourceLoader.list_directory(dir):
			if f.ends_with("/"):
				continue
			var p: String = dir + f
			if ResourceLoader.exists(p):
				paths.append(p)
	# the angler: the saved body, the rig and its clips
	var look_script = load("res://scripts/iso/angler_look.gd")
	var model_script = load("res://scripts/iso/angler_model.gd")
	var angler_script = load("res://scripts/iso/angler.gd")
	if look_script and model_script:
		var look: Dictionary = look_script.current()
		paths.append(model_script.path_of("%s_%s" % [look.get("body", "m"), look.get("build", "normal")]))
		paths.append(model_script.ROD)
	if angler_script:
		paths.append(angler_script.RIG)
		for key in angler_script.ANIMS:
			paths.append(angler_script.BASE + String(angler_script.ANIMS[key][0]))
	for p in paths:
		if _keep.has(p) or not ResourceLoader.exists(p):
			continue
		if ResourceLoader.load_threaded_request(p, "", true) == OK:
			_warming.append(p)


## Picks up what the threads finished (all of it, waiting, when `wait`).
func _collect_warm(wait := true) -> void:
	for p in _warming.duplicate():
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_LOADED or (wait and st == ResourceLoader.THREAD_LOAD_IN_PROGRESS):
			var r := ResourceLoader.load_threaded_get(p)
			if r:
				_keep[p] = r
			_warming.erase(p)
		elif st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_warming.erase(p)


## Loads `path` and keeps it for good (later reloads find it already in memory).
func keep(path: String) -> Resource:
	if _keep.has(path):
		return _keep[path]
	var r := load(path)
	if r:
		_keep[path] = r
	return r


# ------------------------------------------------------------ boot timing (editor runs only)

## Where the time goes at startup, written to load_timing.txt in the project folder
## when the game is run from the editor (F5), a few seconds after the world is built.
var _log := PackedStringArray()
var _frames_seen := 0
var _video_seen := false


func _boot_log() -> void:
	if not OS.has_feature("editor"):
		return
	_mark("Loading autoload ready (everything before this is engine start + earlier autoloads)")
	get_tree().node_added.connect(_on_node_added)
	RenderingServer.frame_post_draw.connect(_on_drawn)
	await finished
	_mark("load screen lifted")
	await get_tree().create_timer(3.0, true, false, true).timeout
	var f := FileAccess.open("res://load_timing.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_log) + "\n")
	get_tree().node_added.disconnect(_on_node_added)
	if RenderingServer.frame_post_draw.is_connected(_on_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_drawn)


func _mark(what: String) -> void:
	if OS.has_feature("editor"):
		_log.append("%7d ms  %s" % [Time.get_ticks_msec(), what])


func _on_node_added(n: Node) -> void:
	if n.get_parent() == get_tree().root:
		_mark("added to root: " + String(n.name))


func _on_drawn() -> void:
	_frames_seen += 1
	if _frames_seen <= 3:
		_mark("frame %d drawn" % _frames_seen)
	if not _video_seen:
		var si := get_node_or_null("/root/StudioIntro")
		var vp = si.get("_player") if si else null
		if vp and vp.is_playing() and vp.get_video_texture() and vp.get_video_texture().get_width() > 0:
			_video_seen = true
			_mark("first intro video frame drawn")


# ------------------------------------------------------------ getting the next lake ready

## While you drive, the lakes your roads lead to (the route map, the lake at its far end)
## get their ground, terrain, roads and woods worked out ahead, a few ms a frame
## (IsoWorld.prefetch into `cache`), so crossing the map edge loads only what's left.
const PREFETCH_BUDGET := 3
var _prefetch_queue: Array = []
var _prefetch_running := false
var _prefetch_stop := false
var _prefetched := {}      # "map id:season" -> true: ready (or built this session)
var _prefetch_gen := 0
var _prefetch_w: Node = null
signal _never


## A load starts: whatever is being got ready ahead stops where it is (its last finished
## pieces stay in the cache) and its half-built world goes.
func _drop_prefetch() -> void:
	_prefetch_stop = true
	_prefetch_queue.clear()
	if _prefetch_running:
		_prefetch_gen += 1
		_prefetch_running = false
		if is_instance_valid(_prefetch_w):
			_prefetch_w.free()
		_prefetch_w = null


## main.gd, every second or so while you're at the wheel: the maps the roads lead to.
func prefetch(ids: Array) -> void:
	if _is_test or active:
		return
	for id in ids:
		if not _prefetched.has("%s:%d" % [id, WorldClock.season]) and not _prefetch_queue.has(id):
			_prefetch_queue.append(id)
	if not _prefetch_running and not _prefetch_queue.is_empty():
		_run_prefetch()


## How often a build loop should call breathe(): every `n` rows normally, every `ahead`
## while getting a lake ready ahead of time (a few ms a frame, or the drive stutters).
func every(n: int, ahead := 1) -> int:
	return ahead if _prefetch_running and not active else n


func prefetch_stopped() -> bool:
	return _prefetch_stop


func _run_prefetch() -> void:
	_prefetch_running = true
	_prefetch_stop = false
	while not _prefetch_queue.is_empty() and not _prefetch_stop:
		var id: StringName = StringName(_prefetch_queue.pop_front())
		var key := "%s:%d" % [id, WorldClock.season]
		if _prefetched.has(key) or not DB.maps.has(id):
			continue
		var w: Node = load("res://scripts/iso/iso_world.gd").new()
		_prefetch_w = w
		_last_yield = Time.get_ticks_msec()
		await w.prefetch(DB.maps[id])
		_prefetch_w = null
		w.free()
		_prefetched[key] = true
	_prefetch_running = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for v in cache.values():   # (kept nodes out of the tree: IsoWorld's houses)
			if v is Dictionary and v.has("nodes"):
				for n in v.nodes:
					if is_instance_valid(n):
						n.free()

# ------------------------------------------------------------ kept on disk between runs

## The slow pieces of a lake's build (ground, terrain, woods, houses, roads, shore plants,
## stones) are also saved under user://load_cache, so the next start of the game finds them
## instead of working them out again. A change to the scripts that make them, or to the
## map, makes them out of date (STAMP_FILES, and each piece's own map key).
const DISK_DIR := "user://load_cache/"
const STAMP_FILES := ["res://scripts/iso/iso_world.gd", "res://scripts/iso/iso_trees.gd",
		"res://scripts/iso/town_kit.gd", "res://scripts/iso/pond_content.gd",
		"res://autoload/home_base.gd", "res://scripts/iso/season_look.gd",
		"res://scripts/overworld/lake_map.gd", "res://autoload/loading.gd"]
var _stamp := -1
var _to_save: Array = []   # [name, value]: written while a load screen is up


## A kept piece: from this run, or from the disk. Empty when there's none.
func kept(name: String) -> Dictionary:
	if cache.has(name):
		return cache[name]
	if _is_test:
		return {}
	var path := _disk_path(name)
	if not FileAccess.file_exists(path):
		return {}
	var raw = bytes_to_var(FileAccess.get_file_as_bytes(path))
	if not (raw is Dictionary) or raw.get("stamp", -2) != _code_stamp():
		return {}
	var v = _decode(raw.get("v"))
	if not (v is Dictionary):
		return {}
	cache[name] = v
	return v


## Keeps a piece for this run and, on the next load screen's quiet moment, on disk.
func keep_put(name: String, v: Dictionary) -> void:
	cache[name] = v
	if not _is_test:
		_to_save.append([name, v])
		if active:
			_flush_disk()


func _flush_disk() -> void:
	if _to_save.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(DISK_DIR)
	var t0 := Time.get_ticks_msec()
	var jobs := _to_save
	_to_save = []
	for job in jobs:
		var name: String = job[0]
		var bytes := var_to_bytes({"stamp": _code_stamp(), "v": _encode(job[1], name, [0])})
		var path := _disk_path(name)
		WorkerThreadPool.add_task(func():
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f:
				f.store_buffer(bytes))
	_mark("  saved %d pieces for next time (%d ms)" % [jobs.size(), Time.get_ticks_msec() - t0])


func _disk_path(name: String) -> String:
	return DISK_DIR + name.replace(":", "_").replace("/", "_") + ".bin"


func _code_stamp() -> int:
	if _stamp == -1:
		var parts: Array = [Engine.get_version_info().hex]
		for f in STAMP_FILES:
			parts.append(FileAccess.get_modified_time(f))
		if not OS.has_feature("editor"):
			parts.append(FileAccess.get_modified_time(OS.get_executable_path()))
		_stamp = hash(parts)
	return _stamp


## Meshes become their arrays, nodes a saved scene; the rest goes as it is.
func _encode(v, name: String, n: Array):
	if v is PrimitiveMesh:
		return {"__mesh__": [[Mesh.PRIMITIVE_TRIANGLES, (v as PrimitiveMesh).get_mesh_arrays()]]}
	if v is Mesh:
		var surfs: Array = []
		for i in (v as Mesh).get_surface_count():
			surfs.append([(v as Mesh).surface_get_primitive_type(i), (v as Mesh).surface_get_arrays(i)])
		return {"__mesh__": surfs}
	if v is Node:
		var root: Node = v
		_own(root, root)
		var ps := PackedScene.new()
		if ps.pack(root) != OK:
			return null
		n[0] += 1
		var path := DISK_DIR + name.replace(":", "_") + "_%d.scn" % n[0]
		ResourceSaver.save(ps, path)
		return {"__scene__": path}
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = _encode(v[k], name, n)
		return out
	if v is Array and not (v as Array).is_typed():
		var out2: Array = []
		for x in v:
			out2.append(_encode(x, name, n))
		return out2
	if v is Object:
		return null
	return v


func _decode(v):
	if v is Dictionary:
		if v.has("__mesh__"):
			var m := ArrayMesh.new()
			for s in v["__mesh__"]:
				m.add_surface_from_arrays(s[0], s[1])
			return m
		if v.has("__scene__"):
			var ps = load(v["__scene__"]) if ResourceLoader.exists(v["__scene__"]) else null
			return ps.instantiate() if ps is PackedScene else null
		var out := {}
		for k in v:
			out[k] = _decode(v[k])
		return out
	if v is Array and not (v as Array).is_typed():
		var out2: Array = []
		for x in v:
			out2.append(_decode(x))
		return out2
	return v


func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		if c.scene_file_path == "":   # (a model's own insides are saved with it)
			_own(c, root)
