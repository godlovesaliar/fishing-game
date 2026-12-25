class_name RampLot
extends RefCounted
## Boat ramps and their parking lots, read from the map's spots ("ramp x,y yaw length
## width old" and "lot x,y w h"): where the slab runs under the water (the truck's back
## wheels and a trailer can go down it), and whether a truck is parked the way the
## environmental police like. Everything in tiles; headings are map angles (0 is +X).
## The stall lines here are the ones Landmarks._lot_lines paints.

const STALL := 0.9
const STALL_OFF := 0.25     # off the middle of the stall and you're over a line
const STALL_ANGLE := 0.27   # rad off straight


static func ramps(map: LakeMap) -> Array:
	var out: Array = []
	for sp in map.spots:
		if sp.kind == "beach_launch":
			var b: PackedFloat32Array = sp.args
			out.append({"pos": sp.pos, "dir": Vector2.from_angle(b[0]), "len": b[1], "half": b[2] * 0.5,
				"old": false, "beach": true, "map": map})
			continue
		if sp.kind != "ramp":
			continue
		var a: PackedFloat32Array = sp.args
		var length: float = a[1] if a.size() > 1 else 5.0
		var r := {"pos": sp.pos, "dir": Vector2.from_angle(a[0] if a.size() > 0 else 0.0),
			"len": length, "half": (a[2] if a.size() > 2 else 2.5) * 0.5, "shore": length,
			"old": a.size() > 3 and a[3] > 0.5,   # (forgotten: nobody tickets there)
			"beach": false}
		var u := 0.0
		while u < length:
			if map.is_water(Vector2i((Vector2(r.pos) + Vector2(r.dir) * u).floor())):
				r.shore = u
				break
			u += 0.1
		out.append(r)
	return out


## A stretch of plain beach you can back a trailer into ("beach_launch x,y yaw length width":
## a box from the sand out over the water, nothing drawn): how far from the box's top edge the
## water starts, straight down the beach from `t`.
const BEACH_WET := 5.0      # tiles out the trailer can go (the shore slants, so one side is out further)

static func _beach_shore(r: Dictionary, t: Vector2) -> float:
	var top: Vector2 = t - Vector2(r.dir) * (t - Vector2(r.pos)).dot(r.dir)
	var u := 0.0
	while u < float(r.len):
		if r.map.is_water(Vector2i((top + Vector2(r.dir) * u).floor())):
			return maxf(u - 0.1, 0.0)   # (a step short, so the wet edge itself counts)
		u += 0.1
	return INF


## How far past the waterline a point on a ramp slab is (negative up on the dry part),
## or -INF when it isn't on a slab at all.
static func past_shore(rs: Array, t: Vector2) -> float:
	for r in rs:
		var d: Vector2 = t - Vector2(r.pos)
		var u := d.dot(r.dir)
		if u >= 0.0 and u <= float(r.len) and absf(d.dot(Vector2(r.dir).orthogonal())) <= float(r.half):
			if r.beach:   # (only the wet part counts: up on the sand it's ordinary ground, cedars and all)
				var wet := u - _beach_shore(r, t)
				if wet >= 0.0 and wet <= BEACH_WET:
					return wet
				continue
			return u - float(r.shore)
	return -INF


## The slab's height under the water, `past` tiles beyond the shore (as Landmarks._ramp draws
## it), or INF when there's no slab (a beach is just the bottom).
static func slab_y(rs: Array, t: Vector2) -> float:
	for r in rs:
		if r.beach:
			continue
		var d := t - Vector2(r.pos)
		var u := d.dot(r.dir)
		if u >= 0.0 and u <= float(r.len) and absf(d.dot(Vector2(r.dir).orthogonal())) <= float(r.half):
			return lerpf(0.06, -0.45, clampf((u - float(r.shore)) / maxf(float(r.len) - float(r.shore), 0.01), 0.0, 1.0))
	return INF


static func _on_ramp(rs: Array, t: Vector2) -> bool:
	for r in rs:
		if r.old or r.beach:
			continue
		var d: Vector2 = t - Vector2(r.pos)
		var u := d.dot(r.dir)
		if u >= -0.7 and u <= float(r.len) and absf(d.dot(Vector2(r.dir).orthogonal())) <= float(r.half):
			return true
	return false


## The line of the lot's swing gates ("lot_gate x,y yaw width"; the fence runs on either side):
## where it stands, or Vector2.INF on a map without one.
static func gate(map: LakeMap) -> Vector2:
	for sp in map.spots:
		if sp.kind == "lot_gate":
			return sp.pos
	return Vector2.INF


const GATE_REACH := 5.8   # tiles of gate and fence each side of the drive

## Is a point in the gated lot (or on its ramp), behind the gates?
static func in_gated_lot(map: LakeMap, t: Vector2) -> bool:
	var g := gate(map)
	return g != Vector2.INF and t.x < g.x and t.x > g.x - 34.0 and absf(t.y - g.y) < GATE_REACH


## How the truck is parked: "ramp" (blocking the ramp), "lot" (crooked, over a line or in
## the aisle), or "" (fine: in a stall, or anywhere that isn't a ramp or a lot). `axle` is
## the hitched trailer's axle, Vector2.INF without one: a truck and trailer may run on
## from the stall into the aisle.
static func verdict(map: LakeMap, truck: Vector2, heading: float, axle := Vector2.INF) -> String:
	var rs := ramps(map)
	var d := Vector2.from_angle(heading)
	for p in [truck, truck + d * 0.9, truck - d * 0.9, axle]:
		if p != Vector2.INF and _on_ramp(rs, p):
			return "ramp"
	for sp in map.spots:
		if sp.kind != "lot" or sp.args.size() < 2:
			continue
		var size := Vector2(sp.args[0], sp.args[1])
		var at: Vector2 = truck - sp.pos
		if absf(at.x) > size.x * 0.5 or absf(at.y) > size.y * 0.5 - 0.3:
			continue
		if absf(cos(heading)) > sin(STALL_ANGLE):
			return "lot"
		var first := -size.x * 0.5 + 0.6
		var n := floorf((at.x - first) / STALL)
		var right := first + (n + 1.0) * STALL
		if n < 0.0 or right >= size.x * 0.5 - 0.5:
			return "lot"   # (outside the painted stalls)
		if absf(at.x - (right - STALL * 0.5)) > STALL_OFF:
			return "lot"
		if axle == Vector2.INF and absf(absf(at.y) - (size.y * 0.35 - 0.3)) > 0.6:
			return "lot"   # (in the aisle)
		return ""
	return ""
