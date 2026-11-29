extends SceneTree
## Sprint 46 Endless Survival verification (headless). Run:
##   cmd //c godot --headless --path . -s res://tools/validation/survival_check.gd
## Asserts the roadmap checklist — wave survival reuses the boss systems
## unchanged, through the REAL input paths: the title's S press spawns
## wave 1 DIRECTLY (the select skipped — the New Gladiator, scale 1.0);
## a kill reaches "WAVE 1 CLEARED — A — NEXT: SPARRING GLADIATOR" with the
## save XP grown; A loads the next wave fresh (full health, XP kept); the
## roster WRAPS with escalation (wave 11 = the New Gladiator again at 150
## max HP, scale 1.5); a death reads "SURVIVED N WAVES", R retries the
## CURRENT wave (both sides restored, the mode intact), T quits to the
## title with the mode cleared; PROUD composes (a proud wave-1 boss).
## Exits 0 on PASS, 1 on FAIL.

const SETTLE_FRAMES := 30
const TITLE_SCENE := "res://game/scenes/ui/title_screen.tscn"

var failures: PackedStringArray = []

func _initialize() -> void:
	# The watchdog: a mid-run script error aborts the coroutine and quit()
	# never runs — the headless engine would idle forever. Bound the run.
	create_timer(240.0).timeout.connect(func() -> void:
		printerr("SURVIVAL CHECK FAILURE: watchdog timeout (240 s) — an unawaited script error likely aborted the run")
		quit(1)
	)
	_run()

func _run() -> void:
	OS.set_environment("FIRSTBLOOD_CHECK_SAVE", "1")
	var check_save := ProjectSettings.globalize_path("user://check_save.json")
	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)
	GearLibrary.reload_from_save()
	MatchSetup.rush = false
	MatchSetup.rush_start = -1
	MatchSetup.survival = false
	MatchSetup.wave_number = 0
	MatchSetup.selected = null
	MatchSetup.proud = false

	# --- A. The real entry: the title's S press spawns wave 1 directly. ---
	var title: Control = (load(TITLE_SCENE) as PackedScene).instantiate()
	root.add_child(title)
	current_scene = title
	await _wait(5)
	await _press_key(KEY_S)
	var boss = await _wait_boss_title("NEW GLADIATOR", "wave 1")
	if boss == null:
		_finish()
		return
	if not MatchSetup.survival or MatchSetup.wave_number != 1:
		failures.append("the S press did not arm survival at wave 1 (survival=%s, wave=%d)" % [
			MatchSetup.survival, MatchSetup.wave_number,
		])
	if not is_equal_approx(float(boss.wave_scale), 1.0):
		failures.append("wave 1 spawned at scale %.2f (expected 1.0)" % float(boss.wave_scale))
	if not is_equal_approx(float(boss.get_node("Health").max_health), 100.0):
		failures.append("wave 1 max health is %.0f (expected 100)" % float(boss.get_node("Health").max_health))

	# --- B. The chain: kill -> WAVE 1 CLEARED -> A loads wave 2 fresh. ---
	var flow = current_scene.get_node("MatchFlow")
	var xp_before := float(ProgressionComponent.read_save().get("xp", 0.0))
	boss.get_node("Health").apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.VICTORY):
		failures.append("the wave-1 kill never reached VICTORY")
	else:
		var panel_title := String(flow.get_node("MatchOver/VictoryPanel/Title").text)
		var panel_hint := String(flow.get_node("MatchOver/VictoryPanel/Hint").text)
		if not panel_title.contains("WAVE 1 CLEARED"):
			failures.append("the wave victory panel reads '%s' (expected WAVE 1 CLEARED)" % panel_title)
		if not panel_hint.contains("NEXT: SPARRING GLADIATOR"):
			failures.append("the wave hint reads '%s' (expected NEXT: SPARRING GLADIATOR)" % panel_hint)
		var xp_grew := false
		for _i in 120:
			if float(ProgressionComponent.read_save().get("xp", 0.0)) > xp_before:
				xp_grew = true
				break
			await physics_frame
		if not xp_grew:
			failures.append("the wave XP never reached the save (%.0f stayed)" % xp_before)
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("SPARRING GLADIATOR", "wave 2")
	if boss == null:
		_finish()
		return
	flow = current_scene.get_node("MatchFlow")  # the fresh arena's flow
	var player = get_first_node_in_group("player")
	var player_health = player.get_node("Health")
	await _wait(SETTLE_FRAMES)
	if not is_equal_approx(float(player_health.current_health), float(player_health.max_health)):
		failures.append("the wave-2 player spawned at %.0f/%.0f (expected full health)" % [
			float(player_health.current_health), float(player_health.max_health)])
	if float(ProgressionComponent.read_save().get("xp", 0.0)) <= xp_before:
		failures.append("the wave chain lost the progression (save xp %.0f)" % xp_before)

	# --- C. The wrap + escalation: fast-forward to wave 10, kill, wave 11
	# wraps to the New Gladiator at scale 1.5 (150 max HP). ---
	MatchSetup.wave_number = 10  # the static fast-forward (the loop math is
	# what's under test; the chaining itself is proven by phases A/B)
	boss.get_node("Health").apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.VICTORY):
		failures.append("the wave-10 kill never reached VICTORY")
	else:
		var panel_title := String(flow.get_node("MatchOver/VictoryPanel/Title").text)
		var panel_hint := String(flow.get_node("MatchOver/VictoryPanel/Hint").text)
		if not panel_title.contains("WAVE 10 CLEARED"):
			failures.append("the wrapped panel reads '%s' (expected WAVE 10 CLEARED)" % panel_title)
		if not panel_hint.contains("NEXT: NEW GLADIATOR"):
			failures.append("the wrapped hint reads '%s' (expected NEXT: NEW GLADIATOR)" % panel_hint)
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("NEW GLADIATOR", "wave 11 (the wrap)")
	if boss == null:
		_finish()
		return
	flow = current_scene.get_node("MatchFlow")  # the fresh arena's flow
	if MatchSetup.wave_number != 11:
		failures.append("the wave counter is %d (expected 11)" % MatchSetup.wave_number)
	if not is_equal_approx(float(boss.wave_scale), 1.5):
		failures.append("wave 11 spawned at scale %.2f (expected 1.5)" % float(boss.wave_scale))
	if not is_equal_approx(float(boss.get_node("Health").max_health), 150.0):
		failures.append("wave 11 max health is %.0f (expected 150 = 100 x 1.5)" % float(boss.get_node("Health").max_health))
	# D-121: the escalation never touches the warning windows.
	var light: BossAttackData = boss.attacks[0]
	if not is_equal_approx(boss._telegraph_time(light), light.telegraph_duration):
		failures.append("wave 11 scaled the telegraph (%.3f vs %.3f)" % [
			boss._telegraph_time(light), light.telegraph_duration,
		])

	# --- D. The death end: SURVIVED 10 WAVES; R retries the wave, T quits. ---
	player = get_first_node_in_group("player")
	player_health = player.get_node("Health")  # the wave-11 arena's handles
	player_health.apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.DEFEAT):
		failures.append("the wave-11 death never reached DEFEAT")
	else:
		var defeat_title := String(flow.get_node("MatchOver/DefeatPanel/Title").text)
		if not defeat_title.contains("SURVIVED 10 WAVES"):
			failures.append("the survival defeat reads '%s' (expected SURVIVED 10 WAVES)" % defeat_title)
		await _press_key(KEY_R)
		await _wait(SETTLE_FRAMES)
		if not is_equal_approx(float(player_health.current_health), float(player_health.max_health)):
			failures.append("the wave retry left the player at %.0f/%.0f" % [
				float(player_health.current_health), float(player_health.max_health)])
		var retried_boss = get_first_node_in_group("boss")
		if retried_boss == null or retried_boss.boss_title != "NEW GLADIATOR":
			failures.append("the wave retry lost the current wave's boss")
		elif not is_equal_approx(float(retried_boss.get_node("Health").max_health), 150.0):
			failures.append("the wave retry respawned the boss unscaled (%.0f)" % float(retried_boss.get_node("Health").max_health))
		if not MatchSetup.survival or MatchSetup.wave_number != 11:
			failures.append("the wave retry disturbed the run (wave %d)" % MatchSetup.wave_number)
	player.get_node("Health").apply_damage(_lethal())
	if await _wait_state(flow, flow.MatchState.DEFEAT):
		await _press_key(KEY_T)
		if not await _wait_title():
			failures.append("the survival defeat T press did not reach the title")
		if MatchSetup.survival or MatchSetup.wave_number != 0:
			failures.append("the title return did not clear the survival run")

	# --- E. The composition: PROUD rides into survival's wave 1. ---
	await _press_key(KEY_ENTER)  # the select (clears survival; PROUD next)
	var select_ready := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			select_ready = true
			break
	if not select_ready:
		failures.append("the composition ENTER press did not reach the select")
		_finish()
		return
	await _press_key(KEY_P)
	if not MatchSetup.proud:
		failures.append("the P press did not arm PROUD for survival")
	await _press_key(KEY_ESCAPE)  # ui_cancel: back to the title
	if not await _wait_title():
		failures.append("the select Esc press did not return to the title")
	await _press_key(KEY_S)
	boss = await _wait_boss_title("NEW GLADIATOR", "the proud wave 1")
	if boss != null:
		if not boss.proud:
			failures.append("survival wave 1 spawned normal with PROUD on")
		elif not is_equal_approx(float(boss.get_node("Health").max_health), 125.0):
			failures.append("the proud wave-1 boss has %.0f max health (expected 125)" % float(boss.get_node("Health").max_health))
	player = get_first_node_in_group("player")
	if player != null:
		player.get_node("Health").apply_damage(_lethal())
		flow = current_scene.get_node("MatchFlow")
		if await _wait_state(flow, flow.MatchState.DEFEAT):
			await _press_key(KEY_T)
			await _wait_title()
	MatchSetup.proud = false

	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)
	_finish()

## Polls for a live boss with the expected title in the boss group — the
## scene-change observable (the arena's name never changes across waves).
func _wait_boss_title(expected: String, label: String):
	var seen = null
	for _i in 240:
		await physics_frame
		var boss = get_first_node_in_group("boss")
		if boss != null and boss.is_inside_tree() and boss.boss_title == expected:
			seen = boss
			break
	if seen == null:
		failures.append("%s: the arena never spawned %s" % [label, expected])
	else:
		await _wait(SETTLE_FRAMES)
	return seen

func _wait_state(flow, target_state, frames := 180) -> bool:
	for _i in frames:
		if flow.state == target_state:
			return true
		await physics_frame
	return false

func _wait_title() -> bool:
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "TitleScreen":
			return true
	return false

func _press_key(keycode: Key) -> void:
	Input.parse_input_event(_key(keycode, true))
	await _wait(2)
	Input.parse_input_event(_key(keycode, false))
	await _wait(2)

func _lethal() -> DamageEvent:
	var event := DamageEvent.new()
	event.source = get_first_node_in_group("player")
	event.amount = 999.0
	return event

func _key(keycode: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _wait(frames: int) -> void:
	for _i in frames:
		await physics_frame

func _finish() -> void:
	if failures.is_empty():
		print("SURVIVAL CHECK: PASS (S spawns wave 1 directly, the wave chain keeps XP, the roster wraps escalated at wave 11, SURVIVED-N defeat with wave retry, defeat-T clears, PROUD composes)")
		quit(0)
	else:
		for failure in failures:
			printerr("SURVIVAL CHECK FAILURE: " + failure)
		quit(1)
