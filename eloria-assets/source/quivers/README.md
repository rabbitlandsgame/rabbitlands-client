# Imported quiver sources

These are compact, portable sources for the eight user-selected Meshy designs.
`sources.json` records original and compact source hashes. Provider receipts,
original downloads and processing stages remain in ignored local authoring data.

`catalog.json` records measured case axes and the strap side for each design.
The Skirmisher's broad case needs a later strap boundary than the narrow cases.
Its `caseScale` of 0.8 makes the case and seated arrows 20% smaller. The strap
still fits the full shoulder. All eight designs retain their original triangles,
base-color UVs, buckles and painted textures.

`quiver_sling.py` measures the center, width and roll of each section of the
imported leather loop. It lays the strap across the shoulder and chest and
routes the lower section to the case fastener. The strap inherits torso
weights at the front and turns with `spine_03` at the back. This keeps the
case, arrows and lower band together when the wearer twists to draw a bow.
Opposite sides of Hunter's thin feathers retain separate normals.

`Cape_Clearance` tips the case around the gathered cloth. `Armor_Clearance`
adds room behind a breastplate. Both leave the front of the strap neutral.
The fitter limits edge stretch with both shapes off, with each alone and with
both applied. At runtime `quiver_strap_fit.gd` measures the worn layers in
skeleton rest space and adjusts the shoulder and chest as a band. It caches
the result per outfit and starts each new fit from the authored mesh.

To stage a review, run the following command with a new output directory.

```powershell
python eloria-assets/tools/fit_quivers.py `
  --out .local/asset-authoring/working/quivers-fit-new
```

`--races` and `--pieces` support isolated fitting studies. Adding `--install`
to a fresh build updates the packed assets and catalogs. Installation requires
all sixteen body fits for each selected design. Use `--pieces rl-quiver-skirmisher`
with `--install` to update only that quiver. `--prepare` is only for deliberately
compacting new original downloads.

Runtime visuals are part **8**, IDs **1–8**, in catalog order. Image IDs are
**599–606**. The registry uses the `quivers` fit profile because these variants
already fit current body rest space. Do not apply legacy stature scaling again.
Textures are shared by content hash across all body variants.

## Validation

```powershell
python -m pytest godot-client/tests/test_quiver_straps.py
godot --headless --path godot-client `
  --script res://tests/integration/quiver_equipment_fit.gd
godot --headless --path godot-client `
  --script res://tests/integration/pack_equipment_fit.gd
python eloria-assets/tools/build_item_icon_atlases.py --check
```

The engine probe checks every variant, named skin bindings, independent equipment
parts and idle/walk/ranged animation poses. Set `RL_QUIVER_REVIEW_DIR` to an ignored
absolute output directory and run with a graphics display to capture front/back
pose evidence. Icon cells live in the public `item-icons/quivers-2026-10-20`
supplement. Rebuilding atlases preserves the existing approved image IDs 0–598.
