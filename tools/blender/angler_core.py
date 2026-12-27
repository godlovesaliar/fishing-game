"""The angler's body: the MakeHuman base mesh, shaped per body type and fitted to the
Mixamo Y Bot skeleton the game animates.

Used by build_angler.py (which dresses it). Everything here is numpy; Blender is only
needed to read the Y Bot's rest pose.

The MakeHuman data in tools/blender/makehuman/ (base mesh, body targets, Mixamo
weights, eyes) is CC0, from github.com/makehumancommunity (mpfb2 and makehuman).
"""
import gzip, json, os
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
MH = os.path.join(HERE, "makehuman")
P = "mixamorig:"

# body type -> MakeHuman macro targets and their weights (race targets are an even mix)
def _recipe(sex, weight, t):
    g = "male" if sex == "m" else "female"
    r = {"universal-%s-young-averagemuscle-averageweight" % g: 1.0 - t}
    if t > 0:
        r["universal-%s-young-averagemuscle-%s" % (g, weight)] = t
    for race in ("african", "asian", "caucasian"):
        r["%s-%s-young" % (race, g)] = 1.0 / 3.0
    return r


BODIES = {
    "m_normal": _recipe("m", "", 0.0), "m_thin": _recipe("m", "minweight", 1.3), "m_heavy": _recipe("m", "maxweight", 2.2),
    "f_normal": _recipe("f", "", 0.0), "f_thin": _recipe("f", "minweight", 1.3), "f_heavy": _recipe("f", "maxweight", 2.2),
}

# Faces: MakeHuman targets laid over the head alone, on top of any body. The bodies are an
# even mix of MakeHuman's three peoples, which gave every face the same in-between
# features; HEAD says what the usual head is made of instead (the body stays the mix, so
# no garment has to change).
def _both(**kw):
    return {"%s-%s" % (s, n.replace("_", "-")): k for n, k in kw.items() for s in ("l", "r")}


def _head(sex, african=0.10, asian=0.05):
    g = "male" if sex == "m" else "female"
    third = 1.0 / 3.0
    return {"african-%s-young" % g: african - third, "asian-%s-young" % g: asian - third,
            "caucasian-%s-young" % g: 1.0 - african - asian - third}


def _old(age=1.0, **more):
    """A weathered working man's head (Booker, 2026-12-21): deep-set hooded eyes over
    bags, a heavy brow, a big nose with a bump in it, thin lips and laugh lines."""
    r = _head("m", 0.0, 0.0)
    r["caucasian-male-young"] -= age
    r["caucasian-male-old"] = age
    r.update(_both(eye_bag_incr=0.6, eye_bag_out=0.5, eye_eyefold_angle_down=0.7, eye_eyefold_down=0.35, eye_epicanthus_out=0.6,
                   eye_corner2_down=0.25, eye_height2_decr=0.30))
    r.update({"eyebrows-trans-forward": 0.6, "eyebrows-trans-down": 0.35, "nose-hump-incr": 0.5, "nose-volume-incr": 0.4,
              "nose-point-down": 0.3, "mouth-laugh-lines-out": 0.8, "mouth-upperlip-volume-decr": 0.5, "mouth-lowerlip-volume-decr": 0.3})
    for k, x in more.items():
        for n in ([k.replace("_", "-")] if not k.startswith("both_") else ["%s-%s" % (s, k[5:].replace("_", "-")) for s in ("l", "r")]):
            r[n] = r.get(n, 0.0) + x
    return r


def _young(sex, both={}, age=0.0, mix=(0.0, 0.0), **more):
    """age: how far toward MakeHuman's old head (0 is about 25)."""
    g = "male" if sex == "m" else "female"
    r = _head(sex, *mix)
    r["caucasian-%s-young" % g] -= age
    if age:
        r["caucasian-%s-old" % g] = age
    r.update(_both(**both))
    r.update({k.replace("_", "-"): x for k, x in more.items()})
    return r


HEAD = {
    "m": _young("m", {"eye_bag_decr": 0.3}, chin_prominent_incr=0.2),
    # Booker, 2026-12-26: gaunt and strange, then twice like a child, with too much cheekbone and
    # chin. This one starts over from MakeHuman's own woman with little done to her: an oval
    # face, soft cheekbones, a small chin, a few years on her.
    "f": _young("f", {"cheek_bones_decr": 0.5, "eye_corner2_up": 0.3}, age=0.20, mix=(0.10, 0.05),
                head_oval=0.5, head_scale_horiz_incr=-0.6, chin_prominent_decr=0.4, chin_width_decr=0.3, nose_hump_decr=0.5, nose_scale_horiz_decr=0.3,
                mouth_lowerlip_volume_incr=0.4, mouth_upperlip_volume_incr=0.25, mouth_angles_up=0.6, eyebrows_trans_down=0.1),
}
# The bait shop owners, each with a face of their own (AnglerLook "face").
OWNERS = {
    "bruce": _old(nose_scale_horiz_incr=0.5, nose_width3_incr=0.5, head_square=0.4, both_cheek_volume_incr=0.15, chin_width_incr=0.4),
    # Harry and Ralph are brothers: the same long nose and jaw
    "harry": _old(nose_hump_incr=0.5, nose_scale_vert_incr=0.5, head_rectangular=0.4, both_cheek_volume_decr=0.5, both_cheek_bones_incr=0.5, chin_prominent_incr=0.4),
    "ralph": _old(0.9, nose_hump_incr=0.4, nose_scale_vert_incr=0.4, head_rectangular=0.3, chin_prominent_incr=0.4, chin_width_incr=0.4, eyebrows_trans_down=0.15),
}

# the child each bone points at (its tail); bones not listed keep their parent's turn
CHILD = {"Hips": "Spine", "Spine": "Spine1", "Spine1": "Spine2", "Spine2": "Neck", "Neck": "Head",
         "Foot": "ToeBase", "UpLeg": "Leg", "Leg": "Foot", "Shoulder": "Arm", "Arm": "ForeArm", "ForeArm": "Hand",
         "Hand": "HandMiddle1"}
for _f in ("Thumb", "Index", "Middle", "Ring", "Pinky"):
    CHILD["Hand%s1" % _f] = "Hand%s2" % _f
    CHILD["Hand%s2" % _f] = "Hand%s3" % _f
UPRIGHT = ("Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftShoulder", "RightShoulder")   # moved and stretched, never turned


def to_blender(v):
    """MakeHuman (decimetres, y up, facing +z) -> Blender (metres, z up, facing -y)."""
    v = np.asarray(v, dtype=np.float64)
    return np.stack([v[..., 0], -v[..., 2], v[..., 1]], axis=-1) * 0.1


class Base:
    """The base mesh as it comes: vertices, faces by group, UVs, joint cubes, weights."""

    def __init__(self):
        V, VT, F, FT, G = [], [], [], [], []
        g = None
        with gzip.open(os.path.join(MH, "base.obj.gz"), "rt") as fh:
            for line in fh:
                p = line.split()
                if not p:
                    continue
                if p[0] == "v":
                    V.append([float(x) for x in p[1:4]])
                elif p[0] == "vt":
                    VT.append([float(x) for x in p[1:3]])
                elif p[0] == "g":
                    g = p[1]
                elif p[0] == "f":
                    c = [x.split("/") for x in p[1:]]
                    F.append([int(x[0]) - 1 for x in c])
                    FT.append([int(x[1]) - 1 for x in c])
                    G.append(g)
        self.v = to_blender(V)
        self.vt = np.array(VT)
        self.f, self.ft, self.g = F, FT, G
        self.groups = {}
        for f, g in zip(F, G):
            self.groups.setdefault(g, set()).update(f)
        self.groups = {k: np.array(sorted(s)) for k, s in self.groups.items()}
        self.rig = json.load(open(os.path.join(MH, "rig.mixamo.json")))["bones"]
        w = json.load(gzip.open(os.path.join(MH, "weights.mixamo.json.gz"), "rt"))["weights"]
        self.bones = sorted(self.rig.keys())
        self.bone_i = {b: i for i, b in enumerate(self.bones)}
        W = np.zeros((len(self.v), len(self.bones)))
        for b, pairs in w.items():
            for i, x in pairs:
                W[i, self.bone_i[b]] = x
        tot = W.sum(1, keepdims=True)
        self.w = W / np.where(tot > 0, tot, 1.0)
        self._targets = {}

    def faces(self, group):
        return [(f, ft) for f, ft, g in zip(self.f, self.ft, self.g) if g == group]

    def target(self, name):
        if name not in self._targets:
            d = np.zeros_like(self.v)
            with gzip.open(os.path.join(MH, "targets", name + ".target.gz"), "rt") as fh:
                for line in fh:
                    p = line.split()
                    if len(p) == 4 and not p[0].startswith("#"):
                        d[int(p[0])] = to_blender([float(x) for x in p[1:]])
            self._targets[name] = d
        return self._targets[name]

    def mirror(self):
        """Each vertex's opposite number across the middle of the body. Where several lie on
        one spot (the closed lips), the one whose neighbours are opposite this one's."""
        if not hasattr(self, "_mirror"):
            near = [set() for _ in self.v]
            for f in self.f:
                for i in range(len(f)):
                    near[f[i]].add(f[i - 1])
                    near[f[i - 1]].add(f[i])
            cell = 5e-4
            grid = {}
            for i, p in enumerate(self.v):
                grid.setdefault(tuple(np.floor(p / cell).astype(int)), []).append(i)
            picks = []
            for i, p in enumerate(self.v):
                q = p * np.array([-1.0, 1.0, 1.0])
                c = np.floor(q / cell).astype(int)
                them = [j for dx in (-1, 0, 1) for dy in (-1, 0, 1) for dz in (-1, 0, 1) for j in grid.get((c[0] + dx, c[1] + dy, c[2] + dz), ())]
                them = [j for j in them if len(near[j]) == len(near[i])] or them or [int(np.argmin(((self.v - q) ** 2).sum(1)))]
                them.sort(key=lambda j: ((self.v[j] - q) ** 2).sum())
                picks.append(them)
            out = np.array([c[0] for c in picks])
            loose = [i for i, c in enumerate(picks) if len(c) > 1]
            for _ in range(12):
                for i in loose:
                    want = {int(out[n]) for n in near[i]}
                    out[i] = max(picks[i], key=lambda j: len(want & near[j]))
            self._mirror = out
        return self._mirror

    def shaped(self, recipe, face=None, even=False):
        """The mesh with a body's targets on it, and `face`'s on the head alone. even: both
        halves of the face alike (MakeHuman's come from scans, one eye lower than the other)."""
        v = self.v.copy()
        for name, k in recipe.items():
            v += self.target(name) * k
        if face:
            on = self.head_mask()[:, None]
            for name, k in face.items():
                v += self.target(name) * k * on
            if even:
                v += (0.5 * (v + v[self.mirror()] * np.array([-1.0, 1.0, 1.0])) - v) * on
        return v

    def head_mask(self):
        """1 on the head (and the eyes and lashes in it), fading out down the neck."""
        x = np.clip((self.w[:, self.bone_i[P + "Head"]] - 0.15) / 0.75, 0.0, 1.0)
        m = x * x * (3.0 - 2.0 * x)
        for g, idx in self.groups.items():
            if g.startswith("helper-") and any(k in g for k in ("eye", "teeth", "tongue")):
                m[idx] = 1.0
        return m

    def _pos(self, spec, v):
        if spec["strategy"] == "CUBE":
            return v[self.groups[spec["cube_name"]]].mean(0)
        return v[spec["vertex_indices"]].mean(0)

    def joints(self, v):
        """bone -> (head, tail) on a shaped mesh."""
        return {b: (self._pos(d["head"], v), self._pos(d["tail"], v)) for b, d in self.rig.items()}


def _rot_between(a, b):
    """The smallest rotation taking direction a to direction b."""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    c = float(a @ b)
    ax = np.cross(a, b)
    s = np.linalg.norm(ax)
    if s < 1e-8:
        return np.eye(3)
    ax /= s
    K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
    return np.eye(3) + s * K + (1 - c) * (K @ K)


def _quat(R):
    """Rotation matrix -> quaternion (w, x, y, z)."""
    t = np.trace(R)
    if t > 0:
        r = np.sqrt(1.0 + t) * 2
        q = [0.25 * r, (R[2, 1] - R[1, 2]) / r, (R[0, 2] - R[2, 0]) / r, (R[1, 0] - R[0, 1]) / r]
    else:
        i = int(np.argmax(np.diag(R)))
        j, k = (i + 1) % 3, (i + 2) % 3
        r = np.sqrt(1.0 + R[i, i] - R[j, j] - R[k, k]) * 2
        q = [0.0] * 4
        q[0] = (R[k, j] - R[j, k]) / r
        q[1 + i] = 0.25 * r
        q[1 + j] = (R[j, i] + R[i, j]) / r
        q[1 + k] = (R[k, i] + R[i, k]) / r
    return np.array(q)


def _qmul(a, b):
    w1, x1, y1, z1 = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    w2, x2, y2, z2 = b[..., 0], b[..., 1], b[..., 2], b[..., 3]
    return np.stack([w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2, w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
                     w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2, w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2], axis=-1)


def dq_skin(v, W, rigid):
    """Dual-quaternion skinning: `rigid` is a list of (R, t) per column of W (p -> R p + t).
    Unlike a plain blend it keeps the volume of a joint that turns a long way."""
    qr = np.array([_quat(R) for R, t in rigid])
    tq = np.array([[0.0, t[0], t[1], t[2]] for R, t in rigid])
    qd = 0.5 * _qmul(tq, qr)
    lead = qr[np.argmax(W, axis=1)]                         # blend on the same side of the sphere
    sign = np.where(lead @ qr.T < 0, -1.0, 1.0)
    Ws = W * sign
    br, bd = Ws @ qr, Ws @ qd
    n = np.linalg.norm(br, axis=1, keepdims=True)
    br, bd = br / n, bd / n
    w, x, y, z = br[:, 0], br[:, 1], br[:, 2], br[:, 3]
    R = np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y),
                  2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x),
                  2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)], axis=1).reshape(-1, 3, 3)
    conj = br * np.array([1.0, -1.0, -1.0, -1.0])
    t = 2.0 * _qmul(bd, conj)[:, 1:]
    return np.einsum("nij,nj->ni", R, v) + t


HAND_SIZE = 0.93         # hands against MakeHuman's own (its hands are large for a figure this small on screen)
BROAD = {"m": 1.20, "f": 1.06}     # collar bones against MakeHuman's own: how broad the shoulders are
ARM_GIRTH = {"m": (1.08, 1.05), "f": (1.0, 1.0)}   # upper arm, forearm: thickness against MakeHuman's own


def fit(base, v, rest, sex="m"):
    """Poses a shaped mesh for the Y Bot's animations: `rest` is bone -> head (metres) of
    the Y Bot's rest skeleton. Returns (vertices, joints): where each bone's head ends up.

    The body is never bent to the Y Bot's skeleton (its spine slouches: shoulders well
    behind the hips, head forward again; a body forced onto that came out hollow-chested
    with a long forward neck). Instead the game moves the skeleton's joints to this
    body's (scripts/iso/angler_model.gd reads them from joints.json); the animations
    only turn bones, so they play the same. So: the body stands as MakeHuman shaped it,
    scaled so its shoulders are at the Y Bot's height over the Y Bot's hips; each arm
    and leg bone is stretched to the Y Bot's length and turned to point the way the Y
    Bot's does (arms out in a T, blended with dual quaternions so the shoulders keep
    their volume), hanging from the body's own joints; the collar bones are lengthened
    a little (BROAD); the hands keep their natural size."""
    v = v.copy()
    J = {b: h for b, (h, t) in base.joints(v).items()}
    Y = {b: np.array(rest[b]) for b in J}
    arm = 0.5 * (J[P + "LeftArm"] + J[P + "RightArm"])
    s = (Y[P + "LeftArm"][2] - Y[P + "Hips"][2]) / (arm[2] - J[P + "Hips"][2])
    move = Y[P + "Hips"] - J[P + "Hips"] * s
    move[0] = 0.0                                    # (the rig's hips sit off to one side: going by them put every face 4 mm off its own middle)
    v = v * s + move
    J = {b: h * s + move for b, h in J.items()}
    S, J2, Rb, To = {}, {}, {}, {}

    def info(b):
        short = b[len(P):]
        key = short.replace("Left", "").replace("Right", "")
        side = "Left" if "Left" in short else ("Right" if "Right" in short else "")
        child = CHILD.get(key)
        return short, key, (P + side + child) if child else None

    def visit(b):
        if b in S:
            return
        parent = base.rig[b]["parent"]
        if parent:
            visit(parent)
            J2[b] = J2[parent] + S[parent] @ (J[b] - J[parent])
        else:
            J2[b] = J[b]
        short, key, cb = info(b)
        in_hand = "Hand" in key
        if key == "Shoulder":                              # collar bones: longer, not turned
            d = J[cb] - J[b]
            d[1] = d[2] = 0.0
            d /= np.linalg.norm(d)
            S[b], Rb[b] = np.eye(3) + (BROAD[sex] - 1.0) * np.outer(d, d), np.eye(3)
        elif short in UPRIGHT:                             # the trunk and head stay as they are
            S[b], Rb[b] = np.eye(3), np.eye(3)
        elif cb is None:
            S[b], Rb[b] = S[parent], Rb[parent]
        else:
            dj, dy = J[cb] - J[b], Y[cb] - Y[b]
            lj, ly = np.linalg.norm(dj), np.linalg.norm(dy)
            d = dj / lj
            if in_hand:
                S[b] = np.eye(3) * (HAND_SIZE / s)
            else:
                g = {"Arm": ARM_GIRTH[sex][0], "ForeArm": ARM_GIRTH[sex][1]}.get(key, 1.0)
                S[b] = np.eye(3) * g + (ly / lj - g) * np.outer(d, d)
            Rb[b] = _rot_between(dj, dy)
        # every joint hangs from its parent's, so nothing is pulled toward the Y Bot's own proportions
        To[b] = To[parent] + Rb[parent] @ (J2[b] - J2[parent]) if parent else J2[b]
        if key == "UpLeg":
            To[b][2] = Y[b][2]                             # (the legs are the Y Bot's length, so this puts the soles on the ground)

    for b in base.bones:
        visit(b)
    # 1. stretch
    v1 = np.zeros_like(v)
    for b in base.bones:
        w = base.w[:, base.bone_i[b]]
        idx = np.nonzero(w > 0)[0]
        v1[idx] += w[idx, None] * ((v[idx] - J[b]) @ S[b].T + J2[b])
    none = base.w.sum(1) < 1e-6                      # (helper cubes: carried by nothing)
    v1[none] = v[none]
    # 2. turn and move
    rigid = [(Rb[b], To[b] - Rb[b] @ J2[b]) for b in base.bones]
    out = dq_skin(v1, base.w, rigid)
    out[none] = v1[none]
    joints = {b: To[b] for b in base.bones}
    return out, joints


def ybot_rest(path):
    """Imports the Y Bot and returns (armature object, {bone: head position})."""
    import bpy
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    arm = next(o for o in new if o.type == "ARMATURE")
    for o in new:
        if o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.context.view_layer.update()
    rest = {b.name: tuple(arm.matrix_world @ b.head_local) for b in arm.data.bones}
    return arm, rest
