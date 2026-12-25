class_name RLHeadLibrary
extends RefCounted
## Finds and reads the RL head's assets, once while any RL head is drawn.
##
## The files ship the way develop ships its native actors
## (tools/package_client.py, actor_shipping):
## * The head, hair and beard GLBs (assets/actors/native/rl_heads/) are a
##   loose-only actor folder: never imported (the local .gdignore AGENTS.md
##   prepares for every loose actor folder keeps them out of a checkout's
##   import, as for races/ and hair/), shipped beside the executable, and read
##   through GlbSceneCache from the globalized path, which GLTFDocument parses
##   raw in a checkout and an export alike. Their only LODs are the authored
##   `_lod<k>` levels.
## * The maps (assets/actors/native/rl_head_textures/) are load()ed through
##   ResourceLoader, from the PCK in an export: each PNG's import settings are
##   committed beside it (VRAM-compressed with mipmaps, BPTC for the
##   channel-packed masks, features2 limited to 1024 px), so a checkout draws
##   what a package ships. manifest.json is packed as a plain file.
## The pieces of a head or a beard, and the shared ShaderMaterials every actor
## draws them with, are cached here; a hairstyle is instanced per actor because
## each actor's hair has a skeleton of its own for its springs.
##
## The asset contract (see RLHeadRig) is read leniently: a missing hairstyle,
## beard or texture is logged once and drawn without, never an error.
##
## Every RLHeadRig is a user from its creation to its deletion (`acquire` /
## `release`). When the last one goes - every Human switched down from High,
## or the last one left the scene - `release_unused` drops the cached pieces,
## textures, materials and parsed documents, GlbSceneCache's scenes of the RL
## files, the body cuts, the headwear refits and the baked identities, as
## develop's own High portrait releases its caches with its last user. Each
## RL file is also held by the rigs drawing from it (`hold_file` /
## `drop_file`): one that no rig draws, a prewarmed one never drawn among
## them, is let go on its own after the same retention time, while other RL
## heads are drawn (a parsed hairstyle holds about 40 MB of video memory).

const REST_COORDS := preload("res://src/actors/mesh_rest_coordinates.gd")
const NECK_NORMALS := preload("res://src/actors/rl_head/rl_head_neck_normals.gd")
const ROOT := "res://assets/actors/native/rl_heads/"
const HAIR_DIR := ROOT + "hair/"
const BEARD_DIR := ROOT + "beards/"
const TEXTURE_DIR := "res://assets/actors/native/rl_head_textures/"
const MANIFEST_PATH := TEXTURE_DIR + "manifest.json"
const GLB_MESH_EXTRAS := preload("res://src/actors/glb_mesh_extras.gd")
const IDENTITY_BAKE := preload("res://src/actors/rl_head/rl_head_identity_bake.gd")
const HAIR_MODULE_LOOKUP := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")
const SHADERS := {
	"rl_skin": preload("res://src/actors/rl_head/rl_skin.gdshader"),
	"rl_eye": preload("res://src/actors/rl_head/rl_eye.gdshader"),
	"rl_lash": preload("res://src/actors/rl_head/rl_lash.gdshader"),
	"rl_brow": preload("res://src/actors/rl_head/rl_brow.gdshader"),
	"rl_hair": preload("res://src/actors/rl_head/rl_hair.gdshader"),
	"rl_cornea": preload("res://src/actors/rl_head/rl_cornea.gdshader"),
	"rl_mouth": preload("res://src/actors/rl_head/rl_mouth.gdshader"),
	"rl_hidden": preload("res://src/actors/rl_head/rl_hidden.gdshader"),
}
## Canonical material role -> the shader that draws it.
const MATERIAL_SHADERS := {
	"rl_skin": "rl_skin", "rl_mouth": "rl_mouth", "rl_eye": "rl_eye",
	"rl_lash": "rl_lash", "rl_brow": "rl_brow", "rl_hair_clump": "rl_hair",
	"rl_hair_card": "rl_hair", "rl_beard": "rl_hair", "rl_cornea": "rl_cornea",
}
## Explicit clump roles with independent concrete names, extras and textures.
const MATERIAL_ROLES := {
	"rl_hair_clump_backing": "rl_hair_clump",
	"rl_hair_clump_crest": "rl_hair_clump",
	"rl_hair_clump_crest_lod1": "rl_hair_clump",
	"rl_hair_clump_crest_lod2": "rl_hair_clump",
}
## Drawn with the actor's own body material, not one of ours: the clipped
## lower part of the body triangles the cut removes, carrying the body's UVs
## (glTF material extras `useBodyMaterial`). See RLHeadRig.set_body_material.
const BODY_PATCH_MATERIAL := "rl_bodypatch"
## The brow cards stay off while brows are painted (features B).
const DRAW_BROW_CARDS := false
## How much of the lash cards' coverage is kept, by quality (LOW, MEDIUM, HIGH).
const LASH_OPACITY: Array[float] = [0.6, 0.65, 0.7]
## The cornea is drawn from this quality up; below it the shell is skipped.
const CORNEA_QUALITY := ActorRenderQuality.Quality.HIGH
## The MPFB eye layout keeps the cornea shell in this corner of the texture;
## the opaque eye shader discards it and paints the cornea's gloss itself.
const CORNEA_UV_MIN := Vector2(0.875, 0.875)
## Half the angle an iris subtends on the eyeball, about 29 degrees for a
## human eye (11.7 mm across a 24 mm ball).
const IRIS_HALF_ANGLE := 29.0
const LOD_SUFFIX := "_lod"
## `legacy:<style>` hair is the game's own fitted hairstyle on the luminous
## body, drawn through the skinned-hair path (RLHeadRig._build_legacy_hair).
## The RL cranium sits at least 1.5 mm inside the shipped skull, so they fit.
const LEGACY_PREFIX := "legacy:"
const LEGACY_HAIR_DIR := "res://assets/actors/native/hair/fitted/"
const LEGACY_HAIR_STYLES: Array[String] = ["parted", "long", "buns", "buzzed", "bob",
	"ponytail", "braid", "topknot", "mohawk"]

static var _documents: Dictionary = {}
static var _heads: Dictionary = {}
static var _beards: Dictionary = {}
static var _hair_info: Dictionary = {}
static var _textures: Dictionary = {}
static var _materials: Dictionary = {}
static var _manifest: Variant = null
static var _warned: Dictionary = {}
static var _users := 0
## How long the caches outlive their last RL head (see release). A quality
## switch down and back up, or a session's next Human, within it costs no
## reading or parsing; released after it, as develop's High portrait releases
## its own with its last user.
const RETAIN_SECONDS := 120.0
## RETAIN_SECONDS, lowered by tests (0 releases at once).
static var retain_seconds := RETAIN_SECONDS
## Bumped by every acquire, release and clear: a pending timed release only
## acts if nothing happened since it was scheduled.
static var _release_generation := 0
## Global GLB path -> {"holder", "task"}: prewarm parses still on a worker.
static var _warming: Dictionary = {}
## Global GLB paths waiting for their prewarm parse.
static var _warm_queue: PackedStringArray = PackedStringArray()
## Global GLB paths a prewarm published to GlbSceneCache (let go with the rest).
static var _warmed: Dictionary = {}
static var _warm_polling := false
## A pipeline prewarm is wanted (see _warm_pipelines); `_pipeline_paths` are
## the files it instances, chosen on a worker (`_surveying`) and held by it.
static var _pipelines_wanted := false
static var _pipelines_done := false
static var _pipeline_paths: PackedStringArray = PackedStringArray()
## {"task", "holder"} while _survey reads the RL files' glTF JSON on a worker.
static var _surveying: Dictionary = {}
## The out-of-sight node holding one instance of the RL surfaces, while it is up.
static var _pipeline_holder: Node3D = null
## Frames the pipeline holder stays in the scene.
const PIPELINE_WARM_FRAMES := 30
## Map files a prewarm queued (the head maps of the heads it was given); the
## per-frame poll loads one a frame.
static var _texture_queue: PackedStringArray = PackedStringArray()
## Global GLB paths requested for an actor waiting to draw them (`request`):
## parsed before any prewarm's, in the order asked.
static var _requested: Dictionary = {}
## [{"keys": PackedStringArray, "callback": Callable}]: called once their files are in.
static var _waiters: Array = []
## Global GLB path -> how many rigs (and a pending pipeline prewarm) hold it.
static var _file_users: Dictionary = {}
## Global GLB path -> {mesh instance id: true}: the meshes rigs drew from it.
static var _file_meshes: Dictionary = {}
## Global GLB path -> bumped by every hold and drop: a pending timed release
## of the file only acts if nothing happened to it since it was scheduled.
static var _file_generation: Dictionary = {}
## Whether Humans' missing RL files are parsed on a worker while they draw the
## classic head (`defers_loading`): -1 when Main registered its context (the
## game), 0 never, 1 always (tests).
static var deferred_loading := -1
## Main supplies a live presentation gate. The callable captures only a WeakRef
## and a method name, so neither the library nor its poll keeps Main alive.
## Standalone labs/tests that register no context retain ordinary prewarming.
static var _render_warm_owner: WeakRef
static var _render_warm_gate: Callable

static func set_render_warm_context(owner: Object, method: StringName) -> void:
	if owner == null:
		return
	if _render_warm_owner == null or _render_warm_owner.get_ref() != owner:
		cancel_warm()
	var reference: WeakRef = weakref(owner)
	_render_warm_owner = reference
	_render_warm_gate = func() -> bool:
		var live: Object = reference.get_ref()
		return is_instance_valid(live) and live.has_method(method) and bool(live.call(method))

static func clear_render_warm_context(owner: Object) -> void:
	if _render_warm_owner == null or _render_warm_owner.get_ref() != owner:
		return
	cancel_warm()
	_render_warm_owner = null
	_render_warm_gate = Callable()

static func render_warm_allowed() -> bool:
	return _render_warm_owner == null or (_render_warm_owner.get_ref() != null \
		and _render_warm_gate.is_valid() and bool(_render_warm_gate.call()))

## Only already-submitted pipeline work holds a loading curtain. Queued parses,
## textures and a pipeline request that has not started can defer until login or
## a future loading screen, without extending every arrival indefinitely.
static func render_warm_active() -> bool:
	return is_instance_valid(_pipeline_holder)

static func render_warm_snapshot() -> Dictionary:
	return {"context_registered": _render_warm_owner != null, "allowed": render_warm_allowed(),
		"textures_pending": _texture_queue.size(), "pipeline_pending": _pipelines_wanted,
		"pipeline_active": render_warm_active(), "pipeline_done": _pipelines_done,
		"pipeline_frames": int(_pipeline_holder.get_meta(&"frames", 0)) if render_warm_active() else 0}

## The per-actor values (rl_head_instance.gdshaderinc) each RL shader reads, by
## shader: what a per-face material copy of it carries (see face_material).
const SHADER_VALUES := {
	"rl_skin": ["skin_color", "lip_tint", "brow_color", "hair_color", "eye_color", "freckles", "liner", "stubble",
		"hairline", "brow_style", "brow_thickness", "liner_wing", "eye_style_paint", "lid_closure"],
	"rl_eye": ["eye_color", "eye_look", "eye_style_paint"],
	"rl_lash": ["hair_color"],
	"rl_brow": ["brow_color"],
	"rl_hair": ["hair_color", "hair_detail", "eye_color", "skin_color", "eye_look", "lid_closure"],
	"rl_cornea": [],
	"rl_mouth": ["lid_closure"],
}
const INSTANCE_INCLUDE := "#include \"res://src/actors/rl_head/rl_head_instance.gdshaderinc\""
static var _soft_root_shaders: Dictionary = {}
const MATERIAL_VALUES_DEFINE := "#define RL_MATERIAL_VALUES\n"
## -1 unread, 0 instance uniforms, 1 material values (see material_values).
static var _values_switch := -1
## Shared shader -> its RL_MATERIAL_VALUES compile.
static var _value_shaders: Dictionary = {}
## Shared material id + values -> WeakRef of its per-face copy.
static var _face_materials: Dictionary = {}


## Drops every cached piece, texture and material, for a reload in the lab
## and at the end of a session (ReplicatedActor3D.clear_wardrobe_texture_cache).
static func clear() -> void:
	_release_generation += 1
	release_unused()
	_warned.clear()


## One more RL head drawn (RLHeadRig.attach).
static func acquire() -> void:
	_users += 1
	_release_generation += 1


## One RL head fewer (an RLHeadRig deleted). When the last one goes the caches
## stay for RETAIN_SECONDS (retain_seconds) and are released then if no RL
## head took them again meanwhile: a quality switch back up to High, the next
## creation preview or the next Human to arrive reuses the parsed heads, hair,
## beards, maps and materials instead of reading them again.
static func release() -> void:
	_users = maxi(0, _users - 1)
	if _users > 0:
		return
	_release_generation += 1
	var tree := Engine.get_main_loop() as SceneTree
	if retain_seconds <= 0.0 or tree == null:
		release_unused()
		return
	var generation := _release_generation
	tree.create_timer(retain_seconds, true, false, true).timeout.connect(func() -> void:
		if generation == _release_generation and _users == 0:
			release_unused())


## Whether caches no RL head uses are being kept for RETAIN_SECONDS.
static func retaining() -> bool:
	return _users == 0 and is_loaded()


## Starts the timed release (see release) when no RL head uses the caches, for
## caches filled by `prewarm` that no head took (the quality left High).
static func release_if_unused() -> void:
	if _users == 0 and is_loaded():
		_users = 1
		release()


## Parses RL GLBs on the WorkerThreadPool ahead of their use, each file its
## own task, each published to GlbSceneCache on the main thread once its task
## has finished (a per-frame poll, and every `head`, `beard` and `hair_info`
## lookup). With `paths` (the local player's character, the creation
## preview's choices: ReplicatedActor3D.prewarm_rl_head_files and
## prewarm_rl_head_choices) those files, and the maps of the heads among
## them; with none, only what the renderer's pipelines need (see
## _warm_pipelines): never every RL file, whose 46 GLBs at High held 1.9 GB
## of video memory from the login screen on. A prewarmed file no rig draws is
## let go after the retention time (`drop_file`). Main gates speculative
## texture/pipeline publication to login or a drawn loading screen; CPU
## parsing still runs while playing. The main thread never waits for a task
## (GlbSceneCache "Threads": a parse can need the main thread): a file it
## needs before its task has finished is parsed there as before, and the
## task's copy is dropped when it arrives. The RL files name no texture by
## URI, so a worker parse reads no texture back. Called with no paths when the
## graphics quality is or becomes High (ReplicatedActor3D.prewarm_rl_heads). A
## client closing waits for the running parse (cancel_warm, then `warming`
## until false): a process that quits while a worker parses can hang.
static func prewarm(paths: PackedStringArray = PackedStringArray()) -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id() or not prewarm_enabled():
		return
	if not GlbSceneCache.GltfQuantization.ensure_registered():
		return
	var started := false
	if paths.is_empty():
		if not _pipelines_compiled_ahead():
			# Nothing to prepare: these compile at first draw.
			_pipelines_done = true
		elif _pipeline_holder == null and not _pipelines_done and not _pipelines_wanted:
			_pipelines_wanted = true
			started = true
			# A survey a cancelled prewarm left running is taken up instead: its
			# task is still waited for by the poll, never dropped.
			if _surveying.is_empty():
				var listed := warm_paths()
				var holder := {}
				_surveying = {"holder": holder, "task": WorkerThreadPool.add_task(func() -> void:
					holder["survey"] = _survey(listed), false, "RL head pipeline survey")}
	else:
		for path: String in paths:
			started = _queue_warm(ProjectSettings.globalize_path(path)) or started
		started = _queue_textures(paths) or started
	_start_next_warm()
	if started:
		_start_warm_polling()


static func _start_warm_polling() -> void:
	if _warm_polling:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		_warm_polling = true
		tree.process_frame.connect(_poll_warm)


## Queues a speculative parse of `key` (behind the files actors wait for);
## false when it is parsed, parsing, queued or not on disk.
static func _queue_warm(key: String) -> bool:
	if _warming.has(key) or _warm_queue.has(key) or not FileAccess.file_exists(key) \
			or GlbSceneCache.missing(PackedStringArray([key])).is_empty():
		return false
	_warm_queue.append(key)
	return true


## Whether every RL file in `paths` can be drawn without a parse: in
## GlbSceneCache, or failed or missing (drawn without, as before). Otherwise
## the rest are parsed on the worker, ahead of every prewarm's files, and
## `callback` is called on the main thread (deferred) once none of them is
## parsing or queued any more; a later request with the same callback replaces
## its files. Never parses here. True as well where no worker parse can be
## started, so the caller parses as it always did.
static func request(paths: PackedStringArray, callback: Callable) -> bool:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return true
	collect_warm()
	var keys := PackedStringArray()
	for path: String in paths:
		var key := ProjectSettings.globalize_path(path)
		if not path.is_empty() and FileAccess.file_exists(key) \
				and not GlbSceneCache.missing(PackedStringArray([key])).is_empty():
			keys.append(key)
	if keys.is_empty() or not GlbSceneCache.GltfQuantization.ensure_registered():
		return true
	for key: String in keys:
		if _warming.has(key) or _requested.has(key):
			continue
		var queued := _warm_queue.find(key)
		if queued >= 0:
			_warm_queue.remove_at(queued)
		var at := 0
		while at < _warm_queue.size() and _requested.has(_warm_queue[at]):
			at += 1
		_warm_queue.insert(at, key)
		_requested[key] = true
	var waiting := false
	for waiter: Dictionary in _waiters:
		if waiter["callback"] == callback:
			waiter["keys"] = keys
			waiting = true
	if not waiting:
		_waiters.append({"keys": keys, "callback": callback})
	_start_next_warm()
	_start_warm_polling()
	return false


## Calls back (deferred) the waiters none of whose files is parsing or queued
## any more. Their files no rig took up by then go after the retention time,
## as any published file nothing holds.
static func _notify_waiters() -> void:
	var delivered := PackedStringArray()
	for waiter: Dictionary in _waiters.duplicate():
		var pending := false
		for key: String in waiter["keys"] as PackedStringArray:
			pending = pending or _warming.has(key) or _warm_queue.has(key)
		if pending:
			continue
		_waiters.erase(waiter)
		delivered.append_array(waiter["keys"] as PackedStringArray)
		var callback: Callable = waiter["callback"]
		if callback.is_valid():
			callback.call_deferred()
	if not delivered.is_empty():
		_release_untaken.call_deferred(delivered)


static func _release_untaken(keys: PackedStringArray) -> void:
	for key: String in keys:
		if not _file_users.has(key) and not _awaited(key) and _warmed.has(key):
			_release_file_later(key)


## Whether a Human whose RL files are not parsed yet draws the classic head
## while they are parsed on a worker (ReplicatedActor3D._rl_head_files_ready)
## instead of parsing them on the main thread: in the game (Main registered
## its context, in a window) with prewarming on, unless `deferred_loading` says
## otherwise. Standalone labs, tools and tests build at once, as before; so does
## a headless Main (tests), which draws nothing and never waits for a worker
## parse at quit (a process that quits while one runs can hang: prewarm).
static func defers_loading() -> bool:
	if deferred_loading >= 0:
		return deferred_loading == 1
	return prewarm_enabled() and DisplayServer.get_name() != "headless" \
		and _render_warm_owner != null and _render_warm_owner.get_ref() != null


## Starts the next queued parse when none is running: one worker parse at a
## time, beside whatever the main thread parses (several GLTFDocument parses
## on workers at once crashed the headless renderer).
static func _start_next_warm() -> void:
	while _warming.is_empty() and not _warm_queue.is_empty():
		var key := _warm_queue[0]
		_warm_queue.remove_at(0)
		_requested.erase(key)
		if GlbSceneCache.missing(PackedStringArray([key])).is_empty():
			continue
		# The task writes only its own holder, read here once it has finished.
		var holder := {}
		_warming[key] = {"holder": holder, "task": WorkerThreadPool.add_task(func() -> void:
			holder["scenes"] = GlbSceneCache.prepare(PackedStringArray([key])), false, "RL head GLB parse")}


## Whether prewarm works ahead (RL_HEAD_PREWARM=0 turns it off, for A/B checks).
static func prewarm_enabled() -> bool:
	return OS.get_environment("RL_HEAD_PREWARM").strip_edges() != "0"


## Every RL GLB a High Human can draw: both heads, every hairstyle and beard.
static func warm_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	for sex: String in RLHeadAppearance.SEXES:
		paths.append(head_path(sex))
	for style: String in hair_styles():
		paths.append(hair_path(style))
	for style: String in _glb_names(BEARD_DIR):
		paths.append(beard_path(style))
	return paths


## The RL GLBs `face` draws: its head module (not for `hair_only`), hairstyle
## and beard (stubble is painted). Admission can request potential paths before
## browser archives are extracted; rendering retains the on-disk default.
static func face_paths(face: RLHeadAppearance, hair_only: bool = false,
		available_only: bool = true) -> PackedStringArray:
	var paths := PackedStringArray()
	if face == null:
		return paths
	if not hair_only:
		paths.append(head_path(face.sex))
	if face.hair != RLHeadAppearance.NONE and not face.hair.begins_with(LEGACY_PREFIX):
		paths.append(hair_path(face.hair, face.sex))
	if not hair_only and face.beard != RLHeadAppearance.NONE and face.beard != RLHeadAppearance.STUBBLE:
		paths.append(beard_path(face.beard))
	var found := PackedStringArray()
	for path: String in paths:
		if not path.is_empty() and (not available_only or glb_exists(path)):
			found.append(path)
	return found


## Every RL GLB a Human of `sex` can choose: its head, the hairstyles it can
## wear and, for a male, the beards (the creation preview's choices).
static func choice_paths(sex: String) -> PackedStringArray:
	var paths := PackedStringArray([head_path(sex)])
	for style: String in hair_styles(sex):
		paths.append(hair_path(style))
	if sex == "male":
		for style: String in _glb_names(BEARD_DIR):
			paths.append(beard_path(style))
	return paths


## Publishes every finished prewarm parse (main thread only). A file the main
## thread parsed meanwhile keeps its own copy; one whose parse failed is
## marked failed, as a failed main-thread parse is. A published file no rig
## holds goes after the retention time unless one takes it (drop_file).
static func collect_warm() -> void:
	if (_warming.is_empty() and _warm_queue.is_empty()) or OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	var finished := false
	for key: Variant in _warming.keys():
		var entry: Dictionary = _warming[key]
		if not WorkerThreadPool.is_task_completed(int(entry["task"])):
			continue
		WorkerThreadPool.wait_for_task_completion(int(entry["task"]))
		_warming.erase(key)
		finished = true
		var scenes: Dictionary = (entry["holder"] as Dictionary).get("scenes", {})
		if not scenes.is_empty():
			GlbSceneCache.install_prepared(scenes)
			_warmed[str(key)] = true
			if not _file_users.has(key) and not _awaited(str(key)):
				_release_file_later(str(key))
		if not GlbSceneCache.missing(PackedStringArray([str(key)])).is_empty():
			# Failed, or its result could not be published: drawn without, as
			# after a failed main-thread parse, rather than asked for again.
			GlbSceneCache._failed[str(key)] = true
	_start_next_warm()
	if finished:
		_notify_waiters()


## Whether a waiter (request) asked for the file `key`.
static func _awaited(key: String) -> bool:
	for waiter: Dictionary in _waiters:
		if (waiter["keys"] as PackedStringArray).has(key):
			return true
	return false


## Stops the queued prewarm work (the client closing): the parse already
## running finishes on its worker and is published when it arrives; `warming`
## stays true until then, and while the pipeline survey runs. Never waits here.
static func cancel_warm() -> void:
	_warm_queue.clear()
	_requested.clear()
	_waiters.clear()
	_texture_queue.clear()
	_pipelines_wanted = false
	if is_instance_valid(_pipeline_holder):
		_pipeline_holder.queue_free()
	_pipeline_holder = null
	_drop_pipeline_files()


## Whether a prewarm is still at work: parses, the pipeline survey, queued
## maps, the pipeline warm-up.
static func warming() -> bool:
	return not _warming.is_empty() or not _warm_queue.is_empty() or not _texture_queue.is_empty() or _pipelines_wanted \
		or _pipeline_holder != null or not _surveying.is_empty()


## Forward+ compiles a surface's render pipelines when the surface first enters
## a scene, on worker threads, and the first frame that draws it waits for
## them (2.8 s for the first RL head in a fresh session, against 0.1 s for
## develop's classic head: 49 surface pipelines). A pipeline is the shader
## (its RL_* variant included) and the surface's vertex format, whatever the
## material's maps and values: so a pipeline prewarm parses only the few RL
## files that hold, between them, every combination of the two the RL files
## draw at High (chosen from their glTF JSON on a worker: _survey,
## _choose_pipeline_files), and once they are in, one instance of each such
## file - skinned as the game draws it, each surface given the shared shader
## the game gives it at High in a material without maps - stays out of sight
## for PIPELINE_WARM_FRAMES, so a permitted login/loading context can prepare
## them before use. The files then go after the retention time unless a rig
## draws them. Pending work defers while playing or editing; it never starts a
## bulk render there. The Compatibility renderer compiles at first draw
## instead and skips this. RL_HEAD_PIPELINE_PREWARM=0 skips only this stage
## for diagnostic comparisons.
static func _warm_pipelines() -> void:
	if not render_warm_allowed():
		return
	_pipelines_wanted = false
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or not _pipelines_compiled_ahead():
		_pipelines_done = true
		_drop_pipeline_files()
		return
	var holder := Node3D.new()
	holder.name = "RLHeadPipelineWarmup"
	# Far below the world, in no camera's sight.
	holder.position = Vector3(0.0, -10000.0, 0.0)
	var quality := ActorRenderQuality.Quality.HIGH
	var warm_materials := {}
	for path: String in _pipeline_paths:
		var key := ProjectSettings.globalize_path(path)
		# Parsed files only: never a parse here.
		var instance := GlbSceneCache.instantiate(key) \
			if GlbSceneCache.missing(PackedStringArray([key])).is_empty() else null
		if instance == null:
			continue
		var sex_style := _file_sex_style(path)
		for node: Node in instance.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := node as MeshInstance3D
			if mesh_node.mesh == null:
				continue
			for surface: int in mesh_node.mesh.get_surface_count():
				var imported := mesh_node.mesh.surface_get_material(surface)
				var shader := material_shader(imported.resource_name if imported != null else "",
					str(sex_style[0]), str(sex_style[1]), quality)
				if shader == null:
					continue
				if not warm_materials.has(shader):
					var warm := ShaderMaterial.new()
					warm.shader = shader
					warm_materials[shader] = warm
				mesh_node.set_surface_override_material(surface, warm_materials[shader])
		holder.add_child(instance)
	tree.root.add_child(holder)
	_pipeline_holder = holder


## Whether this renderer compiles a surface's pipelines when it enters the
## scene (not Compatibility, which compiles at first draw) and the warm-up is
## not switched off.
static func _pipelines_compiled_ahead() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility" \
		and OS.get_environment("RL_HEAD_PIPELINE_PREWARM") != "0"


## [sex, style] an RL file is drawn with: a head's sex and no style; a beard's
## or hairstyle's file name and a body that wears it (nothing else of the
## materials depends on the sex).
static func _file_sex_style(path: String) -> Array:
	var name := path.get_file().get_basename()
	if path.begins_with(BEARD_DIR):
		return ["male", name]
	if path.begins_with(HAIR_DIR):
		return ["female" if HAIR_MODULE_LOOKUP.file_name(name, "female") == name else "male", name]
	return [name.trim_prefix("rl_head_"), ""]


## On a worker: for each RL file in `paths`, its size and the distinct
## surfaces its glTF JSON declares, as [material name, material extras, vertex
## format: the attributes with their component types, the primitive mode and
## whether it has morph targets]. Reads only the JSON chunks; touches no
## Object.
static func _survey(paths: PackedStringArray) -> Dictionary:
	var result := {}
	for path: String in paths:
		var key := ProjectSettings.globalize_path(path)
		var document: Variant = GLB_MESH_EXTRAS._read_glb_json(key) if FileAccess.file_exists(key) else null
		if document is not Dictionary:
			continue
		var materials: Array = (document as Dictionary).get("materials", []) as Array
		var accessors: Array = (document as Dictionary).get("accessors", []) as Array
		var surfaces := {}
		for mesh: Variant in (document as Dictionary).get("meshes", []) as Array:
			if mesh is not Dictionary:
				continue
			for primitive: Variant in (mesh as Dictionary).get("primitives", []) as Array:
				if primitive is not Dictionary:
					continue
				var material := {}
				var index := int((primitive as Dictionary).get("material", -1))
				if index >= 0 and index < materials.size() and materials[index] is Dictionary:
					material = materials[index]
				var attributes := PackedStringArray()
				var declared: Dictionary = (primitive as Dictionary).get("attributes", {}) as Dictionary
				for attribute: Variant in declared:
					var accessor := int(declared[attribute])
					var detail: Dictionary = accessors[accessor] as Dictionary \
						if accessor >= 0 and accessor < accessors.size() and accessors[accessor] is Dictionary else {}
					attributes.append("%s:%s:%s:%s" % [attribute, detail.get("componentType", ""),
						detail.get("normalized", false), detail.get("type", "")])
				attributes.sort()
				var name := str(material.get("name", ""))
				var extras: Variant = material.get("extras", {})
				var format := "%s|%s|%s" % [",".join(attributes), (primitive as Dictionary).get("mode", 4),
					(primitive as Dictionary).has("targets")]
				surfaces[name + "|" + format] = [name, extras if extras is Dictionary else {}, format]
		var file := FileAccess.open(key, FileAccess.READ)
		result[path] = {"size": file.get_length() if file != null else 0, "surfaces": surfaces.values()}
	return result


## The RL files a pipeline prewarm instances: for every pair of shader (as
## material_shader gives it at High, from the surveyed extras) and vertex
## format an RL surface is drawn with, the smallest file that has one.
static func _choose_pipeline_files(survey: Dictionary) -> PackedStringArray:
	var files: Array = survey.keys()
	files.sort_custom(func(a: String, b: String) -> bool:
		var size_a := int((survey[a] as Dictionary).get("size", 0))
		var size_b := int((survey[b] as Dictionary).get("size", 0))
		return size_a < size_b or (size_a == size_b and a < b))
	var covered := {}
	var chosen := PackedStringArray()
	for path: String in files:
		var sex_style := _file_sex_style(path)
		var adds := false
		for surface: Array in (survey[path] as Dictionary)["surfaces"] as Array:
			var shader := _material_shader_with(str(surface[0]), str(sex_style[0]), str(sex_style[1]),
				ActorRenderQuality.Quality.HIGH, surface[1] as Dictionary)
			if shader == null:
				continue
			var signature := "%d|%s" % [shader.get_instance_id(), surface[2]]
			if not covered.has(signature):
				covered[signature] = true
				adds = true
		if adds:
			chosen.append(path)
	return chosen


## Holds the pipeline prewarm's files, and queues their parses, until it has
## run (or was cancelled).
static func _hold_pipeline_files(paths: PackedStringArray) -> void:
	_drop_pipeline_files()
	_pipeline_paths = paths
	for path: String in _pipeline_paths:
		hold_file(path)
		_queue_warm(ProjectSettings.globalize_path(path))


static func _drop_pipeline_files() -> void:
	var paths := _pipeline_paths
	_pipeline_paths = PackedStringArray()
	for path: String in paths:
		drop_file(path)


## Whether none of the pipeline prewarm's files is parsing or queued any more.
static func _pipeline_files_in() -> bool:
	for path: String in _pipeline_paths:
		var key := ProjectSettings.globalize_path(path)
		if _warming.has(key) or _warm_queue.has(key):
			return false
	return true


## Queues the maps of the head modules among `paths` (head_<sex>_*.png under
## TEXTURE_DIR; an export lists them by their .import files) not loaded yet;
## true when any was queued. The maps are loaded on the main thread, one a
## frame (`_poll_warm`): a texture load needs the main thread, so waiting for
## one on ResourceLoader's threads from here can hang.
static func _queue_textures(paths: PackedStringArray) -> bool:
	var prefixes := PackedStringArray()
	for sex: String in RLHeadAppearance.SEXES:
		var head_key := ProjectSettings.globalize_path(head_path(sex))
		for path: String in paths:
			if ProjectSettings.globalize_path(path) == head_key:
				prefixes.append("head_%s_" % sex)
				break
	if prefixes.is_empty() or not DirAccess.dir_exists_absolute(TEXTURE_DIR):
		return false
	var queued := false
	for listed: String in DirAccess.get_files_at(TEXTURE_DIR):
		var file := listed.trim_suffix(".import").trim_suffix(".remap")
		if file.get_extension().to_lower() != "png" or _texture_queue.has(file) \
				or _textures.has(TEXTURE_DIR + file) or not ResourceLoader.exists(TEXTURE_DIR + file):
			continue
		for prefix: String in prefixes:
			if file.begins_with(prefix):
				_texture_queue.append(file)
				queued = true
				break
	return queued


static func _poll_warm() -> void:
	collect_warm()
	if not _surveying.is_empty() and WorkerThreadPool.is_task_completed(int(_surveying["task"])):
		WorkerThreadPool.wait_for_task_completion(int(_surveying["task"]))
		var survey: Dictionary = (_surveying["holder"] as Dictionary).get("survey", {})
		_surveying = {}
		# A cancelled or released prewarm wants no files any more.
		if _pipelines_wanted:
			_hold_pipeline_files(_choose_pipeline_files(survey))
			_start_next_warm()
	if _render_warm_owner != null and _render_warm_owner.get_ref() == null:
		# An owner that disappeared without its normal exit hook must never
		# leave a late root-level render holder behind.
		cancel_warm()
		_render_warm_owner = null
		_render_warm_gate = Callable()
	# Submitted pipelines finish their settle frames even if the live context
	# closes meanwhile. Waiting only for this active phase cannot join a worker.
	if render_warm_active():
		var frames := int(_pipeline_holder.get_meta(&"frames", 0)) + 1
		_pipeline_holder.set_meta(&"frames", frames)
		if frames >= PIPELINE_WARM_FRAMES:
			_pipeline_holder.queue_free()
			_pipeline_holder = null
			_pipelines_done = true
			_drop_pipeline_files()
		return
	if not _texture_queue.is_empty() and render_warm_allowed():
		texture(_texture_queue[0])
		_texture_queue.remove_at(0)
		return
	if _pipelines_wanted and _surveying.is_empty() and _texture_queue.is_empty() and _pipeline_files_in() \
			and render_warm_allowed():
		_warm_pipelines()
	if render_warm_active():
		return
	if _warming.is_empty() and _surveying.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		if not _warm_queue.is_empty() or not _texture_queue.is_empty() or _pipelines_wanted:
			return
		if tree != null and tree.process_frame.is_connected(_poll_warm):
			tree.process_frame.disconnect(_poll_warm)
		_warm_polling = false


## One more rig (or the pending pipeline prewarm) draws from the RL file at
## `path`; `meshes` are the ones it draws, whose identity bake sources go with
## the file. A timed release of the file pending is called off.
static func hold_file(path: String, meshes: Array = []) -> void:
	var key := ProjectSettings.globalize_path(path)
	_file_users[key] = int(_file_users.get(key, 0)) + 1
	_file_generation[key] = int(_file_generation.get(key, 0)) + 1
	if not meshes.is_empty():
		var ids: Dictionary = _file_meshes.get(key, {})
		for mesh: Variant in meshes:
			if mesh is Mesh:
				ids[(mesh as Mesh).get_instance_id()] = true
		_file_meshes[key] = ids


## One fewer: with none left the file goes after the retention time
## (retain_seconds; at once at 0) unless something holds it again meanwhile.
static func drop_file(path: String) -> void:
	var key := ProjectSettings.globalize_path(path)
	if not _file_users.has(key):
		return
	var users := int(_file_users[key]) - 1
	if users > 0:
		_file_users[key] = users
		return
	_file_users.erase(key)
	_release_file_later(key)


## How many hold the RL file at `path` (hold_file).
static func file_users(path: String) -> int:
	return int(_file_users.get(ProjectSettings.globalize_path(path), 0))


static func _release_file_later(key: String) -> void:
	var generation := int(_file_generation.get(key, 0)) + 1
	_file_generation[key] = generation
	var tree := Engine.get_main_loop() as SceneTree
	if retain_seconds <= 0.0 or tree == null:
		_release_file(key)
		return
	tree.create_timer(retain_seconds, true, false, true).timeout.connect(func() -> void:
		if int(_file_generation.get(key, 0)) == generation and not _file_users.has(key):
			_release_file(key))


## Lets go of one RL file nothing holds: its GlbSceneCache scene, the head or
## beard pieces and hairstyle details read from it, its document, and the
## identity bake's sources and idle bakes of its meshes. Its maps and shared
## materials stay with the rest of the caches (release_unused).
static func _release_file(key: String) -> void:
	if _file_users.has(key) or _warming.has(key):
		return
	var path := ProjectSettings.localize_path(key)
	var meshes: Array = []
	for id: Variant in _file_meshes.get(key, {}) as Dictionary:
		var mesh := instance_from_id(int(id)) as Mesh
		if mesh != null:
			meshes.append(mesh)
	var name := path.get_file().get_basename()
	for sex: Variant in _heads.keys():
		var info: Dictionary = _heads[sex]
		if str(info.get("path", "")) != path:
			continue
		for level: Variant in info.get("lods", []) as Array:
			for piece: Dictionary in level as Array:
				meshes.append(piece["mesh"])
		_heads.erase(sex)
	if path.begins_with(BEARD_DIR) and _beards.has(name):
		for level: Variant in _beards[name] as Array:
			for piece: Dictionary in level as Array:
				meshes.append(piece["mesh"])
		_beards.erase(name)
	if path.begins_with(HAIR_DIR):
		_hair_info.erase(name)
	_documents.erase(path)
	_warmed.erase(key)
	_file_meshes.erase(key)
	IDENTITY_BAKE.forget_sources(meshes)
	for mesh: Variant in meshes:
		RLHeadRig.forget_mesh(mesh as Mesh)
	_forget_scene(path)


## How many RL heads hold the caches.
static func users() -> int:
	return _users


## Whether anything is cached (heads, beards, textures, materials, prewarmed files and maps).
static func is_loaded() -> bool:
	return not (_heads.is_empty() and _beards.is_empty() and _textures.is_empty()
		and _materials.is_empty() and _hair_info.is_empty() and _warmed.is_empty()
		and _texture_queue.is_empty())


## Drops every shared RL resource; the next RL head loads them again.
static func release_unused() -> void:
	var paths: Array = _documents.keys()
	for info: Variant in _heads.values():
		if info is Dictionary and (info as Dictionary).has("path"):
			paths.append(str((info as Dictionary)["path"]))
	for style: Variant in _beards.keys():
		paths.append(beard_path(str(style)))
	for style: Variant in _hair_info.keys():
		paths.append(hair_path(str(style)))
	for key: Variant in _warmed.keys():
		paths.append(ProjectSettings.localize_path(str(key)))
	_warmed.clear()
	for path: Variant in paths:
		_forget_scene(str(path))
	_documents.clear()
	_heads.clear()
	_beards.clear()
	_hair_info.clear()
	if is_instance_valid(_pipeline_holder):
		_pipeline_holder.queue_free()
	_pipeline_holder = null
	_pipelines_wanted = false
	_pipelines_done = false
	_pipeline_paths = PackedStringArray()
	_textures.clear()
	_texture_queue.clear()
	# Only the parses actors wait for (request) stay queued.
	var waited := PackedStringArray()
	for key: String in _warm_queue:
		if _requested.has(key):
			waited.append(key)
	_warm_queue = waited
	_file_users.clear()
	_file_meshes.clear()
	_file_generation.clear()
	_materials.clear()
	_soft_root_shaders.clear()
	_face_materials.clear()
	_manifest = null
	RLHeadBodyCut.clear()
	RLHeadwearFit.clear_caches()
	IDENTITY_BAKE.clear()
	RLHeadRig.clear_caches()


## GlbSceneCache keeps each scene it loaded for the session; an RL file it no
## longer needs to hold is let go here (its other entries are untouched).
static func _forget_scene(path: String) -> void:
	if not path.begins_with(ROOT):
		return
	var key := ProjectSettings.globalize_path(path)
	for cache: Dictionary in [GlbSceneCache._scenes, GlbSceneCache._direct_raw_scenes,
			GlbSceneCache._failed, GlbSceneCache._prepared_entries, GlbSceneCache._geometry_entries]:
		cache.erase(key)


## Logs `message` the first time `key` is seen this session: a warning, or a
## plain line for something the contract allows to be absent (`notice`).
static func warn_once(key: String, message: String, notice: bool = false) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	if notice:
		print("RL heads: " + message)
	else:
		push_warning("RL heads: " + message)


static func head_path(sex: String) -> String:
	return ROOT + "rl_head_%s.glb" % sex


## Filename-only calls retain their original meaning. A semantic name with
## `sex` selects that body's fit; an incompatible registered name returns "".
static func hair_path(style: String, sex: String = "") -> String:
	var file_name := HAIR_MODULE_LOOKUP.file_name(style, sex)
	return HAIR_DIR + file_name + ".glb" if not file_name.is_empty() else ""


## A shipped fitted hairstyle for the luminous body of `sex` (`legacy:<style>`).
static func legacy_hair_path(sex: String, style: String) -> String:
	return LEGACY_HAIR_DIR + "luminous_%s_%s_%s.glb" % [sex, style, sex]


## The shipped fitted hairstyles there are for `sex`, as `legacy:<style>` names.
static func legacy_hair_styles(sex: String) -> PackedStringArray:
	var names := PackedStringArray()
	for style: String in LEGACY_HAIR_STYLES:
		if FileAccess.file_exists(legacy_hair_path(sex, style)):
			names.append(LEGACY_PREFIX + style)
	return names


static func beard_path(style: String) -> String:
	return BEARD_DIR + style + ".glb"


## Known hairstyles, by file name without extension. With `sex`, omit fits
## this body cannot wear. Browser metadata includes files awaiting extraction.
static func hair_styles(sex: String = "") -> PackedStringArray:
	var names := _glb_names(HAIR_DIR)
	if sex.is_empty():
		return names
	var eligible := PackedStringArray()
	for style: String in names:
		if not HAIR_MODULE_LOOKUP.file_name(style, sex).is_empty():
			eligible.append(style)
	return eligible


## Known beards, plus `stubble`, which the skin shader paints.
static func beard_styles() -> PackedStringArray:
	var names := _glb_names(BEARD_DIR)
	if not names.has(RLHeadAppearance.STUBBLE):
		names.append(RLHeadAppearance.STUBBLE)
	return names


## Native loose folders are listed at their globalized path beside the export.
## Browser selectors also retain names of catalogued but unextracted files.
static func _glb_names(folder: String) -> PackedStringArray:
	var names := PackedStringArray()
	var on_disk := ProjectSettings.globalize_path(folder)
	if DirAccess.dir_exists_absolute(on_disk):
		for file: String in DirAccess.get_files_at(on_disk):
			if file.get_extension().to_lower() == "glb":
				names.append(file.get_basename())
	if OS.has_feature("web"):
		for name: String in _glb_names_from_sources(folder, WebPrototype.source_paths(folder)):
			if not names.has(name): names.append(name)
	names.sort()
	return names

## Metadata enumerates choices without opening or parsing any GLB. Only direct
## children belong to this folder's selector; nested paths are different groups.
static func _glb_names_from_sources(folder: String, sources: PackedStringArray) -> PackedStringArray:
	var names := PackedStringArray()
	for source: String in sources:
		if not source.begins_with(folder): continue
		var file := source.trim_prefix(folder)
		if file.contains("/") or file.get_extension().to_lower() != "glb": continue
		var name := file.get_basename()
		if not names.has(name): names.append(name)
	names.sort()
	return names


## Whether a loose GLB is on disk (beside the executable in an export), where
## GlbSceneCache and the readers here open it.
static func glb_exists(path: String) -> bool:
	return FileAccess.file_exists(ProjectSettings.globalize_path(path))


## The parsed glTF JSON of a GLB (only the JSON chunk is read), or {}.
static func glb_document(path: String) -> Dictionary:
	if not _documents.has(path):
		var parsed: Variant = GLB_MESH_EXTRAS._read_glb_json(ProjectSettings.globalize_path(path)) \
			if glb_exists(path) else null
		_documents[path] = parsed if parsed is Dictionary else {}
	return _documents[path] as Dictionary


## A material's glTF extras in a GLB, by material name, or {}.
static func material_extras(path: String, material_name: String) -> Dictionary:
	for material: Variant in glb_document(path).get("materials", []) as Array:
		if material is Dictionary and str((material as Dictionary).get("name", "")) == material_name:
			var extras: Variant = (material as Dictionary).get("extras", {})
			return extras as Dictionary if extras is Dictionary else {}
	return {}


## `asset.extras.<key>` of a GLB, or {}.
static func asset_extras(path: String, key: String) -> Dictionary:
	var asset: Variant = glb_document(path).get("asset", {})
	if asset is not Dictionary:
		return {}
	var extras: Variant = (asset as Dictionary).get("extras", {})
	if extras is not Dictionary:
		return {}
	var value: Variant = (extras as Dictionary).get(key, {})
	return value as Dictionary if value is Dictionary else {}


## Everything the rig needs from one sex's head module, or {} when the file is
## missing. `lods` holds one Array of pieces per LOD level, level 0 first.
static func head(sex: String) -> Dictionary:
	if _heads.has(sex):
		return _heads[sex] as Dictionary
	collect_warm()
	var path := head_path(sex)
	var info := {}
	var lods := _skinned_lods(path, "rl_head") if glb_exists(path) else []
	if lods.is_empty():
		warn_once("head:" + sex, "no head module at " + path)
	else:
		var extras := asset_extras(path, "rlHead")
		var names := PackedStringArray()
		var controls: Array = extras.get("controls", []) as Array
		for control_value: Variant in controls:
			if control_value is Dictionary:
				names.append(str((control_value as Dictionary).get("name", "")))
		var expressions := PackedStringArray()
		for name: Variant in extras.get("expressions", []) as Array:
			var shape := str(name)
			expressions.append(shape if shape.begins_with("ex_") else "ex_" + shape)
		var primary := (lods[0] as Array)[0].mesh as Mesh
		if "ex_wry" not in expressions and primary.get_blend_shape_count() > 0 \
				and primary.get_blend_shape_name(primary.get_blend_shape_count() - 1) == &"ex_wry":
			expressions.append("ex_wry")
		# Corrective shapes (`ex_<expression>__<control>_<p|n>`): `shape` drawn at
		# the weight of `expression` times the amount of `control` on the side
		# `sign` names (RLFaceExpression). Being `ex_` shapes, an identity bake
		# keeps them live with the expressions.
		var correctives: Array = []
		for corrective: Variant in extras.get("correctives", []) as Array:
			if corrective is Dictionary and str((corrective as Dictionary).get("shape", "")).begins_with("ex_"):
				correctives.append(corrective)
		info = {"path": path, "sex": sex, "extras": extras, "controls": controls,
			"control_names": names, "expressions": expressions, "correctives": correctives, "lods": lods,
			"body_cut": extras.get("bodyCut", {}) as Dictionary,
			"eye": _eye_layout(lods[0] as Array)}
		if sex == "male":
			info["neck_normals"] = ((lods[0] as Array)[0] as Dictionary).get("neck_normals", [])
	_heads[sex] = info
	return info


## A beard's pieces by LOD, or [] when there is no such file.
static func beard(style: String) -> Array:
	if not _beards.has(style):
		collect_warm()
		var path := beard_path(style)
		var lods: Array = []
		if glb_exists(path):
			lods = _skinned_lods(path, "beard")
		_beards[style] = lods
	return _beards[style] as Array


## The hairstyle's `rlHair` extras, or {} for a missing file (logged once).
## Semantic names use `sex`; the cache is keyed by the resolved filename.
static func hair_info(style: String, sex: String = "") -> Dictionary:
	style = HAIR_MODULE_LOOKUP.file_name(style, sex)
	if style.is_empty():
		return {}
	if not _hair_info.has(style):
		collect_warm()
		var path := hair_path(style)
		var info := {}
		if glb_exists(path):
			info = {"path": path, "extras": asset_extras(path, "rlHair")}
		else:
			warn_once("hair:" + style, "hairstyle %s missing, drawing the head bald" % style, true)
		_hair_info[style] = info
	return _hair_info[style] as Dictionary


## A fresh instance of a hairstyle's scene, its own skeleton included.
static func instantiate_hair(style: String, sex: String = "") -> Node3D:
	var info := hair_info(style, sex)
	if info.is_empty():
		return null
	return GlbSceneCache.instantiate(str(info["path"]))


## The LOD level a mesh node's name states: `<base>_lod<k>` is k, anything
## else is 0.
static func lod_level(node_name: String) -> int:
	var at := node_name.rfind(LOD_SUFFIX)
	if at < 0:
		return 0
	var digits := node_name.substr(at + LOD_SUFFIX.length())
	return int(digits) if digits.is_valid_int() else 0


## Full and short beards have a constant keep level. Give it the distance
## from the sideburns towards the chin in bind space. The existing hair
## shader can then tuck the sides under a hood using hair_detail alone.
## Use the upper half of the alpha range so the uncovered setting (0.5)
## keeps every strand. Detail at or below 0.5 also leaves lighting intact.
const BEARD_EDGE_SCALE := 3.0

static func beard_detail(style: String, edge: float) -> float:
	return 0.5 - edge * BEARD_EDGE_SCALE if style in ["full_beard", "short_beard"] else 0.5


static func _beard_edge_mesh(source: ArrayMesh) -> ArrayMesh:
	var surfaces: Array = source.get("_surfaces")
	for i: int in surfaces.size():
		var surface: Dictionary = surfaces[i].duplicate()
		var format: int = surface["format"]
		if not (format & Mesh.ARRAY_FORMAT_COLOR):
			continue
		var points: PackedVector3Array = source.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		var stride := RenderingServer.mesh_surface_get_format_attribute_stride(format, points.size())
		var alpha := RenderingServer.mesh_surface_get_format_offset(format, points.size(), Mesh.ARRAY_COLOR) + 3
		var attributes: PackedByteArray = surface["attribute_data"]
		for point: Vector3 in points:
			var reach := 0.060 + point.z - absf(point.x) * 0.72 - maxf(0.0, 1.55 - point.y) * 0.23
			attributes[alpha] = clampi(roundi(255.0 * (0.5 + reach * BEARD_EDGE_SCALE)), 128, 255)
			alpha += stride
		surface["attribute_data"] = attributes
		surfaces[i] = surface
	var result := REST_COORDS.copy_layout(source)
	result.set("_surfaces", surfaces)
	return result


## Derive an asymmetric smile from the imported smile once per shared
## head. The same falloff across the philtrum follows every mouth surface.
## Let Godot pack the extra target. Append it without re-encoding the
## source vertices, normals, joint weights, LODs or authored morphs.
static func _with_wry_smile(source: ArrayMesh) -> ArrayMesh:
	var smile := -1
	for i: int in source.get_blend_shape_count():
		match str(source.get_blend_shape_name(i)):
			"ex_smile":
				smile = i
			"ex_wry":
				return source
	if smile < 0 or source.blend_shape_mode != Mesh.BLEND_SHAPE_MODE_NORMALIZED:
		return source
	var surfaces: Array = source.get("_surfaces")
	for i: int in surfaces.size():
		var surface: Dictionary = surfaces[i].duplicate()
		# Decode just the one target we are going to edit. Decoding the
		# complete array here expands every identity and corrective, too.
		var shapes: PackedByteArray = surface.blend_shapes
		if shapes.size() % source.get_blend_shape_count() != 0:
			return source
		var stride := shapes.size() / source.get_blend_shape_count()
		var smile_bytes := shapes.slice(smile * stride, (smile + 1) * stride)
		if smile_bytes == surface.vertex_data:
			# The eyes, lashes, teeth and neck don't move for the smile.
			# Keep the prepared neck normals exactly as they are, too.
			shapes.append_array(smile_bytes)
			surface.blend_shapes = shapes
			surfaces[i] = surface
			continue
		var one: Dictionary = surface.duplicate()
		one.blend_shapes = smile_bytes
		var sample := ArrayMesh.new()
		sample.blend_shape_mode = source.blend_shape_mode
		sample.add_blend_shape(&"ex_smile")
		sample.set("_surfaces", [one])
		var base := source.surface_get_arrays(i)
		var target: Array = sample.surface_get_blend_shape_arrays(0)[0]
		var rest: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
		var positions: PackedVector3Array = target[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = target[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = target[Mesh.ARRAY_TANGENT]
		var rest_normals: PackedVector3Array = base[Mesh.ARRAY_NORMAL]
		var rest_tangents: PackedFloat32Array = base[Mesh.ARRAY_TANGENT]
		if normals.size() != rest.size() or rest_normals.size() != rest.size() \
				or rest_tangents.size() != rest.size() * 4 or tangents.size() != rest_tangents.size():
			return source
		for j in rest.size():
			if rest[j].x >= .022:
				continue
			var w := .045 + .955 * smoothstep(-.022, .022, rest[j].x)
			positions[j] = rest[j].lerp(positions[j], w)
			normals[j] = rest_normals[j].lerp(normals[j], w).normalized()
			for axis in 3:
				var k := j * 4 + axis
				tangents[k] = lerpf(rest_tangents[k], tangents[k], w)
		target[Mesh.ARRAY_VERTEX] = positions
		target[Mesh.ARRAY_NORMAL] = normals
		target[Mesh.ARRAY_TANGENT] = tangents
		var part := ArrayMesh.new()
		part.add_blend_shape(&"ex_wry")
		part.add_surface_from_arrays(source.surface_get_primitive_type(i), base, [target], {},
			REST_COORDS.surface_flags(surface.format))
		var addition: PackedByteArray = part.get("_surfaces")[0].blend_shapes
		if addition.size() != stride:
			return source
		shapes.append_array(addition)
		surface.blend_shapes = shapes
		surfaces[i] = surface
	var result := REST_COORDS.copy_layout(source)
	result.add_blend_shape(&"ex_wry")
	result.set("_surfaces", surfaces)
	return result


## A narrow return on the outer edge of the male socket has normals
## pointing nearly backwards into the head. On a turn this made a deep,
## vertical black line running down the cheek. A tangent-space adjustment
## changes just the light on that ridge, leaving the eyelid, its silhouette
## and every expression intact. Two floats, once per shared head LOD.
static func _socket_normals(arrays: Array) -> PackedByteArray:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var result := PackedByteArray()
	result.resize(points.size() * 8)
	for i: int in points.size():
		var p := points[i]
		if p.y < 1.629 or p.y > 1.658 or p.z < .049 or p.z > .067:
			continue
		var x := absf(p.x)
		var n := normals[i]
		if x < .042 or x > .056 or n.x * signf(p.x) < .68:
			continue
		var arc := Vector2((x - .048) / .008, (p.y - 1.644) / .017).length()
		var weight := (1.0 - smoothstep(.76, 1.0, arc)) * (1.0 - smoothstep(.25, .65, n.z))
		if weight <= 0.0:
			continue
		var toward := Vector3(.59 * signf(p.x), -.085, .805).normalized()
		var target := n.slerp(toward, .975 * weight)
		var tangent := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
		var bitangent := n.cross(tangent) * tangents[4 * i + 3]
		result.encode_float(i * 8, target.dot(tangent))
		result.encode_float(i * 8 + 4, target.dot(bitangent))
	return result


## The skinned mesh pieces of a head or beard GLB, grouped by LOD level. Each
## piece keeps its mesh, the names of its skin joints and their inverse binds.
## The binds are glTF's own, in model space (the mesh node sits at the scene
## root), so they rebind onto any rig whose skeleton is the body's model
## space - the body's own does - with an identity node transform; the
## Skeleton3D Godot builds for the three-joint chain sits at spine_02 and its
## node transform is deliberately not carried over.
static func _skinned_lods(path: String, base_name: String) -> Array:
	var imported := GlbSceneCache.instantiate(path)
	if imported == null:
		return []
	var by_level: Dictionary = {}
	for node_value: Node in imported.find_children("*", "MeshInstance3D", true, false):
		var source := node_value as MeshInstance3D
		if source.mesh == null:
			continue
		var bones := PackedStringArray()
		var binds: Array[Transform3D] = []
		var skeleton := source.get_node_or_null(source.skeleton) as Skeleton3D
		if source.skin != null:
			for bind: int in source.skin.get_bind_count():
				var bone_name := String(source.skin.get_bind_name(bind))
				if bone_name.is_empty() and skeleton != null and source.skin.get_bind_bone(bind) >= 0:
					bone_name = skeleton.get_bone_name(source.skin.get_bind_bone(bind))
				bones.append(bone_name)
				binds.append(source.skin.get_bind_pose(bind))
		var level := lod_level(str(source.name))
		# The female body's shared face shader clips its repaired shirt opening.
		# Its copied body patch needs the same unskinned coordinates, before any
		# identity bake; the existing head cache owns this one derived mesh.
		var mesh := source.mesh
		var neck_normals: Array = []
		# The rest point travels with the UVs, even after identity baking,
		# facial animation and skinning. Derive it once per shared LOD.
		if base_name == "rl_head":
			var adjust := _socket_normals if path.get_file() == "rl_head_male.glb" else Callable()
			mesh = REST_COORDS.for_material(mesh, "rl_skin", adjust)
		if base_name == "rl_head" and path.get_file() == "rl_head_female.glb":
			mesh = REST_COORDS.for_material(mesh, BODY_PATCH_MATERIAL)
		# The edge of a hood stays at the same place on the beard as the
		# head turns. Only styles that reach the cheeks need this channel.
		if base_name == "beard" and path.get_file() in ["full_beard.glb", "short_beard.glb"]:
			mesh = _beard_edge_mesh(mesh as ArrayMesh)
		if not by_level.has(level):
			by_level[level] = []
		(by_level[level] as Array).append({"name": str(source.name), "mesh": mesh,
			"bones": bones, "binds": binds, "level": level,
			"head_bind": bones.find("Head"), "neck_normals":neck_normals})
	imported.free()
	var levels: Array = by_level.keys()
	levels.sort()
	var lods: Array = []
	for level: Variant in levels:
		lods.append(by_level[level])
	if base_name == "rl_head" and path.get_file() == "rl_head_male.glb":
		NECK_NORMALS.prepare_lods(lods,"res://assets/actors/native/races/luminous_male.glb")
	# Neck preparation checks the exact 75-target source layout first.
	# The beard and lips must follow the same corner on a half-smile.
	for group: Array in lods:
		for piece: Dictionary in group:
			piece.mesh = _with_wry_smile(piece.mesh as ArrayMesh)
	if lods.is_empty():
		warn_once("pieces:" + path, "%s has no %s meshes" % [path, base_name])
	return lods


## Where each eye's iris sits in the eye texture, read off the eye surface
## itself so the procedural fallback and the `look` offset follow whatever
## layout the head uses. For each side, the front of the eyeball (its
## vertex furthest forward, the cornea shell excluded) is the iris centre;
## a least-squares fit of UV against the direction from the eyeball's centre
## gives the 2x2 map from a look angle (radians, x right and y up) to a UV
## shift; and that map at IRIS_HALF_ANGLE is the iris radius.
static func _eye_layout(pieces: Array) -> Dictionary:
	for piece: Dictionary in pieces:
		var mesh := piece["mesh"] as Mesh
		for surface: int in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface)
			if material == null or material.resource_name != "rl_eye":
				continue
			var arrays := mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var layout := {}
			for side: float in [1.0, -1.0]:
				var fit := _fit_eye(points, uvs, side)
				if not fit.is_empty():
					layout["right" if side > 0.0 else "left"] = fit
			return layout
	return {}


static func _fit_eye(points: PackedVector3Array, uvs: PackedVector2Array, side: float) -> Dictionary:
	var centre := Vector3.ZERO
	var count := 0
	var front := -1
	for index: int in points.size():
		if points[index].x * side <= 0.0 or (uvs[index].x > CORNEA_UV_MIN.x and uvs[index].y > CORNEA_UV_MIN.y):
			continue
		centre += points[index]
		count += 1
		if front < 0 or points[index].z > points[front].z:
			front = index
	if count < 8:
		return {}
	centre /= count
	var axis := (points[front] - centre).normalized()
	var right := Vector3.UP.cross(axis).normalized()
	if right.dot(Vector3.RIGHT) < 0.0:
		right = -right
	var up := axis.cross(right).normalized()
	if up.dot(Vector3.UP) < 0.0:
		up = -up
	var origin := uvs[front]
	# Normal equations for uv - origin = J * (a, b) over the front cap.
	var saa := 0.0
	var sab := 0.0
	var sbb := 0.0
	var sau := Vector2.ZERO
	var sbu := Vector2.ZERO
	for index: int in points.size():
		if points[index].x * side <= 0.0 or (uvs[index].x > CORNEA_UV_MIN.x and uvs[index].y > CORNEA_UV_MIN.y):
			continue
		var direction := (points[index] - centre).normalized()
		if direction.dot(axis) < cos(deg_to_rad(40.0)):
			continue
		var a := atan2(direction.dot(right), direction.dot(axis))
		var b := atan2(direction.dot(up), direction.dot(axis))
		var delta := uvs[index] - origin
		saa += a * a
		sab += a * b
		sbb += b * b
		sau += delta * a
		sbu += delta * b
	var determinant := saa * sbb - sab * sab
	if absf(determinant) < 1e-9:
		return {}
	var column_a := (sau * sbb - sbu * sab) / determinant
	var column_b := (sbu * saa - sau * sab) / determinant
	var radius := deg_to_rad(IRIS_HALF_ANGLE) * (column_a.length() + column_b.length()) * 0.5
	return {"uv": origin, "look_x": column_a, "look_y": column_b, "iris_radius": radius}


# ---------------------------------------------------------------- textures

static func _read_manifest() -> Dictionary:
	if _manifest == null:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH)) \
			if FileAccess.file_exists(MANIFEST_PATH) else null
		_manifest = parsed if parsed is Dictionary else {}
	return _manifest as Dictionary


## A value from rl_head_textures/manifest.json, tolerant of its exact shape: the first
## of `keys` (most specific first) found at the top level or under `materials`
## whose entry has `slot`. A per-quality entry ({"high": ..., "low": ...,
## "default": ...}) resolves for `quality`.
static func manifest_value(keys: Array[String], slot: String, quality: int) -> Variant:
	var manifest := _read_manifest()
	var sections: Array[Dictionary] = [manifest]
	if manifest.get("materials") is Dictionary:
		sections.push_front(manifest["materials"] as Dictionary)
	for key: String in keys:
		for section: Dictionary in sections:
			var entry: Variant = section.get(key)
			# `"eye": "eye.png"`: a single file for the key's albedo.
			if entry is String and slot == "albedo":
				return entry
			if entry is not Dictionary or not (entry as Dictionary).has(slot):
				continue
			var value: Variant = (entry as Dictionary)[slot]
			if value is Dictionary:
				var by_quality := value as Dictionary
				var quality_name: String = ActorRenderQuality.quality_name(quality)
				return by_quality.get(quality_name, by_quality.get("default", null))
			return value
	return null


## A map under rl_head_textures/, or null when the file is absent (logged
## once). The maps are imported with the settings committed beside them
## (VRAM-compressed, mipmapped, features2 at 1024 px) and used as imported, in
## a checkout and from a package's PCK alike.
static func texture(file: String) -> Texture2D:
	if file.is_empty():
		return null
	var path := file if file.begins_with("res://") else TEXTURE_DIR + file
	if not _textures.has(path):
		var loaded: Texture2D = null
		if ResourceLoader.exists(path):
			loaded = _with_mipmaps(load(path) as Texture2D, _size_cap(path))
		elif FileAccess.file_exists(path):
			# Not imported yet (a file the lead just dropped in): read it raw so
			# the lab shows it before the next editor import.
			var image := Image.load_from_file(ProjectSettings.globalize_path(path))
			if image != null and not image.is_empty():
				loaded = _with_mipmaps(ImageTexture.create_from_image(image), _size_cap(path))
		if loaded == null:
			warn_once("texture:" + path, "texture %s not there yet, drawing without it" % path, true)
		_textures[path] = loaded
	return _textures[path] as Texture2D


## Head textures are minified hard at gameplay distance. A block-compressed
## import is what the committed import settings make (VRAM-compressed with
## its mip chain; tools/package_client.py and the tests hold every map to
## that) and is used as it is, never read back from the GPU. Anything else -
## a raw file not imported yet, or an import that lost its committed settings
## - gets a mip chain built here, once per texture, first scaled down to its
## map's MAP_SIZE_CAPS size. It stays uncompressed: client code never calls an
## Image compressor (export templates have no BC encoder; compression belongs
## to the committed imports and the package tool, test_build_vram_textures.py).
static func _with_mipmaps(source: Texture2D, max_size: int = 0) -> Texture2D:
	if source == null:
		return null
	if source is CompressedTexture2D:
		if _block_compressed(source.get_format()):
			return source
		warn_once("mips:" + source.resource_path, "%s is imported without VRAM compression; "
			% source.resource_path + "building its mip chain at runtime (commit its import settings)")
	var image := source.get_image()
	if image == null or image.is_empty() or image.has_mipmaps():
		return source
	if image.is_compressed() and image.decompress() != OK:
		return source
	if max_size > 0 and maxi(image.get_width(), image.get_height()) > max_size:
		var scale := float(max_size) / float(maxi(image.get_width(), image.get_height()))
		image.resize(maxi(1, roundi(image.get_width() * scale)), maxi(1, roundi(image.get_height() * scale)),
			Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The largest size a mask keeps when it is mipmapped here, by map (the file
## name's suffix); the committed imports set the same `process/size_limit`.
## features2 holds only soft masks (stubble, blush, scalp and the face/neck
## split): at 1024 px close renders match 2048 px within 11/255 on 0.03% of the
## pixels (perf gate 2026-10-28, .local/rl-high/evidence/texcap-*), and each
## sex saves 4.2 MB of video memory. The feature and brow maps stay at 2048 px:
## at 1024 the brow strokes and freckles visibly soften.
const MAP_SIZE_CAPS := {"features2": 1024}


## Whether `format` is a GPU block format (S3TC, RGTC, BPTC, ETC, ASTC): what a
## VRAM-compressed import gives.
static func _block_compressed(format: int) -> bool:
	return format >= Image.FORMAT_DXT1 and format <= Image.FORMAT_ASTC_8x8_HDR


static func _size_cap(path: String) -> int:
	var file := path.get_file().get_basename()
	for map: String in MAP_SIZE_CAPS:
		if file.ends_with("_" + map):
			return int(MAP_SIZE_CAPS[map])
	return 0


## The texture for one material slot: the manifest's choice, else `fallback`.
static func slot_texture(keys: Array[String], slot: String, fallback: String, quality: int,
		optional_fallback: bool = false) -> Texture2D:
	var named: Variant = manifest_value(keys, slot, quality)
	if named is String:
		return texture(str(named))
	if optional_fallback and not fallback.is_empty():
		var path := fallback if fallback.begins_with("res://") else TEXTURE_DIR + fallback
		if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
			return null
	return texture(fallback)


# ---------------------------------------------------------------- materials

## The shared ShaderMaterial for an imported material name, or null for a name
## the contract does not know (that surface keeps its imported material).
## Shared by every actor with the same head, style and quality: per-actor
## colours and amounts are instance uniforms (RLHeadRig.apply_appearance), or,
## where material_values, material uniforms on per-face copies of it
## (face_material); its shader is then the RL_MATERIAL_VALUES compile too, so
## no RL surface ever declares an instance uniform, not even for the moment
## between a mesh node's creation and its face's values.
static func material_role(material_name: String) -> String:
	return str(MATERIAL_ROLES.get(material_name, material_name))


static func material(material_name: String, sex: String, style: String, quality: int) -> ShaderMaterial:
	var role := material_role(material_name)
	var kind := str(MATERIAL_SHADERS.get(role, ""))
	if kind.is_empty():
		return null
	if role in ["rl_hair_clump", "rl_hair_card"]:
		style = HAIR_MODULE_LOOKUP.file_name(style, sex)
		if style.is_empty():
			return null
	var key := "%s|%s|%s|%d" % [material_name, sex, style, quality]
	if _materials.has(key):
		return _materials[key] as ShaderMaterial
	var result := ShaderMaterial.new()
	result.shader = _material_shader(material_name, role, kind, style, quality)
	result.resource_name = material_name
	match role:
		"rl_skin":
			_configure_skin(result, material_name, sex, quality)
		"rl_eye":
			_configure_eye(result, sex, quality)
		"rl_lash", "rl_brow":
			var short := material_name.trim_prefix("rl_")
			var keys: Array[String] = [material_name + "_" + sex, material_name, short]
			var file := short + ".png"
			_set_texture(result, "strand_texture", "has_texture",
				slot_texture(keys, "albedo", file, quality))
			if material_name == "rl_lash":
				result.set_shader_parameter("opacity", LASH_OPACITY[quality])
		"rl_hair_clump", "rl_hair_card", "rl_beard":
			var keys: Array[String] = [material_name + "_" + style, style, material_name]
			# The asset names its texture in the material's glTF extras
			# (`texture`); without that, by convention.
			var asset := beard_path(style) if role == "rl_beard" else hair_path(style)
			var extras := material_extras(asset, material_name)
			var feathered_beard := role == "rl_beard" and bool(extras.get("featheredRoots", false))
			var soft_clump := role == "rl_hair_clump" and bool(extras.get("softRootCoverage", false))
			var file := str(extras.get("texture", ""))
			if file.is_empty():
				file = "beard.png" if role == "rl_beard" else "hair_%s.png" % style
			_set_texture(result, "strand_texture", "has_texture",
				slot_texture(keys, "albedo", file, quality))
			result.set_shader_parameter("card", role != "rl_hair_clump")
			result.set_shader_parameter("forehead_z", 0.0876 if sex == "female" else 0.0795)
			result.set_shader_parameter("scalp_channels", style == "cornrows_low_knot")
			result.set_shader_parameter("swept_quiff", style in ["rear_braid_female", "rear_braid_male"])
			result.set_shader_parameter("close_crop", style in ["buzz_cut_male", "buzz_cut_female"])
			result.set_shader_parameter("shaved_scalp_blend", role == "rl_hair_clump"
				and bool(extras.get("shavedScalpBlend", false)))
			result.set_shader_parameter("soft_hairline", bool(extras.get("softHairline", false)))
			result.set_shader_parameter("soft_root_coverage", soft_clump)
			if bool(extras.get("referenceSurface", false)):
				result.set_shader_parameter("soft_hairline", feathered_beard \
					or (soft_clump and bool(extras.get("softHairline", false))))
				result.set_shader_parameter("lock_variation", 0.0)
				result.set_shader_parameter("beard_gain", 1.0)
				result.set_shader_parameter("card", true)
				result.set_shader_parameter("flatness", 0.65)
				result.set_shader_parameter("root_darkening", 0.15)
				result.set_shader_parameter("primary_strength", 0.003)
			# Reference paint can retain fine close-cut detail without changing
			# the shared shader default or any older material's response.
			var paint_flatness: Variant = extras.get("paintFlatness")
			if typeof(paint_flatness) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(paint_flatness)) \
					and float(paint_flatness) >= 0.0 and float(paint_flatness) <= 1.0:
				result.set_shader_parameter("flatness", float(paint_flatness))
			# Beards draw at the shader's beard_gain, so they light like the hair.
			result.set_shader_parameter("beard", role == "rl_beard")
			result.set_shader_parameter("alpha_scissor", 0.5 if role == "rl_hair_clump" else 0.35)
			# Imported surfaces may have arbitrary UV charts rather than strand
			# directions. Only those materials opt out; existing assets default on.
			result.set_shader_parameter("anisotropic", quality != ActorRenderQuality.Quality.LOW
				and bool(extras.get("uvStrandHighlights", true)))
	_materials[key] = result
	return result


## The shader `material` draws an imported material name with, or null for a
## name outside the contract: its role's shared shader in the variant the
## material asks for - the same Shader object for every material, style and
## actor drawing that variant, so its render pipelines compile once (see
## _warm_pipelines).
static func material_shader(material_name: String, sex: String, style: String, quality: int) -> Shader:
	return _material_shader_with(material_name, sex, style, quality)


## material_shader with the material's glTF `extras` given (null: read from
## its asset).
static func _material_shader_with(material_name: String, sex: String, style: String, quality: int,
		extras: Variant = null) -> Shader:
	var role := material_role(material_name)
	var kind := str(MATERIAL_SHADERS.get(role, ""))
	if kind.is_empty():
		return null
	if role in ["rl_hair_clump", "rl_hair_card"]:
		style = HAIR_MODULE_LOOKUP.file_name(style, sex)
		if style.is_empty():
			return null
	return _material_shader(material_name, role, kind, style, quality, extras)


## The shader of a material whose role, shader kind and style (a hairstyle's
## file name) are resolved: soft roots for curly_twin_buns' clumps and for the
## clumps and cards whose extras ask for them, feathered roots for such
## beards, the hidden shader for brow cards and, below CORNEA_QUALITY, the
## cornea; in the Compatibility renderer each is its RL_MATERIAL_VALUES compile.
static func _material_shader(material_name: String, role: String, kind: String, style: String, quality: int,
		extras: Variant = null) -> Shader:
	var shader: Shader = _values_shader(SHADERS[kind]) if material_values() else SHADERS[kind]
	if role == "rl_hair_clump" and style == "curly_twin_buns":
		shader = _variant_shader(shader, shader, "#define RL_SOFT_ROOTS\n")
	if (material_name == "rl_brow" and not DRAW_BROW_CARDS) \
			or (material_name == "rl_cornea" and quality < CORNEA_QUALITY):
		shader = SHADERS["rl_hidden"]
	if role in ["rl_hair_clump", "rl_hair_card", "rl_beard"]:
		var details: Dictionary = extras as Dictionary if extras is Dictionary else material_extras(
			beard_path(style) if role == "rl_beard" else hair_path(style), material_name)
		var feathered_beard := role == "rl_beard" and bool(details.get("featheredRoots", false))
		if feathered_beard or (role == "rl_hair_card" and bool(details.get("softRootDetails", false))) \
				or (role == "rl_hair_clump" and bool(details.get("softRootCoverage", false))):
			shader = _variant_shader("beard_feather:%d" % shader.get_instance_id() if feathered_beard else shader,
				shader, "#define RL_BEARD_FEATHER\n" if feathered_beard else "#define RL_SOFT_ROOTS\n")
	return shader


## `source` compiled with `define` first, made once per `key`.
static func _variant_shader(key: Variant, source: Shader, define: String) -> Shader:
	if not _soft_root_shaders.has(key):
		var shader := Shader.new()
		shader.code = define + source.code
		shader.set_meta(&"rl_base_shader", source)
		_soft_root_shaders[key] = shader
	return _soft_root_shaders[key]


static func _set_texture(target: ShaderMaterial, uniform_name: String, flag: String, value: Texture2D) -> void:
	target.set_shader_parameter(uniform_name, value)
	target.set_shader_parameter(flag, value != null)


## Whether the per-actor values are material uniforms on per-face copies of
## the shared materials (face_material) instead of instance uniforms on the
## shared materials themselves: in the Compatibility renderer, whose global
## instance-uniform buffer (4096 items, 16 for every mesh instance with any)
## a crowd of RL heads ran out of between 40 and 160 Humans. RL_HEAD_VALUES
## (`material` or `instance`) forces either, for A/B checks. Read once.
static func material_values() -> bool:
	if _values_switch < 0:
		var value := OS.get_environment("RL_HEAD_VALUES").strip_edges().to_lower()
		if value == "material":
			_values_switch = 1
		elif value == "instance":
			_values_switch = 0
		else:
			_values_switch = 1 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0
	return _values_switch == 1


## Reads RL_HEAD_VALUES again on the next check (tests switch it); the shared
## materials made for the other mode are made again.
static func reload_values_switch() -> void:
	_values_switch = -1
	_materials.clear()
	_face_materials.clear()


## The values `shared`'s shader reads (SHADER_VALUES), [] for one with none.
static func shader_values(shared: ShaderMaterial) -> Array:
	if shared == null or shared.shader == null:
		return []
	var actual := shared.shader
	while actual != null and actual.has_meta(&"rl_base_shader"):
		actual = actual.get_meta(&"rl_base_shader") as Shader
	for kind: String in SHADER_VALUES:
		var shader: Shader = SHADERS.get(kind)
		if actual == shader or actual == _value_shaders.get(shader.get_instance_id()):
			return SHADER_VALUES[kind] as Array
	return []


## The material that draws `shared` with `values` (uniform name -> value; only
## the shader's own values are read) as material uniforms: a copy of `shared`
## compiled with RL_MATERIAL_VALUES, shared by every surface asking for the
## same material and values while any of them draws it (a weak cache). A
## material whose shader includes no values (rl_hidden) is returned as it is.
static func face_material(shared: ShaderMaterial, values: Dictionary) -> ShaderMaterial:
	if shared == null or shared.shader == null or not shared.shader.code.contains(INSTANCE_INCLUDE):
		# A shader without the per-actor values (rl_hidden) draws as it is.
		return shared
	# A shader that includes them but reads none (rl_cornea) still
	# declares them: compiled with RL_MATERIAL_VALUES, every face draws one
	# material (the shared one, once it is that compile).
	var names := shader_values(shared)
	if names.is_empty() and shared.shader.code.contains(MATERIAL_VALUES_DEFINE):
		return shared
	# Ignore the components that the surface never reads. Blinking during
	# speech should reuse the same small set of material variants.
	if names.has("lid_closure") and values.has("lid_closure"):
		var motion: Vector4 = values["lid_closure"]
		values = values.duplicate()
		values["lid_closure"] = Vector4(0, 0, 0, motion.w) if shared.resource_name == "rl_mouth" \
			else Vector4(motion.x, motion.y, motion.z, 0)
	var parts := PackedStringArray([str(shared.get_instance_id())])
	for name: String in names:
		parts.append(var_to_str(values.get(name)))
	var key := "|".join(parts)
	var ref := _face_materials.get(key) as WeakRef
	var found := ref.get_ref() as ShaderMaterial if ref != null else null
	if found != null:
		return found
	var copy := ShaderMaterial.new()
	copy.shader = _values_shader(shared.shader)
	copy.resource_name = shared.resource_name
	for uniform: Dictionary in shared.shader.get_shader_uniform_list():
		var value: Variant = shared.get_shader_parameter(str(uniform["name"]))
		if value != null:
			copy.set_shader_parameter(str(uniform["name"]), value)
	for name: String in names:
		if values.has(name):
			copy.set_shader_parameter(name, values[name])
	if _face_materials.size() > 4096:
		for stale: Variant in _face_materials.keys():
			if (_face_materials[stale] as WeakRef).get_ref() == null:
				_face_materials.erase(stale)
	_face_materials[key] = weakref(copy)
	return copy


## `shader` compiled with RL_MATERIAL_VALUES defined (its values as material
## uniforms), made once per shader; one already so compiled, or without the
## values, is itself.
static func _values_shader(shader: Shader) -> Shader:
	var cached := _value_shaders.get(shader.get_instance_id()) as Shader
	if cached != null:
		return cached
	var code := shader.code
	var at := code.find(INSTANCE_INCLUDE)
	var result := shader
	if at >= 0 and not code.contains(MATERIAL_VALUES_DEFINE):
		result = Shader.new()
		result.code = code.insert(at, MATERIAL_VALUES_DEFINE)
		result.set_meta(&"rl_base_shader", shader)
	_value_shaders[shader.get_instance_id()] = result
	return result


static func _configure_skin(target: ShaderMaterial, material_name: String, sex: String, quality: int) -> void:
	var keys: Array[String] = [material_name + "_" + sex, sex, "head_" + sex, material_name]
	var prefix := "head_%s_" % sex
	_set_texture(target, "albedo_texture", "has_albedo",
		slot_texture(keys, "albedo", prefix + "albedo.png", quality))
	_set_texture(target, "features_texture", "has_features",
		slot_texture(keys, "features", prefix + "features.png", quality))
	_set_texture(target, "features2_texture", "has_features2",
		slot_texture(keys, "features2", prefix + "features2.png", quality))
	_set_texture(target, "relief_texture", "has_relief",
		slot_texture(keys, "relief", prefix + "relief.png", quality))
	target.set_shader_parameter("portrait_eye_y", 1.63640 if sex == "female" else 1.64446)
	# One hair-stroke mask per brow style. Until it exists the shader reads the
	# one painted brow in features B, as before brow styles.
	_set_texture(target, "brows_texture", "has_brows",
		slot_texture(keys, "brows", prefix + "brows.png", quality))
	# Normal maps are optional; an explicitly configured missing map still warns.
	var normal := slot_texture(keys, "normal", prefix + "normal.png", quality, true) \
		if quality != ActorRenderQuality.Quality.LOW else null
	_set_texture(target, "normal_texture", "has_normal", normal)
	# Stubble, blush and the hairline are features2's R, G and B.
	# The albedo is painted at a reference tone, divided out exactly as the
	# body's face shader divides out its own (face_appearance.gdshader), so a
	# recoloured neck meets a recoloured body without a seam. The manifest
	# names the head's tone (sRGB); without it, the body's calibrated one.
	var reference: Variant = manifest_value(keys, "skin_reference_srgb", quality)
	if reference is not Array:
		reference = manifest_value(keys, "skinReference", quality)
	if reference is not Array:
		reference = _read_manifest().get("skinReference")
	if reference is not Array:
		reference = body_skin_reference(sex)
	var rgb: Array = reference as Array
	if rgb.size() >= 3:
		target.set_shader_parameter("skin_reference",
			Color(float(rgb[0]), float(rgb[1]), float(rgb[2])))
	# The inside of the mouth is an isolated UV island at all three levels.
	target.set_shader_parameter("inner_mouth_u", Vector2(0.06, 0.21) if sex == "female" else Vector2(0.0, 0.156))
	# Where the eye runs along u, for the stylized liner's taper (manifest `liner_span_u`).
	var span: Variant = manifest_value(keys, "liner_span_u", quality)
	if span is Array and (span as Array).size() >= 2:
		target.set_shader_parameter("liner_span_u", Vector2(float(span[0]), float(span[1])))
	var info := head(sex)
	var lods: Array = info.get("lods", []) as Array
	if not lods.is_empty() and not (lods[0] as Array).is_empty():
		target.set_shader_parameter("head_bind_index",
			maxi(0, int(((lods[0] as Array)[0] as Dictionary).get("head_bind", 2))))


static func _configure_eye(target: ShaderMaterial, sex: String, quality: int) -> void:
	var keys: Array[String] = ["rl_eye_" + sex, "rl_eye", "eye"]
	_set_texture(target, "eye_texture", "has_texture", slot_texture(keys, "albedo", "eye.png", quality))
	target.set_shader_parameter("cornea_uv_min", CORNEA_UV_MIN)
	var layout: Dictionary = head(sex).get("eye", {}) as Dictionary
	var index := 0
	for side: String in ["right", "left"]:
		var fit: Dictionary = layout.get(side, {}) as Dictionary
		if fit.is_empty():
			continue
		target.set_shader_parameter("iris_uv_%d" % index, fit["uv"])
		target.set_shader_parameter("look_x_%d" % index, fit["look_x"])
		target.set_shader_parameter("look_y_%d" % index, fit["look_y"])
		target.set_shader_parameter("iris_radius_%d" % index, float(fit["iris_radius"]))
		index += 1
	# The painted iris discs (manifest `eye_iris`: [u, v, radius] per eye), which
	# the eye shader's iris_scale grows about.
	var painted: Variant = _read_manifest().get("eye_iris")
	if painted is Array:
		for slot: int in mini((painted as Array).size(), 2):
			var disc: Variant = (painted as Array)[slot]
			if disc is Array and (disc as Array).size() >= 3:
				target.set_shader_parameter("painted_iris_%d" % slot,
					Vector3(float(disc[0]), float(disc[1]), float(disc[2])))


## The luminous body's calibrated skin reference (models.json skinPalette).
static func body_skin_reference(sex: String) -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	if parsed is not Dictionary:
		return [0.814, 0.633, 0.532]
	var model: Dictionary = ((parsed as Dictionary).get("models", {}) as Dictionary).get(
		"luminous_" + sex, {}) as Dictionary
	var references: Array = ((model.get("skinPalette", {}) as Dictionary).get("references", {})
		as Dictionary).get("body", []) as Array
	return references[0] as Array if not references.is_empty() else [0.814, 0.633, 0.532]
