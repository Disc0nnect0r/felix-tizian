extends CanvasLayer

@onready var distance_label: Label = %DistanceLabel
@onready var time_label: Label = %TimeLabel

func _ready() -> void:
	var objective := get_tree().get_first_node_in_group("train_objective")
	if objective != null:
		objective.progress_updated.connect(_on_progress_updated)

func _on_progress_updated(distance_remaining: float, elapsed_time: float) -> void:
	distance_label.text = "Distance: %d m" % maxi(0, roundi(distance_remaining))
	time_label.text = "Time: %s" % _format_time(elapsed_time)

func _format_time(seconds: float) -> String:
	var total := roundi(seconds)
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]
