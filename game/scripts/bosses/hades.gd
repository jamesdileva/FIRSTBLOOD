extends BossController
## Sprint 42 (D-115/116): the Hades — a multi-phase supernatural boss.
## Three phases polled from the health fraction (66%/33%): each transition
## tints the body, multiplies the movement, and clears the attack cooldowns
## (the fresh cadence). The phase-3 crossing triggers the RESURRECTION:
## the health drops to 1 (the near-death — the died never fires, the
## flow's defeat never triggers), a timed invulnerable standing sequence
## (the dark→red tint), then the health restores to the phase-3 pool and
## the phase 3 begins — ONCE per fight (the poll gates on the phase, never
## re-fires). The transitions cannot soft-lock: the sequence is timed, the
## invulnerability ends with it, and the boss returns to OBSERVE.

const PHASE_COUNT := 3

@export var phase2_threshold := 0.66
@export var phase3_threshold := 0.33
@export var resurrect_health := 45.0
@export var resurrect_duration := 1.5
@export var phase2_speed_multiplier := 1.3
@export var phase3_speed_multiplier := 1.6

var _phase := 1
var _resurrecting := false
var _resurrect_left := 0.0

func _ready() -> void:
	super._ready()
	print("[HADES-READY] inst=", get_instance_id(), " hp=", _health.current_health,
			" max=", _health.max_health, " phase=", _phase)

func _physics_process(delta: float) -> void:
	if _resurrecting:
		# D-116: the resurrection freeze — stationary, invulnerable, timed.
		# The super's dispatch is skipped: no attacks, no movement, no
		# stagger — the sequence cannot soft-lock because it is timed.
		_resurrect_left -= delta
		velocity = Vector3.ZERO
		_apply_gravity(delta)
		move_and_slide()
		if _resurrect_left <= 0.0:
			_end_resurrection()
		return
	super._physics_process(delta)
	if Engine.get_physics_frames() % 30 == 0:
		print("[PHASES] inst=", get_instance_id(), " tick=", Engine.get_physics_frames(),
				" hp=", _health.current_health, " max=", _health.max_health,
				" phase=", _phase, " dead=", is_dead(),
				" res=", _resurrecting, " state=", State.keys()[state])
	_poll_phases()

func _poll_phases() -> void:
	if is_dead() or _resurrecting:
		return
	var frac := _health.current_health / _health.max_health
	if _phase == 1 and frac <= phase2_threshold:
		_enter_phase(2)
	elif _phase == 2 and frac <= phase3_threshold:
		_begin_resurrection()

func _enter_phase(phase: int) -> void:
	_phase = phase
	_cooldowns.clear()  # the fresh cadence: the phase's attacks come out now
	_apply_phase_tint(phase)
	if phase == 2:
		movement_speed = _spawn_speed * phase2_speed_multiplier
	elif phase == 3:
		movement_speed = _spawn_speed * phase3_speed_multiplier

func _apply_phase_tint(phase: int) -> void:
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body == null:
		return
	var material := StandardMaterial3D.new()
	match phase:
		2:
			material.albedo_color = Color(0.45, 0.2, 0.55)
		3:
			material.albedo_color = Color(0.7, 0.15, 0.15)
		_:
			material.albedo_color = Color(0.28, 0.2, 0.35)
	body.material_override = material

## D-115: the resurrection — the near-death (the health 1, the died never
## fires), the timed invulnerable standing sequence, the restore to the
## phase-3 pool. Deterministic: a fixed threshold, a fixed duration, a
## fixed restore, ONCE per fight.
func _begin_resurrection() -> void:
	_phase = 3
	_resurrecting = true
	_resurrect_left = resurrect_duration
	var near_death := DamageEvent.new()
	near_death.source = null
	near_death.amount = maxf(_health.current_health - 1.0, 0.0)
	_health.apply_damage(near_death)
	_current_attack = null
	_attack_hitbox.set_active(false)
	_hide_telegraph()
	_hide_guard()
	_hide_stagger()
	state = State.OBSERVE
	_apply_resurrection_tint(true)

func _end_resurrection() -> void:
	_resurrecting = false
	_health.heal(resurrect_health - _health.current_health)
	_apply_resurrection_tint(false)
	_apply_phase_tint(3)
	movement_speed = _spawn_speed * phase3_speed_multiplier
	_cooldowns.clear()
	state = State.OBSERVE

func _apply_resurrection_tint(active: bool) -> void:
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body == null:
		return
	if active:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.1, 0.05, 0.15)
		body.material_override = material
	else:
		body.material_override = null

## D-115: the resurrection's invulnerability — the hits pass through while
## the sequence plays (the hurtbox's _is_immune walks this).
func is_invulnerable() -> bool:
	return _resurrecting

func current_phase() -> int:
	return _phase

func is_resurrecting() -> bool:
	return _resurrecting

func reset() -> void:
	super.reset()  # the parent's reset restores the speed (the _spawn_speed)
	_phase = 1
	_resurrecting = false
	_resurrect_left = 0.0
	_apply_resurrection_tint(false)
	_apply_phase_tint(1)
