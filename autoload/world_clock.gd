extends Node
## Time of day, season and weather. Fish read these to set their activity.

signal hour_changed(hour: int)
signal weather_changed(weather: StringName)
signal day_changed(day: int)
signal season_changed(season: int)

const MINUTES_PER_SECOND := 0.5   # walking about: one in-game day = 48 real minutes
## While fishing (cast, retrieve, fight) the clock slows further, so a slow twitching
## retrieve of half a minute costs about four game minutes, not an hour.
const FISHING_MINUTES_PER_SECOND := 0.15
const SEASON_NAMES := ["Spring", "Summer", "Fall", "Winter"]
const WEATHER_NAMES := {"sunny": "Sunny", "overcast": "Overcast", "rain": "Light rain", "cold_front": "Cold front", "foggy": "Foggy"}

var fishing := false   # set by main while the fishing view is up
var day: int = 1
var minutes: float = 6.0 * 60.0
## The season turns every DAYS_PER_SEASON in-game days, starting from START_SEASON on
## day 1 (0 spring, 1 summer, 2 fall, 3 winter). Tune these two to taste.
const DAYS_PER_SEASON := 10
const START_SEASON := 0
## Free Fish picks one season and keeps it (-1: follow the calendar).
var season_override := -1
## The season the world is in now. It follows the calendar (season_for_day) but only
## changes at a sleep or a load (main.gd), when the world can be redrawn in its colors.
var season: int = START_SEASON
var weather: StringName = &"overcast"
var paused: bool = false
var weather_table: Dictionary = {"sunny": 3.0, "overcast": 2.0, "rain": 1.0, "cold_front": 0.7, "foggy": 0.8}
var base_water_temp: PackedFloat32Array = PackedFloat32Array([58.0, 72.0, 60.0, 40.0])

var _rng := RandomNumberGenerator.new()
var _last_hour: int = 6
var _midday_roll_done := false


func _ready() -> void:
	_rng.randomize()


func _process(delta: float) -> void:
	if paused:
		return
	minutes += delta * (FISHING_MINUTES_PER_SECOND if fishing else MINUTES_PER_SECOND)
	if minutes >= 24.0 * 60.0:
		minutes -= 24.0 * 60.0
		day += 1
		_midday_roll_done = false
		roll_weather()
		day_changed.emit(day)
	var h := int(minutes / 60.0)
	if h != _last_hour:
		_last_hour = h
		hour_changed.emit(h)
		if h == 13 and not _midday_roll_done:
			_midday_roll_done = true
			if _rng.randf() < 0.35:
				roll_weather()


## Moves the clock forward (sleeping, digging, cooking), rolling over days.
func advance(mins: float) -> void:
	minutes += mins
	while minutes >= 24.0 * 60.0:
		minutes -= 24.0 * 60.0
		day += 1
		_midday_roll_done = false
		roll_weather()
		day_changed.emit(day)
	var h := int(minutes / 60.0)
	if h != _last_hour:
		_last_hour = h
		hour_changed.emit(h)


## The calendar's season on a given day (or Free Fish's pick).
func season_for_day(d: int) -> int:
	if season_override >= 0:
		return season_override % 4
	return (START_SEASON + maxi(d - 1, 0) / DAYS_PER_SEASON) % 4


## Brings `season` up to the calendar. Returns true if it changed.
func sync_season() -> bool:
	var s := season_for_day(day)
	if s == season:
		return false
	season = s
	season_changed.emit(s)
	return true


func season_text() -> String:
	return SEASON_NAMES[season % 4]


func hour() -> float:
	return minutes / 60.0


func roll_weather() -> void:
	var total := 0.0
	for k in weather_table:
		total += float(weather_table[k])
	var r := _rng.randf() * total
	for k in weather_table:
		r -= float(weather_table[k])
		if r <= 0.0:
			set_weather(StringName(k))
			return


func set_weather(w: StringName) -> void:
	if w == weather:
		return
	weather = w
	weather_changed.emit(w)


## Below about 25 ft the summer sun doesn't mix down: it's this cold all year.
const DEEP_TEMP_F := 50.0


## The water's temperature at the surface, or `depth_m` down.
func water_temp_f(depth_m := 0.0) -> float:
	var t := base_water_temp[season] if season < base_water_temp.size() else 65.0
	# a little daily swing, warmest late afternoon
	t += sin((hour() - 10.0) / 24.0 * TAU) * 2.0
	if weather == &"cold_front":
		t -= 5.0
	elif weather == &"sunny":
		t += 1.0
	if depth_m > 7.5 and t > DEEP_TEMP_F:
		t = lerpf(t, DEEP_TEMP_F, smoothstep(7.5, 11.5, depth_m))
	return t


func time_text() -> String:
	var h := int(minutes / 60.0)
	var m := int(minutes) % 60
	var ampm := "AM" if h < 12 else "PM"
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "%d:%02d %s" % [h12, m, ampm]


func weather_text() -> String:
	return WEATHER_NAMES.get(String(weather), String(weather))


## 0 at night, 1 at midday. Used for tinting both views.
func daylight() -> float:
	var h := hour()
	if h < 5.0 or h > 21.0:
		return 0.0
	if h < 7.0:
		return (h - 5.0) / 2.0
	if h > 19.0:
		return (21.0 - h) / 2.0
	return 1.0


func tint() -> Color:
	var d := daylight()
	var night := Color(0.35, 0.4, 0.65)
	var dawn := Color(1.0, 0.85, 0.75)
	var day_c := Color(1, 1, 1)
	var c: Color
	if d < 1.0:
		c = night.lerp(dawn, d)
		var h := hour()
		if (h > 6.5 and h < 7.0) or (h > 19.0 and h < 19.5):
			c = c.lerp(day_c, 0.5)
	else:
		c = day_c
	if weather == &"overcast" or weather == &"rain" or weather == &"foggy":
		c = c * Color(0.82, 0.85, 0.9)
	return c
