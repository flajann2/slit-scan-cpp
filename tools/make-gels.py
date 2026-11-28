#!/usr/bin/env python3
"""
make-gels.py -- render gels for Slit Scan, procedurally, in Blender.

    blender --background --python tools/make-gels.py -- --count 12 --out gel_images

or, with the bpy module installed, just:

    python3 tools/make-gels.py --count 12 --out gel_images

WHY THESE LOOK THE WAY THEY DO
------------------------------
A vertical slit scan sweeps a vertical slit left to right across the gel
and stacks the slivers. So the two axes of a gel are not alike:

  * DOWN the gel (along the slit) becomes the structure of the tunnel
    wall -- every bump along the slit is a line streaming outwards.
    Fine detail here gives many fine rays. This axis wants high
    frequency.

  * ACROSS the gel (the sweep) is time. A smooth gradient across is a
    slow change of colour over seconds; a hard edge is a flash. This
    axis wants low frequency, and deliberate shape.

So a gel for slit scan is a time-by-space score, not a picture, and the
textures below are all anisotropic: scaled hard in Y, gently in X.
For a horizontal slit scan the two swap, which --rotate does.

It also explains why an ordinary stock abstract makes a poor gel. Those
are composed to look good flat, which means isotropic, which is exactly
the wrong thing here.

THE STYLES
----------
Two families. The dense ones fill the frame, so the scan comes out as a
field of colour. The sparse ones are black nearly everywhere with a few
bright features, so each feature becomes one ray you can follow -- which
is what Trumbull was really shooting, backlit artwork on black.

  dense
    streaks   filaments along the slit; the classic tunnel of rays
    bands     hard regular bands; crisp and strobing, the most dramatic
    cells     Voronoi squashed across the sweep; ribbons that open and close
    score     a slow sweep of colour with a fine ripple riding on it

  sparse, and glowing
    lines     straight lines, each its own colour, breathing over the sweep
    wander    the same lines displaced by noise, so the tunnel writhes
    hatch     two sets of lines crossing at a shallow angle, beating
    curves    contours of sin(ax) + sin(by) + sin(c(x+y)), lit at zero
    stars     points that flash as the slit crosses them
    nebula    cloud that swells and fades, pricked with stars

The sparse styles build a mask that is zero nearly everywhere and
multiply a colour by it, letting the result go above 1. The core of a
line then burns to white while its falloff keeps the colour, which is
what reads as a light source rather than a coloured stripe. That is
_tint, and each style's last argument is how hot it runs.

DENSITY
-------
--density scales how crowded the sparse styles are, and narrows the glow
to match so the lines stay in proportion instead of merely multiplying.
These are different characters, not the same one more or less often:

    --density 0.5   a few bold sweeping arcs
    --density 1     the default
    --density 2     a fine lattice

Past about 1.5 the lines grow thinner than the slit, which undersamples
them and breaks them into dashes. Sparkle or aliasing, depending on what
you wanted; narrow the slit in Settings if you want them solid.

The density is in the file name, as hundredths, so a batch rendered at
several of them stays sorted and can be told apart afterwards:

    gel-curves-ice-d050-002.jpg      rendered at --density 0.5
    gel-curves-ice-d200-002.jpg      the same seed at --density 2

SEEING THE RESULT
-----------------
A gel tells you little flat. tools/scan-preview.py sweeps, stacks and
mirrors one the way the scanner does, which is quick enough to judge a
batch without opening Slit Scan:

    python3 tools/scan-preview.py gels_out/gel-curves-ice-002.jpg -o out.jpg

Every style takes a seed, so --count renders that many variations, and
--palettes picks the colours. Renders are under a second each.
"""

import argparse
import os
import sys

import bpy


# --------------------------------------------------------------- scene ----

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup(width, height, samples=1):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'JPEG'
    scene.render.image_settings.quality = 95
    scene.render.film_transparent = False
    scene.view_settings.view_transform = 'Standard'  # colours as authored

    bpy.ops.mesh.primitive_plane_add(size=2, location=(0, 0, 0))
    plane = bpy.context.active_object
    plane.scale = (1.0, height / width, 1.0)

    cam_data = bpy.data.cameras.new('cam')
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 2.0
    cam = bpy.data.objects.new('cam', cam_data)
    cam.location = (0, 0, 4)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam
    return plane


def material(plane):
    mat = bpy.data.materials.new('gel')
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    plane.data.materials.clear()
    plane.data.materials.append(mat)
    return nt


def emit(nt, colour_socket):
    """Wire a colour into an emission output. No lights, no shading."""
    em = nt.nodes.new('ShaderNodeEmission')
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    nt.links.new(colour_socket, em.inputs['Color'])
    nt.links.new(em.outputs['Emission'], out.inputs['Surface'])


def coords(nt, sx, sy, rotate):
    """UV coordinates, scaled anisotropically. sx is across the sweep."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    if rotate:
        sx, sy = sy, sx
    mp.inputs['Scale'].default_value = (sx, sy, 1.0)
    nt.links.new(tc.outputs['UV'], mp.inputs['Vector'])
    return mp.outputs['Vector']


def ramp(nt, stops):
    """A ColorRamp from a list of (position, (r, g, b)) stops."""
    cr = nt.nodes.new('ShaderNodeValToRGB')
    el = cr.color_ramp.elements
    while len(el) > 1:
        el.remove(el[-1])
    el[0].position, el[0].color = stops[0][0], (*stops[0][1], 1.0)
    for pos, rgb in stops[1:]:
        e = el.new(pos)
        e.color = (*rgb, 1.0)
    return cr


# -------------------------------------------------------------- palettes --

PALETTES = {
    'stargate':  [(0.00, (0.00, 0.00, 0.02)), (0.35, (0.80, 0.05, 0.45)),
                  (0.62, (0.10, 0.35, 1.00)), (0.85, (0.05, 0.95, 0.85)),
                  (1.00, (1.00, 1.00, 0.95))],
    'ember':     [(0.00, (0.01, 0.00, 0.00)), (0.40, (0.70, 0.10, 0.00)),
                  (0.72, (1.00, 0.55, 0.05)), (1.00, (1.00, 0.97, 0.80))],
    'ice':       [(0.00, (0.00, 0.01, 0.05)), (0.45, (0.00, 0.35, 0.65)),
                  (0.78, (0.35, 0.85, 1.00)), (1.00, (0.95, 1.00, 1.00))],
    'spectrum':  [(0.00, (0.65, 0.00, 0.75)), (0.25, (0.00, 0.20, 0.95)),
                  (0.50, (0.00, 0.90, 0.45)), (0.75, (1.00, 0.85, 0.00)),
                  (1.00, (1.00, 0.10, 0.10))],
    'mono':      [(0.00, (0.00, 0.00, 0.00)), (0.50, (0.35, 0.35, 0.38)),
                  (1.00, (1.00, 1.00, 1.00))],
}


# --------------------------------------------------------------- styles ---
# Each returns the socket carrying the final colour.

def style_streaks(nt, seed, palette, rotate, density):
    """Filaments running along the slit: the classic tunnel of rays."""
    vec = coords(nt, 1.5, 42.0, rotate)
    tex = nt.nodes.new('ShaderNodeTexNoise')
    tex.noise_dimensions = '4D'
    tex.inputs['Scale'].default_value = 1.0
    tex.inputs['Detail'].default_value = 8.0
    tex.inputs['Roughness'].default_value = 0.62
    tex.inputs['W'].default_value = seed * 7.3
    nt.links.new(vec, tex.inputs['Vector'])
    cr = ramp(nt, PALETTES[palette])
    nt.links.new(tex.outputs['Fac'], cr.inputs['Fac'])
    return cr.outputs['Color']


def style_bands(nt, seed, palette, rotate, density):
    """Hard bands along the slit: crisp, regular rays, strong strobing."""
    vec = coords(nt, 1.0, 1.0, rotate)
    tex = nt.nodes.new('ShaderNodeTexWave')
    tex.wave_type = 'BANDS'
    tex.bands_direction = 'Y' if not rotate else 'X'
    tex.wave_profile = 'SIN'
    tex.inputs['Scale'].default_value = 1.0
    tex.inputs['Distortion'].default_value = 6.0 + (seed % 5)
    tex.inputs['Detail'].default_value = 4.0
    tex.inputs['Detail Scale'].default_value = 1.4
    nt.links.new(vec, tex.inputs['Vector'])

    # Nudge the pattern per seed so the variations differ.
    mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Location'].default_value = (seed * 3.1, seed * 1.7, 0.0)
    mp.inputs['Scale'].default_value = (2.0, 26.0, 1.0) if not rotate \
        else (26.0, 2.0, 1.0)
    tc = nt.nodes.new('ShaderNodeTexCoord')
    nt.links.new(tc.outputs['UV'], mp.inputs['Vector'])
    nt.links.new(mp.outputs['Vector'], tex.inputs['Vector'])

    cr = ramp(nt, PALETTES[palette])
    nt.links.new(tex.outputs['Fac'], cr.inputs['Fac'])
    return cr.outputs['Color']


def style_cells(nt, seed, palette, rotate, density):
    """Voronoi squashed across the sweep: ribbons that widen and close."""
    vec = coords(nt, 2.5, 30.0, rotate)
    tex = nt.nodes.new('ShaderNodeTexVoronoi')
    tex.voronoi_dimensions = '4D'
    tex.feature = 'F1'
    tex.distance = 'EUCLIDEAN'
    tex.inputs['Scale'].default_value = 1.0
    tex.inputs['Randomness'].default_value = 0.95
    tex.inputs['W'].default_value = seed * 4.1
    nt.links.new(vec, tex.inputs['Vector'])
    cr = ramp(nt, PALETTES[palette])
    nt.links.new(tex.outputs['Distance'], cr.inputs['Fac'])
    return cr.outputs['Color']


def style_score(nt, seed, palette, rotate, density):
    """A slow sweep of colour, with a fine ripple riding on it: the
    colour of the tunnel changes over time while the rays stay fine."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['UV'], sep.inputs['Vector'])
    slow = sep.outputs['X' if not rotate else 'Y']   # the time axis

    fine_vec = coords(nt, 0.6, 70.0, rotate)
    fine = nt.nodes.new('ShaderNodeTexNoise')
    fine.noise_dimensions = '4D'
    fine.inputs['Scale'].default_value = 1.0
    fine.inputs['Detail'].default_value = 6.0
    fine.inputs['W'].default_value = seed * 2.9
    nt.links.new(fine_vec, fine.inputs['Vector'])

    # Push the fine detail through a contrast curve first, or the slow
    # gradient swamps it and the scan comes out as a flat wash.
    sharp = nt.nodes.new('ShaderNodeMapRange')
    sharp.inputs['From Min'].default_value = 0.38
    sharp.inputs['From Max'].default_value = 0.62
    sharp.clamp = True
    nt.links.new(fine.outputs['Fac'], sharp.inputs['Value'])

    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'FLOAT'
    mix.inputs['Factor'].default_value = 0.68
    nt.links.new(slow, mix.inputs[2])
    nt.links.new(sharp.outputs['Result'], mix.inputs[3])

    cr = ramp(nt, PALETTES[palette])
    nt.links.new(mix.outputs[0], cr.inputs['Fac'])
    return cr.outputs['Color']


# ------------------------------------------------- sparse: light on black --
#
# The dense styles above fill the frame, so the scan comes out as a wash
# of colour. The sparse ones below are black nearly everywhere with a
# few bright features, which is what Trumbull was actually shooting:
# backlit artwork, mostly dark. Each bright feature becomes one ray you
# can follow, instead of a field of them.
#
# These build a MASK (0 nearly everywhere, 1 on the bright bits) and
# multiply a colour by it, rather than running a mask through a ramp.
# A mask over 1 blows the core of a line to white and leaves the colour
# in its falloff, which is how a glowing thing looks.

def _math(nt, op, a=None, b=None, sa=None, sb=None, clamp=False):
    m = nt.nodes.new('ShaderNodeMath')
    m.operation = op
    m.use_clamp = clamp
    if sa is not None:
        nt.links.new(sa, m.inputs[0])
    elif a is not None:
        m.inputs[0].default_value = a
    if sb is not None:
        nt.links.new(sb, m.inputs[1])
    elif b is not None:
        m.inputs[1].default_value = b
    return m.outputs['Value']


def _range(nt, src, fmin, fmax, tmin, tmax):
    r = nt.nodes.new('ShaderNodeMapRange')
    r.clamp = True
    nt.links.new(src, r.inputs['Value'])
    r.inputs['From Min'].default_value = fmin
    r.inputs['From Max'].default_value = fmax
    r.inputs['To Min'].default_value = tmin
    r.inputs['To Max'].default_value = tmax
    return r.outputs['Result']


def _xy(nt):
    tc = nt.nodes.new('ShaderNodeTexCoord')
    s = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['UV'], s.inputs['Vector'])
    return s.outputs['X'], s.outputs['Y'], tc


def _combine(nt, x=None, y=None, z=None):
    c = nt.nodes.new('ShaderNodeCombineXYZ')
    for name, src in (('X', x), ('Y', y), ('Z', z)):
        if src is None:
            continue
        if hasattr(src, 'is_output'):
            nt.links.new(src, c.inputs[name])
        else:
            c.inputs[name].default_value = src
    return c.outputs['Vector']


def _tint(nt, mask, colour, strength=1.0):
    """colour * mask, with the core allowed over 1 so it burns white."""
    hot = _math(nt, 'MULTIPLY', sa=mask, b=strength)
    mul = nt.nodes.new('ShaderNodeVectorMath')
    mul.operation = 'MULTIPLY'
    nt.links.new(colour, mul.inputs[0])
    nt.links.new(_combine(nt, hot, hot, hot), mul.inputs[1])
    return mul.outputs['Vector']


def _lines_mask(nt, y_socket, count, thickness, falloff):
    """Thin bright lines at regular spacing along whatever y you give."""
    yy = _math(nt, 'MULTIPLY', sa=y_socket, b=count)
    f = _math(nt, 'FRACT', sa=yy)
    d = _math(nt, 'ABSOLUTE', sa=_math(nt, 'SUBTRACT', sa=f, b=0.5))
    g = _range(nt, d, 0.0, thickness, 1.0, 0.0)
    return _math(nt, 'POWER', sa=g, b=falloff)


def _stars_mask(nt, vec, radius, falloff):
    v = nt.nodes.new('ShaderNodeTexVoronoi')
    v.voronoi_dimensions = '3D'
    v.feature = 'F1'
    v.inputs['Scale'].default_value = 1.0
    v.inputs['Randomness'].default_value = 1.0
    nt.links.new(vec, v.inputs['Vector'])
    g = _range(nt, v.outputs['Distance'], 0.0, radius, 1.0, 0.0)
    return _math(nt, 'POWER', sa=g, b=falloff), v


def style_lines(nt, seed, palette, rotate, density):
    """Straight glowing lines on black: rays that hold for the whole
    sweep, each its own colour."""
    x, y, _ = _xy(nt)
    along, across = (y, x) if not rotate else (x, y)
    shifted = _math(nt, 'ADD', sa=along, b=seed * 0.137)
    mask = _lines_mask(nt, shifted, 34.0 * density, 0.055 / density, 2.2)

    # A line's colour comes from where it sits, so no two neighbours match.
    cr = ramp(nt, PALETTES[palette])
    nt.links.new(_math(nt, 'FRACT',
                       sa=_math(nt, 'MULTIPLY', sa=shifted, b=3.7)),
                 cr.inputs['Fac'])

    # A slow swell across the sweep, so the rays breathe over time.
    swell = _range(nt, across, 0.0, 1.0, 0.55, 1.6)
    return _tint(nt, _math(nt, 'MULTIPLY', sa=mask, sb=swell), cr.outputs['Color'], 2.4)


def style_wander(nt, seed, palette, rotate, density):
    """Curved glowing lines: the same rays, but drifting up and down as
    the sweep goes on, so the tunnel writhes."""
    x, y, _ = _xy(nt)
    along, across = (y, x) if not rotate else (x, y)

    # Displace each line by a noise that varies slowly across the sweep
    # and quickly along it, so neighbouring lines wander apart.
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.noise_dimensions = '3D'
    n.inputs['Scale'].default_value = 1.0
    n.inputs['Detail'].default_value = 2.0
    nt.links.new(_combine(nt,
                          _math(nt, 'MULTIPLY', sa=across, b=2.6),
                          _math(nt, 'MULTIPLY', sa=along, b=9.0),
                          seed * 3.3),
                 n.inputs['Vector'])
    disp = _math(nt, 'MULTIPLY',
                 sa=_math(nt, 'SUBTRACT', sa=n.outputs['Fac'], b=0.5), b=0.22)
    bent = _math(nt, 'ADD', sa=along, sb=disp)

    mask = _lines_mask(nt, bent, 28.0 * density, 0.07 / density, 2.0)
    cr = ramp(nt, PALETTES[palette])
    nt.links.new(_math(nt, 'FRACT',
                       sa=_math(nt, 'MULTIPLY', sa=bent, b=2.9)),
                 cr.inputs['Fac'])
    return _tint(nt, mask, cr.outputs['Color'], 2.6)


def style_stars(nt, seed, palette, rotate, density):
    """A starfield: points that flash as the slit crosses them, with a
    few larger ones that flare."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    # Round stars, not ellipses: the gel is wider than it is tall.
    mp.inputs['Scale'].default_value = (46.0 * density, 26.0 * density, 1.0)
    mp.inputs['Location'].default_value = (seed * 5.0, seed * 2.0, 0.0)
    nt.links.new(tc.outputs['UV'], mp.inputs['Vector'])

    small, v1 = _stars_mask(nt, mp.outputs['Vector'], 0.30, 3.4)

    mp2 = nt.nodes.new('ShaderNodeMapping')
    mp2.inputs['Scale'].default_value = (13.0 * density, 7.0 * density, 1.0)
    mp2.inputs['Location'].default_value = (seed * 1.7, seed * 4.4, 0.0)
    nt.links.new(tc.outputs['UV'], mp2.inputs['Vector'])
    big, v2 = _stars_mask(nt, mp2.outputs['Vector'], 0.22, 2.0)

    mask = _math(nt, 'ADD',
                 sa=_math(nt, 'MULTIPLY', sa=small, b=0.8),
                 sb=_math(nt, 'MULTIPLY', sa=big, b=1.5))

    # Star colour from the cell, so they are not all the same white.
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(v1.outputs['Color'], sep.inputs['Vector'])
    cr = ramp(nt, [(0.00, (0.45, 0.60, 1.00)), (0.45, (1.00, 1.00, 1.00)),
                   (0.75, (1.00, 0.85, 0.55)), (1.00, (1.00, 0.55, 0.30))])
    nt.links.new(sep.outputs['X'], cr.inputs['Fac'])
    return _tint(nt, mask, cr.outputs['Color'], 2.2)


def style_nebula(nt, seed, palette, rotate, density):
    """Cloud with stars through it: soft colour that swells and fades
    over the sweep, pricked with flashes."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    sx, sy = (2.2, 9.0) if not rotate else (9.0, 2.2)
    mp.inputs['Scale'].default_value = (sx, sy, 1.0)
    mp.inputs['Location'].default_value = (seed * 2.3, seed * 1.1, 0.0)
    nt.links.new(tc.outputs['UV'], mp.inputs['Vector'])

    n = nt.nodes.new('ShaderNodeTexNoise')
    n.noise_dimensions = '3D'
    n.inputs['Scale'].default_value = 1.0
    n.inputs['Detail'].default_value = 9.0
    n.inputs['Roughness'].default_value = 0.55
    nt.links.new(mp.outputs['Vector'], n.inputs['Vector'])

    # Raise it to a power so most of the frame stays black and only the
    # denser knots light up.
    cloud = _math(nt, 'POWER', sa=_range(nt, n.outputs['Fac'], 0.42, 0.95, 0.0, 1.0), b=2.6)

    # Colour from a second, much broader noise, so the cloud has regions
    # of its own rather than taking its colour from its own density and
    # coming out an even grey. Kept off the darkest end of the ramp.
    mpc = nt.nodes.new('ShaderNodeMapping')
    mpc.inputs['Scale'].default_value = (1.3, 2.6, 1.0)
    mpc.inputs['Location'].default_value = (seed * 1.9, seed * 0.7, 0.0)
    nt.links.new(tc.outputs['UV'], mpc.inputs['Vector'])
    nc = nt.nodes.new('ShaderNodeTexNoise')
    nc.noise_dimensions = '3D'
    nc.inputs['Scale'].default_value = 1.0
    nc.inputs['Detail'].default_value = 2.0
    nt.links.new(mpc.outputs['Vector'], nc.inputs['Vector'])

    cr = ramp(nt, PALETTES[palette])
    nt.links.new(_range(nt, nc.outputs['Fac'], 0.3, 0.7, 0.35, 1.0),
                 cr.inputs['Fac'])
    neb = _tint(nt, cloud, cr.outputs['Color'], 2.6)

    mp2 = nt.nodes.new('ShaderNodeMapping')
    mp2.inputs['Scale'].default_value = (52.0 * density, 30.0 * density, 1.0)
    mp2.inputs['Location'].default_value = (seed * 7.1, seed * 3.9, 0.0)
    nt.links.new(tc.outputs['UV'], mp2.inputs['Vector'])
    stars, _v = _stars_mask(nt, mp2.outputs['Vector'], 0.26, 3.6)
    white = nt.nodes.new('ShaderNodeRGB')
    white.outputs['Color'].default_value = (1.0, 0.96, 0.88, 1.0)
    pts = _tint(nt, stars, white.outputs['Color'], 2.0)

    add = nt.nodes.new('ShaderNodeVectorMath')
    add.operation = 'ADD'
    nt.links.new(neb, add.inputs[0])
    nt.links.new(pts, add.inputs[1])
    return add.outputs['Vector']


def _tilted_y(nt, tc, angle):
    """The y of the gel after turning it about its middle."""
    off = nt.nodes.new('ShaderNodeVectorMath')
    off.operation = 'SUBTRACT'
    nt.links.new(tc.outputs['UV'], off.inputs[0])
    off.inputs[1].default_value = (0.5, 0.5, 0.0)
    mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Rotation'].default_value = (0.0, 0.0, angle)
    nt.links.new(off.outputs['Vector'], mp.inputs['Vector'])
    s = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(mp.outputs['Vector'], s.inputs['Vector'])
    return s.outputs['Y'], s.outputs['X']


def style_hatch(nt, seed, palette, rotate, density):
    """Two sets of glowing lines crossing at a shallow angle. Where they
    cross they beat against each other, and the scan turns that beat
    into a lattice that opens and closes as the sweep goes on."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    ang = 0.16 + (seed % 5) * 0.035
    if rotate:
        ang += 1.5707963

    ya, _ = _tilted_y(nt, tc, ang)
    yb, _ = _tilted_y(nt, tc, -ang)
    count = 30.0 * density
    # Slightly different spacing on the two sets, or they beat too
    # regularly and the lattice looks like graph paper.
    m1 = _lines_mask(nt, ya, count, 0.06 / density, 2.0)
    m2 = _lines_mask(nt, yb, count * 0.83, 0.06 / density, 2.0)
    mask = _math(nt, 'MAXIMUM', sa=m1, sb=m2)

    _x, y, _tc2 = _xy(nt)
    cr = ramp(nt, PALETTES[palette])
    nt.links.new(_math(nt, 'FRACT', sa=_math(nt, 'MULTIPLY', sa=y, b=2.3)),
                 cr.inputs['Fac'])
    return _tint(nt, mask, cr.outputs['Color'], 2.3)


def style_curves(nt, seed, palette, rotate, density):
    """Glowing contours of a sum of sines: sin(ax) + sin(by) + sin(c(x+y)),
    lit where it crosses zero. Long winding curves, never quite
    repeating, with far more going on than a noise field."""
    x, y, _tc = _xy(nt)
    along, across = (y, x) if not rotate else (x, y)
    tau = 6.283185307179586

    a = 2.0 + (seed % 4)                 # slow, across the sweep
    b = (9.0 + (seed % 3) * 2.0) * density   # fast, along the slit
    c = 3.0 + (seed % 5)                 # the diagonal that bends them

    def wave(src, freq, phase):
        return _math(nt, 'SINE',
                     sa=_math(nt, 'ADD',
                              sa=_math(nt, 'MULTIPLY', sa=src, b=freq * tau),
                              b=phase))

    diag = _math(nt, 'ADD', sa=across, sb=along)
    g = _math(nt, 'ADD',
              sa=_math(nt, 'ADD', sa=wave(across, a, seed * 0.7),
                       sb=wave(along, b, seed * 1.3)),
              sb=_math(nt, 'MULTIPLY', sa=wave(diag, c, seed * 2.1), b=0.6))

    d = _math(nt, 'ABSOLUTE', sa=g)
    mask = _math(nt, 'POWER',
                 sa=_range(nt, d, 0.0, 0.30 / density, 1.0, 0.0), b=2.0)

    cr = ramp(nt, PALETTES[palette])
    nt.links.new(_math(nt, 'FRACT',
                       sa=_math(nt, 'MULTIPLY', sa=along, b=1.9)),
                 cr.inputs['Fac'])
    return _tint(nt, mask, cr.outputs['Color'], 2.5)


STYLES = {
    'streaks': style_streaks,
    'bands':   style_bands,
    'cells':   style_cells,
    'score':   style_score,
    'lines':   style_lines,
    'wander':  style_wander,
    'stars':   style_stars,
    'nebula':  style_nebula,
    'hatch':   style_hatch,
    'curves':  style_curves,
}


# ----------------------------------------------------------------- main ---

def main(argv):
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--out', default='gels_out', help='where to write them')
    p.add_argument('--count', type=int, default=8, help='per style')
    p.add_argument('--width', type=int, default=2048)
    p.add_argument('--height', type=int, default=1152)
    p.add_argument('--styles', default=','.join(STYLES),
                   help='comma separated: ' + ', '.join(STYLES))
    p.add_argument('--palettes', default=','.join(PALETTES),
                   help='comma separated: ' + ', '.join(PALETTES))
    p.add_argument('--density', type=float, default=1.0,
                   help='how crowded the sparse styles are: 0.5 is airy, '
                        '2 is a thicket (default 1)')
    p.add_argument('--rotate', action='store_true',
                   help='for horizontal slit scans: swap the two axes')
    p.add_argument('--seed', type=int, default=1, help='first seed')
    args = p.parse_args(argv)

    os.makedirs(args.out, exist_ok=True)
    styles = [s.strip() for s in args.styles.split(',') if s.strip()]
    palettes = [s.strip() for s in args.palettes.split(',') if s.strip()]
    for s in styles:
        if s not in STYLES:
            sys.exit(f'make-gels: unknown style {s}')
    for q in palettes:
        if q not in PALETTES:
            sys.exit(f'make-gels: unknown palette {q}')

    made = 0
    for style in styles:
        for i in range(args.count):
            seed = args.seed + i
            palette = palettes[i % len(palettes)]
            clear()
            plane = setup(args.width, args.height)
            nt = material(plane)
            emit(nt, STYLES[style](nt, seed, palette, args.rotate, args.density))
            # Density goes in as hundredths, so that it sorts and holds
            # no dot of its own: d050, d100, d200.
            tag = f'd{round(args.density * 100):03d}'
            name = f'gel-{style}-{palette}-{tag}-{seed:03d}.jpg'
            bpy.context.scene.render.filepath = os.path.join(args.out, name)
            bpy.ops.render.render(write_still=True)
            made += 1
            print(f'  {name}')
    print(f'{made} gels in {args.out}/')


if __name__ == '__main__':
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
    main(argv)
