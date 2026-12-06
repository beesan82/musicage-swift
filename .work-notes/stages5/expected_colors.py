"""Expected values for the Swift GlyphInk tests (BRIEF5).

A line-for-line copy of react-native-reanimated's interpolateColor on the
RGB path (node_modules/react-native-reanimated/src/interpolateColor.ts,
read in the Expo repo): each channel to linear space with gamma 2.2,
interpolate with CLAMP, back with Math.round(pow(x, 1/2.2) * 255).
Run: python3 -I expected_colors.py
"""
import math

GAMMA = 2.2


def parse(h):
    h = h.lstrip('#')
    return [int(h[i:i + 2], 16) for i in (0, 2, 4)]


def js_round(x):
    return math.floor(x + 0.5)


def interp(t, a, b):
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    out = []
    for ca, cb in zip(parse(a), parse(b)):
        la, lb = (ca / 255) ** GAMMA, (cb / 255) ** GAMMA
        v = la + (lb - la) * t
        out.append(js_round(v ** (1 / GAMMA) * 255))
    return '#' + ''.join('%02X' % v for v in out)


def srgb(t, a, b):
    out = [js_round(ca + (cb - ca) * t) for ca, cb in zip(parse(a), parse(b))]
    return '#' + ''.join('%02X' % v for v in out)


CASES = [
    ('surgeAccent(0.5) #FF0000->#FFFF00', interp(0.5, '#FF0000', '#FFFF00')),
    ('  old Swift sRGB mix, same', srgb(0.5, '#FF0000', '#FFFF00')),
    ('surgeInk(1) #EEEEEE->#FFFF00 @0.15', interp(0.15, '#EEEEEE', '#FFFF00')),
    ('surgeInk(single,1) #EEEEEE->#FF0000 @0.15', interp(0.15, '#EEEEEE', '#FF0000')),
    ('inkBody top #EEEEEE->#FFCC88 @0.12', interp(0.12, '#EEEEEE', '#FFCC88')),
    ('inkBody foot #EEEEEE->#101010 @0.1', interp(0.1, '#EEEEEE', '#101010')),
    ('accentBody top #FF0000->#FFFF00 @0.3', interp(0.3, '#FF0000', '#FFFF00')),
    ('contextInk #EEEEEE->#FFCC88 @0.3', interp(0.3, '#EEEEEE', '#FFCC88')),
    ('migrate 0.5 #F0F0F0->#FF8080', interp(0.5, '#F0F0F0', '#FF8080')),
    ('migrate 0.5 #D0D0D0->#FF0000', interp(0.5, '#D0D0D0', '#FF0000')),
    ('migrate 0.5 ink #EEEEEE->#FF0000', interp(0.5, '#EEEEEE', '#FF0000')),
    ('migrate 0.25 ink #EEEEEE->#FF0000', interp(0.25, '#EEEEEE', '#FF0000')),
    ('black->white 0.5', interp(0.5, '#000000', '#FFFFFF')),
    ('  old Swift sRGB mix, same', srgb(0.5, '#000000', '#FFFFFF')),
]

for name, value in CASES:
    print(name + ': ' + value)
