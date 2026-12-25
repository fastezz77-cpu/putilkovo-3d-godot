extends CharacterBody3D
class_name VehicleController

signal exit_requested(vehicle: VehicleController)

var model_path: String = ""
var car_display_name: String = "Автомобиль"
var max_speed: float = 26.0
var accel_rate: float = 16.0
var brake_rate: float = 26.0
var steer_rate: float = 2.1
var is_bus: bool = false
var is_ai_traffic: bool = false
var ai_waypoints: Array[Vector3] = []

var is_driven: bool = false
var current_speed: float = 0.0

var _mobile: MobileControls
var _world_mgr: WorldManager
var _player_ref: Node3D
var _model_root: Node3D
var _cam_pivot: Node3D
var _spring_arm: SpringArm3D
var _car_cam: Camera3D

var _wheel_fl: Node3D
var _wheel_fr: Node3D
var _wheel_rl: Node3D
var _wheel_rr: Node3D
var _wheel_spin: float = 0.0
var _steer_angle: float = 0.0

var _cam_yaw_offset: float = 0.0
var _cam_pitch: float = -0.24
var _rmb_looking: bool = false
var _ai_wp_idx: int = 0

func setup(p_model_path: String, p_name: String, p_max_speed: float, p_is_bus: bool, p_world: WorldManager, p_mobile: MobileControls, p_player: Node3D) -> void:
	model_path = p_model_path
	car_display_name = p_name
	max_speed = p_max_speed
	is_bus = p_is_bus
	_world_mgr = p_world
	_mobile = p_mobile
	_player_ref = p_player

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1

	# Smooth box collider sized cleanly for sedans/SUVs vs city bus
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	if is_bus:
		box.size = Vector3(2.8, 3.1, 10.4)
		col.position = Vector3(0.0, 1.55, 0.0)
	else:
		box.size = Vector3(1.95, 1.55, 4.55)
		col.position = Vector3(0.0, 0.80, 0.0)
	col.shape = box
	add_child(col)

	_model_root = Node3D.new()
	_model_root.name = "CarModel"
	add_child(_model_root)
	_load_car_glb()

	# Smooth chase camera (car forward is +Z, so CameraPivot.rotation.y = PI places SpringArm behind at -Z!)
	if not is_ai_traffic:
		_cam_pivot = Node3D.new()
		_cam_pivot.name = "ChaseCamPivot"
		_cam_pivot.position = Vector3(0.0, 3.1 if is_bus else 2.0, 0.0)
		_cam_pivot.rotation = Vector3(_cam_pitch, PI, 0.0)
		add_child(_cam_pivot)

		_spring_arm = SpringArm3D.new()
		_spring_arm.spring_length = 10.2 if is_bus else 6.4
		_spring_arm.margin = 0.35
		_spring_arm.collision_mask = 1
		_spring_arm.add_excluded_object(get_rid())
		_cam_pivot.add_child(_spring_arm)

		_car_cam = Camera3D.new()
		_car_cam.fov = 72.0
		_car_cam.near = 0.25
		_car_cam.far = 1800.0
		_car_cam.current = false
		_spring_arm.add_child(_car_cam)

func _load_car_glb() -> void:
	if model_path == "" or not ResourceLoader.exists(model_path):
		push_error("Car GLB not found: " + model_path)
		return
	var packed := ResourceLoader.load(model_path) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	_model_root.add_child(inst)
	_find_wheels_recursive(inst)

func _find_wheels_recursive(node: Node) -> void:
	if node is Node3D:
		var n := node.name
		if n.begins_with("Wheel_FL"):
			_wheel_fl = node as Node3D
		elif n.begins_with("Wheel_FR"):
			_wheel_fr = node as Node3D
		elif n.begins_with("Wheel_RL"):
			_wheel_rl = node as Node3D
		elif n.begins_with("Wheel_RR"):
			_wheel_rr = node as Node3D
	for c in node.get_children():
		_find_wheels_recursive(c)

func set_driven(driven: bool) -> void:
	is_driven = driven
	if _car_cam != null:
		_car_cam.current = driven
	if not driven:
		_rmb_looking = false

func set_camera_far(far_dist: float) -> void:
	if _car_cam != null:
		_car_cam.far = far_dist

func get_driver_exit_pos() -> Vector3:
	# Left driver door is at local +X (+1.9m for cars, +2.3m for bus)
	var offset_x := 2.35 if is_bus else 1.85
	var pos := global_position + global_transform.basis.x * offset_x
	if _world_mgr != null:
		pos.y = _world_mgr.find_ground_y(pos.x, pos.z, global_position.y) + 0.15
	return pos

func _unhandled_input(event: InputEvent) -> void:
	if not is_driven or is_ai_traffic:
		return
	if event.is_action_pressed("interact"):
		exit_requested.emit(self)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_looking = mb.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _rmb_looking else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _rmb_looking:
		var mm := event as InputEventMouseMotion
		_cam_yaw_offset -= mm.relative.x * 0.0028
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.0025, -0.85, 0.25)

func _physics_process(delta: float) -> void:
	if is_ai_traffic:
		_process_ai_traffic(delta)
		return

	if not is_driven:
		# Parked car: gently damp to full stop + gravity
		current_speed = lerpf(current_speed, 0.0, minf(delta * 5.0, 1.0))
		if not is_on_floor():
			velocity.y -= 20.0 * delta
		else:
			velocity.y = 0.0
		var fwd_p := global_transform.basis.z
		velocity.x = fwd_p.x * current_speed
		velocity.z = fwd_p.z * current_speed
		if absf(current_speed) > 0.05 or not is_on_floor():
			move_and_slide()
		return

	# Check mobile exit button
	if _mobile != null and _mobile.enabled:
		if _mobile.consume_interact():
			exit_requested.emit(self)
			return
		var ld := _mobile.consume_look_delta()
		if ld.length_squared() > 0.01:
			_cam_yaw_offset -= ld.x * 0.004
			_cam_pitch = clampf(_cam_pitch - ld.y * 0.003, -0.85, 0.25)

	# Gather throttle, brake, steer, boost, handbrake (PC + Mobile)
	var throttle := 0.0
	if Input.is_action_pressed("move_forward") or (_mobile != null and _mobile.btn_gas_held):
		throttle += 1.0
	if Input.is_action_pressed("move_back") or (_mobile != null and _mobile.btn_brake_held):
		throttle -= 1.0
	if _mobile != null and _mobile.enabled and absf(_mobile.move_vec.y) > 0.2 and throttle == 0.0:
		throttle = -_mobile.move_vec.y

	var steer_in := 0.0
	if Input.is_action_pressed("move_left"):
		steer_in += 1.0
	if Input.is_action_pressed("move_right"):
		steer_in -= 1.0
	if _mobile != null and _mobile.enabled and absf(_mobile.move_vec.x) > 0.08:
		steer_in = clampf(-_mobile.move_vec.x, -1.0, 1.0)

	var boosting := Input.is_action_pressed("sprint") or (_mobile != null and _mobile.btn_boost_held)
	var handbrake := Input.is_action_pressed("jump")

	var eff_max := max_speed * (1.35 if boosting else 1.0)
	if handbrake:
		current_speed = lerpf(current_speed, 0.0, minf(delta * 4.5, 1.0))
	elif throttle > 0.05:
		if current_speed < -0.5:
			current_speed = minf(0.0, current_speed + brake_rate * delta)
		else:
			current_speed = minf(eff_max, current_speed + accel_rate * (1.4 if boosting else 1.0) * throttle * delta)
	elif throttle < -0.05:
		if current_speed > 0.5:
			current_speed = maxf(0.0, current_speed - brake_rate * delta)
		else:
			current_speed = maxf(-max_speed * 0.42, current_speed + accel_rate * 0.75 * throttle * delta)
	else:
		current_speed = lerpf(current_speed, 0.0, minf(delta * 2.2, 1.0))

	# Smooth speed-sensitive steering
	_steer_angle = lerpf(_steer_angle, steer_in * 0.46, minf(delta * 9.0, 1.0))
	var spd_factor := clampf(absf(current_speed) / 7.0, 0.0, 1.0)
	var dir_sign := 1.0 if current_speed >= -0.1 else -1.0
	var drift_mult := 1.35 if handbrake else 1.0
	rotation.y += _steer_angle * steer_rate * spd_factor * drift_mult * dir_sign * delta

	var fwd := global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed
	if not is_on_floor():
		velocity.y -= 22.0 * delta
	else:
		velocity.y = -0.5

	move_and_slide()

	# Anti-void safety
	if global_position.y < -30.0:
		global_position.y = 55.0
		current_speed = 0.0

	_animate_wheels(delta)

	# Smooth chase camera follow + dynamic turbo FOV
	if _cam_pivot != null:
		if not _rmb_looking and absf(current_speed) > 1.5:
			_cam_yaw_offset = lerpf(_cam_yaw_offset, 0.0, minf(delta * 2.8, 1.0))
		_cam_pivot.rotation = Vector3(_cam_pitch, PI + _cam_yaw_offset, 0.0)
	if _car_cam != null:
		var target_fov := 84.0 if (boosting and current_speed > 12.0) else (76.0 if current_speed > 15.0 else 72.0)
		_car_cam.fov = lerpf(_car_cam.fov, target_fov, minf(delta * 6.0, 1.0))

func _process_ai_traffic(delta: float) -> void:
	if ai_waypoints.size() < 2:
		return
	var tgt := ai_waypoints[_ai_wp_idx]
	var to_tgt := tgt - global_position
	to_tgt.y = 0.0
	var dist := to_tgt.length()
	if dist < 6.0:
		_ai_wp_idx = (_ai_wp_idx + 1) % ai_waypoints.size()
		tgt = ai_waypoints[_ai_wp_idx]
		to_tgt = tgt - global_position
		to_tgt.y = 0.0

	# Pause cleanly if player is standing right in front!
	var blocked := false
	if _player_ref != null and is_instance_valid(_player_ref):
		var to_pl := _player_ref.global_position - global_position
		if to_pl.length() < 9.5 and to_pl.normalized().dot(global_transform.basis.z) > 0.55:
			blocked = true

	var desired_spd := 0.0 if blocked else max_speed
	current_speed = lerpf(current_speed, desired_spd, minf(delta * 3.5, 1.0))

	if to_tgt.length() > 0.5:
		var desired_yaw := atan2(to_tgt.x, to_tgt.z)
		var diff := angle_difference(rotation.y, desired_yaw)
		_steer_angle = clampf(diff, -0.42, 0.42)
		rotation.y = lerp_angle(rotation.y, desired_yaw, minf(delta * 3.2, 1.0))

	var fwd := global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	_animate_wheels(delta)

func _animate_wheels(delta: float) -> void:
	var r := 0.48 if is_bus else 0.34
	_wheel_spin += (current_speed * delta) / r
	if _wheel_fl != null:
		_wheel_fl.rotation = Vector3(_wheel_spin, _steer_angle, 0.0)
	if _wheel_fr != null:
		_wheel_fr.rotation = Vector3(_wheel_spin, _steer_angle, 0.0)
	if _wheel_rl != null:
		_wheel_rl.rotation = Vector3(_wheel_spin, 0.0, 0.0)
	if _wheel_rr != null:
		_wheel_rr.rotation = Vector3(_wheel_spin, 0.0, 0.0)
