extends BossController
## Sprint 43 (D-117/118): the Zeus — a ranged arena-control boss. The
## lightning volley spawns three telegraphed strike zones (the player's
## position plus two perpendicular flanks — the arena-wide pressure) — the
## markers show the danger zones BEFORE the bolts land (the counter-play:
## walk out). The strikes detonate through the honest receive_damage path
## via the shared LightningStrike node.

func _push_payload(attack: BossAttackData) -> void:
	super._push_payload(attack)
	# Sprint 43 (D-117): the lightning volley's strikes spawn at the
	# telegraph's start — the markers show the zones before the bolts land.
	if attack.attack_shape == &"lightning":
		_spawn_lightning_volley(attack)

func _spawn_lightning_volley(attack: BossAttackData) -> void:
	if _target == null:
		return
	var player_pos: Vector3 = _target.global_position
	var to_player := player_pos - global_position
	to_player.y = 0.0
	var perp := Vector3.ZERO
	if to_player.length() > 0.05:
		perp = Vector3(-to_player.z, 0, to_player.x).normalized() * 1.8
	else:
		perp = Vector3(1.8, 0, 0)
	for offset in [Vector3.ZERO, perp, -perp]:
		var strike := LightningStrike.new()
		strike.strike_damage = _proud_damage(attack.damage)
		strike.strike_radius = 1.2
		strike.strike_telegraph = 0.6
		strike.target_mask = CombatTypes.hurtbox_layer(CombatTypes.Faction.PLAYER)
		strike.position = player_pos + offset + Vector3(0, 0.1, 0)
		get_parent().add_child(strike)
