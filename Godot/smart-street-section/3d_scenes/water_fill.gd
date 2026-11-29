class_name WaterAccumulator
extends Node

@export var max_water: float = 100.0
@export var fill_rate: float = 1.0
@export var water_csg: CSGMesh3D
@export var water_shader: Shader

var current_water: float = 0.0
var _shader_material: ShaderMaterial

func _ready() -> void:
	if water_shader == null or water_csg == null:
		return

	_shader_material = ShaderMaterial.new()
	_shader_material.shader = water_shader
	water_csg.material = _shader_material
	_sync_shader_fill()

func _process(delta: float) -> void:
	if RainManager.is_raining and current_water < max_water:
		var rate: float = fill_rate * RainManager.rain_intensity
		var previous_water := current_water
		current_water = minf(current_water + rate * delta, max_water)

		if not is_equal_approx(current_water, previous_water):
			_sync_shader_fill()
			print("water filling in: ", snappedf(get_fill_ratio() * 100.0, 0.1), "%")

func get_fill_ratio() -> float:
	if max_water <= 0.0:
		return 0.0
	return clampf(current_water / max_water, 0.0, 1.0)

func _sync_shader_fill() -> void:
	if _shader_material:
		_shader_material.set_shader_parameter("fill", get_fill_ratio())
