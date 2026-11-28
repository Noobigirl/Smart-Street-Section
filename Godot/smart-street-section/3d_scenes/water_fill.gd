class_name WaterAccumulator
extends Node

@export var max_water: float = 100.0
@export var fill_rate: float = 1.0

var current_water: float = 0.0

func _process(delta: float) -> void:
	if RainManager.is_raining:
		var rate = fill_rate * RainManager.rain_intensity
		current_water = minf(
			current_water + rate * delta,
			max_water
		)
		print("water filling in")
