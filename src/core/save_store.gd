class_name SaveStore
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — progress save
# ---------------------------------------------------------------------------
# Best score and grade per level, kept in user://progress.cfg. Settings have
# their own file (SettingsStore, user://settings.cfg); together they are the
# save. Both live in the user data folder, so they survive updates.
# ---------------------------------------------------------------------------

const PATH := "user://progress.cfg"
const GRADES := ["F", "D", "C", "B", "A", "S"]

static var _config: ConfigFile = null

static func _cfg() -> ConfigFile:
	if _config == null:
		_config = ConfigFile.new()
		_config.load(PATH)   # a missing file is fine: nothing played yet
	return _config

## The grade a finished run earns. S needs the song to be finished.
static func grade_for(stats: Dictionary) -> String:
	var accuracy := float(stats.get("accuracy", 0.0))
	var total := int(stats.get("signal_total", 0))
	var ratio := float(stats.get("signal_collected", 0)) / float(total) if total > 0 else 1.0
	var grade := "F"
	if accuracy >= 0.98 and ratio >= 0.95:
		grade = "S"
	elif accuracy >= 0.95 and ratio >= 0.90:
		grade = "A"
	elif accuracy >= 0.90 and ratio >= 0.80:
		grade = "B"
	elif accuracy >= 0.80 and ratio >= 0.70:
		grade = "C"
	elif accuracy >= 0.70 and ratio >= 0.50:
		grade = "D"
	if grade == "S" and not bool(stats.get("completed", false)):
		grade = "A"
	return grade

## Remember a run if it beats what is stored. Returns true on a new best score.
static func record_run(level_path: String, stats: Dictionary) -> bool:
	if level_path.is_empty():
		return false
	var cfg := _cfg()
	var key := _key(level_path)
	var grade := grade_for(stats)
	var score := int(stats.get("score", 0))
	var old_grade := String(cfg.get_value(key, "grade", "")) 
	var old_score := int(cfg.get_value(key, "score", -1))
	var new_best := score > old_score
	if new_best:
		cfg.set_value(key, "score", score)
		cfg.set_value(key, "accuracy", float(stats.get("accuracy", 0.0)))
	if old_grade.is_empty() or GRADES.find(grade) > GRADES.find(old_grade):
		cfg.set_value(key, "grade", grade)
	if bool(stats.get("completed", false)):
		cfg.set_value(key, "completed", true)
	cfg.set_value(key, "plays", int(cfg.get_value(key, "plays", 0)) + 1)
	cfg.save(PATH)
	return new_best

## {} when the level has not been played.
static func get_best(level_path: String) -> Dictionary:
	var cfg := _cfg()
	var key := _key(level_path)
	if not cfg.has_section(key):
		return {}
	return {
		"score": int(cfg.get_value(key, "score", 0)),
		"grade": String(cfg.get_value(key, "grade", "")),
		"accuracy": float(cfg.get_value(key, "accuracy", 0.0)),
		"completed": bool(cfg.get_value(key, "completed", false)),
		"plays": int(cfg.get_value(key, "plays", 0)),
	}

static func _key(level_path: String) -> String:
	return "level:" + level_path.get_file()

## Forget every best score and grade.
static func clear() -> void:
	_config = ConfigFile.new()
	_config.save(PATH)
