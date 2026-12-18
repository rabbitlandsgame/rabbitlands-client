# Bare-sided Mohawk

The Human **Mohawk** uses style 9, module 23. Its only hair material is
`rl_hair_clump_crest`. The fine hairs along the edges belong to the
crest, so keep the scalp visible and omit the short-hair overlay. The 16 body-specific
Classic meshes also contain only the center locks. Race features like Stoneborn
plates remain on the body.

The neutral setting stays at 50 in the saved look. The UI translates the
two length targets to 30–100–320% and the two volume targets to 70–100–145%.
The artist's curve at the nape limits the rearward reach of long tips.
The height scale describes extension from the roots. The exact silhouette
also depends on the head, finish and viewing angle.

## Refit and check the models

Use `fit_bare_mohawk.py --source <originals> --output <new stage>` from
this directory. Both directories belong in ignored local authoring storage.
The source directory holds the two original capped `feathered_mohawk_*.glb`
modules and 16 capped fitted `*_mohawk_*.glb` files, all at one level.
The fitting step also reads the client heads and the two original lock
templates. It records their hashes and writes a separate set of candidates.
Keep the capped originals for the next fit.

The three modern levels use 29 main locks and a continuous ridge. All
46 facial shape channels remain available. Roots take the displacements of
the scalp triangles under them. Fine locks follow the same point on a
larger lock through every shape. The Low and Medium heads use the separate
native correction. The eight Classic locks keep the original joints and UVs.
Only Classic Humans use the extra length, width and finish targets.

Run `validate.py <module.glb>` on both candidates. Their coverage check
samples the embedded roots, triangle interiors and ridge against the actual
head geometry, including brow and width changes. The other cuts keep their
ordinary full-scalp checks. After staging the assets in the client, run
`test_bare_mohawk.py` and the Godot tests `test_mohawk_fit.gd` and
`test_rl_head_scalp_overlay.gd`. Check the front, back and profile at the
three height landmarks, with and without open and closed headwear. Refresh
the hairstyle cards, starting portraits and dye calibration after a refit.

## Earlier capped design

The following steps describe the source of the locks used in the refit.
They produce the older capped shape.

`prepare_rounded_crest.py --output <new ignored stage> [--sex female|male]`
prepares the upper locks from `styles/feathered_mohawk.json`. The profile pins
approved cap and reference hashes. Configure the normal RL head-authoring
inputs through `paths.py`; no private source paths are embedded in the tool.

The new locks use round tapered sections and continuous root-to-tip charts,
with denser sections beside the actual cap. Length and volume use the existing
four grooming targets. Fine/messy locks use the existing vertex-alpha detail
contract. All three LODs inherit the cap skin, head identity target names and
separate Native-fit target. The reviewed cap primitives and binary prefix are
preserved exactly. The crest uses the explicit `rl_hair_clump_crest` material
role so its fibers have a separate texture while cap paint stays unchanged.

Output is an unregistered authoring candidate, not a qualified shipping asset.
`add_rounded_crest_base.py --source <upper stage> --output <new stage>`
authors the continuous lower third, preserving all surviving upper attributes
and targets. The far LOD exchanges subpixel fine locks for that dense base
within the same triangle budget. Contact-only fitting is a separate stage.
Keep their inputs and receipts private. Require independent High identity and
groom checks, actual Native controls/poses, unchanged scalp coverage, client
materials, movement and headwear checks before registration. A hash match or
vertex-only fit does not replace triangle-interior or visual checks.

`conform_crest_base_normals.py --source <fitted stage> --output <new stage>`
is an optional shading-only step for the exposed front of this lower mass.
It blends that range's authored normals toward the actual opaque cap and
transports all corresponding target normals. The cap and upper locks stay
exact, as do every POSITION/index/UV/coverage/skin/target POSITION value.
Reject the result unless matched front/profile views improve. Keep the
original fitted stage and the normal/payload preservation receipt.
