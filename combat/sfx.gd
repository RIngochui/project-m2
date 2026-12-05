class_name Sfx
extends Node
## Plays the game's sound effects (assets/sfx/<name>.wav, made by
## tools/make_sfx.py) from a small pool of players on the "SFX" bus.
## Presentation only: gameplay never waits on or reads a sound.
##
## Each play gets a slight pitch change so repeated hits don't sound
## identical. The change comes from a play counter, not an RNG, so nothing
## random runs here.

const DIR := "res://assets/sfx/"
const BUS := &"SFX"
## Players in the pool: the most sounds that can overlap.
const VOICES := 12
## Pitch changes cycle through these (semitone-ish steps around 1.0).
const PITCH_STEPS := [1.0, 0.97, 1.03, 0.95, 1.05, 0.99, 1.02]

## Plays so far, and the last sound's name: for tests and debug overlays.
var played := 0
var last: StringName = &""
var counts := {}

var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
		add_child(p)
		_players.append(p)


## Stop and drop every stream on the way out, so nothing is left holding a
## sound when the room (or the game) closes mid-play.
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


## False with the Dummy audio driver (headless tests): nothing to hear, and
## a playback still running at quit would hold its stream past exit.
static func audible() -> bool:
	return AudioServer.get_driver_name() != "Dummy"


## The stream for `sound`, or null if there's no such file (Godot's
## resource cache makes repeat loads cheap).
static func stream(sound: StringName) -> AudioStream:
	var path := DIR + String(sound) + ".wav"
	return load(path) if ResourceLoader.exists(path) else null


## Plays `sound` at `volume_db`. `vary` = slight pitch change per play.
func play(sound: StringName, volume_db := 0.0, vary := true) -> void:
	var s := stream(sound)
	if s == null:
		return
	played += 1
	last = sound
	counts[sound] = int(counts.get(sound, 0)) + 1
	if _players.is_empty() or not audible():
		return  # outside the tree, or no audio device (headless tests): counted, not heard
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = PITCH_STEPS[played % PITCH_STEPS.size()] if vary else 1.0
	p.play()


## One menu sound, for UI that has no Sfx node of its own. The player is
## put under the tree root and frees itself, so the sound survives a scene
## change (pressing "start" on a menu).
static func ui(sound: StringName) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var s := stream(sound)
	if tree == null or s == null or tree.root == null or not audible():
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.finished.connect(p.queue_free)
	tree.root.add_child.call_deferred(p)
	p.ready.connect(p.play)
