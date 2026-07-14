extends CanvasLayer

@onready var panel: Control = %Panel
@onready var time_label: Label = %TimeLabel
@onready var restart_button: Button = %RestartButton
@onready var menu_button: Button = %MenuButton

func _ready() -> void:
	panel.visible = false
	restart_button.pressed.connect(_on_restart_pressed)
	menu_button.pressed.connect(_on_menu_pressed)

	var objective := get_tree().get_first_node_in_group("train_objective")
	if objective != null:
		objective.run_completed.connect(_on_run_completed)

func _on_run_completed(elapsed_time: float) -> void:
	time_label.text = "Zeit: %s" % _format_time(elapsed_time)
	panel.visible = true

func _on_restart_pressed() -> void:
	GameState.reset_run()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/zugspiel_2_0.tscn")

func _on_menu_pressed() -> void:
	GameState.reset_run()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")

func _format_time(seconds: float) -> String:
	var total := roundi(seconds)
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]
