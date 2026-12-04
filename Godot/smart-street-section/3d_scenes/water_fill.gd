class_name WaterAccumulator
extends Node

@export var water_mesh: MeshInstance3D
@export var water_shader: Shader

var fill_ratio: float = 0.0
var _shader_material: ShaderMaterial


func _ready() -> void:
	if water_mesh == null or water_shader == null:
		push_warning("WaterAccumulator: Assign water_mesh and water_shader.")
		return

	_shader_material = ShaderMaterial.new()
	_shader_material.shader = water_shader
	water_mesh.material_override = _shader_material

	var bounds: AABB = water_mesh.get_aabb()
	_shader_material.set_shader_parameter("min_y", bounds.position.y)
	_shader_material.set_shader_parameter("max_y", bounds.end.y)

	_sync_shader_fill()


func set_fill_ratio(value: float) -> void:
	fill_ratio = clampf(value, 0.0, 1.0)
	_sync_shader_fill()


func get_fill_ratio() -> float:
	return fill_ratio


func _sync_shader_fill() -> void:
	if _shader_material != null:
		_shader_material.set_shader_parameter("fill", get_fill_ratio())
