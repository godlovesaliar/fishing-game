class_name LookMask
extends RefCounted
## The Hybrid look paints only the soft stuff (foliage, grass, water, plants, shore) and
## leaves the things you need to read crisp: bobbers, anglers, boats, cars, houses, signs
## and text, birds and animals, story props. Those carry an extra render layer (BIT);
## main.gd renders just that layer into a small mask, and the post pass skips the brush
## wherever the mask is set.
##
## Tag the root of anything that should stay crisp with `tag(node)`, before or after it
## enters the tree: every mesh under it (now or added later) joins the layer. Text
## (Label3D) always does.

const BIT := 1 << 11
const META := &"look_crisp"


static func tag(n: Node) -> void:
	n.set_meta(META, true)
	if n.is_inside_tree():
		sweep(n, true)


## Should this freshly added node be on the crisp layer? (It or one of its parents was tagged.)
static func wants(n: Node) -> bool:
	if not (n is VisualInstance3D):
		return false
	if n is Label3D:
		return true
	var p := n
	while p:
		if p.has_meta(META):
			return true
		p = p.get_parent()
	return false


## Puts every mesh under `n` that should be crisp on the layer (`inherited`: n sits under a tag).
static func sweep(n: Node, inherited := false) -> void:
	var crisp := inherited or n.has_meta(META)
	if n is VisualInstance3D and (crisp or n is Label3D):
		(n as VisualInstance3D).layers |= BIT
	for c in n.get_children():
		sweep(c, crisp)
