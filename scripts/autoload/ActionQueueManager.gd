extends Node
## ActionQueueManager — persisted FIFO planner over the existing single activity slot.
##
## Queue policy never creates a worker. It asks GameManager to start one authoritative SkillManager
## action or CombatManager expedition, observes the stop reason, and advances only at a safe
## transition boundary. Combat is deliberately an explicit gate: an open-ended combat step waits
## for Continue or Skip unless the player starts the queue with a combat order.

signal queue_changed()
signal queue_paused(reason: String)
signal saved_plans_changed()

const STATUS_IDLE: String = "idle"
const STATUS_READY: String = "ready"
const STATUS_RUNNING: String = "running"
const STATUS_COMBAT_WAITING: String = "combat_waiting"
const STATUS_PAUSED: String = "paused"

var steps: Array = []
var saved_plans: Array = []
var current_index: int = 0
var enabled: bool = false
var status: String = STATUS_IDLE
var last_error: String = ""
var last_applied_index: int = -1

var _transition_pending: bool = false
var _next_id: int = 1
## True only while the queue itself is the thing occupying the single activity slot.
var _owns_slot: bool = false

func _ready() -> void:
	EventBus.action_completed.connect(_on_action_completed)
	EventBus.action_stopped.connect(_on_action_stopped)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.state_refreshed.connect(_on_state_refreshed)
	EventBus.game_loaded.connect(_on_game_loaded)

func _process(_delta: float) -> void:
	if _transition_pending:
		return
	if enabled:
		_defer_transition()

# ---------------------------------------------------------------------------
# Public construction / control
# ---------------------------------------------------------------------------

const REFILL_SKILLS := ["woodcutting", "fishing", "mining", "harvesting", "riftkeeping"]
const RECIPE_SKILLS := ["cooking", "firemaking", "smithing", "fletching", "crafting", "runecrafting", "herblore", "spellweaving"]
const REFILL_BATCH := 25
const REFILL_FOOD_RESERVE := 5
const MAX_RECIPE_DEPTH := 12
var _refill_sources: Dictionary = {}

func _index_refill_sources() -> void:
	for skill in REFILL_SKILLS + RECIPE_SKILLS:
		for action in DataLoader.get_skill_actions(skill):
			if action.has("upgrade_from") or action.has("research_unlock") or action.get("enchant_job", false):
				continue
			for item in action.get("output_items", {}):
				if int(action.output_items[item]) > 0:
					_add_refill_source(item, {"skill_id": skill, "action_id": action.id})
			for drop in action.get("secondary_outputs", []):
				if float(drop.get("chance", 0.0)) > 0.0:
					_add_refill_source(drop.item_id, {"skill_id": skill, "action_id": action.id})
	for id in DataLoader.areas:
		var area: Dictionary = DataLoader.areas[id]
		if area.get("type") != "area":
			continue
		for monster in area.get("monsters", []):
			var context := {"id": id, "type": "area", "monsters": [monster], "endless": true}
			for item in combat_target_items(context):
				_add_refill_source(item, {"context": context})

func _add_refill_source(item: String, source: Dictionary) -> void:
	if not _refill_sources.has(item):
		_refill_sources[item] = []
	_refill_sources[item].append(source)

func _sources(item: String) -> Array:
	if _refill_sources.is_empty():
		_index_refill_sources()
	return _refill_sources.get(item, [])

func can_refill(skill: String, action: Dictionary) -> bool:
	if skill not in RECIPE_SKILLS or action.has("upgrade_from") or action.has("research_unlock"):
		return false
	var inputs: Dictionary = action.get("input_items", {})
	if inputs.is_empty():
		return false
	for item in inputs:
		if not _has_supply_route(item, [], {}):
			return false
	return true

func _has_supply_route(item: String, trail: Array, seen: Dictionary) -> bool:
	if item in trail or trail.size() >= MAX_RECIPE_DEPTH:
		return false
	if seen.has(item):
		return true
	for source in _sources(item):
		if source.has("context"):
			return true
		var recipe := DataLoader.get_action(source.skill_id, source.action_id)
		var reachable := true
		for input in recipe.get("input_items", {}):
			if not _has_supply_route(input, trail + [item], seen):
				reachable = false
				break
		if reachable:
			seen[item] = true
			return true
	return false

func _plan_supply(item: String, goal: int, step: Dictionary, trail: Array) -> Dictionary:
	if item in trail or trail.size() >= MAX_RECIPE_DEPTH:
		return {"error": "Recipe chain loops at %s." % DataLoader.get_item(item).name}
	var item_name: String = DataLoader.get_item(item).name
	if BankManager.is_full() and BankManager.get_count(item) == 0:
		return {"error": "Free a bank slot for %s." % item_name}
	var failure := ""
	for source in _sources(item):
		if source.has("context"):
			if not step.get("combat_refill", false):
				if failure.is_empty():
					failure = "Enable Combat drops to farm %s." % item_name
				continue
			if not _area_available(source.context.id):
				continue
			if OfflineProgression.is_running and not PlayerData.settings.get("offline_combat_enabled", true):
				return {"error": "Offline combat is disabled. Press Start to resume when online."}
			if CombatManager.available_food() <= REFILL_FOOD_RESERVE:
				return {"error": "Keep more than %d usable food to farm combat drops." % REFILL_FOOD_RESERVE}
			return _supply_job(source, item, goal)
		if _matches(step, source.skill_id, source.action_id):
			continue
		var gate := SkillManager.check_action(source.skill_id, source.action_id)
		if gate.ok:
			return _supply_job(source, item, goal)
		failure = gate.detail
		if gate.get("reason") != "materials":
			continue
		var recipe := DataLoader.get_action(source.skill_id, source.action_id)
		var downstream := {}
		var blocked := false
		var runs := clampi(ceili(float(goal - BankManager.count_with_variants(item)) / maxi(1, int(recipe.get("output_items", {}).get(item, 1)))), 1, REFILL_BATCH)
		for input in recipe.input_items:
			var units := int(recipe.input_items[input])
			if BankManager.count_with_variants(input) >= units:
				continue
			var next := _plan_supply(input, runs * units, step, trail + [item])
			if next.has("error"):
				failure = next.error
				blocked = true
				break
			if downstream.is_empty():
				downstream = next
		if not blocked and not downstream.is_empty():
			return downstream
	return {"error": "Cannot gather or craft %s. %s" % [item_name, failure if not failure.is_empty() else "No usable source."]}

func _area_available(id: String) -> bool:
	var requirements: Dictionary = DataLoader.areas[id].get("requires", {})
	for skill in requirements:
		if PlayerData.get_level(skill) < int(requirements[skill]):
			return false
	return true

func _supply_job(source: Dictionary, item: String, goal: int) -> Dictionary:
	var job := source.duplicate(true)
	job.item = item
	job.goal = goal
	if job.has("context"):
		job.order = {"mode": "item", "item_id": item, "quantity": goal, "food_reserve": REFILL_FOOD_RESERVE, "bank_only": true}
	return job

func _matches(job: Dictionary, skill: String, action: String) -> bool:
	return job.get("skill_id") == skill and job.get("action_id") == action

func is_refilling() -> bool:
	return enabled and SkillManager.running and has_pending_work() and _matches(steps[current_index].get("refill", {}), SkillManager.active_skill, SkillManager.active_action_id)

func _refill_job(step: Dictionary, recipe: Dictionary) -> Dictionary:
	var runs := REFILL_BATCH
	if step.target_quantity > 0:
		var left := int(step.target_quantity) - int(step.completed)
		if recipe.get("output_items", {}).has(step.target_item_id):
			left = ceili(float(step.target_quantity - BankManager.count_with_variants(step.target_item_id, true)) / recipe.output_items[step.target_item_id])
		runs = clampi(left, 1, REFILL_BATCH)
	var job := {}
	# Check all shortages before spending time on any of them.
	for item in recipe.input_items:
		var have := BankManager.count_with_variants(item)
		var units := int(recipe.input_items[item])
		if have >= units:
			continue
		var supply := _plan_supply(item, runs * units, step, [])
		if supply.has("error"):
			return supply
		if job.is_empty():
			job = supply
	return job

# Stop immediately after the last usable input, including a failed cook.
func needs_refill(skill: String, action: String, recipe: Dictionary, success: bool) -> bool:
	if not enabled:
		return false
	if current_index >= steps.size():
		return false
	var step: Dictionary = steps[current_index]
	if not step.get("auto_gather", false) or not _matches(step, skill, action):
		return false
	if success:
		step.completed += 1
	if skill_target_reached(skill, action):
		return false
	for item in recipe.input_items:
		if BankManager.count_with_variants(item) < recipe.input_items[item]:
			return true
	return false

func add_skill_step(skill_id: String, action_id: String, target_item_id: String,
		target_quantity: int = 0, auto_gather := false, combat_refill := false) -> Dictionary:
	var step: Dictionary = {
		"id": _new_step_id(), "kind": "skill", "skill_id": str(skill_id),
		"action_id": str(action_id), "target_item_id": str(target_item_id),
		"target_quantity": maxi(0, int(target_quantity)), "auto_gather": auto_gather, "combat_refill": combat_refill,
	}
	var normalized: Dictionary = _normalize_step(step)
	if normalized.is_empty():
		last_error = "Invalid skill step"
		queue_changed.emit()
		return {}
	steps.append(normalized)
	_recompute_status()
	queue_changed.emit()
	return normalized.duplicate(true)

func add_combat_step(context: Dictionary, attack_style: String = "", melee_style: String = "",
		order: Dictionary = {}) -> Dictionary:
	var ctx: Dictionary = context.duplicate(true)
	var step: Dictionary = {
		"id": _new_step_id(), "kind": "combat", "context": ctx,
		"attack_style": str(attack_style), "melee_style": str(melee_style), "order": order,
	}
	var normalized: Dictionary = _normalize_step(step)
	if normalized.is_empty():
		last_error = "Invalid combat step"
		queue_changed.emit()
		return {}
	steps.append(normalized)
	_recompute_status()
	queue_changed.emit()
	return normalized.duplicate(true)

func remove_step(step_id: String) -> bool:
	var index: int = _find_step(step_id)
	if index < 0:
		return false
	if index == current_index and _owns_current_activity():
		_stop_owned_activity()
	if index < current_index:
		current_index -= 1
	steps.remove_at(index)
	if current_index >= steps.size():
		current_index = maxi(0, steps.size())
	_recompute_status()
	queue_changed.emit()
	if enabled:
		_defer_transition()
	return true

func move_step(step_id: String, direction: int) -> bool:
	var index: int = _find_step(step_id)
	if index < 0 or direction == 0:
		return false
	var target: int = clampi(index + signi(int(direction)), 0, maxi(0, steps.size() - 1))
	if target == index:
		return false
	# Read the current step's id before the array shifts, or we track the wrong element.
	var current_id: String = str(steps[current_index].get("id", "")) if current_index < steps.size() else ""
	var moved: Dictionary = steps[index]
	steps.remove_at(index)
	steps.insert(target, moved)
	if current_id != "" and current_index < steps.size():
		# The current ID may have shifted; restore it when possible.
		for i in range(steps.size()):
			if str(steps[i].get("id", "")) == current_id:
				current_index = i
				break
	_recompute_status()
	queue_changed.emit()
	return true

func start() -> bool:
	if steps.is_empty():
		last_error = "Queue is empty"
		return false
	# Resume a paused refill in place. Earlier steps may already have spent their targets.
	if not enabled and status == STATUS_PAUSED and current_step().get("auto_gather", false):
		enabled = true
		last_error = ""
		_advance_now()
		return true
	# Judge ownership against the step that is running *now*, before the index is reset.
	var was_running_index: int = current_index
	var owned: bool = _owns_current_activity()
	if not enabled and current_index >= steps.size():
		for entry in steps:
			if entry.has("completed"):
				entry.completed = 0
	current_index = 0
	enabled = true
	last_error = ""
	_recompute_status()
	if owned:
		current_index = was_running_index
		_stop_owned_activity()
		current_index = 0
		_defer_transition()
	else:
		_advance_now()
	return true

func pause(reason: String = "Paused by player") -> void:
	enabled = false
	status = STATUS_PAUSED
	last_error = reason
	if _owns_current_activity():
		_stop_owned_activity()
	queue_paused.emit(reason)
	queue_changed.emit()

func continue_queue() -> bool:
	if steps.is_empty() or current_index >= steps.size():
		return false
	# Continue means resolve the current combat gate. It never invents a skill completion.
	var step: Dictionary = steps[current_index]
	if str(step.get("kind", "")) == "combat":
		if _owns_current_activity():
			CombatManager.stop_combat("queue_continue")
		current_index += 1
		# Only an already-enabled queue may be re-armed, so Pause is not undone by a stray click.
		if enabled:
			last_error = ""
		_recompute_status()
		_defer_transition()
		return true
	# A paused skill can be retried; a running skill is simply left alone. Resuming stays the
	# player's job: this never re-arms a queue that was deliberately paused.
	if enabled:
		last_error = ""
	_recompute_status()
	_defer_transition()
	return true

func skip_current() -> bool:
	if current_index >= steps.size():
		return false
	if _owns_current_activity():
		_stop_owned_activity()
	current_index += 1
	enabled = true
	last_error = ""
	_recompute_status()
	_defer_transition()
	return true

func clear() -> void:
	if _owns_current_activity():
		_stop_owned_activity()
	steps.clear()
	current_index = 0
	enabled = false
	status = STATUS_IDLE
	last_error = ""
	last_applied_index = -1
	queue_changed.emit()

func is_empty() -> bool:
	return steps.is_empty()

func size() -> int:
	return steps.size()

func current_step() -> Dictionary:
	if current_index < 0 or current_index >= steps.size():
		return {}
	return (steps[current_index] as Dictionary).duplicate(true)

func get_step(step_id: String) -> Dictionary:
	var index: int = _find_step(step_id)
	if index < 0:
		return {}
	return (steps[index] as Dictionary).duplicate(true)

func has_pending_work() -> bool:
	return current_index < steps.size()

func waiting_for_combat() -> bool:
	return enabled and current_index < steps.size() and str((steps[current_index] as Dictionary).get("kind", "")) == "combat"

# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {"steps": steps.duplicate(true), "current_index": current_index, "enabled": enabled,
		"status": status, "last_error": last_error, "saved_plans": saved_plans.duplicate(true)}

func deserialize(source: Dictionary) -> void:
	steps.clear()
	saved_plans.clear()
	var raw_plans: Variant = source.get("saved_plans", [])
	if raw_plans is Array:
		for plan in raw_plans:
			if plan is Dictionary and plan.get("steps", null) is Array and str(plan.get("name", "")).strip_edges() != "":
				saved_plans.append(plan.duplicate(true))
	saved_plans_changed.emit()
	var raw_steps: Variant = source.get("steps", [])
	if typeof(raw_steps) == TYPE_ARRAY:
		for raw in (raw_steps as Array):
			var normalized: Dictionary = _normalize_step(raw)
			if not normalized.is_empty():
				steps.append(normalized)
	current_index = clampi(int(source.get("current_index", 0)), 0, maxi(0, steps.size()))
	enabled = bool(source.get("enabled", false))
	last_error = str(source.get("last_error", ""))
	# Step ids minted after a load must not collide with loaded ones.
	for step in steps:
		var suffix: String = str((step as Dictionary).get("id", "")).trim_prefix("queue-")
		if suffix.is_valid_int():
			_next_id = maxi(_next_id, int(suffix))
	var restored := current_step()
	_owns_slot = is_refilling() or (enabled and SkillManager.running and restored.get("auto_gather", false) and _matches(restored, SkillManager.active_skill, SkillManager.active_action_id))
	# status is derived state: never trust the copy in the save file.
	_recompute_status()
	# A restored combat step waits for the player rather than restarting unattended.
	var step: Dictionary = current_step()
	if str(step.get("kind", "")) == "combat" and (step.order as Dictionary).is_empty():
		enabled = false
		status = STATUS_COMBAT_WAITING
	# A restored queue must not claim an unrelated manual activity. Reconcile on the next frame.
	_defer_transition()
	queue_changed.emit()

# ---------------------------------------------------------------------------
# Offline hook
# ---------------------------------------------------------------------------

func after_simulation_slice() -> void:
	if not enabled:
		return
	_defer_transition()

## Check queued item targets after each completed action, including silent work.
func skill_target_reached(skill_id: String, action_id: String) -> bool:
	if not enabled or current_index >= steps.size():
		return false
	var step: Dictionary = steps[current_index]
	var job: Dictionary = step.get("refill", {})
	if _matches(job, skill_id, action_id):
		return BankManager.count_with_variants(job.item) >= job.goal
	if str(step.get("kind", "")) != "skill" or not _matches(step, skill_id, action_id):
		return false
	if step.get("auto_gather", false):
		if step.target_quantity == 0:
			return false
		if DataLoader.get_action(skill_id, action_id).input_items.has(step.target_item_id):
			return step.completed >= step.target_quantity
	var count: int = BankManager.count_with_variants(str(step.target_item_id), true)
	var target: int = int(step.target_quantity)
	return count >= target if target > 0 else count <= 0

## Resolve a skill transition inside the current offline slice.
func resolve_transition_now() -> bool:
	_advance_now()
	return SkillManager.running or CombatManager.state != CombatManager.State.IDLE

# ---------------------------------------------------------------------------
# Transition engine
# ---------------------------------------------------------------------------

func _defer_transition() -> void:
	if _transition_pending:
		return
	_transition_pending = true
	call_deferred("_advance_now")

func _advance_now() -> void:
	_transition_pending = false
	if not enabled:
		return
	var guard: int = 0
	while enabled and current_index < steps.size() and guard < 32:
		guard += 1
		var step: Dictionary = steps[current_index]
		match str(step.get("kind", "")):
			"skill":
				if not _advance_skill(step):
					break
			"combat":
				if not _advance_combat(step):
					break
			_:
				current_index += 1
		_recompute_status()
		if guard >= 32:
			last_error = "Queue transition guard reached"
			enabled = false
			queue_changed.emit()
			break
	queue_changed.emit()

func _advance_skill(step: Dictionary) -> bool:
	var skill_id: String = str(step.get("skill_id", ""))
	var action_id: String = str(step.get("action_id", ""))
	var running_here: bool = SkillManager.running and SkillManager.active_skill == skill_id \
		and SkillManager.active_action_id == action_id
	var gathering := is_refilling()
	if _owns_order(CombatManager.context) and CombatManager.state != CombatManager.State.IDLE:
		return false
	if skill_target_reached(skill_id, action_id):
		step.erase("refill")
		if running_here or gathering:
			SkillManager.stop_action(SkillManager.StopReason.TARGET_REACHED, "Queue target reached")
		current_index += 1
		return true
	if gathering:
		if not skill_target_reached(SkillManager.active_skill, SkillManager.active_action_id):
			return false
		SkillManager.stop_action(SkillManager.StopReason.TARGET_REACHED)
	step.erase("refill")
	if running_here:
		return false
	# An unrelated manual activity is not ours. Do not steal the slot; pause instead.
	if SkillManager.running or CombatManager.state != CombatManager.State.IDLE:
		enabled = false
		status = STATUS_PAUSED
		last_error = "Another activity owns the slot"
		queue_paused.emit(last_error)
		return false
	var check: Dictionary = SkillManager.check_action(skill_id, action_id)
	if step.get("auto_gather", false) and check.get("reason") == "materials":
		var job := _refill_job(step, DataLoader.get_action(skill_id, action_id))
		if job.has("error"):
			check.detail = job.error
		elif not job.is_empty():
			step.refill = job
			if job.has("context"):
				var context: Dictionary = job.context.duplicate(true)
				context.queue_order_id = step.id
				if not CombatManager.start_combat(context):
					pause("Could not start a fight for %s." % DataLoader.get_item(job.item).name)
				return false
			skill_id = job.skill_id
			action_id = job.action_id
			check = SkillManager.check_action(skill_id, action_id)
	if not bool(check.get("ok", false)):
		enabled = false
		status = STATUS_PAUSED
		last_error = str(check.get("detail", "Action unavailable"))
		queue_paused.emit(last_error)
		return false
	# Queue-owned activity bypasses GameManager's manual-pause hook.
	SkillManager.start_action(skill_id, action_id, 0)
	if not SkillManager.running:
		enabled = false
		status = STATUS_PAUSED
		last_error = "Could not start queued action"
		queue_paused.emit(last_error)
		return false
	status = STATUS_RUNNING
	last_applied_index = current_index
	_owns_slot = true
	return false

func _advance_combat(step: Dictionary) -> bool:
	var order: Dictionary = step.order
	if OfflineProgression.is_running and (order.is_empty() or not bool(PlayerData.settings.get("offline_combat_enabled", true))):
		status = STATUS_COMBAT_WAITING
		return false
	if CombatManager.state != CombatManager.State.IDLE:
		status = STATUS_RUNNING if _owns_order(CombatManager.context) else STATUS_COMBAT_WAITING
		return false
	if not order.is_empty():
		var reason: String = _order_stop_reason(order)
		if reason == "order_target" or (reason == "order_reserve" and str(order.mode) == "reserve"):
			current_index += 1
			return true
		if reason == "order_reserve":
			pause("Food is already at the reserve. Restock before starting the combat order.")
			return false
	if SkillManager.running:
		enabled = false
		status = STATUS_PAUSED
		last_error = "Another activity owns the slot"
		queue_paused.emit(last_error)
		return false
	var context: Dictionary = (step.get("context", {}) as Dictionary).duplicate(true)
	if not order.is_empty():
		context["queue_order_id"] = str(step.id)
	if str(step.get("attack_style", "")) != "":
		context["attack_style"] = str(step.get("attack_style", ""))
	if str(step.get("melee_style", "")) != "":
		context["melee_style"] = str(step.get("melee_style", ""))
	CombatManager.start_combat(context)
	if CombatManager.state == CombatManager.State.IDLE:
		enabled = false
		status = STATUS_PAUSED
		last_error = "Could not start queued combat"
		queue_paused.emit(last_error)
		return false
	status = STATUS_COMBAT_WAITING if order.is_empty() else STATUS_RUNNING
	last_applied_index = current_index
	_owns_slot = true
	return false

func _owns_order(context: Dictionary) -> bool:
	var id: String = str(context.get("queue_order_id", ""))
	return id != "" and str(current_step().get("id", "")) == id

func _order_stop_reason(order: Dictionary) -> String:
	if str(order.get("mode", "")) == "item" and BankManager.count_with_variants(str(order.item_id), not order.get("bank_only", false)) >= int(order.quantity):
		return "order_target"
	if int(order.get("food_reserve", 0)) > 0 and CombatManager.available_food() <= int(order.food_reserve):
		return "order_reserve"
	return ""

func combat_order_stop_reason(context: Dictionary) -> String:
	if not enabled or not _owns_order(context):
		return ""
	var step := current_step()
	var order: Dictionary = step.get("order", step.get("refill", {}).get("order", {}))
	if order.get("bank_only", false):
		var reason := _order_stop_reason(order)
		if not reason.is_empty():
			return reason
		if BankManager.is_full() and BankManager.get_count(order.item_id) == 0:
			return "storage_full"
		if int(CombatManager.run_readout().get("kills", 0)) >= 250:
			return "supply_kill_limit"
	return _order_stop_reason(order)

func combat_order_ended(context: Dictionary) -> void:
	if not enabled or not _owns_order(context):
		return
	var reason: String = str(context.get("reason", ""))
	if reason in ["queue_continue", "queue_control"]:
		return
	_owns_slot = false
	var step: Dictionary = steps[current_index]
	if step.kind == "skill":
		step.erase("refill")
		if reason == "order_target":
			_defer_transition()
		else:
			pause("Combat supply run ended before its target (%s)." % reason.replace("_", " "))
		return
	var mode: String = str(step.order.mode)
	if reason == "order_target" or (reason == "complete" and mode == "clear") or (reason == "order_reserve" and mode == "reserve"):
		current_index += 1
		_recompute_status()
		_defer_transition()
	else:
		var message: String = "Combat order ended before its target was reached."
		if reason == "order_reserve":
			message = "Food reserve reached before the combat target."
		pause(message)

func combat_target_items(context: Dictionary) -> Array[String]:
	var item_ids: Array[String] = []
	for monster_id in context.get("monsters", []):
		var monster: Dictionary = DataLoader.get_monster(str(monster_id))
		var bone: String = str(monster.get("bone_type", ""))
		if not bone.is_empty() and bone not in item_ids:
			item_ids.append(bone)
		for drop in monster.get("loot_table", []):
			var id: String = str(drop.get("item_id", ""))
			if id != "" and id not in item_ids and DataLoader.items.has(id):
				item_ids.append(id)
	return item_ids

func _on_action_completed(_skill_id: String, _action_id: String, _rewards: Dictionary) -> void:
	if enabled:
		_defer_transition()

func _on_action_stopped(_skill_id: String, _action_id: String) -> void:
	if enabled:
		_defer_transition()

func _on_combat_ended(_context: Dictionary) -> void:
	if enabled and waiting_for_combat() and (current_step().order as Dictionary).is_empty():
		status = STATUS_COMBAT_WAITING
		queue_changed.emit()

func _on_state_refreshed() -> void:
	# Reconcile after catch-up. Bounded orders already follow the offline combat setting.
	if enabled and not OfflineProgression.is_running:
		_defer_transition()

func _on_game_loaded() -> void:
	# Serialized state is already loaded by SaveManager; reconcile without assuming ownership.
	_defer_transition()

# ---------------------------------------------------------------------------
# Validation / helpers
# ---------------------------------------------------------------------------

func _normalize_step(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var source: Dictionary = raw
	var kind: String = str(source.get("kind", ""))
	if kind == "skill":
		var skill_id: String = str(source.get("skill_id", ""))
		var action_id: String = str(source.get("action_id", ""))
		var target_item: String = str(source.get("target_item_id", ""))
		if DataLoader.get_action(skill_id, action_id).is_empty() or not DataLoader.items.has(target_item):
			return {}
		var normalized := {"id": str(source.get("id", _new_step_id())), "kind": "skill", "skill_id": skill_id,
			"action_id": action_id, "target_item_id": target_item,
			"target_quantity": maxi(0, int(source.get("target_quantity", 0)))}
		if source.get("auto_gather", false) == true:
			var recipe := DataLoader.get_action(skill_id, action_id)
			if not can_refill(skill_id, recipe) or not (recipe.input_items.has(target_item) or recipe.get("output_items", {}).has(target_item)):
				return {}
			normalized.auto_gather = true
			normalized.completed = maxi(0, int(source.get("completed", 0)))
			normalized.combat_refill = source.get("combat_refill", false) == true
			var job: Variant = source.get("refill", {})
			if job is Dictionary:
				var item := str(job.get("item", ""))
				var job_context: Variant = job.get("context")
				for candidate in _sources(item):
					var same_skill: bool = not candidate.has("context") and _matches(candidate, str(job.get("skill_id", "")), str(job.get("action_id", "")))
					var same_combat: bool = normalized.combat_refill and candidate.has("context") and candidate.context == job_context
					if same_skill or same_combat:
						normalized.refill = _supply_job(candidate, item, clampi(int(job.get("goal", 1)), 1, 1000000))
						break
		return normalized
	if kind == "combat":
		var context: Dictionary = (source.get("context", {}) as Dictionary).duplicate(true) if typeof(source.get("context", {})) == TYPE_DICTIONARY else {}
		if not _valid_combat_context(context):
			return {}
		context.erase("queue_order_id")
		var order: Dictionary = source.get("order", {}) if source.get("order", {}) is Dictionary else {}
		var mode: String = str(order.get("mode", ""))
		var normalized_order: Dictionary = {}
		if not mode.is_empty():
			var dungeon: bool = str(context.get("type", "")) == "dungeon"
			var place_id: String = str(context.id)
			var place: Dictionary = DataLoader.get_dungeon(place_id) if dungeon else DataLoader.areas.get(place_id, {})
			var reserve: int = clampi(int(order.get("food_reserve", 0)), 0, 1000000)
			if mode not in ["clear", "item", "reserve"] or bool(place.get("raid", false)):
				return {}
			if mode == "clear" and (not dungeon or bool(place.get("endless_floors", false))):
				return {}
			if mode == "reserve" and reserve == 0:
				return {}
			context["monsters"] = place.get("monsters", []).duplicate()
			context["endless"] = not dungeon
			normalized_order = {"mode": mode, "food_reserve": reserve}
			if mode == "item":
				var item_id: String = str(order.get("item_id", ""))
				if dungeon or item_id not in combat_target_items(context):
					return {}
				normalized_order["item_id"] = item_id
				normalized_order["quantity"] = clampi(int(order.get("quantity", 1)), 1, 1000000)
		return {"id": str(source.get("id", _new_step_id())), "kind": "combat", "context": context,
			"attack_style": str(source.get("attack_style", context.get("attack_style", ""))),
			"melee_style": str(source.get("melee_style", context.get("melee_style", ""))), "order": normalized_order}
	return {}

func _valid_combat_context(context: Dictionary) -> bool:
	var place_id: String = str(context.get("id", ""))
	var monsters: Array = context.get("monsters", [])
	if place_id == "" or typeof(monsters) != TYPE_ARRAY or monsters.is_empty():
		return false
	var place: Dictionary = DataLoader.dungeons.get(place_id, {}) if str(context.get("type", "")) == "dungeon" else DataLoader.areas.get(place_id, {})
	if place.is_empty():
		return false
	for monster_id in monsters:
		if not DataLoader.monsters.has(str(monster_id)):
			return false
	return true

func _new_step_id() -> String:
	_next_id += 1
	return "queue-%d" % _next_id

func _find_step(step_id: String) -> int:
	for i in range(steps.size()):
		if str((steps[i] as Dictionary).get("id", "")) == step_id:
			return i
	return -1

func _recompute_status() -> void:
	if steps.is_empty():
		status = STATUS_IDLE
	elif not enabled:
		if status != STATUS_PAUSED:
			status = STATUS_PAUSED if last_error != "" else STATUS_READY
	elif current_index >= steps.size():
		enabled = false
		status = STATUS_IDLE
	else:
		var kind: String = str((steps[current_index] as Dictionary).get("kind", ""))
		if kind == "combat":
			status = STATUS_RUNNING if _owns_order(CombatManager.context) else STATUS_COMBAT_WAITING
		else:
			status = STATUS_RUNNING if SkillManager.running or (CombatManager.state != CombatManager.State.IDLE and _owns_order(CombatManager.context)) else STATUS_READY

func _owns_current_activity() -> bool:
	if CombatManager.state != CombatManager.State.IDLE and _owns_order(CombatManager.context):
		return true
	if not _owns_slot:
		return false
	if current_index < 0 or current_index >= steps.size():
		return false
	var step: Dictionary = steps[current_index]
	if str(step.get("kind", "")) == "skill":
		return SkillManager.running and (_matches(step, SkillManager.active_skill, SkillManager.active_action_id) or _matches(step.get("refill", {}), SkillManager.active_skill, SkillManager.active_action_id))
	# Identity, not merely "a fight is running": the queue must never stop a fight it did not start.
	return CombatManager.state != CombatManager.State.IDLE \
		and CombatManager.current_monster_id in _queued_monster_ids(step)

func _queued_monster_ids(step: Dictionary) -> Array:
	var out: Array = []
	for monster_id in ((step.get("context", {}) as Dictionary).get("monsters", []) as Array):
		out.append(str(monster_id))
	return out

func _stop_owned_activity() -> void:
	if not _owns_current_activity():
		return
	_owns_slot = false
	if current_index < 0 or current_index >= steps.size():
		return
	var step: Dictionary = steps[current_index]
	if str(step.get("kind", "")) == "skill" and SkillManager.running:
		SkillManager.stop_action(SkillManager.StopReason.PLAYER, "Queue control")
	elif CombatManager.state != CombatManager.State.IDLE:
		CombatManager.stop_combat("queue_control")

# ---------------------------------------------------------------------------
# Display helpers
# ---------------------------------------------------------------------------

func step_label(step: Dictionary) -> String:
	if str(step.get("kind", "")) == "skill":
		var action: Dictionary = DataLoader.get_action(str(step.get("skill_id", "")), str(step.get("action_id", "")))
		var item_name: String = str(DataLoader.get_item(str(step.get("target_item_id", ""))).get("name", step.get("target_item_id", "")))
		var target: int = int(step.get("target_quantity", 0))
		if step.get("auto_gather", false):
			var goal := "continuous"
			if target > 0:
				goal = "%s completions" % _format_number(target) if action.get("input_items", {}).has(step.target_item_id) else "stock %s %s" % [_format_number(target), item_name]
			return "%s / Auto-gather / %s" % [action.name, goal]
		return "%s / %s %s" % [str(action.get("name", step.get("action_id", ""))), item_name,
			"all" if target == 0 else "until %s" % _format_number(target)]
	var ctx: Dictionary = step.get("context", {})
	var place: Dictionary = DataLoader.dungeons.get(str(ctx.get("id", "")), {}) if str(ctx.get("type", "")) == "dungeon" else DataLoader.areas.get(str(ctx.get("id", "")), {})
	var label: String = "Fight %s" % str(place.get("name", ctx.get("id", "unknown")))
	var order: Dictionary = step.get("order", {})
	match str(order.get("mode", "")):
		"clear": label += " · Clear once"
		"item":
			var item: Dictionary = DataLoader.get_item(str(order.item_id))
			label += " · Until %d %s owned" % [int(order.quantity), str(item.get("name", order.item_id))]
	var reserve: int = int(order.get("food_reserve", 0))
	if reserve > 0:
		label += " · Retreat at %d food" % reserve
	return label

func _format_number(value: int) -> String:
	var text: String = str(absi(int(value)))
	var out: String = ""
	var count: int = 0
	for i in range(text.length() - 1, -1, -1):
		out = text[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if value < 0 else "") + out
