class_name BusRide
extends Control
## The bus ride between lakes: a drawn card that is also the loading screen. The route
## line runs New Bedford - Mattapoisett - Marion - Wareham and a little bus (or the truck)
## rolls along it, out of the stop you got on at, as far as the other lake has loaded
## (Loading.progress): it pulls in at the far end when the lake is ready. main.gd hands
## it to Loading and reloads right away. Cross (or Options) lets it catch up at once.

signal done

const SCREEN := Vector2(480, 270)
const TIME := 3.6
var stops: Array = BusMenu.STOPS

var from_end := "New Bedford"
var to_name := ""
## The truck instead of the bus: drawn as a little pickup, and a shorter trip.
var by_truck := false
var trip_text := "About an hour on the bus"
## Follow the load (Loading.progress) rather than the clock. Off: the old timed ride.
var follow_load := true
## True once it has pulled in at the far end (done has been sent).
var arrived := false
## The quickest the bus covers the whole route, so it rolls rather than jumps.
const MIN_TRIP := 1.4
var _t := 0.0
var _k := 0.0       # how far along the route it's drawn, 0..1
var _hurry := false
var _over := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size = SCREEN
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	if by_truck:
		Sfx.play_any("truck_start", 0.45, 0.02)
	else:
		Sfx.play("bus_leave_01", 0.5, 0.02)


func _process(dt: float) -> void:
	_t += dt
	queue_redraw()
	if _t > 0.6 and (Input.is_action_just_pressed("confirm") or Input.is_action_just_pressed("help")):
		_t = maxf(_t, TIME)
		_hurry = true
	if follow_load:
		var target: float = Loading.progress
		_k = target if _hurry else move_toward(_k, target, dt / MIN_TRIP)
		if _k >= 1.0 and Loading.progress >= 1.0 and not _over:
			_over = true
			arrived = true
			done.emit()
		return
	var k := clampf((_t - 0.4) / (TIME - 0.6), 0.0, 1.0)
	_k = k * k * (3.0 - 2.0 * k)
	if _t >= TIME + 0.5 and not _over:
		_over = true
		arrived = true
		done.emit()


## The pickup, side on, nose the way it's going (the canoe on top when it's in the bed).
func _draw_truck(x: float, y: float, right: bool) -> void:
	var f := 1.0 if right else -1.0
	var red := Color("26478c")   # the blue
	draw_rect(Rect2(x - 12, y - 10, 24, 5), red)                                   # body
	draw_rect(Rect2(x - 12, y - 6, 24, 1.5), Color("a4a6ad"))                       # gray stripe
	var cab := Rect2(x + f * 1.0 - (0.0 if right else 8.0), y - 15, 8, 5)
	draw_rect(cab, red)
	draw_rect(Rect2(cab.position + Vector2(1.5 if right else 0.5, 1), Vector2(6, 3)), Color("cfe3e8"))
	if Story.canoe_in_bed:
		draw_rect(Rect2(x - 16 if right else x - 4, y - 13, 20, 2.5), Color("2e6b4a"))
	draw_circle(Vector2(x - 7, y - 4), 2.4, Color(0.1, 0.1, 0.1))
	draw_circle(Vector2(x + 7, y - 4), 2.4, Color(0.1, 0.1, 0.1))


func _draw() -> void:
	var a := 1.0 if follow_load else clampf(_t / 0.4, 0.0, 1.0)   # (Loading fades the whole card in)
	draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(0.05, 0.06, 0.07, a))
	if a < 1.0:
		return
	var font := get_theme_default_font()
	var x0 := 70.0
	var x1 := 410.0
	var y := 150.0
	# the road, with the coast below it
	draw_rect(Rect2(40, y + 26, 400, 40), Color("2b4a5c"))
	for i in 9:
		var wx := 50.0 + i * 46.0 + fmod(_t * 18.0, 46.0)
		draw_line(Vector2(wx, y + 40), Vector2(wx + 14, y + 40), Color(1, 1, 1, 0.15), 1.0)
	draw_line(Vector2(x0, y), Vector2(x1, y), Paper.PAPER, 2.0)
	var dx := (x1 - x0) / float(stops.size() - 1)
	for i in stops.size():
		var p := Vector2(x0 + dx * i, y)
		draw_circle(p, 4.0, Paper.PAPER)
		draw_circle(p, 2.5, Color(0.05, 0.06, 0.07))
		var w := font.get_string_size(stops[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		draw_string(font, p + Vector2(-w * 0.5, 16), stops[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Paper.PAPER)
	# the bus, rolling from your end to the other
	var bx := lerpf(x0, x1, _k) if from_end == "New Bedford" else lerpf(x1, x0, _k)
	var bob := sin(_t * 14.0) * 0.6
	if by_truck:
		_draw_truck(bx, y + bob, (x1 > x0) == (from_end == "New Bedford"))
	else:
		var body := Rect2(bx - 13, y - 16 + bob, 26, 11)
		draw_rect(body, Color("2f5d50"))
		draw_rect(Rect2(body.position + Vector2(0, 7), Vector2(26, 2)), Color("e0a93a"))
		for i in 4:
			draw_rect(Rect2(body.position + Vector2(3 + i * 5.5, 2), Vector2(4, 3)), Color("cfe3e8"))
		draw_circle(Vector2(bx - 7, y - 4 + bob), 2.2, Color(0.1, 0.1, 0.1))
		draw_circle(Vector2(bx + 7, y - 4 + bob), 2.2, Color(0.1, 0.1, 0.1))
	var title := "To " + to_name
	var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string(font, Vector2(240 - tw * 0.5, 96), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Paper.PAPER_HI)
	var sub := trip_text
	var sw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	draw_string(font, Vector2(240 - sw * 0.5, 112), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1, 1, 1, 0.55))
