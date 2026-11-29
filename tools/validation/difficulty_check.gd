extends SceneTree
## Sprint 44 advanced-difficulty verification (headless). Run:
##   cmd //c godot --headless --path . -s res://tools/validation/difficulty_check.gd
## Asserts the roadmap checklist — the PROUD mode changes behavior and
## timing with only modest HP inflation, the existing fight stays readable:
## the select screen carries the PROUD indicator; the real input path (a P
## press on the select screen) toggles MatchSetup.proud and the arena
## spawns the boss with the multipliers applied — health x1.25, damage
## x1.35, speed x1.25, telegraph x0.8, cooldown x0.8 — while the shared
## attack resource stays pristine (D-117); the toggle OFF spawns the boss
## unchanged; and a PROUD kill still reaches VICTORY (no soft-lock).
## Exits 0 on PASS, 1 on FAIL.

const SETTLE_FRAMES := 30
const TITLE_SCENE := "res://game/scenes/ui/title_screen.tscn"

var failures: PackedStringArray = []

func _initialize() -> void:
	_run()

func _run() -> void:
	OS.set_environment("FIRSTBLOOD_CHECK_SAVE", "1")
	var check_save := ProjectSettings.globalize_path("user://check_save.json")
	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)
	GearLibrary.reload_from_save()
	MatchSetup.proud = false

	# --- A. The OFF baseline: the real select path spawns the normal
	# Gladiator — 100 HP, speed 3.0, honest telegraph/cooldown/payload. ---
	var boss = await _spawn_via_select(false)
	if boss == null:
		_finish()
		return
	if boss.proud:
		failures.append("the boss spawned PROUD with the toggle off")
	if not is_equal_approx(float(boss.get_node("Health").max_health), 100.0):
		failures.append("the normal max health is %.1f (expected 100)" % float(boss.get_node("Health").max_health))
	if not is_equal_approx(float(boss.movement_speed), 3.0):
		failures.append("the normal speed is %.2f (expected 3.0)" % float(boss.movement_speed))
	var light: BossAttackData = boss.attacks[0]
	if light.attack_id != &"boss_light":
		failures.append("attacks[0] is '%s', not boss_light" % light.attack_id)
	if not is_equal_approx(boss._telegraph_time(light), 0.4):
		failures.append("the normal telegraph is %.3f (expected 0.4)" % boss._telegraph_time(light))
	if not is_equal_approx(boss._cooldown_time(light), 1.2):
		failures.append("the normal cooldown is %.3f (expected 1.2)" % boss._cooldown_time(light))
	if not is_equal_approx(boss._proud_damage(10.0), 10.0):
		failures.append("the normal payload is %.2f (expected 10.0)" % boss._proud_damage(10.0))
	var light_delta: float = await _take_light_hit(boss)
	if not is_equal_approx(light_delta, 10.0):
		failures.append("the normal light took %.2f (expected 10.0)" % light_delta)

	if current_scene != null:
		current_scene.free()
	MatchSetup.selected = null

	# --- B. The PROUD path: the real P press on the select screen spawns
	# the multiplied boss — and the shared attack data stays pristine. ---
	MatchSetup.proud = false
	var proud_boss = await _spawn_via_select(true)
	if proud_boss == null:
		_finish()
		return
	if not proud_boss.proud:
		failures.append("the boss spawned normal with PROUD on")
	if not is_equal_approx(float(proud_boss.get_node("Health").max_health), 125.0):
		failures.append("the PROUD max health is %.1f (expected 125)" % float(proud_boss.get_node("Health").max_health))
	if not is_equal_approx(float(proud_boss.movement_speed), 3.75):
		failures.append("the PROUD speed is %.2f (expected 3.75)" % float(proud_boss.movement_speed))
	light = proud_boss.attacks[0]
	if not is_equal_approx(proud_boss._telegraph_time(light), 0.32):
		failures.append("the PROUD telegraph is %.3f (expected 0.32)" % proud_boss._telegraph_time(light))
	if not is_equal_approx(proud_boss._cooldown_time(light), 0.96):
		failures.append("the PROUD cooldown is %.3f (expected 0.96)" % proud_boss._cooldown_time(light))
	# D-117: the shared attack resource is never mutated — the multipliers
	# live at the read sites.
	if not is_equal_approx(float(light.damage), 10.0):
		failures.append("PROUD mutated the attack data's damage (%.2f)" % float(light.damage))
	if not is_equal_approx(float(light.cooldown), 1.2):
		failures.append("PROUD mutated the attack data's cooldown (%.2f)" % float(light.cooldown))
	if not is_equal_approx(float(light.telegraph_duration), 0.4):
		failures.append("PROUD mutated the attack data's telegraph (%.2f)" % float(light.telegraph_duration))
	var proud_delta: float = await _take_light_hit(proud_boss)
	if not is_equal_approx(proud_delta, 13.5):
		failures.append("the PROUD light took %.2f (expected 13.5)" % proud_delta)

	# --- C. No soft-lock: a PROUD fight still ends honestly. ---
	var kill := DamageEvent.new()
	kill.source = get_first_node_in_group("player")
	kill.amount = 999.0
	proud_boss.get_node("Health").apply_damage(kill)
	if not proud_boss.is_dead():
		failures.append("the PROUD boss did not die from the kill")
	else:
		var match_flow = current_scene.get_node_or_null("MatchFlow")
		if match_flow == null:
			failures.append("MatchFlow missing from the arena")
		else:
			var victory_seen := false
			for _i in 150:
				if match_flow.state == match_flow.MatchState.VICTORY:
					victory_seen = true
					break
				await physics_frame
			if not victory_seen:
				failures.append("the PROUD kill did not reach VICTORY")

	if current_scene != null:
		current_scene.free()
	MatchSetup.selected = null
	MatchSetup.proud = false

	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)
	_finish()

## The real select path: title → start_fight → BossSelect → an optional P
## press (the proud_mode action) → confirm → the Arena. Parks the player in
## melee range and pins every attack but the light, so the next swing is a
## boss_light. Returns the boss, or null (failures recorded).
func _spawn_via_select(press_p: bool):
	MatchSetup.selected = null
	var title_scene: PackedScene = load(TITLE_SCENE)
	var title: Control = title_scene.instantiate()
	root.add_child(title)
	current_scene = title
	await _wait(5)
	title.start_fight()
	var select_ready := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			select_ready = true
			break
	if not select_ready:
		failures.append("start_fight did not reach the boss select screen")
		return null
	var proud_label = current_scene.find_child("ProudLabel", true, false)
	if proud_label == null:
		failures.append("the select screen lacks the PROUD indicator")
	if press_p:
		Input.parse_input_event(_key(KEY_P, true))
		await _wait(2)
		Input.parse_input_event(_key(KEY_P, false))
		await _wait(2)
		if not MatchSetup.proud:
			failures.append("the P press did not toggle PROUD on")
			return null
		if proud_label != null and not String(proud_label.text).contains("ON"):
			failures.append("the PROUD indicator did not flip ON ('%s')" % proud_label.text)
	else:
		if MatchSetup.proud:
			failures.append("PROUD was on before the toggle")
			return null
	Input.parse_input_event(_key(KEY_ENTER, true))
	await _wait(2)
	Input.parse_input_event(_key(KEY_ENTER, false))
	var arena_ready := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "Arena":
			arena_ready = true
			break
	if not arena_ready:
		failures.append("confirm did not reach the arena")
		return null
	var boss = get_first_node_in_group("boss")
	var player = get_first_node_in_group("player")
	if boss == null or player == null:
		failures.append("the arena is missing actors")
		return null
	boss._cooldowns[&"boss_heavy"] = 999.0
	boss._cooldowns[&"boss_light_2"] = 999.0
	player.global_position = boss.global_position + Vector3(0, 0.5, -1.5)
	await _wait(SETTLE_FRAMES)
	return boss

## The first light-swing delta: waits for the parked player's health to
## drop, then reports it. The light's followup fires a recovery later, so
## the first drop is the boss_light payload.
func _take_light_hit(boss) -> float:
	var player = get_first_node_in_group("player")
	var player_health = player.get_node("Health")
	var before := float(player_health.current_health)
	for _i in 900:
		if float(player_health.current_health) < before - 0.01:
			break
		await physics_frame
	return before - float(player_health.current_health)

func _finish() -> void:
	if failures.is_empty():
		print("DIFFICULTY CHECK: PASS (OFF baseline unchanged, real P press spawns the multiplied boss, shared attack data pristine, PROUD kill reaches VICTORY)")
		quit(0)
	else:
		for failure in failures:
			printerr("DIFFICULTY CHECK FAILURE: " + failure)
		quit(1)

func _key(keycode: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _wait(frames: int) -> void:
	for _i in frames:
		await physics_frame
