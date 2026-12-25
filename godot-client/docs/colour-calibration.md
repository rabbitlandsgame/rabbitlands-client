# Human colour calibration (PC/3 custom colours)

The PC/3 skin, undertone and colour wheels use measured responses to reduce
differences between hairstyles, finishes and quality levels. Palette picks
still use the original indices and defaults. A zero colour field, an exact
match to the corresponding frozen palette value or a guarded value takes
the palette path. The detailed head has its own display table for those
colours. Updating the display table leaves the saved values intact.

## What is measured

All measurements are on the RL head stage (`prototypes/rl_heads/rl_head_stage.gd`,
neutral look, Forward+), front view, 512 px, no MSAA, with every other mesh
hidden. Apparent hair colour is the lit hair mean over the hair-only pixels
(the same over a black and a white backdrop), minus the path's own black,
divided by the stage's skin gain: hair of apparent colour A looks like skin of
swatch A under the same light.

| Data | File | Probe | Fit |
|---|---|---|---|
| Low/Medium and classic High hair and beard shells (P1-P4, B1, B2), per sex, style and finish position (0, 12, 25, 37, 49, 50, 51, 63, 75, 88, 100), and the length x volume shape factors | `data/actors/hair_apparent.json` | `tests/integration/hair_apparent_calibration.gd --mode=fit` | `tools/colour_calibration/fit_hair.py` |
| Low direct light on the original Human cuts | `data/actors/low_hair_light.json` | `tests/integration/low_hair_light_calibration.gd` | `tools/colour_calibration/fit_low_hair_light.py` |
| RL module hair per fine-detail level and RL beards (`hairLut`, `beardLut`) | `data/actors/rl_head_wire_defaults.json` `colours` | the same hair probe (groups `rl,modules`) | `fit_hair.py`, then `merge_rl_data.py` |
| RL skin tone and undertone knots (`skinTone`), RL iris (`eyeLut`) | `rl_head_wire_defaults.json` `colours` | `tests/integration/rl_head_colour_calibration.gd --part=skin` and `--part=eyes` | `fit_skin_eyes.py`, then `merge_rl_data.py` |

Every response is fitted in the functional form of its shader (see
`AppearanceColours.model_mu`): linear for the StandardMaterial, `portrait_hair`
and the beard shells; `high_hair_appearance`'s `pigment()` for the classic High
finish; the RL hair shader's diffuse plus its hue-normalised sheen for RL hair
and beards. Both irises and both skins are affine in their colour. The hair
probe renders at tone-mapping exposure 0.5 and divides by it, so bright dyes
(up to `D_MAX` 1.6) and light beards are measured unclipped.

Each table records the SHA-256 of its source files (hair and beard GLBs,
bodies, shaders, RL textures). `tests/test_appearance_colours.gd` and
`tests/test_rl_head_colour_map.gd` fail when one changes: re-run the probe and
the fit for that data.

## Re-running

Run windowed probes one at a time in an imported task worktree. Isolate
`APPDATA` and `LOCALAPPDATA` in an ignored folder. For shared machines,
use the project's [BenchmarkLock](../tests/integration/crowd_benchmark_support.py)
for each render. The [card baker](../tools/bake_portrait_styles.py) shows how
to acquire the locks for the worktree and the engine in a consistent order.
Run these examples from `godot-client/`. Replace `<abs>` and `<out-dir>`
with existing, writable directories outside the tracked assets.

```
# hair: fit renders (about 2 + 11 + 12 minutes), then the fit
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=fit --out=<abs>/fit-main.json
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=fit --groups=shape,shapehigh,rlshape --out=<abs>/fit-shapes.json
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=fit --groups=positions,positionshigh,shapefinish,shapefinishhigh --out=<abs>/fit-positions.json
python tools/colour_calibration/fit_hair.py <out-dir> <abs>/fit-main.json <abs>/fit-shapes.json <abs>/fit-positions.json

# RL skin knots and iris (about a minute)
Godot --path . --resolution 512x512 --script res://tests/integration/rl_head_colour_calibration.gd -- --part=skin --out=<abs>/skin.json
Godot --path . --resolution 512x512 --script res://tests/integration/rl_head_colour_calibration.gd -- --part=eyes --out=<abs>/eyes.json
python tools/colour_calibration/fit_skin_eyes.py <abs>/skin.json <abs>/eyes.json <out-dir>
python tools/colour_calibration/merge_rl_data.py <out-dir>/rl_hair_luts.json <out-dir>/rl_skin_eye_luts.json

# accuracy (hold-out colours drawn through the game's own resolver)
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=verify --groups=rl,modules --out=<abs>/modules.json
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=verify --groups=low,medium,shape --out=<abs>/native.json
Godot --path . --resolution 512x512 --script res://tests/integration/hair_apparent_calibration.gd -- --mode=verify --groups=high,shapehigh --out=<abs>/classic.json
Godot --path . --resolution 512x512 --script res://tests/integration/rl_head_colour_calibration.gd -- --part=verify-skin --out=<abs>/verify-skin.json
Godot --path . --resolution 512x512 --script res://tests/integration/rl_head_colour_calibration.gd -- --part=verify-eyes --out=<abs>/verify-eyes.json
python tools/colour_calibration/verify_hair.py <out-dir> <abs>/modules.json <abs>/native.json <abs>/classic.json
python tools/colour_calibration/verify_skin_eyes.py <out-dir> fp <abs>/verify-skin.json <abs>/verify-eyes.json
```

By default the two Python tools keep the current display palette. When the
skin or eye shading changes, also sample the palette on that build. Pass it
to the fit so the custom colours meet the new display values exactly at the
palette stops. Stage the merge for review first.

```
Godot --path . --resolution 512x512 --script res://tests/integration/rl_head_colour_calibration.gd -- --part=palette --out=<abs>/palette.json
python tools/colour_calibration/fit_skin_eyes.py <abs>/skin.json <abs>/eyes.json <out-dir> --palette <abs>/palette.json
python tools/colour_calibration/merge_rl_data.py <out-dir>/rl_hair_luts.json <out-dir>/rl_skin_eye_luts.json --output <out-dir>/rl_head_wire_defaults.json
```

Check the stored source hashes, both bodies and every hair module. Verify
that the changes are confined to the rendering tables inside `colours`.
The player palette IDs, byte values, defaults and nearest-colour rules stay
fixed. After installing the reviewed file, rerun the hold-out checks above
and `test_rl_head_colour_map.gd`. Refresh the [starting portraits](../../docs/creation-base-portraits.md)
and [preset cards](../../docs/character-fidelity.md) after the final colour change.

## Human portrait pass (Forward+, 2026-12-25)

These are the largest absolute sRGB channel differences between Medium
and the RL head on the neutral stage. Each body used 45 skin samples
between fit points and 27 in-range iris colours. Four more eye colours per
body exercised the limits of the picker.

| Check | Female | Male | Limit |
|---|---:|---:|---:|
| Skin without undertone | 0.0003 | 0.0003 | 0.002 |
| Skin with undertone | 0.0018 | 0.0017 | 0.005 |
| Iris | 0.0017 | 0.0013 | 0.02 |

The darkest allowed iris stayed at least 2.61 times as bright as the pupil
on both heads.

The Forward+ hair pass sampled 840 combinations on the GPU and checked
25,200 dye cases. All 20,138 within the measured range met their limits.
High base hair (B2) differed by at most 0.0009. The largest spread for
the two shared in-range colours across cuts and settings was 0.0090.
Within a fitted RL module, changing the finish varied the tone by at most
0.0008 across 992 combinations. Palette selections and custom colours can
still differ. See the renderer limits below when comparing a close-up with
a distant player.

## Low hair lighting

Low disables actor shadows. Direct light used to make the original Human
cuts look much brighter at that setting. The Low pass now estimates how
much direct light reaches the locks. It uses the same maps, dye and finish
as Medium and keeps the original material for restoration. Ambient and
local lights keep their normal contribution. The two crests and registered
hair modules use their own materials.

To rebuild the table after a change to the fitted cuts or shading, use the
same capture locks and working directory as above. The probe removes the
installed correction before sampling. It measures black and white dyes on
both bodies, separates highlights from diffuse light and fits 496 pairs of
finish and length settings. Eleven finish stops describe each cut at length
50. A 5 by 5 grid adds the change with length.

```
Godot --path . --resolution 512x512 --rendering-method forward_plus --script res://tests/integration/low_hair_light_calibration.gd -- --mode=fit --out=<abs>/light.json
python tools/colour_calibration/fit_low_hair_light.py <abs>/light.json <out-dir>/low_hair_light.json
```

Compare the staged file with `data/actors/low_hair_light.json`. Review the
source hashes and both response components before replacing it. Run
`test_low_hair_light.gd`, `test_legacy_hair_material_lifecycle.gd` with
rendering, `test_appearance_colour_render.gd` and the hair verification
commands above. The package test checks the 16 fitted files and three
shading sources. Rebuild the creator portraits after changing an actor
dependency.

In the December 2026 Forward+ check, all 20,308 in-range samples of 25,200
met their respective limits. This includes all 40 fitted hairstyles and
four fitted beards. The largest Low to Medium difference in 780 paired
hair and beard samples fell from 0.1638 to 0.0005 sRGB on the neutral
stage. The largest difference between finishes on one fitted cut was
0.0010. The palette still uses the original fixed dyes. A matching
custom value can differ from that fixed dye by up to 0.1143 on another cut.

The lighting estimate cannot reproduce individual cast shadows. For a
separate test, frame the front at rest and compare the average hair colour
over six light angles and strengths. Use both bodies, all nine classic
styles and three combinations of finish, length, volume and palette. The
table shows the largest absolute channel gap between Low and Medium,
averaged across 324 views per renderer and at the worst view. All three
renderers ran on the same laptop.

| Renderer | Mean before | Mean after | Worst before | Worst after |
|---|---:|---:|---:|---:|
| Forward+ | 0.0257 | 0.0026 | 0.1168 | 0.0183 |
| Mobile | 0.0255 | 0.0028 | 0.1157 | 0.0183 |
| Compatibility | 0.0455 | 0.0072 | 0.2052 | 0.0350 |

## Measured limits worth knowing

* **Low quality** keeps actor shadows disabled. Backlighting and bright
  locks on Compatibility still show the
  most visible deviations from the Medium response.
* **Length and volume** change a hairstyle's response by 0.87-1.29 times; the
  shape factors in `hair_apparent.json` compensate (a 5 x 5 grid at Classic and
  3 x 3 grids at the other measured finish positions, bilinear, linear in the
  finish position; a 3 x 3 grid also takes the Classic grid's curvature between
  its nodes, which it cannot see itself and which is up to 2.5% at length 20,
  volume 80). P2 is P1's response times the shape factor: it has no gain of its
  own. The RL modules change by at most 3% and are not compensated.
* **The classic High finish** mixes a tenth of the luminance into every
  channel (`pigment()`), so it cannot show the most saturated wheel colours:
  their weakest channel stays above the target even at dye 0.
* **A finish position between measured ones** is linear between its
  neighbours; the probe measures the custom positions 12, 37, 49, 51, 63 and 88
  as well as the saved finishes, since the response is not linear across a
  saved finish's whole span.
* The calibration is Forward+. On the same stage the Compatibility renderer
  draws the skin about 2.2 times and legacy hair 1.6-2.0 times brighter
  (beard shells 1.2-1.3 times), so there, against a Compatibility skin
  reference, custom hair is 0.02-0.07 sRGB off its apparent colour (beards
  about 0.08 darker) and one colour spreads by up to 0.09 across the Medium and
  classic High paths. The RL head draws there only with `RL_HEADS=all` and is
  not calibrated for custom colours or palette ones.

## Historical accuracy (Forward+, 2026-10-29)

These figures predate the December skin, beard and Low lighting changes.
Use the current checks above for those comparisons.

Hold-out colours drawn through the game's own resolver (27 OKHSL colours and
the three presets' concept hair per path; skin at 9 positions x 5 undertones;
27 iris pigments), largest channel, sRGB, colours in reach:

| Check | Measured | Limit |
|---|---|---|
| Low/Medium hair P1, P3 (all styles, 10 finish positions) | 0.0003, 0.0040 | 0.005 |
| Reshaped hair P2, P3 (two shapes, finish 12/50/88) | 0.0014, 0.0028 | 0.005 |
| Classic High hair P4, reshaped P4 | 0.0051, 0.0107 | 0.015 |
| RL module hair P5 (five finish levels), RL beards B3 | 0.0006, 0.0004 | 0.03 |
| Beard shells B1, B2 (the colour the hair shows) | 0.0007, 0.0007 | 0.005 |
| One colour across Medium, classic High and RL paths (R11) | 0.0083 | 0.02 |
| RL module tone across its finish levels (R16) | 0.0007 | 0.01 |
| Brightest hair at the dye limit / skin swatch 240 (R13) | 0.84 | 1 |
| RL skin, no undertone / with one (R5), female | 0.0020 / 0.0020 | 0.002 / 0.005 |
| RL skin, no undertone / with one (R5), male | 0.0049 / 0.0040 | 0.002 / 0.005 |
| RL iris against Medium (R12), female / male | 0.0008 / 0.0020 | 0.02 |
| Low against Medium, one custom hair value | 0.16 | 0.02 |

The male skin hold-out over its limit is next to stop 1: the knots at the stops
with no undertone are the RL palette table's own gains (so the custom path
meets the palette there), and that table sits up to 0.008 sRGB from the Medium
cheeks (see `docs/rl-head-prototype.md`). A snapped palette pick and the same
apparent colour as a custom value differ by up to 0.11 (median 0.03) on the
non-reference styles (R11 report): the palette draws develop's dye on every
style.
