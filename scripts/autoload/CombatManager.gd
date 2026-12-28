extends Node
## CombatManager — tick-based combat state machine: monster spawn, player/monster attack
## timers, damage, status effects, loot, dungeon progression, auto-eat, defeat.
##
## Preparation over reflex (design pillar): there is no real-time input during a fight.
## The player prepares a loadout, prayers, food and style, then commits. The only in-fight
## control is retreat, which is always available and never punishes the player beyond
## stopping the fight.
##
## Offline safety (documented policy):
##   * Combat continues offline only if the player enabled it in settings.
##   * A defeat always ends the offline session (stop_combat("defeat")).
##     Endless automatic deaths are therefore impossible.
##   * Offline stepping is bounded by a step budget; running out reports the time actually
##     processed rather than silently truncating rewards.
##   * Defeat never destroys equipment. The worst case is that one item is returned to
##     storage, and protected items are excluded from that roll entirely.

enum State { IDLE, FIGHTING, RESPAWNING, DEAD }

const OFFLINE_STEP: float = 1.0
const MAX_OFFLINE_STEPS: int = 120_000
const DEFAULT_RESPAWN: float = 3.0
const EXPEDITION_COMBAT_LEVEL: int = 60
const EXPEDITION_CHARTER: String = "expedition_charter"
## Fraction of max HP a monster with the "regeneration" passive heals per own attack.
const ENEMY_REGEN_FRACTION: float = 0.02
## Fraction of damage a "thorns" monster reflects back at the attacker while it still stands.
const ENEMY_THORNS_FRACTION: float = 0.10
## An "enrage" monster hits this much harder once at or below this fraction of its max HP.
const ENRAGE_HP_FRACTION: float = 0.25
const ENRAGE_MULTIPLIER: float = 1.5
## Monster passive ids the engine understands (data may list more only after engine support).
## Built from MonsterMechanics.NEW_PASSIVES so the new ids cannot drift from the rules module.
## A monster with the "rage" passive hits harder the further its health has fallen, by this much of
## its max HP: 1.0 at full health, 1.5x on its last point. The wounded half of a fight is the
## dangerous half, which is what makes finishing a fight worth the risk of starting one badly.
const ENEMY_RAGE_BONUS_FRACTION: float = 0.5
## Flat evasion a monster with the "veil" passive adds to its own rating. Flat, not a percentage,
## because evasion is a rating the player's accuracy is compared against and every other source in
## the game (EquipmentManager, ModifierManager) is a flat bonus to it.
const ENEMY_VEIL_BONUS: int = 15
## Fraction of the damage a monster with the "leech" passive deals that it heals itself for,
## capped at its maximum. A FRACTION (0..1) of damage dealt, never a percent of it — the same
## precedent as special_attacks.json's heal_fraction and an ability's heal_on_hit_fraction.
const ENEMY_LEECH_FRACTION: float = 0.25
## Monster passive ids the engine understands (data may list more only after engine support).
## ContentValidator rejects any id missing from here, so this array IS the gate between data and
## behaviour: a passive listed here that the engine did not implement would validate and then do
## nothing, which is the one failure mode a validator cannot see.
const KNOWN_MONSTER_PASSIVES: Array[String] = ["regeneration", "thorns", "enrage", "rage", "veil", "leech"] + MonsterMechanics.NEW_PASSIVES

var state: int = State.IDLE
var context: Dictionary = {}          # {type, id, monsters:[...], index, endless, attack_style}
var current_monster_id: String = ""
## How many of the current monster's phases have fired (phases fire once, in order).
var monster_phases_fired: int = 0
var monster_hp: int = 0
var monster_max_hp: int = 0
var player_max_hp: float = 100.0
var player_hp: float = 100.0

var player_attack_timer: float = 0.0
var player_attack_interval: float = 3.0
var monster_attack_timer: float = 0.0
var monster_attack_interval: float = 3.0
var respawn_timer: float = 0.0

var player_effects: Array = []
var monster_effects: Array = []

var attack_style: String = "melee"    # melee | ranged | magic
var melee_style: String = "stab"      # stab | slash | block

var kills_this_session: int = 0
var deaths_this_session: int = 0
var last_defeat_reason: String = ""
var dungeon_salvage: Dictionary = {}
var last_defeat: Dictionary = {}
var _phase_snapshot: Dictionary = {}

# --- Session meters ---------------------------------------------------------------
# A rolling window, not a lifetime total: the question a player asks is "is this fight
# faster than the last one", which a lifetime average cannot answer. Deque of [time, damage]
# is a ponytail: a full history plus a linear scan is not worth it at one window's width.
const DPS_WINDOW: float = 60.0
var _dmg_deque: Array = []          # [elapsed_time, damage] pairs, oldest first
var _dmg_window_time: float = 0.0
var session_damage_dealt: float = 0.0
var session_damage_taken: float = 0.0
var special_damage := 0
var status_damage := 0
var special_hits := 0
var eclipse_extra_hits := 0
var eclipse_damage := 0
var sunrise_hits := 0
var sunrise_healing := 0.0
var session_healing := 0.0
var food_healing := 0.0
var session_gp_earned: float = 0.0
## Presentation tallies for the current or most recent run, separate from save-state combat.
var _run: Dictionary = {}
var run_revision: int = 0
var _fight_clock: float = 0.0
var _fight_damage_start: float = 0.0
var _fight_dps_clock_start: float = 0.0

var _rng := RandomNumberGenerator.new()
var combat_enabled: bool = true

## The strategy preset in force right now: {name, ability_loadout, food_threshold, special_bias,
## protection_prayer_auto}. Always a complete record — a missing or rejected preset falls back to
## PlayerData.DEFAULT_COMBAT_STRATEGY rather than leaving the combat path reading absent fields.
var active_strategy: Dictionary = {}

# Auto Eat thresholds: [threshold%, heal-to%, efficiency%]
const AUTO_EAT = {
	1: {"threshold": 20.0, "heal_to": 40.0, "efficiency": 60.0},
	2: {"threshold": 30.0, "heal_to": 60.0, "efficiency": 80.0},
	3: {"threshold": 40.0, "heal_to": 80.0, "efficiency": 100.0},
}

func _ready() -> void:
	_rng.randomize()
	player_max_hp = _compute_max_hp()
	player_hp = player_max_hp
	active_strategy = _strategy_record(PlayerData.combat_strategy_active)
	# active_loadout is deliberately NOT seeded from PlayerData here. At boot `skills` is still
	# empty, so every get_level() answers 1, the slot cap would compute to 1 and set_loadout would
	# write that clamped loadout back — silently deleting slots from the player's save. The loadout
	# is re-derived in deserialize(), which SaveManager._apply always reaches after
	# PlayerData.deserialize, and a new game has nothing to restore. The strategy's own
	# ability_loadout is left alone for the same reason: the live record is restored here, but
	# nothing is slotted from it until the player picks a preset through set_strategy.

func seed_rng(seed_value: int) -> void:
	_rng.seed = seed_value

# --- Bus wrappers ---------------------------------------------------------------------------
# Combat emits a lot of UI events (every attack). During a silent offline catch-up these must
# not fire, or a 24-hour fight would produce tens of thousands of UI notifications. These tiny
# typed wrappers are the single place that decides whether anyone is watching.
func _sig_combat_started(ctx: Dictionary) -> void:
	if not SimulationMode.is_silent():
		EventBus.combat_started.emit(ctx)

func _sig_combat_ended(reason: String, completed: Dictionary = {}) -> void:
	var payload: Dictionary = (context if completed.is_empty() else completed).duplicate(true)
	payload["reason"] = reason
	if not _run.is_empty():
		_run["reason"] = reason
		run_revision += 1
	# Gameplay transitions must run during silent catch-up too.
	RaidManager._on_combat_ended(payload)
	ActionQueueManager.combat_order_ended(payload)
	if not SimulationMode.is_silent():
		EventBus.combat_ended.emit(payload)

func _sig_monster_spawned(monster_id: String, hp: int) -> void:
	if not SimulationMode.is_silent():
		EventBus.monster_spawned.emit(monster_id, hp)

func _sig_player_special(sa_id: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.player_special_attack.emit(sa_id)

func _sig_monster_special(sa_id: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.monster_special_attack.emit(sa_id)

func _sig_player_attacked(damage: int, is_crit: bool) -> void:
	if not SimulationMode.is_silent():
		EventBus.player_attacked.emit(damage, is_crit)

func _sig_monster_attacked(damage: int) -> void:
	if not SimulationMode.is_silent():
		EventBus.monster_attacked.emit(damage)

func _sig_monster_killed(monster_id: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.monster_killed.emit(monster_id)

func _sig_player_died(payload: Dictionary) -> void:
	if not SimulationMode.is_silent():
		EventBus.player_died.emit(payload)

func _sig_dungeon_completed(dungeon_id: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.dungeon_completed.emit(dungeon_id)

func _sig_monster_phase(monster_id: String, phase_name: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.monster_phase_entered.emit(monster_id, phase_name)

## The monster as it fights right now: the base record with every fired phase applied. Use
## DataLoader.get_monster() instead where the unmodified record is meant (loot, slayer, death).
func current_monster() -> Dictionary:
	var record: Dictionary = DataLoader.get_monster(current_monster_id)
	if monster_phases_fired > 0:
		record = MonsterMechanics.effective(record, monster_phases_fired)
	if endless_floor() > 0:
		record = record.duplicate(true)
		record["max_hit"] = roundi(float(record.get("max_hit", 1)) * (1.0 + 0.04 * float(endless_floor() - 1)))
	return record

func endless_floor() -> int:
	if str(context.get("type", "")) != "dungeon" or not bool(DataLoader.get_dungeon(str(context.get("id", ""))).get("endless_floors", false)):
		return 0
	return clampi(int(context.get("floor", 1)), 1, 1000000)

func _sig_status(target: String, effect_id: String, applied: bool) -> void:
	if SimulationMode.is_silent():
		return
	if applied:
		EventBus.status_effect_applied.emit(target, effect_id)
	else:
		EventBus.status_effect_expired.emit(target, effect_id)

func _sig_ability_triggered(ability_id: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.ability_triggered.emit(ability_id)

func _sig_strategy_changed(strategy_name: String) -> void:
	if not SimulationMode.is_silent():
		EventBus.strategy_changed.emit(strategy_name)

# =========================================================================
#  Control
# =========================================================================

## ctx: {type: "area"|"dungeon"|"slayer_area", id, monsters: [], endless: bool,
##       attack_style, melee_style, shard_item}
func is_expedition(dungeon_id: String) -> bool:
	var dungeon: Dictionary = DataLoader.get_dungeon(dungeon_id)
	if dungeon.has("expedition"):
		return bool(dungeon.expedition)
	if bool(dungeon.get("regular_dungeon", false)):
		return false
	var levels: Array = dungeon.get("level_range", [])
	return levels.size() > 0 and int(levels[0]) >= EXPEDITION_COMBAT_LEVEL

func expedition_unlock_reason() -> String:
	if PlayerData.get_combat_level() < EXPEDITION_COMBAT_LEVEL:
		return "Reach combat level %d" % EXPEDITION_COMBAT_LEVEL
	if not Quests.is_claimed(EXPEDITION_CHARTER):
		return "Claim the Expedition Charter task"
	return ""

## Why a dungeon is still shut: "" when it can be entered. `requires` is a {skill: level} map;
## `requires_dungeon` reuses the shop-upgrade vocabulary to chain one clear to the next unlock.
## The single evaluator every UI reads, so the list, the card and the detail pane cannot disagree.
## True while a fight inside an `equipment_locked` dungeon is running.
func equipment_locked() -> bool:
	return state != State.IDLE and state != State.DEAD and str(context.get("type", "")) == "dungeon" \
		and bool(DataLoader.get_dungeon(str(context.get("id", ""))).get("equipment_locked", false))

func dungeon_lock_reason(dungeon_id: String) -> String:
	var dungeon: Dictionary = DataLoader.get_dungeon(dungeon_id)
	var reqs: Dictionary = dungeon.get("requires", {}) as Dictionary
	for skill_id in reqs.keys():
		var needed: int = int(reqs[skill_id])
		if PlayerData.get_level(str(skill_id)) < needed:
			return "Reach %s %d" % [str(DataLoader.get_skill(str(skill_id)).get("name", skill_id)), needed]
	var task: String = str(dungeon.get("requires_quest", ""))
	if task != "" and not Quests.is_claimed(task):
		return "Claim task: %s" % Quests.get_quest(task).get("name", task)
	var land: String = str(dungeon.get("dreamland", ""))
	if land != "" and PlayerData.get_stat("dream_seconds", land) < float(dungeon.get("dream_hours", 24)) * 3600.0:
		return "Dream in %s for %d hours (%d so far)" % [DreamwalkingManager.dream(land).get("name", land), int(dungeon.get("dream_hours", 24)), int(PlayerData.get_stat("dream_seconds", land) / 3600.0)]
	for building_id in dungeon.get("requires_building", {}):
		if TownshipManager.level_of(str(building_id)) < int(dungeon.requires_building[building_id]):
			return "Complete %s" % DataLoader.township_buildings.get(building_id, {}).get("name", building_id)
	for item_id in dungeon.get("entry_items", {}):
		if not BankManager.has_item(str(item_id), int(dungeon.entry_items[item_id])):
			return "Entry requires %s x%d" % [DataLoader.get_item(str(item_id)).get("name", item_id), int(dungeon.entry_items[item_id])]
	var prev: String = str(dungeon.get("requires_dungeon", ""))
	if prev != "" and not (PlayerData.completion_log.get("dungeons", {}) as Dictionary).has(prev):
		return "Clear %s" % str(DataLoader.get_dungeon(prev).get("name", prev))
	return ""

func start_combat(ctx: Dictionary) -> bool:
	if str(ctx.get("type", "")) == "dungeon":
		var dungeon_id: String = str(ctx.get("id", ""))
		if is_expedition(dungeon_id):
			var reason: String = expedition_unlock_reason()
			if reason != "":
				EventBus.notify("Expedition locked: %s" % reason, "warn")
				return false
		var authored: Dictionary = DataLoader.get_dungeon(dungeon_id)
		if (bool(authored.get("stronghold", false)) or bool(authored.get("raid", false))) and (ctx.get("monsters", []) != authored.get("monsters", []) or bool(ctx.get("endless", false))):
			EventBus.notify("This challenge must run its complete authored encounter sequence.", "warn")
			return false
		var gate: String = dungeon_lock_reason(dungeon_id)
		if gate != "":
			EventBus.notify("%s is locked: %s" % [str(DataLoader.get_dungeon(dungeon_id).get("name", dungeon_id)), gate], "warn")
			return false
	if state != State.IDLE and state != State.DEAD:
		EventBus.notify("Already fighting — retreat first.", "warn")
		return false
	if (ctx.get("monsters", []) as Array).is_empty():
		EventBus.notify("Nothing to fight here yet.", "warn")
		return false
	# Consume entry provisions only after every start check has passed.
	if str(ctx.get("type", "")) == "dungeon":
		var dungeon: Dictionary = DataLoader.get_dungeon(str(ctx.get("id", "")))
		for item_id in dungeon.get("entry_items", {}):
			BankManager.remove_item(str(item_id), int(dungeon.entry_items[item_id]))
	context = ctx.duplicate(true)
	_begin_run()
	DungeonModifierManager.begin_attempt(context)
	if bool(DataLoader.get_dungeon(str(context.get("id", ""))).get("endless_floors", false)):
		context["floor"] = 1
	context["index"] = 0
	attack_style = str(ctx.get("attack_style", attack_style))
	melee_style = str(ctx.get("melee_style", melee_style))
	player_max_hp = _compute_max_hp()
	if player_hp <= 0.0:
		player_hp = player_max_hp
	player_hp = minf(player_hp, player_max_hp)
	player_attack_timer = 0.0
	monster_attack_timer = 0.0
	state = State.FIGHTING
	_begin_fight_clock()
	# The region's preset (which may re-slot the loadout) is adopted before the protection prayer
	# is asked for, so the prayer comes from the preset the fight is actually running.
	_apply_area_strategy(str(ctx.get("id", "")))
	_activate_strategy_prayer()
	ProgressTracker.record_region_visit(str(ctx.get("id", "")))
	_sig_combat_started(ctx)
	# Silent runs skip the UI rebuild like _spawn_monster does: with no frames in between, the
	# rebuilt nodes' queue_free never runs. state_refreshed redraws once the run ends.
	if not SimulationMode.is_silent():
		EventBus.activity_changed.emit()
	_spawn_current()
	return true

## Retreat. Always available, never punished.
func stop_combat(reason: String = "") -> void:
	var was_active: bool = state != State.IDLE
	var completed: Dictionary = context.duplicate(true)
	state = State.IDLE
	current_monster_id = ""
	context = {}
	DungeonModifierManager.end_attempt()
	player_effects.clear()
	monster_effects.clear()
	# A speedup still waiting to be spent belongs to the fight that earned it.
	_ability_interval_percent = 0.0
	respawn_timer = 0.0
	if was_active:
		_sig_combat_ended("retreat" if reason == "" else reason, completed)
		if not SimulationMode.is_silent():
			EventBus.activity_changed.emit()

func run_readout() -> Dictionary:
	return _run.duplicate(true)


func _begin_run() -> void:
	_run = {"encounter": str(context.get("id", "")), "reason": "", "kills": 0, "xp": 0.0, "food": 0, "loot": {}}
	run_revision += 1


func _tally_run(key: String, amount: float) -> void:
	if _run.is_empty() or _run.reason != "" or amount <= 0.0:
		return
	_run[key] += amount
	run_revision += 1


func _grant_run_item(item_id: String, quantity: int) -> void:
	if not _run.is_empty() and _run.reason == "" and quantity > 0:
		var loot: Dictionary = _run.loot
		loot[item_id] = int(loot.get(item_id, 0)) + quantity
		run_revision += 1
	BankManager.add_item_guaranteed(item_id, quantity)


func _monster_sequence() -> Array:
	return context.get("monsters", [])

func _spawn_current() -> void:
	var seq: Array = _monster_sequence()
	if seq.is_empty():
		_complete_combat()
		return
	# Open regions are endless: a random spawn from the pool each time.
	if bool(context.get("endless", false)):
		_spawn_monster(str(seq[_rng.randi_range(0, seq.size() - 1)]))
		return
	var idx: int = int(context.get("index", 0))
	if idx >= seq.size():
		_complete_combat()
		return
	_spawn_monster(str(seq[idx]))

func _spawn_monster(monster_id: String) -> void:
	_phase_snapshot = {}
	if DataLoader.get_monster(monster_id).is_empty():
		# Content guard: a bad reference ends the fight instead of fighting a ghost.
		push_warning("CombatManager: unknown monster '%s'" % monster_id)
		_complete_combat()
		return
	current_monster_id = monster_id
	monster_phases_fired = 0
	var m: Dictionary = DataLoader.get_monster(monster_id)
	monster_max_hp = maxi(1, int(m.get("hitpoints", 10)))
	monster_max_hp = maxi(1, roundi(float(monster_max_hp) * (1.0 + DungeonModifierManager.modifier("enemy_hp_percent") / 100.0)))
	# A raid difficulty's hp_mult makes its golbins actually tankier. Every raid enemy is spawned
	# through here, so this is the one place the multiplier has to be applied.
	if _in_raid():
		monster_max_hp = maxi(1, int(round(float(monster_max_hp) * RaidManager.enemy_hp_mult())))
	if endless_floor() > 0:
		monster_max_hp = maxi(1, roundi(float(monster_max_hp) * (1.0 + 0.12 * float(endless_floor() - 1))))
	monster_hp = monster_max_hp
	monster_attack_interval = maxf(CombatSimulator.MONSTER_INTERVAL_FLOOR, float(m.get("attack_speed", 3.0)))
	monster_attack_timer = 0.0
	player_attack_timer = 0.0
	player_attack_interval = ModifierManager.get_attack_interval(EquipmentManager.get_weapon_attack_speed())
	monster_effects.clear()
	state = State.FIGHTING
	_sig_monster_spawned(monster_id, monster_hp)
	# A new enemy IS a new activity: the fight readout, the activity strip and the overview
	# rebuild from activity_changed and read current_monster_id when they do, so a spawn
	# must announce itself or those portraits freeze on the session's first enemy.
	if not SimulationMode.is_silent():
		EventBus.activity_changed.emit()
	SimulationMode.bump("encounters", monster_id, 1.0)

# =========================================================================
#  Tick
# =========================================================================

func _process(delta: float) -> void:
	if SimulationMode.is_silent():
		return   # offline catch-up drives tick() explicitly
	if GameManager.is_paused:
		return   # Pause must stop the fight, not just the playtime clock
	tick(delta)

func tick(delta: float) -> void:
	if not combat_enabled or delta <= 0.0:
		return
	if state == State.IDLE:
		return
	if _check_queue_order():
		return
	_fight_clock += delta
	_trim_dps_window()
	_tick_player_effects(delta)
	_tick_monster_effects(delta)
	match state:
		State.FIGHTING:
			_tick_fighting(delta)
		State.RESPAWNING:
			respawn_timer -= delta
			if respawn_timer <= 0.0:
				if not bool(context.get("endless", false)):
					context["index"] = int(context.get("index", 0)) + 1
				_spawn_current()
		State.DEAD:
			# A defeated character does not keep fighting. The player must act.
			pass

func _check_queue_order() -> bool:
	if state == State.IDLE or not context.has("queue_order_id"):
		return false
	var reason: String = ActionQueueManager.combat_order_stop_reason(context)
	if reason.is_empty():
		return false
	stop_combat(reason)
	return true

func _tick_fighting(delta: float) -> void:
	player_attack_interval = maxf(0.25, ModifierManager.get_attack_interval(EquipmentManager.get_weapon_attack_speed()))
	# A Flurry-class ability is a PER-TICK speedup, not a per-swing one: the interval is recomputed
	# from ModifierManager at the top of every tick, so a speedup held in the field would be
	# overwritten before it ever reached a swing. It is spent here instead and cleared, which means
	# it covers every swing this tick's while-loop fires — one swing live at ~16ms frames, as many
	# as the accumulated timer allows during a 1s offline step. Positive percent = faster.
	# ModifierManager.get_attack_interval (ModifierManager.gd:155) is the canonical formula this
	# mirrors; there is no helper that takes an extra percent, so if that one changes, change this.
	player_attack_interval = maxf(0.25, player_attack_interval * (1.0 - _ability_interval_percent / 100.0))
	_ability_interval_percent = 0.0
	if _in_raid():
		player_attack_interval *= 0.5   # everyone attacks at 2x speed in the raid
	monster_attack_interval = maxf(CombatSimulator.MONSTER_INTERVAL_FLOOR, float(current_monster().get("attack_speed", 3.0)))
	monster_attack_interval *= maxf(0.25, 1.0 - DungeonModifierManager.modifier("enemy_attack_speed_percent") / 100.0)
	player_attack_interval *= 1.0 + StatusEffect.total(player_effects, "attack_interval_percent") / 100.0
	monster_attack_interval *= 1.0 + StatusEffect.total(monster_effects, "attack_interval_percent") / 100.0
	if not _is_player_stunned(): player_attack_timer += delta
	if not CombatSimulator._blocked(monster_effects): monster_attack_timer += delta
	var guard: int = 0
	while player_attack_timer >= player_attack_interval and state == State.FIGHTING and guard < 512 and not _is_player_stunned():
		guard += 1
		player_attack_timer -= player_attack_interval
		_player_attack()
		_regen_after_attack()
		if _check_queue_order():
			return
	guard = 0
	while monster_attack_timer >= monster_attack_interval and state == State.FIGHTING and guard < 512 and not CombatSimulator._blocked(monster_effects):
		guard += 1
		monster_attack_timer -= monster_attack_interval
		_monster_attack()
	_auto_eat()
	_check_queue_order()

# =========================================================================
#  Stats
# =========================================================================

func _compute_max_hp() -> float:
	return maxf(10.0, float(PlayerData.get_level("hitpoints")) * 10.0)

func _player_effective(skill_id: String) -> int:
	return PlayerData.get_level(skill_id) + ModifierManager.get_hidden_levels(skill_id)

# =========================================================================
#  Session meters (DPS window, damage and gold tallies)
# =========================================================================

## Add a player hit to the rolling DPS window. Called from the one place that resolves a
## player attack, so every damage source (styles, crits, special attacks) is counted once.
func _restore_hp(amount: float, source := "") -> void:
	var before := player_hp
	player_hp = minf(player_hp + amount, _compute_max_hp())
	var actual := maxf(0.0, player_hp - before)
	session_healing += actual
	if source == "food":
		food_healing += actual
	elif source == "sunrise":
		sunrise_healing += actual

func _record_damage(dmg: int, source := "") -> void:
	var amount: float = float(maxi(0, dmg))
	if amount <= 0.0:
		return
	session_damage_dealt += amount
	if source == "special":
		special_damage += dmg
		special_hits += 1
	elif source == "status":
		status_damage += dmg
	_dmg_deque.append([_fight_clock, amount])
	_trim_dps_window()

## Damage the player took. Every site that lowers player_hp routes through here so the
## "taken" column can never disagree with the HP bar.
func _record_damage_taken(dmg: float) -> void:
	session_damage_taken += maxf(0.0, dmg)

func _record_gp(amount: float) -> void:
	if amount > 0.0:
		session_gp_earned += amount

## Drop window entries that have aged out, and rebase the window clock so `_fight_clock`
## growing without bound cannot eventually lose float precision.
func _trim_dps_window() -> void:
	while not _dmg_deque.is_empty() and (_fight_clock - float(_dmg_deque[0][0])) > DPS_WINDOW:
		_dmg_deque.pop_front()
	if _fight_clock - _dmg_window_time > DPS_WINDOW:
		_dmg_window_time = _fight_clock - DPS_WINDOW

## Damage per second over the trailing window.
##
## The total is summed from the deque every read rather than kept as a running cache that
## _trim_dps_window subtracts from: a window that ages out while nobody is attacking (a
## monster being slow, a player being stunned) would otherwise keep reporting a rate built
## on hits that are no longer inside the window. Summing 60s of hits is not a hot path.
func dps() -> float:
	if _dmg_deque.is_empty():
		return 0.0
	var span: float = minf(_fight_clock, DPS_WINDOW)
	if span <= 0.0:
		return 0.0
	var total: float = 0.0
	for entry in _dmg_deque:
		total += float((entry as Array)[1])
	return total / span

## One dictionary for the whole readout, so the panel never recomputes the window itself.
func session_readout() -> Dictionary:
	var fight_damage: float = session_damage_dealt - _fight_damage_start
	var fight_time: float = _fight_clock - _fight_dps_clock_start
	return {
		"dps": dps(),
		"damage_dealt": session_damage_dealt,
		"normal": session_damage_dealt - special_damage - status_damage,
		"special": special_damage, "special_hits": special_hits, "status": status_damage,
		"healing": session_healing, "food_healing": food_healing,
		"sunrise": sunrise_healing, "sunrise_hits": sunrise_hits,
		"eclipse": eclipse_damage, "eclipse_extra": eclipse_extra_hits,
		"damage_taken": session_damage_taken,
		"gp_earned": session_gp_earned,
		"kills": kills_this_session,
		"deaths": deaths_this_session,
		"fight_dps": (fight_damage / fight_time) if fight_time > 0.0 else 0.0,
		"fight_time": fight_time,
		"fighting": state == State.FIGHTING,
	}

## Reset the per-fight averages. Called on start_combat; session totals survive so the
## player can still see the whole run's numbers.
func _begin_fight_clock() -> void:
	_fight_dps_clock_start = _fight_clock
	_fight_damage_start = session_damage_dealt

func _player_accuracy(style: String, selected_melee: String = "") -> int:
	var attack_key: String = "stab"
	if style == "melee":
		attack_key = melee_style if selected_melee == "" else selected_melee
	elif style == "ranged":
		attack_key = "ranged_attack"
	else:
		attack_key = "magic_attack"
	var eff: int = 1
	match style:
		"melee":
			eff = _player_effective("attack")
		"ranged":
			eff = _player_effective("ranged")
		"magic":
			eff = _player_effective("magic")
	return CombatFormulas.accuracy_rating(eff, EquipmentManager.get_attack_bonus(attack_key),
		ModifierManager.get_accuracy_percent(style) + ArcaneSkills.accuracy_percent(style))

## Every magic attack casts the spell of the equipped staff, and the spell's base max hit is what
## makes a better staff hit harder. Weapons that declare no spell keep the old fixed base of 10.
const DEFAULT_SPELL_MAX_HIT: float = 10.0

func _spell_max_hit() -> float:
	var weapon: Dictionary = DataLoader.get_item(EquipmentManager.get_equipped(ItemData.EquipmentSlot.WEAPON))
	return float(weapon.get("spell_max_hit", DEFAULT_SPELL_MAX_HIT)) * ArcaneSkills.damage_multiplier()

func _player_max_hit(style: String) -> int:
	if style == "magic":
		var eff_magic: int = _player_effective("magic")
		return CombatFormulas.max_hit_magic(_spell_max_hit(), float(EquipmentManager.get_strength_bonus("magic")),
			eff_magic, ModifierManager.get_max_hit_percent("magic"), ModifierManager.get_max_hit_flat("magic"),
			PlayerData.game_mode)
	var strength_skill: String = "strength" if style == "melee" else "ranged"
	var eff: int = _player_effective(strength_skill)
	var sb: float = float(EquipmentManager.get_strength_bonus(style))
	return CombatFormulas.max_hit_melee_ranged(PlayerData.game_mode, eff, sb,
		ModifierManager.get_max_hit_percent(style), ModifierManager.get_max_hit_flat(style))

func _monster_evasion_for(style: String) -> int:
	var m: Dictionary = DataLoader.get_monster(current_monster_id)
	var rating: int = 0
	match style:
		"melee":
			rating = int(m.get("melee_evasion", 10))
		"ranged":
			rating = int(m.get("ranged_evasion", 10))
		_:
			rating = int(m.get("magic_evasion", 10))
	# Veil: a flat bonus on the rating, so the player has to bring more accuracy to land the same
	# hit rate. Read here rather than at the call sites so the stat comparison the UI shows and the
	# roll _player_attack makes are the same number.
	if (m.get("passives", []) as Array).has("veil"):
		rating += ENEMY_VEIL_BONUS
	return rating

func _player_evasion_for(monster_style: String) -> int:
	var eff_def: int = _player_effective("defence")
	if monster_style == "magic":
		return CombatFormulas.evasion_magic(eff_def, _player_effective("magic"),
			EquipmentManager.get_defence_bonus("magic"), ModifierManager.get_evasion_percent("magic"))
	return CombatFormulas.evasion_melee_ranged(eff_def, EquipmentManager.get_defence_bonus(monster_style),
		ModifierManager.get_evasion_percent(monster_style))

## Public read-only summary so the UI can show stat comparisons without duplicating maths.
func player_combat_summary(style: String = "", selected_melee: String = "") -> Dictionary:
	var use_style: String = attack_style if style == "" else style
	var use_melee: String = melee_style if selected_melee == "" else selected_melee
	return {
		"max_hp": _compute_max_hp(),
		"hp": player_hp,
		"style": use_style,
		"melee_style": use_melee,
		"accuracy": _player_accuracy(use_style, use_melee),
		"max_hit": _player_max_hit(use_style),
		"attack_interval": maxf(0.25, ModifierManager.get_attack_interval(EquipmentManager.get_weapon_attack_speed(use_style))),
		"damage_reduction": clampf(ModifierManager.get_damage_reduction() + EquipmentManager.get_damage_reduction(), 0.0, 90.0),
		"evasion": {
			"melee": _player_evasion_for("melee"),
			"ranged": _player_evasion_for("ranged"),
			"magic": _player_evasion_for("magic"),
		},
	}

## Stat comparison against the current target, derived from the live model.
func target_comparison() -> Dictionary:
	if current_monster_id == "":
		return {}
	var m: Dictionary = current_monster()
	var m_style: String = str(m.get("attack_type", "melee"))
	var player_acc: int = _player_accuracy(attack_style)
	var player_ev: int = _player_evasion_for(m_style)
	return {
		"monster_id": current_monster_id,
		"monster_name": str(m.get("name", current_monster_id)),
		"monster_level": int(m.get("combat_level", 1)),
		"monster_damage_type": m_style,
		"monster_max_hit": int(m.get("max_hit", 0)),
		"monster_damage_reduction": float(m.get("damage_reduction", 0.0)),
		"your_hit_chance_percent": CombatFormulas.chance_to_hit(float(player_acc), float(_monster_evasion_for(attack_style))),
		"their_hit_chance_percent": CombatFormulas.chance_to_hit(float(m.get("accuracy_rating", 10)), float(player_ev)),
		"your_max_hit": _player_max_hit(attack_style),
	}

# =========================================================================
#  Attacks
# =========================================================================

func _player_attack() -> void:
	if state != State.FIGHTING:
		return
	# Arrows and runes are spent per swing, not per hit, so a miss still costs a shot. The
	# Marksmanship skillcapes refund a share of them; CombatFormulas keeps this identical to the
	# simulator's depletion model.
	if not PlayerData.active_prayers.is_empty() and PlayerData.prayer_points < PrayerManager.cost_per_attack():
		PrayerManager.spend_for_attack()
	var weapon_cost: Dictionary = EquipmentManager.get_attack_cost()
	var attack_cost: Dictionary = CombatFormulas.ammo_cost(_rng, weapon_cost, attack_supply_preservation(attack_style))
	if not bool(BankManager.consume_bundle(attack_cost).ok):
		stop_combat("supplies exhausted")
		return
	# Abilities: the cooldown is spent on every player attack, before any roll, so the cost of an
	# ability is the same whether or not the swing connects.
	_decrement_ability_cooldowns()
	PrayerManager.spend_for_attack()   # active prayers cost points per attack
	PotionManager.consume_charge("combat")
	var m: Dictionary = current_monster()
	var m_style: String = str(m.get("attack_type", "melee"))
	var acc: int = _player_accuracy(attack_style)
	var eva: int = _monster_evasion_for(attack_style)
	var hit_chance: float = CombatFormulas.chance_to_hit(float(acc), float(eva))
	# Combat triangle (player attacks monster).
	var mode_cfg: Dictionary = DataLoader.game_modes.get(PlayerData.game_mode, {})
	var tri: Dictionary = CombatFormulas.triangle(attack_style, m_style, mode_cfg)
	hit_chance = clampf(hit_chance + float(tri["accuracy_percent"]), 0.0, 100.0)
	# Open-region hazard: hostile ground costs accuracy.
	hit_chance = clampf(hit_chance + float(_active_hazard().get("player_accuracy_percent", 0.0)), 0.0, 100.0)
	hit_chance = clampf(hit_chance + DungeonModifierManager.modifier("player_accuracy_percent"), 0.0, 100.0)
	# Specials roll first so an accuracy-ignoring one can land through a miss.
	var sa: Dictionary = _roll_special_attack(EquipmentManager.get_weapon_special_attack())
	if not bool(sa.get("ignores_accuracy", false)) and _rng.randf() * 100.0 > hit_chance:
		# A whiff fires nothing, so the hook must not keep pointing at the last ability that did.
		_last_ability_fired = ""
		return
	# Abilities roll only on a landed hit, and at most one of them takes the swing.
	_roll_abilities()
	# Everything below reads the fired record, and this runs on EVERY landed hit, so the lookup and
	# the two effects that need no damage number are hoisted behind the fired check.
	var ab_effect: Dictionary = {}
	if _last_ability_fired != "":
		var ab: Dictionary = DataLoader.get_ability(_last_ability_fired)
		ab_effect = ab.get("effect", {})
		_apply_ability_status(ab)
		_ability_interval_percent += float(ab_effect.get("interval_percent", 0.0))
	var mh: int = maxi(1, _player_max_hit(attack_style))
	# max_hit_percent is a percentage of this swing's max hit, the same convention (and the same
	# place) as the combat triangle below.
	mh = maxi(1, int(floor(float(mh) * (1.0 + float(ab_effect.get("max_hit_percent", 0.0)) / 100.0))))
	mh = maxi(1, int(floor(float(mh) * (1.0 + float(tri["damage_percent"]) / 100.0))))
	var mn: int = CombatFormulas.min_hit(mh,
		ModifierManager.get_modifier(ModifierKeys.MIN_HIT_PERCENT_OF_MAX) / 100.0,
		ModifierManager.get_modifier(ModifierKeys.MIN_HIT_FLAT))
	var res: Dictionary = CombatFormulas.roll_damage(_rng, mn, mh, float(m.get("damage_reduction", 0.0)),
		ModifierManager.get_crit_chance() + float(ab_effect.get("crit_chance_percent", 0.0)),
		ModifierManager.get_crit_multiplier())
	var dmg: int = int(res["damage"])
	dmg = maxi(0, roundi(float(dmg) * (1.0 + DungeonModifierManager.modifier("player_damage_percent") / 100.0)))
	var is_crit: bool = bool(res["is_crit"])
	# Weapon special attack: replaces the normal attack and may apply a status.
	var before_special := dmg
	if not sa.is_empty():
		dmg = maxi(1, int(floor(float(dmg) * float(sa.get("damage_multiplier", 1.0)))))
		_sig_player_special(str(sa.get("id", "")))
		_apply_special_status(sa, "monster")
		var heal_frac: float = float(sa.get("heal_fraction", 0.0))
		if sa.get("full_set", "") == "legendary":
			sunrise_hits += 1
			_restore_hp(float(dmg) * maxf(0.0, heal_frac - EquipmentManager.SUNRISE_HEAL))
			_restore_hp(float(dmg) * EquipmentManager.SUNRISE_HEAL, "sunrise")
		elif heal_frac > 0.0:
			_restore_hp(float(dmg) * heal_frac)
	dmg = _final_hit(m, dmg)
	if sa.get("full_set", "") == "relic":
		var baseline := maxi(1, floori(before_special * float(sa.base_multiplier)))
		eclipse_damage += maxi(0, dmg - _final_hit(m, baseline))
		if sa.get("extra_trigger", false):
			eclipse_extra_hits += 1
	EnchantingManager.on_hit(dmg)
	# heal_on_hit_fraction is a FRACTION (0..1) of the damage this swing dealt, the same precedent
	# as special_attacks.json's heal_fraction — never a percent.
	var ab_heal: float = float(ab_effect.get("heal_on_hit_fraction", 0.0))
	if ab_heal > 0.0:
		_apply_ability_heal(float(dmg) * ab_heal)
	apply_damage_to_monster(dmg)
	_sig_player_attacked(dmg, is_crit)
	_record_damage(dmg, "special" if not sa.is_empty() else "normal")
	_grant_combat_xp(dmg)
	SummoningManager.on_combat_action()
	var ls: float = ModifierManager.get_life_steal()
	if ls > 0.0:
		_restore_hp(float(dmg) * ls / 100.0)

func _final_hit(m: Dictionary, dmg: int) -> int:
	# Monster style affinity and armor apply once, to the final hit (specials included). The
	# minimum of 1 only keeps a positive hit from rounding away; a hit DR floored to 0 stays 0.
	if dmg > 0:
		dmg = maxi(1, int(floor(float(dmg) * MonsterMechanics.affinity_multiplier(m, attack_style))))
	dmg = MonsterMechanics.armored_reduce(m, dmg)
	return _status_scaled(dmg, player_effects, monster_effects)

## A hit after status effects: the attacker's own debuffs (damage dealt) and the target's
## vulnerabilities (damage taken). A positive hit never rounds to nothing.
func _status_scaled(dmg: int, attacker_effects: Array, target_effects: Array) -> int:
	if dmg <= 0 or (attacker_effects.is_empty() and target_effects.is_empty()):
		return dmg
	var mult: float = 1.0 + (StatusEffect.total(attacker_effects, "damage_dealt_percent") 		+ StatusEffect.total(target_effects, "damage_taken_percent")) / 100.0
	return maxi(1, int(floor(float(dmg) * maxf(0.0, mult))))

## Regeneration is per own attack, hit or miss, so it wraps the swing.
func _monster_attack() -> void:
	if state != State.FIGHTING:
		return
	# Read before the swing: a swing that kills the player ends the fight and clears the monster.
	var regenerates: bool = (current_monster().get("passives", []) as Array).has("regeneration")
	_monster_swing()
	if regenerates and monster_hp > 0:
		monster_hp = mini(monster_max_hp, monster_hp + maxi(1, int(float(monster_max_hp) * ENEMY_REGEN_FRACTION)))

func _monster_swing() -> void:
	var m: Dictionary = current_monster()
	var m_style: String = str(m.get("attack_type", "melee"))
	var acc: float = float(m.get("accuracy_rating", 10))
	var eva: int = _player_evasion_for(m_style)
	# Open-region hazard: fouled footing costs evasion rating.
	eva = maxi(0, int(float(eva) * (1.0 + float(_active_hazard().get("player_evasion_percent", 0.0)) / 100.0)))
	var hit_chance: float = CombatFormulas.chance_to_hit(acc, float(eva))
	hit_chance *= 1.0 + DungeonModifierManager.modifier("enemy_accuracy_percent") / 100.0
	var mode_cfg: Dictionary = DataLoader.game_modes.get(PlayerData.game_mode, {})
	var tri: Dictionary = CombatFormulas.triangle(m_style, attack_style, mode_cfg)
	hit_chance = clampf(hit_chance + float(tri["accuracy_percent"]), 0.0, 100.0)
	if _rng.randf() * 100.0 > hit_chance:
		return
	# Prayers: Protect from X gives an 80% dodge chance.
	if _has_protection_prayer(m_style):
		if _rng.randf() < 0.8:
			return
	var raw: float = float(_rng.randi_range(1, maxi(1, int(m.get("max_hit", 1)))))
	raw *= (1.0 + float(tri["damage_percent"]) / 100.0)
	# A raging monster hits harder as it nears death — but only one that actually has the
	# enrage passive; every other monster swings at the same strength all fight.
	if (m.get("passives", []) as Array).has("enrage"):
		raw *= CombatFormulas.enrage_multiplier(float(monster_hp) / float(maxi(1, monster_max_hp)),
			ENRAGE_HP_FRACTION, ENRAGE_MULTIPLIER)
	# Open-region hazard: hostile ground hits harder.
	raw *= (1.0 + float(_active_hazard().get("enemy_damage_percent", 0.0)) / 100.0)
	raw *= (1.0 + DungeonModifierManager.modifier("enemy_damage_percent") / 100.0)
	if str(context.get("type", "")) == "area":
		raw *= RegionalEventsManager.enemy_damage_multiplier(str(context.get("id", "")))
	# Rage: a wounded monster hits harder, scaled off its CURRENT hp, so a monster that regenerates
	# or leechs is never free damage. Sits after the triangle and the hazard because both of those
	# are properties of WHERE the fight happens; this one is a property of the monster.
	raw *= _enemy_rage_multiplier(monster_hp, monster_max_hp)
	# ModifierManager combines its own sources; worn equipment adds on top. Clamped because
	# _combine multiplies out and can exceed 100%, which would make the multiplier negative and
	# turn every hit into a heal.
	var dr: float = clampf(ModifierManager.get_damage_reduction() + EquipmentManager.get_damage_reduction(), 0.0, 90.0)
	dr = maxf(0.0, dr - DungeonModifierManager.modifier("ignore_dr_percent"))
	var dmg: int = maxi(0, int(floor(raw * (1.0 - dr / 100.0))))
	var sa: Dictionary = _roll_special_attack_from_ids(m.get("special_attacks", []))
	if not sa.is_empty():
		dmg = maxi(1, int(floor(float(dmg) * float(sa.get("damage_multiplier", 1.0)))))
		_sig_monster_special(str(sa.get("id", "")))
		_apply_special_status(sa, "player")
	dmg = _status_scaled(dmg, monster_effects, player_effects)
	player_hp -= float(dmg)
	_record_damage_taken(float(dmg))
	_sig_monster_attacked(dmg)
	var passives: Array = m.get("passives", [])
	# Venom: a landed hit may poison the player (the status is applied to the player only).
	if dmg > 0 and passives.has("venomous") and _rng.randf() < MonsterMechanics.VENOM_CHANCE:
		var venom: Dictionary = MonsterMechanics.venom_status(int(m.get("max_hit", 1)))
		apply_status("player", str(venom["id"]), float(venom["duration"]), float(venom["damage_per_tick"]))
	# Lifedrain: the monster heals a share of the damage it dealt, capped at its max HP.
	if dmg > 0 and monster_hp > 0 and passives.has("lifedrain"):
		monster_hp = mini(monster_max_hp, monster_hp + MonsterMechanics.lifedrain_heal(dmg))
	# Leech: a fraction of what this swing dealt, and never past its own maximum. The monster_hp > 0
	# guard is the same one regeneration needs — a status that killed the monster earlier in this
	# same tick leaves nothing to heal.
	if monster_hp > 0 and (m.get("passives", []) as Array).has("leech"):
		monster_hp = mini(monster_max_hp, monster_hp + maxi(1, int(float(dmg) * ENEMY_LEECH_FRACTION)))
	if player_hp <= 0.0:
		_player_death(m.get("name", current_monster_id))

## A monster's rage multiplier: 1.0 at full health, rising to 1.0 + ENEMY_RAGE_BONUS_FRACTION as its
## health falls. A function rather than an inline expression so the simulator can mirror the shape
## exactly and so the curve is assertable without a fight — a fight can only show that rage bites.
func _enemy_rage_multiplier(monster_hp: int, monster_max_hp: int) -> float:
	if (DataLoader.get_monster(current_monster_id).get("passives", []) as Array).has("rage"):
		var wounded: float = 1.0 - clampf(float(monster_hp) / float(maxi(1, monster_max_hp)), 0.0, 1.0)
		return 1.0 + ENEMY_RAGE_BONUS_FRACTION * wounded
	return 1.0

## The current open-region hazard, if any (dungeons and towns are sheltered).
## hitpoints_regen_flat: heal a flat amount after each of the player's own attacks. The
## simulator applies the same rule at the same point, so its survival numbers match.
func _regen_after_attack() -> void:
	var regen: float = ModifierManager.get_hp_regen_per_attack()
	if regen > 0.0 and state == State.FIGHTING and player_hp > 0.0:
		_restore_hp(regen)

func _active_hazard() -> Dictionary:
	if str(context.get("type", "")) != "area":
		return {}
	return region_hazard(str(context.get("id", "")))

func attack_supply_preservation(style: String) -> float:
	var preservation: float = ModifierManager.get_modifier(ModifierKeys.AMMO_PRESERVATION_PERCENT)
	if style == "magic":
		preservation += ModifierManager.get_modifier(ModifierKeys.RUNE_PRESERVATION_PERCENT)
	return preservation

func region_hazard(area_id: String) -> Dictionary:
	var area: Dictionary = DataLoader.areas.get(area_id, {})
	if str(area.get("pacified_by", "")) != "" and Quests.is_claimed(str(area.pacified_by)):
		return {}
	return ModifierManager.negated_hazard(area.get("hazard", {}))

## True while a raid is running. RaidManager marks the fight by context "type" only, so every
## raid-specific rule in the engine asks here rather than reading a key that is never set.
func _in_raid() -> bool:
	return str(context.get("type", "")) == "raid"

func _has_protection_prayer(style: String) -> bool:
	var want: String = {"melee": "protect_from_melee", "ranged": "protect_from_ranged", "magic": "protect_from_magic"}.get(style, "")
	return want != "" and PlayerData.active_prayers.has(want)

func apply_damage_to_monster(dmg: int) -> void:
	if dmg <= 0 or state != State.FIGHTING:
		return
	monster_hp -= dmg
	if monster_hp <= 0:
		monster_hp = 0
		_on_monster_death()
		return
	_fire_due_phases()
	# Thorns: a spiny creature pays back a fraction of what it was dealt while it still
	# stands. Reflected damage is not an attack, so DR and prayers do not apply to it.
	var m: Dictionary = current_monster()
	if (m.get("passives", []) as Array).has("thorns"):
		var reflect: int = CombatFormulas.thorns_reflect(dmg, ENEMY_THORNS_FRACTION)
		if reflect > 0:
			player_hp -= float(reflect)
			_record_damage_taken(float(reflect))
			_sig_monster_attacked(reflect)
			if player_hp <= 0.0:
				_player_death(str(m.get("name", current_monster_id)))

## Fire every boss phase whose HP threshold is now crossed (HP fraction of the possibly
## raid-scaled pool), once each and in order. A phase status goes straight to the player
## through apply_status; the monster's own effect immunity never gates it.
func _fire_due_phases() -> void:
	var phases: Array = DataLoader.get_monster(current_monster_id).get("phases", [])
	if phases.is_empty():
		return
	var due: int = MonsterMechanics.phases_due(phases, monster_phases_fired,
		float(monster_hp) / float(maxi(1, monster_max_hp)))
	while monster_phases_fired < due:
		var phase: Dictionary = phases[monster_phases_fired]
		monster_phases_fired += 1
		var status: Dictionary = (phase.get("effects", {}) as Dictionary).get("apply_status", {})
		if not status.is_empty():
			apply_status("player", str(status.get("id", "")), float(status.get("duration", 3.0)),
				float(status.get("damage_per_tick", 0.0)))
		var phase_name: String = str(phase.get("name", ""))
		_phase_snapshot = {"name": phase_name, "food": available_food()}
		_sig_monster_phase(current_monster_id, phase_name)

func _add_combat_skill_xp(skill_id: String, amount: float) -> void:
	var before: float = PlayerData.get_xp(skill_id)
	PlayerData.add_xp(skill_id, amount * ModifierManager.get_skill_xp_multiplier(skill_id))
	_tally_run("xp", PlayerData.get_xp(skill_id) - before)

func _grant_combat_xp(damage: int) -> void:
	_add_combat_skill_xp("hitpoints", CombatFormulas.hitpoints_xp(float(damage)))
	if attack_style == "melee":
		match melee_style:
			"stab": _add_combat_skill_xp("attack", CombatFormulas.style_xp(float(damage)))
			"slash": _add_combat_skill_xp("strength", CombatFormulas.style_xp(float(damage)))
			"block": _add_combat_skill_xp("defence", CombatFormulas.style_xp(float(damage)))
	else:
		_add_combat_skill_xp(attack_style, CombatFormulas.style_xp(float(damage)))
	if not PlayerData.active_prayers.is_empty():
		_add_combat_skill_xp("prayer", CombatFormulas.prayer_xp(float(damage), float(PlayerData.active_prayers.size())))

# =========================================================================
#  Special attacks
# =========================================================================

## ONE roll, exactly where it always was and against the same kind of number: a strategy's
## special_bias only scales the value this draw is compared against, so the stream the offline path
## replays is unchanged. The `chance <= 0.0` arm is what makes "hold" a guarantee rather than a
## 1-in-2^53 promise — randf() can return 0.0, and `0.0 > 0.0` is false.
func _roll_special_attack(sa_def: Dictionary) -> Dictionary:
	if sa_def.is_empty():
		return {}
	var bias: String = str(active_strategy.get("special_bias", "normal"))
	var chance: float = _biased_special_chance(float(sa_def.get("trigger_chance", 10.0)), bias)
	var roll: float = _rng.randf() * 100.0
	if chance <= 0.0 or roll > chance:
		return {}
	if sa_def.get("full_set", "") == "relic" and roll > _biased_special_chance(float(sa_def.base_chance), bias):
		var boosted := sa_def.duplicate()
		boosted["extra_trigger"] = true
		return boosted
	return sa_def

func _roll_special_attack_from_ids(ids: Array) -> Dictionary:
	for sa_id in ids:
		var sa_def: Dictionary = DataLoader.get_special_attack(str(sa_id))
		if not sa_def.is_empty() and _rng.randf() * 100.0 <= float(sa_def.get("trigger_chance", 10.0)):
			return sa_def
	return {}

func _apply_special_status(sa: Dictionary, target: String) -> void:
	var status_id: String = str(sa.get("applies_status", ""))
	if status_id == "":
		return
	if _rng.randf() * 100.0 > float(sa.get("status_chance", 100.0)):
		return
	apply_status(target, status_id, float(sa.get("status_duration", 3.0)), float(sa.get("status_damage_per_tick", 0.0)))

# =========================================================================
#  Death & loot
# =========================================================================

func _on_monster_death() -> void:
	var m: Dictionary = DataLoader.get_monster(current_monster_id)
	var on_task: bool = str(PlayerData.slayer_task.get("monster_id", "")) == current_monster_id
	SlayerManager._on_kill(current_monster_id)
	_sig_monster_killed(current_monster_id)
	kills_this_session += 1
	_tally_run("kills", 1)
	PlayerData.discover_monster(current_monster_id)
	ProgressTracker.record_kill(current_monster_id)
	SimulationMode.bump(SimulationMode.BUCKET_KILLS, current_monster_id, 1.0)
	_grant_loot(m)
	var slayer_xp: float = CombatFormulas.slayer_xp_for_kill(float(m.get("hitpoints", 0)), on_task, str(context.get("type", "")) == "slayer_area")
	if slayer_xp > 0.0:
		_add_combat_skill_xp("slayer", slayer_xp)
	var respawn: float = maxf(0.25, float(m.get("respawn_time", DEFAULT_RESPAWN))
		* (1.0 - ModifierManager.get_modifier(ModifierKeys.RESPWAN_TIME_PERCENT) / 100.0))
	if bool(context.get("endless", false)):
		_spawn_current()
	else:
		state = State.RESPAWNING
		respawn_timer = respawn

## loot_only re-rolls just the loot table (the Champion foe event), skipping per-kill side effects.
func _grant_loot(m: Dictionary, loot_only: bool = false) -> void:
	if not loot_only:
		EngineeringManager.on_kill(m)
	var gp_pct: float = 1.0 + ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT) / 100.0
	var dbl: float = ModifierManager.get_modifier(ModifierKeys.GLOBAL_DOUBLE_LOOT_PERCENT) \
		+ ModifierManager.get_modifier(ModifierKeys.COMBAT_DOUBLE_LOOT_PERCENT)
	for drop in m.get("loot_table", []):
		if typeof(drop) != TYPE_DICTIONARY:
			continue
		if _rng.randf() > float(drop.get("chance", 1.0)):
			continue
		var qty: int = maxi(1, int(drop.get("quantity", 1)))
		var lo: int = int(drop.get("min_quantity", 0))
		if lo > 0:
			qty = _rng.randi_range(lo, qty)
		if _rng.randf() * 100.0 < dbl:
			qty *= 2
		if bool(drop.get("is_currency", false)):
			match str(drop.get("currency_id", "gp")):
				"slayer_coins": PlayerData.add_slayer_coins(float(qty))
				"abyssal_coins": PlayerData.add_abyssal_coins(float(qty))
				_:
					PlayerData.add_gp(float(qty) * gp_pct)
					_record_gp(float(qty) * gp_pct)
			continue
		var item_id: String = str(drop.get("item_id", ""))
		if item_id == "":
			continue
		# Loot uses the guaranteed path: a rare drop must never be lost to a full bank.
		_grant_run_item(item_id, qty)
		SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, item_id, float(qty))
		if float(drop.get("chance", 1.0)) <= SimulationMode.RARE_DROP_CHANCE_THRESHOLD:
			SimulationMode.bump(SimulationMode.BUCKET_RARE_DROPS, item_id, float(qty))
			PlayerData.record_rare_drop(item_id, qty, "combat")
	if loot_only:
		return
	const RandomEvents = preload("res://scripts/core/RandomEvents.gd")
	if RandomEvents.roll("champion_foe", _rng):
		RandomEvents.announce("champion_foe", "%s dropped its loot twice." % str(m.get("name", "")))
		_grant_loot(m, true)
	var bone: String = str(m.get("bone_type", ""))
	if bone != "":
		_grant_run_item(bone, 1)
	var shard: String = str(context.get("shard_item", ""))
	if shard != "":
		_grant_run_item(shard, 1)
	PetManager.roll_for_combat()

## Damage taken outside combat (a failed skill action). Never kills below 1 HP.
func damage_player_out_of_combat(amount: float, reason: String = "") -> void:
	if amount <= 0.0:
		return
	player_max_hp = _compute_max_hp()
	player_hp = maxf(1.0, player_hp - amount)
	if reason != "":
		EventBus.notify("%s (−%d HP)" % [reason, int(amount)], "warn")

## Defeat policy, stated explicitly:
##   * the fight ends immediately;
##   * nothing is destroyed;
##   * in every game mode the worst outcome is that ONE unequipped, unprotected, non-consumable,
##     non-companion slot is returned to storage.
## No mode deletes a character. Hardcore differs by a lower storage cap and a harsher combat
## triangle (data/game_modes.json), not by death.
func _player_death(killer: String) -> void:
	if state == State.DEAD:
		return
	player_hp = 0.0
	state = State.DEAD
	deaths_this_session += 1
	last_defeat_reason = killer
	last_defeat = {
		"encounter": str(context.get("id", "")), "type": str(context.get("type", "")),
		"monster": current_monster_id, "killer": killer,
		"monster_hp": maxi(0, monster_hp), "monster_max_hp": maxi(1, monster_max_hp),
		"food": available_food(), "auto_eat": int(PlayerData.settings.get("auto_eat_tier", 0)) > 0 or _in_raid(),
		"phase": _phase_snapshot.duplicate(),
	}
	ProgressTracker.record_death()
	SimulationMode.bump(SimulationMode.BUCKET_DEATHS, "defeat", 1.0)
	var lost: String = _lose_one_item()
	_sig_player_died({"lost_item": lost, "killer": killer})
	if not SimulationMode.is_silent():
		EventBus.activity_changed.emit()
		EventBus.notify("Defeated by %s.%s" % [killer, "" if lost == "" else " You dropped %s (returned to storage)." % lost], "error")
	stop_combat("defeat")

## Choose at most one item to send back to storage. Protected items and the weapon are
## excluded so a defeat can never strip the player's only weapon or a cherished drop.
func _lose_one_item() -> String:
	for prayer_id in PlayerData.active_prayers:
		if PrayerManager.get_prayer(str(prayer_id)).get("type", "") == "protect_item":
			return ""
	var candidates: Array[int] = []
	for slot in EquipmentManager.slots.keys():
		var slot_index: int = int(slot)
		if slot_index == ItemData.EquipmentSlot.WEAPON:
			continue
		if slot_index == ItemData.EquipmentSlot.SUMMON_1 or slot_index == ItemData.EquipmentSlot.SUMMON_2:
			continue
		var candidate_id: String = str(EquipmentManager.slots[slot])
		if candidate_id == "" or BankManager.is_protected(candidate_id):
			continue
		candidates.append(slot_index)
	if candidates.is_empty():
		return ""
	var chosen: int = candidates[_rng.randi_range(0, candidates.size() - 1)]
	var item_id: String = str(EquipmentManager.slots.get(chosen, ""))
	EquipmentManager.unequip(chosen)
	return item_id

func salvage_status(dungeon_id: String) -> Dictionary:
	var definition: Dictionary = DataLoader.get_dungeon(dungeon_id).get("salvage", {})
	if definition.is_empty():
		return {}
	var saved: Dictionary = dungeon_salvage.get(dungeon_id, {})
	var rewards: Array = definition.get("rewards", [])
	var target: String = str(saved.get("target", ""))
	var required: int = maxi(1, int(definition.get("pieces_required", 1)))
	return {"target": target if target in rewards else "", "required": required,
		"pieces": clampi(int(saved.get("pieces", 0)), 0, required), "rewards": rewards}

func select_salvage_reward(dungeon_id: String, item_id: String) -> bool:
	var status: Dictionary = salvage_status(dungeon_id)
	if status.is_empty() or item_id not in status.rewards or DataLoader.get_item(item_id).is_empty():
		return false
	dungeon_salvage[dungeon_id] = {"target": item_id, "pieces": int(status.pieces)}
	return true

func claim_salvage_reward(dungeon_id: String) -> bool:
	var status: Dictionary = salvage_status(dungeon_id)
	if status.is_empty() or str(status.target).is_empty() or int(status.pieces) < int(status.required):
		return false
	dungeon_salvage[dungeon_id]["pieces"] = 0
	BankManager.add_item_guaranteed(str(status.target), 1)
	return true

func _record_salvage_clear(dungeon_id: String) -> void:
	var status: Dictionary = salvage_status(dungeon_id)
	if status.is_empty() or str(status.target).is_empty() or int(status.pieces) >= int(status.required):
		return
	dungeon_salvage[dungeon_id]["pieces"] = int(status.pieces) + 1

func _complete_combat() -> void:
	var floor: int = endless_floor()
	if floor > 0:
		var did: String = str(context.id)
		var dungeon: Dictionary = DataLoader.get_dungeon(did)
		if floor == 1:
			PlayerData.discover_dungeon(did)
			ProgressTracker.record_dungeon_clear(did)
		PlayerData.bump_stat("endless_floors", did, 1)
		PlayerData.stats["endless_best"][did] = maxf(PlayerData.get_stat("endless_best", did), float(floor))
		_grant_reward(dungeon.get("floor_reward", {}), DungeonModifierManager.reward_multiplier())
		if floor % 10 == 0:
			for _bonus in range(5): _grant_reward(dungeon.get("floor_reward", {}), DungeonModifierManager.reward_multiplier())
		context["floor"] = mini(1000000, floor + 1)
		context["index"] = 0
		_spawn_current()
		# Save-on-clear observes the committed next floor, preventing a replay of floor 1.
		if floor == 1: _sig_dungeon_completed(did)
		if not SimulationMode.is_silent(): EventBus.notify("%s · floor %d (best %d)" % [dungeon.name, floor + 1, int(PlayerData.get_stat("endless_best", did))], "success")
		return
	if str(context.get("type", "")) == "dungeon":
		var dungeon_id: String = str(context.get("id", ""))
		var d: Dictionary = DataLoader.get_dungeon(dungeon_id)
		var first_clear: bool = not (PlayerData.completion_log.get("dungeons", {}) as Dictionary).has(dungeon_id)
		var prior_mastery: int = PlayerData.dungeon_mastery_clears(dungeon_id) if PlayerData.dungeon_mastery_eligible(dungeon_id) else -1
		PlayerData.discover_dungeon(dungeon_id)
		ProgressTracker.record_dungeon_clear(dungeon_id)
		# Legacy saves may know a first clear without a counter; count this new clear in addition.
		if prior_mastery >= 0:
			PlayerData.stats["dungeons_cleared"][dungeon_id] = maxi(int(PlayerData.get_stat("dungeons_cleared", dungeon_id)), prior_mastery + 1)
			var mastery_reward: Dictionary = PlayerData.dungeon_mastery_repeat_reward(dungeon_id)
			for item_id in mastery_reward:
				var quantity: int = int(mastery_reward[item_id])
				_grant_run_item(str(item_id), quantity)
				SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, str(item_id), float(quantity))
		SimulationMode.bump(SimulationMode.BUCKET_DUNGEONS, dungeon_id, 1.0)
		_grant_reward(d.get("completion_reward", {}), DungeonModifierManager.reward_multiplier())
		if not bool(context.get("endless", false)) and _monster_sequence() == d.get("monsters", []):
			_record_salvage_clear(dungeon_id)
		if first_clear:
			_grant_reward(d.get("rewards_first_clear", {}))
		# A direct call, not the EventBus signal: _sig_dungeon_completed is muted during a silent
		# offline simulation, and an offline expedition clear must still grant its pet.
		PetManager.on_dungeon_cleared(dungeon_id)
		SlayerManager.on_dungeon_cleared(dungeon_id)
		# Clear-triggered saves for these encounters must capture the finished fight.
		if bool(d.get("stronghold", false)) or context.has("queue_order_id") or d.has("salvage") or dungeon_id == Goals.FIRST_DUNGEON:
			stop_combat("complete")
		_sig_dungeon_completed(dungeon_id)
		if not SimulationMode.is_silent():
			EventBus.notify(("Stronghold conquered: %s" if bool(d.get("stronghold", false)) else "Expedition complete: %s") % d.get("name", dungeon_id), "success")
	stop_combat("complete")

## Grant a {gp, items:{id:qty}} reward bundle. Rewards use the guaranteed path.
func _grant_reward(reward: Dictionary, reward_multiplier: float = 1.0) -> void:
	if reward.is_empty():
		return
	if reward.has("gp"):
		PlayerData.add_gp(float(reward["gp"]) * reward_multiplier)
	for item_id in (reward.get("items", {}) as Dictionary).keys():
		_grant_run_item(str(item_id), int(reward["items"][item_id]))

func _is_player_stunned() -> bool:
	for e in player_effects:
		if e.blocks_attack():
			return true
	return false

# =========================================================================
#  Status effects
# =========================================================================

func _tick_player_effects(delta: float) -> void:
	_tick_effects(player_effects, delta, true)

func _tick_monster_effects(delta: float) -> void:
	_tick_effects(monster_effects, delta, false)

func _tick_effects(list: Array, delta: float, is_player: bool) -> void:
	var keep: Array = []
	for e in list:
		var dmg: float = e.tick(delta)
		if dmg > 0.0:
			if is_player:
				player_hp -= dmg
				_record_damage_taken(dmg)
			else:
				_record_damage(int(dmg), "status")
				monster_hp -= int(dmg)
		if not e.is_expired():
			keep.append(e)
		else:
			_sig_status("player" if is_player else "monster", e.id, false)
	list.clear()
	list.append_array(keep)
	if is_player and player_hp <= 0.0:
		_player_death("a lingering affliction")
	if not is_player and monster_hp <= 0 and state == State.FIGHTING:
		monster_hp = 0
		_on_monster_death()
	elif not is_player and state == State.FIGHTING:
		_fire_due_phases()   # DoT damage crosses boss thresholds too

## Total player resistance (percent) to a status family: worn gear plus prayer/potion modifiers,
## capped at MonsterMechanics.RESISTANCE_CAP.
func player_status_resistance(family: String) -> float:
	if family == "":
		return 0.0
	# Explicit constants (not a formatted key) so the bonus-key reader audit can see them.
	var modifier_keys: Dictionary = {
		"poison": ModifierKeys.POISON_RESISTANCE_PERCENT,
		"burn": ModifierKeys.BURN_RESISTANCE_PERCENT,
		"stun": ModifierKeys.STUN_RESISTANCE_PERCENT,
	}
	var total: float = EquipmentManager.get_status_resistance(family) \
		+ ModifierManager.get_modifier(str(modifier_keys[family]))
	return minf(total, MonsterMechanics.RESISTANCE_CAP)

func apply_status(target: String, effect_id: String, duration: float, damage_per_tick: float = 0.0) -> void:
	if target == "player":
		var family: String = MonsterMechanics.status_family(effect_id)
		if family != "":
			var resistance: float = player_status_resistance(family)
			if resistance > 0.0:
				duration = MonsterMechanics.resisted_duration(effect_id, duration, resistance, _rng.randf())
				if duration <= 0.0:
					return
	var e: StatusEffect = StatusEffect.create(effect_id, duration, damage_per_tick)
	if target == "player":
		player_effects.append(e)
	else:
		var m: Dictionary = DataLoader.get_monster(current_monster_id)
		if bool(m.get("is_immune_to_effects", false)):
			return
		if e.blocks_attack() and not bool(m.get("can_be_stunned", true)):
			return
		monster_effects.append(e)
	_sig_status(target, effect_id, true)

# =========================================================================
#  Auto Eat
# =========================================================================

func _auto_eat() -> void:
	var tier: int = int(PlayerData.settings.get("auto_eat_tier", 0))
	if _in_raid():
		tier = maxi(tier, 2)   # Auto Eat Tier II is always active in the raid
	if tier <= 0 or not AUTO_EAT.has(tier):
		return
	var cfg: Dictionary = AUTO_EAT[tier]
	var maxhp: float = _compute_max_hp()
	var pct: float = player_hp / maxf(maxhp, 1.0) * 100.0
	var threshold: float = _food_threshold_percent(float(cfg["threshold"]))
	threshold += ModifierManager.get_modifier(ModifierKeys.AUTO_EAT_THRESHOLD_PERCENT)
	if pct > threshold:
		return
	var eff: float = float(cfg["efficiency"]) + ModifierManager.get_modifier(ModifierKeys.AUTO_EAT_EFFICIENCY_PERCENT)
	consume_food(find_food(), eff, "Auto-eat")

## Eat one food from the bank and heal. The single place food becomes health: auto-eat, the manual
## button and the offline simulator all route through here, so they cannot disagree about what a
## food is worth. Returns the food eaten, or "" if nothing was usable.
## `efficiency` is a percent (100 = the food's full heal_amount), so a bought auto-eat tier's
## penalty applies to automatic eating but never to a deliberate one.
func consume_food(food_id: String, efficiency: float = 100.0, source: String = "Ate") -> String:
	if food_id == "" or DataLoader.get_item(food_id).get("item_type", "") != "food":
		return ""
	var heal: float = float(DataLoader.get_item(food_id).get("heal_amount", 0))
	if heal <= 0.0:
		return ""
	heal *= (efficiency / 100.0) * (1.0 + ModifierManager.get_modifier(ModifierKeys.FOOD_HEALING_PERCENT) / 100.0)
	heal *= maxf(0.0, 1.0 + DungeonModifierManager.modifier("healing_percent") / 100.0)
	if heal <= 0.0 or not BankManager.remove_item(food_id, 1):
		return ""
	_restore_hp(heal, "food")
	if state != State.IDLE:
		_tally_run("food", 1)
	if not SimulationMode.is_silent():
		EventBus.notification.emit("%s: %s (+%d HP)" % [source,
			str(DataLoader.get_item(food_id).get("name", food_id)), int(heal)], "info")
	return food_id

## Eat the food that best covers the missing health. This is what the manual button calls.
func eat_best_food() -> String:
	return consume_food(find_food(), 100.0, "Ate")

## Deterministic food choice: the smallest food that still fills the missing health, so a
## long fight does not burn the player's best supplies first. Public so the Eat button can label
## itself with the food it will actually pick.
func available_food() -> int:
	var slotted: Array = EquipmentManager.food_slots.filter(func(id): return id != "")
	var total: int = 0
	var candidates: Array = BankManager.items.keys() if slotted.is_empty() else slotted
	for item_id in candidates:
		var item: Dictionary = DataLoader.get_item(str(item_id))
		if item.get("item_type", "") == "food" and float(item.get("heal_amount", 0)) > 0.0:
			total += maxi(0, int(BankManager.items.get(item_id, 0)))
	return total

func find_food() -> String:
	var best: String = ""
	var best_heal: int = -1
	var maxhp: float = _compute_max_hp()
	var missing: float = maxf(1.0, maxhp - player_hp)
	# Foods assigned to a slot are the ones the player chose to burn; with none assigned, any food goes.
	var slotted: Array = EquipmentManager.food_slots.filter(func(id): return id != "")
	for item_id in BankManager.items.keys():
		if DataLoader.get_item(item_id).get("item_type", "") != "food":
			continue
		if int(BankManager.items[item_id]) <= 0:
			continue
		if not slotted.is_empty() and not slotted.has(item_id):
			continue
		var heal: int = int(DataLoader.get_item(item_id).get("heal_amount", 0))
		if heal <= 0:
			continue
		# Prefer the cheapest food that covers the missing health; otherwise keep the biggest.
		var covers: bool = float(heal) >= missing
		if best == "":
			best = item_id
			best_heal = heal
			continue
		var best_covers: bool = float(best_heal) >= missing
		if covers and not best_covers:
			best = item_id
			best_heal = heal
		elif covers == best_covers and ((heal < best_heal) if covers else (heal > best_heal)):
			best = item_id
			best_heal = heal
	return best

# =========================================================================
#  Offline / bounded simulation
# =========================================================================

## Advance combat by `elapsed` seconds using the same tick path, in bounded 1-second steps.
## Caller must set SimulationMode.begin() first.
## Returns {seconds_processed, steps, stopped, reason}.
func simulate_elapsed(elapsed: float) -> Dictionary:
	var out: Dictionary = {"seconds_processed": 0.0, "steps": 0, "stopped": false, "reason": ""}
	if elapsed <= 0.0 or state == State.IDLE:
		return out
	var remaining: float = elapsed
	var guard: int = 0
	while remaining > 1e-6 and guard < MAX_OFFLINE_STEPS:
		guard += 1
		var step: float = minf(remaining, OFFLINE_STEP)
		var deaths_before: int = deaths_this_session
		tick(step)
		remaining -= step
		out["seconds_processed"] = elapsed - remaining
		if state == State.IDLE:
			out["stopped"] = true
			# A defeat also ends in IDLE (stop_combat), so tell the two apart by the death count.
			out["reason"] = "defeated" if deaths_this_session > deaths_before else "fight ended"
			break
		if state == State.DEAD:
			out["stopped"] = true
			out["reason"] = "defeated"
			break
	out["steps"] = guard
	if guard >= MAX_OFFLINE_STEPS:
		out["stopped"] = true
		out["reason"] = "offline combat step budget reached"
	return out

# =========================================================================
#  Persistence
# =========================================================================

func serialize() -> Dictionary:
	return {
		"state": state, "context": context, "monster_id": current_monster_id,
		"dungeon_salvage": dungeon_salvage.duplicate(true),
		"last_defeat": last_defeat.duplicate(true), "phase_snapshot": _phase_snapshot.duplicate(),
		"monster_hp": monster_hp, "player_hp": player_hp, "attack_style": attack_style,
		"melee_style": melee_style, "respawn_timer": respawn_timer,
		"player_attack_timer": player_attack_timer, "monster_attack_timer": monster_attack_timer,
		"monster_max_hp": monster_max_hp, "phases_fired": monster_phases_fired,
		"player_effects": player_effects.map(func(effect): return effect.serialize()),
		"monster_effects": monster_effects.map(func(effect): return effect.serialize()),
	}

func deserialize(d: Dictionary) -> void:
	# Cooldowns and the last fired id are attack counters, not saved state: the live attack timer
	# is dropped the same way, and a reload must not hand out a free trigger. The loadout is
	# re-derived through set_loadout, so a loadout a hand-edited or older save no longer qualifies
	# for is dropped rather than trusted. The strategy PRESET is restored for the same reason, but
	# without re-slotting: the loadout the player actually chose is PlayerData.ability_loadout, and
	# a preset only slots abilities when the player adopts it. This is also what a new game runs
	# through (GameManager.start_new_game -> deserialize({})), so starting over returns the live
	# record to the default instead of leaving last fight's preset in force.
	_ability_cooldowns.clear()
	_last_ability_fired = ""
	_ability_interval_percent = 0.0
	active_strategy = _strategy_record(PlayerData.combat_strategy_active)
	set_loadout(PlayerData.ability_loadout)
	state = int(d.get("state", State.IDLE))
	context = d.get("context", {})
	dungeon_salvage = {}
	var saved_salvage: Variant = d.get("dungeon_salvage", {})
	if saved_salvage is Dictionary:
		for dungeon_id in saved_salvage:
			if saved_salvage[dungeon_id] is Dictionary and DataLoader.get_dungeon(str(dungeon_id)).has("salvage"):
				dungeon_salvage[dungeon_id] = saved_salvage[dungeon_id].duplicate()
	var saved_defeat: Variant = d.get("last_defeat", {})
	last_defeat = saved_defeat.duplicate(true) if saved_defeat is Dictionary else {}
	last_defeat_reason = str(last_defeat.get("killer", ""))
	var saved_phase: Variant = d.get("phase_snapshot", {})
	_phase_snapshot = saved_phase.duplicate() if saved_phase is Dictionary and state != State.IDLE else {}
	current_monster_id = str(d.get("monster_id", ""))
	monster_hp = int(d.get("monster_hp", 0))
	player_hp = float(d.get("player_hp", _compute_max_hp()))
	attack_style = str(d.get("attack_style", "melee"))
	melee_style = str(d.get("melee_style", "stab"))
	respawn_timer = maxf(0.0, float(d.get("respawn_timer", 0.0)))
	player_max_hp = _compute_max_hp()
	player_attack_timer = maxf(0.0, float(d.get("player_attack_timer", 0)))
	monster_attack_timer = maxf(0.0, float(d.get("monster_attack_timer", 0)))
	if not is_finite(player_attack_timer): player_attack_timer = 0
	if not is_finite(monster_attack_timer): monster_attack_timer = 0
	player_effects.clear()
	monster_effects.clear()
	for key in ["player_effects", "monster_effects"]:
		var values: Variant = d.get(key, [])
		if values is Array:
			for value in values.slice(0, 64):
				var effect: StatusEffect = StatusEffect.from_save(value)
				if effect != null:
					if key == "player_effects": player_effects.append(effect)
					else: monster_effects.append(effect)
	# A fight that cannot be reconstructed (content changed, or the save is older than the
	# region) is dropped cleanly rather than resumed against a missing monster.
	monster_phases_fired = 0
	if not DataLoader.get_monster(current_monster_id).is_empty():
		monster_max_hp = maxi(1, int(d.get("monster_max_hp", DataLoader.get_monster(current_monster_id).get("hitpoints", monster_hp))))
		var phase_count: int = (DataLoader.get_monster(current_monster_id).get("phases", []) as Array).size()
		monster_phases_fired = clampi(int(d.get("phases_fired", 0)), 0, phase_count)
	elif state != State.IDLE:
		push_warning("CombatManager: dropping unreconstructable fight in '%s'" % str(context.get("id", "")))
		state = State.IDLE
		context = {}
		current_monster_id = ""
	if state == State.DEAD:
		state = State.IDLE
		player_hp = maxf(1.0, _compute_max_hp())
	if player_hp <= 0.0:
		player_hp = _compute_max_hp()
	if state == State.IDLE:
		_run.clear()
		run_revision += 1
	else:
		_begin_run()
	EventBus.activity_changed.emit()

# =========================================================================
#  Abilities
# =========================================================================
## Slottable combat abilities, from data/abilities.json. Two rules make the feature safe to replay
## offline, and both are load-bearing rather than stylistic:
##   * the loadout order IS the roll order, and AT MOST ONE ability fires per player attack — the
##     first entry that is off cooldown and wins its trigger roll takes the swing, and no entry
##     after it is ever rolled;
##   * a rolled-but-missed entry and a blocked entry cost different amounts of randomness (1 and 0
##     draws), which is why both cases are pinned by the suite.
## The costs are fixed and the order is fixed, so simulate_elapsed() replaying these same ticks
## from the same seeded _rng lands on the same numbers the live fight did.

## Slot cap: one slot, plus one per 25 Defence, never more than four. data/skills.json's Defence
## skill id is "defence".
const ABILITY_SLOT_MAX: int = 4

var active_loadout: Array[String] = []      ## ability ids, in roll order
var _ability_cooldowns: Dictionary = {}    ## ability_id -> player attacks still to wait
var _ability_interval_percent: float = 0.0 ## a per-tick speedup, spent by the next tick
var _last_ability_fired: String = ""       ## "" when no ability fired on the last attack

func ability_slot_cap() -> int:
	return mini(ABILITY_SLOT_MAX, 1 + int(PlayerData.get_level("defence") / 25))

## Slots `ids`, dropping unknown ids, duplicates, abilities whose req_levels the player has not
## reached, and anything past the slot cap — in that order, so the survivors are the first entries
## the player offered. That order is the roll order, which is why it is preserved rather than
## sorted. Persists through PlayerData, the same path as every other player choice.
func set_loadout(ids: Array) -> void:
	var kept: Array[String] = []
	for entry in ids:
		if kept.size() >= ability_slot_cap():
			break
		var ability_id: String = str(entry)
		if kept.has(ability_id):
			continue
		var ab: Dictionary = DataLoader.get_ability(ability_id)
		if ab.is_empty() or not _ability_unlocked(ab):
			continue
		kept.append(ability_id)
	active_loadout = kept
	var stale: Array[String] = []
	for ability_id in _ability_cooldowns.keys():
		if not active_loadout.has(str(ability_id)):
			stale.append(str(ability_id))
	for ability_id in stale:
		_ability_cooldowns.erase(ability_id)
	_last_ability_fired = ""
	PlayerData.ability_loadout.clear()
	PlayerData.ability_loadout.append_array(active_loadout)

func _ability_unlocked(ab: Dictionary) -> bool:
	var reqs: Dictionary = ab.get("req_levels", {})
	for skill_id in reqs.keys():
		if PlayerData.get_level(str(skill_id)) < int(reqs[skill_id]):
			return false
	return true

## Cooldowns count PLAYER ATTACKS and are spent at the top of _player_attack(), before any roll:
## a fixed cost in a fixed place is what keeps the stream reproducible.
func _decrement_ability_cooldowns() -> void:
	for ability_id in _ability_cooldowns.keys():
		_ability_cooldowns[ability_id] = maxi(0, int(_ability_cooldowns[ability_id]) - 1)

## The ability step of one player attack: which ability, if any, has this swing. It only selects —
## every effect is applied by _player_attack() at the point the number it scales exists. Named
## `_roll_abilities`, not `_roll_abilities_for_test`: this IS the production path that
## _player_attack() calls, and the test suite drives it directly only because doing so needs no
## fight.
##
## RNG CONSUMPTION ORDER inside one player attack. Task 5's simulator mirror must draw in exactly
## this sequence; a stream that differs between the live and offline paths desynchronises offline
## gains without any error being raised.
##   1. to-hit roll                                    (_player_attack, before this is called)
##   2. one trigger roll per loadout entry IN LOADOUT ORDER, stopping at the first entry that is
##      off cooldown and whose roll lands. A blocked entry is skipped WITHOUT a draw; an entry
##      after the winner is never rolled at all.
##   3. when the winner carried apply_status, ONE status-chance roll from _apply_special_status,
##      fixed at 100% for an ability and so never blocking (the trigger roll is the chance)
##   4. the damage roll and the crit roll              (both inside CombatFormulas.roll_damage)
##   5. the weapon special-attack roll, then that special's own status-chance roll
## Steps 1, 4 and 5 are exactly where they were before abilities existed.
func _roll_abilities() -> void:
	_last_ability_fired = ""
	for ability_id in active_loadout:
		if int(_ability_cooldowns.get(ability_id, 0)) > 0:
			continue
		var ab: Dictionary = DataLoader.get_ability(ability_id)
		if ab.is_empty():
			continue
		if _rng.randf() * 100.0 > float(ab.get("trigger_chance", 0.0)):
			continue
		_ability_cooldowns[ability_id] = int(ab.get("cooldown_attacks", 0))
		_last_ability_fired = ability_id
		_sig_ability_triggered(ability_id)
		return

## apply_status names an id in StatusEffect.TABLE, and the record's sibling status_duration is how
## long it lasts (ContentValidator enforces that pairing, so neither can be missing here). It reuses
## the existing special-attack status path, whose extra status_chance roll is fixed at 100% for an
## ability: the trigger roll above is the chance. The sibling status_damage_per_tick is passed
## through the same key special_attacks.json uses and is a NUMBER, not a percent; without it
## StatusEffect.tick returns 0.0 and the status marks the target and expires having done nothing, so
## every apply_status ability ships one. The defaults are only a guard against a malformed record.
func _apply_ability_status(ab: Dictionary) -> void:
	var status_id: String = str((ab.get("effect", {}) as Dictionary).get("apply_status", ""))
	if status_id == "":
		return
	_apply_special_status({
		"applies_status": status_id,
		"status_chance": 100.0,
		"status_duration": float(ab.get("status_duration", 0.0)),
		"status_damage_per_tick": float(ab.get("status_damage_per_tick", 0.0)),
	}, "monster")

## Heals without ever overhealing: a fraction of a big hit on a wounded character would otherwise
## print a nonsense HP total, so the clamp is the same _compute_max_hp() the auto-eat and
## life-steal paths use.
func _apply_ability_heal(amount: float) -> void:
	if amount <= 0.0:
		return
	_restore_hp(amount)

# =========================================================================
#  Strategies
# =========================================================================
## A strategy preset is a preparation choice, not a new mechanic: {name, ability_loadout,
## food_threshold, special_bias, protection_prayer_auto}. TWO RULES make it safe to replay offline
## and are load-bearing rather than stylistic:
##   * every field is a THRESHOLD or a pointer at existing machinery — food_threshold replaces the
##     auto-eat HP threshold, special_bias scales the weapon special's proc chance, and the rest
##     name things that already exist. Nothing here adds a roll, so the seven-step draw order
##     _roll_abilities() documents is unchanged and Task 5's simulator mirror can reproduce it;
##   * set_strategy() validates before it adopts, so an invalid record can never reach the combat
##     path — the previous preset stays live and the rejection is reported.
##
## Two thresholds are deliberately left exactly as they were, and both are pinned by the suite:
##   * food_threshold 0.0 means "use the auto-eat tier default", so a player who never touches a
##     preset eats at precisely the tier's threshold, modifier included;
##   * special_bias "normal" is the identity, so the weapon special's own trigger chance is
##     compared against the same number it always was.

## Adopt a strategy preset. Validated first, so a bad record is refused rather than stored, and
## the ability ids go through the same set_loadout door the ability UI uses — a preset can never
## slot an ability the player has not unlocked or that exceeds the slot cap.
func set_strategy(s: Dictionary) -> void:
	var errs: Array = ContentValidator.check_strategy_record(s)
	if not errs.is_empty():
		push_warning("CombatManager: strategy refused (%s)" % str((errs[0] as Dictionary)["message"]))
		return
	active_strategy = s.duplicate(true)
	PlayerData.combat_strategy_active = str(active_strategy.get("name", ""))
	_remember_strategy(active_strategy)
	set_loadout(active_strategy.get("ability_loadout", []) as Array)
	_sig_strategy_changed(str(active_strategy.get("name", "")))

## The preset bound to `area_id`, or the live strategy when the area has none, as a COPY. A
## binding whose name no longer resolves falls back to the live strategy as well, so a stale save
## degrades to what the player last chose rather than to nothing. The copy is the point: without it
## a caller editing the record in place would reach past set_strategy — and past the content
## validator behind it — and mutate the live combat record. Reading is unaffected; adoption still
## goes through set_strategy.
func strategy_for(area_id: String) -> Dictionary:
	var bound: String = str(PlayerData.combat_strategies_by_area.get(area_id, ""))
	if bound == "":
		return active_strategy.duplicate(true)
	for rec in PlayerData.combat_strategies:
		if str((rec as Dictionary).get("name", "")) == bound:
			return (rec as Dictionary).duplicate(true)
	return active_strategy.duplicate(true)

## Bind a preset to a combat area, so entering it adopts that preset without the player re-picking
## it every fight. An empty name unbinds. A name no stored preset answers to is refused rather than
## stored, because this map resolves to a record and a dangling name would look bound and do
## nothing.
func assign_strategy_to_area(area_id: String, strategy_name: String) -> void:
	if area_id == "":
		return
	if strategy_name == "":
		PlayerData.combat_strategies_by_area.erase(area_id)
		return
	if _strategy_record_or_empty(strategy_name).is_empty():
		push_warning("CombatManager: no strategy named '%s' to assign to '%s'" % [strategy_name, area_id])
		return
	PlayerData.combat_strategies_by_area[area_id] = strategy_name

## Presets are name-keyed — that is what combat_strategies_by_area points at — so re-adopting a
## name replaces that record instead of growing a second one.
func _remember_strategy(record: Dictionary) -> void:
	var strategy_name: String = str(record.get("name", ""))
	for i in range(PlayerData.combat_strategies.size()):
		if str((PlayerData.combat_strategies[i] as Dictionary).get("name", "")) == strategy_name:
			PlayerData.combat_strategies[i] = record.duplicate(true)
			return
	PlayerData.combat_strategies.append(record.duplicate(true))

## Resolves a preset name to a stored record, or the default when nothing matches. Used for the
## live record (a new game, a reload, an empty choice), never for a name the player just named.
func _strategy_record(strategy_name: String) -> Dictionary:
	var found: Dictionary = _strategy_record_or_empty(strategy_name)
	return found if not found.is_empty() else PlayerData.DEFAULT_COMBAT_STRATEGY.duplicate(true)

func _strategy_record_or_empty(strategy_name: String) -> Dictionary:
	for rec in PlayerData.combat_strategies:
		if str((rec as Dictionary).get("name", "")) == strategy_name:
			return rec
	return {}

## The strategy's lever on the WEAPON special attack: a multiplier on the record's own trigger
## chance, never a second roll. eager doubles up to the 100% ceiling, hold is a hard zero, normal is
## the identity. Monster specials are the monster's own choice and are not touched. Task 5's
## simulator mirror computes this same number from the same two arguments.
func _biased_special_chance(base: float, bias: String) -> float:
	match bias:
		"eager":
			return minf(base * 2.0, 100.0)
		"hold":
			return 0.0
		_:
			return clampf(base, 0.0, 100.0)

## The strategy's food threshold as a percent of max HP, or `tier_threshold` untouched when the
## preset does not set one. A fraction of 0.0 means "defer to the auto-eat tier", which is what
## keeps an unedited preset identical to a build with no strategies. No RNG: this only moves the
## number the existing HP comparison is made against.
func _food_threshold_percent(tier_threshold: float) -> float:
	var override: float = float(active_strategy.get("food_threshold", 0.0))
	if override > 0.0:
		return override * 100.0
	return tier_threshold

## Entering a combat area adopts the preset bound to it, so a player picks a strategy once per
## region rather than once per fight. The live record is only replaced when the region names a
## different preset, so an unbound region never re-slots the loadout the player is using.
func _apply_area_strategy(area_id: String) -> void:
	var preset: Dictionary = strategy_for(area_id)
	if str(preset.get("name", "")) != str(active_strategy.get("name", "")):
		set_strategy(preset)

## protection_prayer_auto turns the strategy's protection prayer on through the ordinary
## PrayerManager door, so the prayer's level requirement and the two-active-prayer limit both
## still decide: a preset can ask for the prayer and never force it past a rule the player is held
## to. Eligibility is asked BEFORE the toggle, because toggle refuses an ineligible prayer by
## notifying the player, and a prayer the player never asked for by hand must not pop "Prayer level
## too low" on every single fight — the brief's "if its requirements are met" is a silent no-op when
## they are not. The rules themselves are PrayerManager's, asked once there. Left active afterwards,
## the same as a prayer the player switched on by hand.
func _activate_strategy_prayer() -> void:
	var prayer_id: String = str(active_strategy.get("protection_prayer_auto", ""))
	if prayer_id == "" or PrayerManager.is_active(prayer_id):
		return
	if PrayerManager.blocked_reason(prayer_id) != "":
		return
	PrayerManager.toggle(prayer_id)
