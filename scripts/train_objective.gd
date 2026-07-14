extends Node

## The track has two ends (progress 0 and progress track_length). The train may start
## anywhere along it and can be driven in either direction, so "the destination" is
## whichever end is farther from the train's starting position, not a hardcoded one.

signal progress_updated(distance_remaining: float, elapsed_time: float)
signal run_completed(elapsed_time: float)

@export var path_follow: PathFollow3D
@export var finish_threshold := 1.0

var _track_length := 0.0
var _destination_progress := 0.0

func _ready() -> void:
	if path_follow == null:
		path_follow = get_parent().get_parent() as PathFollow3D
	if path_follow != null:
		_track_length = path_follow.get_parent().curve.get_baked_length()
		_destination_progress = _track_length if path_follow.progress <= _track_length * 0.5 else 0.0

func _physics_process(delta: float) -> void:
	if path_follow == null or GameState.run_finished:
		return

	GameState.elapsed_time += delta

	var distance_remaining := absf(_destination_progress - path_follow.progress)
	progress_updated.emit(distance_remaining, GameState.elapsed_time)

	if distance_remaining <= finish_threshold:
		GameState.run_finished = true
		run_completed.emit(GameState.elapsed_time)
