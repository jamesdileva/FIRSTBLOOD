# TUNING.md — the combat knob table

Every feel value in the game lives in exactly one place. Change it there —
no script rewrites needed. Values are the shipped defaults (Sprint 16 audit);
the in-editor Inspector on the named node is the fastest way to tweak.

Legend: **[E]** = Inspector export on the named node · **[R]** = resource file ·
**[C]** = named constant in the named script · **[S]** = scene sub-resource.

---

## Player — `game/scenes/player/player.tscn` → `Player` node
Script: `game/scripts/player/player_controller.gd`

| Knob | Value | Effect |
|---|---|---|
| [E] `movement_speed` | 5.0 | Walk/run speed (m/s) |
| [E] `acceleration` | 40.0 | How fast full speed is reached |
| [E] `deceleration` | 50.0 | Stop-on-a-dime strength (must exceed accel for no-drift) |
| [E] `turn_speed` | 12.0 | How fast the body faces movement direction |
| [E] `lean_amount` | 0.08 | Placeholder movement-lean visual strength |
| [E] `arena_radius` | 16.0 | Radial bound inside the Colosseum wall |

### Dodge group
| Knob | Value | Effect |
|---|---|---|
| [E] `dodge_speed` | 12.0 | Burst speed (keep clearly above movement_speed) |
| [E] `dodge_duration` | 0.25 | Travel time (s) |
| [E] `dodge_invulnerability` | 0.15 | i-frame window at the start of travel |
| [E] `dodge_recovery` | 0.15 | Walkable recovery; only re-dodging is blocked |

### Combo group
| Knob | Value | Effect |
|---|---|---|
| [R] `combo` | `player_light_combo.tres` | The whole chain (see below) |

## Player combo — `game/resources/attacks/player_light_combo.tscn`... `player_light_combo.tres`
Per step (`light_01/02/03`) and `finisher`: damage, stagger_damage, hit_type,
startup, active, recovery, buffer_open, buffer_close. Current: damage
10/12/14/25, stagger 5/6/7/15, finisher breaks out the boss (Sprint 14).
Timing lives here, not on the player (D-022).

## Block — `player.tscn` → `Player` node (Block group)
| Knob | Value | Effect |
|---|---|---|
| [E] `block_startup` | 0.10 | Guard windup (hits land normally) |
| [E] `block_active` | 2.5 | Max guard time before forced recovery |
| [E] `block_recovery` | 0.75 | Vulnerable window; re-block cannot bypass |
| [E] `block_speed_multiplier` | 0.4 | Walk speed while guarding |
| [E] `block_heavy_multiplier` | 0.3 | Heavy damage kept through a full guard |

## Boss — `game/scenes/bosses/new_gladiator.tscn` → `Boss` node
Script: `game/scripts/bosses/boss_controller.gd`

| Knob | Value | Effect |
|---|---|---|
| [E] `movement_speed` | 3.0 | Approach/back-off speed |
| [E] `acceleration` / `deceleration` | 20.0 / 25.0 | Movement feel |
| [E] `turn_speed` | 8.0 | Facing speed |
| [E] `arena_radius` | 16.0 | Radial bound |
| [E] `back_off_distance` | 1.4 | Spacing band — visibly steps back when hugged (D-060) |
| [E] `string_pause` | 1.2 | Post-string opening the player acts in (D-040) |
| [E] `back_off…` guard: `guard_duration` | 1.0 | Defensive response length |
| [E] `guard_cooldown` | 5.0 | Min time between guards |
| [E] `guard_chance` | 0.4 | Roll after each string |
| [E] `guard_heavy_multiplier` | 0.4 | Heavy damage kept through boss guard |
| [E] `breakout_attack_id` | `finisher_01` | Which hit breaks the stagger (D-045) |
| [E] `breakout_finishers` | 1 | Finishers needed in one window (Sprint 39 raises) |
| [E] `breakout_duration` | 0.8 | Post-breakout recovery |

### Boss attacks — inline in `new_gladiator.tscn` (BossAttackData resources)
| Attack | Damage | Stagger | Telegraph | Startup/Active/Recovery | Cooldown | Weight |
|---|---|---|---|---|---|---|
| boss_light | 10 | 6 | 0.4 | 0.30/0.12/0.45 | 1.6 | 3.0 |
| boss_light_2 | 12 | 7 | 0.25 | 0.25/0.12/0.50 | 2.5 | 0 (chained) |
| boss_heavy | 20 | 12 | 0.7 | 0.50/0.15/0.80 | 4.0 | 1.0 |

Lunge speeds: light 2.0, light_2 1.0.

## Boss stagger — `new_gladiator.tscn` → `Stagger` node
| Knob | Value | Effect |
|---|---|---|
| [E] `stagger_threshold` | 15 | Points to open the window (light string = 18) |
| [E] `stagger_duration` | 2.5 | Punish window length (2.5 s fits a full combo) |
| [E] `resistance_growth` | 1.5 | Threshold multiplier per stagger |

## Boss health — `new_gladiator.tscn` → `Health` node
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 100 | ~8–10 clean player swings |

## Boss roster — `game/resources/bosses/boss_roster.tres` (Sprint 25)
| Knob | Value | Effect |
|---|---|---|
| [E] entries | New Gladiator + Sparring Gladiator | The select screen's menu order; first = the arena's default |
| [E] entry scene | `sparring_gladiator.tscn` (inherits `new_gladiator.tscn`) | Data-only variant: `max_health` 60, `boss_title` SPARRING GLADIATOR |

## Gear — `game/resources/gear/gear_catalog.tres` (Sprint 26)
| Knob | Value | Effect |
|---|---|---|
| [E] Trainee's Cap (HEAD) | HP +6 | Starter piece |
| [E] Legion Cuirass (BODY) | HP +12, Armor 1 | Armor soaks 1 per unblocked hit (floored at 1) |
| [E] Wrist Wraps (HANDS) | ATTACK +2 | Joins the level attack bonus on every swing's payload |
| [E] Sprinter's Sandals (FEET) | SPEED +0.3, SWING +2% | Movement m/s and the attack-speed multiplier fraction |

## Weapons — `game/resources/weapons/` (Sprint 27)
| Knob | Value | Effect |
|---|---|---|
| [E] Dull Sword | default combo (`player_light_combo`), grey blade | The no-weapon default; 10/12/14 +25 F |
| [E] Legion Gladius | `gladius_light_combo`: 12/14/16 +28 F, heavier recoveries (+0.02–0.02 s), steel-blue blade ×0.9 | Damage up, recovery slightly longer |
| [E] Trainer's Spear | `spear_light_combo`: 8/9/11 +20 F, faster startups (−0.02–0.03 s), wood-bronze blade ×1.35 | Damage down, swings faster, longer visual blade |

## Mana — `player.tscn` → `Mana` node (Sprint 28)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_mana` | 100 | The pool; spells (Sprint 30) will spend against it |
| [E] `regen_delay` | 3.0 s | Silence after any spend before regen starts |
| [E] `regen_rate` | 20/s | Flat refill rate once the delay ends (~5 s to full) |

## Magic — `player.tscn` → `Magic` node (Sprint 29)
| Knob | Value | Effect |
|---|---|---|
| [E] slot A | HEAL — cost 25, restores 30 HP (clamped) | Green flash |
| [E] slot B | FIREBOLT — cost 20, a 16-damage projectile (10 m/s, 2 s life) | Flies straight at the boss |
| [E] slot X | FREEZE — cost 30, roots the boss 2.0 s (it still swings) | Ice-blue tint |
| [E] slot Y | REFLECT — cost 35, 3.0 s: negates hits, returns 10 to the attacker | Cyan tint |
| [R] cast states | ground neutral (IDLE/MOVE) only | LB held owns the face press; committed actions stay committed |

## Minotaur — `game/scenes/bosses/minotaur.tscn` (Sprint 31)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 150 | A longer fight than the gladiator |
| [E] `movement_speed` | 2.2 m/s | Slower feet — positioning is the counter |
| [E] Stagger threshold | 25 | Harder to stagger than the gladiator's 15 |
| [E] mino_light swing | 14 dmg, telegraph 0.5 s | The bread-and-butter single swing (no string) |
| [E] mino_heavy overhead | 22 dmg HEAVY, telegraph 0.8 s | Slow, punish the windup |
| [E] mino_charge | 20 dmg HEAVY, 9 m/s lunge, 3–8 m band, telegraph 0.9 s | Fires when you stand FAR; dodge sideways |
| [E] mino_shockwave | 24 dmg HEAVY, footprint ×(2.4, 1, 1.8), telegraph 0.9 s | Point-blank ground slam; the marker shows the zone |

## Medusa — `game/scenes/bosses/medusa.tscn` (Sprint 32)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 120 | Frail — punish her windows |
| [E] `movement_speed` | 2.6 m/s | Keeps range; the pressure is distance control |
| [E] Stagger threshold | 12 | Easiest to stagger — her balance is her weakness |
| [E] med_spit | 12 dmg bolt, 3–9 m band, telegraph 0.4 s | The ranged pressure; close in through it |
| [E] med_gaze | 8 dmg SPECIAL + petrify (1.5 s body-lock), footprint ×(1.5, 1, 2.2), telegraph 1.0 s | The threat: don't linger mid-range; blocking negates the gaze AND the petrify |
| [E] med_cleave | 16 dmg HEAVY, telegraph 0.5 s | Hugging isn't free either |
| [E] med_mirror | 3.0 s: negates hits, returns 10 | Silver tint — STOP attacking until it drops |

## Giant Spider — `game/scenes/bosses/spider.tscn` (Sprint 33)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 110 | Frail and fast — the fight is about your feet |
| [E] `movement_speed` | 3.2 m/s | The fastest boss; it repositions constantly |
| [E] Stagger threshold | 10 | The easiest stagger — if you can catch it |
| [E] spider_web | 6 dmg bolt + web slow (×0.4 for 2.5 s), 3–8 m | A pale-blue tint while webbed |
| [E] spider_venom | 10 dmg bite + poison (3 per 0.5 s, 4 s — 24 total) | Green tint; poison ticks can kill |
| [E] spider_pounce | 14 dmg HEAVY, 8 m/s lunge, 2.5–6 m band | Mid-range gap-closer; dodge sideways |

## Giant Crab — `game/scenes/bosses/crab.tscn` (Sprint 34)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 130 | A long grind through the shell |
| [E] `armor` | 3 | Flat soak (floor 1) on everything EXCEPT staggered hits |
| [E] `movement_speed` | 2.4 m/s | Slow and deliberate |
| [E] Stagger threshold | 18, window 2.4 s | The crack: the shell breaks and the punish window takes FULL damage |
| [E] crab_sweep_1/2 | 12/15 dmg, footprints ×(1.9–2.0, 1, ~1.2), recoveries 0.3/0.35 s | Wide two-sweep string; short openings — don't linger at claw range |
| [E] crab_snap | 22 dmg HEAVY, telegraph 0.35 s | Point-blank fast snap — the shortest warning of any boss |

## Mutated Lion — `game/scenes/bosses/lion.tscn` (Sprint 35)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 115 | The pressure is movement, not HP |
| [E] `movement_speed` | 3.6 m/s | The pursuit — it never stops closing |
| [E] `enrage_threshold` | 50% | Crossed once: it enrages, never un-enrages |
| [E] `enrage_speed_multiplier` | ×1.6 (→ 5.76 m/s) | Red tint, relentless — dodge discipline only |
| [E] Stagger threshold | 14, window 2.2 s | Frail when you can pin it |
| [E] lion_bite | 12 dmg, telegraph 0.35 s | The constant chip at claw range |
| [E] lion_pounce | 15 dmg HEAVY, 9 m/s lunge, 2.5–6.5 m band | Mid-range gap-closer |
| [E] lion_claws | 14 dmg + bleed (5 per 0.5 s, 3 s — 30 total), red tint | The heaviest DoT; heal or disengage |

## Gear sets — `game/resources/gear/gear_sets.tres` (Sprint 36)
| Knob | Value | Effect |
|---|---|---|
| [E] TRAINEE SET | Trainee's Cap + Wrist Wraps (2 pieces) | Active sets grant +4 ATTACK on top of the pieces; the armory totals line names it |
| [E] SetData fields | required_pieces + the gear modifier fields | Adding a set = a resource + `set_id` tags on pieces — zero combat code |
| [E] FLAME SET | Ember Crown + Flame Bracers (2 pieces), effect `flame_bolt` | Firebolt explodes: +8 blast in 2.5 m (24 single-target) |
| [E] GLADIATOR SET | Pauldrons + Greaves (2 pieces), effect `gladiator_finisher` | Speed: +0.65 m/s and +5% swing; the finisher blasts 10 in 2.2 m |
| [E] Finisher chains | default: 2 steps (25+15); gladius/spear: 1 step | Sprint 39: the chain steps flow automatically per the data |
| [E] Sprint multiplier | ×1.4 (Left Shift / L3, held + move input) | Neutral states only — ATTACK/BLOCK/DODGE excluded by construction |

## Hydra — `game/scenes/bosses/hydra.tscn` (Sprint 41)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 105 (the sum of the heads) | The head damage drains the main honestly — the boss dies naturally |
| [E] Head count / HP | 3 × 35 | Each head its own targetable hurtbox with a local gate |
| [E] Head regeneration | 5 s after a head dies | The gate restores, the hurtbox re-enables; the main does NOT regen |
| [E] Payload scaling | ×alive/3 | Fewer heads, weaker bites — the head/state change affects combat |
| [E] hydra_bite / hydra_double | 14 / 10 dmg | The bites fire from the body regardless of head state |

## Hades — `game/scenes/bosses/hades.tscn` (Sprint 42)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 140 | The phases: 100→66% (phase 1), 66→33% (phase 2), 33%→resurrection (phase 3) |
| [E] `movement_speed` | 2.8 m/s | ×1.3 in the phase 2, ×1.6 in the phase 3 |
| [E] `phase2/3_threshold` | 66% / 33% | The phase polls (once each, never re-fire) |
| [E] `resurrect_health` | 45 | The phase-3 pool after the resurrection |
| [E] `resurrect_duration` | 1.5 s | The invulnerable standing sequence (the dark→red tint) |
| [E] hades_claw / soul / burst | 14 melee / 12 bolt (3–9 m) / 18 HEAVY | The claw chips, the bolt pressures at range, the burst punishes |

## Zeus — `game/scenes/bosses/zeus.tscn` (Sprint 43)
| Knob | Value | Effect |
|---|---|---|
| [E] `max_health` | 125 | Keeps range; the claw/burst punish approach |
| [E] `movement_speed` | 2.6 m/s | Ranged arena control |
| [E] zeus_volley | 3 strikes × 12 dmg, zones r 1.2 m, telegraph 0.6 s, 3–12 m | The player's position + two perpendicular flanks — walk OUT of the marked zones |
| [E] zeus_claw | 16 dmg, telegraph 0.4 s | Punishes approach |
| [E] zeus_burst | 20 dmg HEAVY, telegraph 0.35 s | Punishes point-blank lingering |

## Hit feedback — `game/scripts/feedback/hit_feedback.gd` [C]
| Knob | Value | Effect |
|---|---|---|
| [C] light hit-stop | 45 ms | Freeze on light hits (both actors) |
| [C] heavy hit-stop | 90 ms | Freeze on heavies/finisher |
| [C] boss-hit stop | 30 ms | Freeze when the boss lands a hit |
| [C] shake impulses | 0.3 / 0.8 | Camera jolt per hit type |
| [C] hurt flash alpha | 0.22 / 0.35 | Red flash on taken/mitigated hits |
| [C] vibration | 0.25/0.1 vs 0.7/0.9 | Gamepad strength per hit type |

## Camera — `player.tscn`... `arena.tscn` → `CameraRig` node
| Knob | Value | Effect |
|---|---|---|
| [E] `distance` | 9.0 | Orbit distance from the player |
| [E] `camera_ring_radius` | 17.5 | Max horizontal orbit radius (wall pull-in, D-058) |
| [E] `turn_speed` | 2.5 | Right-stick orbit speed |
| [E] `pitch_min` / `pitch_max` | −0.1 / 1.1 | Pitch clamps |
| (default pitch) | 0.55 | Load framing (steeper = more overhead) |

## Arena — `arena.tscn` + `arena_blockout.gd`
| Knob | Value | Effect |
|---|---|---|
| [S] floor disc | r 18 | Play surface |
| [S] wall ring | r 18.5, h 4 | 15 segments + gate gap |
| [S] tiers | r 20.5/23/25.5, tops 0.8/1.8/2.8 | Hollow segment rings (never solid discs — D-057) |
| [E] `arena_radius` (both actors) | 16.0 | Navigation clamp |

## PROUD difficulty — `game/scripts/bosses/boss_controller.gd`
| Knob | Value | Effect |
|---|---|---|
| [E] `proud` | off | The session difficulty — toggled on the boss select (P / RB), rides MatchSetup into the spawn |
| [C] PROUD_HEALTH_MULTIPLIER | 1.25 | Boss max HP ×1.25 at _ready (modest inflation — behavior is primary, D-118) |
| [C] PROUD_DAMAGE_MULTIPLIER | 1.35 | Every boss damage read ×1.35 (melee payload, projectile, mirror, lightning strikes) |
| [C] PROUD_SPEED_MULTIPLIER | 1.25 | Movement speed ×1.25 at _ready |
| [C] PROUD_TELEGRAPH_MULTIPLIER | 0.8 | Telegraphs ×0.8 — the warnings are tighter (the readable-but-meaner contract) |
| [C] PROUD_COOLDOWN_MULTIPLIER | 0.8 | Cooldowns ×0.8 — pressure renews faster |

## Boss Rush — `game/scripts/arena/match_flow.gd` + `match_setup.gd`
| Knob | Value | Effect |
|---|---|---|
| [C] chain order | the roster order | The rush runs pick → ZEUS; reordering the roster reorders the rush (D-119) |
| [E] victory_delay (reused) | 1.2 s | The rush victory panel keeps the readable delay |
| (no new tunables) | — | The chain reuses the fight economy unchanged (D-120) |

## Endless Survival — `match_setup.gd` + `boss_controller.gd`
| Knob | Value | Effect |
|---|---|---|
| [C] WAVE_ESCALATION | 0.5 | Per completed 10-wave loop: health and damage ×(1 + 0.5·loops) at the spawn (D-121) |
| [E] `wave_scale` (boss) | 1.0 | The arena sets it from `MatchSetup.wave_scale()` — folds into the same read-site pattern as PROUD |
| (never escalates) | — | Telegraphs and cooldowns stay at their data values — the waves stay readable (D-121) |
| wave order | the roster wrap | Wave N fights roster entry (N−1) % 10 |

---

## Tuning rules (from the design docs)

1. Hit-stop pauses actor state clocks — timing checks allow timer + hit-stop allowance.
2. Dodge recovery stays walkable (D-018); block recovery stays committed (Sprint 08).
3. `deceleration` must stay ≥ `acceleration` (no-drift guarantee, movement check).
4. `dodge_speed` stays clearly above `movement_speed` (roadmap check).
5. The finisher must remain reachable inside the stagger window (2.5 s vs ~1.9 s combo, D-048).
6. Resistance growth keeps stagger loops self-limiting until Sprint 39's data tuning.
