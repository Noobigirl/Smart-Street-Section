class_name TypeButton
extends Button

@export_category("Runoff Coeff Range")
@export var min: float
@export var max: float

@export_category("Connected Slider")
@export var slider: HSlider

func on_pressed() -> void:
	slider.editable = true
	slider.min_value = min
	slider.max_value = max
	slider.value = min
