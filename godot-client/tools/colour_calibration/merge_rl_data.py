"""Insert the calibrated custom color data into data/actors/rl_head_wire_defaults.json
`colours` (skinTone, eyeLut, hairLut, beardLut, customSources), replacing earlier
copies of those keys. The palette is preserved unless fit_skin_eyes.py was
given --palette. That mode replaces the display dyes and their description
together with the matching custom color tables. Player codes are unchanged.

usage: python merge_rl_data.py <rl_hair_luts.json> <rl_skin_eye_luts.json> [--output FILE]
"""
import argparse, json
from pathlib import Path
from calib_lib import CLIENT

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('hair', type=Path)
parser.add_argument('skin_eye', type=Path)
parser.add_argument('--output', type=Path, help='Write a staged file for review')
args = parser.parse_args()
hair = json.loads(args.hair.read_text(encoding='utf-8'))
skin_eye = json.loads(args.skin_eye.read_text(encoding='utf-8'))
path = CLIENT / 'data/actors/rl_head_wire_defaults.json'
text = path.read_bytes().decode('utf-8')
lines = text.split('\n')
start = lines.index('\t"colours": {')
end = next(i for i in range(start + 1, len(lines)) if lines[i] == '\t},')
KEYS = ('"skinTone"', '"eyeLut"', '"hairLut"', '"beardLut"', '"customSources"')
body = [line for line in lines[start + 1:end] if not line.lstrip().startswith(KEYS)]
# The last kept line must end with a comma before the new keys.
if not body[-1].endswith(','):
    body[-1] = body[-1] + ','

sources = dict(sorted({**hair['sources'], **skin_eye['sources']}.items()))
skin = skin_eye['skinTone']
eyes = skin_eye['eyeLut']


def compact(value):
    return json.dumps(value, separators=(', ', ': '))


if 'palette' in skin_eye:
    replacements = {key: skin_eye['palette'][key] for key in ('hair', 'skin', 'beard', 'eyes')}
    replacements['about'] = (
        'Rendering values in sRGB for 10 skin tones, 20 hair colors and 12 irises per body. '
        'Beards use the male hair index. Measured in neutral light with Forward+ by '
        'tests/integration/rl_head_colour_calibration.gd. The hair references are Parted and '
        'Buns on the Classic head and rowan_shag and mira_bun at level 50 on the detailed head. '
        'Multiply the hair color by browFromHair for the eyebrows.')
    stored = json.loads(text)['colours']
    if not replacements.keys() <= stored.keys():
        parser.error('Palette entries missing from the destination file')
    # The old tables may wrap across lines. Rebuild the palette from its
    # fields so each value is replaced as a whole, preserving other keys.
    stored.update(replacements)
    body = ['\t\t"%s": %s,' % (key, compact(value)) for key, value in stored.items()
            if json.dumps(key) not in KEYS]

new = [
    '\t\t"skinTone": {"about": "PC/3 custom skin tone and undertone, revision 3, section 4.3. Multiply the final linear skin tone by the per-channel gain. Interpolate over position and undertone, in that order. Three linear-light corrections match the Medium cheeks. The six neutral stop gains come from the palette table.", '
    '"positions": %s, "undertones": %s, "female": %s, "male": %s},' % (
        compact(skin['positions']), compact(skin['undertones']), compact(skin['female']), compact(skin['male'])),
    '\t\t"eyeLut": {"about": "PC/3 custom iris pigment, section 4.3. Each channel has %d linear nodes over 0 to 1. Use trilinear interpolation at (r * n + g) * n + b, then add the OKLab inverse-distance-weighted residual for the 12 palette entries. The nodes combine affine fits of 20 colors each in Medium and High.", '
    '"nodes": %d, "spacing": "linear", "female": %s, "male": %s},' % (
        eyes['nodes'], eyes['nodes'], compact(eyes['female']), compact(eyes['male'])),
    '\t\t"hairLut": {"about": "PC/3 apparent hair color on each RL module, section 4.4, P5. The linear response to dye d is gain * d + hue * d / max(d) + floor. Interpolate coefficients between detail levels. Match targetFloor + skinGain * A for apparent color A, scaling uniformly for colors beyond the available range. The target is the corresponding Medium Classic reference.", '
    '"female": %s, "male": %s},' % (compact(hair['hairLut'].get('female', {})), compact(hair['hairLut'].get('male', {}))),
    '\t\t"beardLut": {"about": "PC/3 apparent beard color, section 4.4, B3. Use the hairLut response model, replacing targetFloor with the Low and Medium beard shell response at black. Custom beards share the apparent color of the hair.", '
    '"male": %s},' % compact(hair['beardLut'].get('male', {})),
    '\t\t"customSources": %s' % compact(sources),
]
out = lines[:start + 1] + body + new + lines[end:]
payload = '\n'.join(out).encode('utf-8')
before = json.loads(text)['colours']
after = json.loads(payload)['colours']
# A quick probe covers only a subset of modules. Keep the working game
# file intact if an incomplete report is inadvertently used for a merge.
for kind in ('hairLut', 'beardLut'):
    for sex in ('male', 'female'):
        missing = set(before[kind].get(sex, {})) - set(after[kind].get(sex, {}))
        if missing:
            parser.error(f'Missing {sex} {kind} entries for {", ".join(sorted(missing))}')
destination = args.output or path
destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_bytes(payload)
print('Merged', len(new), 'keys and', len(sources), 'sources into', destination)
