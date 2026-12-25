extends Camera3D
class_name CameraController

signal speed_changed(speed: float)

var is_active: bool = false
var fly_speed: float = 45.0
var min_speed: float = 8.0
var max_speed: float = 280.0
var mouse_sensitivity: float = 0.0024

var _yaw: float = 0.0
var _pitch: float = -0.15
var _velocity: Vector3 = Vector3.ZERO
var _rmb_looking: bool = false
var _mouse_toggled: bool = false

# Calibrated Godot (Y-up) teleport presets (drone pos + street-level player pos!)
const TELEPORTS_FULL := {
	"volnaya_7": {
		"label": "Вольная ул., д. 7",
		"pos": Vector3(375.0, 122.0, -310.0),
		"player_pos": Vector3(340.0, 52.0, -395.0),
		"look": Vector3(245.0, 60.0, -445.0),
		"fly": false,
	},
	"vkusno_i_tochka": {
		"label": "Вкусно — и точка",
		"pos": Vector3(466.0, 50.0, -540.0),
		"player_pos": Vector3(458.0, 44.0, -546.0),
		"look": Vector3(435.0, 47.0, -568.0),
		"fly": false,
	},
	"rostics_tc": {
		"label": "ROSTIC'S (ТЦ)",
		"pos": Vector3(462.0, 59.0, -802.0),
		"player_pos": Vector3(464.0, 52.0, -804.0),
		"look": Vector3(489.0, 57.0, -834.0),
		"fly": false,
	},
	"novoe_tushino": {
		"label": "ЖК «Новое Тушино»",
		"pos": Vector3(155.0, 118.0, -155.0),
		"player_pos": Vector3(155.0, 52.0, -155.0),
		"look": Vector3(213.1, 60.0, -209.63),
		"fly": false,
	},
	"zhk_putilkovo": {
		"label": "ЖК «Путилково»",
		"pos": Vector3(35.0, 128.0, -520.0),
		"player_pos": Vector3(55.0, 52.0, -535.0),
		"look": Vector3(73.01, 65.0, -589.86),
		"fly": false,
	},
	"school_prostornaya": {
		"label": "Школа и детсад",
		"pos": Vector3(-145.0, 57.96, -345.0),
		"player_pos": Vector3(-145.0, 45.0, -345.0),
		"look": Vector3(-149.96, 49.52, -265.6),
		"fly": false,
	},
	"lenta_okey": {
		"label": "Гипермаркет «Лента»",
		"pos": Vector3(396.0, 52.0, 44.0),
		"player_pos": Vector3(396.0, 42.0, 44.0),
		"look": Vector3(338.13, 44.57, 98.74),
		"fly": false,
	},
	"tc_putilkovo": {
		"label": "ТЦ / Бульвар",
		"pos": Vector3(360.4, 38.6, -768.36),
		"player_pos": Vector3(380.0, 42.0, -780.0),
		"look": Vector3(422.01, 45.0, -819.18),
		"fly": false,
	},
	"aerial_overview": {
		"label": "Общий вид сверху",
		"pos": Vector3(-650.0, 720.0, 950.0),
		"player_pos": Vector3(-220.0, 260.0, 320.0),
		"look": Vector3(80.0, 60.0, -220.0),
		"fly": true,
	},
}

const TELEPORTS_HERO := {
	"street": {
		"pos": Vector3(445.9, 54.79, -840.48),
		"look": Vector3(522.2, 61.57, -817.39),
	},
}

func _ready() -> void:
	far = 1800.0
	near = 0.3
	fov = 68.0
	current = is_active
	teleport_to_key("volnaya_7")

func set_active(active: bool) -> void:
	is_active = active
	current = active
	if not active:
		_rmb_looking = false
		_mouse_toggled = false
		_velocity = Vector3.ZERO

func teleport_to_key(key: String) -> void:
	if TELEPORTS_FULL.has(key):
		var t: Dictionary = TELEPORTS_FULL[key]
		teleport_to(t["pos"], t["look"])

func teleport_to_hero_default() -> void:
	var t: Dictionary = TELEPORTS_HERO["street"]
	teleport_to(t["pos"], t["look"])

func teleport_to(pos: Vector3, look_target: Vector3) -> void:
	global_position = pos
	_velocity = Vector3.ZERO
	look_at(look_target, Vector3.UP)
	var e := rotation
	_pitch = clampf(e.x, -1.52, 1.52)
	_yaw = e.y

func _unhandled_input(event: InputEvent) -> void:
	if not is_active:
		return

	if event.is_action_pressed("toggle_mouse"):
		_mouse_toggled = not _mouse_toggled
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _mouse_toggled else Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		if _mouse_toggled or _rmb_looking:
			_mouse_toggled = false
			_rmb_looking = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_looking = mb.pressed
			if not _mouse_toggled:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _rmb_looking else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			fly_speed = clampf(fly_speed * 1.18, min_speed, max_speed)
			speed_changed.emit(fly_speed)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			fly_speed = clampf(fly_speed / 1.18, min_speed, max_speed)
			speed_changed.emit(fly_speed)

	elif event is InputEventMouseMotion and (_rmb_looking or _mouse_toggled):
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.52, 1.52)
		rotation = Vector3(_pitch, _yaw, 0.0)

func _process(delta: float) -> void:
	if not is_active:
		return

	var dir := Vector3.ZERO
	if Input.is_action_pressed("move_forward"):
		dir -= global_transform.basis.z
	if Input.is_action_pressed("move_back"):
		dir += global_transform.basis.z
	if Input.is_action_pressed("move_left"):
		dir -= global_transform.basis.x
	if Input.is_action_pressed("move_right"):
		dir += global_transform.basis.x
	if Input.is_action_pressed("move_up"):
		dir += Vector3.UP
	if Input.is_action_pressed("move_down"):
		dir -= Vector3.UP

	if dir.length_squared() > 0.0001:
		dir = dir.normalized()

	var mult := 1.0
	if Input.is_action_pressed("sprint"):
		mult = 3.0
	elif Input.is_key_pressed(KEY_ALT):
		mult = 0.25

	var target_vel := dir * fly_speed * mult
	_velocity = _velocity.lerp(target_vel, minf(delta * 10.0, 1.0))
	global_position += _velocity * delta
