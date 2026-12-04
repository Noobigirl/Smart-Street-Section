extends Node

signal results_updated()

# INPUT PARAMETERS
var parameters = {
	"Cp": 0.70,
	"Cb": 0.10,
	"Atotal": 1015.0,
	"bio_pct": 41.0,
	"I_mean": 50.0,
	"storm_dur_min": 30.0,
	"dt": 1.0,
	"phi": 0.40,
	"ksat_mmhr": 150.0,
	"H_TRIGGER_OPEN": 50.0
}

# LATEST SIMULATION OUTPUTS
var results = {}


func _ready() -> void:
	calculate_composite()



func set_parameter(key: String, value: float) -> void:
	parameters[key] = value
	calculate_composite()


# Call this when either runoff coefficient changes.
func calculate_composite() -> void:
	var bio_fraction: float = parameters["bio_pct"] / 100.0
	var cp: float = parameters["Cp"]
	var cb: float = parameters["Cb"]

	results["C_comp"] = cp * (1.0 - bio_fraction) + cb * bio_fraction
	results_updated.emit()
