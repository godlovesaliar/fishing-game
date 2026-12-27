class_name ShopBrands
extends RefCounted
## The made-up brands on the bait shop's packaging, and what each one makes.
##
## Names are Booker's (2026-12-15), each a parody of a real one, noted beside it. A pack's
## colours and lettering nod at the real brand's, but every logo is drawn from scratch in
## ShopLabel: no real name, emblem or artwork is used.
##
## To rename a brand, change its "name": every pack it makes picks it up. Colours: paper
## (the card), main (the big band), second (trim), ink (small print), logo (lettering).
## "style" picks how ShopLabel letters the name.

const BRANDS := {
	"riprap": {"name": "Riprap", "style": "tall", "paper": "e2e0d6", "main": "b3322e", "second": "d8d5c8", "ink": "2b2826", "logo": "f0ece0"},          # Rapala
	"loner": {"name": "LONER", "style": "split", "paper": "dfddd2", "main": "e4e1d6", "second": "2f6f9e", "ink": "2a3a48", "logo": "b93a34"},     # Rebel
	"regal": {"name": "Regal Set", "style": "arched", "paper": "2a2826", "main": "e3dfd2", "second": "a82f35", "ink": "e9e4d4", "logo": "b02f38"},      # Strike King
	"zap": {"name": "ZAP!", "style": "burst", "paper": "c2362a", "main": "24211f", "second": "e0b92c", "ink": "f3e6b4", "logo": "f0cc34"},              # Zoom
	"coventry": {"name": "Coventry", "line": "Goop!", "style": "goop", "paper": "dcdccf", "main": "2f7d74", "second": "b5352f", "ink": "24423f", "logo": "f2efe2"},   # Berkley (Gulp, PowerBait)
	"nakatomi": {"name": "Nakatomi", "style": "pond", "paper": "3f8452", "main": "2c6140", "second": "e2cf55", "ink": "f1ecd2", "logo": "ead858"},      # Yamamoto
	"beeps": {"name": "Beeps", "style": "rising", "paper": "ebe1c4", "main": "dfb53a", "second": "b8322b", "ink": "3a2a1a", "logo": "b8322b"},          # Mepps
	"falconer": {"name": "FALCONER", "style": "claw", "paper": "e6e3d9", "main": "b0332c", "second": "37589a", "ink": "26282c", "logo": "f1ede0"},       # Eagle Claw
	"weig": {"name": "WEIG", "style": "ring", "paper": "4a3a86", "main": "4a3a86", "second": "dba83a", "ink": "f0e8cf", "logo": "efece4"},              # Stren
	"supermax": {"name": "SUPERMAX", "style": "power", "paper": "e2e2d6", "main": "232523", "second": "4f9445", "ink": "232523", "logo": "efeee4"},     # PowerPro
	"bruce": {"name": "Bruce's Baits", "style": "hand", "paper": "c9b68c", "main": "c9b68c", "second": "8b7a58", "ink": "33291f", "logo": "33291f"},    # the shop's own
}

## item id -> brand
const MAKES := {
	&"jerkbait": "riprap",
	&"chug_popper": "loner", &"squarebill_crank": "loner",
	&"hollow_frog": "regal", &"spinnerbait": "regal",
	&"texas_worm": "zap",
	&"tube_jig": "coventry",
	&"stick_worm": "nakatomi",
	&"inline_spinner": "beeps", &"weedless_spoon": "beeps", &"bucktail_spinner": "beeps", &"casting_spoon": "falconer",
	&"crappie_jig": "falconer", &"wire_leader": "falconer", &"heavy_leader": "falconer", &"trout_dough": "coventry",
	&"nightcrawlers": "bruce", &"shiners": "bruce", &"mumpers": "bruce",
}


## Which brand makes an item ("" for things that don't come in a brand's packaging).
static func key_for(res: Resource) -> String:
	var id: StringName = res.get("id")
	if MAKES.has(id):
		return MAKES[id]
	if res is LineData:
		return "weig" if res.line_type == "mono" else "supermax"
	if res is LureData:
		return "bruce" if res.is_live_bait else "loner"
	return ""


static func of(res: Resource) -> Dictionary:
	return BRANDS.get(key_for(res), {})


static func name_of(res: Resource) -> String:
	var b := of(res)
	return (String(b.get("name", "")) + " " + String(b.get("line", ""))).strip_edges()
