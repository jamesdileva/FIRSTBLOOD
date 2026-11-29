class_name BossController
extends CharacterBody3D
## Reusable boss framework (guide §11, Sprint 10): brain-driven state machine,
## target tracking, weighted data-driven attacks, health, defeat. Sprint 11
## inserts TELEGRAPH into the attack flow, Sprints 13/14 add stagger/breakout —
## this controller is the host for all of it.

signal state_changed(new_state: State)
signal defeated
## D-037: emitted when the boss's guard negates an attack — feedback hook.
signal boss_blocked(event: DamageEvent)
## Sprint 13: emitted when a stagger opens the punish window.
signal stagger_started

enum State { OBSERVE, APPROACH, SELECT_ATTACK, TELEGRAPH, ATTACK, RECOVERY, GUARD, STAGGERED, BREAKOUT, DEAD }

## Sprint 25: presentation metadata — the name the HUD shows for this boss.
@export var boss_title := "NEW GLADIATOR"
@export var attacks: Array[BossAttackData] = []
@export var movement_speed := 3.0
## Sprint 34 (D-099): flat shell soak on incoming damage (floored at 1) —
## EXCEPT while STAGGERED: the shell cracks, the punish window takes full
## damage. 0 = unarmored (every other boss).
@export var armor := 0.0
## Sprint 35 (D-101): the enrage — crossed once at this fraction of max
## health (0 = never), the boss's movement multiplies and it tints red.
## The pursuit is feet, not HP.
@export var enrage_threshold := 0.0
@export var enrage_speed_multiplier := 1.0
## Sprint 44 (D-117/118): the PROUD mode's multipliers — the behavior
## changes primary, the HP inflation modest. The arena sets `proud = true`
## at the spawn; `_ready` applies the multipliers. The shared attack
## resources are NEVER mutated: the multipliers apply at the read sites.
@export var proud := false
const PROUD_HEALTH_MULTIPLIER := 1.25
const PROUD_DAMAGE_MULTIPLIER := 1.35
const PROUD_SPEED_MULTIPLIER := 1.25
const PROUD_TELEGRAPH_MULTIPLIER := 0.8
const PROUD_COOLDOWN_MULTIPLIER := 0.8
## Sprint 46 (D-121): the survival escalation — ≥1 multiplies the spawn's
## health and the damage reads (never the telegraphs/cooldowns: the waves
## stay readable). The arena sets it from MatchSetup.wave_scale().
@export var wave_scale := 1.0
@export var acceleration := 20.0
@export var deceleration := 25.0
@export var turn_speed := 8.0
## Sprint 17: the Colosseum is round — radial bound inside the wall ring.
@export var arena_radius := 16.0

@export_group("Breakout")
## Sprint 14 (D-045): a hit with this attack id during the stagger window
## breaks the boss out — the player's finisher tag.
@export var breakout_attack_id := StringName("finisher_01")
## Finishers needed inside one stagger window (MVP 1; Sprint 39 chains).
@export var breakout_finishers := 1
## Readable recovery after the breakout, then defend-or-attack (D-046).
@export var breakout_duration := 0.8

@export_group("Spacing")
## D-060 (playtest note): the boss visibly creates space when the target
## hugs it — this band replaces the old narrow min-range-only back-off.
@export var back_off_distance := 1.4

@export_group("Strings")
## D-040: post-string opening (architecture: "predictable recovery"). The
## boss stands down this long after a melee string ends, so the player gets
## a real window to act. A teaching boss pauses; a DPS-check boss doesn't.
@export var string_pause := 1.2

@export_group("Guard")
## Sprint 12 "basic defense" (D-037): raised after strings; negates NORMAL
## hits and reduces HEAVY/SPECIAL ones.
@export var guard_duration := 1.0
@export var guard_cooldown := 5.0
@export var guard_chance := 0.4
@export var guard_heavy_multiplier := 0.4

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
var _target: Node3D
var _cooldowns: Dictionary = {}
var _current_attack: BossAttackData
var _rng := RandomNumberGenerator.new()
var _telegraph_marker: MeshInstance3D
var _telegraph_aura: MeshInstance3D
var _telegraph_mat: StandardMaterial3D
var _guard_aura: MeshInstance3D
var _guard_mat: StandardMaterial3D
var _stagger_aura: MeshInstance3D
var _stagger_mat: StandardMaterial3D
var _finishers_in_stagger := 0
var _sword_pivot: Node3D
var _spawn_position := Vector3.ZERO
var _pause_left := 0.0
var _flinch := 0.0
var _freeze_left := 0.0
var _frozen_speed := 0.0
## Sprint 31 (D-092): the scene's attack footprint, captured before any
## per-attack scaling.
var _base_hitbox_size := Vector3.ZERO
## Sprint 32 (D-094/096): the mirror window and the once-per-attack shape
## dispatch guard.
var _mirror_left := 0.0
var _mirror_power := 0.0
var _shape_fired := false
## Sprint 35 (D-101): the enrage state.
var _enraged := false
var _spawn_speed := 0.0

const BOSS_PROJECTILE_SPEED := 10.0
var state_elapsed := 0.0

@onready var _attack_hitbox: HitboxComponent = $AttackHitbox
@onready var _visual: Node3D = $Visual
@onready var _hurtbox: HurtboxComponent = $Hurtbox
@onready var _health: HealthComponent = $Health
@onready var _stagger: StaggerComponent = $Stagger
@onready var _hitbox_shape: CollisionShape3D = $AttackHitbox/CollisionShape3D

var state: State = State.OBSERVE:
	set(value):
		if value == state:
			return
		state = value
		state_elapsed = 0.0
		state_changed.emit(value)

func _ready() -> void:
	_spawn_position = global_position
	_rng.randomize()
	if attacks.is_empty():
		push_warning("BossController has no attacks — it will observe but never fight.")
	_spawn_speed = movement_speed
	if proud or not is_equal_approx(wave_scale, 1.0):
		_apply_spawn_multipliers()
	_build_telegraph_visuals()
	_build_guard_visuals()
	_build_stagger_visuals()
	_sword_pivot = get_node_or_null("Visual/SwordPivot")
	_health.died.connect(_on_died)
	_stagger.staggered.connect(_enter_stagger)
	_attack_hitbox.hit_landed.connect(func(_event: DamageEvent, _target: HurtboxComponent) -> void:
		HitFeedback.request_hit_stop(30))
	# D-033 with the Sprint 12 guard: the hurtbox signal is still the boss's
	# resolved path, but an active GUARD negates/reduces before health.
	_hurtbox.damaged.connect(_resolve_incoming_damage)

## Sprint 44 (D-117/118) + Sprint 46 (D-121): the spawn multipliers — the
## PROUD mode and the survival escalation both apply ONCE at the _ready.
## Health multiplies directly (proud ×1.25, wave ×scale); speed only
## under proud; damage multiplies at the read sites through the helper.
## Telegraphs and cooldowns NEVER scale with the wave — the waves stay
## readable (the experiment's own contract). The shared attack resources
## stay pristine (D-117).
func _apply_spawn_multipliers() -> void:
	_health.max_health *= (PROUD_HEALTH_MULTIPLIER if proud else 1.0) * wave_scale
	_health.current_health = _health.max_health
	if proud:
		movement_speed *= PROUD_SPEED_MULTIPLIER

## Sprint 44/46: the scaled damage read — every boss damage source
## (payload, projectile, mirror, lightning) multiplies through here.
func _proud_damage(amount: float) -> float:
	return amount * (PROUD_DAMAGE_MULTIPLIER if proud else 1.0) * wave_scale

## Sprint 44: the telegraph's multiplied duration — the Proud mode shortens
## the warnings (the behavior change is primary, D-118).
func _telegraph_time(attack: BossAttackData) -> float:
	return attack.telegraph_duration * (PROUD_TELEGRAPH_MULTIPLIER if proud else 1.0)

## Sprint 44: the cooldown's multiplied duration — the Proud boss renews
## pressure faster.
func _cooldown_time(attack: BossAttackData) -> float:
	return attack.cooldown * (PROUD_COOLDOWN_MULTIPLIER if proud else 1.0)

func _physics_process(delta: float) -> void:
	# Sprint 15 hit-stop: the whole actor freezes while the window holds.
	if Time.get_ticks_msec() < HitFeedback.hit_stop_until_msec:
		velocity = Vector3.ZERO
		return
	state_elapsed += delta
	_tick_cooldowns(delta)
	# Sprint 30: the freeze spell's root timer.
	if _freeze_left > 0.0:
		_freeze_left -= delta
		if _freeze_left <= 0.0:
			_freeze_left = 0.0
			movement_speed = _frozen_speed
			_apply_frozen_tint(false)
	# Sprint 32: the mirror shield's timer.
	if _mirror_left > 0.0:
		_mirror_left -= delta
		if _mirror_left <= 0.0:
			_mirror_left = 0.0
			_apply_mirror_tint(false)
	# Sprint 35 (D-101): the enrage poll — crossed once, never un-enrages
	# within the fight.
	if not _enraged and enrage_threshold > 0.0 and not is_dead() \
			and _health.current_health <= _health.max_health * enrage_threshold:
		_enrage()
	if _target == null or not is_instance_valid(_target):
		_target = get_tree().get_first_node_in_group("player") as Node3D
	match state:
		State.DEAD:
			# Corpse: no attacks, no movement, just settle.
			velocity.x = 0.0
			velocity.z = 0.0
			_apply_gravity(delta)
			move_and_slide()
		State.OBSERVE:
			_observe_physics(delta)
		State.APPROACH:
			_approach_physics(delta)
		State.SELECT_ATTACK:
			_select_attack()
		State.TELEGRAPH:
			_telegraph_physics(delta)
		State.ATTACK:
			_attack_physics(delta)
		State.RECOVERY:
			_recovery_physics(delta)
		State.GUARD:
			_guard_physics(delta)
		State.STAGGERED:
			_staggered_physics(delta)
	_enforce_arena_bounds()
	_animate_sword(delta)
	# Sprint 15 flinch: a small tilt kick that decays back to rest.
	_flinch *= exp(-9.0 * delta)
	_visual.rotation.z = _flinch * 0.3

func is_dead() -> bool:
	return state == State.DEAD

## Sprint 15: current hit-reaction tilt (0..1), for verification and feel.
func flinch_level() -> float:
	return _flinch

## Sprint 30 (D-091): the freeze spell roots movement for the duration —
## the state machine keeps running (the boss still telegraphs and swings),
## only the feet stop. Tinted ice-blue while held.
func freeze_for(duration: float) -> void:
	if state == State.DEAD:
		return
	if _freeze_left <= 0.0:
		_frozen_speed = movement_speed
		_apply_frozen_tint(true)
	movement_speed = 0.0
	_freeze_left = duration

func is_frozen() -> bool:
	return _freeze_left > 0.0

func _apply_frozen_tint(frozen: bool) -> void:
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body == null:
		return
	if frozen:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.55, 0.75, 0.95)
		body.material_override = material
	else:
		body.material_override = null

## Clean reset for retry flows (roadmap: "boss can be reset cleanly").
func reset() -> void:
	global_position = _spawn_position
	velocity = Vector3.ZERO
	_health.reset()
	_cooldowns.clear()
	_current_attack = null
	_attack_hitbox.set_active(false)
	_hide_telegraph()
	_hide_guard()
	_hide_stagger()
	_stagger.reset()
	_pause_left = 0.0
	_freeze_left = 0.0
	if _frozen_speed > 0.0:
		movement_speed = _frozen_speed
		_frozen_speed = 0.0
	_apply_frozen_tint(false)
	_mirror_left = 0.0
	_mirror_power = 0.0
	_shape_fired = false
	_apply_mirror_tint(false)
	_enraged = false
	if _spawn_speed > 0.0:
		movement_speed = _spawn_speed
	state = State.OBSERVE

func _observe_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	if _target == null or _target_is_dead():
		return  # stand down: never fight a corpse (roadmap: no soft-locks)
	if _pause_left > 0.0:
		_pause_left -= delta
		return  # D-040: the post-string opening the player acts in
	var distance := _flat_distance()
	if distance < back_off_distance:
		# D-060 (playtest note): visibly create space whenever the target
		# hugs the boss — including during the string pause. Also covers
		# D-041 (inside every attack's minimum range).
		_step_away_physics(delta)
		return
	if BossBrain.select_attack(attacks, distance, _cooldowns, _rng) != null:
		state = State.SELECT_ATTACK
	elif distance > _best_max_range():
		state = State.APPROACH
	# else: in range but everything is cooling down — stand and watch.

## D-041: back-pedal to a striking distance when the target hugs the boss.
func _step_away_physics(delta: float) -> void:
	_apply_gravity(delta)
	if _target != null:
		var away := global_position - _target.global_position
		away.y = 0.0
		var direction := away.normalized() if away.length() > 0.05 else Vector3.ZERO
		velocity.x = direction.x * movement_speed
		velocity.z = direction.z * movement_speed
	move_and_slide()
	_face_target(delta)

func _approach_physics(delta: float) -> void:
	_apply_gravity(delta)
	if _target != null:
		var to_target := _target.global_position - global_position
		to_target.y = 0.0
		var direction := to_target.normalized() if to_target.length() > 0.05 else Vector3.ZERO
		var rate := acceleration if direction != Vector3.ZERO else deceleration
		velocity.x = move_toward(velocity.x, direction.x * movement_speed, rate * delta)
		velocity.z = move_toward(velocity.z, direction.z * movement_speed, rate * delta)
	move_and_slide()
	_face_target(delta)
	if _flat_distance() <= _best_max_range():
		state = State.SELECT_ATTACK

func _select_attack() -> void:
	if _target_is_dead():
		state = State.OBSERVE
		return
	_current_attack = BossBrain.select_attack(attacks, _flat_distance(), _cooldowns, _rng)
	if _current_attack == null:
		state = State.OBSERVE
		return
	_push_payload(_current_attack)
	play_animation(_current_attack.animation)
	# D-034: the warning window comes before the windup; 0 means immediate.
	if _current_attack.telegraph_duration > 0.0:
		_show_telegraph(_current_attack)
		state = State.TELEGRAPH
	else:
		state = State.ATTACK

func _telegraph_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	# The warning is only honest while it points at a reachable, living
	# target — leave the range (with a small grace margin) or die, and it cancels.
	if _target == null or _target_is_dead() or _flat_distance() > _current_attack.max_range + 0.5:
		_cancel_telegraph()
		return
	if state_elapsed >= _telegraph_time(_current_attack):
		_hide_telegraph()
		state = State.ATTACK

func _cancel_telegraph() -> void:
	# D-034: canceled attacks still pay the full cooldown so the player
	# cannot bait the telegraph forever.
	_cooldowns[_current_attack.attack_id] = _cooldown_time(_current_attack)
	_hide_telegraph()
	_current_attack = null
	state = State.OBSERVE

func _show_telegraph(attack: BossAttackData) -> void:
	_apply_attack_footprint(attack)
	# One visual language: yellow = NORMAL, red = HEAVY/SPECIAL (D-034).
	if _telegraph_mat != null:
		_telegraph_mat.albedo_color = Color(1.0, 0.2, 0.15, 0.5) if attack.hit_type != CombatTypes.HitType.NORMAL \
				else Color(1.0, 0.85, 0.2, 0.5)
	if _telegraph_marker != null:
		_telegraph_marker.visible = true
	if _telegraph_aura != null:
		_telegraph_aura.visible = true

func _hide_telegraph() -> void:
	if _telegraph_marker != null:
		_telegraph_marker.visible = false
	if _telegraph_aura != null:
		_telegraph_aura.visible = false

func _build_telegraph_visuals() -> void:
	# Placeholder readability visuals (D-035): a ground marker mirroring the
	# attack hitbox footprint plus a body aura. Real VFX at the art pass;
	# gameplay timing never depends on these.
	var telegraph_material := StandardMaterial3D.new()
	telegraph_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	telegraph_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	telegraph_material.albedo_color = Color(1.0, 0.85, 0.2, 0.5)
	_telegraph_mat = telegraph_material

	var marker := MeshInstance3D.new()
	marker.name = "TelegraphMarker"
	var box := BoxMesh.new()
	var shape := _attack_box_shape()
	if shape != null:
		box.size = Vector3(shape.size.x, 0.06, shape.size.z)
	else:
		box.size = Vector3(1.6, 0.06, 2.4)
	marker.mesh = box
	marker.material_override = telegraph_material
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var attack_hitbox := get_node_or_null("AttackHitbox") as Node3D
	if attack_hitbox != null:
		marker.position = Vector3(attack_hitbox.position.x, 0.04, attack_hitbox.position.z)
	add_child(marker)
	marker.visible = false
	_telegraph_marker = marker

	var aura := MeshInstance3D.new()
	aura.name = "TelegraphAura"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.75
	capsule.height = 2.7
	aura.mesh = capsule
	aura.material_override = telegraph_material
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.position = Vector3(0, 1.25, 0)
	add_child(aura)
	aura.visible = false
	_telegraph_aura = aura

func _attack_box_shape() -> BoxShape3D:
	var attack_hitbox := get_node_or_null("AttackHitbox")
	if attack_hitbox == null:
		return null
	for child in attack_hitbox.get_children():
		var shape_node := child as CollisionShape3D
		if shape_node != null and shape_node.shape is BoxShape3D:
			return shape_node.shape
	return null

func _attack_physics(delta: float) -> void:
	_apply_gravity(delta)
	# Rooted unless this attack lunges (the pressure/approach attack).
	var active := state_elapsed >= _current_attack.startup \
			and state_elapsed < _current_attack.startup + _current_attack.active
	# Sprint 32 (D-094): non-melee shapes act once at the active window's
	# opening instead of the hitbox window.
	match _current_attack.attack_shape:
		&"projectile":
			if not _shape_fired:
				_shape_fired = true
				_spawn_attack_projectile(_current_attack)
		&"shield":
			if not _shape_fired:
				_shape_fired = true
				_mirror_left = _current_attack.duration
				_mirror_power = _proud_damage(_current_attack.damage)
				_apply_mirror_tint(true)
		_:
			pass
	if _current_attack.lunge_speed > 0.0 and _current_attack.attack_shape == &"melee" \
			and active and _target != null:
		var to_target := _target.global_position - global_position
		to_target.y = 0.0
		var direction := to_target.normalized() if to_target.length() > 0.05 else Vector3.ZERO
		velocity.x = direction.x * _current_attack.lunge_speed
		velocity.z = direction.z * _current_attack.lunge_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	if _current_attack.attack_shape == &"melee":
		_attack_hitbox.set_active(active)
	if state_elapsed >= _current_attack.startup + _current_attack.active:
		state = State.RECOVERY

## D-094: the ranged-pressure attack — the same Projectile carrier the
## player's firebolt uses, boss faction, aimed at the target's chest.
func _spawn_attack_projectile(attack: BossAttackData) -> void:
	if _target == null:
		return
	var origin: Vector3 = global_position + Vector3.UP * 1.4
	var direction := -global_transform.basis.z
	if is_instance_valid(_target):
		direction = ((_target.global_position + Vector3.UP * 1.0) - origin).normalized()
	var projectile := Projectile.new()
	projectile.velocity = direction * BOSS_PROJECTILE_SPEED
	projectile.position = origin + direction * 0.8
	var hitbox := HitboxComponent.new()
	hitbox.name = "Hitbox"
	hitbox.faction = CombatTypes.Faction.BOSS
	hitbox.damage = _proud_damage(attack.damage)
	hitbox.stagger_damage = attack.stagger_damage
	hitbox.attack_id = attack.attack_id
	hitbox.hit_type = attack.hit_type
	hitbox.status_effect = attack.status_effect
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	shape.shape = sphere
	hitbox.add_child(shape)
	var mesh := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.18
	sphere_mesh.height = 0.36
	mesh.mesh = sphere_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.35, 0.9, 0.45)
	material.emission_enabled = true
	material.emission = Color(0.2, 0.9, 0.3)
	mesh.material_override = material
	projectile.add_child(hitbox)
	projectile.add_child(mesh)
	get_parent().add_child(projectile)

func is_mirroring() -> bool:
	return _mirror_left > 0.0

## Sprint 35 (D-101): the enrage — movement multiplies, the body tints red.
## The multiplier applies to the CURRENT speed so a parked/frozen boss
## keeps its state; reset restores the captured spawn speed.
func _enrage() -> void:
	_enraged = true
	movement_speed *= enrage_speed_multiplier
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body != null:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.85, 0.25, 0.15)
		body.material_override = material

func is_enraged() -> bool:
	return _enraged

func _apply_mirror_tint(mirroring: bool) -> void:
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body == null:
		return
	if mirroring:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.8, 0.82, 0.9)
		material.metallic = 0.6
		body.material_override = material
	else:
		body.material_override = null

func _recovery_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	if state_elapsed >= _current_attack.recovery:
		_cooldowns[_current_attack.attack_id] = _cooldown_time(_current_attack)
		_continue_or_guard()

## D-036: followup attacks chain into a melee string; when the string ends,
## roll the D-037 guard — the Defensive-Response placeholder for Sprint 14.
func _continue_or_guard() -> void:
	var next := _attack_by_id(_current_attack.followup)
	var distance := _flat_distance()
	if next != null and not _target_is_dead() and distance <= next.max_range and distance >= next.min_range - 0.3:
		_current_attack = next
		_push_payload(next)
		play_animation(next.animation)
		if next.telegraph_duration > 0.0:
			_show_telegraph(next)
			state = State.TELEGRAPH
		else:
			state = State.ATTACK
		return
	if not _target_is_dead() and distance <= _best_max_range() \
			and not _cooldowns.has(&"guard") and _rng.randf() < guard_chance:
		_cooldowns[&"guard"] = guard_cooldown
		_show_guard()
		state = State.GUARD
		return
	# D-040: the post-string opening — a teaching boss stands down so the
	# player gets a real window to act (predictable recovery).
	_current_attack = null
	_pause_left = string_pause
	state = State.OBSERVE

func _attack_by_id(attack_id: StringName) -> BossAttackData:
	if attack_id == StringName(""):
		return null
	for attack in attacks:
		if attack != null and attack.attack_id == attack_id:
			return attack
	return null

func _guard_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	if state_elapsed >= guard_duration:
		_hide_guard()
		state = State.OBSERVE

func _target_is_dead() -> bool:
	return _target != null and _target.has_method("is_dead") and _target.is_dead()

func _on_died() -> void:
	_attack_hitbox.set_active(false)
	_current_attack = null
	_hide_telegraph()
	_hide_guard()
	_hide_stagger()
	_stagger.reset()
	_finishers_in_stagger = 0
	state = State.DEAD
	defeated.emit()

## D-037: an active GUARD negates NORMAL hits and reduces HEAVY/SPECIAL
## ones before they reach health — the mirror of the player's block.
func _resolve_incoming_damage(event: DamageEvent) -> void:
	if is_dead():
		return
	# Sprint 32 (D-096): the mirror window — the boss-side twin of the
	# player's reflect: negate the hit, return it to the source.
	if _mirror_left > 0.0 and event.source != null:
		var source_health := event.source.get_node_or_null("Health") as HealthComponent
		if source_health != null:
			var returned := DamageEvent.new()
			returned.source = self
			returned.amount = _mirror_power
			returned.attack_id = &"med_mirror"
			source_health.apply_damage(returned)
		return
	if state == State.STAGGERED:
		_health.apply_damage(event)
		_flinch = minf(_flinch + 0.6, 1.0)  # Sprint 15 hit reaction
		if is_dead():
			return  # death beats breakout: never let the window revive a corpse
		# D-045: the finisher landing inside the punish window breaks out.
		if event.attack_id == breakout_attack_id:
			_finishers_in_stagger += 1
			if _finishers_in_stagger >= breakout_finishers:
				_finishers_in_stagger = 0
				_begin_breakout()
		return
	if state == State.GUARD:
		# Blocked hits build no stagger (D-043): the boss defended.
		if event.hit_type == CombatTypes.HitType.NORMAL:
			boss_blocked.emit(event)
			return
		event.amount *= guard_heavy_multiplier
	# Sprint 34 (D-099): the shell soak — the stagger branch above is the
	# crack (full damage inside the punish window).
	event.amount = maxf(event.amount - armor, 1.0)
	_health.apply_damage(event)
	_stagger.add_stagger(event)

## Sprint 13: the punish window — interrupts whatever the boss was doing
## (D-043) and lasts for the component's stagger_duration.
func _enter_stagger() -> void:
	if is_dead():
		return
	_attack_hitbox.set_active(false)
	_hide_telegraph()
	_hide_guard()
	_current_attack = null
	_finishers_in_stagger = 0
	_show_stagger()
	play_animation("stagger")
	state = State.STAGGERED
	stagger_started.emit()

func _staggered_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	# Timer ender: no finisher landed, the window closes on its own (D-046).
	if _stagger.tick_recovery(delta):
		_hide_stagger()
		_pause_left = string_pause
		state = State.OBSERVE

## D-046: readable recovery, then defend or attack.
func _begin_breakout() -> void:
	_stagger.breakout()
	_hide_stagger()
	_show_guard()  # blue: the defensive posture the breakout reads as
	state = State.BREAKOUT

func _breakout_physics(delta: float) -> void:
	_apply_gravity(delta)
	velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
	move_and_slide()
	_face_target(delta)
	if state_elapsed >= breakout_duration:
		_hide_guard()
		_pause_left = string_pause
		if _rng.randf() < 0.5 and not _cooldowns.has(&"guard"):
			_cooldowns[&"guard"] = guard_cooldown
			_show_guard()
			state = State.GUARD
		else:
			state = State.OBSERVE

func _show_stagger() -> void:
	if _stagger_mat != null:
		_stagger_mat.albedo_color = Color(0.8, 0.4, 1.0, 0.45)  # violet (D-044)
	if _stagger_aura != null:
		_stagger_aura.visible = true

func _hide_stagger() -> void:
	if _stagger_aura != null:
		_stagger_aura.visible = false

func _build_stagger_visuals() -> void:
	var stagger_material := StandardMaterial3D.new()
	stagger_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stagger_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	stagger_material.albedo_color = Color(0.8, 0.4, 1.0, 0.45)
	_stagger_mat = stagger_material
	var aura := MeshInstance3D.new()
	aura.name = "StaggerAura"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.78
	capsule.height = 2.8
	aura.mesh = capsule
	aura.material_override = stagger_material
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.position = Vector3(0, 1.25, 0)
	add_child(aura)
	aura.visible = false
	_stagger_aura = aura

func _show_guard() -> void:
	if _guard_mat != null:
		_guard_mat.albedo_color = Color(0.3, 0.6, 1.0, 0.45)
	if _guard_aura != null:
		_guard_aura.visible = true

func _hide_guard() -> void:
	if _guard_aura != null:
		_guard_aura.visible = false

func _build_guard_visuals() -> void:
	var guard_material := StandardMaterial3D.new()
	guard_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	guard_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	guard_material.albedo_color = Color(0.3, 0.6, 1.0, 0.45)
	_guard_mat = guard_material
	var aura := MeshInstance3D.new()
	aura.name = "GuardAura"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.75
	capsule.height = 2.7
	aura.mesh = capsule
	aura.material_override = guard_material
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.position = Vector3(0, 1.25, 0)
	add_child(aura)
	aura.visible = false
	_guard_aura = aura

## D-036: procedural sword anticipation and impact — the telegraph reads as
## a wind-up, the attack snaps through. No-op on framework hosts without a
## SwordPivot.
func _animate_sword(delta: float) -> void:
	if _sword_pivot == null:
		return
	var target_rotation := 0.0
	var speed := 6.0
	match state:
		State.TELEGRAPH:
			target_rotation = 1.1  # blade rises: the readable anticipation
			speed = 5.0
		State.ATTACK:
			target_rotation = -1.5  # snap through the swing
			speed = 22.0
		State.STAGGERED:
			target_rotation = 0.6  # hit reaction: guard droops mid-window
			speed = 8.0
	_sword_pivot.rotation.x = lerpf(_sword_pivot.rotation.x, target_rotation, 1.0 - exp(-speed * delta))

func _push_payload(attack: BossAttackData) -> void:
	_attack_hitbox.damage = _proud_damage(attack.damage)
	_attack_hitbox.stagger_damage = attack.stagger_damage
	_attack_hitbox.attack_id = attack.attack_id
	_attack_hitbox.hit_type = attack.hit_type
	_attack_hitbox.status_effect = attack.status_effect
	_shape_fired = false
	_apply_attack_footprint(attack)

## Sprint 31 (D-092): scale the attack's footprint and the ground marker
## together — the danger zone shown during TELEGRAPH is the zone that hits.
func _apply_attack_footprint(attack: BossAttackData) -> void:
	var box_shape := _hitbox_shape.shape as BoxShape3D
	if box_shape == null:
		return
	if _base_hitbox_size == Vector3.ZERO:
		_base_hitbox_size = box_shape.size
	box_shape.size = _base_hitbox_size * attack.hitbox_size_scale
	if _telegraph_marker != null and _telegraph_marker.mesh is BoxMesh:
		var marker_mesh := _telegraph_marker.mesh as BoxMesh
		var scaled := _base_hitbox_size * attack.hitbox_size_scale
		marker_mesh.size = Vector3(scaled.x, marker_mesh.size.y, scaled.z)

func _tick_cooldowns(delta: float) -> void:
	for attack_id in _cooldowns.keys():
		var remaining: float = _cooldowns[attack_id] - delta
		if remaining <= 0.0:
			_cooldowns.erase(attack_id)
		else:
			_cooldowns[attack_id] = remaining

func _flat_distance() -> float:
	if _target == null:
		return INF
	var offset := _target.global_position - global_position
	offset.y = 0.0
	return offset.length()

func _best_min_range() -> float:
	var best := INF
	for attack in attacks:
		if attack != null:
			best = minf(best, attack.min_range)
	return best

func _best_max_range() -> float:
	var best := 0.0
	for attack in attacks:
		if attack != null:
			best = maxf(best, attack.max_range)
	return best

func _face_target(delta: float) -> void:
	if _target == null:
		return
	var to_target := _target.global_position - global_position
	to_target.y = 0.0
	if to_target.length() < 0.1:
		return
	var target_yaw := atan2(-to_target.x, -to_target.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))

func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

func _enforce_arena_bounds() -> void:
	# Sprint 17: radial clamp inside the wall ring.
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > arena_radius:
		flat = flat.normalized() * arena_radius
		global_position.x = flat.x
		global_position.z = flat.y

## Animation hook (guide §16 naming). No-ops until an AnimationPlayer with
## the named animation is attached.
func play_animation(anim_name: String) -> void:
	var animation_player := get_node_or_null("AnimationPlayer") as AnimationPlayer
	if animation_player != null and animation_player.has_animation(anim_name):
		animation_player.play(anim_name)
