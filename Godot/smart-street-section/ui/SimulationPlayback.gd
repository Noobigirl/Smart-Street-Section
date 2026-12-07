class_name SimulationPlayback
extends Node
## Replace the script on TimeSlider. Keep its Label and VSlider children.

signal timeline_changed()
signal time_changed(time_seconds: float)
signal state_changed(state: Dictionary)
signal playing_changed(playing: bool)

@export var play_pause_button: Button
@export var speed_control: SpinBox
@export_range(0.1, 120.0, 0.1) var playback_speed: float = 1.0

@onready var time_slider: VSlider = $VSlider
@onready var time_label: Label = $Label

var timeline: Array[Dictionary] = []
var current_state: Dictionary = {}
var current_time_seconds: float = 0.0
var is_playing: bool = false


func _ready() -> void:
	set_process(false)
	time_slider.editable = false
	time_label.text = "Time: --:--"
	if not time_slider.value_changed.is_connected(_on_time_changed):
		time_slider.value_changed.connect(_on_time_changed)
	MatlabBridge.simulation_loaded.connect(_on_simulation_loaded)
	if play_pause_button != null:
		play_pause_button.toggle_mode = false
		play_pause_button.disabled = true
		play_pause_button.text = "Play"
		play_pause_button.pressed.connect(toggle_playback)
	if speed_control != null:
		speed_control.min_value = 0.1
		speed_control.max_value = 120.0
		speed_control.step = 0.1
		speed_control.set_value_no_signal(playback_speed)
		speed_control.value_changed.connect(set_playback_speed)
	if not MatlabBridge.timeline.is_empty():
		_on_simulation_loaded()


func _on_simulation_loaded() -> void:
	pause()
	timeline = MatlabBridge.timeline
	if timeline.is_empty():
		return
	time_slider.min_value = 0.0
	time_slider.max_value = float(timeline.back()["time_seconds"])
	time_slider.step = 0.0
	time_slider.editable = true
	if play_pause_button != null:
		play_pause_button.disabled = false
	timeline_changed.emit()
	seek_time(0.0)


func _process(delta: float) -> void:
	if not is_playing:
		return
	seek_time(current_time_seconds + delta * playback_speed)
	if current_time_seconds >= time_slider.max_value:
		pause()


func play() -> void:
	if timeline.is_empty():
		return
	if current_time_seconds >= time_slider.max_value:
		seek_time(0.0)
	_set_playing(true)


func pause() -> void:
	_set_playing(false)


func toggle_playback() -> void:
	if is_playing:
		pause()
	else:
		play()


func set_playback_speed(value: float) -> void:
	playback_speed = clampf(value, 0.1, 120.0)
	if speed_control != null:
		speed_control.set_value_no_signal(playback_speed)


func _set_playing(value: bool) -> void:
	var changed: bool = is_playing != value
	is_playing = value
	set_process(is_playing)
	if play_pause_button != null:
		play_pause_button.text = "Pause" if is_playing else "Play"
	if changed:
		playing_changed.emit(is_playing)


func _on_time_changed(value: float) -> void:
	# Manual dragging pauses automatic playback for inspection.
	pause()
	seek_time(value)


func seek_time(value: float) -> void:
	if timeline.is_empty():
		return
	current_time_seconds = clampf(value, 0.0, time_slider.max_value)
	time_slider.set_value_no_signal(current_time_seconds)
	current_state = timeline[get_sample_index(current_time_seconds)].duplicate()
	SimulationManager.results.merge(current_state, true)
	SimulationManager.results["playback_time_seconds"] = current_time_seconds
	var minutes: int = floori(current_time_seconds / 60.0)
	var seconds: int = floori(current_time_seconds) % 60
	time_label.text = "Time: %02d:%02d" % [minutes, seconds]
	SimulationManager.results_updated.emit()
	state_changed.emit(current_state)
	time_changed.emit(current_time_seconds)
	_update_rain()


func get_sample_index(time_seconds: float) -> int:
	var low: int = 0
	var high: int = timeline.size() - 1
	while low < high:
		var middle: int = floori((low + high + 1) / 2.0)
		if float(timeline[middle]["time_seconds"]) <= time_seconds:
			low = middle
		else:
			high = middle - 1
	return low


func _update_rain() -> void:
	# Preserve your visual rule: rain anywhere strictly inside the timeline.
	var should_rain: bool = current_time_seconds > 0.0 and current_time_seconds < time_slider.max_value
	if RainManager.is_raining != should_rain:
		RainManager.is_raining = should_rain
		RainManager.rain.emit(should_rain)
