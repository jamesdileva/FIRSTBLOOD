extends SceneTree
## Sprint 43 Zeus verification (headless). Run:
##   cmd //c godot --headless --path . -s res://tools/validation/zeus_check.gd
## Asserts the roadmap checklist — arena-wide attacks remain readable and
## counterable: ten distinct roster entries; the real select path spawns
## ZEUS (125 HP); the lightning volley: three telegraphed strike zones
## spawn (the player's position + two flanks), the bolts detonate after
## their telegraph, the player INSIDE a zone takes the strike damage, and
## the player who walks OUT during the telegraph takes nothing (the
## counter-play); the storm-claw and the static-burst punish approach.
## Exits 0 on PASS, 1 on FAIL.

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

	# --- A. The roster: ten distinct entries; the tenth is Zeus. ---
	var roster := MatchSetup.roster()
	if roster == null or roster.entries.size() < 10:
		failures.append("the roster holds fewer than ten entries (%s)" % [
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
	var zeus_scene: PackedScene = roster.entries[9].scene
	if zeus_scene == null:
		failures.append("the Zeus entry has no scene")
		quit(1)
		return
	var probe := zeus_scene.instantiate()
	var zeus_title: String = probe.boss_title
	probe.free()
	if zeus_title != "ZEUS":
		failures.append("the tenth boss is '%s', not the ZEUS" % zeus_title)

	# --- B. The real select path spawns Zeus. ---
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
		for _step in 9:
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
		printerr("ZEUS CHECK FAILURE: the arena is missing actors")
		quit(1)
		return
	if boss.boss_title != "ZEUS":
		failures.append("the arena spawned '%s', not the ZEUS" % boss.boss_title)
	if not is_equal_approx(float(boss.get_node("Health").max_health), 125.0):
		failures.append("the Zeus's max health is %.0f (expected 125)" % float(boss.get_node("Health").max_health))
	var player_health = player.get_node("Health")
	boss.movement_speed = 0.0  # park: the strike tests are deterministic
	boss._cooldowns[&"zeus_claw"] = 999.0
	boss._cooldowns[&"zeus_burst"] = 999.0
	player.global_position = boss.global_position + Vector3(-5, 0.5, 0)
	await _wait(SETTLE_FRAMES)

	# --- C. The lightning volley: 3 zones telegraph, the bolts land, the
	# stationary player takes the center strike's 12. ---
	var volley_seen := false
	for _i in 900:
		if get_nodes_in_group("lightning_strikes").size() >= 3:
			volley_seen = true
			break
		await physics_frame
	if not volley_seen:
		failures.append("the Zeus never volleyed at range (no 3-strike group)")
	else:
		var struck := false
		for _i in 120:
			if float(player_health.current_health) < 100.0:
				struck = true
				break
			await physics_frame
		if not struck:
			failures.append("the lightning bolt never landed on a stationary player")
		elif not is_equal_approx(float(player_health.current_health), 88.0):
			failures.append("the strike took %.1f (expected 12)" % [
				100.0 - float(player_health.current_health),
			])

	# --- D. The counter-play: the player walks out during the telegraph →
	# the bolts land on the marked (now empty) zones → no damage. ---
	player_health.heal(999.0)
	player.global_position = boss.global_position + Vector3(-5, 0.5, 0)
	var volley2_seen := false
	for _i in 900:
		if get_nodes_in_group("lightning_strikes").size() >= 3:
			volley2_seen = true
			break
		await physics_frame
	if not volley2_seen:
		failures.append("the Zeus's second volley never spawned")
	else:
		# walk out during the telegraph: the flanks sit perpendicular to the
		# boss-player line (±Z here) — the counter-walk is +X (perpendicular
		# to the flank line): 3 m in 0.6 s at 5 m/s = 3 m ✓
		Input.action_press("move_right")
		await _wait(SETTLE_FRAMES)
		Input.action_release("move_right")
		var strike_hit := false
		for _i in 120:
			if float(player_health.current_health) < 100.0:
				strike_hit = true
				break
			await physics_frame
		if strike_hit:
			failures.append("a player who walked out took a strike (%.1f)" % [
				100.0 - float(player_health.current_health),
			])

	# --- E. The storm-claw and the static-burst punish approach. ---
	player_health.heal(999.0)
	player.global_position = boss.global_position + Vector3(-1.5, 0.5, 0)
	await _wait(SETTLE_FRAMES)
	var claw := DamageEvent.new()
	claw.source = player
	claw.amount = 0.0  # zero: the claw's damage comes from the payload; we
	# just need the boss to swing — instead, assert via the boss's HP: the
	# claw's damage lands on the PLAYER. Drive it honestly: the boss's
	# claw hitbox hits the player's hurtbox when the boss attacks. Force the
	# claw's cooldown and let the boss swing:
	boss._cooldowns.clear()
	boss._cooldowns[&"zeus_volley"] = 999.0
	boss._cooldowns[&"zeus_burst"] = 999.0
	await _wait(SETTLE_FRAMES)
	var claw_seen := false
	for _i in 900:
		if float(player_health.current_health) < 100.0:
			claw_seen = true
			break
		await physics_frame
	if not claw_seen:
		failures.append("the Zeus never clawed a point-blank player")
	elif not is_equal_approx(float(player_health.current_health), 84.0):
		failures.append("the claw took %.1f (expected 16)" % [
			100.0 - float(player_health.current_health),
		])

	# --- F. The static-burst: the point-blank HEAVY punish. ---
	player_health.heal(999.0)
	boss._cooldowns.clear()
	boss._cooldowns[&"zeus_volley"] = 999.0
	boss._cooldowns[&"zeus_claw"] = 999.0
	await _wait(SETTLE_FRAMES)
	var burst_seen := false
	for _i in 900:
		if boss.state == boss.State.TELEGRAPH and boss._current_attack != null \
				and boss._current_attack.attack_id == &"zeus_burst":
			burst_seen = true
			break
		await physics_frame
	if not burst_seen:
		failures.append("the Zeus never burst point-blank")
	else:
		await _wait(int(boss._current_attack.telegraph_duration * 60.0) + 60)
		if not is_equal_approx(float(player_health.current_health), 80.0):
			failures.append("the burst took %.1f (expected 20)" % [
				100.0 - float(player_health.current_health),
			])

	# the Zeus's natural defeat: the 999 kill → the DEFEAT
	var kill := DamageEvent.new()
	kill.source = player
	kill.amount = 999.0
	boss.get_node("Health").apply_damage(kill)
	if not boss.is_dead():
		failures.append("the Zeus did not die from the kill")
	else:
		var match_flow = current_scene.get_node_or_null("MatchFlow")
		if match_flow == null:
			printerr("ZEUS CHECK FAILURE: MatchFlow missing")
			quit(1)
			return
		var victory_seen := false
		for _i in 150:
			if match_flow.state == match_flow.MatchState.VICTORY:
				victory_seen = true
				break
			await physics_frame
		if not victory_seen:
			failures.append("the kill did not reach VICTORY")

	arena.free()
	MatchSetup.selected = null

	if FileAccess.file_exists(check_save):
		DirAccess.remove_absolute(check_save)

	if failures.is_empty():
		print("ZEUS CHECK: PASS (roster, 3-strike volley lands on stationary, walk-out counters it, claw+burst punish approach, natural defeat)")
		quit(0)
	else:
		for failure in failures:
			printerr("ZEUS CHECK FAILURE: " + failure)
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
