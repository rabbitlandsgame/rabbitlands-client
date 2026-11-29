extends RefCounted
const Release = preload("res://src/updates/release.gd")
# A handover worker finishes within a few minutes of its copy being made.
const HANDOFF_GRACE_SEC := 600
var _lock := ""
var _guard: FileAccess

static func trust() -> Dictionary:
	return Release.read_json("res://data/client_release.json")

static func verify(envelope: Dictionary, identity: Dictionary) -> Dictionary:
	# Keep this small bootstrap contract stable even when the game package
	# protocol changes. An older updater can verify and install its successor
	# before it attempts to understand that successor's package inventory.
	var release := Release.verify_envelope(envelope, identity)
	if release.has("error"):
		return release
	if release.get("bootstrap_schema") != 1 or release.get("repository") != identity.get("repository") or release.get("platform") != identity.get("platform") or not Release.valid_commit(release.get("commit")) or not release.get("version") is String or "/" in release.version or "\\" in release.version:
		return {"error": "The updater release identity is invalid."}
	var base := "https://github.com/%s/releases/download/client-%s/" % [identity.repository, release.commit]
	var extension := "exe" if identity.platform == "windows" else "x86_64"
	for kind: String in ["updater", "uninstall"]:
		var row: Variant = release.get(kind)
		if not row is Dictionary or (row.get("url") != base + release.version + "-" + kind + "." + extension and not Release.shared_download(row, identity.repository, kind, extension)) or not Release.valid_hash(row.get("sha256")) or not Release.positive_integer(row.get("size"), 512 * 1024 * 1024):
			return {"error": "The updater download is invalid."}
	return release

static func default_root() -> String:
	var beside := OS.get_executable_path().get_base_dir()
	if FileAccess.file_exists(beside.path_join("app/client-release.json")):
		return beside
	if OS.get_name() == "Windows":
		return OS.get_environment("LOCALAPPDATA").path_join("Programs/RabbitLands")
	return OS.get_environment("HOME").path_join("Games/RabbitLands")

static func root_error(root: String, fresh := false) -> String:
	if not root.is_absolute_path() or root != root.simplify_path() or root.get_base_dir() == root or Release.is_link(root) or root in [OS.get_environment("HOME"), OS.get_environment("USERPROFILE")]:
		return "Choose a separate Rabbit Lands installation folder."
	if Release.is_link(root.path_join("app")):
		return "The installed game folder must not be a link."
	var descriptor := Release.read_json(root.path_join("app/client-release.json"))
	if not descriptor.is_empty():
		if descriptor.get("repository") != trust().get("repository") or descriptor.get("platform") != trust().get("platform") or Release.update_owner(descriptor) != "github" or descriptor.get("public_key") != trust().get("public_key"):
			return "This folder belongs to a different distribution or signing key. Use its original installer."
		return ""
	var marker := Release.read_json(root.path_join(".rabbitlands-install.json"))
	if marker.get("repository") == trust().get("repository"):
		return ""
	if fresh:
		var directory := DirAccess.open(root)
		if directory == null or (directory.get_files().is_empty() and directory.get_directories().is_empty()):
			return ""
	return "This is not a recognized Rabbit Lands installation folder."

func acquire(root: String) -> String:
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		return "The game folder is not writable."
	_lock = root.path_join(".eloria-launcher-lock")
	if DirAccess.make_dir_absolute(_lock) != OK:
		var owner := Release.read_json(_lock.path_join("owner.json"))
		var guarded := OS.get_name() == "Windows" and bool(owner.get("guarded", false))
		if Release.is_link(_lock) or (not guarded and Time.get_unix_time_from_system() - FileAccess.get_modified_time(_lock) < 60) or Release.lease_process_running(int(owner.get("pid", 0))) or Release.lease_process_running(int(owner.get("game_pid", 0))):
			return "Close Rabbit Lands and its other updater or installer first."
		# A live Windows owner keeps this directory undeletable via its handle.
		if Release.remove_tree(_lock) != OK or DirAccess.make_dir_absolute(_lock) != OK:
			return "Another Rabbit Lands process is using this installation."
	if Release.save_json(_lock.path_join("owner.json"), {"pid": OS.get_process_id()}) != OK:
		return "The installation lock cannot be recorded."
	_guard = FileAccess.open(_lock.path_join("owner.json"), FileAccess.READ_WRITE)
	if _guard == null:
		return "The installation lock cannot be held."
	_guard.store_string(JSON.stringify({"pid": OS.get_process_id(), "guarded": true}))
	_guard.flush()
	if _guard.get_error() != OK:
		return "The installation lock cannot be held."
	var directory := DirAccess.open(Release.cache_for(root))
	if directory != null:
		for name: String in directory.get_files():
			if name.begins_with("running-") and name.ends_with(".json") and Release.lease_process_running(int(Release.read_json(directory.get_current_dir().path_join(name)).get("pid", 0))):
				release_lock()
				return "Close the running Rabbit Lands game first."
	return ""

func release_lock() -> void:
	if _guard != null:
		_guard.close()
		_guard = null
		Release.remove_tree(_lock)

static func helper_name(kind: String, identity: Dictionary) -> String:
	return "RabbitLands-" + kind + (".exe" if identity.platform == "windows" else ".x86_64")

static func staged_helper(root: String, row: Dictionary) -> String:
	return Release.cache_for(root).path_join("bootstrap/" + row.sha256)

static func prepare_helpers(root: String, release: Dictionary, fetch: Callable, worker: Callable) -> String:
	var identity := trust()
	var directory := Release.cache_for(root).path_join("bootstrap")
	if Release.is_link(Release.cache_for(root)) or Release.is_link(directory) or DirAccess.make_dir_recursive_absolute(directory) != OK:
		return "The updater download cache is not writable."
	for kind: String in ["updater", "uninstall"]:
		var row: Dictionary = release[kind]
		var target := staged_helper(root, row)
		if Release.is_link(target) or Release.is_link(target + ".tmp"):
			return "The updater cache files must not be links."
		var valid: Variant = await worker.call(func() -> bool: return Release.check_file(target, int(row.size), row.sha256))
		if valid == true:
			continue
		var installed := root.path_join(helper_name(kind, identity))
		var own := OS.get_executable_path()
		for candidate: String in [installed, own]:
			valid = await worker.call(func() -> bool: return not Release.is_link(candidate) and Release.check_file(candidate, int(row.size), row.sha256))
			if valid == true:
				if DirAccess.copy_absolute(candidate, target) != OK:
					return "The verified updater could not be staged."
				break
		if valid != true:
			var fetched: Dictionary = await fetch.call(row.url, target + ".tmp", int(row.size))
			if fetched.has("error"):
				return fetched.error
			valid = await worker.call(func() -> bool: return Release.check_file(target + ".tmp", int(row.size), row.sha256))
			if valid != true or DirAccess.rename_absolute(target + ".tmp", target) != OK:
				return "The downloaded updater failed signature-bound checksum verification."
	return ""

static func helpers_match(root: String, release: Dictionary, identity: Dictionary) -> bool:
	for kind: String in ["updater", "uninstall"]:
		var row: Dictionary = release[kind]
		if Release.is_link(root.path_join(helper_name(kind, identity))) or not Release.check_file(root.path_join(helper_name(kind, identity)), int(row.size), row.sha256):
			return false
	return true

static func start_handoff(root: String, envelope: Dictionary, args := PackedStringArray()) -> String:
	var cache := Release.cache_for(root)
	var manifest := cache.path_join("bootstrap-manifest.json")
	if Release.save_json(manifest, {"envelope": envelope, "args": Array(args),
			"launcher_headless": DisplayServer.get_name() == "headless"}) != OK:
		return "The updater handover could not be recorded."
	var extension := ".exe" if OS.get_name() == "Windows" else ".x86_64"
	var worker := cache.path_join("handoff-%d%s" % [OS.get_process_id(), extension])
	if DirAccess.copy_absolute(OS.get_executable_path(), worker) != OK:
		return "The updater handover helper could not be created."
	if OS.get_name() == "Linux":
		FileAccess.set_unix_permissions(worker, 448)
	var executable := worker
	var arguments := PackedStringArray(["--headless", "--", "--handoff", root, manifest])
	if OS.get_name() == "Linux":
		# The shell installer deletes its temporary folder when this updater
		# exits. Start the worker from a durable folder before Godot saves its
		# initial working directory, which it restores during shutdown.
		# Pass paths and arguments positionally so shell characters stay literal.
		executable = "/bin/sh"
		arguments = PackedStringArray(["-c", 'cd "$1" || exit 1; shift; exec "$@"',
			"rabbitlands-handoff", root, worker]) + arguments
	if OS.create_process(executable, arguments) <= 0:
		return "The updater handover helper could not start."
	return ""

static func ensure_linux_launchers(root: String) -> String:
	if OS.get_name() != "Linux":
		return ""
	# These are trusted helper resources, never text supplied by a server. Both
	# the packager and online installer use this one template. Download installs
	# previously installed only app/ and eloria-assets/, leaving the scripts out.
	var config := Release.read_json("res://src/updates/linux_launchers.json")
	if config.get("schema") != 1 or not config.get("template") is String or not config.get("launchers") is Array:
		return "The Linux launcher templates are missing. Run the current installer again."
	for row: Dictionary in config.launchers:
		var name := str(row.get("name", ""))
		if name not in ["RabbitLands.sh", "RabbitLands-debug.sh", "RabbitLands-compatibility.sh", "RabbitLands-safe-mode.sh"]:
			return "The Linux launcher name is invalid."
		var path := root.path_join(name)
		var temporary := path + ".tmp"
		if Release.is_link(path) or Release.is_link(temporary):
			return "The Linux launchers must not be links."
		var body: String = config.template.replace("@LOG@", str(row.log)).replace("@MODE@", str(row.option))
		if FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == body:
			if FileAccess.set_unix_permissions(path, 493) != OK:
				return "The Linux launchers could not be made executable."
			continue
		var file := FileAccess.open(temporary, FileAccess.WRITE)
		if file == null:
			return "The Linux launcher could not be saved. Check the game folder permissions."
		file.store_string(body)
		file.flush()
		var error := file.get_error()
		file.close()
		if error != OK or FileAccess.set_unix_permissions(temporary, 493) != OK or DirAccess.rename_absolute(temporary, path) != OK:
			return "The Linux launcher could not be installed."
	return ""

static func promote_helpers(root: String, release: Dictionary, identity: Dictionary) -> String:
	# Never replace a running Windows executable in place. This runs in a copy
	# outside the installation, after the original launcher relinquishes its lock.
	var backup := root.path_join(".rabbitlands-bootstrap-previous")
	if Release.is_link(backup) or DirAccess.make_dir_recursive_absolute(backup) != OK:
		return "The updater backup folder cannot be created."
	for kind: String in ["updater", "uninstall"]:
		var row: Dictionary = release[kind]
		var source := staged_helper(root, row)
		var name := helper_name(kind, identity)
		var target := root.path_join(name)
		if not Release.is_link(target) and Release.check_file(target, int(row.size), row.sha256):
			continue
		if Release.is_link(target) or Release.is_link(target + ".next") or Release.is_link(source) or not Release.check_file(source, int(row.size), row.sha256):
			return "The staged updater failed verification."
		if DirAccess.copy_absolute(source, target + ".next") != OK or not Release.check_file(target + ".next", int(row.size), row.sha256):
			return "The replacement updater could not be written."
		var previous := backup.path_join(name)
		if FileAccess.file_exists(previous) and DirAccess.remove_absolute(previous) != OK:
			return "The updater backup is still in use."
		if FileAccess.file_exists(target) and DirAccess.rename_absolute(target, previous) != OK:
			return "The old updater is still running. Try again after closing it."
		if DirAccess.rename_absolute(target + ".next", target) != OK:
			DirAccess.rename_absolute(previous, target)
			return "The replacement updater could not be installed."
		if identity.platform == "linux":
			FileAccess.set_unix_permissions(target, 493)
	return ""

static func prune_cache(root: String, identity: Dictionary, installed_helper_running: bool, grace_sec := HANDOFF_GRACE_SEC) -> Array[String]:
	# Call only while holding the installation lock, so no helper staging,
	# handover or promotion of ours is in progress. Only names this updater
	# creates are matched, and anything that may still be in use is kept.
	var notes: Array[String] = []
	var cache := Release.cache_for(root)
	var directory := DirAccess.open(cache) if not Release.is_link(cache) else null
	if directory != null:
		var manifest := cache.path_join("bootstrap-manifest.json")
		var handed_over := FileAccess.get_modified_time(manifest) if FileAccess.file_exists(manifest) else 0
		var now := int(Time.get_unix_time_from_system())
		for name: String in directory.get_files():
			var pid := _handoff_pid(name)
			var path := cache.path_join(name)
			if pid <= 0 or pid == OS.get_process_id() or Release.is_link(path):
				continue
			# A worker runs from its copy, which is named after the launcher that
			# started it. Linux reports any live pid; Windows reports only child
			# processes, but refuses to delete an executable that is running.
			var modified := FileAccess.get_modified_time(path)
			if modified <= 0 or now - maxi(modified, handed_over) < grace_sec or Release.lease_process_running(pid):
				continue
			_remove_file(path, "updater handover copy", notes)
		_prune_staged(cache, identity, notes)
	var previous := root.path_join(".rabbitlands-bootstrap-previous")
	if installed_helper_running and DirAccess.dir_exists_absolute(previous) and not Release.is_link(previous):
		# promote_helpers keeps replaced helpers only to undo its own failed
		# rename. The installed helper is running, so its handover finished.
		var complete := true
		for kind: String in ["updater", "uninstall"]:
			var target := root.path_join(helper_name(kind, identity))
			complete = complete and FileAccess.file_exists(target) and not Release.is_link(target) and not FileAccess.file_exists(target + ".next")
		if complete:
			for kind: String in ["updater", "uninstall"]:
				var path := previous.path_join(helper_name(kind, identity))
				if FileAccess.file_exists(path) and not Release.is_link(path):
					_remove_file(path, "previous updater", notes)
			# Only an empty folder is removed; unexpected files keep it.
			DirAccess.remove_absolute(previous)
	return notes

static func _prune_staged(cache: String, identity: Dictionary, notes: Array[String]) -> void:
	var folder := cache.path_join("bootstrap")
	var directory := DirAccess.open(folder) if not Release.is_link(folder) else null
	if directory == null:
		return
	var staged: Array[String] = []
	for name: String in directory.get_files():
		if Release.valid_hash(name.trim_suffix(".tmp")):
			staged.append(name)
	# One staged helper is the steady state. Read the signed handover record,
	# which carries the whole package inventory, only when there is more.
	if staged.is_empty() or (staged.size() == 1 and Release.valid_hash(staged[0])):
		return
	var envelope: Variant = Release.read_json(cache.path_join("bootstrap-manifest.json")).get("envelope")
	var release: Dictionary = verify(envelope, identity) if envelope is Dictionary else {}
	if release.is_empty() or release.has("error"):
		return
	# The latest handover's helpers are the installed ones once it completes,
	# or the ones an unfinished handover still needs. A .tmp is never resumed.
	var current: Array = [release.updater.sha256, release.uninstall.sha256]
	for name in staged:
		if not name in current:
			_remove_file(folder.path_join(name), "staged updater", notes)

static func _handoff_pid(name: String) -> int:
	# start_handoff names copies handoff-<launcher pid>.exe or .x86_64.
	for extension: String in [".exe", ".x86_64"]:
		if name.begins_with("handoff-") and name.ends_with(extension):
			var digits := name.trim_prefix("handoff-").trim_suffix(extension)
			if digits.is_empty() or digits.length() > 10 or digits.begins_with("0"):
				return 0
			for letter in digits:
				if not letter in "0123456789":
					return 0
			return int(digits)
	return 0

static func _remove_file(path: String, kind: String, notes: Array[String]) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	var size := file.get_length() if file != null else -1
	if file != null:
		file.close()
	var error := DirAccess.remove_absolute(path)
	if error == OK:
		notes.append("Removed %s %s (%d bytes)." % [kind, path, size])
	else:
		notes.append("Kept %s %s (%s); it is retried at the next launch." % [kind, path, error_string(error)])
