class_name LevelPlaylist
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — level playlist
# ---------------------------------------------------------------------------
# Which Level Editor levels the player sees, and in what order. It is edited
# from the level select screen when the game runs from the Godot editor (Move
# up / Move down / Hide) and saved to res://levels/_playlist.json, which ships
# with the game. Levels that are not in the file yet (new ones) go to the end.
# ---------------------------------------------------------------------------

const PATH := "res://levels/_playlist.json"

static func _read() -> Dictionary:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return {"order": [], "hidden": []}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"order": [], "hidden": []}
	return {"order": parsed.get("order", []), "hidden": parsed.get("hidden", [])}

static func is_hidden(path: String) -> bool:
	return _read()["hidden"].has(path.get_file())

## Level paths in the saved order; new levels last. Hidden ones are left out
## unless include_hidden.
static func arrange(paths: Array, include_hidden: bool) -> Array[String]:
	var data := _read()
	var order: Array = data["order"]
	var hidden: Array = data["hidden"]
	var out: Array[String] = []
	for file in order:
		for p in paths:
			if String(p).get_file() == file and not out.has(p):
				out.append(p)
	for p in paths:
		if not out.has(p):
			out.append(p)
	if include_hidden:
		return out
	return out.filter(func(p: String) -> bool: return not hidden.has(p.get_file()))

static func save(ordered_paths: Array, hidden_paths: Array) -> bool:
	var order: Array = []
	for p in ordered_paths:
		order.append(String(p).get_file())
	var hidden: Array = []
	for p in hidden_paths:
		hidden.append(String(p).get_file())
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("LevelPlaylist: could not write %s" % PATH)
		return false
	f.store_string(JSON.stringify({"order": order, "hidden": hidden}, "\t"))
	return true
