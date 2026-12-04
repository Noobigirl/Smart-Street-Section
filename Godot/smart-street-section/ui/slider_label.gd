class_name SliderLabel
extends Label


@export var slider: HSlider
@export var label_text: String
@export_enum("Cp", "Cb", "Atotal", "bio_pct", "I_mean", "storm_dur_min", "dt", "phi", "ksat_mmhr", "H_TRIGGER_OPEN") var connected_parameter: String

func slider_value_changed(value: float) -> void:
	text = label_text + str(value)
	SimulationManager.set_parameter(connected_parameter, value)
