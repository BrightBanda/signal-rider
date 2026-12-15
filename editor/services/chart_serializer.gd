extends Node
class_name ChartSerializer

# ---------------------------------------------------------------------------
# Signal Rider — Chart Serializer
# ---------------------------------------------------------------------------
# Handles saving and loading ChartData to/from JSON files.
# Supports version migration and validation.
# ---------------------------------------------------------------------------

const CURRENT_VERSION: int = 1
const SUPPORTED_EXTENSIONS: Array[String] = ["json"]

## Save chart to file
func save_chart(chart: ChartData, file_path: String) -> Error:
	if chart == null:
		push_error("Cannot save a null chart")
		return ERR_INVALID_PARAMETER
	if file_path.is_empty():
		return ERR_INVALID_PARAMETER
	if not file_path.ends_with(".json"):
		file_path += ".json"
	
	# Ensure directory exists
	var dir = file_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	
	var json_string = JSON.stringify(chart.to_dict(), "\t")
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		return ERR_CANT_OPEN
	
	file.store_string(json_string)
	file.close()
	return OK

## Load chart from file
func load_chart(file_path: String) -> ChartData:
	if file_path.is_empty():
		push_error("Cannot load a chart from an empty path")
		return null
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("Failed to open chart file: %s" % file_path)
		return null
	
	var json_string = file.get_as_text()
	file.close()
	
	var parse_result = JSON.parse_string(json_string)
	
	# Godot 4 returns the parsed value directly; handle dict with error/result keys if present
	var data: Variant = null
	if parse_result is Dictionary:
		if parse_result.has("error") and parse_result.has("result"):
			if parse_result.error != OK:
				push_error("Failed to parse chart JSON: %s" % parse_result.error_string)
				return null
			data = parse_result.result
		else:
			data = parse_result
	else:
		data = parse_result
	
	if data is Dictionary == false:
		push_error("Chart JSON root is not a dictionary")
		return null
	
	var chart_dict = data as Dictionary
	
	# Version migration
	chart_dict = _migrate_chart(chart_dict)
	
	var chart = ChartData.from_dict(chart_dict)
	
	# Validate
	var errors = chart.validate()
	if errors.size() > 0:
		push_warning("Chart validation warnings:")
		for err in errors:
			push_warning("  - %s" % err)
	
	return chart

## Migrate old chart versions to current
func _migrate_chart(chart_dict: Dictionary) -> Dictionary:
	var version: int = int(chart_dict.get("version", 1))
	
	if version < CURRENT_VERSION:
		push_warning("Migrating chart from version %d to %d" % [version, CURRENT_VERSION])
	
	chart_dict["version"] = CURRENT_VERSION
	return chart_dict

## Save chart to a temporary file for preview
func save_temp_chart(chart: ChartData) -> String:
	var temp_dir = OS.get_cache_dir().path_join("signal_rider_editor")
	DirAccess.make_dir_recursive_absolute(temp_dir)
	
	var timestamp = Time.get_ticks_msec()
	var temp_path = temp_dir.path_join("preview_chart_%d.json" % timestamp)
	
	var err = save_chart(chart, temp_path)
	if err != OK:
		push_error("Failed to save temp chart: %s" % temp_path)
		return ""
	
	return temp_path

## Get the charts directory (user charts folder)
static func get_charts_dir() -> String:
	return "res://charts"

## List all chart files in the charts directory
static func list_charts() -> Array[String]:
	var charts_dir = get_charts_dir()
	var da = DirAccess.open(charts_dir)
	if da == null:
		return []
	
	var files: Array[String] = []
	da.list_dir_begin()
	var file_name = da.get_next()
	while file_name != "":
		if not da.current_is_dir() and file_name.ends_with(".json"):
			files.append(file_name)
		file_name = da.get_next()
	da.list_dir_end()
	
	files.sort()
	return files

## Delete a chart file
static func delete_chart(file_name: String) -> Error:
	var charts_dir = get_charts_dir()
	var file_path = charts_dir.path_join(file_name)
	
	if FileAccess.file_exists(file_path):
		return DirAccess.remove_absolute(file_path)
	return ERR_FILE_NOT_FOUND