extends RefCounted
## The stable preview and the live rider share these shader resources.
## The preview loads these on the main thread, before the first rider's
## script loads asynchronously. Keep per-animal parameters on the materials.
const COAT := preload("res://src/mounts/mount_coat.gdshader")
const REIN := preload("res://src/mounts/rein_leather.gdshader")
const SADDLE := preload("res://src/mounts/saddle_leather.gdshader")
const WHISKERS := preload("res://src/mounts/rat_whiskers.gdshader")
