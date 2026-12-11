"""Poses the angler sitting on the stern bench with the left hand back on the
outboard's tiller, and saves the pose for the game as
assets/animations/poses/boat_drive.json.

The pose in the game is Booker's hand-adjusted one, saved in boat_drive_pose.blend
(2026-12-10). To export that file's pose, run this script there with RUN unset and
call save(); pose() below only rebuilds the scripted starting point and would
replace his work, so it no longer saves by default.

Run inside Blender after build_angler.py and build_boat.py. The pose is stored as
each bone's rotation away from its rest pose (x, y, z, w), which is the same in
Blender and in Godot for this rig, plus the height of the hips above the floor.
"""
import bpy, json, math, os
from mathutils import Vector, Matrix, Quaternion

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "animations", "poses", "boat_drive.json")
P = "mixamorig:"
SEAT = Vector((-0.93, -0.30, 0.11))     # where the angler's feet-level origin goes, boat metres (Blender axes)
HIPS_UP = 0.33                             # hips above the floor when seated on the bench
GRIP = Vector((-1.40, 0.0, 0.72))          # the tiller's rubber grip

arm = next(o for o in bpy.data.objects if o.type == "ARMATURE" and o.get("angler_rig"))
vl = bpy.context.view_layer
keep = arm.matrix_world.copy()


def pb(name):
    return arm.pose.bones[P + name]


def head(name):
    vl.update()
    return arm.matrix_world @ pb(name).head


def set_world(bone, M):
    bone.matrix = arm.matrix_world.inverted() @ M
    vl.update()


def turn(name, q):
    """Rotates a bone about its own head by world-space quaternion q."""
    vl.update()
    b = pb(name)
    M = arm.matrix_world @ b.matrix
    h = M.translation.copy()
    set_world(b, Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ M)


def aim(name, d):
    vl.update()
    b = pb(name)
    cur = ((arm.matrix_world @ b.matrix).to_3x3() @ Vector((0, 1, 0))).normalized()
    turn(name, cur.rotation_difference(Vector(d).normalized()))


def length(name):
    b = pb(name)
    return ((arm.matrix_world @ b.tail) - (arm.matrix_world @ b.head)).length


def ik(upper, lower, target, pole):
    S = head(upper)
    l1, l2 = length(upper), length(lower)
    d = Vector(target) - S
    L = min(d.length, l1 + l2 - 1e-3)
    dn = d.normalized()
    a = (l1 * l1 - l2 * l2 + L * L) / (2 * L)
    h = math.sqrt(max(l1 * l1 - a * a, 0.0))
    pole = Vector(pole)
    perp = (pole - pole.dot(dn) * dn).normalized()
    E = S + dn * a + perp * h
    aim(upper, E - S)
    aim(lower, Vector(target) - E)


def palm_local(side):
    """The palm's outward normal in the hand bone's own frame (palms face down in the T-pose)."""
    b = arm.data.bones[P + side + "Hand"]
    return (keep.to_3x3() @ b.matrix_local.to_3x3()).inverted() @ Vector((0, 0, -1))


def palm(side):
    vl.update()
    return ((arm.matrix_world @ pb(side + "Hand").matrix).to_3x3() @ PALM[side]).normalized()


def roll_palm(side, want):
    """Twists the hand about its own length until the palm faces `want`."""
    vl.update()
    axis = ((arm.matrix_world @ pb(side + "Hand").matrix).to_3x3() @ Vector((0, 1, 0))).normalized()
    cur = palm(side)
    cur = (cur - cur.dot(axis) * axis).normalized()
    want = Vector(want)
    want = (want - want.dot(axis) * axis).normalized()
    ang = math.atan2(axis.dot(cur.cross(want)), cur.dot(want))
    turn(side + "Hand", Quaternion(axis, ang))


def curl(side, fingers, angle):
    n0 = palm(side)
    for f in fingers:
        n = n0.copy()
        for i in (1, 2, 3):
            name = "%sHand%s%d" % (side, f, i)
            vl.update()
            d = ((arm.matrix_world @ pb(name).matrix).to_3x3() @ Vector((0, 1, 0))).normalized()
            turn(name, Quaternion(d.cross(n).normalized(), math.radians(angle)))
            n = Quaternion(d.cross(n).normalized(), math.radians(angle)) @ n


PALM = {s: palm_local(s) for s in ("Left", "Right")}


def pose():
    for b in arm.pose.bones:
        b.rotation_mode = "QUATERNION"
        b.location = (0, 0, 0)
        b.rotation_quaternion = (1, 0, 0, 0)
        b.scale = (1, 1, 1)
    # seat the rig in the boat, facing the bow (+X)
    arm.matrix_world = Matrix.Translation(SEAT) @ Matrix.Rotation(math.pi / 2, 4, "Z") @ keep
    vl.update()
    fwd, left, up = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    hips = pb("Hips")
    M = arm.matrix_world @ hips.matrix
    drop = (SEAT.z + HIPS_UP) - M.translation.z
    set_world(hips, Matrix.Translation((0, 0, drop)) @ M)
    turn("Hips", Quaternion(left, math.radians(-8)))            # settle back a little
    turn("Spine", Quaternion(left, math.radians(10)))           # then lean the chest forward over the knees
    turn("Spine1", Quaternion(up, math.radians(12)))            # and open the left shoulder toward the tiller
    turn("Spine2", Quaternion(up, math.radians(12)))
    turn("Neck", Quaternion(up, math.radians(-10)))
    turn("Head", Quaternion(up, math.radians(-12)))             # eyes stay on the water ahead
    for side, s in (("Left", 1), ("Right", -1)):
        hip = head(side + "UpLeg")
        ankle = Vector((hip.x + 0.50, hip.y + s * 0.07, SEAT.z + 0.105))
        ik(side + "UpLeg", side + "Leg", ankle, fwd * 0.4 + up + left * s * 0.25)
        aim(side + "Foot", fwd * 0.89 - up * 0.46 + left * s * 0.12)
    # left arm reaches straight back to the tiller, elbow low, hand laid along the grip
    ik("LeftArm", "LeftForeArm", GRIP + up * 0.045 + fwd * 0.07, -up + left * 0.25)
    aim("LeftHand", -fwd * 0.95 - up * 0.2 - left * 0.1)
    roll_palm("Left", -up)
    curl("Left", ("Index", "Middle", "Ring", "Pinky"), 50)
    # right forearm resting on the right thigh
    knee = head("RightLeg")
    ik("RightArm", "RightForeArm", knee + up * 0.09 - fwd * 0.16 + left * 0.02, -left * 0.9 - fwd * 0.5 + up * 0.1)
    aim("RightHand", fwd * 0.85 + left * 0.45 - up * 0.25)
    roll_palm("Right", -up)
    curl("Right", ("Index", "Middle", "Ring", "Pinky"), 20)
    vl.update()


def save():
    vl.update()
    # read the hips' height off the rig as it stands, so a pose adjusted by hand saves too
    hips_up = (arm.matrix_world @ pb("Hips").head).z - arm.matrix_world.translation.z
    out = {"hips_height": round(hips_up, 4), "seat": [SEAT.x, SEAT.z, -SEAT.y], "bones": {}}
    for b in arm.pose.bones:
        q = b.matrix_basis.to_quaternion()
        if abs(q.w) < 0.99999:
            out["bones"][b.name.replace(":", "_")] = [round(q.x, 5), round(q.y, 5), round(q.z, 5), round(q.w, 5)]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w") as f:
        json.dump(out, f, indent=1)
    return out


def rest():
    for b in arm.pose.bones:
        b.location = (0, 0, 0)
        b.rotation_quaternion = (1, 0, 0, 0)
    arm.matrix_world = keep
    vl.update()


if __name__ == "__main__" or globals().get("RUN", False):
    pose()
    if globals().get("SAVE", False):
        save()
    if not globals().get("STAY", False):
        rest()
