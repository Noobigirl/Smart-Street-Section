extends Node
## Replaces the old GateController script. Do not run both controllers.
## The opening animation's first pose must be closed and its last pose open.

enum GateState { CLOSED, OPENING, OPEN, CLOSING }

@export var animation_player: AnimationPlayer
@export var open_animation: StringName = &"open"
@export var playback: SimulationPlayback
## Full opening/closing duration in simulation seconds; 0 uses clip length.
@export var transition_seconds: float = 0.0

var state: GateState = GateState.CLOSED
var _progress_at_samples: PackedFloat64Array = PackedFloat64Array()
var _transition_duration: float = 1.0
var _clip_length: float = 1.0


func _ready() -> void:
	if animation_player == null or playback == null:
		push_error("TimelineGate: Assign AnimationPlayer and the TimeSlider playback node.")
		return
	if not animation_player.has_animation(open_animation):
		push_error("TimelineGate: Opening animation not found.")
		return
	_clip_length = animation_player.get_animation(open_animation).length
	if _clip_length <= 0.0:
		push_error("TimelineGate: Animation must have a positive duration.")
		return
	_transition_duration = transition_seconds if transition_seconds > 0.0 else _clip_length
	playback.timeline_changed.connect(_rebuild_progress)
	playback.time_changed.connect(_apply_time)
	_set_pose(0.0)
	if not playback.timeline.is_empty():
		_rebuild_progress()
		_apply_time(playback.current_time_seconds)


func _rebuild_progress() -> void:
	var rows: Array[Dictionary] = playback.timeline
	_progress_at_samples.resize(rows.size())
	if rows.is_empty():
		return
	_progress_at_samples[0] = 0.0
	for i in range(1, rows.size()):
		var elapsed: float = float(rows[i]["time_seconds"]) - float(rows[i - 1]["time_seconds"])
		var direction: float = 1.0 if float(rows[i - 1]["actuator_state"]) >= 0.5 else -1.0
		_progress_at_samples[i] = clampf(
			_progress_at_samples[i - 1] + direction * elapsed / _transition_duration,
			0.0, 1.0
		)


func _apply_time(time_seconds: float) -> void:
	if _progress_at_samples.is_empty():
		return
	var index: int = playback.get_sample_index(time_seconds)
	var row: Dictionary = playback.timeline[index]
	var target_open: bool = float(row["actuator_state"]) >= 0.5
	var direction: float = 1.0 if target_open else -1.0
	var elapsed: float = maxf(0.0, time_seconds - float(row["time_seconds"]))
	var progress: float = clampf(
		_progress_at_samples[index] + direction * elapsed / _transition_duration,
		0.0, 1.0
	)
	if progress <= 0.0:
		state = GateState.CLOSED
	elif progress >= 1.0:
		state = GateState.OPEN
	else:
		state = GateState.OPENING if target_open else GateState.CLOSING
	_set_pose(progress)


func _set_pose(progress: float) -> void:
	# Sample the pose directly; the shared simulation clock owns its progress.
	# This works for forward playback, reverse scrubbing, pauses and large jumps.
	animation_player.play(open_animation)
	animation_player.seek(progress * _clip_length, true)
	animation_player.pause()
