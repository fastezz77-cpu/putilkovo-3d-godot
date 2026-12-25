extends Node3D
class_name WorldManager

signal scene_loaded(mode: String)

const FULL_QUADRANT_PATHS := [
	"res://assets/putilkovo_q0.glb",
	"res://assets/putilkovo_q1.glb",
	"res://assets/putilkovo_q2.glb",
	"res://assets/putilkovo_q3.glb",
]
const HERO_SCENE_PATH := "res://assets/putilkovo_hero.glb"
const OCCLUDERS_PATH := "res://assets/occluders.json"
const FACADE_SHADER_PATH := "res://shaders/facade_day_night.gdshader"

var current_mode: String = "full"
var current_instance: Node3D = null
var batched_props_root: Node3D = null
var occluder_instance: OccluderInstance3D = null

var batched_multimesh_count: int = 0
var batched_instance_count: int = 0
var occluder_box_count: int = 0

var _facade_shader: Shader = null
var _night_shader_mats: Array[ShaderMaterial] = []
var _wet_mats: Array[Dictionary] = []
var _emissive_mats: Array[Dictionary] = []

var _small_props: Array[GeometryInstance3D] = []
var _medium_props: Array[GeometryInstance3D] = []
var _tree_chunks: Array[GeometryInstance3D] = []
var _shadow_casters: Array[MeshInstance3D] = []

var _prop_dist_scale: float = 1.0
var _shadows_enabled: bool = true
var _small_props_enabled: bool = true
var _occlusion_enabled: bool = true
var _last_night_factor: float = 0.0
var _last_wetness: float = 0.0

const RESIDENTIAL_MATS := [
	"Mat_Novoe_Tushino",
	"Mat_ZhK_Putilkovo_BeigeRed",
	"Mat_ZhK_Putilkovo_RedGrey",
	"Mat_ZhK_Putilkovo_RedWhite",
	"Mat_Bolshoe_Putilkovo",
	"Mat_Sadovaya_Brattsevskaya",
	"Mat_Facade_House",
]

const OFFICE_MATS := [
	"Mat_BP_Greenwood",
	"Mat_TRC_Waypark",
]

const LOW_NIGHT_MATS := [
	"Mat_School_Prostornaya",
	"Mat_Kindergarten_Prostornaya",
]

func _ready() -> void:
	_facade_shader = load(FACADE_SHADER_PATH) as Shader
	load_scene_mode("full")

func find_ground_y(x: float, z: float, fallback_y: float = 55.0) -> float:
	var w3d := get_world_3d()
	if w3d == null:
		return fallback_y
	var space := w3d.direct_space_state
	if space == null:
		return fallback_y
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, 220.0, z), Vector3(x, -40.0, z))
	query.collision_mask = 1
	var hit := space.intersect_ray(query)
	if hit and hit.has("position"):
		return float(hit["position"].y)
	return fallback_y

func load_scene_mode(mode: String) -> void:
	if mode == "hero" and not ResourceLoader.exists(HERO_SCENE_PATH):
		mode = "full"
	if current_instance != null:
		current_instance.queue_free()
		current_instance = null
	if batched_props_root != null:
		batched_props_root.queue_free()
		batched_props_root = null
	if occluder_instance != null:
		occluder_instance.queue_free()
		occluder_instance = null

	_night_shader_mats.clear()
	_wet_mats.clear()
	_emissive_mats.clear()
	_small_props.clear()
	_medium_props.clear()
	_tree_chunks.clear()
	_shadow_casters.clear()
	batched_multimesh_count = 0
	batched_instance_count = 0
	occluder_box_count = 0

	current_instance = Node3D.new()
	current_instance.name = "PutilkovoModel"
	add_child(current_instance)
	current_mode = mode

	var paths: Array = FULL_QUADRANT_PATHS if mode == "full" else [HERO_SCENE_PATH]
	for p in paths:
		if not ResourceLoader.exists(p):
			push_error("Scene asset not found: " + str(p))
			continue
		var packed := ResourceLoader.load(p) as PackedScene
		if packed == null:
			push_error("Failed to load PackedScene: " + str(p))
			continue
		var sub := packed.instantiate() as Node3D
		current_instance.add_child(sub)

	var upgraded_cache: Dictionary = {}
	var prop_candidates: Array[MeshInstance3D] = []
	_process_node_recursive(current_instance, upgraded_cache, prop_candidates)

	_batch_props_to_multimesh(prop_candidates)

	if mode == "full" and not OS.has_feature("web"):
		_build_building_occluders()

	set_prop_distance_scale(_prop_dist_scale)
	set_shadows_enabled(_shadows_enabled)
	set_small_props_enabled(_small_props_enabled)
	set_occlusion_enabled(_occlusion_enabled)
	set_night_factor(_last_night_factor)
	set_wetness(_last_wetness)

	scene_loaded.emit(mode)

func _process_node_recursive(node: Node, upgraded_cache: Dictionary, prop_candidates: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		_upgrade_mesh_materials(mi, upgraded_cache)
		if _is_batchable_prop(mi):
			prop_candidates.append(mi)
		else:
			_configure_static_mesh(mi)

	for child in node.get_children():
		_process_node_recursive(child, upgraded_cache, prop_candidates)

func _is_small_prop_name(n: String) -> bool:
	var nl := n.to_lower()
	return n.begins_with("Bench") or n.begins_with("Fence") or n.begins_with("PedSign") or n.begins_with("Shrub") or nl.contains("bench") or nl.contains("shrub") or nl.contains("guardrail")

func _is_medium_prop_name(n: String) -> bool:
	return n.begins_with("Lamp") or n.begins_with("TL") or n.begins_with("BusStop") or n.begins_with("Playground") or n.begins_with("SportsCourt")

func _is_batchable_prop(mi: MeshInstance3D) -> bool:
	if mi.mesh == null:
		return false
	return _is_small_prop_name(mi.name) or _is_medium_prop_name(mi.name)

func _configure_static_mesh(mi: MeshInstance3D) -> void:
	var nl := mi.name.to_lower()

	if nl.contains("trees_putilkovo"):
		_tree_chunks.append(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_begin = 0.0
		mi.visibility_range_end = 900.0 * _prop_dist_scale
		mi.visibility_range_end_margin = 50.0
		return

	if nl.contains("marking") or nl.contains("water"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return

	if nl.contains("terrain") or nl.contains("road") or nl.contains("sidewalk") or nl.contains("parking") or nl.contains("osm_green") or nl.contains("boulevard") or nl.contains("curb") or nl.contains("courtyard"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			mi.create_trimesh_collision()
		return

	_shadow_casters.append(mi)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadows_enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mi.mesh != null and (nl.contains("buildings") or nl.contains("tc_putilkovo") or nl.contains("lenta_red") or nl.contains("vit_front") or nl.contains("tc_front")):
		mi.create_trimesh_collision()

func _batch_props_to_multimesh(candidates: Array[MeshInstance3D]) -> void:
	if candidates.is_empty():
		return

	batched_props_root = Node3D.new()
	batched_props_root.name = "BatchedProps_MultiMesh"
	add_child(batched_props_root)

	var groups: Dictionary = {}
	var cell_size := 450.0
	for mi in candidates:
		var pos := mi.global_position
		var gx := int(floor(pos.x / cell_size))
		var gz := int(floor(pos.z / cell_size))
		var is_small := _is_small_prop_name(mi.name)
		var key := "%d_%d_%d_%d" % [mi.mesh.get_instance_id(), gx, gz, 1 if is_small else 0]
		if not groups.has(key):
			groups[key] = {
				"mesh": mi.mesh,
				"is_small": is_small,
				"name": mi.name.split("_")[0],
				"nodes": [],
			}
		groups[key]["nodes"].append(mi)

	for key in groups:
		var g: Dictionary = groups[key]
		var nodes: Array = g["nodes"]
		var is_small: bool = g["is_small"]
		if nodes.size() == 1:
			var single: MeshInstance3D = nodes[0]
			single.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			single.visibility_range_begin = 0.0
			single.visibility_range_end = (160.0 if is_small else 380.0) * _prop_dist_scale
			single.visibility_range_end_margin = 20.0
			if is_small:
				_small_props.append(single)
			else:
				_medium_props.append(single)
			continue

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = g["mesh"]
		mm.instance_count = nodes.size()
		for i in range(nodes.size()):
			var src: MeshInstance3D = nodes[i]
			mm.set_instance_transform(i, src.global_transform)
			src.queue_free()

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_%s_%d" % [g["name"], batched_multimesh_count]
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_begin = 0.0
		mmi.visibility_range_end = (160.0 if is_small else 380.0) * _prop_dist_scale
		mmi.visibility_range_end_margin = 25.0
		batched_props_root.add_child(mmi)

		if is_small:
			_small_props.append(mmi)
		else:
			_medium_props.append(mmi)

		batched_multimesh_count += 1
		batched_instance_count += nodes.size()

func _build_building_occluders() -> void:
	if not FileAccess.file_exists(OCCLUDERS_PATH):
		return
	var txt := FileAccess.get_file_as_string(OCCLUDERS_PATH)
	var parsed = JSON.parse_string(txt)
	if not (parsed is Array) or parsed.is_empty():
		return

	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var box_tris := [
		0, 1, 2, 0, 2, 3,
		4, 6, 5, 4, 7, 6,
		0, 4, 5, 0, 5, 1,
		2, 6, 7, 2, 7, 3,
		0, 3, 7, 0, 7, 4,
		1, 5, 6, 1, 6, 2,
	]

	var base_v := 0
	for item in parsed:
		if not (item is Array) or item.size() < 6:
			continue
		var x0: float = float(item[0])
		var x1: float = float(item[1])
		var y0: float = float(item[2])
		var y1: float = float(item[3])
		var z0: float = float(item[4])
		var z1: float = float(item[5])
		if x1 <= x0 + 2.0 or y1 <= y0 + 5.0 or z1 <= z0 + 2.0:
			continue

		verts.append(Vector3(x0, y0, z0))
		verts.append(Vector3(x1, y0, z0))
		verts.append(Vector3(x1, y0, z1))
		verts.append(Vector3(x0, y0, z1))
		verts.append(Vector3(x0, y1, z0))
		verts.append(Vector3(x1, y1, z0))
		verts.append(Vector3(x1, y1, z1))
		verts.append(Vector3(x0, y1, z1))
		for ti in box_tris:
			indices.append(base_v + ti)
		base_v += 8
		occluder_box_count += 1

	if occluder_box_count == 0:
		return

	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, indices)
	occluder_instance = OccluderInstance3D.new()
	occluder_instance.name = "TallBuildingOccluders"
	occluder_instance.occluder = occ
	add_child(occluder_instance)

func _upgrade_mesh_materials(mi: MeshInstance3D, upgraded_cache: Dictionary) -> void:
	if mi.mesh == null:
		return
	var surf_count := mi.mesh.get_surface_count()
	for i in range(surf_count):
		var mat := mi.get_active_material(i)
		if mat == null:
			continue
		var mat_name := mat.resource_name
		if mat_name == "":
			continue

		if upgraded_cache.has(mat):
			var cached: Material = upgraded_cache[mat]
			if cached != mat:
				mi.mesh.surface_set_material(i, cached)
			continue

		var new_mat := _process_single_material(mat, mat_name)
		upgraded_cache[mat] = new_mat
		if new_mat != mat:
			mi.mesh.surface_set_material(i, new_mat)

func _process_single_material(mat: Material, mat_name: String) -> Material:
	if not (mat is StandardMaterial3D):
		return mat
	var std := mat as StandardMaterial3D

	var is_res := mat_name in RESIDENTIAL_MATS
	var is_off := mat_name in OFFICE_MATS
	var is_low := mat_name in LOW_NIGHT_MATS
	var is_balc := (mat_name == "Mat_Balcony_Glass")

	if (is_res or is_off or is_low or is_balc) and _facade_shader != null:
		var sm := ShaderMaterial.new()
		sm.shader = _facade_shader
		sm.resource_name = mat_name + "_DayNight"
		sm.set_shader_parameter("albedo_color", std.albedo_color)
		sm.set_shader_parameter("roughness_val", std.roughness)
		sm.set_shader_parameter("metallic_val", std.metallic)

		if std.albedo_texture != null:
			sm.set_shader_parameter("use_albedo_tex", true)
			sm.set_shader_parameter("albedo_tex", std.albedo_texture)
		else:
			sm.set_shader_parameter("use_albedo_tex", false)

		if std.roughness_texture != null:
			sm.set_shader_parameter("use_roughness_tex", true)
			sm.set_shader_parameter("roughness_tex", std.roughness_texture)
		else:
			sm.set_shader_parameter("use_roughness_tex", false)

		if std.normal_enabled and std.normal_texture != null:
			sm.set_shader_parameter("use_normal_tex", true)
			sm.set_shader_parameter("normal_tex", std.normal_texture)
		else:
			sm.set_shader_parameter("use_normal_tex", false)

		sm.set_shader_parameter("is_balcony_glass", is_balc)
		sm.set_shader_parameter("is_office", is_off)
		if is_balc:
			sm.set_shader_parameter("lit_probability", 0.20)
			sm.set_shader_parameter("emission_strength", 2.1)
		elif is_low:
			sm.set_shader_parameter("lit_probability", 0.06)
			sm.set_shader_parameter("emission_strength", 1.8)
		elif is_off:
			sm.set_shader_parameter("lit_probability", 0.28)
			sm.set_shader_parameter("emission_strength", 2.4)
		else:
			sm.set_shader_parameter("lit_probability", 0.24)
			sm.set_shader_parameter("emission_strength", 2.7)

		sm.set_shader_parameter("night_factor", _last_night_factor)
		_night_shader_mats.append(sm)
		return sm

	if mat_name == "Mat_Asphalt_PBR_CarFree" or mat_name == "Mat_Parking_Empty_PBR" or mat_name == "Mat_Sidewalk_Paving_PBR":
		var dry_rough: float = clampf(std.roughness, 0.72, 0.92)
		var wet_rough: float = 0.16 if mat_name != "Mat_Sidewalk_Paving_PBR" else 0.30
		_wet_mats.append({
			"mat": std,
			"dry_rough": dry_rough,
			"wet_rough": wet_rough,
			"dry_spec": std.metallic_specular,
		})
		return std

	var is_lamp := mat_name.contains("Lamp_LED")
	var is_tl := mat_name.begins_with("Mat_TL_")
	var is_sign := (mat_name.begins_with("Mat_Sign_") and not mat_name.contains("Return") and not mat_name.contains("Ped_")) or mat_name == "Mat_Storefront_Glow_Baffle"

	if is_lamp or is_tl or is_sign:
		std.emission_enabled = true
		var ecol := std.albedo_color
		if is_lamp:
			ecol = Color(1.0, 0.88, 0.65)
		elif mat_name == "Mat_TL_Red":
			ecol = Color(1.0, 0.15, 0.1)
		elif mat_name == "Mat_TL_Yellow":
			ecol = Color(1.0, 0.78, 0.1)
		elif mat_name == "Mat_TL_Green":
			ecol = Color(0.12, 0.95, 0.32)
		elif ecol.get_luminance() < 0.12:
			ecol = Color(0.95, 0.95, 1.0)
		std.emission = ecol
		var max_energy := 4.2 if is_lamp else (3.0 if is_sign else 2.2)
		var day_energy := 0.8 if is_tl else (0.18 if is_sign else 0.0)
		_emissive_mats.append({
			"mat": std,
			"day_energy": day_energy,
			"night_energy": max_energy,
		})
		return std

	if mat_name == "Mat_Water_Skhodnya":
		std.roughness = 0.08
		std.metallic = 0.25
		return std

	return std

func set_night_factor(f: float) -> void:
	_last_night_factor = clampf(f, 0.0, 1.0)
	for sm in _night_shader_mats:
		sm.set_shader_parameter("night_factor", _last_night_factor)
	for entry in _emissive_mats:
		var m: StandardMaterial3D = entry["mat"]
		m.emission_energy_multiplier = lerpf(entry["day_energy"], entry["night_energy"], _last_night_factor)

func set_wetness(w: float) -> void:
	_last_wetness = clampf(w, 0.0, 1.0)
	for entry in _wet_mats:
		var m: StandardMaterial3D = entry["mat"]
		m.roughness = lerpf(entry["dry_rough"], entry["wet_rough"], _last_wetness)
		m.metallic_specular = lerpf(entry["dry_spec"], 0.88, _last_wetness)

func set_prop_distance_scale(scale: float) -> void:
	_prop_dist_scale = clampf(scale, 0.25, 2.0)
	for gi in _small_props:
		if is_instance_valid(gi):
			gi.visibility_range_end = 160.0 * _prop_dist_scale
	for gi in _medium_props:
		if is_instance_valid(gi):
			gi.visibility_range_end = 380.0 * _prop_dist_scale
	for gi in _tree_chunks:
		if is_instance_valid(gi):
			gi.visibility_range_end = 900.0 * _prop_dist_scale

func set_shadows_enabled(enabled: bool) -> void:
	_shadows_enabled = enabled
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in _shadow_casters:
		if is_instance_valid(mi):
			mi.cast_shadow = mode

func set_small_props_enabled(enabled: bool) -> void:
	_small_props_enabled = enabled
	for gi in _small_props:
		if is_instance_valid(gi):
			gi.visible = enabled

func set_occlusion_enabled(enabled: bool) -> void:
	_occlusion_enabled = enabled
	if occluder_instance != null and is_instance_valid(occluder_instance):
		occluder_instance.visible = enabled
