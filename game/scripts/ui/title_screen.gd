extends Control
## Sprint 22 title screen (D-072): the game's entry point. Start (Enter,
## Space, gamepad A/Start) fights; Esc quits. Reads the real save to show
## the continue level — never the check-save override (the checks don't run
## the title).

const BOSS_SELECT_SCENE := "res://game/scenes/ui/boss_select.tscn"
const ARMORY_SCENE := "res://game/scenes/ui/armory.tscn"
const ARENA_SCENE := "res://game/scenes/arena/arena.tscn"

func _ready() -> void:
	var save := ProgressionComponent.read_save()
	var level := maxi(int(save.get("level", 1)), 1)
	var xp := float(save.get("xp", 0.0))
	if level > 1 or xp > 0.0:
		$SaveLabel.text = "CONTINUE — LV %d" % level
	else:
		$SaveLabel.text = ""

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("start_match"):
		start_fight()
	elif event.is_action_pressed("boss_rush"):
		start_rush()
	elif event.is_action_pressed("survival"):
		start_survival()
	elif event.is_action_pressed("armory"):
		get_tree().change_scene_to_file(ARMORY_SCENE)
	elif event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE:
		get_tree().quit()

## Named for the playthrough check: the REAL path from title onward.
## Sprint 25: the fight starts from the boss select screen.
func start_fight() -> void:
	_clear_modes()  # a normal fight never inherits a stale mode
	get_tree().change_scene_to_file(BOSS_SELECT_SCENE)

## Sprint 45 (D-119): the boss rush arms the session mode, then takes the
## same select path — the pick starts the chain there.
func start_rush() -> void:
	_clear_modes()
	MatchSetup.rush = true
	get_tree().change_scene_to_file(BOSS_SELECT_SCENE)

## Sprint 46 (D-121/122): endless survival — wave 1 spawns immediately
## (no pick; the roster wrap is the wave order).
func start_survival() -> void:
	_clear_modes()
	MatchSetup.survival = true
	MatchSetup.wave_number = 1
	var roster := MatchSetup.roster()
	MatchSetup.selected = roster.entries[0] if roster != null and not roster.entries.is_empty() else null
	get_tree().change_scene_to_file(ARENA_SCENE)

## Sprint 45/46: the modes are mutually exclusive session statics.
func _clear_modes() -> void:
	MatchSetup.rush = false
	MatchSetup.rush_start = -1
	MatchSetup.survival = false
	MatchSetup.wave_number = 0
