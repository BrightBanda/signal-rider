extends CanvasLayer
class_name HUD

# ---------------------------------------------------------------------------
# Signal Rider — Game HUD
# ---------------------------------------------------------------------------
# Displays score, combo, fragment counter, speed, the Beat Circle, and owns
# the pause / run-end overlays.
# ---------------------------------------------------------------------------

@onready var score_label: Label = $TopLeft/Margin/Content/ScoreLabel
@onready var combo_container: HBoxContainer = $TopLeft/Margin/Content/ComboContainer
@onready var combo_value: Label = $TopLeft/Margin/Content/ComboContainer/ComboValue
@onready var signal_bar: ProgressBar = $TopRight/FragmentsCard/Margin/Content/SignalBar
@onready var signal_text: Label = $TopRight/FragmentsCard/Margin/Content/Header/SignalText
@onready var speed_value: Label = $TopRight/SpeedCard/Margin/Row/SpeedValue
@onready var beat_circle: Control = $BottomCenter/BeatCircle

var _pause_menu: Control = null
var _game_over_menu: Control = null

@export var pause_menu_scene: PackedScene = preload("res://src/ui/menus/pause_menu.tscn")
@export var game_over_scene: PackedScene = preload("res://src/ui/menus/game_over.tscn")

var _score: int = 0
var _combo: int = 0
var _max_combo: int = 0
var _fragments_collected: int = 0
var _fragments_total: int = 0

var _signal_system: Node = null
var _bike: Node = null
var _vignette: TextureRect = null
var _popup_label: Label = null
var _tuck_label: Label = null
var _hit_flash: float = 0.0
var _popup_t: float = 0.0
var _popup_duration: float = 0.9

const HIT_FLASH_TIME: float = 0.45
const GAME_THEME := preload("res://src/ui/themes/game_theme.tres")

signal pause_requested
signal retry_requested
signal main_menu_requested
signal level_select_requested

func _ready() -> void:
	# Apply saved settings now that the gameplay nodes exist.
	SettingsStore.apply_audio(get_tree())
	SettingsStore.apply_gameplay(get_tree())

	var rewards = get_node_or_null("/root/Main/RhythmRewards")
	if rewards != null:
		rewards.score_changed.connect(_on_score_changed)
		rewards.combo_changed.connect(_on_combo_changed)
		rewards.perfect_hit.connect(_on_perfect_hit)

	_signal_system = get_node_or_null("/root/Main/SignalSystem")
	if _signal_system != null:
		_signal_system.signal_collected.connect(_on_signal_collected)
		_signal_system.signal_spawned.connect(_on_signal_spawned)
		if _signal_system.has_signal("fragments_reset"):
			_signal_system.fragments_reset.connect(func() -> void:
				_fragments_collected = 0
				_fragments_total = 0
				_update_signal_display())
		if _signal_system.has_signal("near_miss"):
			_signal_system.near_miss.connect(_on_near_miss)
		_fragments_collected = _signal_system.get_collected_count()
		_fragments_total = _signal_system.get_total_count()
		_update_signal_display()

	_bike = get_node_or_null("/root/Main/Bike")
	if _bike != null:
		if _bike.has_signal("crashed"):
			_bike.crashed.connect(_on_bike_crashed)
		if _bike.has_signal("stunned"):
			_bike.stunned.connect(_on_bike_stunned)
		if _bike.has_signal("tuck_changed"):
			_bike.tuck_changed.connect(_on_tuck_changed)

	var game_manager = get_node_or_null("/root/Main/GameManager")
	if game_manager != null:
		game_manager.game_over.connect(_on_game_over)

	_build_feedback_ui()
	set_process_input(true)
	combo_container.visible = false
	_update_speed()

func _process(delta: float) -> void:
	_update_speed()
	_update_feedback(delta)

func _unhandled_input(event: InputEvent) -> void:
	if GameLoader.holding:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _game_over_menu != null or _pause_menu != null:
				return
			_toggle_pause()
			get_viewport().set_input_as_handled()

func _toggle_pause() -> void:
	if _pause_menu != null:
		return
	_pause_menu = pause_menu_scene.instantiate() as Control
	_pause_menu.resume_requested.connect(_on_pause_resume)
	_pause_menu.restart_requested.connect(_on_pause_restart)
	_pause_menu.main_menu_requested.connect(_on_pause_main_menu)
	_pause_menu.level_select_requested.connect(func() -> void:
		_pause_menu = null
		level_select_requested.emit())
	add_child(_pause_menu)

func _on_pause_resume() -> void:
	_pause_menu = null

func _on_pause_restart() -> void:
	_pause_menu = null
	retry_requested.emit()

func _on_pause_main_menu() -> void:
	_pause_menu = null
	main_menu_requested.emit()

func _on_game_over(stats: Dictionary) -> void:
	if _game_over_menu != null:
		return
	_game_over_menu = game_over_scene.instantiate() as Control
	_game_over_menu.retry_requested.connect(_on_game_over_retry)
	_game_over_menu.main_menu_requested.connect(_on_game_over_main_menu)
	_game_over_menu.level_select_requested.connect(func() -> void:
		_game_over_menu = null
		level_select_requested.emit())
	add_child(_game_over_menu)
	_game_over_menu.set_stats(stats)

func _on_game_over_retry() -> void:
	_game_over_menu = null
	retry_requested.emit()

func _on_game_over_main_menu() -> void:
	_game_over_menu = null
	main_menu_requested.emit()

# Score/Combo callbacks
func _on_score_changed(score: int) -> void:
	_score = score
	score_label.text = _format_number(score)

func _on_combo_changed(combo: int) -> void:
	_combo = combo
	if combo > 0:
		combo_container.visible = true
		combo_value.text = str(combo)
		if combo > _max_combo:
			_max_combo = combo
	else:
		combo_container.visible = false

func _on_perfect_hit() -> void:
	pass

# Fragment callbacks
func _on_signal_collected() -> void:
	_fragments_collected += 1
	_update_signal_display()

func _on_signal_spawned() -> void:
	_fragments_total += 1
	_update_signal_display()

func _update_signal_display() -> void:
	signal_bar.max_value = max(_fragments_total, 1)
	signal_bar.value = _fragments_collected
	signal_text.text = "%d / %d" % [_fragments_collected, _fragments_total]

func _update_speed() -> void:
	var bike = get_node_or_null("/root/Main/Bike")
	if bike != null and bike.has_method("get_speed"):
		var kmh := float(bike.get_speed()) * 3.6
		speed_value.text = "%.0f km/h" % kmh
		if kmh < 15.0:
			speed_value.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42, 1.0))
		elif kmh < 25.0:
			speed_value.add_theme_color_override("font_color", Color(1.0, 0.80, 0.42, 1.0))
		else:
			speed_value.add_theme_color_override("font_color", Color(0.35, 0.94, 1.0, 1.0))

# Feedback overlays (visual only)
func _build_feedback_ui() -> void:
	# Red edge vignette shown briefly on crash/stun. Inserted behind the rest
	# of the HUD so labels stay readable over it.
	_vignette = TextureRect.new()
	_vignette.name = "DamageVignette"
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.texture = _make_vignette_texture()
	_vignette.modulate.a = 0.0
	_vignette.visible = false
	add_child(_vignette)
	move_child(_vignette, 0)

	# Near-miss popup, floats up and fades.
	_popup_label = Label.new()
	_popup_label.name = "NearMissPopup"
	_popup_label.anchor_left = 0.0
	_popup_label.anchor_right = 1.0
	_popup_label.anchor_top = 0.62
	_popup_label.anchor_bottom = 0.62
	_popup_label.offset_top = -24.0
	_popup_label.offset_bottom = 24.0
	_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_popup_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_popup_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup_label.theme = GAME_THEME
	_popup_label.theme_type_variation = &"title"
	_popup_label.add_theme_font_size_override("font_size", 30)
	_popup_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.43))
	_popup_label.add_theme_color_override("font_outline_color", Color(0.063, 0.024, 0.11, 0.9))
	_popup_label.add_theme_constant_override("outline_size", 7)
	_popup_label.visible = false
	_popup_label.modulate.a = 0.0
	add_child(_popup_label)

	# Small "TUCKED" indicator at the bottom center while tucking.
	_tuck_label = Label.new()
	_tuck_label.name = "TuckIndicator"
	_tuck_label.anchor_left = 0.5
	_tuck_label.anchor_right = 0.5
	_tuck_label.anchor_top = 1.0
	_tuck_label.anchor_bottom = 1.0
	_tuck_label.offset_left = -70.0
	_tuck_label.offset_right = 70.0
	_tuck_label.offset_top = -66.0
	_tuck_label.offset_bottom = -34.0
	_tuck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tuck_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tuck_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tuck_label.text = "TUCKED"
	_tuck_label.theme = GAME_THEME
	_tuck_label.theme_type_variation = &"tagline"
	_tuck_label.add_theme_font_size_override("font_size", 16)
	_tuck_label.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0, 1.0))
	_tuck_label.add_theme_color_override("font_outline_color", Color(0.063, 0.024, 0.11, 0.92))
	_tuck_label.add_theme_constant_override("outline_size", 6)
	_tuck_label.visible = false
	add_child(_tuck_label)

func _make_vignette_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.58, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.9, 0.05, 0.02, 0.0),
		Color(0.9, 0.05, 0.02, 0.0),
		Color(0.9, 0.05, 0.02, 0.9),
	])
	var texture := GradientTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 1.0)
	return texture

func _update_feedback(delta: float) -> void:
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta / HIT_FLASH_TIME)
		if _vignette != null:
			_vignette.modulate.a = _hit_flash * _hit_flash * 0.9
			_vignette.visible = _hit_flash > 0.0
	if _popup_t > 0.0:
		_popup_t = maxf(0.0, _popup_t - delta)
		if _popup_label != null:
			var k := _popup_t / _popup_duration
			var rise := (1.0 - k) * 22.0
			_popup_label.offset_top = -24.0 - rise
			_popup_label.offset_bottom = 24.0 - rise
			_popup_label.modulate.a = clampf(k / 0.35, 0.0, 1.0)
			if _popup_t <= 0.0:
				_popup_label.visible = false

func _on_bike_crashed(_collider: Node) -> void:
	_flash_hit()

func _on_bike_stunned(_seconds: float) -> void:
	_flash_hit()

func _flash_hit() -> void:
	_hit_flash = 1.0
	if _vignette != null:
		_vignette.visible = true
		_vignette.modulate.a = 0.9

func _on_tuck_changed(tucking: bool) -> void:
	if _tuck_label != null:
		_tuck_label.visible = tucking

func _on_near_miss() -> void:
	var pct := 15
	if _signal_system != null:
		var refill = _signal_system.get("near_miss_refill")
		if refill != null:
			pct = roundi(float(refill))
	show_popup("NEAR MISS +%d%%" % pct, Color(1.0, 0.86, 0.35))

func show_popup(text: String, color: Color = Color.WHITE) -> void:
	if _popup_label == null:
		return
	_popup_label.text = text
	_popup_label.add_theme_color_override("font_color", color)
	_popup_label.modulate.a = 1.0
	_popup_label.visible = true
	_popup_duration = 0.9
	_popup_t = _popup_duration

func show_message(text: String, duration: float = 2.0) -> void:
	var message := get_node_or_null("CenterMessage") as Label
	if message == null:
		return
	message.text = text
	message.visible = true
	await get_tree().create_timer(duration).timeout
	message.visible = false

func _format_number(number: int) -> String:
	var text := str(number)
	var result := ""
	for i in range(text.length()):
		if i > 0 and (text.length() - i) % 3 == 0:
			result += ","
		result += text[i]
	return result

func get_max_combo() -> int:
	return _max_combo

func get_score() -> int:
	return _score
