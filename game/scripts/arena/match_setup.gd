class_name MatchSetup
extends RefCounted
## Sprint 25 (D-077): session-level encounter selection. A static holder on
## purpose (the D-065 static precedent) — the choice only has to survive a
## scene change within a session, and autoloads would alter project.godot
## semantics and `-s` check behavior mid-project. `selected == null` means
## the arena keeps its scene-default boss.

const ROSTER_PATH := "res://game/resources/bosses/boss_roster.tres"

static var selected: BossEntry
## Sprint 44 (D-117/118): the session difficulty — the PROUD mode applies
## the boss multipliers at the spawn (the behavior changes primary, the
## HP inflation modest). Toggled on the boss select screen.
static var proud := false
## Sprint 45 (D-119/120): the BOSS RUSH session mode — armed by the title,
## started at the boss select's pick, advanced by MatchFlow's rush victory,
## cleared on the way to the title. rush_start pins where the chain began
## (the progress display: N of M fights).
static var rush := false
static var rush_start := -1
## Sprint 46 (D-121/122): the ENDLESS SURVIVAL experiment — wave N
## (1-based) fights roster entry (N−1) % 10; every completed loop of ten
## escalates the spawn's health and damage (never the telegraphs — the
## waves stay readable). Armed by the title (S / Y), advanced by
## MatchFlow's wave victory, cleared on the way to the title.
static var survival := false
static var wave_number := 0

const WAVE_ESCALATION := 0.5

## Sprint 46: the wave's roster entry (the roster wrap is the wave order).
static func wave_entry() -> BossEntry:
	var boss_roster := roster()
	if boss_roster == null or boss_roster.entries.is_empty() or wave_number < 1:
		return null
	return boss_roster.entries[(wave_number - 1) % boss_roster.entries.size()]

## Sprint 46: the wave's spawn escalation — 1 + 0.5 per completed loop.
static func wave_scale() -> float:
	if not survival or wave_number < 1:
		return 1.0
	return 1.0 + WAVE_ESCALATION * float((wave_number - 1) / 10)

## Sprint 45: the roster index of the currently selected boss (-1 if none).
static func selected_index() -> int:
	var boss_roster := roster()
	if boss_roster == null or selected == null:
		return -1
	return boss_roster.entries.find(selected)

## Sprint 45: the next roster entry in the rush chain, or null at the end.
static func next_rush_entry() -> BossEntry:
	var boss_roster := roster()
	var index := selected_index()
	if boss_roster == null or index < 0 or index + 1 >= boss_roster.entries.size():
		return null
	return boss_roster.entries[index + 1]

static func roster() -> BossRoster:
	return load(ROSTER_PATH) as BossRoster
