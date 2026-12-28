extends Node
## SkillManager — the generic skill-action framework. EVERY non-combat skill plugs in here
## through data alone: no skill-specific code paths. One action runs at a time (the game's
## single "main activity slot"), matching the intended loop:
##   [select action] -> [timer] -> [success roll] -> [grant XP/mastery/items] -> [auto-repeat].
##
## Correctness contract (this is the part the overhaul hardened):
##  1. Requirements are re-validated on EVERY completion, not only when the action starts.
##     An activity whose inputs run out stops with an explained reason instead of producing
##     free output. This was a live economy exploit before the overhaul.
##  2. Inputs are verified before outputs are produced, and consumption can never remove
##     more than the recipe requires.
##  3. Output is refused (and the activity stops, explained) when storage cannot accept a
##     brand new stack, so nothing is silently created and destroyed in the same tick.
##  4. `repeat_target` gives "craft one / craft N / repeat until stopped" without a second
##     parallel worker: a queue here still occupies the one activity slot.
##  5. tick() is the single authoritative advance step. Online play calls it from _process;
##     offline catch-up calls it in bounded slices through simulate_elapsed(). Identical
##     maths, stop conditions and consumption rules in both.

enum StopReason {
	NONE,                ## still running
	PLAYER,              ## the player pressed stop
	MISSING_MATERIALS,   ## inputs ran out
	STORAGE_FULL,        ## no room for a new stack of the output
	LEVEL_LOST,          ## a game mode lowered the level cap below the requirement
	TOOL_LOST,           ## a required tool/upgrade is no longer owned
	TARGET_REACHED,      ## repeat_target completed
	CHARACTER_DIED,      ## combat defeat ended the session
	OFFLINE_LIMIT,       ## the bounded offline simulation ran out of budget
}

const BrewStages = preload("res://scripts/core/BrewStages.gd")
const RuneWards = preload("res://scripts/core/RuneWards.gd")
const CraftQualityScript = preload("res://scripts/core/CraftingQuality.gd")

const SIM_SLICE: float = 60.0
const MAX_SIM_ACTIONS: int = 200_000
const DEFAULT_INTERVAL: float = 3.0

var active_skill: String = ""
var active_action_id: String = ""
var running: bool = false
## EventDirector sets this while an event card waits for the player: the loop freezes in place
## (no progress, no timers, no completions) and resumes the instant the card resolves — through a
## button OR through EventDirector's watchdog, so a paused loop always has a deadline on it.
## start_action/stop_action clear it, so a pause can never leak into the next session.
var paused: bool = false
var progress: float = 0.0          ## seconds elapsed on the current action
var current_interval: float = 0.25
var last_action_count: int = 0     ## completed actions this session (for stats)
var total_action_count: int = 0    ## completed actions since the action last started
var repeat_target: int = 0         ## 0 == repeat until stopped; >0 == stop at this count
var stop_reason: int = StopReason.NONE
var stop_detail: String = ""
var brew_hands_on: bool = false
var brew_step: int = 0
var _brew_stage_count: int = 0

# Mining / harvesting node state (nodes deplete and respawn).
var node_hp: int = 0
var node_max_hp: int = 0
var node_respawn_timer: float = 0.0
var node_richness: String = ""   ## vein richness tier id; "" when the skill has no vein_richness
var stun_timer: float = 0.0

# --- Momentum (activity plan Task 5): one global rule, per-skill persistence ---
## Consecutive successful attempts before the XP bonus stops growing.
const MOMENTUM_CAP_ACTIONS: int = 20
## Percent of bonus XP per streak step (20 steps * 0.5% = +10% at the cap).
const MOMENTUM_XP_PER_STEP: float = 0.5
## The ACTIVE skill's streak. Mirrored into PlayerData.momentum[skill_id] on every change and
## reloaded on session start, so the record lives in exactly one persisted place.
var momentum_streak: int = 0

var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()

## Pin the skill/event stream from tests. Task 4's offline-equivalence check needs two runs of
## the SAME seed through different drivers (tick loop vs simulate_elapsed), so the seed must be
## settable instead of only randomizable.
func seed_rng(seed_value: int) -> void:
	_rng.seed = seed_value

# =========================================================================
#  Control
# =========================================================================

## Full requirement check. Returns {ok, reason, detail} so the UI can always explain itself.
func check_action(skill_id: String, action_id: String) -> Dictionary:
	var data: Dictionary = DataLoader.get_action(skill_id, action_id)
	if skill_id in ["ranching", "dreamwalking", "caravaneering"]:
		return {"ok": false, "reason": "passive", "detail": "Use this skill’s system controls below; it progresses passively."}
	if skill_id == "enchanting":
		data = EnchantingManager.action_data(data)
	if skill_id == "inscription":
		var blocked: String = InscriptionManager.blocker(data)
		if blocked != "":
			return {"ok": false, "reason": "research", "detail": blocked}
	if skill_id == RuneWards.SKILL_ID:
		var ward_blocked: String = RuneWards.blocker(data)
		if ward_blocked != "":
			return {"ok": false, "reason": "ward", "detail": ward_blocked}
	if data.is_empty():
		return {"ok": false, "reason": "unknown_action", "detail": "Unknown action"}
	if PlayerData.get_level(skill_id) < int(data.get("level_required", 1)):
		return {"ok": false, "reason": "level",
			"detail": "Requires %s %d" % [DataLoader.get_skill(skill_id).get("name", skill_id), int(data.get("level_required", 1))]}
	var project_gate: String = project_blocker(data)
	if project_gate != "":
		return {"ok": false, "reason": "project", "detail": project_gate}
	var req_tool: String = str(data.get("required_tool", ""))
	if req_tool != "" and not PlayerData.shop_upgrades.has(req_tool):
		return {"ok": false, "reason": "tool",
			"detail": "Requires %s" % DataLoader.get_shop_upgrade(req_tool).get("name", req_tool)}
	for item_id in (data.get("required_items_equipped", []) as Array):
		if not EquipmentManager.is_equipped(str(item_id)):
			return {"ok": false, "reason": "equipped",
				"detail": "Requires %s equipped" % DataLoader.get_item(str(item_id)).get("name", item_id)}
	var inputs: Dictionary = data.get("input_items", {})
	for item_id in inputs.keys():
		var need: int = int(inputs[item_id])
		if BankManager.count_with_variants(str(item_id)) < need:
			return {"ok": false, "reason": "materials",
				"detail": "Needs %s ×%d (you have %d)" % [DataLoader.get_item(str(item_id)).get("name", item_id),
					need, BankManager.count_with_variants(str(item_id))]}
	var space: Dictionary = _check_output_space(data)
	if not bool(space["ok"]):
		return space
	if skill_id == "farming" and not FarmingManager.has_free_plot(FarmingManager.seed_id_for_action(action_id)):
		return {"ok": false, "reason": "no_space",
			"detail": "No free plot of the right kind — harvest or clear one first"}
	return {"ok": true, "reason": "", "detail": ""}

## Backwards-compatible boolean form.
func project_blocker(data: Dictionary) -> String:
	for skill_id in data.get("requires_skills", {}):
		if PlayerData.get_level(str(skill_id)) < int(data.requires_skills[skill_id]):
			return "Requires %s %d" % [DataLoader.get_skill(str(skill_id)).get("name", skill_id), int(data.requires_skills[skill_id])]
	for bid in data.get("requires_building", {}):
		if TownshipManager.level_of(str(bid)) < int(data.requires_building[bid]):
			return "Complete %s" % DataLoader.township_buildings.get(bid, {}).get("name", bid)
	return ""

func can_perform(skill_id: String, action_id: String) -> bool:
	return bool(check_action(skill_id, action_id)["ok"])

func start_action(skill_id: String, action_id: String, target_quantity: int = 0, hands_on: bool = false) -> bool:
	if skill_id != "enchanting" or str(EnchantingManager.pending.get("action", "")) != action_id:
		EnchantingManager.pending = {}
	var check: Dictionary = check_action(skill_id, action_id)
	if not bool(check["ok"]):
		EventBus.notify("Cannot start: %s" % str(check["detail"]), "warn")
		return false
	active_skill = skill_id
	active_action_id = action_id
	progress = 0.0
	running = true
	paused = false
	# Momentum is per-skill: resume this skill's streak (absent == 0) from the persisted record.
	momentum_streak = maxi(0, int(PlayerData.momentum.get(skill_id, 0)))
	stop_reason = StopReason.NONE
	stop_detail = ""
	repeat_target = maxi(0, target_quantity)
	total_action_count = 0
	current_interval = _compute_interval()
	var data: Dictionary = DataLoader.get_action(skill_id, action_id)
	_set_brewing(hands_on and skill_id == BrewStages.SKILL, data)
	_roll_richness()
	node_respawn_timer = 0.0
	stun_timer = 0.0
	MasteryManager.update_item_mastery_source(skill_id, action_id)
	# Session hygiene for the event layer: works in silent mode too, where the action_started
	# signal below is deliberately suppressed. Resolves any card the previous session left and
	# drops a spawn offer that is not about this action.
	EventDirector.begin_session(skill_id, action_id)
	if not SimulationMode.is_silent():
		EventBus.action_started.emit(skill_id, action_id)
		EventBus.activity_changed.emit()
	return true

## Stop the current activity, recording why. Safe to call when nothing is running.
func stop_action(reason: int = StopReason.PLAYER, detail: String = "") -> void:
	var was_running: bool = running
	var prev_skill: String = active_skill
	var prev_action: String = active_action_id
	if prev_skill == "enchanting":
		EnchantingManager.pending = {}
	running = false
	paused = false
	active_skill = ""
	active_action_id = ""
	_set_brewing(false)
	progress = 0.0
	stun_timer = 0.0
	node_hp = 0
	node_max_hp = 0
	node_respawn_timer = 0.0
	node_richness = ""
	stop_reason = reason
	stop_detail = detail
	if was_running:
		ModifierManager.unregister("mastery_item:%s" % prev_skill)
		if not SimulationMode.is_silent():
			if detail != "":
				EventBus.notify(detail, "warn" if reason != StopReason.PLAYER else "info")
			EventBus.action_stopped.emit(prev_skill, prev_action)
			EventBus.activity_changed.emit()

func _set_brewing(hands_on: bool, action: Dictionary = {}) -> void:
	brew_hands_on = hands_on
	brew_step = 0
	_brew_stage_count = BrewStages.recipe(action).size() if hands_on else 0

func _brew_stage_end() -> float:
	return current_interval * float(brew_step + 1) / float(_brew_stage_count)

func brew_waiting() -> bool:
	return running and brew_hands_on and brew_step < _brew_stage_count and progress >= _brew_stage_end()

func confirm_brew_step() -> bool:
	if GameManager.is_paused or paused or not brew_waiting():
		return false
	brew_step += 1
	return true

func get_action_data() -> Dictionary:
	if active_skill == "":
		return {}
	var data: Dictionary = DataLoader.get_action(active_skill, active_action_id)
	return EnchantingManager.action_data(data) if active_skill == "enchanting" else data

## Human-readable description of why the activity stopped, for the activity strip.
func stop_reason_text() -> String:
	match stop_reason:
		StopReason.MISSING_MATERIALS: return stop_detail if stop_detail != "" else "Ran out of materials"
		StopReason.STORAGE_FULL: return stop_detail if stop_detail != "" else "Storage is full"
		StopReason.LEVEL_LOST: return "Your level cap dropped below this action"
		StopReason.TOOL_LOST: return "A required tool is no longer owned"
		StopReason.TARGET_REACHED: return "Target quantity reached"
		StopReason.CHARACTER_DIED: return "You were defeated"
		StopReason.OFFLINE_LIMIT: return "Offline simulation budget reached"
		StopReason.PLAYER: return "Stopped"
	return ""

# =========================================================================
#  Tick — online path
# =========================================================================

func _process(delta: float) -> void:
	if SimulationMode.is_silent():
		return   # offline catch-up drives tick() explicitly
	if GameManager.is_paused:
		return   # Pause must stop the activity, not just the playtime clock
	tick(delta)

func tick(delta: float, emit_progress: bool = true) -> void:
	if not running:
		# Leak guard: a stop that happened mid-decision (possibly inside a silent run, where the
		# action_stopped signal is suppressed) must not leave an unanswered card frozen behind.
		if not EventDirector.pending_card.is_empty():
			EventDirector.resolve(EventDirector.pending_card.duplicate(true), "TIMEOUT")
		return
	if paused:
		# An unanswered event card freezes the loop but NOT the game clock: the watchdog rides
		# this same delta, so EVERY driver gets one timeline — real frames, a test's synchronous
		# tick loop, and an offline slice all time a walk-away out after exactly
		# CARD_TIMEOUT_SECONDS and then hand the remainder of the delta back to the loop.
		# That is also why offline catch-up matches online action counts for the same seed: the
		# replay reproduces the pause instead of racing past it.
		var consumed: float = EventDirector.advance_timeout(delta)
		if paused:
			return
		delta -= consumed
		if delta <= 0.0:
			return
	# A stun or respawn pauses the action, but only for the part of delta it actually covers.
	# Anything left over must continue into progress, or a long offline slice silently loses it.
	if stun_timer > 0.0:
		var stunned: float = minf(stun_timer, delta)
		stun_timer = maxf(0.0, stun_timer - delta)
		delta -= stunned      # stunned (e.g. a failed pickpocket)
	if node_respawn_timer > 0.0:
		var respawning: float = minf(node_respawn_timer, delta)
		node_respawn_timer = maxf(0.0, node_respawn_timer - delta)
		if node_respawn_timer <= 0.0:
			_roll_richness()
		delta -= respawning
	if delta <= 0.0:
		return
	if brew_hands_on and brew_step < _brew_stage_count:
		var previous := progress
		progress = minf(progress + delta, _brew_stage_end())
		if emit_progress and progress != previous and not SimulationMode.is_silent():
			EventBus.action_tick.emit(active_skill, active_action_id, progress / current_interval)
		return
	progress += delta
	if emit_progress and not SimulationMode.is_silent():
		EventBus.action_tick.emit(active_skill, active_action_id, progress / maxf(current_interval, 0.001))
	while running and not paused and progress >= current_interval:
		progress -= current_interval
		if brew_hands_on:
			# A fresh batch requires its own timed stages and confirmations.
			progress = 0.0
		perform_action()
		brew_step = 0
		if not running:
			return
		current_interval = _compute_interval()
		if current_interval <= 0.0:
			# Defensive: a modifier must never produce a zero or negative interval.
			current_interval = 0.25
		if paused:
			# The action that just completed offered an event card: freeze here with the fresh
			# interval already set. EventDirector's watchdog guarantees the pause is bounded.
			return

func _compute_interval() -> float:
	var data: Dictionary = get_action_data()
	if data.is_empty():
		return 0.25
	var floor_s: float = float(data.get("interval_floor", 0.25))
	return ModifierManager.get_interval(active_skill, float(data.get("base_interval", DEFAULT_INTERVAL)), floor_s)

func _success_chance(data: Dictionary) -> float:
	return ActionEstimates._success_chance(active_skill, data)

# =========================================================================
#  Completion
# =========================================================================

## Complete one action. Returns {success, xp, items, stop}.
func perform_action() -> Dictionary:
	if brew_hands_on and brew_step < _brew_stage_count:
		return {"success": false, "stop": "brewing_step"}
	var data: Dictionary = get_action_data()
	if data.is_empty():
		stop_action(StopReason.PLAYER)
		return {}

	var project_gate: String = project_blocker(data)
	if project_gate != "":
		stop_action(StopReason.TOOL_LOST, project_gate)
		return {"success": false, "stop": "project"}
	# Requirement re-validation: the ONLY correct place for this check is here, because it
	# must hold for the 500th action as well as the first.
	if PlayerData.get_level(active_skill) < int(data.get("level_required", 1)):
		stop_action(StopReason.LEVEL_LOST)
		return {"success": false, "stop": "level_lost"}
	var req_tool: String = str(data.get("required_tool", ""))
	if req_tool != "" and not PlayerData.shop_upgrades.has(req_tool):
		stop_action(StopReason.TOOL_LOST)
		return {"success": false, "stop": "tool_lost"}
	var inputs: Dictionary = data.get("input_items", {})
	for item_id in inputs.keys():
		var need: int = int(inputs[item_id])
		if BankManager.count_with_variants(str(item_id)) < need:
			stop_action(StopReason.MISSING_MATERIALS,
				"Stopped: out of %s" % DataLoader.get_item(str(item_id)).get("name", item_id))
			return {"success": false, "stop": "missing_materials"}
	var space: Dictionary = _check_output_space(data)
	if not bool(space["ok"]):
		stop_action(StopReason.STORAGE_FULL, str(space["detail"]))
		return {"success": false, "stop": "storage_full"}
	if active_skill == "farming" and not FarmingManager.has_free_plot(FarmingManager.seed_id_for_action(active_action_id)):
		stop_action(StopReason.STORAGE_FULL, "No free plot of the right kind")
		return {"success": false, "stop": "no_space"}

	if active_skill == "inscription":
		var blocked: String = InscriptionManager.blocker(data)
		if blocked != "":
			stop_action(StopReason.TOOL_LOST, blocked)
			return {"success": false, "stop": "research"}

	# A ward that is fully charged (or would exceed the attunement limit) ends the loop before
	# any runes are spent, so an idle player never burns runes into a capped ward.
	if active_skill == RuneWards.SKILL_ID:
		var ward_blocked: String = RuneWards.blocker(data)
		if ward_blocked != "":
			stop_action(StopReason.TARGET_REACHED, ward_blocked)
			return {"success": false, "stop": "ward_full"}

	# 1) Success roll. Thieving uses stealth vs perception; others use success_chance.
	#    EventDirector claims one-shot card effects here — on a real attempt only, never on an
	#    early stop — and draws no RNG of its own, so the stream order below is unchanged.
	var event_mods: Dictionary = EventDirector.begin_action(active_skill, active_action_id)
	if not data.has("upgrade_from") and _rng.randf() > _success_chance(data) + float(event_mods["success_delta"]):
		var waste: Dictionary = _on_action_failure(data)
		if not SimulationMode.is_silent():
			EventBus.action_completed.emit(active_skill, active_action_id,
				{"success": false, "items": waste})
		if ActionQueueManager.needs_refill(active_skill, active_action_id, data, false):
			stop_action(StopReason.TARGET_REACHED)
		return {"success": false, "stop": "", "items": waste}

	# Momentum: this attempt SUCCEEDED — climb BEFORE granting, so the reward reflects the streak
	# it just extended (capped). The failure branch above wiped it through _on_action_failure.
	_apply_momentum(true)
	# 2) Consume inputs (with preservation chance), then produce outputs (with doubling).
	var produced: Dictionary
	if data.has("upgrade_from"):
		# Resolve before spending. Exactly one roll transfers, including its affix.
		var base := str(data.upgrade_from)
		var source := str(space.source)
		var result := str(space.result)
		var cost: Dictionary = data.input_items.duplicate()
		cost.erase(base)
		_consume_inputs({"input_items": cost}, true)
		BankManager.remove_item(source, 1)
		SimulationMode.bump(SimulationMode.BUCKET_ITEMS_CONSUMED, source, 1.0)
		BankManager.add_item_guaranteed(result, 1)
		ProgressTracker.record_item_crafted(result.get_slice("__", 0), 1)
		SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, result, 1.0)
		produced = {result: 1}
	else:
		_consume_inputs(data, bool(data.get("enchant_job", false)))
		produced = _produce_outputs(data)

	# 3) Grant skill XP (multipliers applied) and mastery XP.
	var xp: float = float(data.get("base_xp", 0.0)) * ModifierManager.get_skill_xp_multiplier(active_skill)
	if data.has("research_unlock"):
		xp *= 1.0 + ModifierManager.get_modifier("inscription_research_xp_percent") / 100.0
	xp *= float(richness_tier().get("xp_mult", 1.0))
	# Event bonuses — an active spawn on ITS target action plus the card claimed above, both as
	# percentage points. Empty pools make this a no-op multiplication by 1.0.
	xp *= 1.0 + float(event_mods["xp_percent"]) / 100.0
	# Momentum: +0.5% per streak step, hard-stopped at MOMENTUM_CAP_ACTIONS.
	xp *= momentum_xp_multiplier()
	if xp > 0.0:
		PlayerData.add_xp(active_skill, xp)
	var mastery_time: float = float(data.get("mastery_action_time", -1.0))
	if mastery_time < 0.0:
		mastery_time = current_interval
	var mastery_bonus: float = ModifierManager.get_mastery_xp_bonus(active_skill)
	MasteryManager.add_mastery_xp(active_skill, active_action_id, mastery_time, mastery_bonus)

	last_action_count += 1
	total_action_count += 1
	# Explicit (not signal-driven) so charges also tick during the silent offline catch-up.
	PotionManager.consume_charge(active_skill)
	ProgressTracker.record_action(active_skill, active_action_id)
	SimulationMode.bump(SimulationMode.BUCKET_ACTIONS, "%s:%s" % [active_skill, active_action_id], 1.0)
	_damage_node()
	_post_action(data, mastery_time)
	var rewards: Dictionary = {"success": true, "xp": xp, "items": produced}
	if not SimulationMode.is_silent():
		EventBus.action_completed.emit(active_skill, active_action_id, rewards)
	# 4) Queue/target handling. A target occupies the same single activity slot; it does not
	#    create a parallel worker.
	if data.has("upgrade_from"):
		stop_action(StopReason.TARGET_REACHED, "Mythic upgrade complete")
	elif data.has("research_unlock") or bool(data.get("enchant_job", false)):
		stop_action(StopReason.TARGET_REACHED, "Research complete" if data.has("research_unlock") else "Enchantment work complete")
	elif repeat_target > 0 and total_action_count >= repeat_target:
		stop_action(StopReason.TARGET_REACHED, "%s ×%d complete" % [str(data.get("name", active_action_id)), repeat_target])
	elif ActionQueueManager.needs_refill(active_skill, active_action_id, data, true):
		stop_action(StopReason.TARGET_REACHED)
	elif ActionQueueManager.skill_target_reached(active_skill, active_action_id):
		stop_action(StopReason.TARGET_REACHED, "Queue target reached")
	return rewards

## Refuse an action whose output cannot be stored, rather than creating then deleting items.
func _check_output_space(data: Dictionary) -> Dictionary:
	if data.has("upgrade_from"):
		var base := str(data.upgrade_from)
		var source := ""
		for id in BankManager.items:
			if str(id).get_slice("__", 0) != base or BankManager.is_protected(id):
				continue
			if source == "" or id == base:
				source = id
		if source == "":
			return {"ok": false, "reason": "protected", "detail": "Unprotect a banked Relic to ascend it."}
		var result := str(data.output_items.keys()[0]) + source.substr(base.length())
		if BankManager.is_full() and not BankManager.items.has(result) and BankManager.get_count(source) > 1:
			return {"ok": false, "reason": "storage", "detail": "Free a slot for the Mythic upgrade."}
		return {"ok": true, "reason": "", "detail": "", "source": source, "result": result}
	for item_id in (data.get("output_items", {}) as Dictionary).keys():
		if not BankManager.items.has(str(item_id)) and BankManager.is_full():
			return {"ok": false, "reason": "storage",
				"detail": "Storage is full — no room for %s" % DataLoader.get_item(str(item_id)).get("name", item_id)}
	return {"ok": true, "reason": "", "detail": ""}

## The momentum rule in one place: a success climbs (capped), any failure wipes it. The engine
## funnels both branches through here (perform_action's success path, _on_action_failure), and
## tests drive it directly through _apply_momentum_for_test — the plan-mandated hook name.
## Consumes no RNG: streaks are deterministic from the action history, so offline replay and
## online play build the same multiplier over the same seed.
func _apply_momentum(success: bool) -> void:
	if success:
		momentum_streak = mini(momentum_streak + 1, MOMENTUM_CAP_ACTIONS)
	else:
		momentum_streak = 0
	if active_skill != "":
		PlayerData.momentum[active_skill] = momentum_streak

## Task 5's test hook: the plan's suite calls this name directly.
func _apply_momentum_for_test(success: bool) -> void:
	_apply_momentum(success)

## The multiplier the XP grant uses: 1.0 cold, +0.5% a step, hard-stopped at the cap (so a
## hand-set streak beyond 20 cannot print more than +10%).
func momentum_xp_multiplier() -> float:
	return 1.0 + mini(momentum_streak, MOMENTUM_CAP_ACTIONS) * (MOMENTUM_XP_PER_STEP / 100.0)

func _on_action_failure(data: Dictionary) -> Dictionary:
	# One failed attempt breaks the streak — the reset lives here so EVERY failure path (the
	# success roll, and only the success roll) is covered without a second call site.
	_apply_momentum(false)
	var stun: float = float(data.get("stun_seconds", 0.0))
	if stun > 0.0:
		stun_timer = stun
	var dmg: float = float(data.get("fail_damage", 0.0))
	if dmg > 0.0:
		CombatManager.damage_player_out_of_combat(dmg, "Failed action")
	# A failed craft still used up its materials. Without this the failure branch returned before
	# _consume_inputs() and a burnt fish cost the player nothing, which made cooking failure free.
	_consume_inputs(data, true)
	var waste: Dictionary = _produce_failure_output(data)
	if not SimulationMode.is_silent():
		# Name what the failure left behind, so the player sees the loss rather than a bare
		# "Failed". A failure that quietly eats a fish reads as a bug, not as cooking.
		var action_name: String = str(data.get("name", active_action_id))
		var note: String = "%s slipped the line." % action_name if active_skill == "fishing" else "Failed: %s" % action_name
		if not waste.is_empty():
			var names: Array[String] = []
			for item_id in waste.keys():
				if int(waste[item_id]) > 0:
					names.append("%s x%d" % [str(DataLoader.get_item(str(item_id)).get("name", item_id)),
						int(waste[item_id])])
			if not names.is_empty():
				note += " — %s" % ", ".join(names)
		EventBus.notification.emit(note, "warn")
	return waste

## What a failed action leaves behind. Cooked food comes out burnt; anything else that takes
## inputs (customcraft) yields nothing, so a failure there is a pure material loss.
## ponytail: one shared burnt item, not one per recipe. Add a per-recipe waste item if the
## fiction ever needs fish to burn differently from bread.
func _produce_failure_output(data: Dictionary) -> Dictionary:
	if str(data.get("fail_output_item", "")) == "":
		return {}
	var item_id: String = str(data["fail_output_item"])
	var qty: int = maxi(0, int(data.get("fail_output_qty", 1)))
	# Respect the same storage guard a success does: a full bank must not silently delete items.
	if not BankManager.items.has(item_id) and BankManager.is_full():
		return {}
	var stored: int = BankManager.add_item(item_id, qty)
	if stored > 0:
		SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, item_id, float(stored))
	# Report it in the same shape as a success so the UI has nothing new to special-case.
	return {item_id: stored}

## Consume the action's inputs. `forced` means the attempt already failed: preservation refunds
## exist to reward good fortune on a craft that worked, and applying one to a failure would refund
## the fish AND hand over burnt food, turning a loss into a free item.
func _consume_inputs(data: Dictionary, forced: bool = false) -> void:
	var preserve: float = 0.0 if forced else ModifierManager.get_preservation_chance(active_skill)
	for item_id in (data.get("input_items", {}) as Dictionary).keys():
		var qty: int = int(data["input_items"][item_id])
		# Each unit independently has a preservation chance to be refunded.
		var consumed: int = 0
		for _i in range(qty):
			if _rng.randf() * 100.0 >= preserve:
				consumed += 1
		if consumed > 0:
			BankManager.remove_with_variants(str(item_id), consumed)
			SimulationMode.bump(SimulationMode.BUCKET_ITEMS_CONSUMED, str(item_id), float(consumed))

func _produce_outputs(data: Dictionary) -> Dictionary:
	var produced: Dictionary = {}
	if active_skill == "inscription" and data.has("quality_product"):
		data = data.duplicate(true)
		data.output_items = InscriptionManager.quality_outputs(data)
	var doubling: float = 0.0 if bool(data.get("enchant_job", false)) else ModifierManager.get_doubling_chance(active_skill)
	var flat_bonus: int = 0 if bool(data.get("enchant_job", false)) else ModifierManager.get_resource_flat(active_skill)
	# The action records do not carry a category, so work at a station is identified by the
	# skill's own type. This is what makes "items you crafted yourself" counters fill at all.
	var is_artisan: bool = str(DataLoader.get_skill(active_skill).get("type", "")) == "artisan"
	for item_id in (data.get("output_items", {}) as Dictionary).keys():
		var qty: int = maxi(0, int(data["output_items"][item_id]) + flat_bonus)
		var total: int = 0
		for _i in range(qty):
			var n: int = 2 if _rng.randf() * 100.0 < doubling else 1
			total += n
		if total > 0:
			var stored: int = 0
			# Each crafted equipment piece receives its own quality roll. Distinct variants
			# have unique item IDs, so banking, equipping and saves preserve the result.
			if is_artisan and str(DataLoader.get_item(str(item_id)).get("item_type", "")) == "equipment":
				for _piece in range(total):
					var result_id: String = CraftQualityScript.roll(str(item_id), PlayerData.get_level(active_skill), _rng, DataLoader.items, DataLoader.crafting_quality, DataLoader.crafting_affixes)
					var accepted: int = BankManager.add_item(result_id, 1)
					if accepted > 0:
						produced[result_id] = int(produced.get(result_id, 0)) + accepted
					stored += accepted
			else:
				stored = BankManager.add_item(str(item_id), total)
				if stored > 0:
					produced[str(item_id)] = int(produced.get(str(item_id), 0)) + stored
			if is_artisan:
				ProgressTracker.record_item_crafted(str(item_id), stored)
				SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, str(item_id), float(stored))
	# Each successful Larceny attempt draws exactly one target-specific reward.
	# The item and quantity are rolled once. Storage overflow remains authoritative if full.
	if active_skill == "thieving" and data.get("pickpocket_loot", null) is Array:
		var stolen: Dictionary = preload("res://scripts/core/PickpocketLoot.gd").roll(data["pickpocket_loot"], _rng)
		var stolen_id: String = str(stolen.get("item_id", ""))
		if stolen_id != "" and DataLoader.items.has(stolen_id):
			var stolen_qty: int = int(stolen.get("quantity", 0))
			var accepted: int = BankManager.add_item(stolen_id, stolen_qty)
			if accepted > 0:
				produced[stolen_id] = int(produced.get(stolen_id, 0)) + accepted
				SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, stolen_id, float(accepted))
				if float(stolen.get("chance", 1.0)) <= SimulationMode.RARE_DROP_CHANCE_THRESHOLD:
					SimulationMode.bump(SimulationMode.BUCKET_RARE_DROPS, stolen_id, float(accepted))
					PlayerData.record_rare_drop(stolen_id, accepted, active_skill)
	# Planted crops roll their secondary yields when a living plot is harvested.
	if active_skill == "farming":
		return produced
	for sec in data.get("secondary_outputs", []):
		if typeof(sec) != TYPE_DICTIONARY:
			continue
		if _rng.randf() <= float(sec.get("chance", 0.0)):
			var lo: int = int(sec.get("min_qty", 1))
			var hi: int = int(sec.get("max_qty", lo))
			var q: int = _rng.randi_range(lo, maxi(lo, hi))
			var sec_id: String = str(sec.get("item_id", ""))
			var stored_sec: int = BankManager.add_item(sec_id, q)
			if stored_sec > 0:
				produced[sec_id] = int(produced.get(sec_id, 0)) + stored_sec
				SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, sec_id, float(stored_sec))
				if float(sec.get("chance", 0.0)) <= SimulationMode.RARE_DROP_CHANCE_THRESHOLD:
					SimulationMode.bump(SimulationMode.BUCKET_RARE_DROPS, sec_id, float(stored_sec))
					PlayerData.record_rare_drop(sec_id, stored_sec, active_skill)
	return produced

## GP rewards, summoning marks/charges, pet rolls, archaeology tracking.
func _post_action(data: Dictionary, action_time: float) -> void:
	if active_skill == "inscription":
		InscriptionManager.finish_research(data)
	if active_skill == RuneWards.SKILL_ID and RuneWards.is_ward(data):
		RuneWards.cast(data)
	var gp: float = float(data.get("gp_reward", 0.0))
	if gp > 0.0:
		PlayerData.add_gp(gp * (1.0 + ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT) / 100.0))
	if str(DataLoader.get_skill(active_skill).get("type", "")) == "gathering":
		const RandomEvents = preload("res://scripts/core/RandomEvents.gd")
		if RandomEvents.roll("lucky_haul", _rng):
			_produce_outputs(data)
			RandomEvents.announce("lucky_haul", "%s paid out twice." % str(data.get("name", active_action_id)))
		if RandomEvents.roll("travelling_merchant", _rng):
			var bonus: float = RandomEvents.gp_for("travelling_merchant", PlayerData.get_level(active_skill))
			PlayerData.add_gp(bonus)
			RandomEvents.announce("travelling_merchant", "bought your odds and ends for %s GP." % UIStyle.fmt(bonus))
	SummoningManager.on_action(active_skill, action_time)
	PetManager.roll_for_skill(active_skill, current_interval)
	if active_skill == "archaeology":
		ArchaeologyManager.on_excavate(active_action_id)
	# One line, plan-mandated: the event roll rides the SAME _rng stream, in completion order.
	EventDirector.roll_post_action(active_skill, active_action_id, _rng)

	if active_skill == "farming":
		# The seed was paid through input_items; land it in the first free plot.
		FarmingManager.plant_first_free(FarmingManager.seed_id_for_action(active_action_id), false)

func _damage_node() -> void:
	if node_max_hp <= 0:
		return
	var preserve: float = ModifierManager.get_modifier(
		ModifierKeys.skill_key(active_skill, ModifierKeys.SUFFIX_NODE_PRESERVATION_PERCENT))
	if _rng.randf() * 100.0 < preserve:
		return   # mastery / potion prevented depletion this action
	node_hp -= 1
	if node_hp <= 0:
		node_hp = 0
		var data: Dictionary = get_action_data()
		node_respawn_timer = maxf(0.25, float(data.get("respawn_seconds", 3.0))
			* (1.0 - ModifierManager.get_modifier(ModifierKeys.RESPWAN_TIME_PERCENT) / 100.0))
		progress = 0.0
		if not SimulationMode.is_silent():
			EventBus.notification.emit("Node depleted — respawning", "info")

func is_node_based() -> bool:
	return node_max_hp > 0

## Prospecting veins: each spawn rolls a richness tier from the skill's `vein_richness` table.
## The tier scales the node's uses (hp_mult) and the XP per action (xp_mult) until it respawns.
## Skills without the table get node_richness == "" and behave exactly as before.
func richness_tier() -> Dictionary:
	if node_richness == "":
		return {}
	for t in (DataLoader.get_skill(active_skill).get("vein_richness", []) as Array):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("id", "")) == node_richness:
			return t
	return {}

func _scaled_hp(base_hp: int) -> int:
	if base_hp <= 0:
		return 0
	return maxi(1, roundi(float(base_hp) * float(richness_tier().get("hp_mult", 1.0))))

func _roll_richness() -> void:
	node_richness = ""
	var base_hp: int = int(get_action_data().get("node_hp", 0))
	var tiers: Array = DataLoader.get_skill(active_skill).get("vein_richness", []) as Array
	if base_hp > 0 and not tiers.is_empty():
		var total: float = 0.0
		for t in tiers:
			total += float(t.get("weight", 0.0))
		var roll: float = _rng.randf() * total
		for t in tiers:
			node_richness = str(t.get("id", ""))
			roll -= float(t.get("weight", 0.0))
			if roll < 0.0:
				break
	node_max_hp = _scaled_hp(base_hp)
	node_hp = node_max_hp
	var tier: Dictionary = richness_tier()
	if float(tier.get("hp_mult", 1.0)) > 1.0 and not SimulationMode.is_silent():
		EventBus.notification.emit("%s found: %d uses" % [str(tier.get("name", node_richness)), node_max_hp], "info")

# =========================================================================
#  Offline / bounded simulation
# =========================================================================

## Advance the running action by `elapsed` seconds using the SAME tick path as online play.
## Bounded by MAX_SIM_ACTIONS. Caller must set SimulationMode.begin() first.
## Returns {seconds_processed, actions, stopped, stop_reason}.
func simulate_elapsed(elapsed: float) -> Dictionary:
	var out: Dictionary = {"seconds_processed": 0.0, "actions": 0, "stopped": false, "stop_reason": ""}
	if not running or elapsed <= 0.0:
		return out
	var before_actions: int = last_action_count
	var remaining: float = elapsed
	var guard: int = 0
	# ponytail: cap the per-call slice by the interval so node depletion, respawn and stun timers
	# behave exactly as they do online. Wasting a whole slice on one 3s respawn is what made
	# offline mining/harvesting/thieving run at ~45% of online.
	var step_cap: float = maxf(1.0, minf(SIM_SLICE, current_interval))
	var max_steps: int = int(ceil(elapsed / step_cap)) + 2
	while remaining > 1e-6 and running and guard < max_steps:
		guard += 1
		if last_action_count - before_actions >= MAX_SIM_ACTIONS:
			stop_action(StopReason.OFFLINE_LIMIT)
			break
		var slice: float = minf(remaining, step_cap)
		tick(slice, false)
		remaining -= slice
		if brew_waiting():
			# No further work is possible before the player confirms this stage.
			remaining = 0.0
	out["seconds_processed"] = elapsed - remaining
	out["actions"] = last_action_count - before_actions
	out["stopped"] = not running
	out["stop_reason"] = stop_reason_text()
	return out

# =========================================================================
#  Persistence
# =========================================================================

func serialize() -> Dictionary:
	return {
		"active_skill": active_skill, "active_action_id": active_action_id,
		"progress": progress, "running": running, "last_action_count": last_action_count,
		"total_action_count": total_action_count, "repeat_target": repeat_target,
		"brew_hands_on": brew_hands_on, "brew_step": brew_step,
		"node_hp": node_hp, "node_respawn_timer": node_respawn_timer, "stun_timer": stun_timer,
		"node_richness": node_richness,
	}

func deserialize(d: Dictionary) -> void:
	active_skill = str(d.get("active_skill", ""))
	active_action_id = str(d.get("active_action_id", ""))
	_set_brewing(false)
	progress = maxf(0.0, float(d.get("progress", 0.0)))
	running = bool(d.get("running", false))
	last_action_count = maxi(0, int(d.get("last_action_count", 0)))
	total_action_count = maxi(0, int(d.get("total_action_count", 0)))
	repeat_target = maxi(0, int(d.get("repeat_target", 0)))
	node_respawn_timer = maxf(0.0, float(d.get("node_respawn_timer", 0.0)))
	stun_timer = maxf(0.0, float(d.get("stun_timer", 0.0)))
	if active_skill == "" or DataLoader.get_action(active_skill, active_action_id).is_empty():
		running = false
		active_skill = ""
		active_action_id = ""
		momentum_streak = 0
		return
	var data: Dictionary = DataLoader.get_action(active_skill, active_action_id)
	node_richness = str(d.get("node_richness", ""))
	node_max_hp = _scaled_hp(int(data.get("node_hp", 0)))
	node_hp = clampi(int(d.get("node_hp", node_max_hp)), 0, maxi(node_max_hp, 0))
	current_interval = _compute_interval()
	if running and active_skill == BrewStages.SKILL and bool(d.get("brew_hands_on", false)):
		_set_brewing(true, data)
		brew_step = clampi(int(d.get("brew_step", 0)), 0, _brew_stage_count)
		var phase_start := current_interval * float(brew_step) / float(_brew_stage_count)
		progress = clampf(progress, phase_start, minf(current_interval, _brew_stage_end()))
	# SaveManager._apply deserializes PlayerData BEFORE SkillManager, so the per-skill streak
	# record is already authoritative here — a reload restores the streak with the session.
	momentum_streak = maxi(0, int(PlayerData.momentum.get(active_skill, 0)))
	# A save taken mid-action with materials already gone should not silently resume producing.
	if running:
		var check: Dictionary = check_action(active_skill, active_action_id)
		if not bool(check["ok"]) and str(check["reason"]) == "materials":
			running = false
			stop_reason = StopReason.MISSING_MATERIALS
			stop_detail = "Stopped: %s" % str(check["detail"])
			return
		MasteryManager.update_item_mastery_source(active_skill, active_action_id)
	EventBus.activity_changed.emit()
