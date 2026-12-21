class_name MapText
extends RefCounted
## Every word the paper map shows, in one place for Booker to write. Until a line is
## written (while its value is still "") it shows its key in angle brackets, so the
## gaps are easy to spot in the game.

const TEXT := {
	# printed on the sheet
	"sheet_title": "Turner Pond",          # the map's printed title, top left of the sheet
	"sheet_subtitle": "Live survey",       # small print under the title (survey line, scale, year...)
	# pin kinds (shown on the picker card when a kind is highlighted)
	"pin_fish": "Fish",
	"pin_bait": "Bait",
	"pin_spot": "Spot",
	"pin_snag": "Snag",
	"pin_camp": "Camp",
	"pin_note": "Note",
	# the pin card
	"note_hint": "Place a note and label it",            # greyed hint inside the empty note line (keyboard)
	"pin_remove": "Delete Marker",           # the button that pulls a pin out
	"pin_day": "",              # when the pin went in; %d is the day number
	# the prompt strip along the bottom edge; button names are filled in by the game
	"prompt_pin": "Marker",           # place a pin / open the pin under the cursor
	"prompt_pencil": "Draw",        # hold to draw
	"prompt_erase": "Erase",         # hold to rub out pencil
	"prompt_zoom": "Zoom",
	"prompt_center": "Center",        # jump back to where you're standing
	"prompt_close": "Close",
	# feedback
	"not_explored": "You haven't been there yet.",         # tried to pin or draw on ground you haven't been to
	"explored": "You've seen %d of the map.",             # how much of the sheet is painted in; %d is the percent
}


static func get_text(key: String) -> String:
	var s: String = TEXT.get(key, "")
	return s if s != "" else "‹%s›" % key


## True once Booker has written the line (so optional bits can stay hidden until then).
static func has(key: String) -> bool:
	return String(TEXT.get(key, "")) != ""
