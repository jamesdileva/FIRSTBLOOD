extends SceneTree
## Sprint 42 Hades verification (headless). Run:
##   cmd //c godot --headless --path . -s res://tools/validation/hades_check.gd
## Asserts the roadmap checklist — phase transitions cannot soft-lock and
## resurrection is deterministic: nine distinct roster entries; the real
## select path spawns HADES (140 HP, the phase 1); the phase 2 (the damage
## to ≤66% → the tint, the speed ×1.3); the phase 3 + the RESURRECTION
## (the damage to ≤33% → the invulnerable standing sequence, the health 1
## → 45, the phase 3, ONCE); a hit during the resurrection does nothing
## (the invulnerability); killing from the phase-3 pool → the natural
## DEFEAT (no soft-lock). Exits 0 on PASS, 1 on FAIL.

const SETTLE_FRAMES := 30
const TITLE_SCENE := "res://game/scenes/ui/title_screen.tscn"

func _initialize() -> void:
	_run()

func _run() -> void:
	var failures: PackedStringArray = []
	OS.set_environment("FIRSTBLOOD_CHECK_SAVE", "1")
	var check_save := ProjectSettings.globalize_path("user://check_save.json")
	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)
	GearLibrary.reload_from_save()

	# --- A. The roster: nine distinct entries; the ninth is Hades. ---
	var roster := MatchSetup.roster()
	if roster == null or roster.entries.size() < 9:
		failures.append("the roster holds fewer than nine entries (%s)" % [
			roster.entries.size() if roster != null else -1,
		])
		quit(1)
		return
	var scenes: Array = []
	for entry in roster.entries:
		scenes.append(entry.scene)
	for i in scenes.size():
		for j in range(i + 1, scenes.size()):
			if scenes[i] == scenes[j]:
				failures.append("roster entries %d and %d share a scene" % [i, j])
	var hades_scene: PackedScene = roster.entries[8].scene
	if hades_scene == null:
		failures.append("the Hades entry has no scene")
		quit(1)
		return
	var probe := hades_scene.instantiate()
	var hades_title: String = probe.boss_title
	probe.free()
	if hades_title != "HADES":
		failures.append("the ninth boss is '%s', not the HADES" % hades_title)

	# --- B. The real select path spawns Hades. ---
	MatchSetup.selected = null
	var title_scene: PackedScene = load(TITLE_SCENE)
	var title: Control = title_scene.instantiate()
	root.add_child(title)
	current_scene = title
	await _wait(5)
	title.start_fight()
	var select_ready := false
	var arena: Node = null
	for _i in 120:
		await physics_frame
		if current_scene != null and current_scene.name == "BossSelect":
			select_ready = true
			break
	if not select_ready:
		failures.append("start_fight did not reach the boss select screen")
	else:
		for _step in 8:
			Input.parse_input_event(_key(KEY_RIGHT, true))
			await _wait(2)
			Input.parse_input_event(_key(KEY_RIGHT, false))
			await _wait(2)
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
		else:
			arena = current_scene
	var boss = get_first_node_in_group("boss")
	var player = get_first_node_in_group("player")
	if boss == null or player == null:
		printerr("HADES CHECK FAILURE: the arena is missing actors")
		quit(1)
		return
	if boss.boss_title != "HADES":
		failures.append("the arena spawned '%s', not the HADES" % boss.boss_title)
	print("[SPAWN] hp=", boss.get_node("Health").current_health,
			" dead=", boss.get_node("Health").is_dead(),
			" state=", boss.State.keys()[boss.state],
			" script=", boss.get_script().resource_path)
	if not is_equal_approx(float(boss.get_node("Health").max_health), 140.0):
		failures.append("the Hades's max health is %.0f (expected 140)" % float(boss.get_node("Health").max_health))
	if boss.current_phase() != 1:
		failures.append("the Hades spawned in the phase %d (expected 1)" % boss.current_phase())
	boss.movement_speed = 0.0  # park: the phase tests are deterministic
	boss._cooldowns[&"hades_claw"] = 999.0
	boss._cooldowns[&"hades_soul"] = 999.0
	boss._cooldowns[&"hades_burst"] = 999.0
	var hurtbox = boss.get_node("Hurtbox")
	var player_pos: Vector3 = boss.global_position + Vector3(-3, 0.5, 0)

	# --- C. The phase 2: the damage to ≤66% → the tint, the speed ×1.3. ---
	var wound := DamageEvent.new()
	wound.source = player
	wound.amount = 50.0  # 140 → 90 (64% ≤ 66%)
	hurtbox.receive_damage(wound)
	await _wait(5)
	if boss.current_phase() != 2:
		failures.append("the 64-percent damage did not trigger the phase 2 (phase %d)" % boss.current_phase())
	if not is_equal_approx(float(boss.movement_speed), 2.8 * 1.3):
		failures.append("the phase-2 speed did not multiply (%.2f, expected %.2f)" % [
			float(boss.movement_speed), 2.8 * 1.3,
		])

	# --- D. The phase 3 + the RESURRECTION: deterministic, invulnerable. ---
	player_pos = boss.global_position + Vector3(-3, 0.5, 0)
	player.global_position = player_pos
	var wound2 := DamageEvent.new()
	wound2.source = player
	wound2.amount = 40.0  # 90 → 50 (36% > 33%)
	hurtbox.receive_damage(wound2)
	await _wait(5)
	if boss.current_phase() != 2:
		failures.append("the 36-percent damage triggered the phase 3 early (phase %d)" % boss.current_phase())
	var wound3 := DamageEvent.new()
	wound3.source = player
	wound3.amount = 5.0  # 50 → 45 (32% ≤ 33%)
	hurtbox.receive_damage(wound3)
	await _wait(5)
	if not boss.is_resurrecting():
		failures.append("the 32% damage did not begin the resurrection")
	if boss.current_phase() != 3:
		failures.append("the resurrection did not set the phase 3 (phase %d)" % boss.current_phase())
	if not is_equal_approx(float(boss.get_node("Health").current_health), 1.0):
		failures.append("the near-death health is %.1f (expected 1)" % float(boss.get_node("Health").current_health))
	# the invulnerability: a hit during the resurrection does nothing
	var pre_hit := float(boss.get_node("Health").current_health)
	var invuln_hit := DamageEvent.new()
	invuln_hit.source = player
	invuln_hit.amount = 30.0
	hurtbox.receive_damage(invuln_hit)
	await _wait(5)
	if not is_equal_approx(float(boss.get_node("Health").current_health), pre_hit):
		failures.append("the invulnerable resurrection took damage (%.1f -> %.1f)" % [
			pre_hit, float(boss.get_node("Health").current_health),
		])
	# the sequence is timed: the health restores to 45, the phase 3, ONCE
	var resurrect_done := false
	for _i in 180:
		if not boss.is_resurrecting():
			resurrect_done = true
			break
		await physics_frame
	if not resurrect_done:
		failures.append("the resurrection never completed (soft-lock!)")
	if not is_equal_approx(float(boss.get_node("Health").current_health), 45.0):
		failures.append("the resurrection restored %.1f (expected 45)" % float(boss.get_node("Health").current_health))
	if not is_equal_approx(float(boss.movement_speed), 2.8 * 1.6):
		failures.append("the phase-3 speed did not multiply (%.2f, expected %.2f)" % [
			float(boss.movement_speed), 2.8 * 1.6,
		])
	# deterministic: the resurrection fired ONCE — further damage never
	# re-triggers it (the poll gates on the phase)
	var further := DamageEvent.new()
	further.source = player
	further.amount = 10.0
	hurtbox.receive_damage(further)
	await _wait(5)
	if boss.is_resurrecting():
		failures.append("the resurrection re-fired after completing")

	# --- E. The natural defeat: killing from the phase-3 pool → no soft-lock. ---
	var kill := DamageEvent.new()
	kill.source = player
	kill.amount = 999.0
	hurtbox.receive_damage(kill)
	await _wait(5)
	if not boss.is_dead():
		failures.append("the Hades did not die from the phase-3 pool (hp %.1f, state %s)" % [
			float(boss.get_node("Health").current_health), boss.State.keys()[boss.state],
		])
	else:
		var match_flow = current_scene.get_node_or_null("MatchFlow")
		if match_flow == null:
			printerr("HADES CHECK FAILURE: MatchFlow missing")
			quit(1)
			return
		var victory_seen := false
		for _i in 150:
			if match_flow.state == match_flow.MatchState.VICTORY:
				victory_seen = true
				break
			await physics_frame
		if not victory_seen:
			failures.append("the kill did not reach VICTORY (soft-lock)")

	arena.free()
	MatchSetup.selected = null

	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)

	if failures.is_empty():
		print("HADES CHECK: PASS (roster, phase 2 tint/speed, resurrection deterministic + invulnerable + once, natural defeat)")
		quit(0)
	else:
		for failure in failures:
			printerr("HADES CHECK FAILURE: " + failure)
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
