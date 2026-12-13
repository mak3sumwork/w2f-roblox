"""The W2F Roblox arena: the classic W2F stage (hand-painted grass-and-dirt board, flagstone bench walkways, brazier corners) on a FLOATING ISLAND, laid out on the
Roblox board's own numbers so the fight fills the platform like an auto-battler arena should (the board ~80% of the platform, a thin stone rim, no item platform).

Around it: a waterfall pouring off the island's front-left edge right beside your bench, a gold holder with five sockets on each player's side (the game hovers a coin
over a socket for every 10 gold), a Sun Shrine on the left (standing stones around an obelisk crowned by a golden sun disc), a Moon Gate on the right (a crescent arch
of pale stone with a floating moonstone and orbiting rocks), a few trees, and small floating islets.

Run (headless, the bpy venv from the C++ repo):
    ~/w2f_bpy/venv/bin/python tools/blender/arena.py [--preview DIR]
Output: assets/arena/Arena.glb, one mesh per material role (split under Roblox's 20,000 triangle limit), in STUDS (1 m = 6.928 studs = one hex across), floor top at 0,
Blender -Y = the home side (Roblox +Z after the glTF Y-up export). Named pieces the game animates: SunDisc, Moonstone, Orbiter1-3, Islet1-4.
Textured roles carry a 1024 px painted tile with world-tiling UVs (crisp at any size); plain roles carry a colour the game turns into a Roblox material.
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import bpy, bmesh
from mathutils import Vector
import bl_kit
from bl_kit import *
import paint as P

random.seed(11)
set_lod("low")

STUDS = 6.928                           # studs per metre: one hex is 1 m across its flats in Blender, 6.928 studs in Roblox (HexLayout.COLUMN)
TRI_LIMIT = 19000                       # Roblox: 20,000 triangles per mesh

# ---- the board, from Shared/Protocol/HexLayout (studs / 6.928): hexes span x +-3.75, y +-3.61; the bench line is 4.33 from the centre, slots 0.866 apart
BX, BY = 3.95, 3.8                      # half extents of the grass board
CURB = 0.12                             # the worn curb around the grass
WALK_Y0, WALK_Y1 = BY + CURB, 4.92      # the bench walkways (one slot deep)
BENCH_Y, BENCH_STEP = 4.33, 0.866
RIM_X0, RIM_X1 = BX + CURB, 4.5         # the thin side rims
EDGE_X, EDGE_Y = 4.62, 5.12             # the platform's outer edge
GOLD_X, GOLD_Y0, GOLD_STEP = 5.05, 0.85, 0.6   # gold sockets: x = -GOLD_X on the home side (left as you look at the board), y = -(GOLD_Y0 + k * GOLD_STEP)
FALL = dict(x0=-7.35, x1=-5.85, y=-7.55, top=-0.85, bottom=-11.5)   # the waterfall's lip (Blender metres); Look/Arena mirrors it in studs

GRASS = [(0.0, (0.17, 0.28, 0.14)), (0.35, (0.24, 0.37, 0.17)), (0.65, (0.33, 0.46, 0.21)), (1.0, (0.45, 0.55, 0.27))]
DIRT = [(0.0, (0.46, 0.39, 0.29)), (0.45, (0.58, 0.5, 0.37)), (1.0, (0.7, 0.63, 0.49))]
STONE = [(0.0, (0.43, 0.42, 0.4)), (0.5, (0.58, 0.57, 0.53)), (1.0, (0.72, 0.71, 0.66))]


# ------------------------------------------------------------------------------------------------------------------------------ painted textures
def paint_floor(size=1024):
    W = H = size
    FW, FL = 2 * BX, 2 * BY
    r = P.rng(5)
    xs = -FW / 2 + (np.arange(W, dtype=np.float32) + 0.5) / W * FW
    ys = FL / 2 - (np.arange(H, dtype=np.float32) + 0.5) / H * FL
    X = np.broadcast_to(xs[None, :], (H, W)); Y = np.broadcast_to(ys[:, None], (H, W))
    AX, AY = np.abs(X), np.abs(Y)
    g_big = P.fbm(W, H, 3, 6, r); g_sun = P.fbm(W, H, 2, 3, r)
    dabs = P.fbm(W, H, 20, 3, r); strokes = P.fbm(W, H, 70, 2, r)
    grass = P.palette(np.clip(g_big * 1.25 - 0.12 + (g_sun - 0.5) * 0.35, 0, 1), GRASS)
    grass = P.blend(grass, P.col((0.3, 0.4, 0.3), H, W), P.smoothstep(0.55, 0.8, P.fbm(W, H, 2, 3, r)) * 0.35)
    grass *= (0.92 + 0.12 * dabs + 0.06 * strokes)[..., None]
    grass = P.blend(grass, grass * 0.72, P.smoothstep(0.78, 0.86, P.fbm(W, H, 240, 1, r)) * 0.8)
    grass = P.blend(grass, P.col((0.93, 0.88, 0.62), H, W), P.smoothstep(0.9, 0.93, P.fbm(W, H, 300, 1, r)) * (g_sun > 0.55))
    radial = np.sqrt((X / 3.6) ** 2 + (Y / 3.3) ** 2)
    dirt_field = P.fbm(W, H, 2.5, 5, r) + (1.0 - radial) * 0.45
    dirt_m = P.smoothstep(0.62, 0.628, dirt_field)
    rim = P.smoothstep(0.62, 0.628, dirt_field) - P.smoothstep(0.632, 0.66, dirt_field)
    tuft = P.smoothstep(0.585, 0.618, dirt_field) - P.smoothstep(0.618, 0.622, dirt_field)
    dirt = P.palette(np.clip(P.fbm(W, H, 5, 5, r) * 1.3 - 0.15, 0, 1), DIRT)
    dirt *= (0.93 + 0.12 * P.fbm(W, H, 40, 2, r))[..., None]
    f1, f2, cid = P.cells(W, H, 140, 140, r, jitter=0.9)
    dirt = P.blend(dirt, dirt * 1.18, ((f1 < 0.18) & (P.rng(9).random(140 * 140)[cid] > 0.82)).astype(np.float32))
    ground = P.blend(grass, dirt, dirt_m)
    ground = P.blend(ground, ground * 0.72, np.clip(rim, 0, 1) * 0.6)
    ground = P.blend(ground, ground * 1.22, np.clip(tuft, 0, 1) * 0.7)
    # old flagstones peeking through here and there
    f1, f2, cid = P.cells(W, H, 20, 20, P.rng(21), jitter=0.55, square=0.65)
    seam = f2 - f1
    tone = P.rng(22).random(400).astype(np.float32)[cid]
    stones = P.palette(np.clip(tone * 0.8 + P.fbm(W, H, 8, 4, r) * 0.4 - 0.1, 0, 1), STONE)
    stones = stones * (1.0 + 0.28 * P.bevel_light(P.smoothstep(0.0, 0.14, seam) * 6.0, 2.2))[..., None]
    stones = P.blend(stones, stones * 0.45, 1.0 - P.smoothstep(0.02, 0.05, seam))
    field = P.fbm(W, H, 3.2, 4, P.rng(23)) + 0.12 * (1 - radial)
    per = np.bincount(cid.ravel(), weights=field.ravel(), minlength=400) / np.maximum(1, np.bincount(cid.ravel(), minlength=400))
    patch = ((per > 0.74) & (P.rng(24).random(400) > 0.55))[cid].astype(np.float32) * P.smoothstep(0.01, 0.03, seam)
    ground = P.blend(ground, stones, patch)
    # a soft painted shadow along the curb, a warm sunny middle
    edge = np.minimum(BX - AX, BY - AY).clip(0)
    ground *= (1.0 - np.clip((1.0 - edge / 0.32).clip(0) ** 1.6 * 0.45, 0, 0.6))[..., None]
    glow = np.clip(1.0 - np.sqrt((X / 7.0) ** 2 + (Y / 7.0) ** 2), 0, 1)
    ground *= (0.92 + 0.14 * glow)[..., None]
    return np.clip(ground, 0, 1)


def tile_stone(size=1024, seed=41):
    r = P.rng(seed)
    f1, f2, cid = P.cells(size, size, 4, 5, r, jitter=0.45, square=0.85)
    seam = f2 - f1
    tone = P.rng(seed + 1).random(20).astype(np.float32)[cid]
    img = P.palette(np.clip(tone * 0.6 + P.fbm(size, size, 6, 5, r) * 0.55 - 0.05, 0, 1), STONE)
    img = img * (1.0 + 0.35 * P.bevel_light(P.smoothstep(0.0, 0.12, seam) * 5.0, 2.0))[..., None]
    img *= (0.94 + 0.1 * P.fbm(size, size, 40, 2, r))[..., None]
    img = P.blend(img, P.col((0.22, 0.2, 0.17), size, size), 1.0 - P.smoothstep(0.012, 0.035, seam))
    return np.clip(img, 0, 1)


def tile_flag(size=1024, seed=31):
    """Big walkway flagstones with mossy seams."""
    r = P.rng(seed)
    f1, f2, cid = P.cells(size, size, 3, 3, r, jitter=0.5, square=0.8)
    seam = f2 - f1
    tone = P.rng(seed + 1).random(9).astype(np.float32)[cid]
    img = P.palette(np.clip(tone * 0.7 + P.fbm(size, size, 10, 5, r) * 0.5 - 0.1, 0, 1), STONE)
    img *= (0.95 + 0.1 * P.fbm(size, size, 120, 2, r))[..., None]
    img = img * (1.0 + 0.32 * P.bevel_light(P.smoothstep(0.0, 0.1, seam) * 7.0, 2.4))[..., None]
    moss = P.smoothstep(0.5, 0.65, P.fbm(size, size, 6, 4, r))
    mortar = 1.0 - P.smoothstep(0.015, 0.045, seam)
    img = P.blend(img, P.blend(P.col((0.2, 0.19, 0.16), size, size), P.col((0.3, 0.4, 0.15), size, size), moss), mortar)
    return np.clip(img, 0, 1)


def tile_rock(size=1024, seed=51):
    r = P.rng(seed)
    f1, f2, cid = P.cells(size, size, 3, 6, r, jitter=0.9, square=0.3)
    seam = f2 - f1
    tone = P.rng(seed + 1).random(18).astype(np.float32)[cid]
    rock = [(0.0, (0.34, 0.31, 0.28)), (0.5, (0.5, 0.46, 0.4)), (1.0, (0.66, 0.61, 0.52))]
    img = P.palette(np.clip(tone * 0.5 + P.fbm(size, size, 4, 6, r) * 0.7 - 0.1, 0, 1), rock)
    img = img * (1.0 + 0.4 * P.bevel_light(P.smoothstep(0.0, 0.25, seam) * 4.0 + P.fbm(size, size, 12, 3, r), 1.6))[..., None]
    img = P.blend(img, P.col((0.18, 0.16, 0.14), size, size), 1.0 - P.smoothstep(0.01, 0.04, seam))
    return np.clip(img, 0, 1)


def tile_grass(size=1024, seed=61):
    r = P.rng(seed)
    img = P.palette(np.clip(P.fbm(size, size, 3, 6, r) * 1.3 - 0.15, 0, 1), GRASS)
    img *= (0.9 + 0.14 * P.fbm(size, size, 30, 3, r) + 0.06 * P.fbm(size, size, 120, 2, r))[..., None]
    img = P.blend(img, P.col((0.93, 0.88, 0.62), size, size), P.smoothstep(0.92, 0.95, P.fbm(size, size, 260, 1, r)) * 0.8)
    return np.clip(img, 0, 1)


def tile_water(size=1024, seed=71):
    """Tileable water streaks (the game scrolls this down the waterfall and along the stream)."""
    r = P.rng(seed)
    img = P.palette(P.fbm(size, size, 3, 4, r), [(0.0, (0.2, 0.5, 0.6)), (1.0, (0.38, 0.7, 0.78))])
    rip = P.fbm(size, size, 18, 3, r, aspect=0.2)
    img = P.blend(img, P.col((0.66, 0.9, 0.92), size, size), P.smoothstep(0.62, 0.7, rip) * 0.6)
    img = P.blend(img, P.col((0.96, 0.99, 0.99), size, size), P.smoothstep(0.78, 0.82, P.fbm(size, size, 40, 2, r, aspect=0.2)) * 0.75)
    return np.clip(img, 0, 1)


# ------------------------------------------------------------------------------------------------------------------------------ material roles
# role: (painted tile or None, tile size in metres, display colour). The game maps plain roles to Roblox materials by name.
ROLES = {
    "Floor": ("floor", None, (1, 1, 1)),
    "Stone": ("stone", 1.1, (1, 1, 1)),
    "Flag": ("flag", 1.6, (1, 1, 1)),
    "Rock": ("rock", 2.4, (1, 1, 1)),
    "Grass": ("grass", 2.2, (1, 1, 1)),
    "Water": ("water", 2.0, (1, 1, 1)),
    "Pale": (None, 0, (0.86, 0.86, 0.9)),          # the Moon Gate's pale stone
    "Bronze": (None, 0, (0.64, 0.46, 0.24)),
    "Gold": (None, 0, (0.95, 0.76, 0.32)),
    "Bark": (None, 0, (0.38, 0.27, 0.18)),
    "Pine": (None, 0, (0.16, 0.34, 0.24)),
    "Oak": (None, 0, (0.36, 0.52, 0.2)),
    "Blossom": (None, 0, (0.96, 0.7, 0.8)),
    "Fire": (None, 0, (1.0, 0.6, 0.18)),
    "Ember": (None, 0, (0.55, 0.16, 0.05)),
    "SunGlow": (None, 0, (1.0, 0.84, 0.4)),
    "MoonGlow": (None, 0, (0.62, 0.86, 1.0)),
    "Crystal": (None, 0, (0.5, 0.82, 1.0)),
    "Cloud": (None, 0, (0.98, 0.95, 0.97)),
    "Socket": (None, 0, (0.24, 0.2, 0.15)),
}
TILE_FN = {"stone": tile_stone, "flag": tile_flag, "rock": tile_rock, "grass": tile_grass, "water": tile_water}
_mats = {}
_imgs = {}


def lin(c):
    return tuple((v / 12.92) if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def role_image(tile):
    if tile not in _imgs:
        arr = paint_floor() if tile == "floor" else TILE_FN[tile]()
        im = P.to_image("T_" + tile, arr)
        im.filepath_raw = os.path.join(MODELS, "T_%s.png" % tile); im.file_format = "PNG"
        os.makedirs(MODELS, exist_ok=True); im.save(); im.pack()
        _imgs[tile] = im
    return _imgs[tile]


def M(role):
    if role not in _mats:
        tile, _, colour = ROLES[role]
        m = bpy.data.materials.new(role); m.use_nodes = True
        nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Roughness"].default_value = 0.85
        if tile:
            t = nt.nodes.new("ShaderNodeTexImage"); t.image = role_image(tile)
            nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
        else:
            b.inputs["Base Color"].default_value = (*lin(colour), 1)
            if role in ("Fire", "SunGlow", "MoonGlow", "Crystal"):
                b.inputs["Emission Color"].default_value = (*lin(colour), 1); b.inputs["Emission Strength"].default_value = 2.0
        _mats[role] = m
    return _mats[role]


# ------------------------------------------------------------------------------------------------------------------------------ shapes
def prism(name, lo, hi, role, bevel=0.0):
    bm = bmesh.new()
    a = [bm.verts.new(p) for p in lo]; b = [bm.verts.new(p) for p in hi]
    bm.faces.new(list(reversed(a))); bm.faces.new(b)
    for i in range(len(a)):
        j = (i + 1) % len(a)
        bm.faces.new([a[i], a[j], b[j], b[i]])
    bm.normal_update()
    return finish(make(name, bm), M(role), bevel=bevel, smooth=False)


def block(name, loc, size, role, rot=(0, 0, 0), jag=0.02, top=None):
    """A hand-cut block (bevelled, a little irregular); `top` puts a thin slab of another role (grass, moss) on it."""
    o = box(name, loc, size, M(role), rot=rot, bevel=min(0.05, min(size) * 0.22), subsurf=0)
    for v in o.data.vertices:
        v.co.x += random.uniform(-jag, jag); v.co.y += random.uniform(-jag, jag); v.co.z += random.uniform(-jag, jag) * 0.4
    if top:
        box(name + "_top", (loc[0], loc[1], loc[2] + size[2] / 2 + 0.02), (size[0] * 0.92, size[1] * 0.92, 0.05), M(top), rot=rot, bevel=0.0, subsurf=0)
    return o


def boulder(name, loc, size, role, seed=0, flat=0.0, subdiv=2):
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    rr = random.Random(seed)
    ph = [rr.uniform(0, 6.28) for _ in range(4)]
    for v in bm.verts:
        x, y, z = v.co
        k = 1.0 + 0.16 * math.sin(3.1 * x + ph[0]) * math.cos(2.7 * y + ph[1]) + 0.1 * math.sin(5.3 * z + ph[2]) + 0.05 * math.sin(9.0 * (x + y) + ph[3])
        v.co = Vector((x * size[0] * k, y * size[1] * k, z * size[2] * k))
        if flat and v.co.z > size[2] * (1 - flat):
            v.co.z = size[2] * (1 - flat) + (v.co.z - size[2] * (1 - flat)) * 0.15
    o = make(name, bm); o.location = loc; o.rotation_euler = (0, 0, rr.uniform(0, 6.28))
    return finish(o, M(role), smooth=True)


def flame(name, loc, scale):
    for k in range(5):
        a = math.radians(k * 72 + random.uniform(-15, 15))
        dx, dy = math.cos(a) * 0.08 * scale, math.sin(a) * 0.08 * scale
        hgt = scale * random.uniform(0.35, 0.55)
        limb("%s_t%d" % (name, k), (loc[0] + dx, loc[1] + dy, loc[2]), (loc[0] + dx * 1.6, loc[1] + dy * 1.6, loc[2] + hgt), 0.09 * scale, 0.005, M("Fire"), seg=8)
    limb(name + "_core", loc, (loc[0], loc[1], loc[2] + scale * 0.7), 0.13 * scale, 0.01, M("SunGlow"), seg=8)


def rounded(w, l, rad, z, seg=6):
    pts = []
    for cx, cy, a0 in ((w / 2 - rad, l / 2 - rad, 0), (-w / 2 + rad, l / 2 - rad, 90), (-w / 2 + rad, -l / 2 + rad, 180), (w / 2 - rad, -l / 2 + rad, 270)):
        for k in range(seg + 1):
            a = math.radians(a0 + 90.0 * k / seg); pts.append((cx + rad * math.cos(a), cy + rad * math.sin(a), z))
    return pts


# ------------------------------------------------------------------------------------------------------------------------------ the platform
def platform():
    # the grass board (one plane, the painted floor texture, UVs 0..1)
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap")
    vs = [bm.verts.new(p) for p in ((-BX, -BY, 0), (BX, -BY, 0), (BX, BY, 0), (-BX, BY, 0))]
    f = bm.faces.new(vs)
    for loop, t in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop[uv].uv = t
    floor = make("Floor", bm); floor["keep"] = "Floor"; finish(floor, M("Floor"), smooth=False)

    # the platform's body under everything: a slab to the outer edge, then the cliff skirt
    prism("slab", rounded(2 * EDGE_X, 2 * EDGE_Y, 0.5, -0.5), rounded(2 * EDGE_X, 2 * EDGE_Y, 0.5, -0.06), "Stone")
    # the curb around the grass
    x = -BX - CURB
    while x < BX + CURB - 0.05:
        ln = min(random.uniform(0.42, 0.7), BX + CURB - x)
        for sy in (-1, 1):
            block("curb_y%d_%.2f" % (sy, x), (x + ln / 2, sy * (BY + CURB / 2), 0.0), (ln - 0.03, CURB + 0.04, 0.1 + random.uniform(0, 0.03)), "Stone", jag=0.01)
        x += ln
    y = -BY
    while y < BY - 0.05:
        ln = min(random.uniform(0.42, 0.7), BY - y)
        for sx in (-1, 1):
            block("curb_x%d_%.2f" % (sx, y), (sx * (BX + CURB / 2), y + ln / 2, 0.0), (CURB + 0.04, ln - 0.03, 0.1 + random.uniform(0, 0.03)), "Stone", jag=0.01)
        y += ln
    # bench walkways: one flagstone strip per side (flat, tiling flagstone texture), with a slot mark per bench slot and a knee-high lip at the outer edge
    for sy in (-1, 1):
        y0, y1 = WALK_Y0, WALK_Y1
        prism("walk%d" % sy, [(-RIM_X1, sy * y0, -0.08), (RIM_X1, sy * y0, -0.08), (RIM_X1, sy * y1, -0.08), (-RIM_X1, sy * y1, -0.08)][:: sy],
              [(-RIM_X1, sy * y0, 0.02), (RIM_X1, sy * y0, 0.02), (RIM_X1, sy * y1, 0.02), (-RIM_X1, sy * y1, 0.02)][:: sy], "Flag")
        for k in range(9):
            cx = (k - 4) * BENCH_STEP
            box("slot%d_%d" % (sy, k), (cx, sy * BENCH_Y, 0.035), (0.7, 0.7, 0.03), M("Socket"), bevel=0.0, subsurf=0)
            box("slotin%d_%d" % (sy, k), (cx, sy * BENCH_Y, 0.045), (0.62, 0.62, 0.03), M("Flag"), bevel=0.0, subsurf=0)
        x = -EDGE_X
        while x < EDGE_X:
            ln = min(random.uniform(0.6, 1.0), EDGE_X - x)
            block("lip%d_%.2f" % (sy, x), (x + ln / 2, sy * (WALK_Y1 + 0.1), 0.06), (ln - 0.03, 0.22, 0.2 + random.uniform(-0.02, 0.04)), "Stone", jag=0.02, top="Grass")
            x += ln
    # the thin side rims: one row of low blocks with grass on top
    for sx in (-1, 1):
        y = -WALK_Y0
        while y < WALK_Y0:
            ln = min(random.uniform(0.6, 1.1), WALK_Y0 - y)
            block("rim%d_%.2f" % (sx, y), (sx * (RIM_X0 + RIM_X1) / 2, y + ln / 2, 0.02), (RIM_X1 - RIM_X0 - 0.02, ln - 0.04, 0.14 + random.uniform(-0.02, 0.03)), "Stone", jag=0.02, top="Grass")
            y += ln
    # corner pillars with bronze braziers
    for sx in (-1, 1):
        for sy in (-1, 1):
            px, py = sx * (EDGE_X - 0.15), sy * (EDGE_Y - 0.12)
            block("plinth%d%d" % (sx, sy), (px, py, 0.1), (0.78, 0.78, 0.3), "Stone", jag=0.01)
            block("shaft%d%d" % (sx, sy), (px, py, 0.5), (0.52, 0.52, 0.56), "Stone", jag=0.01)
            block("cap%d%d" % (sx, sy), (px, py, 0.82), (0.66, 0.66, 0.12), "Stone", jag=0.01)
            limb("bowl%d%d" % (sx, sy), (px, py, 0.86), (px, py, 1.06), 0.14, 0.3, M("Bronze"), seg=14)
            limb("coals%d%d" % (sx, sy), (px, py, 1.0), (px, py, 1.06), 0.27, 0.27, M("Ember"), seg=14)
            flame("fire%d%d" % (sx, sy), (px, py, 1.04), 0.8)
    # the gold holders: a stone balcony on each player's left with five bronze sockets (home: -X, -Y; away: +X, +Y)
    for side in (-1, 1):
        xs = side * GOLD_X
        ys = [side * (GOLD_Y0 + k * GOLD_STEP) for k in range(5)]
        ylo, yhi = min(ys) - 0.42, max(ys) + 0.42
        xin, xout = side * (RIM_X1 - 0.05), side * (GOLD_X + 0.42)
        lo = [(xin, ylo, -0.5), (xout, ylo + 0.15, -0.5), (xout, yhi - 0.15, -0.5), (xin, yhi, -0.5)]
        hi = [(xin, ylo, 0.04), (xout, ylo + 0.15, 0.04), (xout, yhi - 0.15, 0.04), (xin, yhi, 0.04)]
        if side > 0:
            lo, hi = lo[::-1], hi[::-1]
        prism("balcony%d" % side, lo, hi, "Stone", bevel=0.04)
        for k, y in enumerate(ys):
            limb("sock%d_%d" % (side, k), (xs, y, 0.04), (xs, y, 0.16), 0.2, 0.17, M("Bronze"), seg=16)
            limb("sockin%d_%d" % (side, k), (xs, y, 0.15), (xs, y, 0.17), 0.13, 0.13, M("Socket"), seg=16)
    # the cliff skirt: from the platform's edge down into the island
    skirt = prism("skirt", rounded(2 * EDGE_X + 1.4, 2 * EDGE_Y + 1.4, 1.2, -2.2), rounded(2 * EDGE_X + 0.05, 2 * EDGE_Y + 0.05, 0.55, -0.45), "Rock")
    for k in range(44):
        t = k / 44.0 * 2 * math.pi
        ex, ey = math.cos(t), math.sin(t)
        sc = 1.0 / max(abs(ex) / (EDGE_X + 0.35), abs(ey) / (EDGE_Y + 0.35))
        boulder("edge%d" % k, (ex * sc, ey * sc, random.uniform(-0.75, -0.45)), (random.uniform(0.35, 0.55), random.uniform(0.35, 0.55), random.uniform(0.28, 0.4)), "Rock", seed=k, flat=0.3, subdiv=1)


# ------------------------------------------------------------------------------------------------------------------------------ the floating island
ISLAND_Z = -0.55


def island_radius(a):
    """The island's outline (metres from the centre) at angle a: wider to the sides for the shrine and the gate, a bay at the front-left for the waterfall."""
    r = 8.6 + 0.7 * math.sin(3 * a + 0.7) + 0.45 * math.sin(5 * a + 2.1) + 0.25 * math.sin(9 * a)
    r += 3.2 * max(0.0, math.cos(a)) ** 4 + 3.2 * max(0.0, -math.cos(a)) ** 4          # room left and right for the shrine and the gate
    r += 1.6 * max(0.0, math.sin(a)) ** 2                                               # and behind, for the trees
    return r


def island():
    """A displaced disc of grass with a rocky, tapering underside (a floating island), a stream channel cut from the left side to the front-left edge."""
    rings, segs = 26, 96
    bm = bmesh.new()
    centre = bm.verts.new((0, 0, ISLAND_Z))
    grid = []
    for i in range(1, rings + 1):
        t = i / rings
        row = []
        for j in range(segs):
            a = j / segs * 2 * math.pi
            R = island_radius(a) * t
            x, y = math.cos(a) * R, math.sin(a) * R
            z = ISLAND_Z + 0.18 * math.sin(x * 0.7) * math.cos(y * 0.6) + 0.5 * max(0.0, y - 6.0) / 4.0   # gentle rise at the back
            z -= stream_depth(x, y)
            if t > 0.92:
                z -= (t - 0.92) / 0.08 * 0.5                                                                  # the rim rolls over
            row.append(bm.verts.new((x, y, z)))
        grid.append(row)
    for j in range(segs):
        bm.faces.new((centre, grid[0][j], grid[0][(j + 1) % segs]))
    for i in range(rings - 1):
        for j in range(segs):
            k = (j + 1) % segs
            bm.faces.new((grid[i][j], grid[i + 1][j], grid[i + 1][k], grid[i][k]))
    top = make("IslandTop", bm); finish(top, M("Grass"), smooth=True)
    # the underside: rings shrinking downward into a jagged point
    bm = bmesh.new()
    levels = [(0.0, 1.0), (-1.0, 0.97), (-2.6, 0.86), (-4.6, 0.66), (-6.8, 0.44), (-8.8, 0.24), (-10.4, 0.08)]
    lrows = []
    rr = random.Random(5)
    for li, (dz, s) in enumerate(levels):
        row = []
        for j in range(segs):
            a = j / segs * 2 * math.pi
            R = island_radius(a) * s * (1.0 + (rr.uniform(-0.07, 0.07) if li > 0 else 0))
            z = ISLAND_Z - 0.5 + dz + (rr.uniform(-0.5, 0.5) if li > 0 else 0)
            row.append(bm.verts.new((math.cos(a) * R, math.sin(a) * R, z)))
        lrows.append(row)
    for i in range(len(lrows) - 1):
        for j in range(segs):
            k = (j + 1) % segs
            bm.faces.new((lrows[i][k], lrows[i + 1][k], lrows[i + 1][j], lrows[i][j]))
    tip = bm.verts.new((0, 0, ISLAND_Z - 12.0))
    for j in range(segs):
        bm.faces.new((lrows[-1][(j + 1) % segs], tip, lrows[-1][j]))
    under = make("IslandUnder", bm); finish(under, M("Rock"), smooth=True)
    # stream water: a ribbon along the channel, a little below the bank
    path = stream_path()
    bm = bmesh.new()
    left, right = [], []
    for i, (x, y) in enumerate(path):
        nx, ny = stream_normal(path, i)
        w = 1.05
        left.append(bm.verts.new((x + nx * w, y + ny * w, ISLAND_Z - 0.42)))
        right.append(bm.verts.new((x - nx * w, y - ny * w, ISLAND_Z - 0.42)))
    for i in range(len(path) - 1):
        bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
    water = make("Stream", bm); finish(water, M("Water"), smooth=True)
    for i in range(1, len(path) - 1, 3):
        x, y = path[i]; nx, ny = stream_normal(path, i)
        for side in (-1, 1):
            d = rr.uniform(1.05, 1.3)
            boulder("bank%d_%d" % (i, side), (x + side * nx * d, y + side * ny * d, ISLAND_Z - 0.25), (rr.uniform(0.28, 0.45), rr.uniform(0.25, 0.4), rr.uniform(0.2, 0.32)), "Rock", seed=600 + i * 2 + side, flat=0.3, subdiv=1)
    # boulders on the island and along the stream
    for k in range(16):
        a = rr.uniform(0, 2 * math.pi); d = rr.uniform(0.72, 0.9) * island_radius(a)
        x, y = math.cos(a) * d, math.sin(a) * d
        if (abs(x) < EDGE_X + 1.5 and abs(y) < EDGE_Y + 1.5) or y < -3.0: continue
        boulder("isle_rock%d" % k, (x, y, ISLAND_Z - 0.1), (rr.uniform(0.5, 1.1), rr.uniform(0.4, 0.8), rr.uniform(0.4, 0.8)), "Rock", seed=100 + k, flat=0.25)


def stream_path():
    """The stream: from the island's left side, around the front-left corner of the platform, over the front edge (the waterfall)."""
    pts = []
    for i in range(30):
        t = i / 29
        x = -10.6 + 4.0 * t
        y = -0.6 - 6.9 * t ** 1.3
        pts.append((x, y))
    return pts


def stream_normal(path, i):
    a = path[max(0, i - 1)]; b = path[min(len(path) - 1, i + 1)]
    dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy) or 1
    return -dy / L, dx / L


def stream_depth(x, y):
    best = 99.0
    for px, py in stream_path():
        best = min(best, math.hypot(x - px, y - py))
    return 0.75 * max(0.0, 1.0 - best / 1.35) ** 1.3


# ------------------------------------------------------------------------------------------------------------------------------ the landmarks
def sun_shrine():
    """Left of the board: five standing stones with glowing rune bands around an obelisk crowned by a golden sun disc (SunDisc turns in the game)."""
    cx, cy, z = -8.6, 0.9, ISLAND_Z
    prism("shrine_floor", [(cx + 2.3 * math.cos(a), cy + 2.3 * math.sin(a), z - 0.3) for a in [k * math.pi / 8 for k in range(16)]],
          [(cx + 2.2 * math.cos(a), cy + 2.2 * math.sin(a), z + 0.12) for a in [k * math.pi / 8 for k in range(16)]], "Flag")
    for k in range(5):
        a = k / 5 * 2 * math.pi + 0.3
        sx, sy = cx + 1.85 * math.cos(a), cy + 1.85 * math.sin(a)
        h = random.uniform(1.4, 1.9)
        block("menhir%d" % k, (sx, sy, z + 0.12 + h / 2), (0.38, 0.5, h), "Stone", rot=(random.uniform(-4, 4), random.uniform(-4, 4), math.degrees(a)), jag=0.05)
        box("rune%d" % k, (sx, sy, z + 0.12 + h * 0.62), (0.42, 0.54, 0.06), M("SunGlow"), rot=(0, 0, math.degrees(a)), bevel=0.0, subsurf=0)
    box("ob_base", (cx, cy, z + 0.4), (1.0, 1.0, 0.56), M("Stone"), bevel=0.05, subsurf=0)
    box("ob_shaft", (cx, cy, z + 2.1), (0.62, 0.62, 2.9), M("Stone"), bevel=0.04, subsurf=0, taper=0.62)
    limb("ob_tip", (cx, cy, z + 3.55), (cx, cy, z + 4.05), 0.2, 0.0, M("Gold"), seg=4)
    # the sun disc: its own object, so the game can turn it
    start = len(parts)
    limb("disc", (cx, cy - 0.06, z + 4.6), (cx, cy + 0.06, z + 4.6), 0.55, 0.55, M("SunGlow"), seg=24)
    ring("disc_rim", (cx, cy, z + 4.6), 0.6, 0.07, M("Gold"), rot=(90, 0, 0), seg=32, tseg=8)
    for k in range(12):
        a = k / 12 * 2 * math.pi
        p0 = (cx + 0.66 * math.cos(a), cy, z + 4.6 + 0.66 * math.sin(a))
        p1 = (cx + (1.05 if k % 2 == 0 else 0.88) * math.cos(a), cy, z + 4.6 + (1.05 if k % 2 == 0 else 0.88) * math.sin(a))
        limb("ray%d" % k, p0, p1, 0.08, 0.0, M("Gold"), seg=4)
    group("SunDisc", start)


def moon_gate():
    """Right of the board: a crescent arch of pale stone on two plinths, a floating moonstone in its opening (Moonstone bobs and turns), three orbiting rocks."""
    cx, cy, z = 8.8, 0.6, ISLAND_Z
    prism("gate_floor", [(cx + 2.2 * math.cos(a), cy + 2.2 * math.sin(a), z - 0.3) for a in [k * math.pi / 8 for k in range(16)]],
          [(cx + 2.1 * math.cos(a), cy + 2.1 * math.sin(a), z + 0.12) for a in [k * math.pi / 8 for k in range(16)]], "Flag")
    # the crescent: outer arc minus a raised inner arc, in the YZ plane (it faces the board along X), extruded 0.5 m
    R, cz = 2.3, z + 2.55
    outer = [(R * math.cos(math.radians(a_)), R * math.sin(math.radians(a_))) for a_ in range(196, 345, 4)]
    inner = [(1.98 * math.cos(math.radians(a_)), 0.78 + 1.98 * math.sin(math.radians(a_))) for a_ in range(334, 205, -4)]
    shape = outer + inner
    lo = [(cx + u, cy + 0.28, cz + v) for u, v in shape]
    hi = [(cx + u, cy - 0.28, cz + v) for u, v in shape]
    bm = bmesh.new()
    va = [bm.verts.new(p) for p in lo]; vb = [bm.verts.new(p) for p in hi]
    bm.faces.new(va); bm.faces.new(list(reversed(vb)))
    for i in range(len(va)):
        j = (i + 1) % len(va)
        bm.faces.new([va[j], va[i], vb[i], vb[j]])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bm.normal_update()
    cres = make("crescent", bm); finish(cres, M("Pale"), bevel=0.04, smooth=False)
    # its stand: a short pillar under the cradle's belly
    block("gate_stand", (cx, cy, z + 0.12 + (cz - R - z - 0.12) / 2 + 0.1), (0.8, 0.6, cz - R - z + 0.1), "Pale", jag=0.01)
    block("gate_base", (cx, cy, z + 0.2), (1.4, 1.0, 0.3), "Stone", jag=0.01)
    for k in range(9):
        a_ = math.radians(214 + k * 14)
        sphere("gate_stud%d" % k, (cx + (R + 0.02) * math.cos(a_), cy - 0.3, cz + (R + 0.02) * math.sin(a_)), (0.09, 0.09, 0.09), M("MoonGlow"), seg=8, rings=5)
    cz = cz + 0.15
    start = len(parts)
    sphere("moonstone", (cx, cy, cz), (0.48, 0.48, 0.7), M("MoonGlow"), seg=6, rings=4)
    group("Moonstone", start)
    for k in range(3):
        start = len(parts)
        a = k / 3 * 2 * math.pi
        boulder("orb%d" % k, (cx + 1.0 * math.cos(a), cy + 1.0 * math.sin(a), cz + 0.2 * k), (0.22, 0.2, 0.18), "Rock", seed=400 + k, subdiv=1)
        group("Orbiter%d" % (k + 1), start)
    for k in range(4):
        a = random.uniform(0, 6.28)
        sphere("crystal%d" % k, (cx + 1.6 * math.cos(a), cy + 1.6 * math.sin(a), z + 0.3), (0.12, 0.12, 0.35), M("Crystal"), rot=(random.uniform(-25, 25), random.uniform(-25, 25), 0), seg=6, rings=3)


def trees():
    """A few trees only: two behind each back corner, one by the shrine, one by the gate, a blossom tree by the waterfall."""
    spots = [("pine", -6.0, 7.2, 4.6), ("oak", -7.8, 5.4, 3.8), ("pine", 6.2, 7.4, 4.9), ("oak", 8.0, 5.0, 3.9),
             ("pine", -10.6, 3.6, 4.2), ("oak", 11.0, 3.6, 4.0), ("blossom", -8.4, -4.4, 3.2), ("oak", 0.8, 9.0, 4.4), ("pine", -2.6, 9.4, 5.0)]
    for n, (kind, x, y, h) in enumerate(spots):
        z = ISLAND_Z
        if kind == "pine":
            limb("pine%d_trunk" % n, (x, y, z - 0.2), (x, y, z + h * 0.35), 0.1 * h / 4, 0.07 * h / 4, M("Bark"), seg=6)
            for k in range(4):
                t = k / 3
                bm = bmesh.new()
                bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=12, radius1=h * (0.3 - 0.2 * t), radius2=0.0, depth=h * 0.36)
                for v in bm.verts:
                    if v.co.z < 0:
                        v.co.x *= random.uniform(0.85, 1.15); v.co.y *= random.uniform(0.85, 1.15); v.co.z -= random.uniform(0.0, 0.12) * h / 4
                o = make("pine%d_c%d" % (n, k), bm); o.location = (x, y, z + h * (0.22 + 0.19 * k) + h * 0.18); o.rotation_euler = (0, 0, random.uniform(0, 6.28))
                finish(o, M("Pine"), smooth=True)
        else:
            limb("tree%d_trunk" % n, (x, y, z - 0.2), (x + random.uniform(-0.2, 0.2), y + random.uniform(-0.2, 0.2), z + h * 0.55), 0.14 * h / 4, 0.08 * h / 4, M("Bark"), seg=7)
            cz = z + h * 0.68; rad = h * 0.26
            for k in range(random.randint(5, 7)):
                a = random.uniform(0, 6.28); d = random.uniform(0.2, 0.75) * rad
                s_ = rad * random.uniform(0.55, 0.8)
                bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
                ph = [random.uniform(0, 6.28) for _ in range(3)]
                for v in bm.verts:
                    bump = 1.0 + 0.09 * math.sin(3.0 * v.co.x + ph[0]) * math.cos(2.6 * v.co.y + ph[1]) + 0.06 * math.sin(4.2 * v.co.z + ph[2])
                    v.co = Vector((v.co.x * s_ * bump, v.co.y * s_ * bump, v.co.z * s_ * 0.82 * bump))
                o = make("tree%d_b%d" % (n, k), bm)
                o.location = (x + math.cos(a) * d, y + math.sin(a) * d, cz + random.uniform(-0.35, 0.45) * rad)
                finish(o, M("Blossom" if kind == "blossom" else "Oak"), smooth=True)


def islets():
    """Four small floating islets around the island (the game bobs them): a rock cone with a grass cap, one with a tree, one with crystals."""
    spots = [(-16.0, 7.0, 2.5, 1.5), (16.5, 8.0, 3.2, 1.8), (-14.5, -7.5, -3.0, 1.1), (15.0, -6.0, -1.8, 1.3)]
    for k, (x, y, z, s) in enumerate(spots):
        start = len(parts)
        limb("islet%d_rock" % k, (x, y, z - 2.6 * s), (x, y, z), 0.15 * s, 1.3 * s, M("Rock"), seg=10, displace=None)
        limb("islet%d_cap" % k, (x, y, z), (x, y, z + 0.18 * s), 1.36 * s, 1.25 * s, M("Grass"), seg=12)
        if k == 1:
            limb("islet%d_trunk" % k, (x, y, z), (x, y, z + 1.6 * s), 0.1 * s, 0.07 * s, M("Bark"), seg=6)
            for j in range(4):
                sphere("islet%d_leaf%d" % (k, j), (x + random.uniform(-0.3, 0.3) * s, y + random.uniform(-0.3, 0.3) * s, z + 1.8 * s + random.uniform(-0.2, 0.3) * s),
                       (0.55 * s, 0.55 * s, 0.45 * s), M("Blossom"), seg=10, rings=6)
        elif k == 2:
            for j in range(3):
                sphere("islet%d_cry%d" % (k, j), (x + (j - 1) * 0.35 * s, y, z + 0.4 * s), (0.12 * s, 0.12 * s, 0.4 * s), M("Crystal"), rot=(0, (j - 1) * 18, 0), seg=6, rings=3)
        group("Islet%d" % (k + 1), start)


def clouds():
    """Soft cloud banks under the island."""
    for k in range(9):
        a = k / 9 * 2 * math.pi + random.uniform(-0.2, 0.2)
        d = random.uniform(14, 26)
        cx, cy, cz = math.cos(a) * d, math.sin(a) * d, random.uniform(-15, -11)
        for j in range(5):
            sphere("cloud%d_%d" % (k, j), (cx + random.uniform(-3, 3), cy + random.uniform(-2, 2), cz + random.uniform(-0.6, 0.6)),
                   (random.uniform(2.2, 3.6), random.uniform(1.8, 2.8), random.uniform(1.0, 1.6)), M("Cloud"), seg=20, rings=12, low=(20, 12))


# ------------------------------------------------------------------------------------------------------------------------------ grouping, UVs, export
GROUPS = {}


def group(name, start):
    """Parts made since `start` become one named piece (joined at export), kept out of the material batches."""
    GROUPS[name] = [o.name for o in parts[start:]]


def box_uvs(obj, tile_m):
    """World-planar UVs by each face's dominant axis, `tile_m` metres per texture repeat (Roblox wraps UVs, so one 1024 px tile repeats crisply)."""
    me = obj.data
    if not me.uv_layers: me.uv_layers.new(name="UVMap")
    uv = me.uv_layers.active.data
    mw = obj.matrix_world
    for poly in me.polygons:
        n = (mw.to_3x3() @ poly.normal)
        ax = max(range(3), key=lambda i: abs(n[i]))
        for li in poly.loop_indices:
            p = mw @ me.vertices[me.loops[li].vertex_index].co
            u, v = ((p.y, p.z) if ax == 0 else (p.x, p.z) if ax == 1 else (p.x, p.y))
            uv[li].uv = (u / tile_m, v / tile_m)


def join(names, new_name):
    bpy.ops.object.select_all(action="DESELECT")
    objs = [bpy.data.objects[n] for n in names if n in bpy.data.objects]
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.active_object; o.name = new_name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return o


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def split(o):
    """Cuts a mesh into pieces under TRI_LIMIT by halving along its longest horizontal axis (faces by centre)."""
    if tris(o) <= TRI_LIMIT:
        return [o]
    bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
    ax = 0 if (max(v.x for v in bb) - min(v.x for v in bb)) >= (max(v.y for v in bb) - min(v.y for v in bb)) else 1
    centres = sorted(p.center[ax] for p in o.data.polygons)
    mid = centres[len(centres) // 2]
    a = o.copy(); a.data = o.data.copy(); bpy.context.collection.objects.link(a)
    for obj, keep in ((o, lambda c: c[ax] < mid), (a, lambda c: c[ax] >= mid)):
        bm = bmesh.new(); bm.from_mesh(obj.data)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if not keep(f.calc_center_median())], context="FACES")
        bm.to_mesh(obj.data); bm.free()
    a.name = o.name + "b"; o.name = o.name + "a"
    return split(o) + split(a)


def export():
    named = set(n for ns in GROUPS.values() for n in ns)
    by_role = {}
    for o in list(parts):
        if o.name not in bpy.data.objects or o.name in named or o.get("keep"): continue
        role = o.data.materials[0].name if o.data.materials else "Stone"
        by_role.setdefault(role, []).append(o.name)
    final = []
    for role, names in by_role.items():
        o = join(names, role)
        tile, tile_m, _ = ROLES[role]
        if tile and tile_m: box_uvs(o, tile_m)
        final += split(o)
    for gname, names in GROUPS.items():
        o = join(names, gname)
        mats = [m.name for m in o.data.materials]
        for role in set(mats):
            t, tm, _ = ROLES[role]
            if t and tm: box_uvs(o, tm)
        final.append(o)
    final.append(bpy.data.objects["Floor"])
    # metres -> studs, names say the role (the game reads them)
    for i, o in enumerate(final):
        o.scale = (STUDS, STUDS, STUDS)
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
        bpy.ops.object.transform_apply(scale=True)
        if o.name not in GROUPS and o.name != "Floor":
            o.name = "%s_%02d" % (o.data.materials[0].name, i)
        o.data.name = o.name
    total = 0
    for o in final:
        t = tris(o); total += t
        print("%-14s %6d tris  %s" % (o.name, t, "OVER" if t > 20000 else ""))
    print("total %d triangles in %d meshes" % (total, len(final)))
    bpy.ops.object.select_all(action="DESELECT")
    for o in final: o.select_set(True)
    out = os.path.join(MODELS, "Arena.glb")
    os.makedirs(MODELS, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True, export_apply=True, export_materials="EXPORT",
                              export_image_format="AUTO", export_cameras=False, export_lights=False)
    print("exported", out, os.path.getsize(out) // 1024, "KB")
    return final


def preview(final):
    if not PREVIEW: return
    os.makedirs(PREVIEW, exist_ok=True)
    stage()
    w = scene.world.node_tree.nodes["Background"]; w.inputs[0].default_value = (*lin((0.72, 0.8, 0.92)), 1); w.inputs[1].default_value = 1.0
    scene.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "CYCLES"
    S = STUDS
    # the game's camera (Client/Camera: pitch 54 degrees, vertical FOV 30, position from its solver at 16:9)
    cam = bpy.data.cameras.new("game"); cam.sensor_fit = "VERTICAL"; cam.sensor_height = 24.0; cam.lens = 12.0 / math.tan(math.radians(15))
    co = bpy.data.objects.new("game", cam); scene.collection.objects.link(co); scene.camera = co
    co.location = (0, -76.28, 88.56)
    co.rotation_euler = (Vector((0, -11.93, 0)) - Vector(co.location)).to_track_quat("-Z", "Y").to_euler()
    scene.render.resolution_x, scene.render.resolution_y = 1600, 900
    scene.render.filepath = os.path.join(PREVIEW, "arena_game.png"); scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True)
    render(os.path.join(PREVIEW, "arena_wide.png"), (14 * S, -24 * S, 18 * S), (0, 0, -2 * S), size=(1600, 900), samples=32, lens=32)
    render(os.path.join(PREVIEW, "arena_top.png"), (0, -0.01, 40 * S), (0, 0, 0), size=(1200, 1200), samples=24, lens=30)


platform()
island()
sun_shrine()
moon_gate()
trees()
islets()
clouds()
preview(export())
