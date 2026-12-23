# Starting-look portraits

Starting-look cards load baked images. Only the selected character uses the live creation preview. Opening, filtering or scrolling the picker never creates a card actor or render viewport. A missing image or an appearance that differs from the bake shows a static placeholder.

`CreationBaseLibrary` supplies a stable `portrait_id`. `CreationBasePortraits` reads `godot-client/data/ui/creation_base_portraits.json` and selects a primary image or a protocol variant by the exact look fingerprint: `JSON.stringify(look, "", true).sha256_text()`. This includes the actor type, appearance and equipment. Protocol metadata is descriptive; the fingerprint determines which image matches.

The manifest uses `schema_version: 1` and a `portraits` dictionary keyed by catalog ID. Each entry contains `texture`, `look_sha256` and optional bake metadata. Its optional `variants` array contains the same descriptors for differing older-protocol appearances. Identical looks can share a descriptor. Texture paths must name static PNG, WebP or JPEG resources; there is no scene or runtime-render fallback.

The offline authoring tool is `godot-client/tools/bake_creation_base_portraits.gd`. Run it with the supported real renderer in a task worktree under the shared GPU lock. It renders one look at a time using the existing portrait framing and lighting, and writes 512px PNGs plus a hash-bound manifest for protocols 0–4. Matching look fingerprints and image hashes reuse existing portraits; temporarily disabled body portraits remain in the manifest. Review all current catalog entries and protocol variants before integrating a rebake. Appearance, model, material or portrait-rendering changes require invalidating affected descriptors even if their look fingerprints stay the same.

## Editable presets

The **Saved → Complete looks** cards use a separate 320px portrait of each
editable preset. The offline [preset baker](character-fidelity.md) captures
the exact PC/3 and PC/4 results. PC/3 uses an alternate image where the
negotiated appearance changes. The live preview remains a single actor.

## Face and hairstyle galleries

Use the same renderer and GPU lock for the two smaller portrait galleries.
Run both commands in the task worktree after a change to the model, lighting
or color mapping.

```text
godot --path godot-client --script res://tools/bake_appearance_hairstyles.gd
godot --path godot-client --script res://tools/bake_appearance_hairstyles.gd -- --faces
```

The tool renders each choice four times, first with reference colors and then
changing one pigment at a time. Each PNG pair shares the same 192-pixel
cells in `godot-client/assets/ui/`.

* `appearance_hairstyles.png` reserves a cell for each body and module ID.
  `appearance_dyes.png` measures each pixel's response to hair, skin and
  shirt color in the red, green and blue channels.
* `appearance_faces.png` uses the face fields alone, with a common crop,
  hairstyle and pose per body. `appearance_face_dyes.png` measures hair,
  skin and iris color. Cell numbers follow stable starting look IDs.
  The gallery can fall back to the corresponding full starting portrait
  if a new look has no dedicated card.

Keep dye maps lossless. Rebuild and import each pair together. Inspect the
eyes, cut edges, roots, neckline and tied styles with light and dark colors,
then run `test_appearance_designs.gd` and `test_appearance_workspace.gd`.

Keep native actor GLBs protected from editor importing. Import the new portrait PNGs using the established image-resource contract; local caches and authoring evidence remain ignored. The focused static-portrait, picker and creation-flow tests check manifest coverage, exact-look matching, missing-image behavior, interactions, and a single active character preview. The Flow fixture can save UI evidence with `-- --no-map-cache --capture-dir=<ignored-directory>` when run with the real renderer.
