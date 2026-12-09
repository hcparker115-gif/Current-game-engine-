#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Writes the creature-forge definitions for Ashen Court's characters (proposed, awaiting approval):

    python3 forge/characters/make_defs.py            # writes hero.json, skeleton.json, ghoul.json, brute.json
    python3 <engine>/tools/forge/forge.py forge/characters/hero.json

All four share one humanoid joint set, scaled and reshaped per character. Definition space:
metres, +Y up, +Z forward, character right = -X (_L bones on +X). Surfaces use the forge's
"slots" mode: the body is split into named material regions by bone, hard parts carry their own
material names, and the game puts approved materials on those names (preview colours otherwise).

Clip timings follow scripts/moves.gd: each attack clip is wind-up + active + recovery long, with the
blow at the end of the wind-up, so the game can play it from the start of the attack.

Pose angles (degrees, armature axes, about each bone's head):
  pitch +  swings a hanging limb forward (and leans an upright spine back)
  yaw   +  turns toward the character's left (+X)
  roll  +  lifts a +X (left) limb outward; on a right limb, - lifts it outward
"""
import copy, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "scripts"))   # nothing imported; keeps -I runs tidy

# ------------------------------------------------------------------ timings (mirror scripts/moves.gd)

HERO_ATTACKS = {
    "light1": (0.13, 0.10, 0.30), "light2": (0.11, 0.10, 0.32), "light3": (0.20, 0.12, 0.48),
    "heavy": (0.42, 0.14, 0.55), "riposte": (0.10, 0.12, 0.40),
}
ENEMY_ATTACK = {"skeleton": (0.6, 0.12, 0.7), "ghoul": (0.38, 0.10, 0.55), "brute": (1.0, 0.16, 1.0)}
STAGGER = {"skeleton": 0.7, "ghoul": 0.55, "brute": 1.1}
DODGE_TIME = 0.46
HURT_TIME = 0.35
HEAL_TIME = 0.9
RISE_TIME = 1.6

# ------------------------------------------------------------------ the shared humanoid


def humanoid(h=1.0, w=1.0, hunch=0.0, rs=1.0, rmin=0.0):
    """Joints for a 1.84 m adult at h=1, w=1. `w` widens the frame; `hunch` pushes the upper body
    forward (metres at the head); `rs` scales the joint radii (thin bones), never below `rmin`."""
    J = {}

    def put(name, x, y, z, r):
        k = w * rs
        rr = [max(r[0] * k, rmin), max(r[1] * k, rmin)] if isinstance(r, list) else max(r * k, rmin)
        J[name] = [round(x * w, 4), round(y * h, 4), round(z + hunch * max(0.0, (y - 1.0) / 0.84), 4), rr]

    put("ground", 0, 0, 0, 0.02)
    put("ground_fwd", 0, 0, 0.25, 0.02)
    put("pelvis", 0, 0.98, 0.0, [0.11, 0.08])
    put("spine1", 0, 1.10, -0.01, 0.10)
    put("spine2", 0, 1.24, -0.02, 0.105)
    put("chest", 0, 1.38, -0.02, 0.11)
    put("neck_base", 0, 1.53, -0.02, 0.055)
    put("head_base", 0, 1.62, 0.0, 0.055)
    put("head_top", 0, 1.83, 0.01, 0.05)
    put("jaw_root", 0, 1.645, 0.02, 0.04)
    put("jaw_tip", 0, 1.595, 0.085, 0.03)
    for s, sx in (("L", 1), ("R", -1)):
        put(f"clav_root_{s}", 0.04 * sx, 1.47, -0.02, 0.05)
        put(f"shoulder_{s}", 0.20 * sx, 1.47, -0.03, 0.05)
        put(f"elbow_{s}", 0.24 * sx, 1.18, -0.05, 0.04)
        put(f"wrist_{s}", 0.265 * sx, 0.93, -0.01, 0.031)
        put(f"palm_{s}", 0.275 * sx, 0.845, 0.01, [0.038, 0.021])
        put(f"hip_{s}", 0.095 * sx, 0.93, 0.0, 0.07)
        put(f"knee_{s}", 0.11 * sx, 0.52, 0.02, 0.048)
        put(f"ankle_{s}", 0.12 * sx, 0.09, -0.03, 0.036)
        put(f"heel_{s}", 0.12 * sx, 0.04, -0.065, 0.036)
        put(f"ball_{s}", 0.125 * sx, 0.035, 0.085, [0.045, 0.024])
        put(f"toe_{s}", 0.125 * sx, 0.03, 0.145, [0.036, 0.019])
    return J


BONES = [
    ["root", "", "ground", "ground_fwd", {"skin": False, "deform": False}],
    ["pelvis", "root", "pelvis", "spine1"],
    ["spine_01", "pelvis", "spine1", "spine2"],
    ["spine_02", "spine_01", "spine2", "chest"],
    ["chest", "spine_02", "chest", "neck_base"],
    ["neck", "chest", "neck_base", "head_base"],
    ["head", "neck", "head_base", "head_top"],
    ["jaw", "head", "jaw_root", "jaw_tip"],
]
for _s in ("L", "R"):
    BONES += [
        [f"clavicle_{_s}", "chest", f"clav_root_{_s}", f"shoulder_{_s}"],
        [f"upper_arm_{_s}", f"clavicle_{_s}", f"shoulder_{_s}", f"elbow_{_s}"],
        [f"forearm_{_s}", f"upper_arm_{_s}", f"elbow_{_s}", f"wrist_{_s}"],
        [f"hand_{_s}", f"forearm_{_s}", f"wrist_{_s}", f"palm_{_s}"],
    ]
for _s in ("L", "R"):
    BONES += [
        [f"thigh_{_s}", "pelvis", f"hip_{_s}", f"knee_{_s}"],
        [f"shin_{_s}", f"thigh_{_s}", f"knee_{_s}", f"ankle_{_s}"],
        [f"foot_{_s}", f"shin_{_s}", f"ankle_{_s}", f"ball_{_s}"],
        [f"toe_{_s}", f"foot_{_s}", f"ball_{_s}", f"toe_{_s}"],
    ]
SKIN_EDGES = [["pelvis", "hip_L"], ["pelvis", "hip_R"], ["chest", "clav_root_L"], ["chest", "clav_root_R"],
              ["jaw_root", "head_base"], ["ankle_L", "heel_L"], ["ankle_R", "heel_R"]]


def fists(curl=62, r=0.012, spacing=0.019, lengths=(0.04, 0.028, 0.022), thumb=(0.034, 0.026)):
    """Closed hands (they hold weapons, or claw). Fingers curl toward the palm (inward, toward the body)."""
    return [{"hand": f"hand_{s}", "side": s, "palm_normal": [-sx, 0, 0], "thumb_side": -sx, "curl": curl,
             "radius": r, "spacing": spacing, "lengths": list(lengths), "thumb_lengths": list(thumb)}
            for s, sx in (("L", 1), ("R", -1))]


def mirror_pose(p):
    """Swap _L/_R and flip yaw and roll: the same move done with the other side."""
    out = {}
    for bn, v in p.items():
        n = bn[:-2] + ("_R" if bn.endswith("_L") else "_L") if bn[-2:] in ("_L", "_R") else bn
        q = dict(v)
        for k in ("yaw", "roll"):
            if k in q:
                q[k] = -q[k]
        if "move" in q:
            q["move"] = [-q["move"][0], q["move"][1], q["move"][2]]
        out[n] = q
    return out


CROUCH = lambda k: {f"thigh_{s}": {"pitch": 28 * k} for s in "LR"} | {f"shin_{s}": {"pitch": -56 * k} for s in "LR"} | \
    {f"foot_{s}": {"pitch": 28 * k} for s in "LR"}


def stance(k=1.0, lead="L"):
    """A fighting stance: knees bent, the lead foot forward, the back foot behind."""
    b = "R" if lead == "L" else "L"
    return {f"thigh_{lead}": {"pitch": 34 * k, "roll": (6 if lead == "L" else -6) * k},
            f"shin_{lead}": {"pitch": -40 * k}, f"foot_{lead}": {"pitch": 6 * k},
            f"thigh_{b}": {"pitch": -4 * k, "roll": (-5 if lead == "L" else 5) * k},
            f"shin_{b}": {"pitch": -34 * k}, f"foot_{b}": {"pitch": 38 * k},
            "pelvis": {"yaw": (-10 if lead == "L" else 10) * k}}


def merge(*poses):
    out = {}
    for p in poses:
        for bn, v in p.items():
            q = dict(out.get(bn, {}))
            for k, x in v.items():
                if k in ("pitch", "yaw", "roll", "turn"):
                    q[k] = q.get(k, 0.0) + x
                else:
                    q[k] = x
            out[bn] = q
    return out


def key(t, pose, ease=None):
    k = {"t": round(t, 4), "pose": pose}
    if ease:
        k["ease"] = ease
    return k


def walk_gait(stride, knee, lean=0.0, arm_amp=14, length=1.0, hold=None, spine_yaw=6, bob=1.5, arms=True):
    g = {"stride": stride, "knee": knee, "knee_base": 8, "foot": 14, "lean": lean,
         "legs": [{"thigh": "thigh_L", "shin": "shin_L", "foot": "foot_L", "phase": 0.0},
                  {"thigh": "thigh_R", "shin": "shin_R", "foot": "foot_R", "phase": 0.5}],
         "arms": ([{"bone": "upper_arm_R", "amp": arm_amp, "phase": 0.0, "base": 0},
                   {"bone": "upper_arm_L", "amp": arm_amp, "phase": 0.5, "base": 0}] if arms else []),
         "spine": [{"bone": "spine_01", "yaw": spine_yaw, "pitch": 0, "bob": bob}, {"bone": "chest", "yaw": -spine_yaw * 0.7}],
         "hold": hold or {}}
    return {"length": length, "loop": True, "gait": g}


# ------------------------------------------------------------------ the hero

def hero():
    J = humanoid()
    # an armed fighter's guard: sword arm (right) bent with the blade forward, shield arm (left)
    # across the body
    base = {"upper_arm_R": {"pitch": 14, "roll": -8}, "forearm_R": {"pitch": 50}, "hand_R": {"pitch": -38},
            "upper_arm_L": {"pitch": 26, "roll": 12}, "forearm_L": {"pitch": 70, "yaw": -30}}
    guard = merge(stance(0.6, "L"), {"spine_01": {"pitch": -4}, "chest": {"yaw": -6}, "head": {"yaw": 6}})
    clips = {}
    clips["idle"] = {"length": 2.6, "loop": True, "keys": [
        key(0.0, guard), key(1.3, merge(guard, {"spine_02": {"pitch": 2}, "chest": {"pitch": 2}, "head": {"pitch": -2},
                                                 "upper_arm_R": {"pitch": 2}}, CROUCH(0.04))), key(2.6, guard)]}
    clips["run"] = walk_gait(30, 62, lean=-4, arm_amp=12, length=0.72,
                             hold={"spine_01": {"pitch": -8}, "head": {"pitch": 6}, "forearm_R": {"pitch": 10}})
    clips["walk"] = walk_gait(20, 40, arm_amp=8, length=1.0, hold={"spine_01": {"pitch": -3}})

    def attack(name, wind, strike, follow, crouch=0.5):
        w, a, r = HERO_ATTACKS[name]
        L = w + a + r
        st = stance(0.8, "L")
        return {"length": round(L, 4), "keys": [
            key(0.0, guard),
            key(w, merge(st, CROUCH(crouch * 0.4), wind), "out"),
            key(w + a, merge(st, CROUCH(crouch), strike), "in"),
            key(w + a + r * 0.45, merge(st, CROUCH(crouch * 0.6), follow), "out"),
            key(L, guard)]}

    def arm(up=0.0, roll=0.0, turn=0.0, fore=0.0, hand=0.0, hand_roll=0.0, side="R"):
        """Absolute sword-arm angles: the base pose is subtracted, so these are what the rig shows.
        up: raise forward; roll: raise out to the side (- for the right arm); turn: sweep the raised
        arm toward the left (+) or right (-); fore: bend the elbow; hand: tip the blade."""
        bp = lambda bn, k: base.get(f"{bn}_{side}", {}).get(k, 0.0)
        return {f"upper_arm_{side}": {"pitch": up - bp("upper_arm", "pitch"), "roll": roll - bp("upper_arm", "roll"), "turn": turn},
                f"forearm_{side}": {"pitch": fore - bp("forearm", "pitch"), "yaw": -bp("forearm", "yaw")},
                f"hand_{side}": {"pitch": hand - bp("hand", "pitch"), "roll": hand_roll}}

    # Each cut: the wind-up loads the twist, the blade crosses the centre line level at the blow
    # (end of the wind-up + active), the follow-through carries the twist on.
    tw = lambda y, p=0.0: {"spine_01": {"yaw": y * 0.45, "pitch": p}, "chest": {"yaw": y * 0.55}, "head": {"yaw": -y * 0.6}}
    # light 1: a forehand cut, right to left
    clips["light1"] = attack("light1",
        merge(tw(-28), arm(75, -40, -50, 60, -40)),
        merge(tw(4, -8), arm(85, -5, 0, 5, -98)),
        merge(tw(26, -6), arm(70, 0, 55, 10, -80)))
    # light 2: the backhand return, left to right
    clips["light2"] = attack("light2",
        merge(tw(24), arm(75, 0, 55, 80, -40)),
        merge(tw(-4, -8), arm(85, -5, 0, 5, -98)),
        merge(tw(-24, -6), arm(70, -30, -55, 10, -80)))
    # light 3: an overhead cut, high to low, with a step in
    clips["light3"] = attack("light3",
        merge(tw(-8, 8), {"spine_02": {"pitch": 6}, "head": {"pitch": -6}, "upper_arm_L": {"pitch": 10}}, arm(165, -42, 0, 60, -20)),
        merge(tw(4, -22), {"spine_02": {"pitch": -8}, "head": {"pitch": 16}}, arm(80, -5, 0, 5, -92)),
        merge(tw(2, -20), {"spine_02": {"pitch": -6}, "head": {"pitch": 14}}, arm(40, -5, 0, 10, -80)), crouch=0.9)
    # heavy: a big cleave, drawn far back over the right shoulder
    clips["heavy"] = attack("heavy",
        merge(tw(-34, 4), {"spine_02": {"yaw": -10}, "upper_arm_L": {"pitch": 14, "roll": 10}}, arm(150, -55, 0, 90, -20)),
        merge(tw(6, -24), {"spine_02": {"pitch": -10}, "head": {"pitch": 18}}, arm(78, -5, 0, 0, -92)),
        merge(tw(24, -22), {"spine_02": {"pitch": -8}, "head": {"pitch": 16}}, arm(35, 0, 25, 10, -75)), crouch=1.1)
    # riposte: a straight thrust, driven from the back leg
    clips["riposte"] = attack("riposte",
        merge(tw(-20), arm(30, -20, 0, 100, -60)),
        merge(tw(6, -16), {"head": {"pitch": 12}}, arm(88, 0, 0, 0, -112)),
        merge(tw(4, -14), {"head": {"pitch": 10}}, arm(75, 0, 0, 10, -105)), crouch=1.0)
    # block: shield up and forward, sword drawn back ready
    blk = merge(stance(0.9, "L"), CROUCH(0.2),
                {"spine_01": {"pitch": -8}, "chest": {"yaw": -10}, "head": {"pitch": 6, "yaw": 8},
                 "upper_arm_L": {"pitch": 34, "roll": -4}, "forearm_L": {"pitch": -14, "yaw": -12},
                 "upper_arm_R": {"pitch": 6, "roll": -14}, "forearm_R": {"pitch": 60}})
    clips["block"] = {"length": 1.0, "loop": True, "keys": [key(0.0, blk), key(0.5, merge(blk, CROUCH(0.04))), key(1.0, blk)]}
    clips["block_raise"] = {"length": 0.18, "keys": [key(0.0, guard), key(0.18, blk, "out")]}
    # roll: a forward roll. The body tumbles; the root turns the whole rig through a full circle.
    T = DODGE_TIME
    tuck = merge(CROUCH(1.6), {"spine_01": {"pitch": -40}, "spine_02": {"pitch": -24}, "chest": {"pitch": -14},
                               "neck": {"pitch": -14}, "head": {"pitch": -12},
                               "upper_arm_R": {"pitch": 60, "roll": 20}, "forearm_R": {"pitch": 60},
                               "upper_arm_L": {"pitch": 60, "roll": -10}, "forearm_L": {"pitch": 80}})
    clips["roll"] = {"length": T, "ground": "all", "keys": [
        key(0.0, guard),
        key(T * 0.15, merge(tuck, {"pelvis": {"pitch": -50}}), "in"),
        key(T * 0.45, merge(tuck, {"pelvis": {"pitch": -180}}), "linear"),
        key(T * 0.75, merge(tuck, {"pelvis": {"pitch": -300}}), "linear"),
        key(T, merge(guard, {"pelvis": {"pitch": -360}}), "out")]}
    # hurt: knocked back a step
    hurt = merge(stance(0.6, "L"), {"spine_01": {"pitch": 12, "yaw": 8}, "spine_02": {"pitch": 8}, "chest": {"pitch": 6},
                                    "head": {"pitch": -14, "yaw": -10}, "upper_arm_R": {"pitch": -10, "roll": -24},
                                    "upper_arm_L": {"roll": 26}})
    clips["hurt"] = {"length": HURT_TIME, "keys": [key(0.0, guard), key(0.08, hurt, "out"), key(HURT_TIME, guard)]}
    # heal: drink from the flask (left hand to the mouth), sword lowered
    sip = merge(stance(0.3, "L"), {"spine_02": {"pitch": 6}, "head": {"pitch": -24}, "neck": {"pitch": -8},
                                   "upper_arm_L": {"pitch": 80, "roll": -22, "yaw": -10}, "forearm_L": {"pitch": 104, "yaw": -30},
                                   "upper_arm_R": {"pitch": 4, "roll": -6}, "forearm_R": {"pitch": 24}})
    clips["heal"] = {"length": HEAL_TIME, "keys": [key(0.0, guard), key(0.3, sip, "out"), key(0.65, merge(sip, {"head": {"pitch": -8}})),
                                                   key(HEAL_TIME, guard)]}
    # death: knees give, falls forward onto the side
    T = 1.6
    clips["death"] = {"length": T, "ground": "all", "keys": [
        key(0.0, guard),
        key(0.35, merge(CROUCH(1.2), {"spine_01": {"pitch": 14}, "head": {"pitch": -20}, "upper_arm_R": {"pitch": -10, "roll": -30},
                                      "upper_arm_L": {"roll": 30}}), "out"),
        key(0.9, merge(CROUCH(1.8), {"pelvis": {"pitch": -60, "roll": 20}, "spine_01": {"pitch": -20}, "head": {"pitch": 10, "yaw": 30},
                                     "upper_arm_R": {"pitch": 40, "roll": -40}, "upper_arm_L": {"pitch": 60, "roll": 20}}), "in"),
        key(T, merge(CROUCH(0.6), {"pelvis": {"pitch": -88, "roll": 30}, "spine_01": {"pitch": -6}, "head": {"pitch": 4, "yaw": 50},
                                   "upper_arm_R": {"pitch": 90, "roll": -60}, "upper_arm_L": {"pitch": 100, "roll": 30},
                                   "thigh_L": {"pitch": 30}, "shin_L": {"pitch": -50}}), "out")]}

    masses = [
        {"at": [0, 1.38, 0.03], "radii": [0.185, 0.13, 0.125]},                     # chest (padded)
        {"at": [0, 1.40, -0.06], "radii": [0.165, 0.12, 0.08]},                     # upper back
        {"at": [0, 1.20, 0.0], "radii": [0.16, 0.14, 0.12]},                        # belly
        {"at": [0, 1.04, -0.01], "radii": [0.15, 0.08, 0.10]},                      # hips
        {"at": [0.065, 0.96, -0.05], "radii": [0.07, 0.07, 0.06], "mirror": True},  # seat
        {"at": [0, 1.73, 0.015], "radii": [0.085, 0.11, 0.1]},                      # cranium
        {"at": [0, 1.655, 0.05], "radii": [0.06, 0.06, 0.06]},                      # face
        {"bone": "clavicle_L", "t": 1.0, "radii": [0.065, 0.065, 0.07], "mirror": True},   # deltoids
        {"bone": "upper_arm_L", "t": 0.42, "radii": [0.05, 0.05, 0.14], "mirror": True},
        {"bone": "forearm_L", "t": 0.3, "radii": [0.045, 0.042, 0.12], "mirror": True},
        {"bone": "thigh_L", "t": 0.38, "radii": [0.08, 0.08, 0.2], "shift": [0, 0, 0.01], "mirror": True},
        {"bone": "shin_L", "t": 0.3, "radii": [0.055, 0.058, 0.13], "shift": [0, 0, -0.02], "mirror": True},
        {"bone": "shin_L", "t": 0.82, "radii": [0.055, 0.055, 0.08], "mirror": True},   # boot cuff
        {"bone": "foot_L", "t": 0.45, "radii": [0.05, 0.035, 0.085], "mirror": True},
    ]
    parts = [
        # open-faced steel helm: a dome over the crown and a nasal, cheek guards
        {"name": "helm", "type": "core", "bone": "head", "material": "brushed_steel",
         "at": [0, 1.775, -0.012], "radius": [0.12, 0.118, 0.128], "subdiv": 3},
        {"name": "helm_rim", "type": "shell", "bone": "head", "material": "brushed_steel",
         "from": [0, 1.735, -0.012], "to": [0, 1.758, -0.012], "ref": [0, 0, -1], "radius": [0.125, 0.123],
         "angles": [-180, 180], "thickness": 0.012, "segs": [16, 1]},
        {"name": "nasal", "type": "plate", "bone": "head", "material": "brushed_steel",
         "at": [0, 1.70, 0.118], "up": [0, 1, 0.1], "out": [0, 0, 1], "size": [0.022, 0.07],
         "outline": [[-0.5, 0.6], [0.5, 0.6], [0.35, -0.5], [-0.35, -0.5]], "thick": 0.008},
        {"name": "cheek_L", "type": "shell", "bone": "head", "material": "brushed_steel",
         "from": [0, 1.74, -0.012], "to": [0, 1.62, 0.0], "ref": [1, 0, 0], "radius": [0.122, 0.096],
         "angles": [-40, 60], "thickness": 0.01, "segs": [5, 2], "mirror": True},
        # pauldrons: layered steel over each shoulder
        {"name": "pauldron_L", "type": "shell", "bone": "clavicle_L", "material": "brushed_steel",
         "from": [0.12, 1.52, -0.03], "to": [0.27, 1.40, -0.03], "ref": [0, 1, 0], "radius": [0.09, 0.1],
         "angles": [-110, 110], "thickness": 0.012, "segs": [9, 3], "jag": 0.0, "mirror": True},
        {"name": "pauldron2_L", "type": "shell", "bone": "upper_arm_L", "material": "brushed_steel",
         "from": [0.2, 1.40, -0.03], "to": [0.22, 1.32, -0.035], "ref": [1, 0, 0], "radius": [0.085, 0.082],
         "angles": [-120, 120], "thickness": 0.01, "segs": [9, 1], "mirror": True},
        # vambraces on the forearms
        {"name": "vambrace_L", "type": "shell", "bone": "forearm_L", "material": "brushed_steel",
         "from": [0.247, 1.10, -0.04], "to": [0.263, 0.96, -0.015], "ref": [1, 0, 0], "radius": [0.055, 0.045],
         "angles": [-150, 150], "thickness": 0.008, "segs": [10, 2], "mirror": True},
        # belt and buckle
        {"name": "belt", "type": "shell", "bone": "pelvis", "material": "leather",
         "from": [0, 1.02, 0.0], "to": [0, 1.07, -0.005], "ref": [0, 0, 1], "radius": [0.165, 0.16],
         "angles": [-180, 180], "thickness": 0.012, "segs": [18, 1]},
        {"name": "buckle", "type": "plate", "bone": "pelvis", "material": "brushed_steel",
         "at": [0, 1.045, 0.172], "up": [0, 1, 0], "out": [0, 0, 1], "size": [0.05, 0.045],
         "outline": [[-0.5, -0.5], [0.5, -0.5], [0.5, 0.5], [-0.5, 0.5]], "thick": 0.01},
        # gambeson skirts, front and back, split so the legs can move
        {"name": "skirt_front_L", "type": "shell", "bone": "thigh_L", "material": "woven_canvas",
         "from": [0.0, 1.03, 0.0], "to": [0.0, 0.78, 0.04], "ref": [0.35, 0, 1], "radius": [0.17, 0.2],
         "angles": [-32, 28], "thickness": 0.012, "segs": [5, 3], "jag": 0.008, "mirror": True},
        {"name": "skirt_back_L", "type": "shell", "bone": "thigh_L", "material": "woven_canvas",
         "from": [0.0, 1.03, 0.0], "to": [0.0, 0.78, -0.05], "ref": [0.35, 0, -1], "radius": [0.17, 0.2],
         "angles": [-28, 32], "thickness": 0.012, "segs": [5, 3], "jag": 0.008, "mirror": True},
        # flask on the right hip
        {"name": "flask", "type": "core", "bone": "pelvis", "material": "flask_glass",
         "at": [-0.17, 0.95, 0.04], "radius": [0.035, 0.05, 0.035], "subdiv": 2},
    ]
    regions = [
        {"material": "skin", "bones": ["neck", "head", "jaw"]},
        {"material": "leather", "bones": ["hand_*", "index_*", "middle_*", "ring_*", "pinky_*", "thumb_*",
                                          "shin_*", "foot_*", "toe_*"]},
    ]
    mats = {
        "woven_canvas": {"color": "#7a6448", "rough": 0.9},
        "leather": {"color": "#4a3426", "rough": 0.7},
        "skin": {"color": "#b98a6e", "rough": 0.6},
        "brushed_steel": {"color": "#a7a9ab", "rough": 0.35, "metal": 1.0},
        "flask_glass": {"color": "#8a2e24", "rough": 0.15},
    }
    checks = [
        {"name": "feet planted in the guard", "type": "feet_planted", "clip": "idle", "t": 0.0,
         "bones": ["foot_L", "foot_R"], "tol": 0.06, "slide": 0.3},
        {"name": "sword arm clears the helm in the overhead", "type": "clearance", "clip": "light3", "t": 0.2,
         "a": ["bone:forearm_R", "bone:hand_R"], "b": ["part:helm", "part:helm_rim"], "min": 0.01},
        {"name": "hips drop into the heavy", "type": "drop", "clip": "heavy", "t": 0.56, "bone": "pelvis", "min": 0.06},
        {"name": "steel parts move rigidly", "type": "rigid", "clip": "idle", "t": 0.0, "parts": ["part:*"]},
    ]
    return {"name": "hero", "about": "Ashen Court hero (proposed): gambeson, open-faced helm, pauldrons, vambraces, boots.",
            "seed": 11, "voxel": 0.0075, "smooth": 3, "body_tris": 9000,
            "surface": "slots", "body_material": "woven_canvas", "body_regions": regions,
            "joints": J, "bones": BONES, "skin_edges": SKIN_EDGES, "digits": fists(),
            "masses": masses, "parts": parts, "materials": mats, "base_pose": base,
            "feet": ["foot_L", "foot_R", "toe_L", "toe_R"], "clips": clips, "checks": checks}



# ------------------------------------------------------------------ enemies

def scaled_masses(ms, h=1.0, w=1.0):
    """Masses written for the 1.84 m frame, stretched to h (height) and w (width, and girth)."""
    out = []
    for m in ms:
        q = copy.deepcopy(m)
        if "at" in q:
            q["at"] = [q["at"][0] * w, q["at"][1] * h, q["at"][2] * w]
            q["radii"] = [q["radii"][0] * w, q["radii"][1] * h, q["radii"][2] * w]
        else:
            q["radii"] = [q["radii"][0] * w, q["radii"][1] * w, q["radii"][2] * h]
            if "shift" in q:
                q["shift"] = [x * w for x in q["shift"]]
        out.append(q)
    return out


def scaled_part(p, h=1.0, w=1.0):
    q = copy.deepcopy(p)
    for k in ("from", "to", "at"):
        if k in q:
            q[k] = [q[k][0] * w, q[k][1] * h, q[k][2] * w]
    if "radius" in q:
        q["radius"] = [x * w for x in q["radius"]] if isinstance(q["radius"], list) else q["radius"] * w
    if "size" in q:
        q["size"] = [q["size"][0] * w, q["size"][1] * h] if q["type"] == "plate" else q["size"]
    for k in ("thickness", "thick"):
        if k in q:
            q[k] = q[k] * w
    return q


def arm_abs(base, up=0.0, roll=0.0, turn=0.0, fore=0.0, hand=0.0, side="R"):
    bp = lambda bn, k: base.get(f"{bn}_{side}", {}).get(k, 0.0)
    return {f"upper_arm_{side}": {"pitch": up - bp("upper_arm", "pitch"), "roll": roll - bp("upper_arm", "roll"), "turn": turn},
            f"forearm_{side}": {"pitch": fore - bp("forearm", "pitch")},
            f"hand_{side}": {"pitch": hand - bp("hand", "pitch")}}


def enemy_attack(kind, rest, wind, strike, recover_mid):
    w, a, r = ENEMY_ATTACK[kind]
    L = w + a + r
    return {"length": round(L, 4), "keys": [
        key(0.0, rest), key(w * 0.85, wind, "out"), key(w, wind), key(w + a, strike, "in"),
        key(w + a + r * 0.5, recover_mid, "smooth"), key(L, rest)]}


def stagger_clip(kind, rest, hit):
    T = STAGGER[kind]
    return {"length": T, "keys": [key(0.0, rest), key(0.12, hit, "out"), key(T * 0.6, merge(hit, CROUCH(0.2))), key(T, rest)]}


def skeleton():
    J = humanoid(rs=0.36, rmin=0.013)
    J["pelvis"][3] = [0.045, 0.035]
    base = {"upper_arm_R": {"pitch": 18, "roll": -6}, "forearm_R": {"pitch": 44}, "hand_R": {"pitch": -46},
            "upper_arm_L": {"pitch": 8, "roll": 8}, "forearm_L": {"pitch": 24}}
    rest = merge(stance(0.4, "L"), {"spine_01": {"pitch": -4}, "head": {"pitch": 4}})
    arm = lambda *a, **k: arm_abs(base, *a, **k)
    clips = {
        "idle": {"length": 2.2, "loop": True, "keys": [
            key(0.0, rest), key(1.1, merge(rest, {"head": {"yaw": 8, "pitch": -3}, "jaw": {"pitch": -6}, "chest": {"pitch": 2}})), key(2.2, rest)]},
        "walk": walk_gait(24, 46, lean=-2, arm_amp=10, length=1.0, hold={"head": {"pitch": 4}, "jaw": {"pitch": -4}}),
        "attack": enemy_attack("skeleton", rest,
            merge(stance(0.8, "L"), CROUCH(0.2), {"spine_01": {"pitch": 8, "yaw": -14}, "chest": {"yaw": -10}, "head": {"yaw": 12},
                                                  "jaw": {"pitch": -14}}, arm(158, -36, 0, 70, -20)),
            merge(stance(0.9, "L"), CROUCH(0.5), {"spine_01": {"pitch": -24, "yaw": 6}, "spine_02": {"pitch": -8}, "head": {"pitch": 18},
                                                  "jaw": {"pitch": -20}}, arm(78, -5, 0, 5, -96)),
            merge(stance(0.7, "L"), CROUCH(0.3), {"spine_01": {"pitch": -18}, "head": {"pitch": 12}}, arm(40, -5, 0, 10, -80))),
        "stagger": stagger_clip("skeleton", rest, merge(stance(0.5, "L"), {"spine_01": {"pitch": 18, "yaw": 10}, "spine_02": {"pitch": 10},
            "head": {"pitch": -24, "yaw": -14}, "jaw": {"pitch": -22}}, arm(-10, -40, 0, 20, -40), arm(10, 40, 0, 10, 0, side="L"))),
        "death": {"length": 1.4, "ground": "all", "keys": [
            key(0.0, rest),
            key(0.3, merge(CROUCH(1.0), {"spine_01": {"pitch": 16}, "head": {"pitch": -26}, "jaw": {"pitch": -24}}), "out"),
            key(0.8, merge(CROUCH(1.9), {"pelvis": {"pitch": -30, "roll": 30}, "spine_01": {"pitch": -30}, "head": {"pitch": 20, "yaw": 30},
                                         "jaw": {"pitch": -30}}, arm(30, -50, 0, 30, -50)), "in"),
            key(1.4, merge(CROUCH(1.2), {"pelvis": {"pitch": -80, "roll": 70}, "spine_01": {"pitch": -10}, "head": {"pitch": 10, "yaw": 40},
                                         "jaw": {"pitch": -34}}, arm(80, -60, 0, 10, -40), arm(60, 40, 0, 20, 0, side="L")), "out")]},
    }
    masses = [
        {"at": [0, 1.735, 0.0], "radii": [0.075, 0.09, 0.095]},             # cranium
        {"at": [0, 1.67, 0.05], "radii": [0.055, 0.05, 0.05]},              # face and cheekbones
        {"bone": "jaw", "t": 0.6, "radii": [0.038, 0.02, 0.04]},            # mandible
        {"at": [0.07, 1.36, -0.08], "radii": [0.055, 0.075, 0.012], "mirror": True},   # shoulder blades
        {"at": [0.075, 1.0, -0.01], "radii": [0.06, 0.055, 0.03], "mirror": True},     # hip wings
        {"at": [0, 0.97, 0.0], "radii": [0.05, 0.04, 0.045]},               # sacrum
        {"bone": "shin_L", "t": 0.02, "radii": [0.026, 0.024, 0.03], "mirror": True},   # knee caps
        {"bone": "foot_L", "t": 0.5, "radii": [0.03, 0.014, 0.06], "mirror": True},
    ]
    ribs = []
    for i, (y, r) in enumerate([(1.18, 0.10), (1.235, 0.115), (1.29, 0.125), (1.345, 0.128), (1.40, 0.12)]):
        ribs.append({"name": f"rib_{i + 1}_L", "type": "shell", "bone": "spine_02" if i < 2 else "chest", "material": "bone",
                     "from": [0, y, -0.03], "to": [0, y + 0.022, -0.03], "ref": [0, 0, 1], "radius": [r, r],
                     "angles": [12, 168], "thickness": 0.012, "segs": [9, 1], "jag": 0.004, "mirror": True})
    parts = ribs + [
        {"name": "sternum", "type": "plate", "bone": "chest", "material": "bone",
         "at": [0, 1.30, 0.095], "up": [0, 1, -0.1], "out": [0, 0, 1], "size": [0.04, 0.2],
         "outline": [[-0.4, 0.5], [0.4, 0.5], [0.5, 0.1], [0.25, -0.5], [-0.25, -0.5], [-0.5, 0.1]], "thick": 0.014},
        {"name": "clavicle_bar_L", "type": "plate", "bone": "chest", "material": "bone",
         "at": [0.09, 1.46, 0.02], "up": [1, 0.05, -0.2], "out": [0, 1, 0.3], "size": [0.025, 0.16],
         "outline": [[-0.5, 0.5], [0.5, 0.5], [0.5, -0.5], [-0.5, -0.5]], "thick": 0.018, "mirror": True},
        {"name": "socket_L", "type": "core", "bone": "head", "material": "socket",
         "at": [0.032, 1.705, 0.088], "radius": [0.022, 0.02, 0.014], "subdiv": 2, "mirror": True},
        {"name": "nose_hole", "type": "core", "bone": "head", "material": "socket",
         "at": [0, 1.665, 0.098], "radius": [0.011, 0.016, 0.01], "subdiv": 1},
        # a rusted cap and a tattered canvas skirt: what's left of the gear
        {"name": "cap", "type": "shell", "bone": "head", "material": "brushed_steel",
         "from": [0, 1.75, -0.005], "to": [0, 1.85, -0.005], "ref": [0, 0, 1], "radius": [0.1, 0.05],
         "angles": [-180, 180], "thickness": 0.01, "segs": [14, 3], "jag": 0.004},
        {"name": "skirt_front_L", "type": "shell", "bone": "thigh_L", "material": "woven_canvas",
         "from": [0, 1.03, 0.0], "to": [0, 0.76, 0.03], "ref": [0.35, 0, 1], "radius": [0.13, 0.16],
         "angles": [-34, 30], "thickness": 0.01, "segs": [5, 3], "jag": 0.022, "mirror": True},
        {"name": "skirt_back_L", "type": "shell", "bone": "thigh_L", "material": "woven_canvas",
         "from": [0, 1.03, 0.0], "to": [0, 0.74, -0.04], "ref": [0.35, 0, -1], "radius": [0.13, 0.16],
         "angles": [-30, 34], "thickness": 0.01, "segs": [5, 3], "jag": 0.022, "mirror": True},
        {"name": "belt", "type": "shell", "bone": "pelvis", "material": "leather",
         "from": [0, 1.03, 0.0], "to": [0, 1.065, 0.0], "ref": [0, 0, 1], "radius": [0.125, 0.123],
         "angles": [-180, 180], "thickness": 0.01, "segs": [16, 1], "jag": 0.002},
    ]
    mats = {"bone": {"color": "#c8bda2", "rough": 0.75}, "socket": {"color": "#16120e", "rough": 0.9},
            "brushed_steel": {"color": "#7a5a42", "rough": 0.6, "metal": 0.6},
            "woven_canvas": {"color": "#5a4c3c", "rough": 0.9}, "leather": {"color": "#3a2a1e", "rough": 0.7}}
    checks = [
        {"name": "feet planted at rest", "type": "feet_planted", "clip": "idle", "t": 0.0,
         "bones": ["foot_L", "foot_R"], "tol": 0.06, "slide": 0.3},
        {"name": "hips drop into the chop", "type": "drop", "clip": "attack", "t": 0.72, "bone": "pelvis", "min": 0.05},
        {"name": "ribs and gear move rigidly", "type": "rigid", "clip": "idle", "t": 0.0, "parts": ["part:*"]},
    ]
    return {"name": "skeleton", "about": "Ashen Court skeleton warrior (proposed): bare bone, rusted cap, rotten skirt.",
            "seed": 23, "voxel": 0.0055, "smooth": 2, "body_tris": 9000,
            "surface": "slots", "body_material": "bone", "body_regions": [],
            "joints": J, "bones": BONES, "skin_edges": SKIN_EDGES,
            "digits": fists(curl=60, r=0.0075, spacing=0.016, lengths=(0.036, 0.026, 0.02), thumb=(0.03, 0.022)),
            "masses": masses, "parts": parts, "materials": mats, "base_pose": base,
            "feet": ["foot_L", "foot_R", "toe_L", "toe_R"], "clips": clips, "checks": checks}


def ghoul():
    h = 1.5 / 1.84 * 1.08        # it stands 1.5 m hunched
    J = humanoid(h=h, w=0.92, hunch=0.12, rs=0.8)
    for s, sx in (("L", 1), ("R", -1)):   # long arms that reach the knees
        J[f"wrist_{s}"][1] -= 0.1
        J[f"palm_{s}"][1] -= 0.12
        J[f"elbow_{s}"][1] -= 0.04
    base = {"spine_01": {"pitch": -14}, "spine_02": {"pitch": -12}, "chest": {"pitch": -6}, "neck": {"pitch": 18}, "head": {"pitch": 10},
            "upper_arm_L": {"pitch": 22, "roll": 8}, "forearm_L": {"pitch": 24}, "upper_arm_R": {"pitch": 22, "roll": -8},
            "forearm_R": {"pitch": 24}} | CROUCH(0.5)
    rest = {}
    arm = lambda *a, **k: arm_abs(base, *a, **k)
    both = lambda up, roll, fore, hand=0.0, turn=0.0: merge(arm(up, -roll, -turn, fore, hand), arm(up, roll, turn, fore, hand, side="L"))
    clips = {
        "idle": {"length": 1.6, "loop": True, "keys": [
            key(0.0, rest), key(0.8, {"spine_02": {"pitch": -4}, "head": {"yaw": 12, "pitch": -6}, "jaw": {"pitch": -12},
                                      "upper_arm_R": {"pitch": 4}}), key(1.6, rest)]},
        "walk": walk_gait(32, 70, lean=-6, arm_amp=20, length=0.62, hold={"jaw": {"pitch": -10}}, spine_yaw=9, bob=3),
        "attack": enemy_attack("ghoul", rest,
            merge(CROUCH(0.3), {"spine_01": {"pitch": 16}, "spine_02": {"pitch": 10}, "head": {"pitch": -10}, "jaw": {"pitch": -26}},
                  both(150, 40, 60, -20)),
            merge(stance(1.0, "L"), {"spine_01": {"pitch": -24}, "spine_02": {"pitch": -14}, "head": {"pitch": 16}, "jaw": {"pitch": -30}},
                  both(55, 10, 10, 20, turn=10)),
            merge(stance(0.6, "L"), {"spine_01": {"pitch": -12}, "jaw": {"pitch": -10}}, both(30, 14, 20))),
        "stagger": stagger_clip("ghoul", rest, merge({"spine_01": {"pitch": 22, "yaw": -12}, "spine_02": {"pitch": 10},
            "head": {"pitch": -24, "yaw": 16}, "jaw": {"pitch": -24}}, both(-10, 40, 30))),
        "death": {"length": 1.3, "ground": "all", "keys": [
            key(0.0, rest),
            key(0.35, merge(CROUCH(0.9), {"spine_01": {"pitch": 14}, "head": {"pitch": -24}, "jaw": {"pitch": -30}}, both(-20, 30, 20)), "out"),
            key(1.3, merge(CROUCH(0.6), {"pelvis": {"pitch": -86, "roll": -20}, "spine_01": {"pitch": 6}, "head": {"yaw": -40},
                                         "jaw": {"pitch": -28}}, both(90, 50, 10)), "in")]},
    }
    masses = scaled_masses([
        {"at": [0, 1.36, 0.02], "radii": [0.13, 0.11, 0.09]},
        {"at": [0, 1.20, 0.0], "radii": [0.1, 0.1, 0.075]},
        {"at": [0, 1.03, -0.01], "radii": [0.11, 0.07, 0.08]},
        {"at": [0.08, 1.39, -0.07], "radii": [0.06, 0.07, 0.03], "mirror": True},     # jutting shoulder blades
        {"at": [0, 1.72, 0.03], "radii": [0.075, 0.1, 0.1]},
        {"at": [0, 1.64, 0.08], "radii": [0.05, 0.045, 0.05]},
        {"bone": "upper_arm_L", "t": 0.4, "radii": [0.032, 0.032, 0.14], "mirror": True},
        {"bone": "forearm_L", "t": 0.35, "radii": [0.028, 0.028, 0.13], "mirror": True},
        {"bone": "thigh_L", "t": 0.4, "radii": [0.05, 0.05, 0.19], "mirror": True},
        {"bone": "shin_L", "t": 0.3, "radii": [0.036, 0.036, 0.13], "mirror": True},
        {"bone": "foot_L", "t": 0.5, "radii": [0.04, 0.022, 0.08], "mirror": True},
    ], h, 0.92)
    for m in masses:   # the hunch moves the upper body forward; keep free masses on it
        if "at" in m and m["at"][1] > 1.0 * h:
            m["at"][2] += 0.12 * max(0.0, (m["at"][1] / h - 1.0) / 0.84)
    parts = [scaled_part(p, h, 0.92) for p in [
        {"name": "rag_front", "type": "shell", "bone": "pelvis", "material": "woven_canvas",
         "from": [0, 1.04, 0.0], "to": [0, 0.82, 0.03], "ref": [0, 0, 1], "radius": [0.13, 0.15],
         "angles": [-40, 40], "thickness": 0.01, "segs": [5, 3], "jag": 0.03},
        {"name": "rag_back", "type": "shell", "bone": "pelvis", "material": "woven_canvas",
         "from": [0, 1.04, 0.0], "to": [0, 0.84, -0.04], "ref": [0, 0, -1], "radius": [0.13, 0.15],
         "angles": [-50, 50], "thickness": 0.01, "segs": [5, 3], "jag": 0.03},
        {"name": "eye_L", "type": "core", "bone": "head", "material": "eye",
         "at": [0.03, 1.70, 0.1], "radius": [0.016, 0.012, 0.01], "subdiv": 1, "mirror": True},
        {"name": "teeth", "type": "plate", "bone": "jaw", "material": "bone",
         "at": [0, 1.61, 0.105], "up": [0, 1, 0], "out": [0, 0, 1], "size": [0.06, 0.02],
         "outline": [[-0.5, 0.5], [-0.3, -0.5], [-0.1, 0.4], [0.1, -0.5], [0.3, 0.4], [0.5, -0.5], [0.5, 0.5]], "thick": 0.008},
    ]]
    for p in parts:
        if p["type"] in ("core", "plate"):
            p["at"][2] += 0.12 * max(0.0, (p["at"][1] / h - 1.0) / 0.84)
    mats = {"skin": {"color": "#7d8574", "rough": 0.65}, "woven_canvas": {"color": "#4a4136", "rough": 0.9},
            "eye": {"color": "#c9c27a", "rough": 0.2}, "bone": {"color": "#bdb08c", "rough": 0.6}}
    checks = [
        {"name": "feet planted at rest", "type": "feet_planted", "clip": "idle", "t": 0.0,
         "bones": ["foot_L", "foot_R"], "tol": 0.06, "slide": 0.3},
        {"name": "rags move rigidly", "type": "rigid", "clip": "idle", "t": 0.0, "parts": ["part:*"]},
    ]
    digits = [{"hand": f"hand_{s}", "side": s, "palm_normal": [-sx, 0, 0], "thumb_side": -sx, "curl": 24,
               "radius": 0.009, "spacing": 0.016, "lengths": [0.05, 0.04, 0.034], "thumb_lengths": [0.04, 0.03]}
              for s, sx in (("L", 1), ("R", -1))]
    return {"name": "ghoul", "about": "Ashen Court ghoul (proposed): hunched, grey, long-armed, clawed; rags.",
            "seed": 31, "voxel": 0.0065, "smooth": 3, "body_tris": 8000,
            "surface": "slots", "body_material": "skin", "body_regions": [],
            "joints": J, "bones": BONES, "skin_edges": SKIN_EDGES, "digits": digits,
            "masses": masses, "parts": parts, "materials": mats, "base_pose": base,
            "feet": ["foot_L", "foot_R", "toe_L", "toe_R"], "clips": clips, "checks": checks}


def brute():
    h, w = 2.3 / 1.84, 1.42
    J = humanoid(h=h, w=w, hunch=0.06, rs=1.15)
    base = {"upper_arm_R": {"pitch": 10, "roll": -10}, "forearm_R": {"pitch": 30}, "hand_R": {"pitch": -12},
            "upper_arm_L": {"pitch": 6, "roll": 12}, "forearm_L": {"pitch": 20},
            "spine_01": {"pitch": -6}, "neck": {"pitch": 8}} | CROUCH(0.25)
    rest = {}
    arm = lambda *a, **k: arm_abs(base, *a, **k)
    T = RISE_TIME
    clips = {
        "idle": {"length": 3.0, "loop": True, "keys": [
            key(0.0, rest), key(1.5, {"chest": {"pitch": 4}, "spine_02": {"pitch": 2}, "head": {"yaw": -8}, "jaw": {"pitch": -5}}), key(3.0, rest)]},
        "walk": walk_gait(18, 38, lean=-3, arm_amp=6, length=1.3, hold={"head": {"pitch": 4}}, spine_yaw=8, bob=2),
        "attack": enemy_attack("brute", rest,
            merge(stance(0.7, "L"), {"spine_01": {"pitch": 14, "yaw": -10}, "spine_02": {"pitch": 8}, "head": {"pitch": -12}, "jaw": {"pitch": -20}},
                  arm(170, -20, 0, 50, -30), arm(150, 24, 0, 60, side="L")),
            merge(stance(1.0, "L"), CROUCH(0.6), {"spine_01": {"pitch": -30}, "spine_02": {"pitch": -12}, "head": {"pitch": 20}, "jaw": {"pitch": -24}},
                  arm(55, -5, 0, 0, -70), arm(60, 10, 0, 20, side="L")),
            merge(stance(0.8, "L"), CROUCH(0.4), {"spine_01": {"pitch": -24}, "head": {"pitch": 14}}, arm(40, -5, 0, 0, -70))),
        "stagger": stagger_clip("brute", rest, merge({"spine_01": {"pitch": 12, "yaw": 14}, "spine_02": {"pitch": 6},
            "head": {"pitch": -18, "yaw": -12}, "jaw": {"pitch": -24}}, arm(0, -40, 0, 30, -50), arm(10, 40, 0, 20, side="L"))),
        "death": {"length": 2.0, "ground": "all", "keys": [
            key(0.0, rest),
            key(0.5, merge(CROUCH(1.4), {"spine_01": {"pitch": 10}, "head": {"pitch": -20}, "jaw": {"pitch": -24}}, arm(-10, -30, 0, 20, -60)), "out"),
            key(1.2, merge(CROUCH(1.8), {"pelvis": {"pitch": -40}, "spine_01": {"pitch": -20}, "head": {"pitch": 12}}), "in"),
            key(2.0, merge(CROUCH(0.8), {"pelvis": {"pitch": -86, "roll": 16}, "spine_01": {"pitch": -4}, "head": {"yaw": 40}},
                           arm(110, -40, 0, 10, -40), arm(120, 20, 0, 10, side="L")), "out")]},
        # rising out of the grave: the game lifts the body; the clip claws and hauls it up
        "rise": {"length": T, "keys": [
            key(0.0, merge(CROUCH(1.6), {"spine_01": {"pitch": -36}, "head": {"pitch": -20}}, arm(150, -30, 0, 40, -70), arm(150, 30, 0, 40, side="L"))),
            key(T * 0.4, merge(CROUCH(1.4), {"spine_01": {"pitch": -30}, "head": {"pitch": 10}}, arm(80, -30, 0, 70, -60), arm(70, 30, 0, 80, side="L"))),
            key(T * 0.75, merge(CROUCH(0.8), {"spine_01": {"pitch": -16}, "head": {"pitch": 6}, "jaw": {"pitch": -24}})),
            key(T, rest)]},
    }
    masses = scaled_masses([
        {"at": [0, 1.38, 0.04], "radii": [0.2, 0.13, 0.13]},
        {"at": [0, 1.42, -0.07], "radii": [0.18, 0.13, 0.09]},
        {"at": [0.12, 1.5, -0.04], "radii": [0.09, 0.07, 0.08], "mirror": True},     # traps
        {"at": [0, 1.18, 0.04], "radii": [0.17, 0.15, 0.15]},                       # gut
        {"at": [0, 1.03, -0.01], "radii": [0.16, 0.09, 0.11]},
        {"at": [0, 1.70, 0.02], "radii": [0.075, 0.095, 0.09]},
        {"at": [0, 1.635, 0.06], "radii": [0.065, 0.05, 0.055]},                    # heavy jaw
        {"bone": "clavicle_L", "t": 1.0, "radii": [0.075, 0.075, 0.08], "mirror": True},
        {"bone": "upper_arm_L", "t": 0.42, "radii": [0.06, 0.06, 0.15], "mirror": True},
        {"bone": "forearm_L", "t": 0.35, "radii": [0.055, 0.052, 0.13], "mirror": True},
        {"bone": "thigh_L", "t": 0.4, "radii": [0.09, 0.09, 0.2], "mirror": True},
        {"bone": "shin_L", "t": 0.3, "radii": [0.065, 0.065, 0.13], "mirror": True},
        {"bone": "foot_L", "t": 0.5, "radii": [0.055, 0.035, 0.09], "mirror": True},
    ], h, w)
    parts = [scaled_part(p, h, w) for p in [
        {"name": "wrap", "type": "shell", "bone": "pelvis", "material": "woven_canvas",
         "from": [0, 1.07, 0.0], "to": [0, 0.86, 0.0], "ref": [0, 0, 1], "radius": [0.17, 0.19],
         "angles": [-180, 180], "thickness": 0.012, "segs": [16, 3], "jag": 0.02},
        {"name": "belt", "type": "shell", "bone": "pelvis", "material": "leather",
         "from": [0, 1.06, 0.0], "to": [0, 1.1, 0.0], "ref": [0, 0, 1], "radius": [0.175, 0.172],
         "angles": [-180, 180], "thickness": 0.012, "segs": [16, 1]},
        {"name": "bracer_L", "type": "shell", "bone": "forearm_L", "material": "brushed_steel",
         "from": [0.247, 1.12, -0.04], "to": [0.263, 0.97, -0.015], "ref": [1, 0, 0], "radius": [0.062, 0.052],
         "angles": [-180, 180], "thickness": 0.01, "segs": [12, 2], "jag": 0.004, "mirror": True},
        {"name": "shackle", "type": "shell", "bone": "shin_R", "material": "brushed_steel",
         "from": [-0.12, 0.2, -0.02], "to": [-0.12, 0.25, -0.02], "ref": [0, 0, 1], "radius": [0.06, 0.06],
         "angles": [-180, 180], "thickness": 0.012, "segs": [12, 1]},
    ]]
    regions = [{"material": "skin", "bones": ["*"]}]
    mats = {"skin": {"color": "#6f6a60", "rough": 0.7}, "woven_canvas": {"color": "#3e3529", "rough": 0.9},
            "leather": {"color": "#2e2219", "rough": 0.7}, "brushed_steel": {"color": "#55504a", "rough": 0.55, "metal": 0.7}}
    checks = [
        {"name": "feet planted at rest", "type": "feet_planted", "clip": "idle", "t": 0.0,
         "bones": ["foot_L", "foot_R"], "tol": 0.08, "slide": 0.4},
        {"name": "hips drop into the slam", "type": "drop", "clip": "attack", "t": 1.16, "bone": "pelvis", "min": 0.12},
        {"name": "gear moves rigidly", "type": "rigid", "clip": "idle", "t": 0.0, "parts": ["part:*"]},
    ]
    return {"name": "brute", "about": "Ashen Court grave brute (proposed): 2.3 m, dead grey flesh, rag wrap, steel bracers, shackle.",
            "seed": 47, "voxel": 0.009, "smooth": 3, "body_tris": 11000,
            "surface": "slots", "body_material": "skin", "body_regions": regions,
            "joints": J, "bones": BONES, "skin_edges": SKIN_EDGES,
            "digits": fists(curl=60, r=0.017, spacing=0.026, lengths=(0.05, 0.036, 0.028), thumb=(0.045, 0.034)),
            "masses": masses, "parts": parts, "materials": mats, "base_pose": base,
            "feet": ["foot_L", "foot_R", "toe_L", "toe_R"], "clips": clips, "checks": checks}


DEFS = {"hero": hero, "skeleton": skeleton, "ghoul": ghoul, "brute": brute}


# ------------------------------------------------------------------ modern dark-fantasy pass
# Gear laid over each body from its actual joints: asymmetric layered armour, hoods and capes,
# straps, pouches and wraps, for stronger silhouettes. Shell angles here run with the axis pointing
# up: 0 = the ref direction, +90 = a quarter turn toward the character's left (front, left, back, right).
# Variant material names ("woven_canvas__cape") get the approved base material in their own tint.

import math as _m


def _j(d, name):
    return d["joints"][name][:3]


def _lerp(a, b, t):
    return [a[i] + (b[i] - a[i]) * t for i in range(3)]


def _add(a, b):
    return [a[i] + b[i] for i in range(3)]


def drape(name, bone, mat, low, high, r_low, r_high, angles, ref=(0, 0, 1), thick=0.012, jag=0.0, segs=(8, 3), mirror=False):
    p = {"name": name, "type": "shell", "bone": bone, "material": mat, "from": list(low), "to": list(high),
         "ref": list(ref), "radius": [r_low, r_high], "angles": list(angles), "thickness": thick, "segs": list(segs), "jag": jag}
    if mirror:
        p["mirror"] = True
    return p


def band(d, name, bone, mat, a, b, t0, t1, r0, r1, thick=0.01, mirror=False, jag=0.0):
    """A ring around the limb between joints a and b, from t0 to t1 along it."""
    A, B = _j(d, a), _j(d, b)
    return drape(name, bone, mat, _lerp(A, B, t0), _lerp(A, B, t1), r0, r1, (-180, 180), ref=(1, 0, 0) if "L" in a else (-1, 0, 0),
                 thick=thick, jag=jag, segs=(12, 1), mirror=mirror)


def box(name, bone, mat, at, w, h, thick, up=(0, 1, 0), out=(0, 0, 1), mirror=False):
    p = {"name": name, "type": "plate", "bone": bone, "material": mat, "at": list(at), "up": list(up), "out": list(out),
         "size": [w, h], "outline": [[-0.5, -0.5], [0.5, -0.5], [0.5, 0.5], [-0.5, 0.5]], "thick": thick}
    if mirror:
        p["mirror"] = True
    return p


def bead(name, bone, mat, at, r, subdiv=1, mirror=False):
    p = {"name": name, "type": "core", "bone": bone, "material": mat, "at": list(at),
         "radius": list(r) if isinstance(r, (list, tuple)) else [r, r, r], "subdiv": subdiv}
    if mirror:
        p["mirror"] = True
    return p


def spur(name, bone, mat, at, direction, length, radius, mirror=False):
    p = {"name": name, "type": "crystal", "bone": bone, "material": mat, "at": list(at), "dir": list(direction),
         "length": length, "radius": radius, "sides": 5}
    if mirror:
        p["mirror"] = True
    return p


def _drop(d, *names):
    d["parts"] = [p for p in d["parts"] if p["name"] not in names]


def modern_hero(d):
    _drop(d, "pauldron_L", "pauldron2_L", "skirt_front_L", "skirt_back_L")
    P = d["parts"]
    cape, scarf, tab = "woven_canvas__cape", "woven_canvas__scarf", "woven_canvas__tabard"
    P += [
        # hood down on the back, a scarf wound at the throat
        drape("hood", "chest", cape, [0, 1.46, -0.06], [0, 1.6, -0.085], 0.16, 0.1, (105, 255), thick=0.016, segs=(12, 3)),
        drape("scarf", "chest", scarf, [0, 1.455, -0.015], [0, 1.545, -0.02], 0.14, 0.105, (-180, 180), thick=0.016, segs=(16, 2)),
        # half-cape off the shield shoulder, ragged at the hem
        drape("cape", "chest", cape, [0.06, 0.98, -0.03], [0.07, 1.52, -0.03], 0.25, 0.185, (60, 175), thick=0.012, jag=0.035, segs=(9, 4)),
        bead("cape_clasp", "chest", "brushed_steel", [0.1, 1.45, 0.115], [0.026, 0.026, 0.014], subdiv=2),
        # layered pauldron on the shield side only; a plain leather spaulder on the sword arm
        drape("pauldron_L", "clavicle_L", "brushed_steel", [0.27, 1.38, -0.03], [0.12, 1.54, -0.03], 0.11, 0.095, (-120, 120), ref=(0, 1, 0), thick=0.013, segs=(10, 3)),
        drape("pauldron2_L", "upper_arm_L", "brushed_steel", [0.235, 1.31, -0.035], [0.215, 1.41, -0.03], 0.09, 0.098, (-130, 130), ref=(1, 0, 0), thick=0.011, segs=(10, 1)),
        drape("pauldron3_L", "upper_arm_L", "brushed_steel", [0.24, 1.24, -0.04], [0.225, 1.32, -0.035], 0.082, 0.09, (-125, 125), ref=(1, 0, 0), thick=0.01, segs=(10, 1)),
        box("pauldron_ridge", "clavicle_L", "brushed_steel", [0.2, 1.56, -0.03], 0.018, 0.16, 0.022, up=(1, -0.25, 0), out=(0, 1, 0)),
        drape("spaulder_R", "clavicle_R", "leather", [-0.26, 1.39, -0.03], [-0.13, 1.53, -0.03], 0.095, 0.085, (-110, 110), ref=(0, 1, 0), thick=0.012, segs=(9, 2)),
        # crossbody strap with pouches, belt pouches at the hips
        box("strap_front", "chest", "leather", [0.0, 1.31, 0.135], 0.045, 0.46, 0.01, up=(0.55, 0.83, 0.0), out=(0, 0, 1)),
        box("strap_back", "chest", "leather", [0.0, 1.31, -0.115], 0.045, 0.46, 0.01, up=(0.55, 0.83, 0.0), out=(0, 0, -1)),
        box("pouch_chest", "chest", "leather", [-0.075, 1.21, 0.15], 0.06, 0.07, 0.035),
        box("pouch_hip", "pelvis", "leather", [-0.13, 0.97, 0.11], 0.07, 0.08, 0.04, out=(-0.5, 0, 1)),
        box("pouch_back", "pelvis", "leather", [0.07, 0.98, -0.155], 0.08, 0.075, 0.045, out=(0, 0, -1)),
        # long split tabard, knee-length
        drape("tabard_front_L", "thigh_L", tab, [0.0, 0.56, 0.06], [0.0, 1.04, 0.0], 0.21, 0.168, (2, 40), thick=0.012, jag=0.01, segs=(4, 4), mirror=True),
        drape("tabard_back_L", "thigh_L", tab, [0.0, 0.58, -0.07], [0.0, 1.04, 0.0], 0.21, 0.168, (140, 178), thick=0.012, jag=0.01, segs=(4, 4), mirror=True),
        # knee guards, glove cuffs
        bead("knee_L", "shin_L", "brushed_steel", [0.112, 0.53, 0.068], [0.05, 0.06, 0.03], subdiv=2, mirror=True),
        band(d, "cuff_L", "forearm_L", "leather", "wrist_L", "elbow_L", 0.0, 0.13, 0.044, 0.054, thick=0.012, mirror=True),
    ]
    d["materials"].update({cape: {"color": "#2d2a2a", "rough": 0.9}, scarf: {"color": "#5b3a2c", "rough": 0.9},
                           tab: {"color": "#3b3a44", "rough": 0.9}})
    d["about"] = "Ashen Court hero (proposed, modern dark fantasy): helm, hood down, scarf, half-cape, layered shield-side pauldron, crossbody strap and pouches, split tabard."
    return d


def modern_skeleton(d):
    _drop(d, "cap")
    P = d["parts"]
    sh, rust = "woven_canvas__shroud", "brushed_steel__rust"
    P += [
        # a tattered burial shroud: hood up over the skull, mantle down the back
        drape("hood", "head", sh, [0, 1.585, -0.015], [0, 1.78, -0.03], 0.13, 0.112, (58, 302), thick=0.01, jag=0.012, segs=(14, 3)),
        drape("hood_top", "head", sh, [0, 1.78, -0.03], [0, 1.9, -0.07], 0.112, 0.02, (-180, 180), thick=0.01, segs=(14, 3)),
        drape("mantle", "chest", sh, [0, 1.0, -0.03], [0, 1.53, -0.03], 0.23, 0.15, (75, 285), thick=0.01, jag=0.05, segs=(16, 5)),
        # what's left of the armour: half a breastplate, one pauldron
        drape("breastplate", "chest", rust, [0, 1.17, 0.0], [0, 1.45, 0.0], 0.145, 0.15, (-15, 80), thick=0.014, jag=0.025, segs=(7, 3)),
        drape("pauldron_R", "clavicle_R", rust, [-0.27, 1.39, -0.03], [-0.12, 1.53, -0.03], 0.095, 0.085, (-115, 115), ref=(0, 1, 0), thick=0.012, jag=0.01, segs=(9, 3)),
        drape("pauldron2_R", "upper_arm_R", rust, [-0.235, 1.3, -0.035], [-0.215, 1.4, -0.03], 0.075, 0.08, (-125, 125), ref=(-1, 0, 0), thick=0.01, segs=(9, 1)),
        band(d, "wrap_L", "forearm_L", sh, "wrist_L", "elbow_L", 0.1, 0.45, 0.024, 0.03, jag=0.008),
    ]
    d["materials"].update({sh: {"color": "#3a362f", "rough": 0.95}, rust: {"color": "#6b4a34", "rough": 0.7, "metal": 0.5}})
    d["about"] = "Ashen Court skeleton revenant (proposed, modern dark fantasy): tattered hooded shroud, half a rusted breastplate, one pauldron."
    return d


def modern_ghoul(d):
    J = d["joints"]
    J["jaw_tip"][2] += 0.035      # a longer, hanging jaw
    J["jaw_tip"][1] -= 0.012
    P = d["parts"]
    wrap = "woven_canvas__wrap"
    # a ridge of vertebrae down the hunched back
    chain = [("pelvis", "spine1", "pelvis"), ("spine1", "spine2", "spine_01"), ("spine2", "chest", "spine_02"), ("chest", "neck_base", "chest")]
    k = 0
    for a, b, bone in chain:
        for t in (0.15, 0.6):
            c = _lerp(_j(d, a), _j(d, b), t)
            P.append(bead(f"vertebra_{k}", bone, "bone", [0, c[1], c[2] - 0.088], [0.018, 0.014, 0.022], subdiv=1))
            k += 1
    sL = _j(d, "shoulder_L")
    P += [
        spur("spur_L", "clavicle_L", "bone", [sL[0] - 0.03, sL[1] + 0.04, sL[2] - 0.05], [0.25, 0.75, -0.6], 0.13, 0.022, mirror=True),
        band(d, "wrap_fore_L", "forearm_L", wrap, "elbow_L", "wrist_L", 0.35, 0.55, 0.03, 0.027, jag=0.01, mirror=True),
        band(d, "wrap_fore2_L", "forearm_L", wrap, "elbow_L", "wrist_L", 0.72, 0.84, 0.026, 0.024, jag=0.008, mirror=True),
        band(d, "wrap_shin_L", "shin_L", wrap, "knee_L", "ankle_L", 0.25, 0.5, 0.042, 0.038, jag=0.012, mirror=True),
    ]
    d["materials"].update({wrap: {"color": "#4f463a", "rough": 0.95}})
    d["about"] = "Ashen Court ghoul (proposed, modern dark fantasy): hunched, long-armed, vertebra ridge, bone spurs, burial wraps, hanging jaw."
    return d


def modern_brute(d):
    P = d["parts"]
    iron, hide, apron = "brushed_steel__iron", "leather__hide", "leather__apron"
    hb, ht = _j(d, "head_base"), _j(d, "head_top")
    c = [0.0, (hb[1] + ht[1]) / 2 - 0.07, (hb[2] + ht[2]) / 2 + 0.015]
    # iron cage-mask: brow and jaw rings joined by bars across the face, a cap on the crown
    P += [
        drape("cage_brow", "head", iron, [0, c[1] + 0.03, c[2]], [0, c[1] + 0.06, c[2]], 0.142, 0.14, (-180, 180), thick=0.012, segs=(16, 1)),
        drape("cage_jaw", "head", iron, [0, c[1] - 0.1, c[2] + 0.005], [0, c[1] - 0.075, c[2] + 0.005], 0.135, 0.138, (-110, 110), thick=0.012, segs=(12, 1)),
        bead("cage_cap", "head", iron, [0, c[1] + 0.1, c[2] - 0.01], [0.148, 0.11, 0.158], subdiv=2),
    ]
    for i, a in enumerate(range(-60, 61, 20)):
        r = _m.radians(a)
        at = [0.146 * _m.sin(r), c[1] - 0.02, c[2] + 0.146 * _m.cos(r)]
        P.append(box(f"cage_bar_{i}", "head", iron, at, 0.016, 0.17, 0.012, out=(_m.sin(r), 0, _m.cos(r))))
    # a heavy chain wound diagonally round the body
    yc = (_j(d, "spine2")[1] + _j(d, "chest")[1]) / 2
    for i in range(24):
        sang = 2 * _m.pi * i / 24
        at = [0.33 * _m.cos(sang), yc + 0.2 * _m.cos(sang), 0.27 * _m.sin(sang) + 0.02]
        r = [0.034, 0.02, 0.02] if i % 2 else [0.02, 0.034, 0.02]
        P.append(bead(f"chain_{i}", "chest", iron, at, r))
    sL, cL = _j(d, "shoulder_L"), _j(d, "clav_root_L")
    P += [
        # a hide mantle across the shoulders, layered
        drape("mantle", "chest", hide, [0, 1.62, -0.06], [0, 1.9, -0.06], 0.4, 0.2, (70, 290), thick=0.02, jag=0.04, segs=(12, 3)),
        drape("mantle2", "chest", hide, [0, 1.76, -0.04], [0, 1.95, -0.04], 0.33, 0.17, (-180, 180), thick=0.018, jag=0.03, segs=(14, 2)),
        # one great pauldron on the off side
        drape("pauldron_L", "clavicle_L", iron, [sL[0] + 0.08, sL[1] - 0.12, sL[2]], [cL[0] + 0.1, sL[1] + 0.1, sL[2]], 0.17, 0.14, (-125, 125), ref=(0, 1, 0), thick=0.02, segs=(10, 3)),
        drape("pauldron2_L", "upper_arm_L", iron, [sL[0] + 0.05, sL[1] - 0.24, sL[2]], [sL[0] + 0.03, sL[1] - 0.1, sL[2]], 0.13, 0.15, (-130, 130), ref=(1, 0, 0), thick=0.016, segs=(10, 1)),
        # leather apron, split for the legs
        drape("apron_L", "thigh_L", apron, [0.0, 0.62, 0.09], [0.0, 1.32, 0.02], 0.3, 0.25, (3, 50), thick=0.016, jag=0.015, segs=(4, 4), mirror=True),
    ]
    d["materials"].update({iron: {"color": "#3c3a38", "rough": 0.55, "metal": 0.8}, hide: {"color": "#4a3a2c", "rough": 0.85},
                           apron: {"color": "#2f241c", "rough": 0.75}})
    d["about"] = "Ashen Court grave warden (proposed, modern dark fantasy): 2.3 m, iron cage-mask, wound chain, hide mantle, great pauldron, leather apron, maul."
    return d


MODERN = {"hero": modern_hero, "skeleton": modern_skeleton, "ghoul": modern_ghoul, "brute": modern_brute}

if __name__ == "__main__":
    names = sys.argv[1:] or list(DEFS)
    for n in names:
        d = MODERN[n](DEFS[n]())
        p = os.path.join(HERE, n + ".json")
        with open(p, "w") as f:
            json.dump(d, f, indent=1)
        print("wrote", p)
