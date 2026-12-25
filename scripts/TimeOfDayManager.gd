extends Node
class_name TimeOfDayManager

signal time_changed(hours: float)

@export var world_environment_path: NodePath
@export var sun_light_path: NodePath
@export var world_manager_path: NodePath

var time_hours: float = 13.5
var auto_cycle: bool = false
var cycle_speed: float = 10.0 # 1x = ~3 game-minutes per real second

var _world_env: WorldEnvironment
var _sun: DirectionalLight3D
var _world_mgr: WorldManager
var _sky_mat: ProceduralSkyMaterial

# Weather modifiers fed from WeatherManager
var _weather_cloudiness: float = 0.0
var _weather_darkness: float = 0.0
var _weather_fog_density: float = 0.00018
var _weather_lightning: float = 0.0

func _ready() -> void:
	_world_env = get_node_or_null(world_environment_path) as WorldEnvironment
	_sun = get_node_or_null(sun_light_path) as DirectionalLight3D
	_world_mgr = get_node_or_null(world_manager_path) as WorldManager

	if _world_env != null and _world_env.environment != null and _world_env.environment.sky != null:
		_sky_mat = _world_env.environment.sky.sky_material as ProceduralSkyMaterial

	_apply_lighting()

func _process(delta: float) -> void:
	if auto_cycle:
		time_hours = fmod(time_hours + delta * 0.05 * cycle_speed, 24.0)
		_apply_lighting()
		time_changed.emit(time_hours)

func set_time(hours: float) -> void:
	time_hours = fmod(hours + 24.0, 24.0)
	_apply_lighting()
	time_changed.emit(time_hours)

func set_weather_modifiers(cloudiness: float, darkness: float, fog_density: float, lightning: float) -> void:
	_weather_cloudiness = clampf(cloudiness, 0.0, 1.0)
	_weather_darkness = clampf(darkness, 0.0, 1.0)
	_weather_fog_density = maxf(fog_density, 0.0)
	_weather_lightning = clampf(lightning, 0.0, 1.0)
	_apply_lighting()

func get_night_factor() -> float:
	# Smoothly 1.0 at night (21:00..05:00), 0.0 during day (07:00..19:00)
	if time_hours >= 21.0 or time_hours <= 5.0:
		return 1.0
	if time_hours > 19.0 and time_hours < 21.0:
		return smoothstep(19.0, 21.0, time_hours)
	if time_hours > 5.0 and time_hours < 7.0:
		return 1.0 - smoothstep(5.0, 7.0, time_hours)
	return 0.0

func _apply_lighting() -> void:
	if _sun == null or _world_env == null or _world_env.environment == null:
		return

	var env := _world_env.environment
	var night_f := get_night_factor()

	# Sun elevation: peaks at 13:00 (+56 deg), sunrise ~6:00, sunset ~20:00
	var day_angle := ((time_hours - 6.0) / 14.0) * PI
	var sun_elev_deg := sin(day_angle) * 56.0
	if time_hours < 5.0 or time_hours > 21.0:
		sun_elev_deg = -25.0
	var sun_azim_deg := lerpf(-110.0, 110.0, clampf((time_hours - 6.0) / 14.0, 0.0, 1.0))

	var is_night_light := sun_elev_deg < -2.0
	if is_night_light:
		# Moonlight from elevated angle so city silhouettes read cleanly
		_sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
		_sun.light_color = Color(0.58, 0.70, 0.95).lerp(Color(0.92, 0.96, 1.0), _weather_lightning)
		var moon_energy := lerpf(0.24, 0.08, _weather_darkness) + _weather_lightning * 2.2
		_sun.light_energy = moon_energy
	else:
		_sun.rotation_degrees = Vector3(-maxf(sun_elev_deg, 3.0), sun_azim_deg, 0.0)
		var horizon_t := clampf(1.0 - (sun_elev_deg / 22.0), 0.0, 1.0)
		var sun_col := Color(1.0, 0.97, 0.91).lerp(Color(1.0, 0.56, 0.28), horizon_t)
		sun_col = sun_col.lerp(Color(0.78, 0.82, 0.88), _weather_cloudiness * 0.65)
		sun_col = sun_col.lerp(Color(0.95, 0.98, 1.0), _weather_lightning)
		_sun.light_color = sun_col

		var base_energy := clampf(sun_elev_deg / 18.0, 0.12, 1.0) * 1.45
		base_energy *= (1.0 - _weather_darkness * 0.65)
		_sun.light_energy = base_energy + _weather_lightning * 2.0

	# Sky colors
	var day_top := Color(0.18, 0.44, 0.82)
	var day_hor := Color(0.66, 0.80, 0.94)
	var sunset_top := Color(0.22, 0.24, 0.48)
	var sunset_hor := Color(0.95, 0.48, 0.24)
	var night_top := Color(0.015, 0.025, 0.06)
	var night_hor := Color(0.05, 0.07, 0.13)

	var twilight := 0.0
	if time_hours >= 5.0 and time_hours <= 8.5:
		twilight = sin(clampf((time_hours - 5.0) / 3.5, 0.0, 1.0) * PI)
	elif time_hours >= 18.0 and time_hours <= 21.5:
		twilight = sin(clampf((time_hours - 18.0) / 3.5, 0.0, 1.0) * PI)

	var sky_top := day_top.lerp(night_top, night_f).lerp(sunset_top, twilight * 0.7)
	var sky_hor := day_hor.lerp(night_hor, night_f).lerp(sunset_hor, twilight * 0.85)

	# Apply overcast / storm tinting
	var overcast_top := Color(0.32, 0.36, 0.42).lerp(Color(0.03, 0.04, 0.06), night_f)
	var overcast_hor := Color(0.55, 0.59, 0.64).lerp(Color(0.07, 0.08, 0.11), night_f)
	sky_top = sky_top.lerp(overcast_top, _weather_cloudiness)
	sky_hor = sky_hor.lerp(overcast_hor, _weather_cloudiness)

	# Lightning flash
	if _weather_lightning > 0.01:
		sky_top = sky_top.lerp(Color(0.82, 0.88, 1.0), _weather_lightning * 0.75)
		sky_hor = sky_hor.lerp(Color(0.90, 0.94, 1.0), _weather_lightning * 0.85)

	if _sky_mat != null:
		_sky_mat.sky_top_color = sky_top
		_sky_mat.sky_horizon_color = sky_hor
		_sky_mat.ground_horizon_color = sky_hor.darkened(0.25)
		_sky_mat.ground_bottom_color = sky_top.darkened(0.65)
		_sky_mat.sun_angle_max = lerpf(30.0, 8.0, _weather_cloudiness)

	env.ambient_light_color = sky_hor.lerp(Color(0.24, 0.30, 0.44), night_f)
	env.ambient_light_energy = lerpf(0.72, 0.30, night_f) * (1.0 - _weather_darkness * 0.32) + _weather_lightning * 0.9

	# Fog
	env.fog_enabled = _weather_fog_density > 0.00002
	env.fog_density = _weather_fog_density
	env.fog_light_color = sky_hor
	env.fog_aerial_perspective = 0.55

	# Drive selective apartment windows, street lamps & 3D shop signs
	if _world_mgr != null:
		_world_mgr.set_night_factor(night_f)
