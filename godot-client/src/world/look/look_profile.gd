class_name LookProfile
extends RefCounted
## Painted ground is the default. It keeps the map lighting and paints the
## terrain. The Landfall Isles also get local contact shade, shallows, clouds,
## leaf and snow detail on selected trees, and a cutaway through trees that
## hide the player. The outdoor trails have their own terrain and water.
## Full painted adds the
## global grade, foliage, water grading and grass. Original uses the map's
## own materials, sky and lighting.
## Overhead text is composited separately in every mode (WorldTextOverlay).
## LookSwitch updates loaded roots live; generations also distinguish the two
## painted modes so chunks completed on loader workers are reconciled safely.
## The linear renderers (Forward+ and Mobile) and the compatibility renderer
## keep their own material trims; Mobile takes Forward+'s (`linear_renderer`).
##
## The constants live here, not beside the code that uses them, so the whole
## look can be read, compared and retuned in one place. They are every map's
## defaults: what a map or region does differently (its grade and ground
## trims, grass palette, fallback sky, sea, extra foliage names) lives in its
## own file, regions/<id>.json, read through `region` and the accessors below
## it (see regions/README.md), so one region can be retuned without touching
## another's. They are tuned for the
## isometric camera's default framing (pitch -60, 26 m away). There four
## fifths of the frame is ground, so the grade matters more than the sky; only
## the low views (pitch -30 and -20) reach the horizon.

## The environment variable that overrides the player's switch for a
## developer or a test: original, painted_ground, full_painted. Legacy 0/1
## force Original/Full painted. Unrecognized values leave the player's choice.
const ENABLE_VARIABLE := "ELORIA_LOOK"
## Legacy boolean default used by older full-look authoring/capture tests.
const LOOK_DEFAULT := true
## Appearance is independent of graphics quality. The legacy boolean API and
## ELORIA_LOOK=0/1 remain available to old captures and authoring tools.
enum Mode { ORIGINAL, PAINTED_GROUND, FULL_PAINTED }
const MODE_NAMES: Array[String] = ["original", "painted_ground", "full_painted"]
const MODE_DEFAULT := Mode.PAINTED_GROUND
## Ground-local chroma trim, replacing the shared grade in Painted ground.
const GROUND_LOCAL_SATURATION := 0.86
## On every material the pass puts in place of another (a painted ground or
## crown, a decoded sea or river, a kept signature colour): the material it
## stands in for, which LookSwitch puts back when the look is switched off.
const SOURCE_META := &"look_source"
## An override already styled by a scene must restore to that override,
## even when it happens to match the mesh's own material.
const OVERRIDE_META := &"look_interior_override"
## Picks another tone curve for an A/B capture ("agx", "aces" or "filmic").
## Unset, the pass uses TONEMAP_CURVE.
const TONEMAP_VARIABLE := "ELORIA_LOOK_TONEMAP"

# --- Graphics quality ----------------------------------------------------------

## The settings window's "Graphics quality". HIGH draws everything, exactly as
## the client drew before the setting existed; the lower two give up what costs
## most for what it adds to a frame (QUALITY_PRESETS). ActorRenderQuality uses
## the same enum order for mesh LOD, actor shadows and cape cloth, so this one
## player-facing setting controls world and character cost together.
enum Quality { LOW, MEDIUM, HIGH }
## How each quality is written in the settings file ([graphics] quality) and in
## QUALITY_VARIABLE, by Quality.
const QUALITY_NAMES: Array[String] = ["low", "medium", "high"]
const QUALITY_DEFAULT := Quality.HIGH
## Overrides the player's quality for a developer or a test ("low", "medium" or
## "high"; anything else leaves the player's choice).
const QUALITY_VARIABLE := "ELORIA_LOOK_QUALITY"
## Overrides single entries of the quality in use ("ssao=0,shadow_splits=2"),
## for measuring what each one costs and what it adds to a frame.
const QUALITY_TRIM_VARIABLE := "ELORIA_LOOK_QUALITY_TRIM"
## What each quality draws. The shadows are the directional sun's: its
## cascades (`shadow_splits`, 1, 2 or 4), the shadow atlas's side in pixels
## (`shadow_atlas`) and the filter its edges are sampled with (`shadow_filter`,
## RenderingServer.ShadowQuality, from 0 hard to 5 ultra). They apply whether
## the look is on or off: they are the renderer's, and with the look off HIGH
## is develop's own frame. The rest is the look's and applies only while it is
## on: SSAO and SSIL (Forward+ only), glow, and the grass beds (`grass`).
##
## HIGH must stay the renderer's defaults (Godot's directional shadow atlas of
## 4096 at 16 bits, soft-low filtering, four cascades; test_look_settings.gd
## checks it against the project settings) and the pass as tuned.
##
## Measured, not guessed: each entry was taken away from HIGH on its own
## (QUALITY_TRIM_VARIABLE), over the pilot's eight gameplay and low views in
## Forward+ at 1440x900, uncapped, on an RTX 5080 laptop GPU, where HIGH's 3D
## view costs 1.39 ms of GPU time (the review's settings notes have the
## tables). Of that, SSIL is 0.18 ms (13 %), a 4096 atlas over a 2048 one
## 0.18 ms (13 %), the grass 0.18 ms (13 %, and a tenth of the primitives),
## glow 0.06, SSAO 0.05 and soft-low over hard filtering 0.03; four cascades
## over two cost 0.04 ms of GPU but a fifth of the draw calls and a quarter of
## the primitives, which is what a slower machine's CPU and vertex work pay.
## Two things were measured and left out: thinning the grass (0.82 of its
## reach at 0.7 of its density) halved its tufts but saved 0.02 ms, a tenth of
## what the whole bed costs, so MEDIUM keeps the full beds; and the painted
## sky's clouds cost nothing measurable even in the -15 degree horizon views,
## so every quality keeps them.
##
## MEDIUM gives up SSIL, the look's costliest pass and its subtlest (bounce
## light in the shade), and two of the cascades: about a sixth of the GPU
## time, a fifth of the draw calls, a quarter of the primitives. LOW keeps the
## grade, the painted ground and crowns and the painted sky, and gives up
## every screen-space pass, the glow and the grass, and draws the shadows into
## a 2048 atlas with hard edges: cheaper than the look off at HIGH. LOW also
## gives up the steep-face rock layer (`rock_face`, ROCK_FACE_TEXTURE): two
## more texture samples on every cliff pixel, where its planar ground streaks
## as it always did.
const QUALITY_PRESETS := {
	Quality.LOW: {"shadow_splits": 2, "shadow_atlas": 2048, "shadow_filter": 0,
		"ssao": false, "ssil": false, "glow": false, "grass": false, "rock_face": false,
		"water_shore": false},
	Quality.MEDIUM: {"shadow_splits": 2, "shadow_atlas": 4096, "shadow_filter": 2,
		"ssao": true, "ssil": false, "glow": true, "grass": true, "rock_face": true,
		"water_shore": true},
	Quality.HIGH: {"shadow_splits": 4, "shadow_atlas": 4096, "shadow_filter": 2,
		"ssao": true, "ssil": true, "glow": true, "grass": true, "rock_face": true,
		"water_shore": true},
}
## The shadow atlas's depth, which no quality changes (Godot's default).
const SHADOW_ATLAS_16_BITS := true

# --- Grade (layer L1) --------------------------------------------------------

## The tone curve every outdoor map is graded through. The manifests disagree:
## Lantern Reach declares Filmic with a white of 1, which clips every bright
## channel and is why its grass and trail read neon; Four Gates declares
## Filmic with a white of 9, which folds its pale stone into flat grey; and
## Amberwood declares nothing, so it falls back to a linear curve that leaves
## its ground dull and dark. One curve gives the three places one exposure
## language, and the continent's seams need one anyway: the lighting manifest
## blends between neighbours every 100 ms, but the curve is only chosen at
## bind, so a player who walked in from Four Gates saw Amberwood through Four
## Gates' curve and one who logged in there saw it linear.
##
## AgX, from a compatibility-renderer A/B at matched mid-grey: ACES had the
## most contrast but blew Four Gates' paving out (luminance 167 against 144)
## and crushed 3 % of Lantern Reach's low view to black; Filmic kept Lantern
## Reach's trail neon orange; AgX rolled the pale stone off softly, turned the
## trail to sand and the red maples towards copper, and crushed nothing.
const TONEMAP_CURVE := "agx"
## Each curve with the exposure that puts mid-grey near the same display
## value, so an A/B compares the curves' shapes rather than their brightness.
## AgX's contrast is its own; the other two shape contrast by their white.
## AgX carries all of the grade's contrast (see CONTRAST): 1.35 against its
## default 1.25 opens Amberwood's value spread from 26 to 33. Forward+ rolls
## the highlights off harder than the compatibility renderer (the brightest
## tenth of a Four Gates or Lantern Reach frame 15-25 levels lower at the same
## mid-grey), which left its frames flat (value spread 24-37 against 40-45);
## it takes 1.65, with SATURATION_FORWARD taking back the chroma a stronger
## per-channel curve adds and TOE_LIFT the blacks it deepens. AgX's white
## (agx_white) was tried as the highlight lever and changed nothing measurable.
const TONEMAP_CURVES := {
	"agx": {"mode": Environment.TONE_MAPPER_AGX, "exposure": 1.15,
		"white": 1.0, "agx_white": 16.29, "agx_contrast": 1.35,
		"agx_contrast_forward": 1.65},
	"aces": {"mode": Environment.TONE_MAPPER_ACES, "exposure": 1.0,
		"white": 3.0},
	"filmic": {"mode": Environment.TONE_MAPPER_FILMIC, "exposure": 1.15,
		"white": 4.0},
}

## The adjustment's own contrast, left neutral. It is a straight line through
## display mid-grey applied to each channel after the curve, so it drives the
## smallest channel of a dark saturated colour to zero: at 1.08 the dark side
## of the red maples went from (32, 23, 16) to (16, 6, 1) and the navy slate at
## Four Gates' east gate to (2, 12, 25). Even 1.03 crushed 3 % of that frame.
## Raising AgX's own contrast instead gave the same value spread with those
## colours intact, because its curve eases into black rather than clipping.
const CONTRAST := 1.0
## A toe under the curve, drawn after it as a per-channel lookup on display
## values: a display value x below TOE_END is lifted by TOE_LIFT * (1 -
## x / TOE_END)^2, so black itself becomes TOE_LIFT and the lift has run out,
## smoothly, by TOE_END. It keeps the darkest authored colours (the navy slate
## at Four Gates' east gate, the coppice's dark timber and the maples' crimson
## shade, 5-6 % of those frames below luminance 20 once the curve's contrast
## was raised for Forward+) out of black without greying the mid-tones the
## contrast is for. 0 turns it off. At 0.045 up to 0.2 the shade was still
## crushed where dark ground turns from the sun: the Grey Moors' steep peat
## facets at gm_wild came out (22, 19, 17), 12 % of the frame below luminance
## 20 against develop's 0.1 %, and Cinderbank's timber crates black; the
## shade is meant cool, not black.
const TOE_LIFT := 0.06
const TOE_END := 0.28
## Saturation for a map that declares none. Below 1 because the tone curve adds
## chroma: AgX's contrast acts on each channel apart, and at 1.0 it took
## Amberwood's orange leaf litter and Four Gates' lime grass most of the way to
## neon. At 0.9 Amberwood still measured 0.60 (the reference frames average
## 0.51). Forward+ takes less for its stronger curve (AGX contrast 1.65): at
## 0.8 there Lantern Reach measured 0.75 and Amberwood 0.57.
const SATURATION := 0.86
const SATURATION_FORWARD := 0.69
## A region's signature materials (its file's `props.keep_words`: crystals,
## jade) have their chroma scaled by this before the grade takes it back
## (LookFoliage.keep_chroma), about the inverse of the saturation above, so
## they land near the colour develop drew them.
const KEEP_CHROMA := 1.15
const KEEP_CHROMA_FORWARD := 1.45
## How much of a manifest's own saturation boost survives. Amberwood declares
## 1.3, which has never been visible because nothing enabled the adjustment;
## at full strength it turns the red maple kit neon. A third of it warms the
## autumn palette without that.
const SATURATION_BOOST_SHARE := 0.33

## The key light is warmed, not re-aimed: the continent's regions share one
## sun heading and a crossing must not turn it. Multiplied into whatever colour
## the manifest and the hour give it. It turns Four Gates' lime grass towards
## chartreuse (hue 81 to 69-71 degrees); holding its blue back to 0.97 fixed
## little of that and cooled every frame (red minus blue down 9 levels) and
## greyed the roads, so the grass is turned back in the ground paint instead
## (LookProfile.VERGE_GREEN_RED).
const SUN_WARMTH := Color(1.0, 0.98, 0.94)
## Forward+ lights in linear light and adds bounce (SSIL) from warm ground, so
## the same warmth landed its roads rose (hue 17-29 degrees against 43 in the
## compatibility renderer) and its grass mustard. It takes a milder warmth.
const SUN_WARMTH_FORWARD := Color(1.0, 0.99, 0.97)
## A little more key than the manifests give, and no more: at 1.1 the first
## capture bleached Four Gates' pale stone without shading anything better.
const SUN_ENERGY_SCALE := 1.04
const ISLAND_GL_SUN := 0.77

## Shadows read cool against a warm key. Every outdoor manifest's ambient is
## lerped this far towards AMBIENT_COOL.
const AMBIENT_COOL := Color(0.56, 0.68, 0.92)
const AMBIENT_COOL_SHARE := 0.4
## On a map lit by its sky the ambient colour is inert: the manifests declare a
## cool grey-blue ambient but no `skyContribution`, so the sky is the whole
## ambient. Amberwood's sky has a warm grey horizon over a brown ground, which
## tints its shade brown. Keeping this share of the sky lets the cool colour
## reach the shade.
const AMBIENT_SKY_SHARE := 0.75
## The fill keeps its strength. Cutting it to 0.88 for contrast moved the
## captures' value spread by less than one step and only darkened the shade
## that SSAO already darkens in Forward+; the tone curve does that job better.
const AMBIENT_ENERGY_SCALE := 1.0

## A map's own trims on the exposure and saturation above live in its region
## file's `grade` section (see REGIONS_DIRECTORY; Lantern Reach's is the only
## one). Only a map that is never streamed beside another may have them: a
## trim changes the moment the active map does, which on the continent would
## be a visible step at every crossing, so the continent's regions share one
## grade and `map_trim` ignores a continent region's own trims. Continent
## regions that are only ever streamed beside each other may share a grade of
## their own instead: each names the same `grade.group`, the id of a region
## file that holds the group's trims (`grade_group`; the Landfall isles'
## is regions/landfall_isles.json). Every member must name it, or the grade
## steps where a member meets a neighbour that does not.
## Forward+ draws the continent darker than the compatibility renderer does
## (Four Gates luminance 92 against 123, Amberwood 58 against 72, mostly its
## SSAO and linear lighting), so it takes this much more exposure everywhere.
## A per-map trim cannot close the gap on the continent, whose regions share
## one grade (Amberwood streams beside Four Gates); Lantern Reach's own trim
## (regions/lantern_reach.json) is divided by it. 1.65 (it was 1.12, then 1.42) also pays for the stronger
## Forward+ curve, which darkens everything below its pivot.
const FORWARD_EXPOSURE := 1.65

## Depth fog instead of the manifests' exponential haze. An exponential curve
## at the densities declared (0.0001-0.0007) is either invisible or a uniform
## wash, because a -60 degree view spans only about 20-40 m of depth. Depth fog
## leaves the player's surroundings clear and gathers only beyond them, where
## the low views reach the world's edge. It only replaces fog a manifest
## already enables. The sky layer (L5) then re-shapes it as the horizon haze
## (HAZE_BEGIN and after) on every map whose sky it paints.
const FOG_BEGIN := 38.0
const FOG_END := 320.0
const FOG_CURVE := 1.4
## The haze at FOG_END. A map that declares denser exponential fog gets more
## of it, up to FOG_DENSITY_MAX, so Amberwood stays mistier than the city.
const FOG_DENSITY := 0.3
const FOG_DENSITY_PER_DECLARED := 250.0
const FOG_DENSITY_MAX := 0.5
## How much of the distant haze takes the sky's colour rather than the fog's,
## so the far ground melts into the horizon instead of into grey.
const FOG_AERIAL_PERSPECTIVE := 0.55
const FOG_SKY_AFFECT := 0.25

## Contact shade under eaves, trees and props. Forward+ only (see
## `screen_space_effects()`), so they cost the compatibility renderer nothing.
## At 1.4 the Forward+ frames' shade under eaves and crowns went a notch too
## dark once the curve's contrast was raised.
const SSAO_RADIUS := 1.6
const SSAO_INTENSITY := 1.1
const SSAO_POWER := 1.4
const SSAO_DETAIL := 0.5
## Some occlusion reaches direct light too, or noon AO vanishes in the sun.
## More than this blacked out the coppice's eaves.
const SSAO_LIGHT_AFFECT := 0.1
## ELORIA_LOOK_SSAO=0 turns it off, for measuring its cost and its share of a
## frame's shade (as ELORIA_LOOK_SSIL does SSIL's).
const SSAO_VARIABLE := "ELORIA_LOOK_SSAO"
## Bounce light from sunlit ground into the shade beside it. Forward+ only.
## ELORIA_LOOK_SSIL=0 turns it off, for measuring what it costs (it is the
## grade's most expensive screen-space pass; see the review's cost notes) or
## for a slower GPU until the client has a graphics-quality setting.
const SSIL_RADIUS := 4.0
const SSIL_INTENSITY := 0.6
const SSIL_VARIABLE := "ELORIA_LOOK_SSIL"

## Only what is already brighter than white glows, and softly: sunlit pale
## stone and water glints, not the whole frame.
const GLOW_INTENSITY := 0.35
const GLOW_STRENGTH := 0.9
const GLOW_BLOOM := 0.0
const GLOW_HDR_THRESHOLD := 0.9
const GLOW_BLEND_MODE := Environment.GLOW_BLEND_MODE_SCREEN

# --- Ground (layer L2) -------------------------------------------------------

## The painted ground's value hierarchy. The reference frames read because
## their roads are the palest thing on the ground (a path is 1.25-1.72 times
## the luminance of the grass beside it); Four Gates' roads were darker than
## the grass they cross (0.5) and Amberwood's matched their floor (1.0). The
## values below act on linear albedo, before the light and the AgX curve, and
## the grade pulls chroma down by about 14 %, so they are authored a little
## richer than they would look in a paint program.
##
## A path is repainted rather than lifted: its texture's grain is kept, but
## its value and colour are set outright, so a road reads the same wherever
## the exporter's worn tint happens to sit. The worn-road decks are a
## saturated orange-brown of luminance 0.056 (the shared ground texture under
## the worn tint #997a4f); lifting that colour kept its red hue, which Forward+
## lit rose and mauve and the compatibility renderer grey. PATH_LUMA is the
## albedo luminance a road is painted at; a region whose verge is much darker
## than Four Gates' grass trims it (its region file's `ground` section, see
## `ground_value`), because the path/ground
## ratio is what the eye reads, and 0.24 over Amberwood's floor (0.04) made its
## paths cream decals 2.2-2.4 times the floor's luminance. Never more than
## PATH_LIFT_MAX times the source.
const PATH_LUMA := 0.24
const PATH_LIFT_MAX := 6.0
## The hue a road is painted in, as an sRGB colour whose own brightness is
## ignored: warm dust and pale stone at about 36 degrees, not the red the worn
## tint lifts to. PATH_CHROMA is how much of this colour's chroma it keeps (1
## all of it, 0 grey).
const PATH_TINT := Color(0.82, 0.68, 0.52)
const PATH_CHROMA := 1.0
## The compatibility renderer lights its gamma-encoded albedo, which washes a
## painted colour's chroma out (the same road measured sat 0.24-0.34 there and
## 0.4 in Forward+), so painted tints carry this much more chroma on it.
const COMPAT_CHROMA := 1.2
## A road keeps its texture's grain, raised to this power, so a worn track
## reads as trodden stones and dust rather than as a poured surface (internal
## luminance spread 9-18 against about 33 on the reference roads).
const PATH_DETAIL := 1.8
## And a fine mottle the size of a cart's width: this many metres across,
## this far either side of the mean.
const PATH_FINE_METRES := 1.5
const PATH_FINE := 0.12
## A country road: a road field painted as a path, outside pale paving
## (LookGround.set_country_road; painted_ground_paint.gdshaderinc, look_path_calm to look_path_knee;
## owner 2026-11-29: "the roads outside the town do not look good", after the
## Oldcraft reference's roads). Before, a Landfall road was one flat pale tan
## (16 px block means within 3.5-6 levels) under an even field of bright
## pebbles, the packed-earth class texture's grain at PATH_DETAIL, ending on a
## thin cut. The reference's road is mottled in broad soft patches, has a
## darker damp-earth rim half a metre to a metre and a half wide whose outline
## is broken and tongued, and gathers its pebbles at its sides; its own notes
## call an even-width rim and an even field of pebbles faults. So, on a
## country road only (a road in the terrain's vertex colour, a road through
## paving, every walk deck and every patch are drawn exactly as before):
## - its interior keeps PATH_CALM of PATH_DETAIL's power on the grain. Under
##   the packed-earth tile it was 0.55: the tile's pebbles were an even field
##   of bright specks at the whole power, and at 0.45 the terrain's flat 2 m
##   facets, which the grain had hidden, showed as pale triangles on hilly
##   ground (Landfall's R41 junction). The isles' roads now take the painted
##   road tile (`painted_road`: broad brush patches, sparse stones), which
##   wants its whole contrast to read at the game camera, so it is 1;
## - it is mottled: PATH_MOTTLE.x the value swing either side of the mean and
##   .y the warm/cool swing that goes with it, in look_path_noise .z metres
##   across; and PATH_DAMP.x of PATH_DAMP_TINT (damp earth, a multiplier on
##   the road's linear colour) in patches where noise PATH_DAMP.z metres
##   across passes PATH_DAMP.y (about a third of the road);
## - inside its cut (DECK_RIM) it has a rim of that damp earth, with the whole
##   grain back: PATH_RIM.x its strength, .y where it ends as a share of the
##   road's half-width in from the road's edge, .z how far lobes .w metres
##   across move that either way. The cut is at 0.2 of the half-width, so on
##   an 8 m road the rim is 0.2-1 m wide, now and then none, and on a 3.4 m
##   trail under half a metre. PATH_DAMP_TINT at (0.56, 0.47, 0.45) drew it
##   grey-maroon (display 0.66 of the road's value, where the reference's is
##   0.75 in the road's own hue) and at (0.66, 0.56, 0.44) too faint to frame.
## The inset comes from the road's coverage alone: the exporter's ribbon
## (terrain_export.py authored_road_faces) has six lateral strips and writes
## smoothstep(0, edgeFeather, distance from the edge over the half-width) at
## their vertices, linear between: with the isles' edge_feather 0.45 that is
## 0 on the edge, PATH_COVER_KNEE one strip in and 1 from two strips in, so
## the coverage tells where a pixel is across the outer two thirds of each
## half and nothing in the middle third. Walk decks are left out: one
## exported at feather 0.16 is 1 from one strip in, and on Four Gates' grey
## gravel gate paths the rim drew brown earth tongues into the gravel.
## Nothing says where a road's centre line is. Two paler wheel tracks at a set
## inset (0.58, a band 0.075 either side, up to 24 % paler) were tried and
## dropped: they sat 0.4 of the road's width apart, 3.5 m on these roads and
## hard against the rim's tongues, and read as a pale stripe beside the rim,
## not as tracks. They need a centre line or a width in the road field.
## Plain value noise cut at a level showed its lattice (damp patches and rim
## tongues with straight axis-aligned sides); look_path_noise turns and warps it.
const PATH_CALM := 1.0
const PATH_MOTTLE := Vector3(0.3, 0.05, 5.0)
const PATH_DAMP := Vector3(0.55, 0.55, 5.0)
const PATH_DAMP_TINT := Color(0.6, 0.5, 0.4)
const PATH_RIM := Vector4(1.0, 0.34, 0.2, 2.5)
const PATH_COVER_KNEE := 0.832
## Grass creeping in and a worn middle (owner after the west gate capture,
## 2026-11-29: "the road texture and the ground texture need more work to feel
## alive and match the new style"). PATH_TUFT: clumps .y metres across take up
## to .x off a country road's coverage where it is cut, so tufts and patches of
## the ground beneath overlap its rim. PATH_WORN: how much lighter the road's
## middle is than its sides. The coverage tells the distance to the edge over
## the outer two thirds of each half only, so the middle is one lighter band,
## not two wheel tracks: those need the ribbon's width or its signed lateral
## position baked into the road field (its affine table carries the lateral
## metres from one edge, not the width).
const PATH_TUFT := Vector2(0.4, 0.8)
const PATH_WORN := 0.1

## A road through pale paving (the Four Gates hub square) goes darker than the
## paving instead of lighter: a warm brick-brown cobble about 0.55 of the
## paving's display value, as the reference fountain court lays a warm, darker
## floor under its pale buildings. Lifted like a country road, the hub's
## avenue matched the plaza (168 against 178) and the square lost the dark
## ground its monument stood on; at 0.075 in the road's dusty stone it read as
## a taupe-grey concrete strip (Y 121, saturation 0.2) and the square went
## greige (value spread 35 against develop's 49). ROAD_UNDER_PAVING_TINT is its
## hue (about 22 degrees, display saturation about 0.4 after the grade).
## Paving is recognised by its authored tint (see PAVING_TINT_VALUE); a road
## counts as inside it this many metres in from the paving's bounds, so it
## darkens as it enters the square rather than at a line.
const ROAD_UNDER_PAVING_LUMA := 0.046
const ROAD_UNDER_PAVING_CHROMA := 1.0
const ROAD_UNDER_PAVING_TINT := Color(0.74, 0.52, 0.4)
const PAVING_INSET_METRES := 3.0
## An authored ground patch is pale stone paving when its tint is at least this
## bright and at most this saturated (the Four Gates crystal paving is #ccba9c,
## value 0.8, saturation 0.24). Soil (#ffa85c), leaf litter (#f29e52), the
## east forecourt's worn cobble (#ad9e82, value 0.68) and the yards are not.
const PAVING_TINT_VALUE := 0.75
const PAVING_TINT_SATURATION := 0.3
## The pale paving itself steps down a little and warms, so the square's
## floor is not the brightest thing in it (the paving came out at Y 175 under
## a cream monument base) and the warm cobble reads as part of it. A region
## file may name its own (`ground.paving_tint`): sw_isle's limestone courts
## read near-white at this one.
const PAVING_SURFACE_TINT := Color(0.87, 0.83, 0.75)
## A patch at least this bright (display value) and at most this saturated is
## worn cobble or stone (the east gate's forecourt, #ad9e82): drawn solid, not
## as a PATCH_OPACITY glaze, through which the grass beneath tinted its stone
## green-grey. The grass layer keeps cobble bare by the same test
## (GRASS_BARE_PATCH).
const COBBLE_TINT := Vector2(0.6, 0.35)
## Paving and cobble must also be stone by hue: their green may lead their
## red and blue by at most x and their blue lead their red by at most y
## (display values). Judged by value and saturation alone, the regions' other
## pale patches passed as paving: the Grey Moors' pale green moor-grass
## (#b8eba8, 39 patches round its hub) had every road inside its bounds
## painted brick-brown and grew no grass; Whitehorn's granite (#b3b5bf) put a
## dark red-brown smudge on the roads beside its crags; the lilac scree
## scatters and a cave's snow were drawn as paving. The Four Gates plaza
## (#ccba9c), the civic courts (#d1c7ab, #e6e0d1), worn cobble and the
## Sunmane steppe's pale grey-green grain-west patches (#c7dbb8, green ahead
## by 0.08; taken for grass, one was deepened to a dark disc) keep theirs.
const STONE_TINT_LEAD := Vector2(0.1, 0.03)
## A patch at least this bright and at least this saturated (display value,
## saturation) is pale beach sand, #fff5d1: the life passes' sand banks and
## beaches (20 in Manymouth, Westhaven's, Crownwater's and Ssarathi's shores).
## Taken for paving, a road through a bank's bounding box was repainted
## brick-brown (Manymouth's bridge head, Westhaven's quay) and the bank drawn
## as solid cream paving; sand is a glaze over the ground, and bare. The
## sand shares its texture with the Four Gates plaza's paving, so its tint is
## all that tells them apart.
const SAND_TINT := Vector2(0.95, 0.1)
## A glazed patch whose tint is a mid-value warm earth is bare soil
## (LookGround.soil_tint): at most x bright (display value), at least y
## saturated, its red ahead of its blue by at least z, and not green. The
## isles' ploughed fields (the Soil preset at #a88c6b: value 0.66, saturation
## 0.36, red ahead by 0.24) are soil; their forest floor (the moss pack under
## #858066: saturation 0.23, red ahead by 0.12) and ripe wheat (#edd685, value
## 0.93) are not. It only chooses a class texture (the `soil` slot): soil is
## painted as the glaze it was. Four Gates' orange soil (#ffa85c, value 1.0)
## is not caught; no Nymara region names a soil texture.
const SOIL_TINT := Vector3(0.8, 0.3, 0.15)
## At most this many paving patches are handed to a root's roads, the largest
## first; a chunk holds two or three.
const PAVING_RECTS_MAX := 8

## The authored ground patches (yards, forecourts, market aprons, and
## Amberwood's leaf litter) keep their own colour and are lifted only a
## little: towards this luminance, by at most YARD_LIFT_MAX. Their albedo runs
## from 0.007 (a dark root margin) to 0.24 (crystal paving); the leaf litter
## is 0.12 and stays exactly the copper the authors gave it. The first pass
## lifted them three times, stripped a sixth of their chroma and warmed them
## like a road, which turned the leaf litter peach and a coppice workyard rust.
const YARD_LUMA := 0.12
const YARD_LIFT_MAX := 2.0
const YARD_SATURATION := 0.9
## A green meadow or pasture patch (LookGround.is_meadow: its tint's green
## leads its red and blue by GRASS_PATCH_GREEN of itself, `green_tint`) is not
## a yard: it keeps its own colour at MEADOW_VALUE (a linear multiplier) and
## MEADOW_CHROMA (MEADOW_CHROMA_FORWARD in Forward+ and Mobile), drawn at
## MEADOW_OPACITY and faded in over its coverage by MEADOW_RIM rather than
## cut: the exporter's weights fall off across most of a meadow (Mirrorhold's
## hub meadow is under 0.42 over half its vertices, Sunmane's pastures dip to
## 0.1 inside), and cut at a threshold they drew the earth beneath as pale
## blotches through the grass. Glazed as soil, Sunmane's pastures went khaki
## (hue 58 to 43) and Mirrorhold's hub meadow the scree's grey (saturation
## 0.57 to 0.16). Forward+ lights an already saturated grass texture under a
## green tint into lime: at chroma 1.35 Manymouth's meadow drew (124, 133,
## 25) against develop's (149, 165, 115).
const MEADOW_VALUE := 1.0
const MEADOW_CHROMA := 1.0
const MEADOW_CHROMA_FORWARD := 0.8
const MEADOW_OPACITY := 1.0
const MEADOW_RIM := Vector3(0.14, 0.12, 0.04)
## A patch at least this bright (display value) and at most this saturated,
## and not paving, cobble, sand or green, is bare rock (LookGround.is_rock):
## Whitehorn's granite, the Amethyst Barrens' lilac scree. Drawn solid in its
## own colour times ROCK_VALUE (a region's `ground.rock_value`).
const ROCK_TINT := Vector2(0.5, 0.12)
const ROCK_VALUE := 1.0
## A patch (not paving) is a glaze over the ground beneath rather than a
## sticker: drawn solid over its footprint, the leaf litter under the deep
## grove's player became a saturated orange oval, the brightest shape in a dark
## frame. Its region weights (mean 0.33) say it is meant as a wash.
const PATCH_OPACITY := 0.78
## Ground whose albedo is already pale (paving, sand, the Lantern Reach gold
## trail) is a path's value by itself. Between these two luminances it moves
## from the verge treatment to being left as it is. Not for the biome blend,
## which is verge by definition: Four Gates mixes a pale limestone gravel into
## its grass, and protected as "pale" that grass stayed bright lime.
const PALE_LUMA := Vector2(0.16, 0.3)
## Pale ground in this hue window (sRGB degrees) and at least GOLD_SATURATION
## saturated is gold: Lantern Reach's trail. AgX rolls a bright saturated
## colour off towards white, which turned the island's gold thread to sand
## (241, 202, 81 became 188, 157, 90), so gold is painted a little darker and
## richer, where the curve leaves its chroma alone. The compatibility renderer
## washes painted chroma out and takes more: at 1.5 in both, Forward+ drove
## the trail to 159, 120, 15 while the compatibility renderer landed 201,
## 166, 85.
## After the first pass the trail still read pale sand in the compatibility
## renderer (199, 167, 92) and dull ochre in Forward+ (152, 122, 63), and the
## island lost the coastal gold that was its signature; the reference gold is
## about (215, 170, 60). Both take more chroma, Forward+ at the trail's full
## value (its exposure trim is lower); the compatibility renderer keeps it
## under AgX's highlight roll-off, which pales a brighter gold back to sand.
## Forward+'s stronger curve and lower saturation (SATURATION_FORWARD) paled
## it to straw again (193, 169, 100); it takes chroma 2.1 at value 1.2, which
## with the island's saturation trim lands (207, 170, 85).
const GOLD_HUE := Vector2(35.0, 56.0)
const GOLD_SATURATION := 0.5
const GOLD_VALUE := 1.2
const GOLD_VALUE_COMPAT := 0.78
const GOLD_CHROMA := 2.1
const GOLD_CHROMA_COMPAT := 2.6
## Grass, moss, forest floor: deeper and a little richer, so the paths have
## something to stand out against. Green grass deepens most, towards the
## reference's deep green; earthy verge (Amberwood's olive floor and moss,
## already dark at 0.05) least. Chosen by hue rather than by value: deepening
## bright verge harder, by value, turned a 5 % lighting step at a Four Gates
## chunk seam into a 13 % band, because the albedo there differs by more than
## the light shows. Hue does not change across it. Four Gates' lime fields
## sat at display value 0.6 against the reference greens' 0.33, and at the
## first pass's 0.66 its south gate highway still read no paler than them.
const VERGE_VALUE_GREEN := 0.42
const VERGE_VALUE_EARTH := 0.8
## The biome grass is already a saturated yellow-green (0.15, 0.19, 0.02
## linear), so it takes little extra chroma.
const VERGE_SATURATION := 1.08
## Green verge loses a little red, which turns the biome's yellow-green (hue
## about 70 degrees under the warm key, chartreuse) back towards grass green.
const VERGE_GREEN_RED := 0.84
## Earthy verge (not green by hue, not stone) keeps all its red by default: it is
## Amberwood's olive floor and moss, the Moors' peat, bare soil. A region whose
## whole base terrain is yellow-olive may take some out (`ground.verge_earth_red`):
## Landfall's ground classes as earth, so `verge_green_red` never reached it, and
## lit and saturated it read mustard where its concept is a green isle.
const VERGE_EARTH_RED := 1.0
## The vegetated verge's own green (`ground.verge_grass_tint`, `_pull`,
## `_value`; painted_ground_paint.gdshaderinc look_vegetation). The red trims
## above cannot give a region its grass colour: the isles' ground read L 38
## C 19-21 h 135 in lit default-look frames (sRGB about 74, 96, 66) beside
## regenerated plants at L 41-51 C 25-38 h 126-132 and the new cliff pieces'
## turf, L 51 C 48 h 119 as a texture (105, 132, 46): too dark, too grey and
## too blue, and neither red trim moves blue (tone audit, 2026-11-29; owner:
## "change the tone of the grass to match the brighter hue of the asset").
## `verge_saturation` moves blue and red together and turned shingle lilac and
## bare ground violet at 1.25; `verge_earth_red` turned two isles' beaches
## teal. So ground that is vegetation by its own mean colour (green or
## yellow-olive: green at least about level with red and well clear of blue,
## which leaves out sand, straw, earth, shingle, snow and stone) is pulled
## VERGE_GRASS_PULL of the way to the hue of VERGE_GRASS_TINT (a display
## colour, the turf's; its brightness is ignored) at its own luminance times
## VERGE_GRASS_VALUE. The ground keeps its own light and dark, so its mottle
## and the terrain's painted variety stay. Off by default: a region turns it
## on with `verge_grass_pull`. Faded across a border like the other trims.
const VERGE_GRASS_TINT := Color(0.41, 0.52, 0.18)
const VERGE_GRASS_PULL := 0.0
const VERGE_GRASS_VALUE := 1.0
## A forest floor's moss (FOREST_FLOOR_RIM) takes this share of its region's
## grass pull, at the square root of its value. Left as it was, the dark
## olive-grey dapples (L 28-30 C 11 in frames) stood out more under the
## brighter grass than they did before it.
const FOREST_FLOOR_GRASS := 0.6
## The blue to green ratio where ground stops counting as vegetation
## (`ground.verge_grass_blue`, look_verge_grass_blue): 0.62 keeps the pull off
## sand, shingle and snow. A region whose base terrain has pale grey-olive
## drifts that are lawn all the same (Landfall: blue about two thirds of
## green) raises it; at the default those drifts stood in the pulled grass as
## grey-blue blotches with squared 2 m outlines. It and `verge_grass_red` fade
## across a border like the other trims.
const VERGE_GRASS_BLUE := 0.62
## Full painted takes less of the grass green: VERGE_GRASS_FULL.x of a region's
## `verge_grass_pull` and .y of what its `verge_grass_value` adds over 1. The
## trims are measured in the default look (Painted ground), which has no
## grade; Full painted's grade, sky light and grass beds already lifted and
## greened the ground to its plants (Landfall L 40 C 40 h 134 beside plants at
## L 41-44 C 35-49), and the whole trim on top drew it lime, L 55-57 C 56
## h 114-117, brighter and yellower than the plants on it (L 47-53 C 53
## h 118-125; tone pass captures, 2026-11-29).
const VERGE_GRASS_FULL := Vector2(0.55, 0.4)
## And the red to green ratio where it begins to stop counting (gone 0.14
## above; `ground.verge_grass_red`): 1 keeps sand, straw and bare earth out.
## Landfall's lawns also carry faintly red-leading tan drifts (red up to a
## tenth over green), which `verge_earth_red` had turned grey-teal; it raises
## this a little. Not for an isle whose beaches are in its terrain's colours.
const VERGE_GRASS_RED := 1.0
## The painted grass (owner, 2026-11-29: the ground was "one flat mid-green"
## beside hand-painted kit assets). Three hand-painted tiles (CLASS_TEXTURES
## names; textures/README.md), drawn wherever a region's grass green is
## (`ground.verge_grass_pull` above 0): the pulled verge, what a meadow keeps
## and a forest floor's share. Each is mapped in continent metres at its own
## repeat and turned its own way, and two broad masks GRASS_PAINT.z metres
## across mix them, so no tile's repeat or slant shows over a field.
## GRASS_PAINT.x is how much of their structure the grass takes (clumps, tonal
## drifts, clover, a few flowers), .y how far their own colours go to the
## region's tint. Built into one Texture2DArray GRASS_PAINT_SIZE pixels square
## (LookGround.grass_textures): one sampler, three layers.
const GRASS_PAINT_TEXTURES := ["painted_grass_clumps", "painted_grass_clover", "painted_grass_tussock"]
const GRASS_PAINT := Vector3(1.0, 0.15, 22.0)
const GRASS_PAINT_SIZE := 512
## A region's own paint set (isle agents, 2026-11-29: the themed isles had no
## route to the painted ground, "so heath, lilac barrens and snow stay one
## flat tone under fine grain"). Off unless a region's trims ask:
## - `ground.paint_textures`: one to PAINT_SET_MAX CLASS_TEXTURES names drawn
##   in place of GRASS_PAINT_TEXTURES wherever the region's grass pull is
##   (`verge_grass_pull`); fewer than three are repeated, each layer still at
##   its own turn and offset. `ground.paint_tint` is how far the tiles' own
##   colours go to `verge_grass_tint` (GRASS_PAINT.y unless named; 0 keeps a
##   heather tile's purple and olive apart). Towards a neighbour that paints
##   other tiles, or the same ones at another `paint_tint`, the tiles fade to
##   the flat tint over the last half of the border blend, on both sides and
##   for the default tiles too (they drew their own green up to the line over
##   the blended tint; hearthcroft at reedfall, 2026-12-10): name a
##   `verge_grass_tint` near the set's mean colour. `paint_all` fades the
##   same way wherever the neighbour's differs.
## - `ground.paint_all` (0..1): ground that is NOT vegetation by its colour
##   (heath, ash, snow, grey fell: what the grass test leaves out) takes that
##   share of a paint set's colours at its own luminance times
##   `ground.paint_all_value`. The set is `ground.paint_bare_textures` where
##   the region names one (Hornmere: grass tiles on its meadows, scree on its
##   grey uplands), else the vegetated set, so `verge_grass_pull` and
##   `paint_all` at the same strength lay one set over the whole verge. It
##   covers everything in the base ground's colours, beaches and bare rock
##   drifts too; authored patches (sand, paving, soil) lie over it untouched.
## - `ground.paint_all_shore` (metres above the sea, 0: off): the bare set
##   spares the shore. It is whole from this continent height up and gone
##   `ground.paint_all_shore_from` and below (PAINT_ALL_SHORE_BAND under it
##   unless the region says), so a beach that is base ground keeps its sand
##   under a heath, snow or ash set (Stagheath's ran to the waterline).
## - `ground.paint_steep` (0..1, PAINT_STEEP): how much of a paint set a
##   steep rock face keeps. The tiles are laid from above and smeared down
##   a bank, so a face never draws their pattern: at 1 it carries the set's
##   flat colour, at 0 the base ground's (Hearthcroft's road bank read as
##   blurred barley standing on end; Ravenhead's base is a third as bright
##   as its painted ground and needs 1).
## - `ground.paint_all_keep` (0..1): how much of the ground's own hue the
##   bare set keeps. 0 (PAINT_ALL_KEEP): the tiles' colours; 1: only their
##   light and dark over the region's established palette.
## Both sets are layers of one array texture (LookGround.paint_array), so a
## region with a bare set costs no second sampler. Full painted takes
## VERGE_GRASS_FULL of `paint_all` and its value as it does of the grass pull.
const PAINT_SET_MAX := 3
const PAINT_ALL := 0.0
const PAINT_ALL_VALUE := 1.0
const PAINT_ALL_SHORE := 0.0
const PAINT_ALL_KEEP := 0.0
const PAINT_STEEP := 1.0
const PAINT_ALL_SHORE_BAND := 1.5
## ELORIA_LOOK_REGION_TRIAL names a JSON file of trial trims laid over the
## region files as they are read: {"<region id>": {"<section>": {"<key>":
## value}}}. For captures that try trims without editing the shared region
## files (several sessions work in one checkout). It is not part of the
## prepared-world cache's signature: use it only with ELORIA_NO_GEOMETRY_CACHE=1.
const REGION_TRIAL_VARIABLE := "ELORIA_LOOK_REGION_TRIAL"
## A painted mottle on the verge only, finer than the variation below: the
## south gate's field was 64 % of its frame in one flat lime.
const VERGE_FINE_METRES := 4.0
const VERGE_FINE := 0.12
## The verge keeps this share of its texture's grain around the texture's
## mean colour; the painted mottle and variation carry its variety instead.
## Kept whole, the grass texture's fine grain came through the deeper verge
## and the AgX curve as a camouflage mottle, the frame's busiest texture
## after the grass beds (high-frequency energy 15 against 14 here, in the
## south gate's field).
const VERGE_GRAIN := 0.55
## Low-frequency painterly variation in continent space: two octaves of value
## noise, the coarse one this many metres across. It breaks the flat fields
## and the hard edges of repeated texture patches. VARIATION is the value swing
## either side of the mean; VARIATION_HUE the warm/cool shift that goes with
## it (bright patches warmer, dark ones cooler, as sun and shade would).
const VARIATION_METRES := 16.0
const VARIATION := 0.2
const VARIATION_HUE := 0.06
## Paths keep a third of the variation: enough to wear, not enough to blotch.
const PATH_VARIATION_SHARE := 0.35

## Where a walk deck or authored patch ends. The exporter writes each one's
## coverage into its vertex alpha (a road: 0 on the edge, 1 one strip in; a
## patch: its region's weight), which the imported material never read, so on
## develop both end in hard steps along the terrain cells. Honoured as a
## linear ramp it drew 1-3 m airbrushed rims around sharp textures, two styles
## at once. Instead the coverage is cut at a threshold with a narrow smooth
## step (x: threshold, y: half-width of the step) and a noise wobble (z) about
## RIM_NOISE_METRES across, a broken brush edge rather than a feather.
## Roads cut at the middle of their rim strip.
const DECK_RIM := Vector3(0.5, 0.06, 0.1)
## Patches keep their region's footprint as the exporter weighted it: the
## east forecourt's weight is under 0.35 over half its area, which it means as
## grass, and forcing it solid from there turned that grass into cobble.
const PATCH_RIM := Vector3(0.42, 0.06, 0.1)
## Paving keeps almost all of its geometry, as develop draws it: its low
## weights are where two plaza patches meet, and cut there the grass beneath
## showed through the square as a green veil.
const PAVING_RIM := Vector3(0.12, 0.04, 0.05)
const RIM_NOISE_METRES := 0.9
## The cut also wanders in broad lobes (two octaves, the coarse one
## RIM_LOBE_METRES across) and follows its texture's grain. With the fine
## wobble alone, a rectangle's side, an ellipse's arc and a road's shoulder
## read as ruled lines from the game camera (map audit 2026-10-17: Greenlight's
## quay and lighthouse square, Landfall's gate yard). Each class's x moves the
## cut by up to x vertex alpha either way in lobes; y moves it by y per unit of
## relative luminance, so paving ends stone by stone and dark joints go first.
## Neither carries an edge past its authored footprint: the exporter's ramp,
## a road's one rim strip or a patch's blend width, is all there is to move in.
const RIM_LOBE_METRES := 5.0
const DECK_RIM_LOBE := Vector2(0.14, 0.25)
const PATCH_RIM_LOBE := Vector2(0.18, 0.2)
## The continent's forest-floor moss patches (LookGround.is_forest_floor: the
## "Forest floor moss" preset, 77 enabled patches on 13 Landfall maps) are
## authored at opacity 0.4, which the exporter writes into their coverage, so
## their interiors sit at 0.4, under PATCH_RIM's 0.42 cut: only the noise's
## peaks drew and the moss barely showed (map quality report 2026-11-15,
## forest-floor-under-cut; owner-approved 2026-11-16). They are cut lower, at
## FOREST_FLOOR_RIM, just under their 0.4 interior, so the broad lobes
## (FOREST_FLOOR_RIM_LOBE, FOREST_FLOOR_LOBE_METRES across, smaller than
## RIM_LOBE_METRES) and the moss texture's grain decide where it draws: about
## half to two thirds of the floor in dapples a few metres across, thinning
## out over the patch's 8 m blend where its coverage falls, never one flat
## disc. Cut at 0.2 instead, a 100-300 m ellipse filled solid with moss.
const FOREST_FLOOR_RIM := Vector3(0.36, 0.08, 0.08)
const FOREST_FLOOR_RIM_LOBE := Vector2(0.16, 0.25)
const FOREST_FLOOR_LOBE_METRES := 3.0
## A forest-floor patch is a blended patch whose material name (the continent
## exporter's authored_<region>_<patch id>) contains FOREST_FLOOR_WORD and
## whose tint is a muted earth: at most x bright and y saturated (display
## value and saturation; the moss preset's #858066 is 0.52 and 0.23), and not
## green. Every Landfall forest-floor patch id contains "forest" and no other
## patch's does; leaf litter (#f29e52) is too bright to pass.
const FOREST_FLOOR_WORD := "forest"
const FOREST_FLOOR_TINT := Vector2(0.65, 0.3)
## A forest floor gives way to the stone on a cliff. Cut at FOREST_FLOOR_RIM
## over the cliff faces, it drew crisp moss diamonds on the 2 m lattice
## (Coilmere's Spindle Hill; 12,307 forest-floor vertices over 0.36 on grades
## above 1.33 on 12 maps, map polish verify 2026-11-16). The exporter now
## scales its coverage at each corner of each 2 m facet (terrain_export.py
## forest_floor_keep), at every quality: by the ground's smoothed slope
## (base_smooth_up; whole gentler than about 46 degrees, none from 60), so on a
## broad slope and inside a cliff its edge wanders along the smoothed contour;
## never below what a level facet keeps where that facet is ground (about 33-39
## degrees or gentler, or with a corner on ground the floor keeps), so it
## reaches a cliff's brink, while a steeper ledge facet inside a cliff keeps it
## only at corners the stone leaves (Spindle Hill's lip wedge); and to
## none on a facet steeper than about 55-65 degrees unless the ground around
## all its corners is a gentle bank, or steeper than about 66 degrees anywhere,
## so a terrace step's riser shows its mossy rock while a short bank in level
## forest keeps its floor.
## FOREST_FLOOR_STEEP is the share of the look's own cut that is left: it
## scales the coverage (and the noise the cut adds to it) by 1 -
## FOREST_FLOOR_STEEP times the rock layer's steepness (ROCK_FACE_UP, wobbled
## by ROCK_FACE_WOBBLE: painted_ground_paint.gdshaderinc look_rock_steep) on
## each 2 m facet's own normal. At 1 it cut the floor out one whole facet at a
## time on any bank of 44-60 degree facets, however gentle the bank around
## them: flat olive triangles with ruled edges in the brown floor of Landfall's
## forest-21 bank, where the smoothed slope is 0.86-1.0 (map polish review of
## round 4, 2026-11-17). The facet alone cannot tell that bank from a cliff;
## the exporter, which also has the smoothed slope, can. So it is 0.
## Packages published before forest_floor_keep keep their floor on cliffs.
const FOREST_FLOOR_STEEP := 0.0
const PAVING_RIM_LOBE := Vector2(0.09, 0.3)
const MEADOW_RIM_LOBE := Vector2(0.12, 0.12)
## Opaque kit paving among a region's walk decks (`ground.kit_paving`):
## Landfall's garden walks, which garden_paving.py draws as strips without a
## coverage, ended on their raw mesh edges against the grass (map audit
## 2026-10-17). The look gives each piece one (LookGround.kit_paving_mesh): 0
## on its outer edge and 1 from the next vertex in (the strips' rows are at
## most a metre apart), and paints it in its own colour, cut at
## KIT_PAVING_RIM and KIT_PAVING_RIM_LOBE (read as the *_RIM and *_RIM_LOBE
## above). Its ramp is that one row, so it is cut further in and wanders
## further than authored paving's 3 m and wider blends: at PAVING_RIM its edge
## moved 0-0.25 m into a 1 m row and the walks still read as ruled curves from
## the game camera; here it wanders about 0-0.55 m. Cut at 0.3, the walks came
## out narrower than drawn: garden_paving.py pads each by 0.25 m a side.
## garden_paving.py groups a walk's triangles by the publish chunk they fall
## in, KIT_PAVING_CHUNK_METRES across about each piece's origin: a boundary
## edge within KIT_PAVING_JOIN_METRES of those lines joins the next chunk's
## piece and keeps its coverage.
const KIT_PAVING_RIM := Vector3(0.22, 0.05, 0.1)
const KIT_PAVING_RIM_LOBE := Vector2(0.25, 0.35)
const KIT_PAVING_CHUNK_METRES := 96.0
const KIT_PAVING_JOIN_METRES := 2.5

## Detail textures a region may lay over its ground by class
## (`ground.class_textures`, slot -> name, e.g. {"deck": "packed_earth"}).
## Mapped in continent metres (`metres` per repeat) and rescaled to the source
## texture's mean colour (painted_ground_surface.gdshaderinc), so a region's
## palette and paint classes are unchanged and only the structure is new.
## Generated for the Landfall isles (map audit 2026-10-17), which drew their
## roads, sand, soil and lawns from one mottled ground texture under four
## tints and their paving from wall masonry laid flat; provenance in
## textures/README.md. `coastal_gravel` is the isles' own coastal limestone
## gravel pack tile made seamless and opaque: the pack's alpha is a vignette,
## and its scree and shingle patches showed the 4 m repeat as a grid of green
## grout lines (painted_ground_surface.gdshaderinc). `tilled_soil` replaced
## the ground texture their ploughed fields still shared with the lawns.
const CLASS_TEXTURES := {
	"packed_earth": {"path": "res://src/world/look/textures/packed-earth-path.png", "metres": 3.5},
	"flagstone": {"path": "res://src/world/look/textures/flagstone-paving.png", "metres": 3.2},
	"beach_sand": {"path": "res://src/world/look/textures/beach-sand.png", "metres": 4.0},
	"coastal_gravel": {"path": "res://src/world/look/textures/coastal-gravel.png", "metres": 4.0},
	"tilled_soil": {"path": "res://src/world/look/textures/tilled-soil.png", "metres": 3.5},
	"cliff_rock": {"path": "res://src/world/look/textures/cliff-rock-face.png", "metres": 8.0},
	"cliff_painted": {"path": "res://src/world/look/textures/cliff-limestone-painted.png", "metres": 8.0},
	"painted_snow": {"path": "res://src/world/look/textures/painted-snow.png", "metres": 8.0},
	"painted_frost_scree": {"path": "res://src/world/look/textures/painted-frost-scree.png", "metres": 7.0},
	"painted_heather": {"path": "res://src/world/look/textures/painted-heather.png", "metres": 8.0},
	"painted_moorgrass": {"path": "res://src/world/look/textures/painted-moorgrass.png", "metres": 7.0},
	"painted_barrens": {"path": "res://src/world/look/textures/painted-barrens.png", "metres": 8.0},
	"painted_ashgrass": {"path": "res://src/world/look/textures/painted-ashgrass.png", "metres": 7.0},
	"painted_fell_scree": {"path": "res://src/world/look/textures/painted-fell-scree.png", "metres": 7.0},
	"painted_barley": {"path": "res://src/world/look/textures/painted-barley.png", "metres": 7.0},
	"painted_amberfloor": {"path": "res://src/world/look/textures/painted-amberfloor.png", "metres": 8.0},
	"painted_ambergrass": {"path": "res://src/world/look/textures/painted-ambergrass.png", "metres": 7.0},
	"painted_leaf_litter": {"path": "res://src/world/look/textures/painted-leaf-litter.png", "metres": 5.0},
	"painted_needle_duff": {"path": "res://src/world/look/textures/painted-needle-duff.png", "metres": 6.0},
	"painted_chalk_turf": {"path": "res://src/world/look/textures/painted-chalk-turf.png", "metres": 8.0},
	"painted_flower_meadow": {"path": "res://src/world/look/textures/painted-flower-meadow.png", "metres": 8.0},
	"painted_steppe": {"path": "res://src/world/look/textures/painted-steppe.png", "metres": 8.0},
	"painted_basalt_moor": {"path": "res://src/world/look/textures/painted-basalt-moor.png", "metres": 8.0},
	"painted_beach_sand": {"path": "res://src/world/look/textures/painted-beach-sand.png", "metres": 6.0},
	"painted_scree": {"path": "res://src/world/look/textures/painted-scree.png", "metres": 6.0},
	"painted_scree_plain": {"path": "res://src/world/look/textures/painted-scree-plain.png", "metres": 6.0},
	"painted_furrow_soil": {"path": "res://src/world/look/textures/painted-furrow-soil.png", "metres": 5.0},
	"painted_heather_carpet": {"path": "res://src/world/look/textures/painted-heather-carpet.png", "metres": 8.0},
	"painted_road": {"path": "res://src/world/look/textures/painted-earth-road.png", "metres": 5.0},
	"painted_grass_clumps": {"path": "res://src/world/look/textures/painted-grass-clumps.png", "metres": 8.0},
	"painted_grass_clover": {"path": "res://src/world/look/textures/painted-grass-clover.png", "metres": 9.5},
	"painted_grass_tussock": {"path": "res://src/world/look/textures/painted-grass-tussock.png", "metres": 7.0},
}
## The steep-face rock layer (painted_ground_surface.gdshaderinc). The ground
## is mapped from above, so on a face steeper than about 50 degrees each texel
## stretches down the slope into a vertical streak: Landfall's bailey cliff
## and gully, Coilmere's Spindle Hill and knob, Boarsend's and Ravenhead's sea
## cliffs (map quality sweeps 2026-11-15). `ground.verge_grain_steep` only
## calmed the streaks. There the terrain and base ground give way to
## ROCK_FACE_TEXTURE (a CLASS_TEXTURES name, its `metres` the repeat) mapped
## from the side along x and z in continent metres; the paint keeps
## ROCK_FACE_GRAIN of its grain where a region calms the planar texture's. It
## begins at the world-up normal component ROCK_FACE_UP.x (about 44 degrees,
## grade 0.96) and is whole at .y (about 53 degrees, grade 1.33), the
## threshold moved up to ROCK_FACE_WOBBLE.x by noise ROCK_FACE_WOBBLE.y metres
## across so its edge wanders over a bank.
## How it is coloured depends on whether the face is part of a cliff
## (ROCK_FACE_STONE_UP). On a cliff it is stone: the ground's luminance times ROCK_FACE_VALUE,
## keeping ROCK_FACE_HUE of its own grey hue and taking the rest from the
## ground's mean colour (after its tint and vertex colour) with any grass green
## turned to grey, and the paint gives it the earth's verge value rather than
## the grass's deepening and lost red. Recoloured to the ground's whole colour
## at a hue share of 0.5 and then painted as grass, Coilmere's Spindle Hill and
## knob read dark olive (map polish 2026-11-16); at 0.75 Landfall's cliffs keep
## a modest warmth from its tan ground and Coilmere's and Boarsend's green
## hills draw grey stone. On a bank it is the mossy rock it was before that:
## the face recoloured to the ground texture's mean colour keeping
## ROCK_FACE_MOSS_HUE of its own hue, under the tint and vertex colour, with the
## verge's trims. The ground is faceted on a 2 m lattice with one flat normal
## per facet, so whatever is taken from a facet's own normal changes at its
## edges. Stone on the whole band drew every partly steep facet of a grassy
## slope as a hard-edged tan triangle: bands and lone triangles over Landfall's
## escarpment above the isle path (lf-110) and the Twinbrook border crest, a
## stone parallelogram in Twinbrook's grass, teeth along Spindle Hill's foot,
## and Spindle's moss diamonds at twice their contrast. Stone from a steeper
## facet threshold drew Spindle Hill's face and Coilmere's knob as a patchwork
## of moss and stone along the facets' edges, because their 53-65 degree facets
## are as steep as those of a grassy escarpment (map polish round 4,
## 2026-11-16). So what is a cliff is read from the ground's smoothed normal:
## the exporter carries the world-up component of each lattice vertex's normal,
## averaged over its triangles and once more over its neighbours (about 4 m
## across), in the opaque base ground's vertex alpha (terrain_export.py
## base_smooth_up; a byte alpha of 255 means none, and then the rock stays
## mossy as before the stone). It is one value per vertex, so the stone share
## is the same on both sides of every facet edge, and a steep facet among level
## ones (a bank, a moss diamond's rim) reads as the bank it is. Stone begins
## where that smoothed component falls to ROCK_FACE_STONE_UP.x (57 degrees) and
## is whole at .y (66 degrees), wobbled as the rock is in noise of its own: four
## fifths of Spindle Hill's face (by area) is stone, as is three quarters of
## Boarsend's sea cliff, and none of the Twinbrook crest's or Landfall's forest
## banks.
## The stone is that smoothed share alone, and the rock is at least the stone
## (look_rock_stone_share, look_rock_layer). Capped by the facet's own rock
## weight, as round 4 drew it, the stone stopped on the lattice edge wherever a
## ledge or lip facet inside a cliff (facet ny 0.69-0.78, little or no rock of
## its own) met a whole-rock neighbour: a dark moss triangle with ruled edges
## against the grey stone at Spindle Hill's lip, and on Coilmere's knob a
## straight stone-against-grass line along a grass ledge and a pale stone
## triangle beside a grass facet (map polish review of round 4, 2026-11-17).
## Now such a facet fades into the stone with its neighbours along the smoothed
## contour. What still follows the facets is the mossy rock under the stone
## (the rock weight beyond it on ROCK_FACE_UP), which develop already drew and
## which matches the grass beside it. Level facets refuse the stone over
## ROCK_FACE_STONE_FLAT on their own normal (none at .x, about 14 degrees; all
## from .y, 32 degrees): a band that wide moves a facet's share only as far as
## its slope differs from its neighbour's, so no step shows inside a slope,
## while a cliff's level brink and foot stay the grass they were (the stone
## would otherwise spill a metre or two onto them) and the side-mapped face
## never streaks across a flat facet. Every facet the old rule drew as rock
## (ny under ROCK_FACE_UP.x plus the wobble) takes its whole share. Stone is
## also shaded as the cliff it is part of (the paint's slope shade, SLOPE_UP,
## loses its facet's own level by the stone's share): a ledge facet drawn as
## stone would otherwise be spared the shade by its own normal and light one
## facet pale against the face.
## Level ground never reaches the layer and takes no extra sample: it draws
## exactly as before. Only opaque terrain and base ground take it (patches and
## decks lie over them), never at LOW quality (QUALITY_PRESETS `rock_face`,
## through the global shader value LookGround.ROCK_FACE_GLOBAL that every
## painted material reads as it draws), and a region may switch it off with
## `ground.rock_face` 0.
## The texture is `cliff_painted` since 2026-11-29: hand-painted limestone in
## tall planes between upright fissures. The first one (`cliff_rock`, fine
## cracked blocks) read noisy and photographic beside the kit's hand-painted
## cliff blocks, worst on Warrenmead's and Boarsend's sea cliffs. The new tile
## is toned to the first one's mean colour, so every isle's cliff colour is as
## it was (textures/README.md). A region may name its own repeat
## (`ground.rock_face_metres`).
const ROCK_FACE_TEXTURE := "cliff_painted"
const ROCK_FACE_UP := Vector2(0.72, 0.6)
const ROCK_FACE_WOBBLE := Vector2(0.05, 7.0)
const ROCK_FACE_HUE := 0.75
const ROCK_FACE_VALUE := 1.0
const ROCK_FACE_GRAIN := 1.0
const ROCK_FACE_STONE_UP := Vector2(0.55, 0.4)
const ROCK_FACE_STONE_FLAT := Vector2(0.97, 0.85)
## A sheer facet of ground that carries a smoothed normal is stone whatever that
## normal says: all of it where the facet's own up component is under .x (about
## 78 degrees), none from .y (about 70). A drop one cell wide between two level
## grounds smooths to a bank, and its face was mossy rock in the grass's green:
## a green wall under Landfall's bailey at the curtain revetment's west end
## (cohesion round, 2026-12-09). Cliffs and banks on five isles drew the same
## with it (findings-20261209 stone sheets).
const ROCK_FACE_STONE_SHEER := Vector2(0.2, 0.35)
## Where the base ground carries its smoothed up component, the mossy rock of a
## bank follows that value too (the band ROCK_FACE_UP and its wobble, refused by
## level facets as the stone is), not each facet's own normal: read per facet,
## every facet steeper than its neighbours was a ruled triangle of mossy rock in
## the grass, a patchwork over rough hillsides and a dark parallelogram along a
## 2 m step in Hearthcroft's field (hearthcroft (-42, 1); cohesion round,
## 2026-12-09). A facet steeper than ROCK_FACE_SHEER (whole from .x, about 73
## degrees; none at .y, about 63) is still rock wherever it stands: the ground's
## texture, laid from above, streaks down a face that steep. Ground that carries
## no smoothed normal keeps the per-facet rule.
## No blended surface (a lawn, a sand or paving patch) keeps its coverage on a
## facet that steep either (look_sheer_keep): the base ground shows there as the
## rock it is, where Landfall's bailey lawn ran down the 8-10 m drop at the
## curtain revetment's west end as a green wall.
const ROCK_FACE_SHEER := Vector2(0.3, 0.45)
## The same for the ground's paint. The worn road's levelness (ROAD_SLOPE_UP),
## the texture's grain on a slope and the slope shade (SLOPE_UP) read the larger
## of the facet's own up component and the smoothed one, so a facet is painted
## no steeper than the ground around it: Brambleshaw's rough hilltop
## (brambleshaw (-190, -60): facets of 0.62-0.95 side by side, smoothed
## 0.72-0.92) drew its worn earth on the leveller facets only and the rest as
## flat, darker triangles with ruled edges. A riser keeps its own slope (facets
## steeper than GROUND_RISER_UP.x, about 60 degrees, fading to .y, about 52): no
## vertex value sees a step one facet wide, and the road's paint must not run
## down the faces beside a lane (ROAD_SLOPE_UP's gm_border_wh note).
const GROUND_RISER_UP := Vector2(0.5, 0.62)
const ROCK_FACE_MOSS_HUE := 0.5
## The painted face is one tile: at one repeat a 60 m sea cliff was an even
## dapple from afar and thin ruled cracks close by (Warrenmead, 2026-11-30).
## Over patches ROCK_FACE_BROAD.y metres across the face is drawn at
## ROCK_FACE_BROAD.x times the repeat instead (strength .z), as the painted
## grass mixes its tiles, and its value drifts by up to ROCK_FACE_DRIFT.x
## either way over ROCK_FACE_DRIFT.y metres. The tile's cracks and shaded
## planes are painted blue-grey against cream; recoloured to a region's stone
## and saturated by the look they drew bright blue lines in shade, so a texel
## darker than the face's mean gives up ROCK_FACE_CRACK.x of its own hue for
## the stone's and is deepened by the exponent ROCK_FACE_CRACK.y: a crack is
## the stone darker, as the joints of the cliff kit are. Rock that is not
## stone (a steep grassy bank) keeps ROCK_FACE_BANK of the face's contrast:
## the cliff's fluting drew a striped slab on a bank.
const ROCK_FACE_BROAD := Vector3(2.6, 26.0, 1.0)
const ROCK_FACE_DRIFT := Vector2(0.12, 40.0)
const ROCK_FACE_CRACK := Vector2(0.8, 1.3)
## Its planes (every texel that is not a crack: brighter than
## ROCK_FACE_PLANE.z of the face's mean, fading in over 0.2) are painted cream
## in the light and blue-grey in the shade, 15 percent either side of the mean
## in value but 13 percent either way in blue: over a whole cliff that drew an
## even cream-and-blue dapple. A plane keeps ROCK_FACE_PLANE.x of its light
## and dark and ROCK_FACE_PLANE.y of its own hue. At 0.8 and 0.3 the face was
## one flat stone colour with cracks and Hearthcroft's road bank a blur; the
## facets' cream and grey are the tile's shape, so they keep all their
## contrast and most of their hue. (The dapple the calming was aimed at on
## Warrenmead was the base ground's normal map, see the surface include.)
const ROCK_FACE_PLANE := Vector3(1.0, 0.65, 0.62)
const ROCK_FACE_BANK := 0.6
## Where a slope turns from ground to stone, the stone is cut, not faded. Its
## share runs from 0 to 1 over ROCK_FACE_STONE_UP (about ten degrees of slope),
## which on a cliff's brink is several metres; drawn as a fade there, the grass
## lay over the grey stone like a see-through sheet, its facets' edges showing
## (the "veil" over rock tops on 13 of the 17 isles, map audit 2026-12-12). So
## a share between 0 and 1 becomes ground or stone at a threshold that wanders
## in broad lobes and with the face's grain, as the paving's edge does: x the
## half-width of the step (in share), y how far the lobes move the threshold
## from a half, z the lobes' size in metres, w how far the face's grain moves
## it (bright planes stay stone, dark joints give way first). The mossy rock
## of a bank keeps its fade: it is the ground's own colour, and cut it drew
## the facets' edges as steps. x 0: the fade as before.
## A region's choice (`ground.rock_face_stone_cut` 1; off by default): judged
## on front-on views of every isle's cliffs it cleared the sheet where a
## narrow moss rim rings the stone (Hornmere, Hearthcroft, Landfall,
## Coilmere), but where a whole face sits at a partial share (Brambleshaw,
## Boarsend, Greenlight, Warrenmead, Ringholm) any threshold drew cream or
## grey islands and bands across it. A cut gated by how fast the share
## changes would tell the two apart, but on these meshes that rate is constant
## per triangle and would draw the triangles.
const ROCK_FACE_STONE_CUT := Vector4(0.07, 0.7, 5.0, 0.25)
## The base ground's own texture on a facet steeper than about 35 degrees
## (up component GROUND_STEEP_SIDE.x, whole from .y at about 53) is mapped
## from the side as well as from above. Laid from above alone it streaked down
## every facet steeper than the ground around it, where the smoothed slope
## stays under the rock band: a mesa's rim, a terrace's riser (map audit
## 2026-12-12). x 0: from above only.
const GROUND_STEEP_SIDE := Vector2(0.82, 0.6)
## Stone in a colour of its own (`ground.rock_face_own`, `rock_face_colour`).
## Following the ground's luminance, the isles' cliffs drew dark cool grey
## (L 19-38 in frames) where the new cliff pieces' limestone is L 68 C 10 h 69
## (sRGB 180, 163, 150): a cliff under dark grass was dark, and stone then took
## the earth's verge value and the slope shade on top (tone audit 2026-11-29;
## owner: "the intent is for all cliff faces to also look better"). A region
## whose rock should be a set stone names how much of its stone
## (ROCK_FACE_OWN, 0-1) is the rock face recoloured to `rock_face_colour` (a
## display colour; the texture's own mean, about 163, 151, 127, when it names
## none), whatever the ground beside it is: a fixed albedo, spared the verge's
## trims and the slope shade and lit like any model, which is what makes the
## kit pieces read as stone. The mossy rock of a bank (below
## ROCK_FACE_STONE_UP) still follows the ground. `ground.rock_face_stone_from`
## moves where the stone begins (the smoothed up component; whole
## ROCK_FACE_STONE_UP.x - .y lower), for a region whose steep banks should be
## stone sooner. Not faded across a border: baked per chunk.
const ROCK_FACE_OWN := 0.0
## The surfaces a class texture can cover: walk decks, pale paving, sand
## glazes, green meadows, bare rock and bare soil (LookGround.class_slot). A
## meadow keeps its own texture on the isles: a fine turf at a 4 m repeat
## averaged to flat green at the game camera, losing the mottle the painted
## look leans on (audit renders, 2026-10-17). The isles' patches carry their
## authored preset only as a tint and a texture, so a slot is how the runtime
## reaches a preset: every isle patch classed rock is "Coastal limestone
## gravel" (410 patch meshes on the 15 isles) and every one classed soil is
## "Soil". Their "Forest floor moss" patches are plain glazes and have no slot:
## the moss pack is their own texture already, and it wraps without a grid.
## What they lacked at the game camera was coverage, not texture: authored at
## opacity 0.4, under PATCH_RIM's 0.42 cut, most of each was cut away; they
## are cut at FOREST_FLOOR_RIM instead.
const CLASS_TEXTURE_SLOTS := ["deck", "paving", "sand", "meadow", "rock", "soil"]
## How much of a class texture's own hue survives its recolouring (0: the
## source's mean colour exactly; 1: only its luminance is matched).
const CLASS_TEXTURE_HUE := 0.5
## Every road is edged: on the far side of its rim, where its coverage has
## run out but its geometry has not (vertex alpha from EDGE_BAND_FROM up to the
## rim), whatever lies under it is darkened by EDGE_BAND (value x0.72) - the
## dark verge that frames the reference's roads, and a curb where a road
## meets paving. The band is drawn EDGE_BAND_PUSH_METRES behind its own plane,
## so where two coplanar road decks overlap the other road hides it rather
## than taking a dark line across its middle.
const EDGE_BAND := 0.28
## Where a road runs through pale paving its band is a curb, darker.
const EDGE_BAND_PAVING := 0.45
const EDGE_BAND_FROM := 0.1
const EDGE_BAND_PUSH_METRES := 0.03

## Banks and cliffs darken with slope: from this world-up component of the
## surface normal (about 26 degrees) to this one (about 57), down to
## SLOPE_SHADE of their value. The terrain's facets change slope at straight
## cell edges, so shade that began at 20 degrees drew a gentle field's rise
## as a straight step across the frame (ten levels at the south gate). At 0.72
## from 31 to 53 degrees it stacked on the sun's own falloff: a sunlit
## terrace bank at wh_garden drew a straight-edged dark band, and the Grey
## Moors' shaded facets went black; the light shades a slope already. A bank
## turned towards the sun is spared it altogether (LookGround.sun_heading_of).
const SLOPE_UP := Vector2(0.9, 0.55)
const SLOPE_SHADE := 0.84
## The terrain's worn-road colour is painted as road only where the ground is
## at least this level (world-up normal component, from about 44 degrees of
## slope to 33): the exporter's road tint bleeds up the faces beside a lane,
## and painted as road it laid pale gravel blotches up the crags at
## gm_border_wh.
const ROAD_SLOPE_UP := Vector2(0.72, 0.84)
## The continent exporter paints its worn roads into the terrain's vertex
## colour as this linear colour (0.49, 0.435, 0.315 in sRGB, over the grain
## divisor 0.92). The terrain shader treats vertex colour this close to it,
## relative to its length, as road.
const TERRAIN_ROAD_COLOUR := Color(0.2265, 0.1746, 0.0855)
const TERRAIN_ROAD_TOLERANCE := Vector2(0.12, 0.34)
## A walk deck whose region names the colour its roads carry in its vertex
## colour (`ground.deck_road_colour`, Reedway's cart tracks) finds them within
## this relative distance: tighter than the terrain's, because the ground
## beside them is the same deck in another vertex colour (Reedway's meadow is
## 0.26 from its tracks, which the terrain's tolerance takes for a third road).
const DECK_ROAD_TOLERANCE := Vector2(0.05, 0.15)

## A sea shader whose colours were picked in the compatibility renderer is
## named, with the value its sea is drawn at in Forward+ and Mobile, in its
## map's region file (`water.decode_albedo`, read by LookGround.decode_water):
## Lantern Reach's lantern_water.gdshader is the only one.
##
## The continent's sea (continent_water.gdshader) is the same case and is
## decoded everywhere at this value in Forward+ and Mobile
## (LookGround.decode_continent_sea):
## it runs on across every region's border, so it cannot be a region's. Lit as
## linear albedo it drew a milky pale turquoise as bright as the painted roads
## (Ssarathi's shore luminance 110-127 against develop's 51-52, Crownwater's
## harbour and Westhaven's quays the same). At 4 Ssarathi's shore measures
## luminance 51, develop's; 2.5, Lantern Reach's value, left it at 39. A
## region whose sea meets no other region's (sw_isle, an island in the
## continent-v2 frame) may name its own value, chroma and tint
## (`water.sea_value`, `sea_chroma`, `sea_tint`, a multiplier on the decoded
## linear colour).
const CONTINENT_SEA_VALUE := 4.0
## And its chroma after the decode, around its own luminance: decoded whole,
## the small red channel went to nothing and the sea read a saturated teal
## (11, 62, 76 against develop's 37, 72, 87; md_border_cw's frame saturation
## 0.63, over the 0.52 ceiling).
const CONTINENT_SEA_CHROMA := 0.7
## The continent water's edge (LookGround.decode_continent_sea,
## continent_water.gdshaderinc CONTINENT_WATER_SHORE). The terrain is faceted
## on a 2 m lattice, so the flat water cut it along a polyline that zigzagged
## cell by cell: Ravenhead's harbour beach drew a row of saw teeth and
## Saltsound's inlet a staircase (map polish 2026-11-16). The water now fades
## in over its first WATER_SHORE_DEPTH.x metres of depth (its surface height
## less the scene's height beneath it, from the depth buffer; .y is the depth
## where it starts, 0 at the waterline), so on a beach the cut becomes a
## gradient a few metres wide and against a bank a narrow one.
## WATER_SHORE_WOBBLE moves that depth by up to x metres in two octaves of
## noise y metres across, so the fade's contours do not trace the facets
## either. WATER_SHORE_FOAM: a broken wash along the first x metres of depth,
## at most y opaque, in drifting noise z metres across, in
## WATER_SHORE_FOAM_COLOUR (decoded linear albedo, a little below the sand so
## it reads as wet foam rather than a white rule). Only in Forward+ and Mobile
## (the decoded copy; the compatibility renderer keeps the loader's opaque
## sea) and never at LOW (QUALITY_PRESETS `water_shore`: the edge reads the
## depth buffer and draws the sea in the transparent pass). Every Water_ cell
## the loader gives the sea material takes it, so lakes and the sloping
## drainage do too, as inland water (WATER_SHORE_INLAND).
## Round 4 (2026-11-16): the fade was 0.9 m with a 0.22 m wobble. That showed
## Suncoil's 0.7-0.95 m shelf beside the pier through the water as a pale
## wedge cut by a lattice row's straight edge, and Saltsound's inlet shelf as
## pale ruled panels; at 0.55 m (wobble 0.14, the same quarter of the fade) a
## shelf 0.7 m down is opaque, and a beach of grade 0.2-0.43 keeps a gradient
## 1.3-2.8 m wide (0.6 of what 0.9 m gave; Boarsend's beach at 30 m: 14 px
## instead of 25).
## Round 6 (2026-11-17): the foam was a band 0.28 m deep, 0.45 opaque at its
## strongest right on the facets' cut, and in a cool grey; over a gentle beach
## or a notch of the 2 m sawtooth it laid a frosted sheet whose land edge
## redrew the cut (Saltsound's shell and kelp strands, Boarsend's beach); a
## band ramped in from the cut still drew the sawtooth as a white outline. Now
## it is a thin ridge of broken wash peaking 0.4 x metres of wobbled depth off
## the waterline and gone by x (so it wanders on and off the beach with the
## wobble instead of tracing the cut, where it is nothing), at most y opaque,
## over about a third of the shore, in a little warmer white (at 0.2 it still
## drew a bright wavy line along the sheltered channel at Coilmere's mole, and
## at 0.16 a pale streak along Saltsound's 281-292 step and kelp notch).
## Repair: the foam lies over the shallows' cover, and in the sun its colour
## (0.66, 0.69, 0.66) lit some 30 times the dark sea's albedo: at 0.12 it
## alone laid a grey-white band 1-10 cm deep along the kelp notch's waterline
## (luma 148, saturation 0.15, over water that is 120 without it; a depth
## render placed the band in the foam's depths). Now at most 0.05, in a
## dimmer white: a faint broken sheen.
const WATER_SHORE_DEPTH := Vector2(0.55, 0.0)
const WATER_SHORE_WOBBLE := Vector2(0.14, 2.3)
const WATER_SHORE_FOAM := Vector3(0.14, 0.05, 1.4)
const WATER_SHORE_FOAM_COLOUR := Color(0.5, 0.54, 0.52)
## How the water closes over its fade (round 6). The fade was a smoothstep of
## alpha in the sea's own colour: nearly clear over the first decimetres, so
## sand blended in linear light with the dark teal came out a grey film, and
## submerged facets and rock shelves showed through as pale panels and
## halos. x: the cover is 1 - (1 - t)^x over the fade (t 0 at the waterline,
## 1 at its end), steep at first like light through water, so the bed darkens
## within centimetres; y: metres of true depth (at the sea's fade; scaled
## with the fade, as the wobble is) over which the water rises from nothing,
## so no wobble draws the facets' straight cut; z: the fade over steep ground
## and objects (the foam's chord gate, WATER_SHORE_FOAM_UP, now read for every
## sea pixel inside the fade), so rocks, hulls, posts and risers keep a crisp
## waterline and their submerged flanks stay teal; w: the sea's cover just past
## that rise, so a shelf or a notch a few centimetres under reads as darkened,
## tinted wet sand from the waterline on. Inland water keeps its own fade
## (WATER_SHORE_INLAND.z), no floor, and is not gated.
## Repair (round 6 review): with no floor (cover 0 over the first 4 cm, 0.25
## at 5 cm, 0.45 at 10 cm) the submerged bed, which the ground draws paler and
## greyer than the dry sand (Saltsound's kelp notch and steps: 165, 160, 145
## against 157, 143, 113), showed through as a pane lighter than the beach.
## Over that bed the shallows composite darker than the sand and at least
## 0.2 saturated only from a cover of about 0.67 (in linear light, at y's
## tint), so w is 0.7 (0.5: notch 123 luma but a pale share of 0.10; 0.6: the
## Coilmere boulder's submerged skirt still 450 px brighter than develop).
## y is 3 mm, so the floor holds from the waterline on: the waterline is the
## cut, soft only where the ground is near level (the pale band a 1.5 cm or
## 8 mm rise seemed to leave along the kelp notch's cut was the foam, see
## WATER_SHORE_FOAM). And z
## at 0.1 m switched a 1 m wide band of shallows to opaque wherever the gate
## flipped in one pixel, drawing ruled cyan lines and shards along rock feet
## and risers; at 0.22 m, with the floor, a flip steps the cover by about a
## tenth and a rock's flank is still crisp.
const WATER_SHORE_CLEAR := Vector4(3.0, 0.003, 0.22, 0.7)
## The colour of the shallowest water over a beach, as a multiplier (rgb) of
## the decoded sea's own (its waves and a region's tint carry): a greener
## teal, easing to the sea's colour by the end of the fade, so the sand under
## the shallows reads tinted and darkened rather than grey (round 6). Its
## luminance gain on the decoded sea is about 1.2: the round-6 first cut,
## (1.4, 2.4, 2.1), raised it 2.35 times and drew the shallows over a pale
## shelf lighter than the dry sand (the review's frosted pane). Over steep
## ground or an object (the chord's gate) the shallows keep the sea's colour:
## the tint over a dark grass bank glowed cyan (Suncoil's pier-root tooth).
## Inland water takes w of it: over Twinbrook's pale stones the whole tint
## drew the brook's shallows as a pale cyan sheet.
const WATER_SHORE_SHALLOW := Vector4(1.0, 1.26, 0.96, 0.18)
## The foam lies only over ground that faces up: whole where the normal's up
## component is y or more (grade 0.48 or less), none at x or less (grade 0.88,
## 41 degrees, or more). On a bank facet or a single-node shore tooth (Suncoil's
## pier root: up 0.68 / 0.74 / 0.83 at the 10th / 50th / 90th percentile of the
## facets under the foam) the foam band is a thin sliver over a stretched
## texture and drew a pale streaked smear with a straight top; a beach keeps
## its whole wash (Boarsend's beach: 0.90 / 0.92 / 0.96). The slope is the
## ground's over two chords, east-west and north-south, each 2 z metres long
## and centred on the water's point, read back from the depth buffer: it
## eases across a facet's edge rather than switching the foam along it, and
## the ground layers a few millimetres apart in the depth beneath a beach do
## not move it (continent_water.gdshaderinc). An end off the screen is pulled
## back along its chord to the frame's edge (round 6 repair; one off even a
## tenth of the way out mirrors its opposite through the ground under the
## pixel), so the frame's edges gate the foam too. An end whose scene point
## stands above the water tells nothing and mirrors likewise: it is something
## in front of the water there (a tuft, a stump, a seaweed pile, a near bank's
## crest, a creature: round 6 first read them as steep ground and drew opaque
## sea in their shape beside them) or ground already out of the water. A
## chord with neither end reads no slope. Weighted by this gate (round 4's
## half chord), the terrain facets under the foam band on the 17 Landfall
## maps kept 50% of their foam (whole maps: Suncoil's 30%, Boarsend's 78%,
## Stagheath's 88%; at a gate of 0.8-0.92, 36%).
## Round 6: the same gate now also shortens the sea's fade (WATER_SHORE_CLEAR.z)
## and keeps the shallow tint (WATER_SHORE_SHALLOW) off steep ground, and it
## reads a bump the chords straddle: the ground under the pixel against the
## mean of the four ends, over the reach, adds to the chords' grade. The two
## chords alone read a submerged rock's top (Coilmere's knob mole, 0.14 m
## down) as flat, since all four ends lie on the seabed around it, and it drew
## through the water as a pale ghost. A planar beach has no bump (mapq, the
## as-built round-4 terrain, sea pixels 0-0.55 m deep: Boarsend's beach keeps
## a gate of 1.0, Saltsound's shell strand 0.997, its stepped 281-292 beach
## 0.81 against 0.89; Suncoil's pier-root tooth falls from 0.16 open to 0.10).
## A 2 m chord (z 1.0) was tried and loosened the tooth to 0.36.
const WATER_SHORE_FOAM_UP := Vector3(0.75, 0.9, 0.5)
## Inland water: the Water_ cells also draw the elevated lakes and the sloping
## drainage (rivers), whose drawn depth can be a few centimetres by design
## (Twinbrook's graded brook: 0.03 / 0.13 / 0.28 m at its 10th / 50th / 90th
## percentile). Under the sea's fade it read as a clear grey smear with foam
## blobs. Water whose surface's continent height is y metres or more is
## inland and fades in over z metres instead, its wobble in the same
## proportion to the fade, and carries no foam; from x to y metres it blends
## from the sea's edge, so a river mouth meets the coast without a seam. The
## sea is at 0 on every continent map. On the Landfall maps the inland water
## is Twinbrook's brooks (142-151 m), Hornmere's lake (99.3 m) and Reedfall's
## lakes and outlet (45.4-47.6 m); Warrenmead's west creek runs down a beach
## into the sea (1.5 m to -0.05 m) and blends.
const WATER_SHORE_INLAND := Vector3(0.5, 2.0, 0.12)
## The soft-edged sea's place in the transparent pass (Material.render_priority:
## Godot draws a lower priority first, and sorts one priority back to front by
## each instance's AABB centre). Left at 0, its 96 m Water_ cells were sorted
## against every other blended surface by their centres (map polish verify,
## 2026-11-16): a painted glaze or deck under the shallow edge (Coilmere's knob
## mole paving) whose colour pass came after a nearer sea cell failed against
## the depth the sea writes, and its pixels, which its own depth pre-pass had
## kept the terrain from colouring, showed near-black through the fading water,
## flickering as the sort changed; and rain, flames and spell effects at 0 were
## painted over by any sea cell sorted after them. The sea draws at
## WATER_SHORE_PRIORITY: after the painted ground's blended copies (glazes,
## overlays, walk decks, kit paving and the road composites built on them,
## which draw at their source's priority plus GROUND_GLAZE_PRIORITY_SHIFT, at
## most WATER_SHORE_PRIORITY - 1: LookGround.glaze_priority), so it blends over
## the ground beneath it, and before everything else (effects, markers, faded
## kit models, the harvest glint: 0 and up), which it never paints over. The
## exporter's bridge decks and supports blend at alpha 0 (walk and collision
## carriers; the kit pier spans that draw them are opaque) and draw nothing.
const WATER_SHORE_PRIORITY := -1
const GROUND_GLAZE_PRIORITY_SHIFT := -2
## Inland water drawn by a StandardMaterial3D (rivers, canals, lagoons, the
## tutorial islands' seas and pools) is tinted by this display multiplier in
## Forward+ and Mobile (LookGround.decode_inland_water): value down and red
## down most, so the grade's greying lands it near the cyan develop drew and
## clearly below the painted roads. A map outside the continent may set its own in its
## region file (`water.inland_tint`); the continent has one, since its rivers
## cross the regions' borders.
const INLAND_WATER_TINT := Color(0.55, 0.8, 0.9)

## Forward+ lights the painted ground's linear albedo as linear light, where
## the compatibility renderer lights it display-encoded: the same verge came
## out darker and more mustard (hue 57 against 64 degrees in the south gate's
## field) and the same roads duller. In Forward+ (and Mobile, which lights the
## same linear albedo: `linear_renderer`) these replace the constants above as
## the defaults every region starts from. They are renderer defaults
## rather than a region's trims because the ground runs on across a region's
## border: tuned as Four Gates' own trims, they drew a straight seam across
## the south gate's field where Four Gates' grass meets its neighbour's.
const GROUND_FORWARD := {"path_luma": 0.27, "verge_value_green": 0.55,
	"verge_green_red": 0.66, "verge_saturation": 0.92}

## A region's own ground trims over the defaults above live in its region
## file's `ground` section (keys: path_luma, path_tint, path_chroma,
## verge_value_green, verge_value_earth, verge_saturation, verge_green_red).
## Unlike a grade trim these are safe on the continent: they are baked into a
## chunk's painted materials when it loads, so they change where the ground
## changes, never when the player crosses it.
##
## Near a border they fade into the neighbour's (LookBorders): baked at a
## chunk's edge, a trim on ground that runs on unchanged into the neighbour
## drew the region's border as a straight or cell-stepped line (Four Gates'
## verge trims across the south gate field, 13 levels; Ssarathi's laterite
## road against Verdant's cream, 128 against 150; a Whitehorn snow trim
## against the same snow in Amberwood's blend), and the migration's region
## agents had to drop their own roads to avoid it. Now a painted material near
## a border blends its trims towards each neighbour's by the signed distance
## to the border: the two meet at their mean on the border line and each is
## wholly its own BORDER_FEATHER_METRES inside. The default framing shows
## about 45 by 35 m of ground, so the blend is spread wider than a frame and
## reads as a change of country rather than as a band. The borders are
## simplified to within BORDER_SIMPLIFY_METRES of the ownership polygons'
## 2 m staircase, and a material takes the BORDER_SEGMENTS_MAX segments and
## BORDER_NEIGHBOURS_MAX neighbours nearest its meshes (a chunk touches one or
## two; a neighbour's whole-region preview more, from farther away).
const BORDER_FEATHER_METRES := 24.0
const BORDER_SIMPLIFY_METRES := 2.0
const BORDER_SEGMENTS_MAX := 32
const BORDER_NEIGHBOURS_MAX := 4

## ELORIA_LOOK_GROUND_DEBUG=1 draws each painted class as a flat colour
## (terrain red, biome blend green, authored patch blue, walk deck magenta),
## =2 its weights (path red, yard green, pale blue) and =3 its reference
## luminance in steps (above 0.08, 0.12, 0.2), for checking what a metric box
## is measuring and what the shader sees. =4 the isle-border weights, =5 the
## rock layer: red the rock's cover of the ground as drawn, green the mossy
## rock's cover by slope alone, blue the stone's share before any cut (yellow:
## mossy rock, white: stone).
const GROUND_DEBUG_VARIABLE := "ELORIA_LOOK_GROUND_DEBUG"

# --- Foliage and fade (layer L3) ---------------------------------------------

## What counts as a crown. The authored trees split crown and trunk into
## separate nodes (Tree_<n>_<species>_Canopy / _Wood), and every crown there
## draws with one of these alpha-cut leaf materials; the trunks' bark is never
## painted. The kit's Meshy trees and shrubs are one surface with one atlas
## material for crown and trunk together, so they are recognised by the
## species words in their node names (kit-crimson-maple-3, kit-dark-fir-12)
## and split inside the shader by height (see CROWN_FLOOR).
## These lists are every map's; a region file's `foliage` section adds its
## own names and words to them for that region's roots (`foliage_words`).
## The authored leaf materials are the continent exporter's own and shared by
## many regions (Four Gates, Crownwater, the Grey Moors, Westhaven and
## Mirrorhold draw foliage_amber too), so they are listed here, not per region.
const CROWN_MATERIALS := ["foliage_amber", "foliage_rust", "foliage_gold", "undergrowth"]
## Kit species with a trunk under a crown.
const KIT_TREE_WORDS := ["tree", "maple", "oak", "fir", "pine", "birch", "sapling", "cypress"]
## Kit plants that are foliage from the ground up.
const KIT_SHRUB_WORDS := ["shrub", "hedge", "fern", "undergrowth", "bramble", "bracken", "reed", "juniper"]
## Kit plants whose colour is the point (blossom), so their hue is not tamed.
const KIT_UNTAMED_WORDS := ["flower"]
## Kit props that carry a plant's word but are not plants: checked first, so
## they are never painted as crowns (Manymouth's kit-reed-raft, a 4 m boat,
## was lit, tamed and swayed as a shrub by its word "reed").
const KIT_NOT_FOLIAGE_WORDS := ["raft", "boat", "basket", "cart", "bundle", "thatch"]
## A foliage mesh this much wider than it is tall, and wider than
## CROWN_MERGED_METRES, is many plants merged into one mesh (Lantern Reach's
## wind pines are one 74 m mesh): its bounds say nothing about any one crown,
## so it is left as it is.
const CROWN_MERGED_RATIO := 2.5
const CROWN_MERGED_METRES := 20.0

## Where a kit tree's crown begins, as a fraction of the mesh's height. Below
## it is trunk. Measured by sampling each kit tree's atlas at its vertices: the
## crimson maple's lowest fifth is bark (saturation 0.25, value 0.36) and the
## rest crown (0.8-0.93, 0.71-0.81); the great amber oak, the autumn maple and
## the dark fir split at the same fifth. Saturation alone does not split
## them: the resin-tapped pine's bark is as saturated (0.52) as its needles
## (0.45). Shrubs are crown from the ground up.
const CROWN_FLOOR := 0.2
## The painted top light: a crown's top is warmed and lifted, its underside
## (and the trunk beneath it) cooled and deepened, across the crown's height
## in mesh space, eased by CROWN_LIGHT_POWER (below 1, the light holds most of
## the crown and falls off towards its underside). Linear multipliers on
## albedo, before the sun; the grade adds its own warm key and cool shade on
## top. The first capture (under 0.5, 0.56, 0.68; core 0.62; power 0.8) took
## the dark firs from luminance 83 to 51 and, by adding blue under a red crown,
## turned the crimson maple's shaded side pink. So the value is redistributed
## rather than taken away, and a tamed (warm, saturated) texel's underside
## goes towards CROWN_UNDER_WARM, a deep red-brown, instead of blue.
## Now that the sun falls across the crown as one volume (CROWN_VOLUME) the
## light itself shades the underside, so the painted gradient under it is
## milder than the first pass's 0.6.
const CROWN_TOP := Color(1.16, 1.08, 0.92)
const CROWN_UNDER := Color(0.78, 0.82, 0.9)
const CROWN_UNDER_WARM := Color(0.78, 0.7, 0.68)
const CROWN_LIGHT_POWER := 0.7
## How much of a crown's shading normal is the ellipsoid its box holds rather
## than the leaf card's own. Card by card, the maple read as a heap of
## vermilion cards with dark edges, the reference's trees as a few top-lit
## lobes. Some of the card's own normal is kept so the leaves still catch the
## light one by one inside a lobe.
const CROWN_VOLUME := 0.6
## The volume normal leans this far up (added to the unit box position):
## taken straight off the box, a tall dark fir's normals faced sideways and it
## fell from luminance 74 to 52; leaning them all the way up (0.8) lit every
## crown flat and the maple read as a pink blob.
const CROWN_VOLUME_LIFT := 0.55
## Fake occlusion towards the crown's centre: at the centre of the crown's
## box the albedo is scaled by CROWN_CORE, reaching 1 at CROWN_CORE_EDGE of
## the way out to its shell. Leaves inside the crown and the gaps between its
## clumps read darker, which is what makes a clump read at all.
const CROWN_CORE := 0.84
const CROWN_CORE_EDGE := Vector2(0.25, 0.85)
## Painted clumps: a value mottle in mesh space, CROWN_LOBES of them across
## a crown's width, this far either side of the mean, so a crown lit as one
## volume still breaks into three to five lobes - lit masses with shaded gaps
## between them - as the reference trees do. A fixed size in metres could not
## do that: the kit's meshes are in their own units, scaled by their nodes.
const CROWN_LOBES := 3.5
const CROWN_CLUMP := 0.3
## Every crown is a little different: its hue turns by up to this many
## degrees and its value by this fraction either way, from a hash of its
## position in its region (not in the world, which a seam crossing rebases).
const CROWN_JITTER_HUE := 7.0
const CROWN_JITTER_VALUE := 0.1
## The jitter comes in this many variants, so the copies of one kit tree
## share that many painted materials rather than one each.
const CROWN_JITTER_VARIANTS := 8

## The autumn crowns' tame. The kit's crimson maple is saturation 0.9 at hue
## 300-349 (magenta, not crimson) and its great amber oak 0.9 at hue 25: flat
## neon blobs beside the painted canopies (0.45-0.6). A warm, saturated texel
## (hue in the window below, in sRGB degrees, above TAME_FROM saturation) has
## its saturation compressed past TAME_KNEE towards TAME_CEILING, its magenta
## pulled towards crimson (no bluer than TAME_MAGENTA_FLOOR degrees, i.e.
## 358), and its hue walked across the crown: towards scarlet and amber at the
## top (TAME_HUE_TOP degrees) and towards maroon underneath (TAME_HUE_UNDER).
## Hues are judged on display-encoded colour in both renderers. Compressed to
## 0.68 at the same value, the maple went salmon (luminance 92 to 100,
## saturation 0.80 to 0.67): the tame keeps more chroma and takes value off
## the bright texels instead, which is what a painter deepening a neon red
## would do.
const TAME_HUE := Vector2(268.0, 60.0)
const TAME_FROM := Vector2(0.4, 0.6)
const TAME_KNEE := 0.55
const TAME_CEILING := 0.8
const TAME_MAGENTA_FLOOR := -2.0
## The maple's hue runs from crimson underneath to copper on top, and the
## value, not the hue, carries the top light. Walked to 9 degrees on top at
## TAME_VALUE 0.72 it read coral; it is the top's pale value that turns a warm
## red coral or salmon (walked to 16-22 degrees at 0.64 it read peach), so the
## top walks further (14) only because TAME_VALUE holds it deep.
const TAME_HUE_TOP := 14.0
const TAME_HUE_UNDER := -8.0
## Bright texels (display value from TAME_VALUE_FROM.x to .y) lose this much
## value, so a tamed crown's lit top stays a deep warm red or amber rather
## than a pale neon one. Lit card by card at 0.8 it took the maple from
## luminance 92 to 78 and Amberwood with it; lit as a volume the maple's top
## takes more sun, and above 0.8 AgX paled it to pink. At 0.72 Forward+ still
## drew the maple's lit lobes salmon-pink over a crimson underside (crown
## colour 167, 69, 53); at 0.5 it is a painted crimson turning copper where
## the sun lands (129, 51, 36), as dark as develop's neon (luminance 67
## against 68) with a fifth less chroma, and its lobes still read.
const TAME_VALUE := 0.5
const TAME_VALUE_FROM := Vector2(0.5, 0.9)

## Wind: a crown sways by up to this many metres at its top, weighted by the
## square of the height within the mesh, so the trunk's foot never moves; one
## cycle takes about 2 pi / CROWN_SWAY_SPEED seconds, each crown on its own
## phase. Gentle: the camera is 26 m away.
const CROWN_SWAY_METRES := 0.07
const CROWN_SWAY_SPEED := 1.1
## Camera distance alone must not hide a tree beside the player. Disable the
## independent crown/trunk depth cut; OccluderFade owns player visibility and
## opens a hole only in geometry that actually obstructs the character.
const CROWN_NEAR_FADE_METRES := Vector2.ZERO
## ELORIA_LOOK_FOLIAGE_DEBUG=1 draws every painted crown flat by its view
## depth (red nearer than 10 m, yellow to 15, green to 20, blue beyond) with
## no near fade, for telling which crowns a frame's canopy is and how far.
const FOLIAGE_DEBUG_VARIABLE := "ELORIA_LOOK_FOLIAGE_DEBUG"

## The occluder fade opens a hole round the player instead of blending the
## whole occluder (LookFade, look_fade_hole.gdshaderinc); its timing stays
## OccluderFade's (FADE_SECONDS). The hole is FADE_HOLE_METRES in radius across
## the view at the player's depth - at the default 26 m framing about 95
## pixels, a player and a stride of ground either side - or FADE_HOLE_SHARE of
## a wider occluder's width, up to FADE_HOLE_MAX_METRES (a giant canopy). Its
## rim is dithered over FADE_RIM_METRES or FADE_RIM_SHARE of the radius,
## whichever is wider, and it cuts only what stands in front of the player's
## chest or at most FADE_BEHIND_METRES behind it. Dithering the whole occluder
## at 35 % coverage covered up to a fifth of the frame in a one-pixel
## crosshatch (high-frequency energy 51 in the deep grove against the
## reference's 13-18). A rim of 0.4 m on a 2 x 2 pixel Bayer read as a
## checker band about 15 pixels wide round the player (Whitehorn's gate
## pillars, the Verdant hub gate): now one-pixel noise over 0.25 m, about 9.
const FADE_HOLE_METRES := 2.6
const FADE_HOLE_SHARE := 0.2
const FADE_HOLE_MAX_METRES := 6.5
## A crown opens a wider hole, CROWN_HOLE_SHARE of its width up to
## CROWN_HOLE_MAX_METRES: a crown never vanishes, and under Amberwood's giant
## canopies (37-52 m across) a 6.5 m hole left a ceiling of orange leaf cards
## over half of aw_deep_grove.
const CROWN_HOLE_SHARE := 0.25
const CROWN_HOLE_MAX_METRES := 11.0
const FADE_RIM_METRES := 0.25
const FADE_RIM_SHARE := 0.08
const FADE_BEHIND_METRES := 0.4
## Which occluders dissolve whole instead of opening a hole (LookFade
## Mode.VANISH): one whose box, projected, covers more than
## FADE_VANISH_COVERAGE of the view (the Grey Moors' turf roof held a quarter
## of gm_road near-black round its hole, Sunmane's tent 40 % of ss_road); a
## thin one, at most FADE_THIN_METRES across the ground one way (a wall, a
## fence, a beam), or at least FADE_PILLAR_RATIO times as tall as it is wide
## and FADE_PILLAR_METRES tall (Whitehorn's gate pillars, Verdant's hub
## obelisk); and one whose footprint, shrunk by FADE_OVER_INSET_METRES, holds
## the player under its top (a roof, a yurt: at ss_wild a straw cone sat over
## the player with a porthole in it).
const FADE_VANISH_COVERAGE := 0.1
## A landmark a region names to keep its hole (`props.hole_words`) still
## vanishes when its box covers more than this of the view: from the camera's
## low limit behind sw_isle's 32 m keep (coverage 1.0: its box reaches behind the
## camera), a hole left the frame one wall. The west gatehouse seen from the game
## camera with the player in its passage covers 0.90 and keeps its hole.
const FADE_NAMED_HOLE_MAX_COVERAGE := 0.95
const FADE_THIN_METRES := 2.0
const FADE_PILLAR_RATIO := 2.0
const FADE_PILLAR_METRES := 4.0
const FADE_OVER_INSET_METRES := 0.3
## A mesh under a node whose name starts with one of these, holding at most
## FADE_ASSEMBLY_PIECES_MAX meshes, is a piece of one structure, and the
## structure's width decides whether it blends (LookFade.assembly_width): each
## piece of Crownwater's dome is narrower than FADE_SOLID_MAX_METRES.
const FADE_ASSEMBLY_PREFIXES: Array[String] = ["Landmark_"]
const FADE_ASSEMBLY_PIECES_MAX := 48
## An occluder wider than this across the ground blends as develop blends
## it instead of opening the hole (LookFade.keeps_hole), unless it is a
## painted crown: it is as wide as the largest hole (FADE_HOLE_MAX_METRES)
## can make a fifth of (FADE_HOLE_SHARE), so a hole would leave most of it
## covering the frame. Crownwater's giant dome drew the player in a dark disc
## under an opaque teal cap (world luminance 183 to 107) where develop showed
## the plaza through it. A cottage's roof keeps its hole: blended, the
## coppice's roof turned into a grey smear of the room's inside (aw_coppice,
## 12 % of the frame). On an interior every occluder blends (LookFade.bind).
const FADE_SOLID_MAX_METRES := FADE_HOLE_MAX_METRES / FADE_HOLE_SHARE

# --- Grass beds (layer L4) ---------------------------------------------------

## Grass grows around the camera's focus, out to GRASS_RADIUS metres, and its
## tufts shrink to nothing over the last GRASS_FADE_METRES, so the bed never
## ends in a line. Keep full grass through 52 m and fade over the outer 20 m
## so wider and lower camera views do not reveal a small ring around the
## player. The instance budget below grows with the covered area to preserve
## the near grass's density and keep budget cuts outside the visible ground.
const GRASS_RADIUS := 72.0
const GRASS_FADE_METRES := 20.0
## And from GRASS_SOFTEN_METRES.x to .y from the camera a tuft loses up to
## GRASS_SOFTEN of its root-to-tip gradient and GRASS_SOFTEN_SHRINK of its
## size. At the default framing the frame's foot is about 22 m from the
## camera and its top about 33-40 m, so the near ground keeps its blades and
## the far half turns to tone: dark roots and bright tips a pixel or two apart
## were most of the high-frequency speckle at lr_beacon and fg_south_gate
## (p95 65 and 58 in the compatibility renderer, against a 50 target).
const GRASS_SOFTEN_METRES := Vector2(24.0, 44.0)
const GRASS_SOFTEN := 0.6
const GRASS_SOFTEN_SHRINK := 0.2
## Placement is worked out in square tiles this many metres across, each
## GRASS_TILE_CELLS candidates a side (one every 0.62 m), and a tile is kept
## until the focus leaves it behind or the ground under it changes (a chunk
## or a neighbour streams in or out). Every candidate casts one ray down the
## walk collision, so a tile costs about 170 rays and 2 ms.
const GRASS_TILE_METRES := 8.0
const GRASS_TILE_CELLS := 13
## The focus has to move this far before the set of tiles is looked at again.
const GRASS_REFOCUS_METRES := 2.0
## Never more than this many tufts: the tiles nearest the focus fill first.
## GrassBeds ends its distance fade inside the uploaded coverage, so neither
## a budget cut nor a tile still loading exposes a square edge.
const GRASS_INSTANCE_BUDGET := 72000
## How long placement may take per frame, in microseconds: more while the
## ground the camera frames (GRASS_BARE_METRES around the focus) is still bare
## after a map load, a teleport or a chunk that changed under it, less while
## the bed only extends ahead of a walking player.
const GRASS_BUILD_USEC := 2000
const GRASS_BUILD_USEC_BARE := 6000
const GRASS_BARE_METRES := 24.0
## Tufts per square metre. Verge is the strip along a road's edge where its
## deck has run out (the edge band the ground layer darkens), the dense bed
## that frames every road in the reference frames. Open grass carries beds
## where a slow noise (GRASS_BED_METRES across) rises through GRASS_BED_EDGE,
## and a light scatter everywhere else, both scaled by how grassy the ground
## layer under them is.
## A bed has to cover its ground to read as one from the -60 degree camera:
## at 4.5 tufts a square metre the first capture showed single tufts, dark
## stars on the grass, with the ground between them. Between the beds there
## is only a sprinkle of tall tufts: at 0.25 a square metre the scatter's lone
## tufts were most of what the open fields showed, one- and two-pixel specks
## that doubled the frame's high-frequency energy; with none at all the low
## views lost the dry grass standing in their foreground. The bed's edge (the
## noise from GRASS_BED_EDGE.x to .y) is narrow, so grass gathers into beds
## with bare ground between them, and its fringe shrinks (GRASS_THIN_SCALE)
## rather than thinning out.
const GRASS_VERGE_DENSITY := 12.0
const GRASS_BED_DENSITY := 9.0
const GRASS_SCATTER_DENSITY := 0.04
## Ground asking for fewer tufts a square metre than this grows none, so grass
## ends in beds rather than thinning out into single tufts: the scatter and a
## bed's thin fringe on sparse ground (Manymouth's silt, the Grey Moors' peat,
## the verge's minimum over bare scree and snow) grew one tuft a cell here and
## there, the speckle the reviews measured (hf95 47-58).
const GRASS_DENSITY_FLOOR := 2.5
const GRASS_BED_METRES := 7.0
const GRASS_BED_EDGE := Vector2(0.47, 0.6)
## A tuft on thin ground (low grassiness, a bed's fringe) is scaled down
## towards this. At 0.5 Amberwood's moss (half as grassy as a meadow) grew
## tufts too small to read from the low views.
const GRASS_THIN_SCALE := 0.7
## Most tufts a single candidate may carry, so a verge stays a bed of tufts
## rather than a pile of them.
const GRASS_TUFTS_PER_CELL := 6
## A road deck's coverage (its vertex alpha: 0 at its edge, 1 one strip in)
## from which it is verge, and from which it is road. The ground layer cuts
## the road at 0.5 with a 0.1 wobble, and a verge tuft's blades reach 0.4 m
## out from its foot, so grass stops well short of it: from 0.4 the tufts
## covered 6-11 % of the roads' own metric boxes, and from 0.3 they still
## stood a little way into Amberwood's pale camp deck.
const GRASS_VERGE_ALPHA := Vector2(0.02, 0.24)
## The verge bed feathers in over this much coverage from the deck's outer
## edge, with as much jitter, so it does not end in the straight line the
## deck's geometry ends on (a hard hedge edge at the east gate), and from
## coverage GRASS_VERGE_ROADSIDE.x up to the road it thins by
## GRASS_VERGE_ROADSIDE.y, so its tufts stand back from the road's edge.
const GRASS_VERGE_FEATHER := 0.14
const GRASS_VERGE_ROADSIDE := Vector2(0.12, 0.5)
## An authored patch (a yard, a forecourt, leaf litter) at or above
## LookProfile.PATCH_RIM coverage keeps this share of the grass, and its rim
## (from GRASS_PATCH_RIM_FROM up to PATCH_RIM) is verge. Pale paving keeps none
## from LookProfile.PAVING_RIM up. None: dark spiky tufts on Amberwood's
## copper leaf litter read as dirt specks, and yards are trodden ground.
const GRASS_ON_PATCH := 0.0
const GRASS_PATCH_RIM_FROM := 0.3
## Except a green meadow: a patch whose tint's green leads its red and blue by
## this share of it (the life passes' Grass preset regions, #b3eb80 and
## #b8eba8) is grass however bare the biome under it, from
## GRASS_PATCH_RIM_FROM coverage to full at PATCH_RIM, with no verge ring at
## its edge. Kept to GRASS_ON_PATCH like a yard, Mirrorhold's 28 meadows over
## scree and Manymouth's 36 over silt grew no tufts inside and a single row
## round their rims, and the tufts stood on the bare ground around them.
const GRASS_PATCH_GREEN := 0.06
## A road's or a patch's rim keeps its verge bed in proportion to the biome
## beneath it (twice its grassiness, so moss and heather keep all of it), but
## no less than this on bare scree, snow or sand.
const GRASS_BARE_RIM := 0.15
## A patch at least this bright (display value) and at most this saturated is
## worn cobble or stone, like paving if not as pale (the east gate's forecourt,
## #ad9e82): no grass where it covers the ground. Soil, dirt yards and leaf
## litter are warmer and keep GRASS_ON_PATCH.
const GRASS_BARE_PATCH := Vector2(0.6, 0.35)
## Where such a patch ends. The exporter's coverage runs straight along the
## terrain cells, and the grass used to stop at PATCH_RIM with a dense verge
## row just before it, which drew the east gate forecourt's edge as a ruled
## line through the grass (fg_east_gate_close). Now the coverage the grass
## stops at wanders GRASS_BARE_EDGE_JITTER either side of PATCH_RIM on a noise
## GRASS_BARE_EDGE_METRES across, about the ground paint's own rim wobble, and
## the tufts thin out over the last GRASS_BARE_EDGE_FEATHER of coverage before
## it.
const GRASS_BARE_EDGE_METRES := 1.3
const GRASS_BARE_EDGE_JITTER := 0.2
const GRASS_BARE_EDGE_FEATHER := 0.25
## Where the grass stops at pale paving (LookGrassBeds.paving_share): it
## follows the paving's coverage and the paint's own wandering cut
## (PAVING_RIM, PAVING_RIM_LOBE), ends GRASS_PAVING_PULL of coverage short of
## where the paint's step begins and thins out over GRASS_PAVING_FEATHER of
## coverage before that. It used to stop at the paving's bounds grown by half
## a metre, which cut every turned or round court out of the lawn as an
## axis-aligned rectangle (map audit 2026-10-17, Landfall's courts). A seam
## between two paving patches still grows none: a spot on both, or with paint
## on both sides of it within GRASS_PAVING_SEAM_METRES (judged by coverage
## alone, the grass came up through the one-cell seams between the Four Gates
## plaza's patches).
const GRASS_PAVING_PULL := 0.04
const GRASS_PAVING_FEATHER := 0.1
const GRASS_PAVING_SEAM_METRES := 1.5
## A terrain road (the worn colour the exporter paints into the terrain's
## vertex colour, LookProfile.TERRAIN_ROAD_COLOUR) is road from this weight
## and verge from this one.
const GRASS_TERRAIN_ROAD := Vector2(0.25, 0.5)
## Grass stands on ground whose world-up normal component is at least the
## second value and thins out down to the first (about 39 to 26 degrees).
const GRASS_SLOPE_UP := Vector2(0.78, 0.9)
## How grassy each biome layer is, by a word in its texture's file name. The
## blend's layers differ from cell to cell (Four Gates' grass is layer 1 in
## one cell, Amberwood's layer 2 in another, beside alpine scree, snow crust
## and moor heather), so the textures are what say which is grass. A layer
## whose texture has none of these words counts GRASS_LAYER_DEFAULT. The
## words are every map's; a region file's `grass.layers` adds its own words
## (or re-weighs these) for that region's blends, and is read first.
const GRASS_LAYER_WORDS := {
	"ground-basecolor": 1.0, "grass": 1.0, "meadow": 1.0, "lawn": 1.0,
	"heather": 0.6, "moor": 0.6, "moss": 0.5, "forest-floor": 0.5,
	"gravel": 0.12, "mud": 0.2, "scree": 0.0, "snow": 0.0, "sand": 0.0,
	"rock": 0.0, "cliff": 0.0,
}
const GRASS_LAYER_DEFAULT := 0.3
## Maps outside the continent colour their ground by vertex colour (Lantern
## Reach's island is one mesh: green grass at value 0.45, a sand-gold trail
## at 0.82, and a one-vertex blend between, which the ground layer paints as
## trail from about its middle). Ground at the second value or brighter is
## path, between the two it is the verge along it, and below the first it is
## grass when its green leads red and blue by GRASS_VERTEX_GREEN. From 0.62
## the tufts stood on the trail's painted margin (up to 9 % of its metric box
## dark) and took the trail's path/ground ratio from 1.6 to 1.3; the verge is
## now only the blend's grassy foot.
const GRASS_VERTEX_PATH_VALUE := Vector2(0.46, 0.49)
const GRASS_VERTEX_GREEN := 0.06
## Where a region's file asks for it (`grass.open_green`), open terrain with no
## biome blend grows grass as its vertex colour's green leads its red and blue
## (display): none at or under x, all of it from y (sw_isle's graded meadow
## green leads by about 0.09, its dry meadow 0.02, sand and rock not at all).
const GRASS_OPEN_GREEN := Vector2(-0.01, 0.05)

## The tufts: GRASS_TUFTS blades each (4 to 6), in three sizes - short and
## splayed for the verge, mid-height for the beds, taller and upright for a
## few in each bed - each blade a tapered two-segment strip that arcs
## outward, so a tuft still reads as a star of strokes from the -60 degree
## camera. Every tuft is turned, scaled within GRASS_SCALE and tilted halfway
## to the ground. At 0.065 m a blade was one or two pixels wide at the 26 m
## framing, which with no anti-aliasing crawls as it sways; blades are wider
## and fewer (the three averaged 21 triangles a tuft, now 15), and the verge's
## are about a third shorter, with more spread in length, so a verge is a low
## bed rather than a hedge.
const GRASS_TUFTS := [
	{"blades": 6, "length": Vector2(0.2, 0.46), "splay": Vector2(20.0, 46.0),
		"width": 0.1, "spread": 0.1},
	{"blades": 5, "length": Vector2(0.36, 0.66), "splay": Vector2(16.0, 40.0),
		"width": 0.1, "spread": 0.08},
	{"blades": 4, "length": Vector2(0.52, 0.84), "splay": Vector2(8.0, 28.0),
		"width": 0.095, "spread": 0.06},
]
const GRASS_SCALE := Vector2(0.7, 1.1)
## A verge tuft stands on the road's dark edging band (EDGE_BAND), so its
## palette is taken down this far: a verge bed at the band's value frames the
## road, where at the open grass's value the east gate's read as a bright
## hedge along it.
const GRASS_VERGE_SHADE := 0.82
const GRASS_GROUND_TILT := 0.5
## The grass, root to tip, as display (sRGB) colours: a root darker than the
## verge it grows from and a tip lighter and warmer, averaging about the
## verge's own value, so the bed reads as depth and light rather than as a
## paler carpet (roads stay the palest thing on the ground). This one is for
## any map whose region file has no `grass` section; a region's own palette
## (Four Gates' lush green, Amberwood's dry straw and amber, Lantern Reach's
## coastal green) and its per-renderer `value` trim live in its file
## (`grass_palette`). The shader holds GRASS_PALETTE_SLOTS palettes, slot 0
## this one; the grass hands the others out as it meets their regions.
const GRASS_PALETTE_DEFAULT := {"root": Color(0.09, 0.15, 0.06), "tip": Color(0.52, 0.6, 0.28)}
## How many palettes the grass shader holds (grass_beds.gdshader's arrays).
## A client that walks into more regions with their own palettes than this
## grows the rest in slot 0's.
const GRASS_PALETTE_SLOTS := 32
## Wildflowers: a region's `grass.flowers` is the share of its tufts, inside a
## drift, whose blade tips take a flower's colour instead of the palette's tip
## (0, the default, grows none). The drifts are value noise over the ground,
## GRASS_FLOWER_DRIFT_METRES across, cut at GRASS_FLOWER_DRIFT so that about
## two fifths of a meadow carries any; a tuft flowers from GRASS_FLOWER_HEIGHT
## up its blades. The colours are display values lit as the grass is: white,
## buttercup, cornflower and poppy, the first two twice as common.
const GRASS_FLOWER_COLOURS: Array[Color] = [Color(0.96, 0.95, 0.88), Color(0.98, 0.84, 0.2),
	Color(0.36, 0.52, 0.95), Color(0.9, 0.2, 0.16)]
const GRASS_FLOWER_DRIFT_METRES := 9.0
const GRASS_FLOWER_DRIFT := Vector2(0.48, 0.66)
const GRASS_FLOWER_HEIGHT := Vector2(0.55, 0.8)
## The palettes' value in each renderer. The compatibility renderer lights
## the display-encoded colour, Forward+ its linear value with SSIL's bounce
## on top: at 1 in both, Forward+ drew Four Gates' tufts at luminance 125
## over grass at 83, the compatibility renderer at 99 over 118.
const GRASS_VALUE_COMPAT := 1.3
const GRASS_VALUE_FORWARD := 0.3
## And their chroma: the compatibility renderer's grade drove Four Gates'
## tufts to (64, 101, 20), a blue channel near zero, while Forward+ drew the
## same palette a grey olive (71, 78, 46).
const GRASS_CHROMA_COMPAT := 0.85
const GRASS_CHROMA_FORWARD := 1.35
## The root-to-tip blend's power (above 1, most of a blade is the root's
## colour and only its end lights up) and the vertex-colour shade at the root.
const GRASS_GRADIENT_POWER := 1.4
const GRASS_ROOT_SHADE := 0.75
## Every tuft keeps this share of its root-to-tip gradient about the middle
## (0.45 of the way): the regions' palettes run from a root about a fifth of
## the tip's luminance, and dark roots beside bright tips one or two pixels
## apart were most of the speckle the reviews measured. Against renders with
## no grass at all (ELORIA_LOOK_GRASS_DEBUG=none) the beds added 16-34 to hf95
## at ss_wild, ss_grove, md_hub, cw_hub, cw_horizon and vs_road.
const GRASS_CONTRAST := 0.6
## Every tuft's value moves by up to this much either way, and a slow noise
## (GRASS_TONE_METRES across) turns whole beds warmer or cooler by up to
## GRASS_WARM, so a field reads as painted patches rather than one colour. Both
## are mild: a tuft also takes the ground paint's own mottle at its foot, and
## at 0.1 the jitter alone made single tufts stand out as specks.
const GRASS_VALUE_JITTER := 0.05
const GRASS_TONE_METRES := 11.0
const GRASS_WARM := Color(1.05, 1.0, 0.9)
const GRASS_SPECULAR := 0.15
## Wind: the tips lean downwind by up to GRASS_WIND_METRES and sway on a wave
## GRASS_WIND_WAVE_METRES long that rolls across the field, swelling and
## easing with gusts. Directions are in the continent frame (x east, z south).
const GRASS_WIND_DIRECTION := Vector2(0.8, -0.6)
const GRASS_WIND_METRES := 0.1
const GRASS_WIND_SPEED := 1.7
const GRASS_WIND_WAVE_METRES := 6.5
const GRASS_GUST_SPEED := 0.37
## The render layer the grass draws on: the main camera's gameplay layer,
## which the map cameras do not render (the maps are navigation aids).
const GRASS_RENDER_LAYER := 2
## ELORIA_LOOK_GRASS_DEBUG=1 prints each finished build's placement census;
## =none grows no grass at all, for measuring the tufts against the bare
## painted ground under them (l4/diffpix.py).
const GRASS_DEBUG_VARIABLE := "ELORIA_LOOK_GRASS_DEBUG"

# --- Sky and haze (layer L5) -------------------------------------------------

## The painted sky starts from the region's own declared sky colours (after
## the hour has moved them, as DayNightBinder would), so Four Gates keeps its
## clear blue and Amberwood its dusky autumn sky. A map that declares no sky
## takes its colours from its region file's `sky` section (Lantern Reach
## declared only a dark background colour, which the grade lifted to a flat
## pale cyan wall above its sea), or else these, the binder's own defaults.
const SKY_FALLBACK := {"top": Color("3d7ec2"), "horizon": Color("bcc9cd")}
## The reference skies are blue down to a thin warm pale haze at the horizon,
## where the manifests' horizons are cool grey-blue (Four Gates) or a dull
## warm grey (Amberwood). Daylight warms the sky's horizon colour only this far
## towards SKY_WARM (display colours), a warm cream, and the haze band (which
## is also the fog) SKY_HAZE_WARMTH further, lifted a little, so the far ground
## melts into light rather than into grey. The first capture warmed the whole
## horizon by 0.35: the sky above the haze went cream-grey, an overcast day.
const SKY_WARM := Color(1.0, 0.87, 0.68)
const SKY_HORIZON_WARMTH := 0.12
const SKY_HAZE_WARMTH := 0.45
## A region's file may name its own (`sky.haze_warmth`, LookSky.sky_colours):
## sw_isle's lagoon fog is blue, and warmed by 0.45 its far views read cream.
## Lifted 0.1, the haze band was the brightest thing in a low view (197 luma
## at gm_horizon, a paper-white wall over the tutorial islands) and pulled the
## eye off the road and the landmark.
const SKY_HAZE_LIFT := 0.03
## And never brighter than this display value: the sky takes the grade's
## exposure too, so a pale declared horizon (Whitehorn's, Crownwater's) came
## out white over white snow or over the far palace. 0.72 still left it near
## white (198); 0.66.
const SKY_HAZE_VALUE_MAX := 0.66
## Only a clear sky is painted as the bright day (LookSky.clearness): a
## declared zenith this blue (hue window in degrees, with SKY_CLEAR_HUE_EDGE
## either side) and this saturated. Every clear map's zenith is 208-218
## degrees at 0.6-0.8; the Amethyst Barrens' violet dusk (249 degrees) and
## the Grey Moors' overcast (0.23) are not, and keep their own colours, with
## clouds in their horizon's colour lifted SKY_MOODY_CLOUD_LIFT and at
## SKY_MOODY_CLOUD_OPACITY of the clear sky's opacity.
const SKY_CLEAR_HUE := Vector2(190.0, 235.0)
const SKY_CLEAR_HUE_EDGE := 10.0
const SKY_CLEAR_SATURATION := Vector2(0.3, 0.5)
const SKY_MOODY_CLOUD_LIFT := 0.12
const SKY_MOODY_CLOUD_OPACITY := 0.5
## The zenith is taken this far towards a clear, deep blue, which lifts
## Amberwood's murky navy (0.15, 0.25, 0.42) and deepens Four Gates' blue
## (0.24, 0.45, 0.73). AgX and the grade's saturation pale a blue sky a long
## way: Four Gates' own zenith drew about (122, 166, 207), the low reference
## skies are nearer (70, 130, 210).
const SKY_ZENITH_DEEP := Color(0.08, 0.3, 0.78)
const SKY_ZENITH_DEPTH := 0.45
## The gradient from horizon to zenith: 1 - (1 - sin(elevation))^power, so the
## zenith's blue takes over soon above the haze: two thirds of it 10 degrees
## up. A low camera sees at most about 13 degrees of sky, and at 2.6 (a third
## there) that sky was the pale horizon's.
const SKY_GRADIENT_POWER := 6.0
## The haze band: in the sky it fades from exactly the haze colour at the
## horizon to none at this sine of elevation (about 6 degrees); below the
## horizon, where nothing has loaded or the world has ended, it carries on and
## gives way to the old ground colour by this sine (about 17 degrees). A map
## camera looking straight down still sees only that ground colour. At 0.1
## the band filled most of what a low view sees of the sky, and over
## Whitehorn's snow it read as white sky meeting white ground (wr_horizon's
## sky 198 against develop's 151); at 0.07 (about 4 degrees) the zenith's
## blue comes down to it.
const SKY_HAZE_HEIGHT := 0.07
const SKY_HAZE_DEPTH := 0.3
## Brushed cumulus: four octaves of value noise on a flat cloud layer, the
## noise this many cells per unit of the layer's plane (larger, smaller
## clouds), stretched across the wind (x) by SKY_CLOUD_STRETCH so the masses
## read as horizontal brush strokes. The noise is pushed SKY_CLOUD_CONTRAST
## times further from its mean, then cut at SKY_CLOUD_THRESHOLD with a soft
## edge of SKY_CLOUD_SOFTNESS either side (about a quarter of the sky covered,
## a tenth solid), at most SKY_CLOUD_OPACITY opaque: uncut, most of the noise
## sits inside the soft edge and the clouds were one thin grey veil. A
## cloud is SKY_CLOUD_LIT, brighter than the sky, on its sun-facing side and
## towards the sky behind it at SKY_CLOUD_SHADE of its value in its core and
## underside. They fade in between the two elevations (sines) of
## SKY_CLOUD_BAND, above the haze. Shaded half-way to the sky, the first
## capture's clouds read as a grey overcast.
const SKY_CLOUD_SCALE := 2.2
const SKY_CLOUD_STRETCH := 0.5
const SKY_CLOUD_CONTRAST := 1.8
const SKY_CLOUD_THRESHOLD := 0.62
const SKY_CLOUD_SOFTNESS := 0.06
const SKY_CLOUD_OPACITY := 0.9
const SKY_CLOUD_LIT := Color(1.0, 0.97, 0.9)
const SKY_CLOUD_NIGHT := Color(0.3, 0.33, 0.42)
const SKY_CLOUD_SHADE := 0.94
const SKY_CLOUD_BAND := Vector2(0.03, 0.2)
## A warm glow round the sun: a wide halo and a tighter core, this colour over
## the sun's own light. At noon the sun stands 62 degrees up, out of every
## camera framing; it matters at dawn and dusk.
const SKY_SUN_GLOW := Color(1.0, 0.82, 0.55)
const SKY_SUN_HALO := 0.25
const SKY_SUN_CORE := 0.6
## The haze is depth fog in the haze colour, and it replaces the grade's fog
## (FOG_BEGIN and after). The grade's fog left the ground 70 % clear at 320 m,
## so wherever streaming stopped the ground ended in a hard line against the
## sky. This gathers from HAZE_BEGIN to HAZE_END along a smoothstep raised to
## HAZE_CURVE, up to HAZE_DENSITY: nothing in the default -60 degree framing
## (its far edge is about 50 m away: under 0.1 %), 6 % at 150 m, 31 % at
## 250 m, 59 % at 330 m and 75 % from 420 m. A map that declares denser fog
## gets more, as the grade did, so Amberwood stays mistier than the city. At
## 0.8 from 380 m the far Four Gates town beyond the south gate bleached into
## the haze at the -15 degree view: a landmark lost to hide the world's edge.
## From 40 m on a curve of 1.6 the middle distance hazed too (31 % at 250 m):
## Crownwater's palace dome went from saturation 0.34 to 0.15 at cw_horizon
## and Mirrorhold's valley into a flat cream wall; from 80 m on 2.0 it is
## 19 % there, and the world's edge is as hidden (52 % at 330 m, 75 % beyond).
const HAZE_BEGIN := 80.0
const HAZE_END := 420.0
const HAZE_CURVE := 2.0
const HAZE_DENSITY := 0.75
const HAZE_DENSITY_PER_DECLARED := 100.0
const HAZE_DENSITY_MAX := 0.92
## The haze a fog bank closes it to (WeatherSky marks the weather's fog in the
## manifest's `fog.weather`, 0..1): from HAZE_BEGIN-HAZE_END to these at full
## fog, on a curve of 1. Begun at 80 m, the haze could only ever grey the far
## half of a frame, so a fog state read as an overcast one. From 6 m to 150 m
## the route a player walks went opaque in production scenes; from 16 m to
## 200 m it reads (2026-10-19 playtest).
const WEATHER_HAZE_BEGIN := 16.0
const WEATHER_HAZE_END := 200.0
## The density a fog bank raises the haze to. The fog blends a map's clear-day
## density (haze_density, 0.75-0.92) toward the larger of the two, never down:
## blended down to 0.68, a fog bank left a third of the geometry and the
## streamed world's edge showing beyond 200 m, more than a clear day shows
## beyond HAZE_END. At full fog this is 4 % at 40 m, 14 % at 60 m, 41 % at
## 100 m, 78 % at 150 m and 95 % from 200 m.
const WEATHER_HAZE_DENSITY := 0.95
## How much of the haze also veils the sky itself, clouds and zenith alike.
## Little: the painted sky draws its own haze where it belongs, at the horizon.
const HAZE_SKY_AFFECT := 0.1
## ELORIA_LOOK_SKY_DEBUG=1 draws the painted sky flat magenta above the
## horizon and cyan below it, for counting how much of a capture is sky; =2
## leaves the clouds out; =3 and =4 draw the zenith's and the horizon's colour
## flat, for reading what AgX and the grade make of them.
const SKY_DEBUG_VARIABLE := "ELORIA_LOOK_SKY_DEBUG"

## True for either painted mode. Loader workers read this too; mode changes
## are applied to already-loaded roots by LookSwitch.
static func enabled() -> bool:
	return mode() != Mode.ORIGINAL

static func mode() -> Mode:
	var forced := _forced_mode()
	return (forced if forced >= 0 else _player_mode) as Mode

static func full_painted() -> bool:
	return mode() == Mode.FULL_PAINTED

static func _forced_mode() -> int:
	var value := OS.get_environment(ENABLE_VARIABLE)
	if value == "0":
		return Mode.ORIGINAL
	if value == "1":
		return Mode.FULL_PAINTED
	return mode_named(value)

static func mode_named(value: String) -> int:
	return MODE_NAMES.find(value.strip_edges().to_lower())

static func mode_name(value: int) -> String:
	return MODE_NAMES[value if value >= 0 and value < MODE_NAMES.size() else MODE_DEFAULT]

static func player_mode() -> Mode:
	return _player_mode as Mode

static func set_player_mode(value: int) -> bool:
	var before := mode()
	_player_mode = value if value >= 0 and value < MODE_NAMES.size() else MODE_DEFAULT
	_note_switch()
	return mode() != before

## Old preferences enabled the whole bundle by default. Move those players
## to Painted ground; an explicit old Off still means Original.
static func mode_from_settings(config: ConfigFile) -> int:
	var value: Variant = config.get_value("graphics", "appearance", "")
	if value is String:
		var named := mode_named(value)
		if named >= 0:
			return named
	var legacy: Variant = config.get_value("graphics", "look", true)
	return Mode.ORIGINAL if legacy is bool and not legacy else MODE_DEFAULT

## True when ELORIA_LOOK decides the switch, so the player's choice is kept
## but has no effect (the settings window greys it out and says why).
static func look_forced() -> bool:
	return _forced_mode() >= 0

## The player's own choice, whether or not ELORIA_LOOK overrides it.
static func player_look() -> bool:
	return _player_mode != Mode.ORIGINAL

## Compatibility setter: true selects Full painted, false selects Original.
## Returns whether the effective mode changed.
static func set_player_look(on: bool) -> bool:
	return set_player_mode(Mode.FULL_PAINTED if on else Mode.ORIGINAL)

## The graphics quality in use (Quality): ELORIA_LOOK_QUALITY's when it names
## one, otherwise the player's (`set_player_quality`, the settings file's
## [graphics] quality), HIGH for a player who never chose. A fresh profile is
## first given its hardware's quality (src/runtime/hardware_tier.gd), saved
## there like a choice.
static func quality() -> Quality:
	var forced := quality_named(OS.get_environment(QUALITY_VARIABLE))
	return (forced if forced >= 0 else _player_quality) as Quality

## True when ELORIA_LOOK_QUALITY decides the quality.
static func quality_forced() -> bool:
	return quality_named(OS.get_environment(QUALITY_VARIABLE)) >= 0

## The player's own quality, whether or not ELORIA_LOOK_QUALITY overrides it.
static func player_quality() -> Quality:
	return _player_quality as Quality

## Records the player's quality; one out of range is taken as the default.
## Returns true when `quality()`'s answer changed.
static func set_player_quality(level: int) -> bool:
	var before := quality()
	_player_quality = level if level >= 0 and level < QUALITY_NAMES.size() else QUALITY_DEFAULT
	return quality() != before

## The Quality a name stands for (QUALITY_NAMES, any case), or -1.
static func quality_named(name: String) -> int:
	return QUALITY_NAMES.find(name.strip_edges().to_lower())

## The name a Quality is written as.
static func quality_name(level: int) -> String:
	return QUALITY_NAMES[clampi(level, 0, QUALITY_NAMES.size() - 1)]

## `key`'s entry (QUALITY_PRESETS) for the quality in use, after any
## ELORIA_LOOK_QUALITY_TRIM override of it.
static func quality_value(key: String) -> Variant:
	var value: Variant = QUALITY_PRESETS[quality()][key]
	var trims := OS.get_environment(QUALITY_TRIM_VARIABLE)
	if trims.is_empty():
		return value
	for pair: String in trims.split(",", false):
		if pair.get_slice("=", 0).strip_edges() != key or not pair.contains("="):
			continue
		var raw := pair.get_slice("=", 1).strip_edges()
		if value is bool:
			return raw not in ["0", "false", "off", ""]
		if value is int:
			return raw.to_int()
		return raw.to_float()
	return value

## The player's switch and quality as main read them from the settings file or
## the settings window last set them. Read through `enabled` and `quality`.
static var _player_mode: int = MODE_DEFAULT
static var _player_quality: int = QUALITY_DEFAULT

# The switch's generation counts every change of mode, including ground/full, so a
# root painted (or left alone) under an older answer can be told apart from
# one that already follows the current one. Loader workers read it too.
static var _switch_mutex := Mutex.new()
static var _generation := 0
static var _generation_state: int = MODE_DEFAULT
static var _stamps: Dictionary = {}

## The switch's generation now (see `stale`).
static func switch_generation() -> int:
	_note_switch()
	_switch_mutex.lock()
	var generation := _generation
	_switch_mutex.unlock()
	return generation

## `enabled()`, recorded against `root` (a map, chunk or neighbour the loader
## is finishing, or the map main binds): the painters ask this rather than
## `enabled()` when they start on a root. The generation is read before the
## switch, and only the first painter's is kept, so a toggle that lands while
## a worker is painting leaves the root marked stale (`stale`) whichever way
## the worker read it, and main puts it right when it adopts it.
static func enabled_for(root: Node) -> bool:
	var generation := switch_generation()
	if root != null:
		_switch_mutex.lock()
		if not _stamps.has(root.get_instance_id()):
			_stamps[root.get_instance_id()] = generation
		_switch_mutex.unlock()
	return enabled()

## Marks `root` as following the switch's current answer (LookSwitch.sync).
static func stamp(root: Node) -> void:
	if root == null:
		return
	var generation := switch_generation()
	_switch_mutex.lock()
	_stamps[root.get_instance_id()] = generation
	_switch_mutex.unlock()

## True when `root` was painted, or left unpainted, under an older answer of
## the switch than the current one. A root no painter has seen is not stale:
## there is nothing of the look's on it to put right.
static func stale(root: Node) -> bool:
	if root == null:
		return false
	var generation := switch_generation()
	_switch_mutex.lock()
	var stamped: Variant = _stamps.get(root.get_instance_id())
	_switch_mutex.unlock()
	return stamped != null and int(stamped) != generation

## True while some root that is still alive was painted, or left unpainted,
## under an older answer of the switch (`stale`): main then looks for it among
## the loaded roots. Forgets the roots that have been freed on the way, so it
## costs a walk of the live roots' stamps and nothing more.
static func any_stale() -> bool:
	var generation := switch_generation()
	var found := false
	_switch_mutex.lock()
	for id: int in _stamps.keys():
		if not is_instance_id_valid(id):
			_stamps.erase(id)
		elif int(_stamps[id]) != generation:
			found = true
	_switch_mutex.unlock()
	return found

## Counts an effective mode change into the generation. Returns the legacy
## enabled answer; the generation itself distinguishes all three modes.
static func _note_switch() -> bool:
	var now := mode()
	_switch_mutex.lock()
	if now != _generation_state:
		_generation_state = now
		_generation += 1
	_switch_mutex.unlock()
	return now != Mode.ORIGINAL

## Which family the renderer in use belongs to (src/runtime/renderer_family.gd).
const RendererFamily := preload("res://src/runtime/renderer_family.gd")

## True when the renderer has SSAO and SSIL. Only Forward+ does; Mobile and the
## compatibility renderer ignore the settings but warn about them, so they are
## not set there at all.
static func screen_space_effects() -> bool:
	return RendererFamily.screen_space_effects()

## False below HIGH quality, and when the client was started with
## ELORIA_LOOK_SSIL=0 (SSIL_VARIABLE).
static func ssil_enabled() -> bool:
	return bool(quality_value("ssil")) and OS.get_environment(SSIL_VARIABLE) != "0"

## False at LOW quality, and when the client was started with
## ELORIA_LOOK_SSAO=0 (SSAO_VARIABLE).
static func ssao_enabled() -> bool:
	return bool(quality_value("ssao")) and OS.get_environment(SSAO_VARIABLE) != "0"

## False at LOW quality.
static func glow_enabled() -> bool:
	return bool(quality_value("glow"))

## The tone curve in use: TONEMAP_CURVE unless an A/B capture names another.
static func tonemap_curve() -> Dictionary:
	var requested := OS.get_environment(TONEMAP_VARIABLE).to_lower()
	if TONEMAP_CURVES.has(requested):
		return TONEMAP_CURVES[requested]
	return TONEMAP_CURVES[TONEMAP_CURVE]

## The saturation to grade a map with, from what its manifest declares.
static func saturation(declared: float) -> float:
	var base := SATURATION_FORWARD if linear_renderer() else SATURATION
	return base * (1.0 + (declared - 1.0) * SATURATION_BOOST_SHARE)

## A map's trim on `key` ("exposure" or "saturation") from its region file's
## `grade` section; 1 for most maps. A continent region's (`continent`) is
## ignored, with a warning, because the continent shares one grade (see
## FORWARD_EXPOSURE's neighbour above).
static func map_trim(map_id: String, key: String, continent := false) -> float:
	if continent:
		var group := grade_group(map_id)
		if not group.is_empty():
			return float(region_value(group, "grade", key, 1.0))
		if not region_section(map_id, "grade").is_empty():
			_warn_once("grade:" + map_id, "look region %s: a continent region's grade "
				% map_id + "section is ignored; the continent shares one grade")
		return 1.0
	return float(region_value(map_id, "grade", key, 1.0))

## A trim on the grade's light for `map_id`: `ambient_energy` scales the fill
## under AMBIENT_ENERGY_SCALE and `ambient_cool` replaces AMBIENT_COOL_SHARE,
## how far the ambient goes to AMBIENT_COOL. Read as `map_trim` reads the
## exposure: from a continent region's grade group, from a map's own file
## outside the continent, and `fallback` for a continent region without a group.
static func grade_value(map_id: String, key: String, fallback: float, continent := false) -> float:
	if continent:
		var group := grade_group(map_id)
		return fallback if group.is_empty() else float(region_value(group, "grade", key, fallback))
	return float(region_value(map_id, "grade", key, fallback))

## The grade group a continent region's file names (`grade.group`), or "" when
## it shares the continent's grade. A map outside the continent has its own
## trims and no group.
static func grade_group(map_id: String) -> String:
	return str(region_section(map_id, "grade").get("group", ""))

## True when a patch tint (display colour) is green: its green leads its red
## and blue by at least GRASS_PATCH_GREEN of itself. The ground paint's meadow
## class (LookGround.is_meadow), its stone test and the grass's green patches
## (LookGrassBeds) all ask this one question, so they agree: judged apart (an
## absolute lead of 0.1 for stone, a relative 0.06 for grass), Sunmane's pale
## grain patches (#c7dbb8) were painted as paving and grew grass at once.
static func green_tint(tint: Color) -> bool:
	return (tint.g - maxf(tint.r, tint.b)) / maxf(tint.g, 0.0001) >= GRASS_PATCH_GREEN

## True in the renderers that light in linear space, Forward+ and Mobile,
## which some trims tell apart from the compatibility renderer (see
## SUN_WARMTH_FORWARD): the `_FORWARD` constants and a region file's `_forward`
## keys were tuned in Forward+ and apply in Mobile too, which lights the same
## linear albedo. RendererFamily asks the engine once (the renderer never
## changes while the client runs), so the loader's worker threads, which paint
## the ground too, may call this.
static func linear_renderer() -> bool:
	return RendererFamily.linear_lighting()

## linear_renderer()'s name from before Mobile took the Forward+ trims, kept
## for callers not yet moved over; prefer linear_renderer().
static func forward_plus() -> bool:
	return RendererFamily.linear_lighting()

## The exposure trim for the renderer in use (FORWARD_EXPOSURE in Forward+ and
## Mobile).
static func renderer_exposure() -> float:
	return FORWARD_EXPOSURE if linear_renderer() else 1.0

## The key light's warmth for the renderer in use (SUN_WARMTH_FORWARD in
## Forward+ and Mobile).
static func sun_warmth() -> Color:
	return SUN_WARMTH_FORWARD if linear_renderer() else SUN_WARMTH

## The depth fog's density at FOG_END for a manifest's exponential density.
static func fog_density(declared: float) -> float:
	return clampf(FOG_DENSITY + maxf(declared, 0.0) * FOG_DENSITY_PER_DECLARED,
		0.0, FOG_DENSITY_MAX)

## The sky colours (`top`, `horizon`) for a map that declares no sky: its
## region file's `sky` section, else SKY_FALLBACK.
static func sky_fallback(map_id: String) -> Dictionary:
	return {"top": region_value(map_id, "sky", "top", SKY_FALLBACK.top),
		"horizon": region_value(map_id, "sky", "horizon", SKY_FALLBACK.horizon)}

## False when `map_id`'s region file turns the painted sky off (`sky.paint`
## 0): an interior that declares a sun for its open-to-sky sections but whose
## void is meant dark (the Sunmane wind caves, the Ssarathi archive, the
## Drowned Crown), where the painted sky and haze lit the void round the rooms
## (near-black 70 % to 0.6 % in the caves, a pale haze band where develop is
## black). The binder's own sky and the grade stay.
static func sky_painted(map_id: String) -> bool:
	return float(region_value(map_id, "sky", "paint", 1.0)) > 0.0

## The haze's density at HAZE_END for a manifest's exponential density, from
## `map_id`'s own clear-day density where its sky names one (`sky_value`).
static func haze_density(declared: float, map_id := "") -> float:
	var base := HAZE_DENSITY if map_id.is_empty() else float(sky_value(map_id, "haze_density", HAZE_DENSITY))
	return clampf(base + maxf(declared, 0.0) * HAZE_DENSITY_PER_DECLARED,
		0.0, HAZE_DENSITY_MAX)

## A trim on the painted sky's shape for `map_id` (a map or one of its chunks):
## how deep its zenith, how soon the zenith's blue takes over, how tall, bright
## and dense its haze, how much of the zenith's blue its haze and horizon take
## (`haze_zenith`, `horizon_zenith`; 0 by default), and its clouds' scale,
## stretch, contrast, threshold and softness; `fallback` (the SKY_ and HAZE_
## constant) when it names none. A region in a grade group reads its group's
## file first (`grade_group`): like the grade, the sky belongs to whichever map
## the player stands on, so regions streamed beside each other must share it or
## it steps at the crossing.
static func sky_value(map_id: String, key: String, fallback: Variant) -> Variant:
	var region_id := map_id.get_slice("__chunk_", 0)
	var group := grade_group(region_id)
	if not group.is_empty():
		var shared: Variant = region_value(group, "sky", key, null)
		if shared != null:
			return shared
	return region_value(region_id, "sky", key, fallback)

## Trims calibrated on OpenGL as well as Forward+ and Mobile. A region
## may override any of them with a bare or compatibility-specific value.
const ISLAND_SHARED_GROUND := [
	"meadow_chroma", "meadow_tint", "meadow_value", "paint_all", "paint_all_keep",
	"paint_all_shore", "paint_all_shore_from", "paint_all_value", "path_chroma",
	"path_luma", "path_tint", "paving_tint", "verge_grain", "verge_grain_steep",
	"verge_grass_blue", "verge_grass_pull", "verge_grass_red", "verge_grass_tint",
	"verge_grass_value", "verge_green_red", "verge_saturation", "verge_value_earth",
	"verge_value_green",
]

## A region's ground trim on `key` from its region file's `ground` section,
## or the renderer's default when it has none: GROUND_FORWARD's entry in the
## linear renderers (Forward+ and Mobile), else `fallback`. A `<key>_forward`
## entry wins over `<key>` there (and `<key>_compat` in the compatibility
## renderer), as in every section (`region_value`).
static func ground_value(region_id: String, key: String, fallback: Variant) -> Variant:
	var renderer_default: Variant = fallback
	if RendererFamily.linear_lighting():
		renderer_default = GROUND_FORWARD.get(key, fallback)
	elif key in ISLAND_SHARED_GROUND and grade_group(region_id) == "landfall_isles":
		# Use the named island's tiles, verge and roads in OpenGL too.
		# The bare and _compat keys still take precedence there. Ground
		# colour is linear inside the shader, while direct light in OpenGL
		# brightens the paths more than it does in the linear renderers.
		var source: Variant = region_section(region_id, "ground").get(key + "_forward")
		if source != null:
			renderer_default = float(source) * 0.76 if key == "path_luma" else source
	return region_value(region_id, "ground", key, renderer_default)

# --- Per-map and per-region data ---------------------------------------------

## Where each map's and region's own look lives: one file per id,
## REGIONS_DIRECTORY/<id>.json, where <id> is the manifest's asset id (a
## continent chunk, `<region>__chunk_<x>_<z>`, reads its region's file; see
## LookGround.region_of). The constants above are every map's defaults; a file
## says only where its map differs, and a map without one is drawn with the
## defaults. The schema, and why each pilot value is what it is, is in
## regions/README.md; REGION_SECTIONS is what the code reads.
const REGIONS_DIRECTORY := "res://src/world/look/regions"
## The sections a region file may hold and the keys each may hold. A number
## or colour key may also carry a `_forward` or `_compat` suffix, which wins
## over the bare key in that renderer (`_forward`: Forward+ and Mobile, see
## `region_value`). `grass.layers`, `water.decode_albedo` and the `foliage`
## lists are tables, not trims, and take no suffix. `id` (the file's own
## name), `schema` and `notes` (prose for whoever retunes the region) sit
## beside the sections.
const REGION_SECTIONS := {
	"grade": ["exposure", "saturation", "background", "group", "ambient_energy", "ambient_cool"],
	"ground": ["path_luma", "path_tint", "path_chroma", "verge_value_green",
		"verge_value_earth", "verge_saturation", "verge_green_red", "verge_earth_red", "deck_path",
		"deck_road_colour", "deck_tint", "deck_chroma", "deck_grain", "path_detail",
		"path_fine", "rock_value", "meadow_value", "meadow_chroma", "meadow_tint", "keep_patches",
		"paving_tint", "verge_grain", "verge_grain_steep", "class_textures", "kit_paving",
		"rock_face", "verge_grass_tint", "verge_grass_pull", "verge_grass_value", "verge_grass_blue",
		"verge_grass_red", "paint_textures", "paint_bare_textures", "paint_all", "paint_all_value",
		"paint_all_shore", "paint_all_shore_from", "paint_all_keep", "paint_steep",
		"paint_tint", "rock_face_metres",
		"rock_face_own", "rock_face_colour", "rock_face_stone_from", "rock_face_stone_cut"],
	"grass": ["root", "tip", "value", "layers", "open", "meadow", "open_green", "flowers"],
	"sky": ["top", "horizon", "paint", "clear", "haze_warmth", "zenith_depth", "gradient_power",
		"haze_height", "haze_value_max", "haze_density", "haze_zenith", "horizon_zenith",
		"cloud_scale", "cloud_stretch", "cloud_contrast", "cloud_threshold", "cloud_softness"],
	"water": ["decode_albedo", "inland_tint", "sea_value", "sea_chroma", "sea_tint"],
	"foliage": ["crown_materials", "tree_words", "shrub_words", "untamed_words", "plain_words",
		"frost_words", "leaf_words", "crown_tint"],
	"props": ["keep_words", "keep_chroma", "keep_tint", "hole_words"],
}
const REGION_TABLE_KEYS := ["layers", "decode_albedo", "crown_materials", "tree_words",
	"shrub_words", "untamed_words", "plain_words", "frost_words", "leaf_words", "keep_words", "keep_patches", "hole_words",
	"class_textures", "kit_paving", "paint_textures", "paint_bare_textures"]
const REGION_META_KEYS := ["id", "schema", "notes"]
## Keys whose values are colours: [r, g, b] display (sRGB) components, exactly
## as a Color() constant takes them, or "#rrggbb".
const REGION_COLOUR_KEYS := ["path_tint", "root", "tip", "top", "horizon", "deck_road_colour",
	"deck_tint", "inland_tint", "keep_tint", "meadow_tint", "paving_tint", "sea_tint",
	"crown_tint", "verge_grass_tint", "rock_face_colour"]
## The lists a region's `foliage` section extends, by key.
const FOLIAGE_DEFAULTS := {"crown_materials": CROWN_MATERIALS, "tree_words": KIT_TREE_WORDS,
	"shrub_words": KIT_SHRUB_WORDS, "untamed_words": KIT_UNTAMED_WORDS,
	"plain_words": KIT_NOT_FOLIAGE_WORDS, "frost_words": [], "leaf_words": []}

## Parsed region files by id ({} for an id with no file), each read once.
## Chunks are painted on the loader's worker threads, so the cache is locked.
static var _regions: Dictionary = {}
static var _regions_mutex := Mutex.new()
static var _warned: Dictionary = {}

## `id`'s region file, parsed, typed (its colours are Colors, its numbers
## floats) and kept; {} when it has none. Read-only.
static func region(id: String) -> Dictionary:
	_regions_mutex.lock()
	var data: Variant = _regions.get(id)
	if data == null:
		data = _load_region(id)
		_regions[id] = data
	_regions_mutex.unlock()
	return data

## The file `id`'s look is read from.
static func region_path(id: String) -> String:
	return REGIONS_DIRECTORY.path_join(id + ".json")

## Every id that has a region file.
static func region_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for file: String in DirAccess.get_files_at(REGIONS_DIRECTORY):
		if file.get_extension() == "json":
			ids.append(file.get_basename())
	ids.sort()
	return ids

## Forgets every region file read so far (and every `define_region`), so the
## next use reads the files again.
static func reload_regions() -> void:
	_regions_mutex.lock()
	_regions.clear()
	_regions_mutex.unlock()

## Uses `raw`, a region file's content, for `id` until `reload_regions`, as if
## it had been read from `id`'s file; for tests and previews. Returns what is
## wrong with it, as `region_problems` would.
static func define_region(id: String, raw: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	var data := typed_region(raw, id, problems)
	data.make_read_only()
	_regions_mutex.lock()
	_regions[id] = data
	_regions_mutex.unlock()
	return problems

## Section `section` of `id`'s file; {} when it has none.
static func region_section(id: String, section: String) -> Dictionary:
	var value: Variant = region(id).get(section)
	return value if value is Dictionary else {}

## `key` in `id`'s `section`: `<key>_forward` in the linear renderers
## (`<key>_compat` in the compatibility renderer) wins over `<key>`; `fallback`
## when neither is there. The `_forward` suffix keeps the name it had when
## Forward+ was the only linear renderer and now means "lit in linear space":
## Mobile reads it as Forward+ does (`linear_renderer`). There are no `_mobile`
## keys; a Mobile-only trim would be a runtime value, never one baked into the
## prepared world, whose caches Mobile shares with Forward+.
static func region_value(id: String, section: String, key: String, fallback: Variant) -> Variant:
	var entries := region_section(id, section)
	var renderer_key := key + ("_forward" if RendererFamily.linear_lighting() else "_compat")
	if entries.has(renderer_key):
		return entries[renderer_key]
	return entries.get(key, fallback)

## `id`'s grass palette: its root and tip (GRASS_PALETTE_DEFAULT's where it
## names none) times its `value` trim for the renderer in use, measured
## against its painted ground; {} when its file names no palette, which grows
## the default one.
static func grass_palette(id: String) -> Dictionary:
	var grass := region_section(id, "grass")
	var own := false
	for key: String in grass:
		own = own or not (key.begins_with("layers") or key.begins_with("open")
			or key.begins_with("meadow"))
	if not own:
		return {}
	var trim := float(_grass_value(id, "value", 1.0))
	var root_colour: Color = _grass_value(id, "root", GRASS_PALETTE_DEFAULT.root)
	var tip_colour: Color = _grass_value(id, "tip", GRASS_PALETTE_DEFAULT.tip)
	return {"root": root_colour * trim, "tip": tip_colour * trim,
		"flowers": clampf(float(region_value(id, "grass", "flowers", 0.0)), 0.0, 1.0)}

## A grass palette key as `region_value` reads it, except that a region that
## tuned its palette's colours for one renderer only lends them to the other
## (the renderers' own value and chroma scales, GRASS_VALUE_* and
## GRASS_CHROMA_*, are applied on top either way). Falling back to the default
## palette instead, the compatibility renderer drew Verdant's and Westhaven's
## beds as the dark speckle their notes measured the default at (hf95 82 at
## vs_road, 59 at wh_border_fg, against 42 and 38 in Forward+). A `value` trim
## is never lent: it was measured against one renderer's ground, and Verdant's
## Forward+ 1.6 drew near-white tips in the other.
static func _grass_value(id: String, key: String, fallback: Variant) -> Variant:
	var entries := region_section(id, "grass")
	var linear := RendererFamily.linear_lighting()
	var own_key := key + ("_forward" if linear else "_compat")
	var other_key := key + ("_compat" if linear else "_forward")
	if entries.has(own_key):
		return entries[own_key]
	if entries.has(key) or key == "value":
		return entries.get(key, fallback)
	return entries.get(other_key, fallback)

## How grassy a biome layer whose texture file is `file` (lower case) is:
## `id`'s own `grass.layers` words first, then GRASS_LAYER_WORDS, else
## GRASS_LAYER_DEFAULT.
static func grass_layer_value(id: String, file: String) -> float:
	var own: Variant = region_section(id, "grass").get("layers")
	if own is Dictionary:
		for word: String in own:
			if file.contains(word):
				return float(own[word])
	for word: String in GRASS_LAYER_WORDS:
		if file.contains(word):
			return float(GRASS_LAYER_WORDS[word])
	return GRASS_LAYER_DEFAULT

## The foliage list `key` (a FOLIAGE_DEFAULTS key) for `id`'s roots: every
## map's plus the names and words its file's `foliage` section adds.
static func foliage_words(id: String, key: String) -> Array:
	var own: Variant = region_section(id, "foliage").get(key)
	return own if own is Array else FOLIAGE_DEFAULTS[key]

## The words naming `id`'s signature materials (its file's `props.keep_words`,
## lower case), whose chroma the grade must not grey (LookFoliage.keep_chroma);
## empty for most regions.
static func keep_words(id: String) -> Array:
	var words: Variant = region_section(id, "props").get("keep_words")
	return words if words is Array else []

## The words naming `id`'s decorative ground patches (its file's
## `ground.keep_patches`, lower case, contained in the patch material's
## name): an inlay drawn in its own colour (LookGround.painted_for) rather
## than taken for a yard by its tint; empty for most regions.
static func keep_patches(id: String) -> Array:
	var words: Variant = region_section(id, "ground").get("keep_patches")
	return words if words is Array else []

## The words naming `id`'s opaque kit paving among its walk decks (its file's
## `ground.kit_paving`, lower case, contained in the deck's node name), which
## the look feathers and paints as pale paving (LookGround.paint_kit_paving);
## empty for most regions.
static func kit_paving(id: String) -> Array:
	var words: Variant = region_section(id, "ground").get("kit_paving")
	return words if words is Array else []

## The words naming `id`'s landmarks that keep a hole round the player when
## they fade, never vanishing whole (its file's `props.hole_words`, lower
## case, contained in the occluding mesh's node name; LookFade.mode_of);
## empty for most regions.
static func hole_words(id: String) -> Array:
	var words: Variant = region_section(id, "props").get("hole_words")
	return words if words is Array else []

## The value a water shader at `shader_path` is decoded to in Forward+ and
## Mobile on `id`'s map (its file's `water.decode_albedo`); 0 when it is not
## listed.
static func water_decode_value(id: String, shader_path: String) -> float:
	var table: Variant = region_section(id, "water").get("decode_albedo")
	return float((table as Dictionary).get(shader_path, 0.0)) if table is Dictionary else 0.0

## What is wrong with `id`'s file, one line each (nothing for a good file or
## none): what `region` warned about when it read it.
static func region_problems(id: String) -> PackedStringArray:
	var problems := PackedStringArray()
	var path := region_path(id)
	if id.is_empty() or not FileAccess.file_exists(path):
		return problems
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is not Dictionary:
		problems.append("%s is not a JSON object" % path)
		return problems
	typed_region(parsed as Dictionary, id, problems)
	return problems

static func _load_region(id: String) -> Dictionary:
	var data := {}
	var path := region_path(id)
	var problems := PackedStringArray()
	var parsed: Variant = null
	if not id.is_empty() and FileAccess.file_exists(path):
		parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is not Dictionary:
			problems.append("%s is not a JSON object; the defaults are used" % path)
			parsed = null
	var trial := _region_trial(id)
	if not trial.is_empty():
		var merged: Dictionary = (parsed as Dictionary).duplicate(true) if parsed is Dictionary else {"id": id}
		for section: Variant in trial:
			var entries: Variant = merged.get(section)
			var laid: Dictionary = (entries as Dictionary).duplicate(true) if entries is Dictionary else {}
			if trial[section] is Dictionary:
				laid.merge(trial[section] as Dictionary, true)
			merged[section] = laid
		parsed = merged
	if parsed is Dictionary:
		data = typed_region(parsed as Dictionary, id, problems)
	for problem: String in problems:
		push_warning("look region %s: %s" % [id, problem])
	data.make_read_only()
	return data

## The trial trims ELORIA_LOOK_REGION_TRIAL lays over `id`'s file ({} without
## the variable, for an id it does not name, or when its file does not parse).
## Read once; called under the regions' lock.
static var _trial_regions: Variant = null

static func _region_trial(id: String) -> Dictionary:
	if _trial_regions == null:
		_trial_regions = {}
		var trial_path := OS.get_environment(REGION_TRIAL_VARIABLE)
		if not trial_path.is_empty():
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(trial_path)) \
				if FileAccess.file_exists(trial_path) else null
			if parsed is Dictionary:
				_trial_regions = parsed
				print("look_profile: trial trims from %s for %s" % [trial_path, (parsed as Dictionary).keys()])
			else:
				push_warning("look_profile: %s names no readable JSON object: %s"
					% [REGION_TRIAL_VARIABLE, trial_path])
	var entries: Variant = (_trial_regions as Dictionary).get(id)
	return entries if entries is Dictionary else {}

## A parsed region file as the code reads it: colours made Colors, numbers
## floats (JSON gives every number as a float anyway, and an int never
## compares equal to one inside an Array), foliage lists merged with
## FOLIAGE_DEFAULTS. Unknown sections and keys and values of the wrong kind
## are left out and listed in `problems`.
static func typed_region(raw: Dictionary, id: String, problems: PackedStringArray) -> Dictionary:
	var data := {}
	for section_key: Variant in raw:
		var section := str(section_key)
		var content: Variant = raw[section_key]
		if section in REGION_META_KEYS:
			if section == "id" and str(content) != id:
				problems.append("its id \"%s\" is not its file's name" % str(content))
			data[section] = content
			continue
		if not REGION_SECTIONS.has(section):
			problems.append("unknown section \"%s\"" % section)
			continue
		if content is not Dictionary:
			problems.append("section \"%s\" is not an object" % section)
			continue
		var entries := {}
		for entry_key: Variant in content:
			var key := str(entry_key)
			var bare := _bare_key(key)
			var where := "%s.%s" % [section, key]
			if bare not in REGION_SECTIONS[section]:
				problems.append("unknown key \"%s\"" % where)
				continue
			if bare != key and bare in REGION_TABLE_KEYS:
				problems.append("\"%s\" is a table and takes no renderer suffix" % where)
				continue
			var value: Variant = _typed_value(section, bare, (content as Dictionary)[entry_key])
			if value == null:
				problems.append("\"%s\" is not a %s" % [where, _expected(section, bare)])
				continue
			entries[key] = value
		entries.make_read_only()
		data[section] = entries
	return data

## `key` without a renderer suffix.
static func _bare_key(key: String) -> String:
	for suffix: String in ["_forward", "_compat"]:
		if key.ends_with(suffix):
			return key.trim_suffix(suffix)
	return key

static func _expected(section: String, bare: String) -> String:
	if bare == "group":
		return "grade group (the id of the region file that holds its trims)"
	if bare in REGION_COLOUR_KEYS:
		return "colour ([r, g, b] or \"#rrggbb\")"
	if bare == "layers" or bare == "decode_albedo":
		return "table of numbers"
	if bare == "class_textures":
		return "table of %s to class texture names" % [CLASS_TEXTURE_SLOTS]
	if bare in ["paint_textures", "paint_bare_textures"]:
		return "list of one to %d class texture names" % PAINT_SET_MAX
	if section == "foliage" or bare in ["keep_words", "keep_patches", "hole_words", "kit_paving"]:
		return "list of strings"
	return "number"

## `value` as `section.bare` holds it, or null when it is the wrong kind.
static func _typed_value(section: String, bare: String, value: Variant) -> Variant:
	if bare == "group":
		return value if value is String and not (value as String).is_empty() else null
	if bare in REGION_COLOUR_KEYS:
		if value is String and Color.html_is_valid(value as String):
			return Color.html(value as String)
		if value is Array and (value as Array).size() in [3, 4]:
			var parts := value as Array
			for part: Variant in parts:
				if part is not float and part is not int:
					return null
			return Color(float(parts[0]), float(parts[1]), float(parts[2]),
				float(parts[3]) if parts.size() == 4 else 1.0)
		return null
	if bare == "class_textures":
		if value is not Dictionary:
			return null
		var slots := {}
		for slot: Variant in value:
			var texture_name: Variant = (value as Dictionary)[slot]
			if str(slot) not in CLASS_TEXTURE_SLOTS or texture_name is not String \
					or not CLASS_TEXTURES.has(texture_name):
				return null
			slots[str(slot)] = texture_name
		slots.make_read_only()
		return slots
	if bare == "layers" or bare == "decode_albedo":
		if value is not Dictionary:
			return null
		var table := {}
		for word: Variant in value:
			var weight: Variant = (value as Dictionary)[word]
			if weight is not float and weight is not int:
				return null
			table[str(word)] = float(weight)
		table.make_read_only()
		return table
	if bare in ["paint_textures", "paint_bare_textures"]:
		if value is not Array or (value as Array).is_empty() or (value as Array).size() > PAINT_SET_MAX:
			return null
		var names: Array = []
		for texture_name: Variant in value:
			if texture_name is not String or not CLASS_TEXTURES.has(texture_name):
				return null
			names.append(texture_name)
		names.make_read_only()
		return names
	if bare in ["keep_words", "keep_patches", "hole_words", "kit_paving"]:
		if value is not Array:
			return null
		var words: Array = []
		for word: Variant in value:
			if word is not String:
				return null
			words.append((word as String).to_lower())
		words.make_read_only()
		return words
	if section == "foliage":
		if value is not Array:
			return null
		var merged: Array = (FOLIAGE_DEFAULTS[bare] as Array).duplicate()
		for word: Variant in value:
			if word is not String:
				return null
			if word not in merged:
				merged.append(word)
		merged.make_read_only()
		return merged
	if value is float or value is int:
		return float(value)
	return null

static func _warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)
