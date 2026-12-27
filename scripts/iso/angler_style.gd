class_name AnglerStyle
extends RefCounted
## The storybook build (Booker, 2026-12-21): still a grown-up, with a bigger head, hands
## and boots, shorter legs, sloped shoulders and simpler cloth, so people read from the
## game's camera and sit with its chunky trees and houses.
##
## The models (tools/blender/build_angler.py) keep life-like proportions. AnglerModel
## stretches each bone's share of the body by the numbers here as it hangs the meshes on
## the skeleton, and moves the joints to match, so every garment and every clip follows.
## Change a number and everyone changes: the player, the shopkeepers, the other anglers.

## Everything is grown a little on top, so a shorter-legged angler stands as tall as before.
const SIZE := 1.06
## Bone -> how much wider, longer (along the bone) and deeper than life.
const BONES := {
	"Head": Vector3(1.36, 1.30, 1.34), "Neck": Vector3(1.15, 0.55, 1.15), "Shoulder": Vector3(1.0, 0.80, 1.0),
	"Arm": Vector3(1.10, 0.90, 1.10), "ForeArm": Vector3(1.22, 0.88, 1.22), "Hand": Vector3(1.18, 1.18, 1.18),
	"Hips": Vector3(1.04, 0.95, 1.08), "Spine": Vector3(1.06, 0.95, 1.08), "Spine1": Vector3(1.05, 0.95, 1.06),
	"Spine2": Vector3(1.0, 0.92, 1.04), "UpLeg": Vector3(1.08, 0.84, 1.08), "Leg": Vector3(1.15, 0.84, 1.15),
	"Foot": Vector3(1.25, 1.12, 1.25),
}
## A woman's build comes in from that: narrower arms, legs, hands and boots, and a head a little
## less broad. Widths only, so reaches, grips and clips are the same for both.
const SLIM := {
	"Head": Vector3(0.95, 0.98, 0.96), "Neck": Vector3(0.86, 1.25, 0.88), "Arm": Vector3(0.90, 1.0, 0.90), "ForeArm": Vector3(0.86, 1.0, 0.86),
	"Hand": Vector3(0.90, 0.95, 0.90), "Hips": Vector3(1.02, 1.0, 0.98), "Spine": Vector3(0.88, 1.0, 0.90), "Spine1": Vector3(0.89, 1.0, 0.94),
	"Spine2": Vector3(0.95, 1.0, 0.98), "UpLeg": Vector3(0.93, 1.0, 0.93), "Leg": Vector3(0.89, 1.0, 0.89), "Foot": Vector3(0.88, 1.0, 0.92),
}
const HAND := 1.18 * SIZE       # grips and reaches measured on the hand grow with it
const ARM := 0.89 * SIZE        # the arm's length against life
const LEG := 0.84 * SIZE        # the leg's
const ANKLE := 0.10             # the ankle joint's height in the clips...
const ANKLE_NOW := 0.127        # ...and in these boots


static func of(bone: String, slim := false) -> Vector3:
	var b := bone.trim_prefix("mixamorig_").trim_prefix("Left").trim_prefix("Right")
	if b.begins_with("Hand"):
		b = "Hand"
	elif b.begins_with("Toe"):
		b = "Foot"
	elif b.begins_with("Head"):
		b = "Head"
	return (BONES.get(b, Vector3.ONE) as Vector3) * SIZE * ((SLIM.get(b, Vector3.ONE) as Vector3) if slim else Vector3.ONE)


## A clip's hips height on these legs. (Lying down, the body just lies there.)
static func hips_y(y: float) -> float:
	return lerpf(y * SIZE, (y - ANKLE) * LEG + ANKLE_NOW, smoothstep(0.3, 0.6, y))
