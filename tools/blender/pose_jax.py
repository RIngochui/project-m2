"""Key blockout poses into the actions of Jax and the enforcers.

    blender --background assets/blender/jax.blend --python tools/blender/pose_jax.py -- \
        [--save] [--preview DIR [--only name,name]]

Works on jax.blend, grunt.blend and elite.blend (the table is picked by the
file name, see SETS); the enforcers share Jax's bone names, and poses scale to
the rig's size.

Every action in docs/ANIMATIONS.md gets a few key poses timed to the frame data
there (hit poses land on the hit frames). It's a
blockout: readable silhouettes from the game camera (Jax's right side), not
final animation. Re-running replaces the keys in these actions only; actions
you add yourself are left alone.

Poses are written as a few readable controls (see `Pose`) instead of raw bone
rotations. All angles are degrees, in the armature's axes (+X forward, +Y Jax's
left, +Z up), relative to the rest A-pose:
  crouch      hips drop, meters (grounded poses keep feet planted with leg IK)
  hip_x       hips forward shift, meters
  lean        torso pitch forward (+) / back (-), split over spine and chest
  twist       torso turn toward Jax's left (+) / right (-)
  head        head pitch forward (+) on top of the lean compensation
  stance      (left foot x, right foot x) offsets of the planted feet, meters
  arm_l/arm_r (raise forward, out to the side, elbow bend); raise is relative
              to hanging straight down, so 90 points the arm forward
  leg_l/leg_r (thigh forward, knee bend): set one to switch that leg from IK
              to FK (kicks, air poses)
  spin        whole-body pitch around the hips (rolls, tumble, lying down)
  jet         jetpack pitch
  aim_l       optional: solve the left elbow so the forearm points this many
              degrees forward from straight down (180 = up), measured on the
              posed rig (the elite's riot shield stays upright this way)
"""
import math
import os
import sys

import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

LOOP = object()  # marker: last key repeats the first


class Pose(dict):
    def __init__(self, **kw):
        base = dict(crouch=0.0, hip_x=0.0, lean=0.0, twist=0.0, head=0.0, stance=(0.0, 0.0),
                    arm_l=(0, 22, 0), arm_r=(0, 22, 0), leg_l=None, leg_r=None, spin=0.0, jet=0.0,
                    aim_l=None)
        base.update(kw)
        super().__init__(base)

    def but(self, **kw):
        p = Pose(**self)
        p.update(kw)
        return p


# --- Base poses -------------------------------------------------------------------
STANCE = Pose(crouch=0.07, lean=10, twist=-12, head=-4, stance=(0.1, -0.12),
              arm_l=(70, 10, 105), arm_r=(55, 12, 115))
STANCE_LOW = STANCE.but(crouch=0.085, lean=12)
AIR = Pose(lean=6, twist=-8, arm_l=(35, 30, 45), arm_r=(25, 35, 40), leg_l=(35, 55), leg_r=(10, 35))
CROUCH = STANCE.but(crouch=0.2, lean=20, arm_l=(40, 15, 70), arm_r=(30, 15, 70))
TUCK = Pose(lean=30, twist=0, head=10, arm_l=(60, 15, 120), arm_r=(60, 15, 120), leg_l=(95, 120), leg_r=(95, 120))
LYING = Pose(crouch=0.62, spin=-88, head=12, arm_l=(10, 45, 20), arm_r=(10, 45, 20), leg_l=(5, 10), leg_r=(15, 25))

# --- Actions: name -> (length, [(frame, Pose) ...]) ----------------------------------
# Lengths and key frames come from docs/ANIMATIONS.md.

def run_cycle(n_frames, lean, stride, knee_back, arm_swing):
    a, b = (stride, 15), (-stride, knee_back)
    q = n_frames // 4
    p = Pose(crouch=0.04, lean=lean, head=-lean * 0.6, twist=0)
    return [
        (1, p.but(leg_l=a, leg_r=b, arm_l=(-arm_swing, 12, 80), arm_r=(arm_swing, 12, 80))),
        (1 + q, p.but(crouch=0.0, leg_l=(5, 25), leg_r=(stride * 0.5, knee_back + 20), arm_l=(0, 12, 85), arm_r=(0, 12, 85))),
        (1 + 2 * q, p.but(leg_l=b, leg_r=a, arm_l=(arm_swing, 12, 80), arm_r=(-arm_swing, 12, 80))),
        (1 + 3 * q, p.but(crouch=0.0, leg_l=(stride * 0.5, knee_back + 20), leg_r=(5, 25), arm_l=(0, 12, 85), arm_r=(0, 12, 85))),
        (n_frames, LOOP),
    ]


ACTIONS = {
    "idle": (61, [(1, STANCE), (31, STANCE_LOW.but(arm_l=(72, 10, 108), arm_r=(57, 12, 118))), (61, LOOP)]),
    "walk": (61, run_cycle(60, 6, 28, 35, 15)),
    "dash": (13, [(1, CROUCH.but(lean=30)),
                  (5, Pose(lean=30, head=-18, leg_l=(55, 40), leg_r=(-45, 60), arm_l=(-40, 12, 80), arm_r=(60, 12, 90))),
                  (13, Pose(lean=26, head=-15, leg_l=(20, 25), leg_r=(-35, 80), arm_l=(-20, 12, 85), arm_r=(40, 12, 90)))]),
    "run": (41, run_cycle(40, 24, 45, 95, 45)),
    "run_turn": (20, [(1, Pose(lean=-18, crouch=0.12, stance=(0.28, 0.12), arm_l=(40, 40, 30), arm_r=(20, 45, 30))),
                      (9, Pose(lean=-22, crouch=0.16, stance=(0.3, 0.15), arm_l=(50, 50, 30), arm_r=(30, 50, 30))),
                      (11, CROUCH.but(lean=25)),
                      (20, Pose(lean=22, head=-14, leg_l=(30, 30), leg_r=(-30, 70), arm_l=(-20, 12, 85), arm_r=(30, 12, 90)))]),
    "jumpsquat": (4, [(1, STANCE), (4, CROUCH.but(crouch=0.24, lean=22, arm_l=(-30, 20, 30), arm_r=(-35, 20, 30)))]),
    "jump": (20, [(1, Pose(lean=-4, arm_l=(60, 25, 30), arm_r=(50, 25, 30), leg_l=(0, 5), leg_r=(-5, 10))),
                  (10, AIR.but(leg_l=(55, 80), leg_r=(30, 60))),
                  (20, AIR)]),
    "double_jump": (20, [(1, Pose(lean=24, jet=-15, arm_l=(-45, 30, 30), arm_r=(-45, 30, 30), leg_l=(70, 100), leg_r=(60, 110))),
                         (8, Pose(lean=12, jet=-8, arm_l=(70, 40, 30), arm_r=(60, 45, 30), leg_l=(20, 30), leg_r=(-10, 40))),
                         (20, AIR)]),
    "fall": (31, [(1, AIR.but(arm_l=(30, 45, 30), arm_r=(20, 50, 30))),
                  (16, AIR.but(arm_l=(36, 52, 34), arm_r=(26, 56, 34), leg_l=(30, 50), leg_r=(14, 40))), (31, LOOP)]),
    "landing": (4, [(1, CROUCH.but(crouch=0.18, arm_l=(20, 35, 40), arm_r=(15, 35, 40))), (4, STANCE.but(crouch=0.12))]),
    "airdodge": (40, [(1, AIR), (4, TUCK), (29, TUCK.but(lean=35)), (40, AIR)]),
    "helpless": (31, [(1, Pose(lean=-12, head=-20, arm_l=(150, 35, 30), arm_r=(140, 40, 30), leg_l=(15, 40), leg_r=(-10, 50))),
                      (16, Pose(lean=-8, head=-15, arm_l=(160, 45, 40), arm_r=(150, 30, 20), leg_l=(5, 50), leg_r=(0, 40))),
                      (31, LOOP)]),
    "shield": (61, [(1, STANCE.but(crouch=0.1, lean=14, head=6, arm_l=(85, -20, 125), arm_r=(80, -20, 130))),
                    (31, STANCE.but(crouch=0.11, lean=15, head=6, arm_l=(86, -20, 127), arm_r=(81, -20, 131))), (61, LOOP)]),
    "spot_dodge": (27, [(1, STANCE), (4, STANCE.but(crouch=0.14, lean=-14, twist=-40, hip_x=-0.06, head=-10)),
                        (15, STANCE.but(crouch=0.15, lean=-16, twist=-42, hip_x=-0.07, head=-10)), (27, STANCE)]),
    "roll_forward": (32, [(1, CROUCH), (4, TUCK.but(crouch=0.42, spin=0)), (9, TUCK.but(crouch=0.42, spin=90)),
                          (14, TUCK.but(crouch=0.42, spin=180)), (19, TUCK.but(crouch=0.42, spin=270)),
                          (24, CROUCH.but(crouch=0.22, spin=360)), (32, STANCE.but(spin=360))]),
    "hurt_light": (20, [(1, STANCE.but(lean=-14, head=-22, twist=10, arm_l=(40, 30, 60), arm_r=(30, 30, 60))),
                        (6, STANCE.but(lean=-20, head=-28, twist=14, arm_l=(45, 35, 55), arm_r=(35, 35, 55))),
                        (20, STANCE.but(lean=-8, head=-12))]),
    "hurt_heavy": (20, [(1, Pose(lean=-38, head=-30, arm_l=(70, 30, 20), arm_r=(80, 35, 15), leg_l=(45, 20), leg_r=(60, 30))),
                        (20, Pose(lean=-30, head=-25, arm_l=(90, 50, 30), arm_r=(100, 45, 25), leg_l=(35, 40), leg_r=(50, 25)))]),
    "tumble": (31, [(1, Pose(spin=0, arm_l=(100, 60, 30), arm_r=(80, 70, 40), leg_l=(40, 50), leg_r=(-10, 60))),
                    (9, Pose(spin=-90, arm_l=(110, 70, 40), arm_r=(70, 60, 30), leg_l=(30, 60), leg_r=(0, 50))),
                    (16, Pose(spin=-180, arm_l=(100, 60, 30), arm_r=(80, 70, 40), leg_l=(40, 50), leg_r=(-10, 60))),
                    (24, Pose(spin=-270, arm_l=(110, 70, 40), arm_r=(70, 60, 30), leg_l=(30, 60), leg_r=(0, 50))),
                    (31, Pose(spin=-360, arm_l=(100, 60, 30), arm_r=(80, 70, 40), leg_l=(40, 50), leg_r=(-10, 60)))]),
    "knockdown": (26, [(1, LYING.but(crouch=0.55, spin=-70, leg_l=(40, 30), leg_r=(55, 20))),
                       (8, LYING.but(crouch=0.5, spin=-80, leg_l=(30, 20), leg_r=(40, 30))), (26, LYING)]),
    "getup": (30, [(1, LYING), (10, Pose(crouch=0.5, spin=-35, lean=10, arm_l=(-20, 30, 20), arm_r=(-20, 30, 20), leg_l=(80, 110), leg_r=(70, 120))),
                   (20, CROUCH.but(crouch=0.28, lean=25)), (30, STANCE)]),
    # Attacks: hit poses on the hit frames.
    "jab_1": (21, [(1, STANCE), (3, STANCE.but(lean=14, twist=18, arm_r=(92, 5, 0))), (5, STANCE.but(lean=14, twist=18, arm_r=(92, 5, 0))),
                   (9, STANCE.but(lean=12, twist=5, arm_r=(70, 8, 70))), (21, STANCE)]),
    "jab_2": (19, [(1, STANCE.but(lean=12, twist=5, arm_r=(70, 8, 70))), (4, STANCE.but(lean=16, twist=-30, arm_l=(92, 0, 0))),
                   (6, STANCE.but(lean=16, twist=-30, arm_l=(92, 0, 0))), (8, STANCE.but(twist=-15, arm_l=(75, 8, 60))), (19, STANCE)]),
    "ftilt": (29, [(1, STANCE), (6, STANCE.but(lean=-8, leg_r=(75, 105), twist=-5)),
                   (9, STANCE.but(lean=-22, head=10, leg_r=(88, 5), arm_l=(40, 30, 60), arm_r=(-20, 30, 30))),
                   (11, STANCE.but(lean=-22, head=10, leg_r=(88, 5), arm_l=(40, 30, 60), arm_r=(-20, 30, 30))),
                   (20, STANCE.but(lean=-5, leg_r=(60, 90))), (29, STANCE)]),
    "dash_attack": (39, [(1, Pose(lean=26, head=-15, leg_l=(30, 30), leg_r=(-30, 80), arm_l=(-20, 12, 85), arm_r=(30, 12, 90))),
                         (7, Pose(lean=38, head=-25, twist=20, leg_l=(60, 40), leg_r=(-50, 30), arm_r=(95, 5, 10), arm_l=(-40, 20, 40))),
                         (16, Pose(lean=36, head=-24, twist=20, leg_l=(55, 45), leg_r=(-45, 40), arm_r=(95, 5, 10), arm_l=(-40, 20, 40))),
                         (30, CROUCH.but(lean=20)), (39, STANCE)]),
    "fsmash": (64, [(1, STANCE), (10, STANCE.but(crouch=0.12, lean=-10, twist=-50, arm_r=(-55, 30, 95), arm_l=(85, 10, 80))),
                    (17, STANCE.but(crouch=0.13, lean=-12, twist=-55, arm_r=(-60, 30, 100), arm_l=(88, 10, 80))),
                    (18, STANCE.but(crouch=0.14, lean=34, twist=45, stance=(0.34, -0.16), head=-20, arm_r=(100, 0, 120), arm_l=(-35, 25, 50))),
                    (21, STANCE.but(crouch=0.14, lean=36, twist=48, stance=(0.34, -0.16), head=-20, arm_r=(102, 0, 120), arm_l=(-35, 25, 50))),
                    (45, STANCE.but(crouch=0.1, lean=18, twist=10, stance=(0.25, -0.13))), (64, STANCE)]),
    "nair": (44, [(1, AIR), (7, Pose(lean=-5, leg_l=(80, 5), leg_r=(-55, 10), arm_l=(20, 50, 30), arm_r=(30, 50, 30))),
                  (12, Pose(lean=-5, leg_l=(80, 5), leg_r=(-55, 10), arm_l=(20, 50, 30), arm_r=(30, 50, 30))),
                  (16, TUCK.but(lean=10)), (20, Pose(lean=5, leg_l=(-50, 10), leg_r=(85, 5), arm_l=(30, 50, 30), arm_r=(20, 50, 30))),
                  (29, Pose(lean=5, leg_l=(-50, 10), leg_r=(85, 5), arm_l=(30, 50, 30), arm_r=(20, 50, 30))), (44, AIR)]),
    "fair": (39, [(1, AIR), (8, AIR.but(lean=-15, leg_r=(-25, 110), arm_l=(60, 30, 40), arm_r=(50, 30, 40))),
                  (14, Pose(lean=12, head=-10, leg_r=(105, 140), leg_l=(-20, 40), arm_l=(-50, 30, 30), arm_r=(-45, 30, 30))),
                  (16, Pose(lean=12, head=-10, leg_r=(105, 140), leg_l=(-20, 40), arm_l=(-50, 30, 30), arm_r=(-45, 30, 30))),
                  (30, AIR.but(leg_r=(60, 100))), (39, AIR)]),
    "grab": (30, [(1, STANCE), (7, STANCE.but(lean=24, twist=0, arm_l=(90, -12, 10), arm_r=(90, -12, 10), stance=(0.22, -0.14))),
                  (8, STANCE.but(lean=24, twist=0, arm_l=(90, -12, 10), arm_r=(90, -12, 10), stance=(0.22, -0.14))),
                  (18, STANCE.but(lean=10, arm_l=(75, -5, 70), arm_r=(75, -5, 70))), (30, STANCE)]),
    "grab_hold": (61, [(1, STANCE.but(lean=12, twist=0, arm_l=(80, -10, 45), arm_r=(80, -10, 45))),
                       (31, STANCE.but(crouch=0.08, lean=13, twist=0, arm_l=(81, -10, 47), arm_r=(81, -10, 47))), (61, LOOP)]),
    "fthrow": (39, [(1, STANCE.but(lean=12, twist=0, arm_l=(80, -10, 45), arm_r=(80, -10, 45))),
                    (10, STANCE.but(lean=-5, twist=-25, arm_l=(40, -5, 100), arm_r=(35, -5, 100))),
                    (18, STANCE.but(lean=26, twist=15, stance=(0.28, -0.14), arm_l=(95, -8, 0), arm_r=(95, -8, 0))),
                    (25, STANCE.but(lean=22, twist=12, stance=(0.28, -0.14), arm_l=(90, -8, 10), arm_r=(90, -8, 10))), (39, STANCE)]),
}


# --- The rest of docs/ANIMATIONS.md ----------------------------------------------------

GRAB_HOLD = STANCE.but(lean=12, twist=0, arm_l=(80, -10, 45), arm_r=(80, -10, 45))
SHIELD = STANCE.but(crouch=0.1, lean=14, head=6, arm_l=(85, -20, 125), arm_r=(80, -20, 130))
HELPLESS = Pose(lean=-12, head=-20, arm_l=(150, 35, 30), arm_r=(140, 40, 30), leg_l=(15, 40), leg_r=(-10, 50))
# Hanging: the ledge is 0.4 m in front of and 1.4 m above the feet (Fighter._hang_position).
HANG = Pose(lean=5, head=-12, arm_l=(112, 10, 10), arm_r=(112, 10, 10), leg_l=(15, 25), leg_r=(5, 15))
PULL_UP = Pose(lean=25, head=-5, arm_l=(35, 15, 40), arm_r=(35, 15, 40), leg_l=(100, 120), leg_r=(20, 40))
FTILT_CHAMBER = STANCE.but(lean=-8, leg_r=(75, 105), twist=-5)


def ftilt_variant(kick, lean, head, crouch=0.07):
    hit = STANCE.but(crouch=crouch, lean=lean, head=head, leg_r=kick, arm_l=(40, 30, 60), arm_r=(-20, 30, 30))
    return (29, [(1, STANCE), (6, FTILT_CHAMBER), (9, hit), (11, hit),
                 (20, STANCE.but(lean=-5, leg_r=(60, 90))), (29, STANCE)])


def fsmash_variant(raise_, lean):
    hit = STANCE.but(crouch=0.14, lean=lean, twist=45, stance=(0.34, -0.16), head=-20,
                     arm_r=(raise_, 0, 120), arm_l=(-35, 25, 50))
    return (64, [(1, STANCE), (10, STANCE.but(crouch=0.12, lean=-10, twist=-50, arm_r=(-55, 30, 95), arm_l=(85, 10, 80))),
                 (17, STANCE.but(crouch=0.13, lean=-12, twist=-55, arm_r=(-60, 30, 100), arm_l=(88, 10, 80))),
                 (18, hit), (21, hit.but(lean=lean + 2, twist=48)),
                 (45, STANCE.but(crouch=0.1, lean=18, twist=10, stance=(0.25, -0.13))), (64, STANCE)])


def roll(length, spins, start, end_crouch=CROUCH, finish=STANCE):
    """A curled roll: `spins` are the 90-degree hips keys (sign = direction)."""
    keys = [(1, start)]
    for frame, spin in spins:
        keys.append((frame, TUCK.but(crouch=0.42, spin=spin)))
    last = spins[-1][1] + (90 if spins[-1][1] > spins[0][1] else -90)
    keys += [(spins[-1][0] + 5, end_crouch.but(crouch=0.22, spin=last)), (length, finish.but(spin=last))]
    return (length, keys)


def neutral_special(base, wind_extra, hit_extra, end):
    wind = base.but(crouch=0.14, twist=-60, lean=-12, arm_r=(-70, 30, 90), arm_l=(85, 10, 70), **wind_extra)
    hit = base.but(crouch=0.12, lean=32, twist=45, head=-18, arm_r=(90, 0, 0), arm_l=(-40, 25, 40), **hit_extra)
    return (99, [(1, base), (15, wind), (40, wind.but(crouch=0.16, twist=-65)), (51, wind.but(crouch=0.16, twist=-66)),
                 (52, hit), (56, hit.but(lean=34)), (75, base.but(lean=18, twist=15, arm_r=(80, 5, 30))), (99, end)])


UPPERCUT = Pose(lean=-10, twist=30, head=-15, arm_r=(165, 0, 20), arm_l=(-30, 30, 40), leg_l=(40, 60), leg_r=(-20, 30))
METEOR = Pose(lean=40, head=-20, arm_r=(45, 0, 0), arm_l=(-30, 40, 30), leg_l=(-30, 40), leg_r=(-10, 30))
SLIDE_KICK = Pose(crouch=0.5, lean=-35, head=20, leg_r=(80, 0), leg_l=(30, 110), arm_l=(-30, 40, 20), arm_r=(-20, 40, 20))
AIR_KICK = Pose(lean=-25, head=10, leg_r=(65, 0), leg_l=(90, 120), arm_l=(100, 50, 20), arm_r=(80, 50, 20))
DASH_FIST = Pose(lean=70, head=-50, jet=-10, arm_r=(170, 10, 0), arm_l=(150, 25, 30), leg_l=(-10, 10), leg_r=(-20, 25))
CHARGE = STANCE.but(crouch=0.2, lean=20, head=10, twist=0, arm_l=(30, -10, 120), arm_r=(30, -10, 120))

ACTIONS.update({
    # Movement
    "run_brake": (18, [(1, Pose(lean=-15, crouch=0.14, stance=(0.3, 0.05), arm_l=(50, 45, 30), arm_r=(40, 45, 30))),
                       (8, Pose(lean=-12, crouch=0.15, stance=(0.3, 0.05), arm_l=(55, 45, 30), arm_r=(45, 45, 30))),
                       (18, STANCE)]),
    "fastfall": (31, [(1, Pose(arm_l=(150, 30, 20), arm_r=(140, 35, 20), leg_l=(10, 15), leg_r=(0, 10))),
                      (16, Pose(arm_l=(155, 34, 22), arm_r=(145, 38, 22), leg_l=(12, 20), leg_r=(2, 14))), (31, LOOP)]),
    "landing_heavy": (10, [(1, CROUCH.but(crouch=0.26, lean=30, arm_l=(10, 30, 30), arm_r=(5, 30, 30))),
                           (6, CROUCH.but(crouch=0.25, lean=28, arm_l=(10, 30, 30), arm_r=(5, 30, 30))),
                           (10, CROUCH.but(crouch=0.15))]),
    "ledge_jump": (20, [(1, Pose(lean=-10, jet=-20, arm_l=(160, 25, 15), arm_r=(150, 30, 15), leg_l=(60, 90), leg_r=(40, 100))),
                        (10, AIR.but(arm_l=(80, 35, 30), arm_r=(70, 35, 30))), (20, AIR)]),
    # Defence
    "shield_release": (15, [(1, SHIELD), (15, STANCE)]),
    "shield_stun": (8, [(1, SHIELD.but(crouch=0.13, lean=4, hip_x=-0.04, head=-4)), (8, SHIELD)]),
    "shield_break": (30, [(1, Pose(lean=-25, head=-30, arm_l=(160, 50, 20), arm_r=(150, 60, 20), leg_l=(20, 40), leg_r=(-10, 50))),
                          (15, Pose(lean=-20, head=-25, arm_l=(150, 60, 30), arm_r=(160, 50, 30), leg_l=(10, 50), leg_r=(0, 40))),
                          (30, Pose(lean=-15, head=-20, arm_l=(140, 55, 30), arm_r=(145, 55, 30), leg_l=(15, 45), leg_r=(-5, 45)))]),
    "dizzy": (61, [(1, Pose(crouch=0.1, lean=25, head=25, twist=15, arm_l=(5, 15, 10), arm_r=(10, 15, 10))),
                   (31, Pose(crouch=0.12, lean=28, head=28, twist=-15, arm_l=(10, 15, 10), arm_r=(5, 15, 10))), (61, LOOP)]),
    "roll_back": roll(32, [(4, 0), (9, -90), (14, -180), (19, -270)], CROUCH),
    "getup_roll": roll(35, [(8, -90), (14, -180), (20, -270)], LYING),
    "tech_roll": roll(40, [(4, 0), (10, 90), (16, 180), (22, 270)], CROUCH.but(crouch=0.3)),
    "tech_in_place": (26, [(1, CROUCH.but(crouch=0.4, lean=40, arm_l=(-30, 40, 20), arm_r=(-30, 40, 20))),
                           (12, CROUCH.but(crouch=0.28)), (26, STANCE)]),
    "wall_tech": (31, [(1, Pose(lean=-10, leg_l=(-40, 90), leg_r=(-30, 100), arm_l=(70, 30, 30), arm_r=(60, 30, 30))),
                       (6, TUCK), (14, AIR.but(arm_l=(60, 50, 20), arm_r=(50, 55, 20))), (31, AIR)]),
    "ceiling_tech": (26, [(1, Pose(arm_l=(170, 20, 10), arm_r=(170, 20, 10), leg_l=(50, 80), leg_r=(40, 90))),
                          (8, TUCK), (26, AIR)]),
    # Ledge
    "ledge_catch": (7, [(1, Pose(lean=-5, arm_l=(150, 15, 10), arm_r=(150, 15, 10), leg_l=(20, 30), leg_r=(10, 20))),
                        (4, HANG.but(leg_l=(35, 45), leg_r=(25, 35))), (7, HANG)]),
    "ledge_hang": (61, [(1, HANG), (31, HANG.but(leg_l=(12, 28), leg_r=(8, 18), head=-10)), (61, LOOP)]),
    "ledge_getup": (30, [(1, HANG), (8, PULL_UP), (15, CROUCH.but(crouch=0.22, lean=25, arm_l=(30, 20, 30), arm_r=(30, 20, 30))),
                         (30, STANCE)]),
    "ledge_roll": (40, [(1, HANG), (10, PULL_UP), (20, TUCK.but(crouch=0.42, spin=90)), (25, TUCK.but(crouch=0.42, spin=180)),
                        (30, TUCK.but(crouch=0.42, spin=270)), (35, CROUCH.but(crouch=0.22, spin=360)), (40, STANCE.but(spin=360))]),
    # Getting hit
    "hitstun_ground": (20, [(1, STANCE.but(crouch=0.12, lean=-18, head=-25, twist=10, arm_l=(40, 30, 60), arm_r=(30, 30, 60))),
                            (6, STANCE.but(crouch=0.14, lean=-22, head=-28, twist=12, arm_l=(45, 35, 55), arm_r=(35, 35, 55))),
                            (20, STANCE.but(crouch=0.1, lean=-8, head=-12))]),
    "lying": (61, [(1, LYING), (31, LYING.but(head=16, leg_l=(8, 14), leg_r=(18, 30))), (61, LOOP)]),
    "wall_splat": (30, [(1, Pose(lean=-5, head=-10, arm_l=(20, 80, 10), arm_r=(20, 85, 10), leg_l=(5, 5), leg_r=(-5, 10))),
                        (10, Pose(lean=-4, head=-8, arm_l=(25, 78, 15), arm_r=(25, 82, 15), leg_l=(8, 10), leg_r=(-2, 15))),
                        (30, Pose(lean=20, head=20, arm_l=(10, 40, 20), arm_r=(10, 45, 20), leg_l=(10, 30), leg_r=(0, 35)))]),
    "grabbed": (61, [(1, STANCE.but(crouch=0.04, lean=-10, head=-15, twist=10, arm_l=(60, 40, 90), arm_r=(50, 45, 80))),
                     (31, STANCE.but(crouch=0.05, lean=-12, head=-18, twist=-5, arm_l=(55, 45, 85), arm_r=(60, 40, 90))), (61, LOOP)]),
    "thrown": (20, [(1, TUCK.but(lean=20, arm_l=(100, 60, 30), arm_r=(110, 55, 30))),
                    (20, Pose(lean=-30, head=-25, arm_l=(90, 50, 30), arm_r=(100, 45, 25), leg_l=(35, 40), leg_r=(50, 25)))]),
    "grab_release": (30, [(1, STANCE.but(lean=-20, hip_x=-0.05, arm_l=(60, 50, 30), arm_r=(50, 50, 30))),
                          (10, STANCE.but(lean=-25, crouch=0.12, stance=(0.05, -0.3), arm_l=(70, 55, 30), arm_r=(60, 55, 30))),
                          (30, STANCE)]),
    # Ground attacks
    "jab_3": (31, [(1, STANCE.but(twist=-5)), (3, STANCE.but(lean=0, leg_r=(40, 110))),
                   (5, STANCE.but(lean=10, twist=0, leg_r=(95, 120), arm_l=(-20, 20, 60), arm_r=(-25, 20, 60))),
                   (11, STANCE.but(lean=12, twist=0, leg_r=(97, 122), arm_l=(-20, 20, 60), arm_r=(-25, 20, 60))),
                   (20, STANCE.but(leg_r=(40, 90))), (31, STANCE)]),
    "jab_rapid": (9, [(1, STANCE.but(lean=-10, leg_r=(50, 100))), (4, STANCE.but(lean=-18, leg_r=(85, 5))),
                      (5, STANCE.but(lean=-18, leg_r=(88, 5))), (9, LOOP)]),
    "ftilt_up": ftilt_variant((118, 5), -32, 18),
    "ftilt_down": ftilt_variant((62, 5), -8, 0, crouch=0.1),
    "utilt": (39, [(1, STANCE), (10, STANCE.but(lean=-5, leg_r=(60, 90))),
                   (17, STANCE.but(lean=-30, head=10, leg_r=(160, 10), arm_l=(-20, 40, 30), arm_r=(-25, 40, 30))),
                   (21, STANCE.but(lean=-30, head=10, leg_r=(158, 10), arm_l=(-20, 40, 30), arm_r=(-25, 40, 30))),
                   (30, STANCE.but(lean=5, leg_r=(40, 60))), (39, STANCE)]),
    "dtilt": (35, [(1, STANCE), (6, CROUCH.but(crouch=0.3, lean=30, leg_r=(20, 60))),
                   (10, CROUCH.but(crouch=0.3, lean=30, leg_r=(75, 0), arm_l=(20, 30, 20), arm_r=(25, 30, 20))),
                   (15, CROUCH.but(crouch=0.3, lean=30, leg_r=(78, 0), arm_l=(20, 30, 20), arm_r=(25, 30, 20))),
                   (25, CROUCH.but(crouch=0.25)), (35, STANCE)]),
    "fsmash_up": fsmash_variant(125, 20),
    "fsmash_down": fsmash_variant(65, 42),
    "usmash": (54, [(1, STANCE), (8, CROUCH.but(crouch=0.2, arm_l=(10, 30, 40), arm_r=(5, 30, 40))),
                    (14, CROUCH.but(crouch=0.21, arm_l=(10, 30, 40), arm_r=(5, 30, 40))),
                    (21, STANCE.but(lean=-25, leg_r=(150, 5), arm_l=(-30, 40, 20), arm_r=(-35, 40, 20))),
                    (22, STANCE.but(lean=-26, leg_r=(152, 5), arm_l=(-30, 40, 20), arm_r=(-35, 40, 20))),
                    (27, STANCE.but(lean=30, leg_l=(-110, 5), arm_l=(40, 40, 20), arm_r=(45, 40, 20))),
                    (28, STANCE.but(lean=31, leg_l=(-112, 5), arm_l=(40, 40, 20), arm_r=(45, 40, 20))),
                    (40, STANCE.but(crouch=0.1)), (54, STANCE)]),
    "dsmash": (49, [(1, STANCE), (14, CROUCH.but(crouch=0.2, twist=0)),
                    (19, Pose(crouch=0.3, lean=25, leg_r=(80, 5), arm_l=(30, 40, 30), arm_r=(20, 40, 30))),
                    (22, Pose(crouch=0.3, lean=25, leg_r=(82, 5), arm_l=(30, 40, 30), arm_r=(20, 40, 30))),
                    (29, Pose(crouch=0.3, lean=40, leg_l=(-75, 5), arm_l=(60, 40, 30), arm_r=(50, 40, 30))),
                    (32, Pose(crouch=0.3, lean=40, leg_l=(-77, 5), arm_l=(60, 40, 30), arm_r=(50, 40, 30))),
                    (45, CROUCH), (49, STANCE)]),
    "dash_grab": (40, [(1, Pose(lean=26, head=-15, leg_l=(30, 30), leg_r=(-30, 80), arm_l=(-20, 12, 85), arm_r=(30, 12, 90))),
                       (11, Pose(lean=32, head=-18, arm_l=(95, -12, 5), arm_r=(95, -12, 5), leg_l=(55, 40), leg_r=(-40, 50))),
                       (12, Pose(lean=32, head=-18, arm_l=(95, -12, 5), arm_r=(95, -12, 5), leg_l=(55, 40), leg_r=(-40, 50))),
                       (25, STANCE.but(lean=15, arm_l=(75, -5, 70), arm_r=(75, -5, 70))), (40, STANCE)]),
    "getup_attack": (49, [(1, LYING),
                          (10, Pose(crouch=0.5, spin=-35, arm_l=(-20, 30, 20), arm_r=(-20, 30, 20), leg_l=(80, 110), leg_r=(70, 120))),
                          (19, Pose(crouch=0.45, spin=-20, leg_r=(85, 0), leg_l=(40, 110), arm_l=(-40, 40, 20), arm_r=(-40, 40, 20))),
                          (20, Pose(crouch=0.45, spin=-20, leg_r=(87, 0), leg_l=(40, 110), arm_l=(-40, 40, 20), arm_r=(-40, 40, 20))),
                          (28, Pose(crouch=0.45, spin=15, lean=20, leg_l=(-80, 0), leg_r=(60, 110), arm_l=(40, 40, 20), arm_r=(40, 40, 20))),
                          (29, Pose(crouch=0.45, spin=15, lean=20, leg_l=(-82, 0), leg_r=(60, 110), arm_l=(40, 40, 20), arm_r=(40, 40, 20))),
                          (40, CROUCH), (49, STANCE)]),
    # Aerials
    "bair": (35, [(1, AIR), (6, AIR.but(twist=40, arm_r=(60, -20, 110))),
                  (10, AIR.but(twist=-50, lean=10, arm_r=(-95, 15, 0), arm_l=(40, 30, 60))),
                  (17, AIR.but(twist=-52, lean=10, arm_r=(-97, 15, 0), arm_l=(40, 30, 60))),
                  (29, AIR.but(arm_r=(-40, 20, 40))), (35, AIR)]),
    "uair": (33, [(1, AIR), (4, AIR.but(spin=-45, leg_r=(100, 60))),
                  (6, Pose(spin=-90, leg_r=(160, 5), leg_l=(30, 70), arm_l=(-20, 50, 20), arm_r=(-20, 50, 20))),
                  (9, Pose(spin=-180, leg_r=(160, 5), leg_l=(30, 70), arm_l=(-20, 50, 20), arm_r=(-20, 50, 20))),
                  (13, Pose(spin=-270, leg_r=(150, 10), leg_l=(40, 80), arm_l=(-10, 50, 30), arm_r=(-10, 50, 30))),
                  (18, TUCK.but(spin=-340)), (24, AIR.but(spin=-360)), (33, AIR.but(spin=-360))]),
    "dair": (44, [(1, AIR), (10, TUCK.but(lean=0, leg_l=(100, 130), leg_r=(100, 130), arm_l=(130, 40, 40), arm_r=(130, 40, 40))),
                  (16, Pose(lean=-5, leg_l=(-5, 0), leg_r=(5, 0), arm_l=(150, 30, 10), arm_r=(150, 30, 10))),
                  (20, Pose(lean=-5, leg_l=(-5, 2), leg_r=(5, 2), arm_l=(152, 30, 10), arm_r=(152, 30, 10))),
                  (30, AIR.but(leg_l=(40, 60), leg_r=(30, 60))), (44, AIR)]),
    # Grab game
    "pummel": (24, [(1, GRAB_HOLD), (5, GRAB_HOLD.but(lean=5, leg_r=(85, 120))), (12, GRAB_HOLD), (24, GRAB_HOLD)]),
    "bthrow": (49, [(1, GRAB_HOLD), (10, GRAB_HOLD.but(twist=30, lean=-5)),
                    (20, STANCE.but(twist=-70, lean=-20, stance=(0.1, -0.3), arm_l=(-60, 30, 10), arm_r=(-70, 30, 10))),
                    (30, STANCE.but(twist=-60, lean=-15, stance=(0.1, -0.3), arm_l=(-50, 30, 20), arm_r=(-55, 30, 20))),
                    (49, STANCE)]),
    "uthrow": (43, [(1, GRAB_HOLD), (8, GRAB_HOLD.but(crouch=0.16, lean=20, arm_l=(40, -10, 90), arm_r=(40, -10, 90))),
                    (15, STANCE.but(crouch=0.0, lean=-15, head=-25, twist=0, arm_l=(170, -5, 10), arm_r=(170, -5, 10))),
                    (25, STANCE.but(crouch=0.02, lean=-12, head=-20, twist=0, arm_l=(165, -5, 15), arm_r=(165, -5, 15))),
                    (43, STANCE)]),
    "dthrow": (39, [(1, GRAB_HOLD), (10, GRAB_HOLD.but(lean=-10, arm_l=(150, -5, 30), arm_r=(150, -5, 30))),
                    (20, STANCE.but(crouch=0.25, lean=40, head=10, twist=0, arm_l=(40, -10, 10), arm_r=(40, -10, 10))),
                    (28, STANCE.but(crouch=0.24, lean=38, head=8, twist=0, arm_l=(42, -10, 12), arm_r=(42, -10, 12))),
                    (39, STANCE)]),
    # Specials
    "special_neutral": neutral_special(STANCE, dict(stance=(0.15, -0.25)), dict(stance=(0.38, -0.18)), STANCE),
    "special_neutral_air": neutral_special(AIR, dict(leg_l=(40, 70), leg_r=(-20, 60)), dict(leg_l=(20, 30), leg_r=(-35, 40)), AIR),
    "special_side": (79, [(1, STANCE), (10, CROUCH.but(crouch=0.2, lean=25, twist=-30, arm_r=(-30, 30, 100))),
                          (15, UPPERCUT), (33, UPPERCUT.but(arm_r=(170, 0, 15), lean=-14)),
                          (50, STANCE.but(lean=5, arm_r=(100, 10, 60))), (79, STANCE)]),
    "special_side_air": (79, [(1, AIR), (12, AIR.but(lean=-15, arm_r=(160, 20, 90), leg_l=(70, 100), leg_r=(60, 110))),
                              (18, METEOR), (33, METEOR.but(lean=42)), (50, HELPLESS.but(lean=-5)), (79, HELPLESS)]),
    "special_side_hit": (24, [(1, UPPERCUT), (10, Pose(lean=-20, arm_r=(175, 0, 10), arm_l=(-40, 40, 30), leg_l=(60, 80), leg_r=(-10, 40))),
                              (24, STANCE.but(lean=5))]),
    "special_side_hit_air": (44, [(1, METEOR), (10, METEOR.but(lean=50, arm_r=(20, 0, 0))), (25, TUCK), (44, HELPLESS)]),
    "special_down": (69, [(1, STANCE), (8, CROUCH.but(crouch=0.25, lean=15)), (14, SLIDE_KICK),
                          (32, SLIDE_KICK.but(lean=-33)), (45, CROUCH.but(crouch=0.25)), (69, STANCE)]),
    "special_down_air": (58, [(1, AIR), (8, TUCK), (15, AIR_KICK), (29, AIR_KICK.but(lean=-13)), (45, AIR), (58, AIR)]),
    "special_down_land": (45, [(1, CROUCH.but(crouch=0.3, lean=30, arm_l=(-20, 50, 20), arm_r=(-20, 50, 20))),
                               (2, CROUCH.but(crouch=0.3, lean=30, arm_l=(-20, 50, 20), arm_r=(-20, 50, 20))),
                               (15, CROUCH), (45, STANCE)]),
    "special_up": (92, [(1, STANCE), (12, CHARGE), (20, CHARGE.but(twist=8, crouch=0.21)), (32, CHARGE.but(twist=-8)),
                        (42, CHARGE.but(crouch=0.25, arm_l=(-40, 30, 20), arm_r=(-40, 30, 20))),
                        (43, DASH_FIST), (72, DASH_FIST.but(lean=68)), (80, HELPLESS.but(lean=-5)), (92, HELPLESS)]),
})


# --- Enforcers (grunt.blend, elite.blend) ----------------------------------------------
# They share Jax's movement, defence and getting-hit actions (scaled to their
# size by Rig) and add their own attacks, named by move id (combat/moves/grunt,
# combat/moves/elite). Their grabs and throws reuse Jax's, retimed to their
# frame data.

JAX_ATTACKS = {
    "jab_1", "jab_2", "jab_3", "jab_rapid", "ftilt", "ftilt_up", "ftilt_down", "utilt", "dtilt",
    "dash_attack", "fsmash", "fsmash_up", "fsmash_down", "usmash", "dsmash", "nair", "fair", "bair",
    "uair", "dair", "grab", "dash_grab", "pummel", "fthrow", "bthrow", "uthrow", "dthrow", "getup_attack",
}
SHARED = {n: a for n, a in ACTIONS.items() if n not in JAX_ATTACKS and not n.startswith("special_")}


def retime(name, length, *anchors):
    """Jax's action `name` stretched to `length` frames, with (jax_frame,
    new_frame) anchors (hit or release frames) landing where the new move has
    them. Piecewise linear between 1, the anchors and the end."""
    old_len, keys = ACTIONS[name]
    pts = [(1, 1)] + list(anchors) + [(old_len, length)]

    def remap(f):
        for (a0, b0), (a1, b1) in zip(pts, pts[1:]):
            if f <= a1:
                return b0 if a1 == a0 else round(b0 + (f - a0) * (b1 - b0) / (a1 - a0))
        return length

    out = []
    for f, pose in keys:
        nf = remap(f)
        if out and nf <= out[-1][0]:
            continue  # squeezed onto the same frame: keep the earlier key
        out.append((nf, pose))
    return (length, out)


GRUNT_GUARD = STANCE.but(arm_r=(50, 15, 100))  # baton held up in front
GRUNT_ACTIONS = dict(SHARED)
GRUNT_ACTIONS.update({
    "baton_jab": (27, [(1, STANCE), (4, STANCE.but(twist=-15, arm_r=(40, 12, 120))),
                       (7, STANCE.but(lean=16, twist=20, stance=(0.18, -0.12), arm_r=(92, 5, 0))),
                       (9, STANCE.but(lean=17, twist=21, stance=(0.18, -0.12), arm_r=(94, 5, 0))),
                       (16, STANCE.but(lean=10, arm_r=(70, 10, 60))), (27, STANCE)]),
    "baton_swing": (40, [(1, STANCE), (9, STANCE.but(lean=-12, twist=-20, arm_r=(175, 15, 50))),
                         (12, STANCE.but(lean=-14, twist=-22, arm_r=(178, 15, 55))),
                         (13, STANCE.but(lean=24, twist=20, stance=(0.2, -0.13), head=-10, arm_r=(85, 5, 5))),
                         (16, STANCE.but(lean=28, twist=24, stance=(0.2, -0.13), head=-12, arm_r=(45, 5, 0))),
                         (28, STANCE.but(lean=12, arm_r=(40, 15, 40))), (40, STANCE)]),
    "baton_air": (38, [(1, AIR), (6, AIR.but(lean=-12, arm_r=(170, 15, 50))),
                       (9, AIR.but(lean=18, arm_r=(95, 5, 5), leg_l=(50, 70))),
                       (14, AIR.but(lean=22, arm_r=(40, 5, 0), leg_l=(50, 70))),
                       (26, AIR.but(arm_r=(40, 20, 40))), (38, AIR)]),
    "rush_lunge": retime("dash_attack", 42, (7, 4), (16, 15)),
    "rush_spin": (30, [(1, AIR), (4, TUCK.but(lean=10, twist=-60, arm_l=(90, 80, 0), arm_r=(90, 80, 0))),
                       (7, TUCK.but(lean=10, twist=60, arm_l=(90, 80, 0), arm_r=(90, 80, 0))),
                       (10, TUCK.but(lean=10, twist=-60, arm_l=(90, 80, 0), arm_r=(90, 80, 0))),
                       (18, AIR), (30, AIR)]),
    "grunt_grab": retime("grab", 32, (7, 8), (8, 9)),
    "grunt_dash_grab": retime("dash_grab", 40, (11, 10), (12, 11)),
    "grunt_pummel": retime("pummel", 20),
    "grunt_fthrow": retime("fthrow", 32, (18, 14)),
    "grunt_bthrow": retime("bthrow", 36, (20, 16)),
    "grunt_uthrow": retime("uthrow", 34, (15, 14)),
    "grunt_dthrow": retime("dthrow", 30, (20, 15)),
})

# The elite keeps the riot shield (left fist) up in front. The shield runs
# along the forearm, so the forearm is solved to stand upright, 5 degrees back.
SHIELD_AIM = 175


def shield_arm(raise_=60):
    """Upper arm forward; the elbow is solved (aim_l) so the forearm, and the
    shield along it, stands upright."""
    return (raise_, 20, 90)


def shield_up(pose):
    return pose if pose is LOOP else pose.but(arm_l=shield_arm(), aim_l=SHIELD_AIM)


def with_shield(action):
    length, keys = action
    return (length, [(f, shield_up(p)) for f, p in keys])


SHIELD_UP = shield_arm()
# Reactions (getting hit, tumbling, lying, rolling) let the shield arm flail;
# everything else keeps the shield raised.
FLAIL = ("hurt_", "tumble", "knockdown", "lying", "getup", "roll_", "tech_", "wall_", "ceiling_",
         "helpless", "shield_break", "dizzy", "thrown", "grabbed", "grab_release", "hitstun_", "ledge_",
         "airdodge")
ELITE_ACTIONS = {n: (a if n.startswith(FLAIL) else with_shield(a)) for n, a in SHARED.items()}
ELITE_ACTIONS.update({
    "idle": (61, [(1, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM)), (31, STANCE_LOW.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM, arm_r=(57, 12, 118))),
                  (61, LOOP)]),
    "shield": (61, [(1, SHIELD.but(arm_l=shield_arm(88), aim_l=SHIELD_AIM, arm_r=(40, 12, 100))),
                    (31, SHIELD.but(crouch=0.11, arm_l=shield_arm(88), aim_l=SHIELD_AIM, arm_r=(40, 12, 100))), (61, LOOP)]),
    "shield_stun": (8, [(1, SHIELD.but(crouch=0.13, lean=4, hip_x=-0.04, arm_l=shield_arm(80), aim_l=SHIELD_AIM)),
                        (8, SHIELD.but(arm_l=shield_arm(88), aim_l=SHIELD_AIM))]),
    "shield_bash": (36, [(1, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM)), (4, STANCE.but(lean=-5, twist=15, arm_l=shield_arm(50), aim_l=SHIELD_AIM)),
                         (6, STANCE.but(lean=24, twist=-25, stance=(0.24, -0.12), arm_l=shield_arm(100), aim_l=SHIELD_AIM)),
                         (12, STANCE.but(lean=26, twist=-27, stance=(0.24, -0.12), arm_l=shield_arm(102), aim_l=SHIELD_AIM)),
                         (24, STANCE.but(lean=10, arm_l=shield_arm(85), aim_l=SHIELD_AIM)), (36, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM))]),
    "power_overhead": (66, [(1, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM)),
                            (18, STANCE.but(crouch=0.1, lean=-14, twist=-25, arm_r=(175, 15, 45), arm_l=(60, -5, 70))),
                            (25, STANCE.but(crouch=0.11, lean=-16, twist=-27, arm_r=(178, 15, 50), arm_l=(60, -5, 70))),
                            (26, STANCE.but(crouch=0.14, lean=34, twist=20, head=-15, stance=(0.26, -0.14),
                                            arm_r=(70, 0, 0), arm_l=(20, 20, 40))),
                            (29, STANCE.but(crouch=0.15, lean=38, twist=22, head=-15, stance=(0.26, -0.14),
                                            arm_r=(40, 0, 0), arm_l=(20, 20, 40))),
                            (48, STANCE.but(crouch=0.1, lean=18, arm_r=(40, 15, 40))), (66, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM))]),
    "power_sweep": (44, [(1, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM)),
                         (10, CROUCH.but(crouch=0.18, twist=-40, arm_r=(-60, 30, 30), arm_l=(80, -10, 80))),
                         (15, CROUCH.but(crouch=0.22, lean=30, twist=35, arm_r=(45, 10, 0), arm_l=(30, 20, 60))),
                         (19, CROUCH.but(crouch=0.22, lean=32, twist=40, arm_r=(65, 10, 0), arm_l=(30, 20, 60))),
                         (32, CROUCH.but(crouch=0.12)), (44, STANCE.but(arm_l=SHIELD_UP, aim_l=SHIELD_AIM))]),
    "elite_grab": with_shield(retime("grab", 38, (7, 10), (8, 11))),
    "elite_pummel": with_shield(retime("pummel", 24, (5, 6))),
    "elite_fthrow": with_shield(retime("fthrow", 40, (18, 18))),
    "elite_bthrow": with_shield(retime("bthrow", 46, (20, 20))),
    "elite_uthrow": with_shield(retime("uthrow", 42, (15, 18))),
    "elite_dthrow": with_shield(retime("dthrow", 40, (20, 18))),
})

# Which table each .blend gets (by file name).
SETS = {"jax": ACTIONS, "grunt": GRUNT_ACTIONS, "rusher": GRUNT_ACTIONS, "grabber": GRUNT_ACTIONS,
        "elite": ELITE_ACTIONS}


# --- Pose -> bone transforms --------------------------------------------------------

def rot(x=0.0, y=0.0, z=0.0) -> Quaternion:
    return Euler((math.radians(x), math.radians(y), math.radians(z)), "XYZ").to_quaternion()


class Rig:
    def __init__(self, arm):
        self.arm = arm
        self.rest = {b.name: b.matrix_local.copy() for b in arm.data.bones}
        # Poses are written in meters for Jax (hips 0.80 m up); other rigs scale them.
        self.scale = self.rest["hips"].translation.z / 0.80
        self.legs = {}
        for side in ("L", "R"):
            hip = self.rest["thigh." + side].translation
            knee = self.rest["shin." + side].translation
            ankle = self.rest["foot." + side].translation
            self.legs[side] = dict(hip=hip.copy(), knee=knee.copy(), ankle=ankle.copy(),
                                   l1=(knee - hip).length, l2=(ankle - knee).length,
                                   a0=self.angle(hip, knee), b0=self.angle(knee, ankle))

    @staticmethod
    def angle(p, q):
        """Forward angle (deg) of the segment p->q from straight down, in the XZ plane."""
        d = q - p
        return math.degrees(math.atan2(d.x, -d.z))

    def local(self, bone, q_arm: Quaternion) -> Quaternion:
        r = self.rest[bone].to_quaternion()
        return r.inverted() @ q_arm @ r

    def local_loc(self, bone, v: Vector) -> Vector:
        return self.rest[bone].to_3x3().inverted() @ v

    def solve(self, p: Pose):
        """{bone: (location, quaternion)} for a pose, in pose-bone local space."""
        out = {b: (Vector(), Quaternion()) for b in self.rest}
        drop = Vector((p["hip_x"], 0.0, -p["crouch"])) * self.scale
        out["hips"] = (self.local_loc("hips", drop), self.local("hips", rot(y=p["spin"])))
        out["spine"] = (Vector(), self.local("spine", rot(y=p["lean"] * 0.5, z=p["twist"] * 0.5)))
        out["chest"] = (Vector(), self.local("chest", rot(y=p["lean"] * 0.5, z=p["twist"] * 0.5)))
        out["head"] = (Vector(), self.local("head", rot(y=-p["lean"] * 0.5 + p["head"], z=-p["twist"] * 0.4)))
        if "jetpack" in self.rest:
            out["jetpack"] = (Vector(), self.local("jetpack", rot(y=p["jet"])))
        for side in ("L", "R"):
            s = 1 if side == "L" else -1
            raise_, out_, elbow = p["arm_" + side.lower()]
            # Rest already hangs 22 degrees out: subtract it so "out" is from the body.
            q_up = rot(y=-raise_) @ rot(x=s * (out_ - 22))
            out["upper_arm." + side] = (Vector(), self.local("upper_arm." + side, q_up))
            out["forearm." + side] = (Vector(), self.local("forearm." + side, rot(y=-elbow)))
            leg = p["leg_" + side.lower()]
            if leg is None and abs(p["spin"]) % 360 < 1e-6:
                t, k, f = self.leg_ik(side, drop, p["stance"][0 if side == "L" else 1] * self.scale)
            else:
                fwd, bend = leg if leg is not None else (0, 0)
                t, k, f = -fwd, bend, 0.0
            out["thigh." + side] = (Vector(), self.local("thigh." + side, rot(y=t)))
            out["shin." + side] = (Vector(), self.local("shin." + side, rot(y=k)))
            out["foot." + side] = (Vector(), self.local("foot." + side, rot(y=f)))
        return out

    def leg_ik(self, side, drop, foot_x):
        """Rotations (deg about Y) keeping the ankle planted at rest + foot_x."""
        g = self.legs[side]
        hip = g["hip"] + drop
        ankle = g["ankle"] + Vector((foot_x, 0, 0))
        dx, dz = ankle.x - hip.x, ankle.z - hip.z
        d = min(math.hypot(dx, dz), g["l1"] + g["l2"] - 1e-4)
        phi = math.degrees(math.atan2(dx, -dz))
        cos_a = (g["l1"] ** 2 + d ** 2 - g["l2"] ** 2) / (2 * g["l1"] * d)
        alpha = math.degrees(math.acos(max(-1.0, min(1.0, cos_a))))
        a = phi + alpha  # knee bends forward
        knee_x = hip.x + g["l1"] * math.sin(math.radians(a))
        knee_z = hip.z - g["l1"] * math.cos(math.radians(a))
        b = math.degrees(math.atan2(ankle.x - knee_x, -(ankle.z - knee_z)))
        da, db = a - g["a0"], b - g["b0"]
        # rot(y=-angle) swings a hanging bone forward.
        return -da, -(db - da), db


# --- Keying -----------------------------------------------------------------------

def action_fcurves(action):
    if hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                for bag in getattr(strip, "channelbags", []):
                    yield from bag.fcurves
        return
    yield from action.fcurves


def key_action(rig: Rig, name: str, length: int, keys: list):
    arm = rig.arm
    act = bpy.data.actions.get(name)
    if act is None:
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
    for fc in list(action_fcurves(act)):
        fc.keyframe_points.clear()
    arm.animation_data.action = act
    first = keys[0][1]
    prev: dict = {}
    for frame, pose in keys:
        if pose is LOOP:
            pose = first
        for bone, (loc, q) in rig.solve(pose).items():
            pb = arm.pose.bones[bone]
            pb.rotation_mode = "QUATERNION"
            if bone in prev and prev[bone].dot(q) < 0:
                q = -q  # keep quaternion keys on the same hemisphere so spins interpolate
            prev[bone] = q
            pb.location = loc
            pb.rotation_quaternion = q
        if pose["aim_l"] is not None:
            solve_aim(rig, "L", pose["aim_l"], prev)
        for bone in rig.rest:
            pb = arm.pose.bones[bone]
            pb.keyframe_insert("location", frame=frame)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    act.use_frame_range = True
    act.frame_start, act.frame_end = 1, length


def solve_aim(rig: Rig, side, target, prev):
    """Sets the elbow so the posed forearm points `target` degrees forward from
    straight down (in the XZ plane). Coarse scan, then refine."""
    pb = rig.arm.pose.bones["forearm." + side]

    def err(elbow):
        pb.rotation_quaternion = rig.local("forearm." + side, rot(y=-elbow))
        bpy.context.view_layer.update()
        d = pb.tail - pb.head
        return abs((math.degrees(math.atan2(d.x, -d.z)) - target + 180) % 360 - 180)

    best = min(range(-40, 221, 5), key=err)
    best = min((best + i * 0.25 for i in range(-20, 21)), key=err)
    q = rig.local("forearm." + side, rot(y=-best))
    p = prev.get("forearm." + side)
    if p is not None and p.dot(q) < 0:
        q = -q
    prev["forearm." + side] = q
    pb.rotation_quaternion = q


def render_sheet(out_dir, arm, picks, scale=1.0):
    """Side-view renders (the game camera's view) of chosen action frames."""
    os.makedirs(out_dir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline, sh.object_outline_color = True, (0, 0, 0)
    sc.render.resolution_x, sc.render.resolution_y = 300, 330
    arm.hide_render = True
    cam_data = bpy.data.cameras.new("SheetCam")
    cam_data.type, cam_data.ortho_scale = "ORTHO", 2.3 * scale
    cam = bpy.data.objects.new("SheetCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = Vector((0.15, -4, 0.85)) * scale
    cam.rotation_euler = (math.radians(90), 0, 0)
    for name, frame in picks:
        arm.animation_data.action = bpy.data.actions[name]
        sc.frame_set(frame)
        sc.render.filepath = os.path.join(out_dir, "%s_%02d.png" % (name, frame))
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    arm.hide_render = False


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    if arm.animation_data is None:
        arm.animation_data_create()
    rig = Rig(arm)
    stem = os.path.splitext(os.path.basename(bpy.data.filepath))[0]
    actions = SETS.get(stem)
    if actions is None:
        raise SystemExit("No action table for '%s.blend' (known: %s)." % (stem, ", ".join(SETS)))
    for name, (length, keys) in actions.items():
        key_action(rig, name, length, keys)
    arm.animation_data.action = bpy.data.actions.get("idle")
    print("Posed %d actions for %s." % (len(actions), stem))
    if "--preview" in argv:
        only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
        picks = [(n, f) for n, (_, keys) in actions.items() if only is None or n in only
                 for f, p in keys if p is not LOOP]
        render_sheet(os.path.abspath(argv[argv.index("--preview") + 1]), arm, picks, rig.scale)
    if "--save" in argv:
        bpy.ops.wm.save_mainfile()
        print("Saved", bpy.data.filepath)


main()
