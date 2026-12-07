class_name SliderLabel
extends Label


@export var slider: HSlider
@export var label_text: String
@export_enum("Cp", "Cb", "Atotal", "bio_pct", 
			"I_mean", "storm_dur_min", "dt", "phi",
			"ksat_mmhr", "H_TRIGGER_OPEN") var connected_parameter: String

func _ready() -> void:
	if slider == null:
		push_error("SliderLabel: Assign a slider.")
		return

	# Synchronize the displayed value and simulation input on startup.
	slider_value_changed(slider.value)

func slider_value_changed(value: float) -> void:
	text = label_text + str(value)
	SimulationManager.set_parameter(connected_parameter, value)
