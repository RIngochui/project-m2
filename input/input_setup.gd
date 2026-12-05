extends Node
## Registers every input action in code so the bindings are readable and easy
## to change. Keyboard and any standard gamepad work out of the box.
## GameCube adapter support comes in a later phase; it will add bindings here
## and tune deadzones in PlayerInput, without touching fighter code.
## The table itself lives in InputBindings (input/input_bindings.gd).


func _ready() -> void:
	for action in InputBindings.ACTIONS:
		InputBindings.bind_defaults(action)
	# The player's saved options: volumes, window mode, remapped buttons.
	GameSettings.load_file().apply()
