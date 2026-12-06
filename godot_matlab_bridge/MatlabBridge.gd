extends Node
## Add as an autoload named MatlabBridge, after SimulationManager.
## MATLAB Desktop must run matlab_bridge.m against the printed folder.

signal simulation_loaded()
signal simulation_failed(message: String)

@export var exchange_directory: String = "user://matlab_bridge"
@export var timeout_seconds: float = 120.0

const REQUIRED_INPUTS: Array[String] = [
	"Cp", "Cb", "Atotal", "bio_pct", "I_mean", "storm_dur_min",
	"dt", "phi", "ksat_mmhr", "H_TRIGGER_OPEN"
]
const REQUIRED_OUTPUTS: Array[String] = [
	"time_seconds", "volume_in_step_liters", "soil_saturation_pct",
	"surface_water_depth_mm", "actuator_state"
]

## Full timeline for the last successfully loaded run.
var timeline: Array[Dictionary] = []
## Input snapshot for that timeline, independent of later menu changes.
var run_parameters: Dictionary = {}
var is_waiting: bool = false

var _folder: String
var _request_id: String
var _pending_parameters: Dictionary = {}
var _elapsed: float = 0.0
var _poll_elapsed: float = 0.0


func _ready() -> void:
	set_process(false)
	_folder = ProjectSettings.globalize_path(exchange_directory)
	var error := DirAccess.make_dir_recursive_absolute(_folder)
	if error != OK:
		push_error("MatlabBridge: Cannot create exchange folder: " + _folder)
		return
	print("MATLAB exchange folder: ", _folder)


## Call from your Run Simulation / Start Rain button.
## Returns true when the request was published, not when MATLAB has finished.
func request_simulation() -> bool:
	if is_waiting:
		push_warning("MatlabBridge: Already waiting for MATLAB.")
		return false
	_pending_parameters = SimulationManager.parameters.duplicate(true)
	for key in REQUIRED_INPUTS:
		if not _pending_parameters.has(key):
			_fail("Missing simulation parameter: " + key)
			return false
	for key in _pending_parameters:
		var value: Variant = _pending_parameters[key]
		if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
			_fail("Parameter must be numeric: " + str(key))
			return false
		if not is_finite(float(value)):
			_fail("Parameter must be finite: " + str(key))
			return false

	_request_id = Crypto.new().generate_random_bytes(16).hex_encode()
	var request_path := _path("request", ".csv")
	var temporary_path := request_path + ".tmp"
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		_fail("Cannot write MATLAB request: " + temporary_path)
		return false
	var headers := PackedStringArray()
	var values := PackedStringArray()
	for key in _pending_parameters:
		headers.append(str(key))
		values.append(str(_pending_parameters[key]))
	file.store_csv_line(headers)
	file.store_csv_line(values)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_fail("Failed writing MATLAB request.")
		return false
	# Publish only after both CSV rows have been completely written.
	if DirAccess.rename_absolute(temporary_path, request_path) != OK:
		_fail("Cannot publish MATLAB request.")
		return false
	_elapsed = 0.0
	_poll_elapsed = 0.0
	is_waiting = true
	set_process(true)
	print("Waiting for MATLAB: ", _request_id)
	return true


func _process(delta: float) -> void:
	_elapsed += delta
	_poll_elapsed += delta
	if _poll_elapsed < 0.25:
		return
	_poll_elapsed = 0.0
	var error_path := _path("error", ".txt")
	var result_path := _path("result", ".csv")
	if FileAccess.file_exists(error_path):
		_fail("MATLAB: " + FileAccess.get_file_as_string(error_path))
	elif FileAccess.file_exists(result_path):
		_load_results(result_path)
	elif _elapsed >= timeout_seconds:
		_fail("MATLAB timed out. Start matlab_bridge in the printed exchange folder, then request another run.")


func _path(prefix: String, extension: String) -> String:
	return _folder.path_join(prefix + "_" + _request_id + extension)


func _load_results(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_fail("Cannot read MATLAB results: " + path)
		return
	var headers := file.get_csv_line()
	for key in REQUIRED_OUTPUTS:
		if not headers.has(key):
			file.close()
			_fail("MATLAB results are missing column: " + key)
			return
	var loaded: Array[Dictionary] = []
	var previous_time: float = -1.0
	while file.get_position() < file.get_length():
		var cells := file.get_csv_line()
		if cells.size() == 1 and cells[0].strip_edges().is_empty():
			continue
		if cells.size() != headers.size():
			file.close()
			_fail("Malformed result CSV row.")
			return
		var row: Dictionary = {}
		for column in range(headers.size()):
			var cell: String = cells[column].strip_edges()
			if not cell.is_valid_float() or not is_finite(cell.to_float()):
				file.close()
				_fail("Non-numeric or non-finite result in column: " + headers[column])
				return
			row[headers[column]] = cell.to_float()
		var time: float = row["time_seconds"]
		if time < 0.0 or time <= previous_time:
			file.close()
			_fail("Result timestamps must be nonnegative and strictly increasing.")
			return
		previous_time = time
		loaded.append(row)
	file.close()
	if loaded.is_empty():
		_fail("MATLAB returned an empty timeline.")
		return
	timeline = loaded
	run_parameters = _pending_parameters.duplicate(true)
	is_waiting = false
	set_process(false)
	print("MATLAB timeline loaded: ", timeline.size(), " samples.")
	simulation_loaded.emit()


func _fail(message: String) -> void:
	is_waiting = false
	set_process(false)
	push_error(message)
	simulation_failed.emit(message)
