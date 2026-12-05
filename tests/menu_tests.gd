extends SceneTree
## Menu tests: saved options (volume, fullscreen, remaps), the options menu,
## the title screen and its way to character select and back.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/menu_tests.gd
## Exit code is the number of failed cases.

const SETTINGS := "user://test_menu_settings.json"

var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_clean()
	_case_defaults_and_roundtrip()
	_case_audio_buses()
	_case_remap_key_and_button()
	_case_broken_file()
	await _case_options_menu()
	await _case_title_flow()
	_clean()
	# Leave the real bindings as they were for anything after us.
	GameSettings.new().apply_bindings()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _clean() -> void:
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))


func _key_of(action: String) -> int:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return (ev as InputEventKey).physical_keycode
	return -1


func _button_of(action: String) -> int:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton:
			return (ev as InputEventJoypadButton).button_index
	return -1


func _has_motion(action: String) -> bool:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadMotion:
			return true
	return false


# --- Settings -----------------------------------------------------------------------

func _case_defaults_and_roundtrip() -> void:
	var s := GameSettings.load_file(SETTINGS)
	var defaults := s.sfx_volume == 8 and s.music_volume == 7 and not s.fullscreen and s.keys.is_empty()
	s.sfx_volume = 3
	s.music_volume = 0
	s.fullscreen = true
	s.keys["jump"] = KEY_N
	s.buttons["grab"] = JOY_BUTTON_Y
	s.save()
	var r := GameSettings.load_file(SETTINGS)
	_check("settings: defaults with no file; save and load round trip",
		defaults and r.sfx_volume == 3 and r.music_volume == 0 and r.fullscreen
			and int(r.keys.get("jump", 0)) == KEY_N and int(r.buttons.get("grab", -1)) == JOY_BUTTON_Y,
		"sfx %d music %d full %s keys %s buttons %s" % [r.sfx_volume, r.music_volume, r.fullscreen, r.keys, r.buttons])
	_clean()


func _case_audio_buses() -> void:
	var s := GameSettings.new()
	s.sfx_volume = 5
	s.music_volume = 0
	s.apply_audio()
	var sfx := AudioServer.get_bus_index(&"SFX")
	var music := AudioServer.get_bus_index(&"Music")
	var db := AudioServer.get_bus_volume_db(sfx)
	_check("settings: SFX and Music buses exist; volume sets the bus, 0 mutes",
		sfx > 0 and music > 0 and absf(db - linear_to_db(0.5)) < 0.01 and not AudioServer.is_bus_mute(sfx)
			and AudioServer.is_bus_mute(music), "sfx bus %d at %.1f dB, music muted %s" % [sfx, db, AudioServer.is_bus_mute(music)])
	s.music_volume = 7
	s.sfx_volume = 8
	s.apply_audio()


func _case_remap_key_and_button() -> void:
	var s := GameSettings.new()
	s.path = SETTINGS
	var k := InputEventKey.new()
	k.physical_keycode = KEY_U
	var b := InputEventJoypadButton.new()
	b.button_index = JOY_BUTTON_LEFT_STICK
	var ok_key := s.remap("attack", k)
	var ok_pad := s.remap("dodge", b)
	var mouse := s.remap("attack", InputEventMouseButton.new())
	var not_allowed := s.remap("move_left", k)
	var attack_keys := 0
	for ev in InputMap.action_get_events("attack"):
		if ev is InputEventKey:
			attack_keys += 1
	_check("remap: a key replaces the action's key; a button replaces its button; sticks and triggers stay",
		ok_key and ok_pad and not mouse and not not_allowed and _key_of("attack") == KEY_U and attack_keys == 1
			and _button_of("attack") == JOY_BUTTON_A and _button_of("dodge") == JOY_BUTTON_LEFT_STICK
			and _has_motion("dodge") and _key_of("dodge") == KEY_SHIFT,
		"attack key %d (x%d) button %d; dodge button %d, triggers %s" % [_key_of("attack"), attack_keys,
			_button_of("attack"), _button_of("dodge"), _has_motion("dodge")])
	s.save()
	# A fresh load applies the saved remaps; reset puts the defaults back.
	GameSettings.new().apply_bindings()
	var cleared := _key_of("attack") == KEY_J
	GameSettings.load_file(SETTINGS).apply_bindings()
	var reloaded := _key_of("attack") == KEY_U
	s.reset_bindings()
	_check("remap: saved remaps load back; reset restores the defaults",
		cleared and reloaded and _key_of("attack") == KEY_J and _button_of("dodge") == JOY_BUTTON_LEFT_SHOULDER,
		"cleared %s reloaded %s now %d" % [cleared, reloaded, _key_of("attack")])
	_check("remap: the binding text names key and button", GameSettings.binding_text("attack") == "J  /  A",
		GameSettings.binding_text("attack"))
	_clean()


func _case_broken_file() -> void:
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var s := GameSettings.load_file(SETTINGS)
	_check("settings: a broken file loads defaults", s.sfx_volume == 8 and s.keys.is_empty(), "")
	_clean()


# --- Menus -------------------------------------------------------------------------

func _case_options_menu() -> void:
	var m := OptionsMenu.new()
	m.settings_path = SETTINGS
	root.add_child(m)
	m.open()
	m.change(&"sfx", -1)
	m.change(&"sfx", -1)
	m.change(&"music", 1)
	m.change(&"enemy_percent", 1)
	m.activate(&"grab")
	var listening := m.listening == "grab"
	var k := InputEventKey.new()
	k.physical_keycode = KEY_Q
	k.pressed = true
	m._input(k)
	var bound := m.listening == "" and _key_of("grab") == KEY_Q
	m.activate(&"jump")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	m._input(esc)
	var cancelled := m.listening == "" and _key_of("jump") == KEY_SPACE
	var closed := [false]
	m.closed.connect(func() -> void: closed[0] = true)
	m.activate(&"back")
	var saved := GameSettings.load_file(SETTINGS)
	_check("options: volume steps, rebind by pressing a key, Esc cancels, Back saves and closes",
		listening and bound and cancelled and closed[0] and not m.visible and saved.sfx_volume == 6
			and saved.music_volume == 8 and int(saved.keys.get("grab", 0)) == KEY_Q and not saved.enemy_percent,
		"listen %s bound %s cancel %s closed %s; saved sfx %d music %d keys %s" % [listening, bound, cancelled,
			closed[0], saved.sfx_volume, saved.music_volume, saved.keys])
	m.open()
	m.activate(&"reset")
	m.close()
	_check("options: reset controls clears remaps", _key_of("grab") == KEY_L
		and GameSettings.load_file(SETTINGS).keys.is_empty(), "")
	m.queue_free()
	await _frames(1)
	_clean()


func _case_title_flow() -> void:
	var title: TitleScreen = (load("res://scenes/title.tscn") as PackedScene).instantiate()
	title.settings_path = SETTINGS
	root.add_child(title)
	current_scene = title
	await _frames(3)
	var arena_built := title.get_children().any(func(n: Node) -> bool: return n is Arena and n.dressing != null)
	title.choose(1)
	var opts_open := title.options.visible
	title.options.close()
	var sel := title.choose(0) as CharacterSelect
	await _frames(3)
	var to_select := sel != null and current_scene == sel and not is_instance_valid(title)
	var back := sel.back() if sel != null else null
	await _frames(3)
	_check("title: dressed arena behind it; Options opens; Start goes to character select; back returns",
		arena_built and opts_open and to_select and back is TitleScreen and current_scene == back,
		"arena %s options %s select %s back %s" % [arena_built, opts_open, to_select, back])
	if back != null:
		back.queue_free()
	await _frames(2)
	_check("title: the game starts on the title screen",
		ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/title.tscn", "")
