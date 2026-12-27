class_name BusMenu
extends MenuBase
## The timetable posted at a bus stop: where the bus goes, when the next one comes, and
## a ride for $5 (GameState.BUS_FARE). The route is the real SRTA/GATRA Wareham-New Bedford
## Connection, with its real times; the ride takes an hour (main.gd plays it).

signal ride(dest: StringName, depart_min: float)
## Waiting out the night on the bench for the first bus (a poor night's sleep: Camp.BENCH_SHELTER).
signal doze

## Departures (minutes after midnight) by the end of the line you're at. Turner Pond is
## on the New Bedford end; the 'Gwam is at the Wareham end.
const FROM_NEW_BEDFORD := [450.0, 570.0, 840.0, 960.0]    # 7:30, 9:30, 2:00, 4:00
const FROM_WAREHAM := [510.0, 630.0, 900.0, 1020.0]       # 8:30, 10:30, 3:00, 5:00
const RIDE_MIN := 60.0
const FAR_MIN := 240.0   # out to Pittsfield, changing in Springfield
const STOPS := ["New Bedford", "Mattapoisett", "Marion", "Wareham"]
## The Long Pond bus (made up: nothing really runs up Route 18): same hours as the Wareham one.
const STOPS_18 := ["New Bedford", "Acushnet", "Freetown", "Long Pond"]
## Out to Onota: a bus up to Springfield and another over the hills (the times are made up).
const STOPS_ONOTA := ["New Bedford", "Worcester", "Springfield", "Pittsfield"]
## Which end of the line each lake is at.
const END_OF := {&"turner_pond": "New Bedford", &"agawam_mill_pond": "Wareham", &"long_pond": "Long Pond", &"onota_lake": "Pittsfield"}


func page_size() -> Vector2:
	return Vector2(260, 210)


static func times_here() -> Array:
	return FROM_NEW_BEDFORD if END_OF.get(GameState.map_id, "New Bedford") == "New Bedford" else FROM_WAREHAM


## The stops on the line between here and `dest` (or the line this stop is on).
static func line_of(a: StringName, b: StringName = &"") -> Array:
	if far(a, b):
		return STOPS_ONOTA
	return STOPS_18 if a == &"long_pond" or b == &"long_pond" else STOPS


static func far(a: StringName, b: StringName = &"") -> bool:
	return a == &"onota_lake" or b == &"onota_lake"


static func ride_min(a: StringName, b: StringName) -> float:
	return FAR_MIN if far(a, b) else RIDE_MIN


## The next departure from here today (minutes), or -1 when the last bus has gone.
static func next_bus(now: float) -> float:
	for t in times_here():
		if t >= now - 0.5:
			return t
	return -1.0


static func clock(m: float) -> String:
	var h := int(m / 60.0)
	var mm := int(m) % 60
	return "%d:%02d %s" % [12 if h % 12 == 0 else h % 12, mm, "AM" if h < 12 else "PM"]


func build() -> void:
	var c := canvas
	Paper.panel(c, Rect2(0, 0, 260, 210), Paper.box(Paper.PAPER, Paper.INK, 2, 3, true))
	Paper.panel(c, Rect2(0, 0, 260, 26), Paper.box(Color("2f5d50"), Paper.INK, 2, 3))
	Paper.text(c, Vector2(12, 5), "BUS STOP", 12, Paper.PAPER_HI, true)
	Paper.text(c, Vector2(150, 8), "%s - New Bedford" % line_of(GameState.map_id)[3], 7, Paper.PAPER_HI)
	# the route: four stops on a line, this end marked
	var here: String = END_OF.get(GameState.map_id, "New Bedford")
	var stops := line_of(GameState.map_id)
	var x0 := 24.0
	var dx := (260.0 - 48.0) / float(stops.size() - 1)
	var line := Paper.panel(c, Rect2(x0, 40, dx * (stops.size() - 1), 2), Paper.box(Paper.INK_SOFT, Paper.INK_SOFT, 0, 0))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in stops.size():
		var on: bool = stops[i] == here
		Paper.panel(c, Rect2(x0 + dx * i - 4, 37, 8, 8), Paper.box(Paper.RED if on else Paper.PAPER_HI, Paper.INK, 1, 4))
		var l := Paper.text(c, Vector2(x0 + dx * i - 30, 48), stops[i], 7, Paper.RED if on else Paper.INK, on, 60)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# this stop's times, the ones gone crossed out
	var now := WorldClock.minutes
	var nb := next_bus(now)
	Paper.text(c, Vector2(12, 66), "Departs %s:" % here, 8, Paper.INK, true)
	var tx := 12.0
	for t in times_here():
		var gone: bool = t < now - 0.5
		var l := Paper.text(c, Vector2(tx, 78), clock(t), 8, Paper.INK_SOFT if gone else (Paper.RED if t == nb else Paper.INK), t == nb)
		if gone:
			Paper.panel(c, Rect2(tx, 84, 40, 1), Paper.box(Paper.INK_SOFT, Paper.INK_SOFT, 0, 0))
		tx += 58.0
	Paper.text(c, Vector2(12, 92), "Every day   ·   Fare $%d" % GameState.BUS_FARE, 7, Paper.INK_SOFT)
	# where it can take you
	var y := 108.0
	var any := false
	for id in GameState.unlocked_maps:
		if id == GameState.map_id or not DB.maps.has(id) or not (GameState.at_home() or id == GameState.HOME_MAP):   # (both lines end in New Bedford)
			continue
		any = true
		var md: MapData = DB.maps[id]
		var can := nb >= 0.0 and GameState.cash >= GameState.BUS_FARE
		var label := "Ride to %s ($%d)" % [md.display_name, GameState.BUS_FARE]
		if nb < 0.0:
			label = "%s: no more buses today" % md.display_name
		elif GameState.cash < GameState.BUS_FARE:
			label = "%s: you need $%d" % [md.display_name, GameState.BUS_FARE]
		var b := Paper.line_button(c, Rect2(10, y, 240, 16), label, can)
		var dest: StringName = id
		b.pressed.connect(func():
			close()
			ride.emit(dest, nb))
		y += 18.0
	if not any:
		Paper.text(c, Vector2(12, y + 2), "Nowhere you know to go yet.", 8, Paper.INK_SOFT)
		y += 18.0
	if nb < 0.0 or now >= 19.0 * 60.0:
		var w := Paper.line_button(c, Rect2(10, y, 240, 16), "Wait for the morning bus")
		w.pressed.connect(func():
			close()
			doze.emit())
		y += 18.0
	if nb >= 0.0 and nb > now + 0.5:
		Paper.text(c, Vector2(12, 192), "Next bus %s (you'll wait %s)" % [clock(nb), _wait(nb - now)], 7, Paper.INK_SOFT)
	elif nb < 0.0:
		Paper.text(c, Vector2(12, 192), "First bus tomorrow %s" % clock(times_here()[0]), 7, Paper.INK_SOFT)
	var leave := Paper.line_button(c, Rect2(10, y, 240, 16), "Leave")
	leave.pressed.connect(close)


static func _wait(m: float) -> String:
	if m < 60.0:
		return "%d min" % int(m)
	return "%d h %02d min" % [int(m / 60.0), int(m) % 60]
