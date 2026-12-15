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
var road_mat: StandardMaterial3D = null
var lane_mats: Array[StandardMaterial3D] = []
var sky_mat: ProceduralSkyMaterial = null
var current_look: Dictionary = {}
var _shifts: Array[LevelEvent] = []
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
	_bind_scene(scene)
	apply_look(_base)

## Own copies of the scene's resources, so a shift never leaks into the shared
## scene file or the next run.
func _bind_scene(scene: Node) -> void:
	world_env = scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env != null and world_env.environment != null:
		world_env.environment = world_env.environment.duplicate(true)
		var sky := world_env.environment.sky
		if sky != null:
			sky_mat = sky.sky_material as ProceduralSkyMaterial
	sun = scene.get_node_or_null("Sun") as DirectionalLight3D
	var mesh := scene.get_node_or_null("Track/TrackMesh") as MeshInstance3D
	if mesh != null:
		var m := mesh.get_surface_override_material(0) as StandardMaterial3D
		if m != null:
			road_mat = m.duplicate()
			mesh.set_surface_override_material(0, road_mat)
	for lane_line in ["LeftLaneLine", "RightLaneLine"]:
		var lm := scene.get_node_or_null("Track/LaneGuides/" + lane_line) as MeshInstance3D
		if lm != null:
			var mat := lm.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				var own := mat.duplicate() as StandardMaterial3D
				own.emission_enabled = true
				lm.set_surface_override_material(0, own)
				lane_mats.append(own)

# --- evaluation ----------------------------------------------------------------

func handle(_ev: LevelEvent, _phase: String) -> void:
	pass   # the look is derived from the beat every frame; nothing to do here

func _process(_delta: float) -> void:
	var beat := _forced_beat
	if is_nan(beat):
		if conductor == null or not conductor.playing:
			return
		beat = conductor.get_beat_position()
	apply_look(look_at_beat(beat))

## The look at a song beat. Pure: depends only on the shifts and the beat.
func look_at_beat(beat: float) -> Dictionary:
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
		if beat >= end:
			current = target
		elif beat > start:
			return EnvironmentPresets.blend(current, target, (beat - start) / (end - start))
		else:
			break
	return current

func apply_look(look: Dictionary) -> void:
	current_look = look
	if sky_mat != null:
		sky_mat.sky_top_color = look["sky_top"]
		sky_mat.sky_horizon_color = look["sky_horizon"]
		sky_mat.ground_horizon_color = look["ground_horizon"]
		sky_mat.ground_bottom_color = look["ground_bottom"]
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
		road_mat.albedo_color = look["road_color"]
	for m in lane_mats:
		m.albedo_color = look["lane_color"]
		m.emission = look["lane_color"]
		m.emission_energy_multiplier = look["lane_glow"]
	look_changed.emit(look)
