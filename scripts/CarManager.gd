extends Node3D
class_name CarManager

signal vehicle_state_changed(in_car: bool, car_name: String)

@export var world_manager_path: NodePath
@export var player_path: NodePath
@export var mobile_controls_path: NodePath

var _world_mgr: WorldManager
var _player: PlayerController
var _mobile: MobileControls

var driveable_cars: Array[VehicleController] = []
var traffic_cars: Array[VehicleController] = []
var active_car: VehicleController = null
var _spawned: bool = false

# All 10 driveable cars staged at scenic street spots in Putilkovo (several right near default spawn!)
const DRIVEABLE_SPECS := [
	{"glb": "res://assets/cars/car_10_futuristic_coupe.glb",      "name": "Футуристический гиперкар", "spd": 44.0, "bus": false, "pos": Vector3(346.0, 52.0, -402.0), "yaw": 0.65},
	{"glb": "res://assets/cars/car_09_police_patrol.glb",         "name": "Патрульный автомобиль",    "spd": 32.0, "bus": false, "pos": Vector3(334.0, 52.0, -406.0), "yaw": 0.65},
	{"glb": "res://assets/cars/car_03_moscow_taxi.glb",           "name": "Московское такси",         "spd": 28.0, "bus": false, "pos": Vector3(354.0, 52.0, -412.0), "yaw": 0.65},
	{"glb": "res://assets/cars/car_04_red_crossover.glb",         "name": "Красный кроссовер",        "spd": 28.0, "bus": false, "pos": Vector3(328.0, 52.0, -394.0), "yaw": -2.48},
	{"glb": "res://assets/cars/car_05_black_executive_suv.glb",   "name": "Чёрный внедорожник",       "spd": 29.0, "bus": false, "pos": Vector3(362.0, 52.0, -422.0), "yaw": 0.65},
	{"glb": "res://assets/cars/car_01_silver_sedan.glb",          "name": "Серебристый седан",        "spd": 27.0, "bus": false, "pos": Vector3(452.0, 44.0, -552.0), "yaw": 0.65},
	{"glb": "res://assets/cars/car_02_white_city_sedan.glb",      "name": "Белый городской седан",    "spd": 26.0, "bus": false, "pos": Vector3(470.0, 52.0, -812.0), "yaw": -0.72},
	{"glb": "res://assets/cars/car_06_graphite_business_sedan.glb","name": "Бизнес-седан графит",     "spd": 30.0, "bus": false, "pos": Vector3(162.0, 52.0, -162.0), "yaw": 0.75},
	{"glb": "res://assets/cars/car_07_white_delivery_van.glb",    "name": "Фургон доставки",          "spd": 23.0, "bus": false, "pos": Vector3(388.0, 42.0, 50.0),   "yaw": -0.75},
	{"glb": "res://assets/cars/car_08_city_bus.glb",              "name": "Городской автобус",        "spd": 22.0, "bus": true,  "pos": Vector3(392.0, 42.0, -788.0), "yaw": 0.72},
]

# Clean road-loop waypoints along Putilkovskoye Shosse for lightweight AI cruising traffic
const TRAFFIC_LOOP: Array[Vector3] = [
	Vector3(340.0, 50.0, -370.0),
	Vector3(410.0, 46.0, -455.0),
	Vector3(468.0, 44.0, -540.0),
	Vector3(500.0, 48.0, -680.0),
	Vector3(465.0, 52.0, -795.0),
	Vector3(405.0, 45.0, -745.0),
	Vector3(375.0, 46.0, -580.0),
	Vector3(315.0, 50.0, -430.0),
]

func _ready() -> void:
	_world_mgr = get_node_or_null(world_manager_path) as WorldManager
	_player = get_node_or_null(player_path) as PlayerController
	_mobile = get_node_or_null(mobile_controls_path) as MobileControls

	if _world_mgr != null:
		_world_mgr.scene_loaded.connect(_on_world_loaded)
	call_deferred("_spawn_all_cars")

func _on_world_loaded(_mode: String) -> void:
	call_deferred("_respawn_all_cars")

func _respawn_all_cars() -> void:
	if active_car != null:
		exit_current_car()
	for c in driveable_cars:
		if is_instance_valid(c):
			c.queue_free()
	for t in traffic_cars:
		if is_instance_valid(t):
			t.queue_free()
	driveable_cars.clear()
	traffic_cars.clear()
	_spawned = false
	_spawn_all_cars()

func _spawn_all_cars() -> void:
	if _spawned:
		return
	_spawned = true

	# 1. Spawn all 10 driveable cars grounded via WorldManager raycast
	for i in range(DRIVEABLE_SPECS.size()):
		var spec: Dictionary = DRIVEABLE_SPECS[i]
		var car := VehicleController.new()
		car.name = "DriveableCar_%02d" % (i + 1)
		car.setup(spec["glb"], spec["name"], float(spec["spd"]), bool(spec["bus"]), _world_mgr, _mobile, _player)
		car.exit_requested.connect(_on_car_exit_requested)
		add_child(car)

		var p: Vector3 = spec["pos"]
		var gy := p.y
		if _world_mgr != null:
			gy = _world_mgr.find_ground_y(p.x, p.z, p.y)
		car.global_position = Vector3(p.x, gy + 0.15, p.z)
		car.rotation.y = float(spec["yaw"])
		driveable_cars.append(car)

	# 2. Spawn 8 lightweight AI cruising traffic cars evenly spaced along the loop
	if _world_mgr != null and _world_mgr.current_mode == "full":
		var ai_models := [
			"res://assets/cars/car_01_silver_sedan.glb",
			"res://assets/cars/car_02_white_city_sedan.glb",
			"res://assets/cars/car_03_moscow_taxi.glb",
			"res://assets/cars/car_04_red_crossover.glb",
			"res://assets/cars/car_05_black_executive_suv.glb",
			"res://assets/cars/car_06_graphite_business_sedan.glb",
			"res://assets/cars/car_07_white_delivery_van.glb",
			"res://assets/cars/car_09_police_patrol.glb",
		]
		for i in range(ai_models.size()):
			var ai := VehicleController.new()
			ai.name = "TrafficCar_%02d" % (i + 1)
			ai.is_ai_traffic = true
			var wps: Array[Vector3] = []
			for k in range(TRAFFIC_LOOP.size()):
				var wp := TRAFFIC_LOOP[(i + k) % TRAFFIC_LOOP.size()]
				var wy := _world_mgr.find_ground_y(wp.x, wp.z, wp.y)
				wps.append(Vector3(wp.x, wy + 0.15, wp.z))
			ai.ai_waypoints = wps
			ai.setup(ai_models[i], "Трафик", 11.5 + float(i % 3) * 1.4, false, _world_mgr, null, _player)
			add_child(ai)
			ai.global_position = wps[0]
			var nxt := wps[1] - wps[0]
			ai.rotation.y = atan2(nxt.x, nxt.z)
			traffic_cars.append(ai)

func find_nearest_driveable_car(pos: Vector3, max_dist: float = 4.8) -> VehicleController:
	var best: VehicleController = null
	var best_d := max_dist
	for car in driveable_cars:
		if not is_instance_valid(car):
			continue
		var d := car.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = car
	return best

func enter_car(car: VehicleController) -> void:
	if car == null or active_car != null:
		return
	active_car = car
	if _player != null:
		_player.set_in_vehicle(true)
	car.set_driven(true)
	if _mobile != null:
		_mobile.set_context("car")
	vehicle_state_changed.emit(true, car.car_display_name)

func exit_current_car() -> void:
	if active_car == null:
		return
	var car := active_car
	active_car = null
	car.set_driven(false)
	var exit_pos := car.get_driver_exit_pos()
	if _player != null:
		_player.global_position = exit_pos
		_player.set_in_vehicle(false)
	if _mobile != null:
		_mobile.set_context("foot", true)
	vehicle_state_changed.emit(false, "")

func _on_car_exit_requested(_car: VehicleController) -> void:
	exit_current_car()

func set_camera_far(far_dist: float) -> void:
	for c in driveable_cars:
		if is_instance_valid(c):
			c.set_camera_far(far_dist)
