extends Node

# INPUT PARAMETERS
var parameters = {
	"Cp": 0.70,
	"Cb": 0.10,
	"Atotal": 50.0,
	"bio_pct": 20.0,
	"I_mean": 50.0,
	"storm_dur_min": 30.0,
	"dt": 1.0,
	"phi": 0.40,
	"ksat_mmhr": 150.0,
	"H_TRIGGER_OPEN": 50.0
}

# LATEST SIMULATION OUTPUTS
var results = {}

## Reference to C++ simulation object
#var engine
#
#signal results_updated(results)
#
#
#func update_parameter(key: String, value: float):
	#parameters[key] = value
#
	#if engine:
		#engine.set_parameter(key, value)
#
#
#func advance_simulation():
	#if not engine:
		#return
#
	#engine.step()
#
	#results = engine.get_results()
	#results_updated.emit(results)
