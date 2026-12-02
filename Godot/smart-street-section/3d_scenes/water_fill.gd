class_name WaterAccumulator
extends Node

## Maximum water volume capacity before the container is completely full.
@export var max_water: float = 100.0
## Base rate at which water accumulates per unit of rain intensity.
@export var fill_rate: float = 1.0
## The 3D mesh representing the water volume inside the prop.
@export var water_mesh: MeshInstance3D
## The spatial shader controlling the rising water cutoff and visual effects.
@export var water_shader: Shader

## Current volume of accumulated water.
var current_water: float = 0.0
## Runtime ShaderMaterial instance applied to water_mesh.
var _shader_material: ShaderMaterial


func _ready() -> void:
	# Ensure required references are assigned in the Inspector before initializing
	if water_shader == null or water_mesh == null:
		push_warning("WaterAccumulator: Missing water_shader or water_mesh assignment.")
		return

	# Create a unique ShaderMaterial instance and override the mesh's material
	_shader_material = ShaderMaterial.new()
	_shader_material.shader = water_shader
	water_mesh.material_override = _shader_material

	# Read the mesh's local vertical bounds so the shader maps 0.0–1.0 fill accurately
	var aabb: AABB = water_mesh.get_aabb()
	_shader_material.set_shader_parameter("min_y", aabb.position.y)
	_shader_material.set_shader_parameter("max_y", aabb.end.y)

	# Initialize the shader fill parameter to match starting water level (0.0)
	_sync_shader_fill()


func _process(delta: float) -> void:
	# Accumulate water only while it is raining and capacity has not been reached
	if RainManager.is_raining and current_water < max_water:
		var rate: float = fill_rate * RainManager.rain_intensity
		var previous_water := current_water
		current_water = minf(current_water + rate * delta, max_water)

		# Update the shader and log progress only when the water level actually changes
		if not is_equal_approx(current_water, previous_water):
			_sync_shader_fill()
			print("Water filling: ", snappedf(get_fill_ratio() * 100.0, 0.1), "%")


## Returns the normalized fill ratio clamped between 0.0 (empty) and 1.0 (full).
func get_fill_ratio() -> float:
	if max_water <= 0.0:
		return 0.0
	return clampf(current_water / max_water, 0.0, 1.0)


## Pushes the current normalized fill ratio to the shader uniform.
func _sync_shader_fill() -> void:
	if _shader_material:
		_shader_material.set_shader_parameter("fill", get_fill_ratio())
