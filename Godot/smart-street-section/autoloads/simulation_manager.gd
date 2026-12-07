extends Node

signal results_updated()

# INPUT PARAMETERS
var parameters = {
	"Cp": 0.70,
	"Cb": 0.10,
	"Atotal": 1391.0,
	"bio_pct": 30.0,
	"I_mean": 10.0,
	"storm_dur_min": 10.0,
	"dt": 1.1,
	"phi": 0.40,
	"ksat_mmhr": 150.0,
	"H_TRIGGER_OPEN": 50.0,
	"soil_depth_m": 0.3,
	"gate_flow_capacity_lps": 5.0,
	"H_TRIGGER_CLOSE": 5.0,
	"gate_min_open_sec": 60.0,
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
