# Look class textures

Ground detail textures a region can lay over its walk decks, pale paving, sand,
meadows, bare rock and bare soil (`ground.class_textures` in its look file;
`LookProfile.CLASS_TEXTURES`).
The look pass keeps the source texture's mean colour and takes only the
structure from these (see `painted_ground_surface.gdshaderinc`), so they change
how a surface reads, not a map's palette.

They were made for the Landfall isles' map visuals audit (2026-10-17). Those
maps drew roads, sand, soil and lawns from one mottled ground texture under four
tints, and their paving from wall masonry laid flat.

| File | Use | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---|---:|---|---|
| `packed-earth-path.png` | worn walk decks | 3.5 m | `53973b79eb8887fee5f7ddfc791e954ab422e5b1ed775898ecbd3193b6e4d077` | `a2b082adfc5e48247883414ee7d4a16195d048f2f8e77f21f0b2f3e31e58d521` |
| `flagstone-paving.png` | pale paving | 3.2 m | `34f3a961c8a8f8eed433142afe9cf156d9836163255ecba1d49e6181c78e2b81` | `71f3eaf384cdbfaec8e9feaa1fc1404a375c84c5fecfc1813caa811857fdfbe7` |
| `beach-sand.png` | sand glazes | 4 m | `9074f0f802ae065b57727edc3e89c32b52168e479a6a68a63c97993a3457feb9` | `08fc23be7a27463682741a7c1ca73bb1fc2a203d4160787d85ec74720b09f079` |
| `coastal-gravel.png` | bare rock: the isles' coastal scree and shingle | 4 m | `9ee53453b9ded8fedd5fdbff750c5d9f7c80bf985dc2cfd49207c15860a057e7` (pack tile, not regenerated) | `8ceb494b4b117ba3372ccb353a22909455be2d5e9e107985401110ff3261bdc4` |
| `tilled-soil.png` | bare soil: the isles' ploughed fields | 3.5 m | `0cc2ea142e1309414b47ed31bd9c5c05f951a9d6624a96441451e7ed6211c27c` | `85cde066a2fdd1a01f91e057054489ecf627636d16f1d68f18c1d081ffb5ba59` |

A fourth, meadow turf, was generated with them and dropped. At a 4 m repeat its
fine clover and grass detail averaged to flat green at the game camera, and the
lawns lost the mottle the painted look relies on. A meadow texture needs
structure at a 1-4 m scale, not a 5 cm one.

## How they were made

Each source is a 1254x1254 albedo from the OpenAI image generation tool
(through Codex), prompted in the same structure as
`src/dev/map_authoring_pilot/style/texture_packs/*/manifest.json`, with the pack's
`forest-floor-moss` and `coastal-limestone-gravel` tiles attached as style
references only. The shared prompt tail:

> Style/medium: quiet painterly hand-painted low-poly fantasy ground in the same
> brushwork, saturation and scale as Image 1 and Image 2 (style references only;
> do not copy their content); medium-scale surface detail. Composition/framing:
> flat orthographic top-down square tile, evenly distributed detail with no centre
> feature; left/right and top/bottom edges must wrap seamlessly with no framing or
> edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints:
> both-axis seamless repeat; texture only; diffuse base colour only. Avoid: edge
> frame, borders, vignette, gradients, cast shadows, highlights, directional
> lighting, perspective, horizon, text, logos, watermark.

The subjects:
- packed earth: a trodden footpath of warm compacted ochre-brown soil, fine dust,
  small rounded pebbles, hairline cracks, faint foot-worn streaks, a few dry
  sprigs. No bricks, cobbles, tiles or regular patterns.
- flagstone: randomly laid weathered pale limestone flagstones, 30-80 cm, soil
  joints with tiny moss and grass. No brick courses or mortar grid.
- beach sand: fine pale golden sand with low wind ripples, sparse shell fragments
  and pebbles.

Generated images never wrap cleanly. Each was resized to 1024x1024 and made
seamless with `.agents/skills/rabbitlands-map-visual-quality/scripts/make_seamless.py`.
That script divides out low-frequency light falloff (the edge darkening that
repeats as a grid), rolls the tile by half, and replaces the middle bands along a
minimum-error cut. Defaults were used except: packed earth `--flatten 0.035`
(its wear streaks repeated as diagonal stripes); flagstone `--band 0.45
--flatten 0.08`.

## Coastal gravel and tilled soil (2026-10-17, second pass)

The isles' remaining ground surfaces are authored presets: "Coastal limestone
gravel" (every patch the look classes as rock), "Forest floor moss" and "Soil".

- **Coastal gravel** is not a new image. It is the pack's own tile,
  `src/dev/map_authoring_pilot/style/texture_packs/coastal-limestone-gravel/coastal-limestone-gravel-v001.png`,
  run through `make_seamless.py --size 1024` with the defaults, which also
  drops its alpha. The grid the isles' scree showed came from that alpha, not
  the colour: the generator returned RGBA with a vignette in the alpha (about
  0.3 in the corners, 0.58 along the edges, 0.94 inside). The look multiplies
  coverage by the texture's alpha, so every 4 m tile edge opened to the grass
  beneath. A class texture now brings its own alpha
  (`painted_ground_surface.gdshaderinc`).
  The colour's mean is unchanged (188.7, 181.2, 162.6 against 188.5, 181.0,
  162.2), so the patches keep their look and lose only the grid.
- **Tilled soil** was generated as described above, with `packed-earth-path.png`
  (Image 1) and the `forest-floor-moss` pack tile (Image 2) attached as style
  references. The subject: a tilled farm field of warm brown loam in soft clods
  10-40 cm across, darker damp hollows and lighter dry crests grouped in broad
  1-2 m patches, a few small pale stones and short bits of straw, intended
  repeat about 3.5 m. It asked for no furrows, ridges, rows or ruts, because
  directional detail stripes at a world repeat. It was made seamless with the
  defaults. It replaces `ground-basecolor.png`, which the fields shared with
  the lawns. The tile is redder than that texture (hue 28 against 40 degrees),
  and `CLASS_TEXTURE_HUE` keeps half of it: at the game camera Landfall's farm
  field moved from hue 34 to 30 degrees and saturation 0.45 to 0.49.
- **Forest floor** has no class texture. The moss pack is already its own
  texture, and it wraps without a grid when tiled 3x3 (its alpha is a near
  uniform 0.95). What it lacks at the game camera is coverage: all 103 forest
  floor patches on the isles are authored at opacity 0.4, under the look's 0.42
  patch cut (`LookProfile.PATCH_RIM`), so most of each patch is cut away and
  what is left is the brightest moss in noisy blocks. That needs a look or
  content change, not a texture.

## Cliff rock face (2026-11-15, map quality pass)

`cliff-rock-face.png` is not a class-texture slot. It is the steep-face rock
layer (`LookProfile.ROCK_FACE_TEXTURE` `cliff_rock`, repeat 8 m): on opaque
terrain and base ground steeper than about 50 degrees the look maps it from
the side, along x and z, instead of the planar ground texture, which streaked
down every cliff (Landfall's bailey cliff and gully, Coilmere's Spindle Hill,
Boarsend's and Ravenhead's sea cliffs; map quality sweeps 1 and 3).
No existing texture fitted: the style pack's `stone-basecolor.png` is coursed
masonry in stripes, `cavern-basecolor.png` a soft blur, and the coastal gravel
and alpine scree are ground seen from above.

| File | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---:|---|---|
| `cliff-rock-face.png` | 8 m | `50d78cee834f9a5b86a442409e05986330a69917d8412781a998803fa858fc75` | `b62973aa14f4d7388218f53af29ebd74bb1fbf847577a31249b3894fdf150907` |

- Generator: the built-in image generation tool through Codex (the
  gpt-image-bridge skill), 1254x1254 RGB, with the
  `coastal-limestone-gravel` (Image 1) and `forest-floor-moss` (Image 2) pack
  tiles attached as style references only. Two candidates were made; the
  second drew its blocks on a rising diagonal, which would stripe across a
  cliff, and was dropped.
- Prompt, in the pack manifests' structure: a square seamless albedo-only tile
  of a weathered sea-cliff rock face of pale limestone and granite seen straight
  on as a vertical wall: chunky angular blocks and slabs between irregular
  cracks and joints, a gentle horizontal bedding of uneven broken ledges (not
  regular courses), a few vertical fissures, small lichen and moss flecks;
  painterly hand-painted Oldcraft brushwork as in the references; flat
  orthographic front elevation, blocks 30 cm to 1.5 m at an 8 m repeat, no
  centre feature, no sky or ground line; pale warm limestone grey, chalky
  cream, buff and cool granite grey, mid value; uniform neutral diffuse albedo,
  no cast shadows or light direction; avoid bricks, masonry courses, mortar
  grid, vertical streaks, drips, water, frame, vignette, gradients.
- Processing: `make_seamless.py raw.png cliff-rock-face.png --size 1024
  --band 0.45` (wide band for the large blocks). Wrap difference x 0.040,
  y 0.039 against 0.024 between neighbours; checked tiled 3x3. Mean sRGB
  (163.3, 151.6, 127.7). The look rescales it to the ground's own mean colour
  and keeps `ROCK_FACE_HUE` (0.5) of its own hue, so a map's palette decides
  the cliff's colour.

## Painted grass and painted road (2026-11-29, tone pass)

The owner, after the west gate capture: "The road texture and the ground
texture need more work to feel alive and match the new style." The ground was
one flat green and the road a flat tan under fine grain, beside kit pieces
(limestone cliffs with chunky painted turf, the regenerated plants) that are
hand-painted in bold shapes. These four tiles are the same hand for the ground.

| File | Use | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---|---:|---|---|
| `painted-grass-clumps.png` | painted grass, layer 1 (clumps) | 8 m | `ce25426462f1001fca2527dbc107aacce088b2eafccefb68dc360133a9f06beb` | `b138c92952f7a3b61a44b785df18f40c7873a19454e2bc57647b64eea63ae9c1` |
| `painted-grass-clover.png` | painted grass, layer 2 (short turf, clover, a few flowers) | 9.5 m | `9b4eaee0ad535bcbca49bdade99f48b296dcb3455925a04ed76f5ef8b54910d1` | `a7bffaec7d57c32a7b0ae14439d643563f5b3b90e918909530a0da9748773ca8` |
| `painted-grass-tussock.png` | painted grass, layer 3 (tussocks) | 7 m | `1e61329227a89da251dd8a53257f4c426eadbb944170e2983d4473b4b4280d98` | `329db3909afdfe1c6c9f2109631a4874f1edf1900e38e02429942beee53a0bff` |
| `painted-earth-road.png` | country road decks (slot `deck`, `painted_road`) | 5 m | `f813d97a17d861f5e2e58b5d3b60d1b23659eece484398d0a47a777762410122` | `6480636adbea42676a442ca296c4097b04356ea5b4c83b05489d0343a9e5e476` |

- The three grass tiles are not class-texture slots. `LookGround.grass_textures`
  builds them into one `Texture2DArray` (`LookProfile.GRASS_PAINT_TEXTURES`,
  512 px, one sampler) and the paint draws them wherever a region takes a grass
  green (`ground.verge_grass_pull`): each layer at its own repeat and turned its
  own way (0, 90 and about 37 degrees), mixed by two broad masks 22 m across
  (`look_grass_painted`), in their own colours scaled to the ground's own
  luminance. One tile alone repeats visibly from the game camera (the clumps
  tile has a slant); mixed, neither the repeat nor the slant shows.
- The road tile replaces `packed-earth-path.png` on the isles' `deck` slot: its
  pebbles were an even field of bright specks at the game camera.
- Generator: the built-in image generation tool through Codex (the
  gpt-image-bridge skill), 1254x1254 RGB, with the new cliff model's base
  colour texture (`kit-lf-cliff-wall-1`, the hand-painted limestone and turf
  the tiles must sit beside) attached as a style reference only. One take
  each; none was rejected.
- Processing: `make_seamless.py raw.png tile.png` with the flags below. A wide
  flatten radius (0.2-0.3 of the tile) keeps the 1-4 m drifts the tiles are
  for; the default 0.12 would divide them out. Wrap difference x / y against
  the neighbour difference: clumps 0.007 / 0.012 (0.004), clover 0.014 / 0.014
  (0.006), tussock 0.014 / 0.013 (0.006), road 0.008 / 0.010 (0.005); each
  checked tiled 3x3.
- Mean sRGB: clumps (101, 136, 30), clover (106, 132, 30), tussock (102, 132,
  33), keyed to the cliff turf's (105, 132, 46); road (203, 143, 84).

Prompts, in the pack manifests' structure. The shared tail:

> Style/medium: chunky hand-painted stylised fantasy game ground (Oldcraft style), bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: a hand-painted cliff model texture whose green turf areas show the grass style and colour wanted; do not copy its layout). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades of grass drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.

(The road's tail names "painted stone and earth areas" in place of "green turf
areas".)

- `painted-grass-clumps.png` (`--size 1024 --band 0.45 --flatten 0.3`):
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a lush meadow lawn painted as large overlapping clumps and tufts of grass 0.5 to 1.5 m across, each clump a few bold leaf-shaped brush strokes, with broad soft drifts of lighter sunlit yellow-green and deeper cool green 2 to 4 m across, so the tile reads as painted clumps and tonal drifts even when it is very small on screen. Colour palette: mid yellow-green close to RGB (105, 132, 46), lighter drifts towards (132, 158, 62), deeper clumps towards (74, 104, 38); no brown, no bare earth, no flowers.
- `painted-grass-clover.png` (`--size 1024 --band 0.45 --flatten 0.3`):
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a meadow of shorter turf with scattered clover patches and a few small drifts of tiny pale wildflowers (white and soft yellow dots in loose groups, sparse), the turf painted in broad soft patches 1 to 3 m across with a few darker tussocks, bold simple brush shapes, so it reads as patches and drifts even when very small on screen. Colour palette: mid yellow-green close to RGB (105, 132, 46), clover patches a slightly bluer deeper green (70, 110, 50), lighter dry-tipped patches (140, 160, 70); flowers sparse and small; no brown earth.
- `painted-grass-tussock.png` (`--size 1024 --band 0.45 --flatten 0.3`):
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a rougher open meadow of longer grass painted as big rounded tussocks 0.8 to 2 m across with deeper green hollows between them and lighter straw-tipped crowns, a few broad sweeping brush strokes per tussock in several directions (no single overall slant), so it reads as bold light and dark tussocks even when very small on screen. Colour palette: mid yellow-green close to RGB (105, 132, 46), crowns towards (150, 165, 72), hollows towards (62, 96, 36); no brown earth, no flowers.
- `painted-earth-road.png` (`--size 1024 --band 0.45 --flatten 0.2`):
  > Use case: tiling ground albedo texture for a stylised 3D game country road seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 5 m. Primary request: a hand-painted packed-earth cart road surface: warm golden-tan earth mottled in broad soft lighter and darker patches 0.5 to 1.5 m across, sparse embedded rounded pebbles and a few flat stones 10 to 25 cm in loose groups (not an even field), a few short hairline cracks, small darker damp hollows. No directional ruts or stripes (they would repeat). Colour palette: warm pale golden tan close to RGB (190, 145, 98), lighter dusty patches (205, 165, 115), damp patches (150, 105, 72), pebbles grey-buff.

## Themed paint sets (2026-11-29, isle quality pass)

Seven more hand-painted ground tiles, for the isles whose ground is not grass
(heath, lilac barrens, snow, grey fell). They are not class-texture slots: a
region names them in `ground.paint_textures` or `ground.paint_bare_textures`
(`LookProfile.PAINT_SET_MAX`, regions/README.md) and the paint draws them as
it draws the grass tiles, layers of one array texture mixed by broad masks, in
their own colours at the ground's own luminance. No region uses them until its
trims name them.

| File | Name | What | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---|---|---:|---|---|
| `painted-snow.png` | `painted_snow` | windblown snowfield | 8 m | `0926225e2775749ae6655bc27aeb12bcbd0488578b411839552342b21bf1d661` | `817c88973cf723a74178eb4a29ef24ad4399a06073f9cbfdec821704392cff21` |
| `painted-frost-scree.png` | `painted_frost_scree` | thin snow over frost-shattered stone | 7 m | `cb2d1ebb90390b59c950fb712460e9af33c923dc437415f390884dc9a1979469` | `604c0ae21d3ffbe3809d6e5633c2aab60d64355a1a9dd2ffc38718c0dd4ffcaa` |
| `painted-heather.png` | `painted_heather` | flowering heather cushions and moor grass | 8 m | `5895386a5eec00f001950773399ced81ef5fdcf47cfe6b8cb443f3a1f3573d3d` | `8f1e4ef8892df71cbee5e13b6c4e15425639d6aa1c6444fbee72a566caec9c9e` |
| `painted-moorgrass.png` | `painted_moorgrass` | olive and straw moor-grass tussocks | 7 m | `591d6e4c2a0f24d50076b546a46d2f31bec3c7efa0c097964750ec7131611e78` | `4571f30588221c7f9beb83a187f50cbbf71035b8bdb208c849bcd32b5b5c5426` |
| `painted-barrens.png` | `painted_barrens` | lilac-grey ash plates and drifts | 8 m | `8cb8530cd36c1df555d06ea0254603f3c25558d3aa9055e5849c91f43dbbd420` | `26c1838ccb944ea6069823a851b721bed21b1e9ec9120f2e590c5b482b2f99bd` |
| `painted-ashgrass.png` | `painted_ashgrass` | plum and ash-grey steppe tufts on dust | 7 m | `0f1467b257f9f45e6ca47ff55843975b85e920bc39b1e222efe23f87fd3d0579` | `91afca542aab0c9fb60b0c87701105ef27135bc75f392a798c007d031d16f2e6` |
| `painted-fell-scree.png` | `painted_fell_scree` | granite fellfield with alpine turf cushions | 7 m | `e6d8a78059fa7f9d2e4674e15b2704f998bdee31472bb5466f8dc19896c17589` | `97891d68e949563ae871e2aaaa834f7965f459a050249273cbd4e758d2f84a6b` |

- Made by the isle agent for Hornmere, Stagheath, Saltsound and Whitepeak
  (working names `<isle>-painted-*`; `hornmere-painted-scree` is
  `painted-fell-scree` here). Generator: the built-in image generation tool
  through Codex (the gpt-image-bridge skill), 1024x1024 RGB, with
  `painted-grass-tussock.png` attached as a style reference only.
- Made seamless with `make_seamless.py` (1024 px; wrap difference 1.3 to 3.2
  times the neighbour difference, the grass tiles' range) and checked tiled
  3x3. One tile alone repeats visibly, as the grass tiles do: name two or
  three per set.
- Mean sRGB: snow (220, 231, 247), frost scree (202, 214, 231), heather (132,
  93, 87), moor grass (122, 108, 46), barrens (156, 133, 158), ash grass (144,
  117, 140), fell scree (140, 133, 94).

Prompts, in the pack manifests' structure. The shared tail:

> Style/medium: chunky hand-painted stylised fantasy game ground (Oldcraft style), bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its green colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.

- `painted-snow.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a windblown mountain snowfield painted as broad soft overlapping drifts and scalloped wind ridges 1 to 3 m across, each drift a few bold curved brush strokes, with shallow pale blue hollows between them and a few flat wind-polished icy patches, so the tile reads as painted drifts and tonal waves even when it is very small on screen. Colour palette: bright snow white close to RGB (236, 241, 247), drift crests near white (248, 250, 252), hollows a soft cool blue (196, 212, 232), a few deeper blue-lilac creases (170, 188, 216); no rock, no earth, no grass, no footprints, no sparkles.
- `painted-frost-scree.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: thin crusted snow over frozen alpine ground: broad patches of white snow 1 to 2 m across broken by flat grey-blue frost-shattered stones and slabs 0.3 to 0.9 m in loose drifts, with a few tufts of straw-pale frost grass, painted in bold simple brush shapes so it reads as snow patches and stone drifts even when very small on screen. Colour palette: snow white (232, 238, 245), blue shadow snow (190, 205, 226), stones cool grey (128, 136, 150) with paler tops (168, 174, 184), frost grass straw (186, 176, 132); no brown earth, no green.
- `painted-heather.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a sunny heather moor seen from above: rounded cushions of flowering heather 0.6 to 1.5 m across in dusky rose-purple, interlocking with tussocks of olive and straw moor grass and a few dark peaty gaps, each cushion a few bold dabbed brush strokes, so the tile reads as a patchwork of purple and olive mounds even when it is very small on screen. Colour palette: heather rose-purple (150, 96, 140) with lighter bloom (186, 132, 170) and deep plum shade (96, 62, 96), moor grass olive (124, 128, 70) with straw tips (170, 160, 96), peat brown (84, 66, 54) sparse; no bright green lawn, no flowers of other colours, no stones.
- `painted-moorgrass.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: rough upland moor grass seen from above: big rounded tussocks of dry olive and straw-gold grass 0.8 to 2 m across with darker olive-brown hollows between them and a few small sprigs of purple heather, a few broad sweeping brush strokes per tussock in several directions (no single overall slant), so it reads as bold light and dark tussocks even when very small on screen. Colour palette: olive (118, 122, 62), straw gold crowns (176, 162, 92), deep hollows (78, 80, 48), heather sprigs dusky purple (140, 92, 132) sparse; no bright green, no bare stone.
- `painted-barrens.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: the dusty floor of a violet crystal barrens seen from above: wind-scoured ashen ground painted in broad soft plates and drifts 1 to 3 m across, lilac-grey dust with paler chalky patches and darker plum hollows, a few wide shallow cracks, scattered flat slate chips and a few tiny amethyst gravel glints in loose groups (not an even field), bold simple brush shapes so it reads as plates and drifts even when very small on screen. Colour palette: lilac-grey dust (150, 138, 158), chalky pale patches (186, 176, 190), plum hollows (104, 90, 116), slate chips (92, 88, 104), amethyst glints (150, 104, 196) very sparse; no green, no brown earth, no sand yellow.
- `painted-ashgrass.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: sparse dusky steppe on violet ash: rounded tufts and low cushions of dry plum-lilac and ash-grey grass 0.5 to 1.2 m across with bare lilac-grey dust between them, each tuft a few bold leaf-shaped brush strokes, so it reads as soft tufts and dust drifts even when very small on screen. Colour palette: dusky plum grass (128, 104, 134), ash-lilac tips (176, 160, 180), bare dust (156, 144, 160), deep plum shade (88, 72, 98); no green, no yellow straw, no stones.
- `painted-fell-scree.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: high alpine fellfield seen from above: flat frost-shattered pale granite slabs and rounded stones 0.3 to 1.2 m in loose drifts on gritty tan-grey gravel, with cushions of short alpine turf and moss 0.5 to 1.5 m across growing between them and a few tiny white and yellow alpine flowers, bold simple brush shapes so it reads as stone drifts and green cushions even when very small on screen. Colour palette: granite pale warm grey (176, 170, 158) with shade (128, 124, 116), gravel tan-grey (150, 140, 122), alpine turf yellow-green (112, 134, 52) covering about a third of the tile, moss deeper green (78, 104, 44); no brown mud, no snow.

## Painted cliff face (2026-11-29)

`cliff-limestone-painted.png` (`cliff_painted`, repeat 8 m) replaces
`cliff-rock-face.png` as the steep-face rock layer
(`LookProfile.ROCK_FACE_TEXTURE`). The first one's fine cracked blocks read
noisy and photographic beside the hand-painted cliff blocks of the kit, worst
on Warrenmead's and Boarsend's sea cliffs.

| File | Repeat | Source SHA-256 (generated) | Seamless tile SHA-256 | File SHA-256 |
|---|---:|---|---|---|
| `cliff-limestone-painted.png` | 8 m | `12b981f697a46b6380b86372bdfe38da0f77d7e219e5da08da91d399c1b8cff9` | `625a27d3db27e561f7d060fce367da60235f960b902e4773707eaaf750e2c0ea` | `5b302696fae1a785b9fec53cd62fca2f612594c03beb5659b29b21877af21df5` |

- Hand-painted limestone cliff face, vertical planes and cracks; generated by
  the lead session with gpt-image-bridge on 2026-11-29 (the prompt was not
  kept on disk); `make_seamless.py --size 1024 --band 0.3 --flatten 0.05`.
- Re-toned to the first texture's mean colour: each channel times one gain in
  linear light (0.672, 0.772, 0.836), mean sRGB (164, 153, 130) against the
  first one's (163, 152, 128). The look divides the rock face by its mean and
  keeps `ROCK_FACE_HUE` of its hue, so with the same mean every isle's cliffs
  keep their colour (the ground's, or the isle's `rock_face_colour`) and only
  the structure is new. Its fissures run up the tile, and the layer maps the
  tile's vertical to the world's, so they stand on a cliff.
- `cliff-rock-face.png` stays registered (`cliff_rock`) and unused.

## More themed paint sets: barley and amber (2026-11-29)

Three tiles from the isle agent for Hearthcroft and Twinbrook, whose ground is
barley gold and autumn amber: by the grass test it is not vegetation at all
(red well over green), so those isles reach the painted ground through
`ground.paint_all` with these as their `paint_textures`, in the tiles' own
colours.

| File | Name | What | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---|---|---:|---|---|
| `painted-barley.png` | `painted_barley` | barley-gold and straw croft pasture tussocks | 7 m | `bc46720a95ae0cfac155ca3b654fb3e222cbbdf12165aa36fb11ff39a48398a8` | `8dc0871c408a388ba609813897fd7a8f0f923648ceabd5917a3b852dec5192ec` |
| `painted-amberfloor.png` | `painted_amberfloor` | amber, orange and russet autumn floor | 8 m | `20fa2220a31a8227b4a22d3b9a90592a4a297178d5aa120e0dd44f21a6ad62d4` | `2135ec44453c8173ba977636869f4f725129dc3e776cc189d904793609fa6021` |
| `painted-ambergrass.png` | `painted_ambergrass` | ochre and amber meadow tussocks with fallen leaves | 7 m | `fd1990ce2b8a182842add06c23a87516027abcbced29ece5b555c1a5316bf65c` | `00e8e98c99729a10d656f6105945ae6de58d41e43ace282a3dbf8259612cbea7` |

- Working names `hearthcroft-painted-barley`, `twinbrook-painted-amberfloor`,
  `twinbrook-painted-ambergrass`. Generator and style reference as the themed
  sets above (gpt-image-bridge, 1254x1254 RGB, `painted-grass-tussock.png` as
  style reference only, the same shared prompt tail); made seamless at 1024 px
  with `make_seamless.py`; wrap difference 1.5 to 3.1 times the neighbour
  difference; checked tiled 3x3.
- Mean sRGB: barley (185, 135, 54), amber floor (159, 87, 25), amber grass
  (158, 105, 39).

Prompts:

- `painted-barley.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: dry croft pasture at harvest time seen from above: big rounded tussocks of sun-bleached barley-gold and straw grass 0.8 to 2 m across with ochre-brown stubble hollows between them and a few small tufts of dry olive green, a few broad sweeping brush strokes per tussock in several directions (no single overall slant), so it reads as bold light and dark tussocks even when very small on screen. Colour palette: barley gold (190, 160, 80), straw crowns (214, 190, 112), ochre-brown hollows (128, 100, 52), olive tufts (120, 122, 60) sparse; no bright green, no bare stone, no flowers.
- `painted-amberfloor.png` (the agent supplied its prompt afterwards; the tile came back with a lower-left to upper-right slant despite it):
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: an autumn woodland floor seen from above: broad overlapping drifts of fallen maple and oak leaves 0.8 to 2 m across in amber, russet and gold, each drift a few bold brush strokes, over dark moss-brown earth with a few low cushions of olive moss and dry ochre grass tufts, shapes turned in several directions (no single overall slant), so it reads as bold warm drifts and dark hollows even when very small on screen. Colour palette: amber (196, 128, 44), russet (150, 76, 36), gold (214, 170, 70), dark earth (84, 62, 38), olive moss (96, 104, 52) sparse; no bright green, no bare stone, no single leaves drawn one by one.
- `painted-ambergrass.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: dry autumn meadow grass in a maple wood seen from above: big rounded tussocks of ochre and amber grass 0.8 to 2 m across with warm brown hollows between them and a light scatter of small fallen red and gold leaf clusters, a few broad sweeping brush strokes per tussock in several directions (no single overall slant), so it reads as bold light and dark tussocks even when very small on screen. Colour palette: ochre (176, 134, 60), amber crowns (204, 150, 62), brown hollows (92, 70, 40), fallen leaf clusters russet red (160, 60, 40) and gold (214, 170, 70) sparse; no bright green, no bare stone.

## Paint-set tiles from the other isle agents (2026-11-30)

Six more tiles for `ground.paint_textures` / `paint_bare_textures`. Four were made by the isle agent for Warrenmead,
Boarsend, Pinebrow and Brambleshaw (who also lays them as authored patches from the kit textures folder; these are
copies under look names), two by the agent for Ringholm and Ravenhead.

| File | Name | What | Repeat | Source SHA-256 (generated) | File SHA-256 |
|---|---|---|---:|---|---|
| `painted-leaf-litter.png` | `painted_leaf_litter` | fallen oak and chestnut leaves with moss cushions | 5 m | `5aa31a41e9e7737a95b9c0853e0fba2a1b1ce6aa863b41a6188a1193fdb9a3f8` | `db34352a979f036f446c9df1b130975d0987498f5874a879b0dc38a4eff1f047` |
| `painted-needle-duff.png` | `painted_needle_duff` | russet pine-needle duff with cones and a few stones | 6 m | `80e898dd3945cbf5e4e75e12cf3bab0e89f8b77530211fb981bcabe0e2478889` | `d8489c7fae930831c9421944c280647d9b942178b061e99fb307f504ba46b533` |
| `painted-chalk-turf.png` | `painted_chalk_turf` | cropped downland turf with bare chalk scars | 8 m | `5de9046c69a97bd77c5c0b9be10ae309ba110a492b1e56352d3e6cfeab0a6013` | `d19d2007b8dc3990606fa193fcddd48b05958a55e07a9dc69822ef0d5378eeb9` |
| `painted-flower-meadow.png` | `painted_flower_meadow` | lush meadow with wildflower drifts | 8 m | `60f438f96c1fea70759040ae7b2ce947c28126939b83488943a40386072a88bd` | `fb560b5a2f69f4ccf97ca3ececf42dea4518b06585e7957939621ab36796a113` |
| `painted-steppe.png` | `painted_steppe` | dry golden steppe: straw clumps on sandy earth | 8 m | `33046fff0a15149d388fee39fa7ec80355400861266a01e947df18cd12beeae6` | `74305207f88332789d7eeb7a4c585ac72e8a85210eb9aad62be1ddb9c58a64eb` |
| `painted-basalt-moor.png` | `painted_basalt_moor` | basalt moor: olive turf cushions, dusky heather, charcoal stones | 8 m | `c351ffde91d8861f1a099c7cc97e2f8f33c62bb1181f62578f442e65d11f80d6` | `f4cb89be472268e11eb1b24b32a1a8784db8141ec4ca00ae806857a0470365e7` |

- Generator for all six: the built-in image generation tool through Codex (the gpt-image-bridge skill), one take
  each; made seamless at 1024 px with `make_seamless.py` (the last two with `--band 0.45 --flatten 0.3` and the
  cliff model texture `kit-lf-cliff-wall-1` as style reference, as the painted grass tiles); each checked tiled 3x3.
  Wrap difference 1.1 to 2.9 times the neighbour difference.
- Mean sRGB: leaf litter (107, 80, 48), needle duff (121, 83, 55), chalk turf (141, 156, 63), flower meadow (108,
  137, 35), steppe (206, 158, 93), basalt moor (95, 93, 56).
- The first four's full provenance (shared tail, flags) is the agent's `provenance.json`, kept with the run records;
  the prompts are below.

Prompts:

- `painted-leaf-litter.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: the floor of an old oak and sweet chestnut wood seen from above: a thick carpet of big fallen leaves painted as overlapping bold leaf-shaped dabs 0.3 to 0.6 m long in russet, ochre and warm brown, with rounded cushions of bright moss 0.5 to 1.2 m across, a few fallen twigs and acorns or chestnut husks, and small dark umber gaps of bare soil, so the tile reads as leaf drifts and moss cushions even when it is very small on screen. Colour palette: russet leaves (150, 88, 44), ochre leaves (184, 132, 62), warm brown (116, 76, 44), moss green (92, 128, 52) with lighter tops (126, 156, 64), dark soil gaps (66, 48, 34); no grey stone, no flowers. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-needle-duff.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 7 m. Primary request: the floor of a dry pine wood on a ridge seen from above: a soft carpet of fallen pine needles painted as broad swirling drifts and fans of rust and tan brushwork 0.5 to 1.5 m across (drifts, not single needles), with a few chunky pine cones, scattered flat lichen-grey stones 0.3 to 0.7 m, small cushions of dull green moss and tufts of dry heath grass, so the tile reads as needle drifts with stones and moss even when it is very small on screen. Colour palette: rust needles (156, 98, 54), tan needles (186, 142, 88), deep brown between drifts (92, 64, 44), moss (96, 122, 60), dry grass (170, 160, 96), stones cool grey (150, 150, 146) with lichen (176, 180, 150); no bright green lawn, no flowers. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-chalk-turf.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a chalk downland seen from above: short springy sheep-cropped turf in rounded tufts 0.5 to 1.2 m across, broken by irregular patches of bare pale chalk and flat chalk rubble 0.6 to 1.8 m across with a few larger flat chalk stones, and scattered dabs of tiny wildflowers (yellow, white, a little violet) painted as simple dots in loose drifts, so the tile reads as turf with chalk scars even when it is very small on screen. Colour palette: turf bright yellow-green (118, 152, 58) with deeper olive green between tufts (88, 118, 46), chalk cream-white (228, 221, 200) with warm grey shadows (176, 166, 142), flower dots yellow (236, 204, 70), white (244, 240, 226), violet (150, 120, 190); no brown earth, no dark rock. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-flower-meadow.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a lush hay meadow between hedged fields seen from above: soft rounded clumps of long meadow grass 0.6 to 1.4 m across in two or three greens, with loose drifts of wildflowers painted as clusters of simple bold dots and small petals (buttercup yellow, daisy white, a little poppy red and clover pink), each drift 1 to 2 m across and unevenly spaced, so the tile reads as grass clumps with flower drifts even when it is very small on screen. Colour palette: meadow greens (104, 146, 56), (132, 166, 64) and deeper (78, 116, 48), yellow (238, 206, 72), white (246, 242, 228), red (206, 72, 58), pink (222, 150, 176); no bare earth, no stones. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-steppe.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: dry golden steppe ground at the edge of a desert: sun-bleached sandy earth painted in broad soft lighter and darker drifts 1 to 3 m across, covered about half by loose clumps and tussocks of dry straw-gold grass 0.5 to 1.5 m across (each clump a few bold leaf-shaped brush strokes, in several directions, no single overall slant), a few patches of bare cracked pale earth and a few small flat sandstone pebbles in loose groups, so the tile reads as painted straw clumps and sandy drifts even when it is very small on screen. Colour palette: warm straw gold close to RGB (176, 150, 84), sun-bleached tips towards (205, 182, 112), olive-gold shaded clumps towards (128, 112, 58), bare sandy earth (190, 160, 110); no green lawn, no flowers, no dark brown.
- `painted-basalt-moor.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: windswept moorland turf on a dark basalt headland: short tough grass and low heather painted as broad soft cushions and tussocks 0.5 to 2 m across in muted olive and grey-green, with a few dusky purple-brown heather patches, scattered dark charcoal basalt gravel and flat dark stones showing through in loose groups (not an even field), bold simple brush shapes in several directions (no single overall slant), so it reads as painted cushions of turf and dark stone even when very small on screen. Colour palette: muted olive green close to RGB (96, 104, 62), lighter wind-dried tips (132, 132, 84), deep hollows (58, 68, 48), heather patches dusky mauve-brown (98, 78, 82), basalt stones charcoal (62, 62, 68); no bright lawn green, no flowers, no sand.

## Hand-painted sand (2026-11-30)

Agent A's hand-painted replacement for the photographic `beach_sand` class tile, registered as a name of its own so
a region chooses it per slot (`ground.class_textures`, slot `sand`). Adopted by the lead after in-game pairs on
Boarsend's beaches (soft drifts, no seam, no lattice); each isle sets it in its own trims. It is a second take: the
first carried shells, pebbles and twigs that drew a lattice at the tile's single fixed repeat, and a hairline seam.
A shingle and a soil tile of the same batch were trialled and not adopted (even half-metre cobbles in place of fine
scree; orange-brown fields with a toothed edge) and are not in the repository.

| File | Name | Subject | Repeat | Slot | SHA-256 | Raw SHA-256 |
|---|---|---|---|---|---|---|
| `painted-beach-sand.png` | `painted_beach_sand` | plain windblown beach sand, drifts only | 6 m | sand | `08e81c5d87681702f18fb942622815ba4ec90304913f4d7506e57a40a914194b` | `aba8c7761ca0c5b4879e3099b89dbeaea86b0db79d61f7e04ff5913cdce65d7b` |

- Generator: the built-in image generation tool through Codex (the gpt-image-bridge skill); made seamless at
  1024 px with `make_seamless.py --band 0.3`; checked tiled 3x3. Full provenance (flags, shared prompt tail)
  is the agent's `provenance.json`, kept with the run records.
- Mean sRGB: (228, 190, 124).

Prompts:

- `painted-beach-sand.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 6 m. Primary request: plain warm beach sand seen from above, nothing but sand: broad soft overlapping windblown drifts 0.6 to 1.5 m across with gentle scalloped edges in two or three close sand tones and a broad soft value drift, every part of the tile alike, with no single object or accent anywhere, so that it can repeat without any landmark showing. Colour palette: sand (222, 198, 150), lighter crests (236, 218, 176), slightly darker hollows (200, 174, 128). Absolutely no shells, no pebbles, no stones, no seaweed, no twigs, no footprints, no straight ripples or stripes, no green. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.

## Heather carpet (2026-11-30)

A second take of the heather tile for Stagheath, by the isle agent: the first (`painted_heather`) is half cushions,
half moor grass, and mixed with the moor-grass tile by the paint set's own masks it drew evenly spaced pink cushions
(a polka-dot lattice at the play camera). This one is heather edge to edge with tonal drifts; the masks do the mixing.

| File | Name | Subject | Repeat | SHA-256 | Raw SHA-256 |
|---|---|---|---|---|---|
| `painted-heather-carpet.png` | `painted_heather_carpet` | continuous flowering heather, tonal drifts | 8 m | `6ad0c847a266f1e24ab71786d7b38a1720aec771fddc4243e7305ad9043776cc` | `218c32fd937ecad142105fc0cfb40f8b242f0256b6b3ee286241c5da0aabe342` |

- Generator and pipeline as the themed paint sets above (the gpt-image-bridge skill, `make_seamless.py` at 1024 px);
  checked tiled 3x3; wrap difference x 0.022 / y 0.036 against 0.008 between neighbours; mean sRGB (137, 79, 106).

Prompt:

> Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 8 m. Primary request: a dense carpet of flowering heather seen from above, the whole tile covered edge to edge by heather with no grass tussocks and no bare gaps: broad soft irregular masses of dusky rose-purple bloom 1.5 to 3 m across flowing into deeper plum-brown shaded masses and a few paler mauve sun-bleached drifts, painted with bold dabbed brush strokes of different sizes, uneven and organic, with NO regular rows, NO grid and NO evenly spaced round cushions, so the tile reads as one continuous rolling blanket of heather with large tonal drifts even when very small on screen. Colour palette: heather rose-purple (146, 96, 138), paler mauve bloom (178, 134, 168) in a few drifts, deep plum-brown shade (98, 66, 92), a little olive-brown woody stem colour (104, 92, 70) showing through sparsely; no green lawn, no yellow straw, no stones, no other flowers.

## Hand-painted class tiles, second takes: scree and furrowed soil (2026-11-30, trial)

The first shingle take turned fine scree into even half-metre cobbles and the first soil take turned the fields
orange-brown with a toothed edge; neither was adopted or kept.
These are agent A's second takes to the lead's brief, on trial per slot like the first. The scree comes with and
without its few larger stones: a class tile is drawn alone at one repeat, so each larger stone is a landmark every
6 m.

| File | Name | Subject | Repeat | Slot | SHA-256 | Raw SHA-256 |
|---|---|---|---|---|---|---|
| `painted-scree.png` | `painted_scree` | fine angular scree in drifts, a few larger flat stones | 6 m | rock | `16875de0c02b6feca846c12c75faea5eac4942a3ead8c293604e141af4e0abc0` | `4396d15c6b82ba7f4074ababd65b731280207f313d0c7fd30d60eea72f15730d` |
| `painted-scree-plain.png` | `painted_scree_plain` | fine scree in soft drifts, no stone larger than the rest | 6 m | rock | `5bb6fbf9179c1fae37163dbfffcee1c3d02a8790d456a22b4b5bfbe1d01f1890` | `58f6fecddf3b34ef2938eeb80c1ccf0c1aac71e336308a7b309db74a6924f4df` |
| `painted-furrow-soil.png` | `painted_furrow_soil` | dark cool-brown soil, fine wandering furrows | 5 m | soil | `0c1c9761d46b0d498a3f235d81e728d5161415568c0efc975f09833ea9bdfb6b` | `b30cb3a47fac18dd31d03d3535d71d0b7a1a3fec073c60b1de041ead206d033f` |

- Generator and pipeline as the first takes (the gpt-image-bridge skill, `make_seamless.py --band 0.3` at 1024 px,
  each checked tiled 3x3); full provenance is the agent's `provenance.json`, kept with the run records.

Prompts:

- `painted-scree.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 6 m. Primary request: fine limestone scree seen from above: a loose bed of small angular chips and gravel 3 to 12 cm across painted as soft speckled drifts in two or three close grey tones (drifts and tonal patches, not single stones drawn one by one), with only a few larger flat angular stones 0.25 to 0.5 m at irregular, uneven spacing, each a single bold brush stroke with a lighter top, so the tile reads as fine grey scree with the odd bigger stone and never as cobbles or paving. Colour palette: scree warm limestone grey (170, 162, 146), lighter drifts (196, 188, 170), darker gritty hollows (132, 124, 110), larger stones (186, 178, 160) with tops (212, 204, 186). Absolutely no even cobbles, no regular spacing, no moss, no lichen spots, no grass tufts, no dark basalt. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-scree-plain.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 6 m. Primary request: fine limestone scree seen from above, nothing but scree: a loose bed of small angular chips and gravel 3 to 12 cm across painted as soft speckled drifts in two or three close grey tones with a broad soft value drift (drifts and tonal patches, not single stones drawn one by one), every part of the tile alike, and no stone larger than the rest anywhere, so that it can repeat without any landmark showing. Colour palette: scree warm limestone grey (170, 162, 146), lighter drifts (196, 188, 170), darker gritty hollows (132, 124, 110). Absolutely no large stones, no boulders, no cobbles, no slabs, no moss, no lichen spots, no grass tufts, no dark basalt. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
- `painted-furrow-soil.png`:
  > Use case: tiling ground albedo texture for a stylised 3D game seen from a high game camera 25 m away. Asset type: square seamless albedo-only tile, intended world repeat about 5 m. Primary request: dark, rich, freshly tilled field soil seen from above, nothing but earth: a fine, slightly irregular furrow texture of narrow soft ridges about 0.25 m apart that wander and break up (hand-painted, not ruled lines), with small crumbly clods along the ridges, every part of the tile alike, no single object or accent anywhere. Colour palette: dark cool chocolate brown (74, 56, 46), ridge tops a little lighter (98, 76, 62), furrow shadows deep umber (52, 40, 34). Absolutely no orange or red-brown, no stones, no straw, no seedlings, no grass, no big clods. Style/medium: chunky hand-painted stylised fantasy MMO game ground, bold simplified brush shapes with soft painted edges, the same hand as Image 1 (style reference only: an approved hand-painted grass ground tile that shows the brushwork, shape size and level of detail wanted; do not copy its layout or its colour). Composition/framing: flat orthographic top-down square tile, evenly distributed detail with no centre feature; left/right and top/bottom edges must wrap seamlessly with no framing or edge treatment. Lighting/mood: uniform neutral diffuse albedo only. Constraints: both-axis seamless repeat; texture only; diffuse base colour only. Avoid: photographic detail, tiny noise, single blades or single needles drawn one by one, edge frame, borders, vignette, gradients across the tile, cast shadows, highlights, directional lighting, perspective, horizon, text, logos, watermark.
