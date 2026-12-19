extends Node
class_name EnvironmentSystem

# ---------------------------------------------------------------------------
# Signal Rider — Environment shifts (Gameplay Events, Phase 4)
# ---------------------------------------------------------------------------
# The look of the world is a pure function of the song beat:
#
#   look(beat) = start with the level's environment, then for each shift in
#   beat order either apply it fully (beat >= its end), blend towards it
#   (beat inside its transition) or stop (not reached yet).
#
# Because it reads only the music clock, bike speed, crashes and obstacles can
# never move or delay a shift, and a gradual transition always takes exactly
# its configured number of beats. Nothing is reloaded: the sky, fog, sun and
# materials already in the scene are just retinted.
#
# Shift modes:
#   immediate       switch at the beat
#   gradual_after   start at the beat, finish `transition_beats` later
#   gradual_before  start `transition_beats` early, arrive exactly on the beat
# ---------------------------------------------------------------------------

signal look_changed(look: Dictionary)

var level: LevelData = null
var conductor: MusicConductor = null
var world_env: WorldEnvironment = null
var sun: DirectionalLight3D = null
var road_mat: ShaderMaterial = null
var scenery: Scenery = null
var lane_mats: Array[StandardMaterial3D] = []
var _extra_lines: Array[MeshInstance3D] = []
var sky_mat: ShaderMaterial = null
var headlight: BikeHeadlight = null
const REFRESH_FRAMES := 20
var pattern: AfricanPattern = null
var current_look: Dictionary = {}
var _shifts: Array[LevelEvent] = []
var _segs: Array = []            # the look timeline, built once: {start, end, from, to}
var _cursor: int = 0             # segments already fully passed
var _idle_frames: int = 0        # frames since the look was last applied
var _base: Dictionary = {}
var _forced_beat: float = NAN    # tests

func setup(p_level: LevelData, p_conductor: MusicConductor, scene: Node) -> void:
	level = p_level
	conductor = p_conductor
	_shifts.clear()
	for ev in level.events:
		if ev.type == "environment_shift":
			_shifts.append(ev)
	_shifts.sort_custom(func(a: LevelEvent, b: LevelEvent) -> bool: return a.beat < b.beat)
	_base = EnvironmentPresets.get_preset(level.environment)
	_build_timeline()
	_bind_scene(scene)
	apply_look(_base)

## Own copies of the scene's resources, so a shift never leaks into the shared
## scene file or the next run.
func _bind_scene(scene: Node) -> void:
	world_env = scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env != null and world_env.environment != null:
		world_env.environment = world_env.environment.duplicate(true)
		world_env.environment.fog_sky_affect = 0.0   # the sky has its own gradient
		sky_mat = StylizedSky.install(world_env)
	sun = scene.get_node_or_null("Sun") as DirectionalLight3D
	var mesh := scene.get_node_or_null("Track/TrackMesh") as MeshInstance3D
	if mesh != null:
		var m := mesh.get_surface_override_material(0) as ShaderMaterial
		if m != null:
			road_mat = m.duplicate()
			mesh.set_surface_override_material(0, road_mat)
	# Neon African pattern: a faint backdrop ring on the horizon, not the road.
	pattern = AfricanPattern.new()
	pattern.name = "AfricanPattern"
	add_child(pattern)
	for lane_line in ["LeftLaneLine", "RightLaneLine"]:
		var lm := scene.get_node_or_null("Track/LaneGuides/" + lane_line) as MeshInstance3D
		if lm != null:
			var mat := lm.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				var own := mat.duplicate() as StandardMaterial3D
				own.emission_enabled = true
				lm.set_surface_override_material(0, own)
				lane_mats.append(own)
	_add_lane_lights(scene)
	var bike := scene.get_node_or_null("Bike") as Bike
	if bike != null:
		headlight = BikeHeadlight.new()
		headlight.name = "Headlight"
		headlight.setup(bike)

## Neon mode outlines the road: a glowing line on each edge, next to the two
## lane dividers that already exist. Nothing glows down the middle of a lane.
func _add_lane_lights(scene: Node) -> void:
	var template := scene.get_node_or_null("Track/LaneGuides/LeftLaneLine") as MeshInstance3D
	if template == null:
		return
	for side in [-1.0, 1.0]:
		var line := MeshInstance3D.new()
		line.mesh = template.mesh
		line.transform = template.transform
		line.position.x = side * 5.1
		line.scale.x = 1.5
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.emission_enabled = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line.material_override = mat
		line.visible = false
		template.get_parent().add_child(line)
		_extra_lines.append(line)
		lane_mats.append(mat)

# --- evaluation ----------------------------------------------------------------

func handle(_ev: LevelEvent, _phase: String) -> void:
	pass   # the look is derived from the beat every frame; nothing to do here

func _process(_delta: float) -> void:
	var beat := _forced_beat
	if is_nan(beat):
		if conductor == null or not conductor.playing:
			return
		beat = conductor.get_beat_position()
	var look := look_at_beat(beat)
	# Between shifts the look is the same dictionary every frame, so there is
	# nothing to apply. It is still refreshed now and then so objects that
	# appeared later (ramps, road edges) pick it up.
	_idle_frames += 1
	if is_same(look, current_look) and _idle_frames < REFRESH_FRAMES:
		return
	_idle_frames = 0
	apply_look(look)

## Work out every shift's start, end and the looks on either side of it once.
func _build_timeline() -> void:
	_segs.clear()
	_cursor = 0
	var current := _base
	for ev in _shifts:
		var target := EnvironmentPresets.get_preset(String(ev.params.get("preset", "neon")))
		var tb := maxf(float(ev.params.get("transition_beats", 0.0)), 0.0)
		var mode := String(ev.params.get("mode", "immediate"))
		var start := ev.beat
		var end := ev.beat
		if tb > 0.0 and mode == "gradual_after":
			end = ev.beat + tb
		elif tb > 0.0 and mode == "gradual_before":
			start = ev.beat - tb
		_segs.append({"start": start, "end": end, "from": current, "to": target})
		current = target

## The look at a song beat. Pure: depends only on the shifts and the beat.
func look_at_beat(beat: float) -> Dictionary:
	# Resume from the last segment passed; the beat normally only moves forward.
	if _cursor > 0 and beat < float(_segs[_cursor - 1]["end"]):
		_cursor = 0
	var current: Dictionary = _base if _cursor == 0 else _segs[_cursor - 1]["to"]
	while _cursor < _segs.size() and beat >= float(_segs[_cursor]["end"]):
		current = _segs[_cursor]["to"]
		_cursor += 1
	if _cursor < _segs.size():
		var seg: Dictionary = _segs[_cursor]
		if beat > float(seg["start"]):
			return EnvironmentPresets.blend(current, seg["to"], (beat - float(seg["start"])) / (float(seg["end"]) - float(seg["start"])))
	return current

func apply_look(look: Dictionary) -> void:
	current_look = look
	StylizedSky.apply(sky_mat, look)
	if world_env != null and world_env.environment != null:
		var env := world_env.environment
		var density: float = look["fog_density"]
		env.fog_enabled = density > 0.0001
		env.fog_light_color = look["fog_color"]
		env.fog_density = density
		env.glow_enabled = float(look["glow"]) > 0.01
		env.glow_intensity = look["glow"]
	if sun != null:
		sun.light_color = look["sun_color"]
		sun.light_energy = look["sun_energy"]
	if road_mat != null:
		road_mat.set_shader_parameter("tint", look["ground_tint"])
	if scenery != null:
		scenery.set_tint(look["ground_tint"])
		scenery.set_style(look["silhouette"])
	for m in lane_mats:
		m.albedo_color = look["lane_color"]
		m.emission = look["lane_color"]
		m.emission_energy_multiplier = look["lane_glow"]
	for line in _extra_lines:
		line.visible = float(look["lane_glow"]) > 0.05
	if headlight != null:
		headlight.set_amount(float(look["headlight"]))
	NeonRim.set_intensity(float(look["hazard_glow"]))
	var glow := float(look["lane_glow"])
	for node in get_tree().get_nodes_in_group("dirt_ramp"):
		var ramp_mat := (node as MeshInstance3D).material_override as ShaderMaterial
		ramp_mat.set_shader_parameter("tint", look["ground_tint"])
		ramp_mat.set_shader_parameter("glow", clampf(glow / 3.0, 0.0, 1.0))
	for node in get_tree().get_nodes_in_group("neon_edge"):
		var edge := node as MeshInstance3D
		edge.visible = glow > 0.05
		var emat := edge.material_override as StandardMaterial3D
		emat.albedo_color = look["lane_color"]
		emat.emission = look["lane_color"]
		emat.emission_energy_multiplier = glow
	if pattern != null:
		pattern.set_strength(float(look.get("pattern", 0.0)))
	look_changed.emit(look)
