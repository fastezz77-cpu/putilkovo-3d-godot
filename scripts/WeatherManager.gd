extends Node3D
class_name WeatherManager

enum WeatherType { CLEAR, CLOUDY, FOG, RAIN, STORM, SNOW }

@export var time_manager_path: NodePath
@export var world_manager_path: NodePath
@export var camera_path: NodePath

var current_weather: WeatherType = WeatherType.CLEAR
var manual_fog_boost: float = 0.0

var _time_mgr: TimeOfDayManager
var _world_mgr: WorldManager
var _fallback_cam: Camera3D

var _rain_particles: GPUParticles3D
var _snow_particles: GPUParticles3D

var _cloudiness: float = 0.0
var _darkness: float = 0.0
var _wetness: float = 0.0
var _fog_density: float = 0.00028

var _target_cloudiness: float = 0.0
var _target_darkness: float = 0.0
var _target_wetness: float = 0.0
var _target_fog_density: float = 0.00028

var _lightning_timer: float = 4.0
var _lightning_flash: float = 0.0

func _ready() -> void:
	_time_mgr = get_node_or_null(time_manager_path) as TimeOfDayManager
	_world_mgr = get_node_or_null(world_manager_path) as WorldManager
	_fallback_cam = get_node_or_null(camera_path) as Camera3D

	_create_weather_particles()
	set_weather(WeatherType.CLEAR)

func _create_weather_particles() -> void:
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "RainParticles"
	_rain_particles.amount = 1400
	_rain_particles.lifetime = 1.15
	_rain_particles.emitting = false
	_rain_particles.visibility_aabb = AABB(Vector3(-45, -40, -45), Vector3(90, 80, 90))

	var rain_proc := ParticleProcessMaterial.new()
	rain_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rain_proc.emission_box_extents = Vector3(32.0, 2.0, 32.0)
	rain_proc.direction = Vector3(0.08, -1.0, 0.05)
	rain_proc.spread = 3.0
	rain_proc.initial_velocity_min = 28.0
	rain_proc.initial_velocity_max = 38.0
	rain_proc.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_particles.process_material = rain_proc

	var rain_mesh := BoxMesh.new()
	rain_mesh.size = Vector3(0.03, 0.95, 0.03)
	var rain_mat := StandardMaterial3D.new()
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.albedo_color = Color(0.75, 0.85, 0.98, 0.38)
	rain_mesh.material = rain_mat
	_rain_particles.draw_pass_1 = rain_mesh
	add_child(_rain_particles)

	_snow_particles = GPUParticles3D.new()
	_snow_particles.name = "SnowParticles"
	_snow_particles.amount = 1200
	_snow_particles.lifetime = 5.5
	_snow_particles.emitting = false
	_snow_particles.visibility_aabb = AABB(Vector3(-50, -45, -50), Vector3(100, 90, 100))

	var snow_proc := ParticleProcessMaterial.new()
	snow_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	snow_proc.emission_box_extents = Vector3(38.0, 4.0, 38.0)
	snow_proc.direction = Vector3(0.2, -1.0, 0.15)
	snow_proc.spread = 18.0
	snow_proc.initial_velocity_min = 3.0
	snow_proc.initial_velocity_max = 6.0
	snow_proc.gravity = Vector3(0.4, -0.8, 0.2)
	snow_proc.turbulence_enabled = true
	snow_proc.turbulence_noise_strength = 1.6
	_snow_particles.process_material = snow_proc

	var snow_mesh := BoxMesh.new()
	snow_mesh.size = Vector3(0.11, 0.11, 0.11)
	var snow_mat := StandardMaterial3D.new()
	snow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.albedo_color = Color(0.95, 0.97, 1.0, 0.82)
	snow_mesh.material = snow_mat
	_snow_particles.draw_pass_1 = snow_mesh
	add_child(_snow_particles)

func set_weather(w: WeatherType) -> void:
	current_weather = w
	match w:
		WeatherType.CLEAR:
			_target_cloudiness = 0.0
			_target_darkness = 0.0
			_target_wetness = 0.0
			_target_fog_density = 0.00028
			_rain_particles.emitting = false
			_snow_particles.emitting = false
		WeatherType.CLOUDY:
			_target_cloudiness = 0.72
			_target_darkness = 0.28
			_target_wetness = 0.08
			_target_fog_density = 0.00055
			_rain_particles.emitting = false
			_snow_particles.emitting = false
		WeatherType.FOG:
			_target_cloudiness = 0.65
			_target_darkness = 0.25
			_target_wetness = 0.22
			_target_fog_density = 0.0042
			_rain_particles.emitting = false
			_snow_particles.emitting = false
		WeatherType.RAIN:
			_target_cloudiness = 0.88
			_target_darkness = 0.52
			_target_wetness = 0.92
			_target_fog_density = 0.0014
			_rain_particles.amount = 1400
			_rain_particles.emitting = true
			_snow_particles.emitting = false
		WeatherType.STORM:
			_target_cloudiness = 1.0
			_target_darkness = 0.78
			_target_wetness = 1.0
			_target_fog_density = 0.0022
			_rain_particles.amount = 2400
			_rain_particles.emitting = true
			_snow_particles.emitting = false
			_lightning_timer = randf_range(2.5, 6.0)
		WeatherType.SNOW:
			_target_cloudiness = 0.78
			_target_darkness = 0.22
			_target_wetness = 0.15
			_target_fog_density = 0.0018
			_rain_particles.emitting = false
			_snow_particles.emitting = true

func set_manual_fog_boost(val: float) -> void:
	manual_fog_boost = clampf(val, 0.0, 1.0)

func _process(delta: float) -> void:
	# Always follow the currently active camera (Player 3rd-person OR Free-Fly Drone!)
	var active_cam := get_viewport().get_camera_3d()
	if active_cam == null:
		active_cam = _fallback_cam
	if active_cam != null:
		var pos := active_cam.global_position + Vector3(0.0, 24.0, 0.0)
		_rain_particles.global_position = pos
		_snow_particles.global_position = pos

	var rate := minf(delta * 2.5, 1.0)
	_cloudiness = lerpf(_cloudiness, _target_cloudiness, rate)
	_darkness = lerpf(_darkness, _target_darkness, rate)
	_wetness = lerpf(_wetness, _target_wetness, rate)

	var combined_fog := _target_fog_density + manual_fog_boost * 0.008
	_fog_density = lerpf(_fog_density, combined_fog, rate)

	if current_weather == WeatherType.STORM:
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			_lightning_flash = 1.0
			_lightning_timer = randf_range(3.5, 9.5)
	_lightning_flash = maxf(_lightning_flash - delta * 4.2, 0.0)

	if _time_mgr != null:
		_time_mgr.set_weather_modifiers(_cloudiness, _darkness, _fog_density, _lightning_flash)
	if _world_mgr != null:
		_world_mgr.set_wetness(_wetness)
