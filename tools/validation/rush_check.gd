extends SceneTree
## Sprint 45 Boss Rush verification (headless). Run:
##   cmd //c godot --headless --path . -s res://tools/validation/rush_check.gd
## Asserts the roadmap checklist — multiple encounters chained with
## progression preserved appropriately, through the REAL input paths: the
## title's N press arms the rush and the select shows the chain line; the
## pick (MINOTAUR) starts the chain there; a kill reaches the rush VICTORY
## panel (progress + the next challenger) and the save's XP grew; A loads
## the NEXT roster entry into a fresh arena (full health, the XP carried);
## a mid-rush defeat + R resets the CURRENT fight with the rush intact;
## a defeat + T returns to the title and clears the mode; a rush started
## at the LAST entry completes ("RUSH COMPLETE" → the title, the mode
## cleared); PROUD composes with the rush (a proud first boss).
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
	MatchSetup.rush = false
	MatchSetup.rush_start = -1
	MatchSetup.selected = null
	MatchSetup.proud = false

	# --- A. The real entry: the title's N press arms the rush; the select
	# announces the chain; the pick (MINOTAUR, entry 2) starts it. ---
	var title: Control = (load(TITLE_SCENE) as PackedScene).instantiate()
	root.add_child(title)
	current_scene = title
	await _wait(5)
	await _press_key(KEY_N)
	var select_ready := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			select_ready = true
			break
	if not select_ready:
		failures.append("the N press did not reach the boss select")
		_finish()
		return
	if not MatchSetup.rush:
		failures.append("the N press did not arm MatchSetup.rush")
	var rush_label = current_scene.find_child("RushLabel", true, false)
	if rush_label == null or not String(rush_label.text).contains("BOSS RUSH"):
		failures.append("the select screen lacks the rush line")
	for _step in 2:
		await _press_key(KEY_RIGHT)
	await _press_key(KEY_ENTER)
	var boss = await _wait_boss_title("MINOTAUR", "the rush pick")
	if boss == null:
		_finish()
		return
	if MatchSetup.rush_start != 2:
		failures.append("rush_start is %d (expected 2 — the pick)" % MatchSetup.rush_start)

	# --- B. The chain: kill -> the rush VICTORY (progress + next) -> A
	# loads the next entry into a fresh arena with the progression kept. ---
	var flow = current_scene.get_node("MatchFlow")
	var xp_before := float(ProgressionComponent.read_save().get("xp", 0.0))
	boss.get_node("Health").apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.VICTORY):
		failures.append("the MINOTAUR kill never reached VICTORY")
	else:
		var panel_title := String(flow.get_node("MatchOver/VictoryPanel/Title").text)
		var panel_hint := String(flow.get_node("MatchOver/VictoryPanel/Hint").text)
		if not panel_title.contains("VICTORY — 1 OF 8"):
			failures.append("the rush victory panel reads '%s' (expected VICTORY — 1 OF 8)" % panel_title)
		if not panel_hint.contains("NEXT: MEDUSA"):
			failures.append("the rush victory hint reads '%s' (expected NEXT: MEDUSA)" % panel_hint)
		var xp_grew := false
		for _i in 120:
			if float(ProgressionComponent.read_save().get("xp", 0.0)) > xp_before:
				xp_grew = true
				break
			await physics_frame
		if not xp_grew:
			failures.append("the victory XP never reached the save (%.0f stayed)" % xp_before)
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("MEDUSA", "the chain step")
	if boss == null:
		_finish()
		return
	var player = get_first_node_in_group("player")
	var player_health = player.get_node("Health")
	await _wait(SETTLE_FRAMES)
	if not is_equal_approx(float(player_health.current_health), float(player_health.max_health)):
		failures.append("the chained player spawned at %.0f/%.0f (expected full health)" % [
			float(player_health.current_health), float(player_health.max_health)])
	if float(ProgressionComponent.read_save().get("xp", 0.0)) <= xp_before:
		failures.append("the chain lost the progression (save xp %.0f)" % xp_before)

	# --- C. A mid-rush defeat + R resets the CURRENT fight, the rush
	# intact; then the chain continues. ---
	player_health.apply_damage(_lethal())
	flow = current_scene.get_node("MatchFlow")
	var retried_boss = get_first_node_in_group("boss")
	if not await _wait_state(flow, flow.MatchState.DEFEAT):
		failures.append("the lethal hit never reached DEFEAT")
	else:
		await _press_key(KEY_R)
		await _wait(SETTLE_FRAMES)
		if not is_equal_approx(float(player_health.current_health), float(player_health.max_health)):
			failures.append("the rush retry left the player at %.0f/%.0f" % [
				float(player_health.current_health), float(player_health.max_health)])
		if retried_boss == null or retried_boss.boss_title != "MEDUSA":
			failures.append("the rush retry lost the current boss")
		elif not is_equal_approx(float(retried_boss.get_node("Health").current_health),
				float(retried_boss.get_node("Health").max_health)):
			failures.append("the rush retry left the boss wounded")
		if not MatchSetup.rush:
			failures.append("the rush retry cleared the session mode")
	retried_boss.get_node("Health").apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.VICTORY):
		failures.append("the MEDUSA kill never reached VICTORY")
	else:
		var panel_title := String(flow.get_node("MatchOver/VictoryPanel/Title").text)
		if not panel_title.contains("VICTORY — 2 OF 8"):
			failures.append("the second victory panel reads '%s' (expected VICTORY — 2 OF 8)" % panel_title)
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("GIANT SPIDER", "the second chain step")
	if boss == null:
		_finish()
		return

	# --- D. The defeat + T exit: back to the title, the mode cleared. ---
	player = get_first_node_in_group("player")
	player.get_node("Health").apply_damage(_lethal())
	flow = current_scene.get_node("MatchFlow")
	if not await _wait_state(flow, flow.MatchState.DEFEAT):
		failures.append("the spider's lethal hit never reached DEFEAT")
	else:
		await _press_key(KEY_T)
		var title_seen := false
		for _i in 120:
			await physics_frame
			if current_scene != null and current_scene.name == "TitleScreen":
				title_seen = true
				break
		if not title_seen:
			failures.append("the defeat T press did not reach the title")
		if MatchSetup.rush or MatchSetup.rush_start != -1:
			failures.append("the title return did not clear the rush")

	# --- E. The completion: a rush started at the LAST entry finishes.
	# (selected reset = the app-restart equivalence; a live session would
	# resume the select screen on the last pick and navigate from there.) ---
	MatchSetup.selected = null
	await _press_key(KEY_N)
	var select_ready2 := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			select_ready2 = true
			break
	if not select_ready2 or not MatchSetup.rush:
		failures.append("the second rush entry failed to re-arm the mode")
		_finish()
		return
	for _step in 9:
		await _press_key(KEY_RIGHT)
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("ZEUS", "the last-entry rush")
	if boss == null:
		_finish()
		return
	flow = current_scene.get_node("MatchFlow")
	boss.get_node("Health").apply_damage(_lethal())
	if not await _wait_state(flow, flow.MatchState.VICTORY):
		failures.append("the ZEUS kill never reached VICTORY")
	else:
		var panel_title := String(flow.get_node("MatchOver/VictoryPanel/Title").text)
		if not panel_title.contains("RUSH COMPLETE"):
			failures.append("the last victory panel reads '%s' (expected RUSH COMPLETE)" % panel_title)
	await _press_key(KEY_ENTER)
	var title_seen2 := false
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "TitleScreen":
			title_seen2 = true
			break
	if not title_seen2:
		failures.append("the completed rush did not return to the title")
	if MatchSetup.rush:
		failures.append("the completed rush left the session mode armed")

	# --- F. The composition: PROUD rides into the rush's first fight. ---
	MatchSetup.selected = null  # the app-restart equivalence again
	await _press_key(KEY_N)
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			break
	await _press_key(KEY_P)
	if not MatchSetup.proud:
		failures.append("the P press did not arm PROUD for the rush")
	await _press_key(KEY_ENTER)
	boss = await _wait_boss_title("NEW GLADIATOR", "the proud rush")
	if boss != null:
		if not boss.proud:
			failures.append("the rush's first boss spawned normal with PROUD on")
		elif not is_equal_approx(float(boss.get_node("Health").max_health), 125.0):
			failures.append("the proud rush boss has %.0f max health (expected 125)" % float(boss.get_node("Health").max_health))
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
## scene-change observable (the arena's name never changes across the
## chain, so the BOSS identity is the signal).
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

func _wait_title() -> void:
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "TitleScreen":
			return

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
		print("RUSH CHECK: PASS (N arms the rush, the pick starts the chain, the rush victory panel advances with XP kept, mid-rush retry holds, defeat-T clears, last-entry RUSH COMPLETE, PROUD composes)")
		quit(0)
	else:
		for failure in failures:
			printerr("RUSH CHECK FAILURE: " + failure)
		quit(1)
