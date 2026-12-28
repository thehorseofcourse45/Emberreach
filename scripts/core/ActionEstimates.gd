class_name ActionEstimates
extends RefCounted
## ActionEstimates — pure, testable projections for an activity.
##
## These numbers are the ones the brief demands every activity screen show: XP per action,
## estimated XP/hour, estimated output/hour, and time to the next level. They are DERIVED from
## the live modifier set, never stored, and every result carries an `assumptions` string so the
## UI can state what the projection ignores. Nothing here is presented as exact.

## Returns {} when the action does not exist.
static func for_action(skill_id: String, action_id: String, extra_mods: Dictionary = {}) -> Dictionary:
	var action: Dictionary = DataLoader.get_action(skill_id, action_id)
	if action.is_empty():
		return {}
	var replacements: Dictionary = {"mastery_item:" + skill_id: MasteryManager.item_effects(skill_id, action_id), "rate_preview": extra_mods}
	var interval: float = maxf(float(action.get("interval_floor", 0.25)), float(action.get("base_interval", 3.0)) * (1.0 - (_mod(skill_id + "_interval_percent", replacements) + _mod("global_skill_interval_percent", replacements)) / 100.0) - _mod(skill_id + "_interval_flat", replacements))
	var success: float = _success_chance(skill_id, action, replacements)
	var node_overhead: float = 0.0
	if int(action.get("node_hp", 0)) > 0:
		node_overhead = maxf(0.25, float(action.get("respawn_seconds", 3.0)) * (1.0 - _mod(ModifierKeys.RESPWAN_TIME_PERCENT, replacements) / 100.0)) * (1.0 - clampf(_mod(skill_id + "_node_preservation_percent", replacements) / 100.0, 0, 1)) * success / float(action.node_hp)
	var stun_overhead: float = (1.0 - success) * float(action.get("stun_seconds", 0.0))
	var effective_interval: float = interval + node_overhead + stun_overhead
	var actions_per_hour: float = 3600.0 / maxf(effective_interval, 0.05)
	var xp_mult: float = (1.0 + (_mod("global_skill_xp_percent", replacements) + _mod(skill_id + "_skill_xp_percent", replacements)) / 100.0)
	var xp_per_action: float = float(action.get("base_xp", 0.0)) * xp_mult
	if action.has("research_unlock"):
		xp_per_action *= 1.0 + _mod("inscription_research_xp_percent", replacements) / 100.0
	var per_plot: bool = false
	# Planting pays no XP itself; the seed pays harvest_xp once grown. Project per plot-cycle.
	for seed_id in (action.get("input_items", {}) as Dictionary).keys():
		var seed: Dictionary = DataLoader.get_item(str(seed_id))
		if skill_id == "farming" and xp_per_action <= 0.0 and float(seed.get("harvest_xp", 0.0)) > 0.0 and float(seed.get("grow_seconds", 0.0)) > 0.0:
			xp_per_action = float(seed["harvest_xp"]) * xp_mult
			per_plot = true
			effective_interval = float(seed["grow_seconds"])
			actions_per_hour = 3600.0 / effective_interval
			success = float(seed.get("base_survival", 1.0))
			break
	var doubling: float = clampf((_mod(skill_id + "_doubling_percent", replacements) + _mod("global_doubling_percent", replacements)) / 100.0, 0, 1)
	var flat_bonus: int = int(_mod(skill_id + "_resource_flat", replacements))
	var preservation: float = clampf(_mod(skill_id + "_preservation_percent", replacements) / 100.0, 0, 1)

	if action.has("upgrade_from"):
		doubling = 0.0
		flat_bonus = 0
		preservation = 0.0
	# Output: base + flat bonus, each unit independently doubled with `doubling` chance.
	var output: Dictionary = {}
	var primary_name: String = ""
	var primary_per_hour: float = 0.0
	for item_id in (action.get("output_items", {}) as Dictionary).keys():
		var base_qty: float = float(maxi(0, int(action["output_items"][item_id]) + flat_bonus))
		var expected: float = base_qty * (1.0 + doubling) * success
		output[str(item_id)] = expected * actions_per_hour
		if primary_name == "":
			primary_name = str(DataLoader.get_item(str(item_id)).get("name", item_id))
			primary_per_hour = expected * actions_per_hour
	# Weighted Larceny pools yield one item on success (with a variable quantity).
	# These expected rates include failed pickpockets and their stun overhead.
	for loot in (action.get("pickpocket_loot", []) as Array):
		if typeof(loot) != TYPE_DICTIONARY:
			continue
		var loot_id: String = str(loot.get("item_id", ""))
		var mean_qty: float = (float(loot.get("min_qty", 1)) + float(loot.get("max_qty", 1))) * 0.5
		var expected: float = float(loot.get("chance", 0.0)) * mean_qty * success * actions_per_hour
		output[loot_id] = float(output.get(loot_id, 0.0)) + expected
		primary_per_hour += expected
	if not (action.get("pickpocket_loot", []) as Array).is_empty():
		primary_name = "stolen items"

	var elapsed: float = 0.0
	if SkillManager.running and SkillManager.active_skill == skill_id and SkillManager.active_action_id == action_id and not per_plot:
		elapsed = clampf(SkillManager.progress, 0.0, interval)
		xp_per_action *= SkillManager.momentum_xp_multiplier()
	var level: int = PlayerData.get_level(skill_id)
	var level_capped: bool = level >= PlayerData.get_level_cap(skill_id)
	var xp_to_next: float = 0.0 if level_capped else maxf(0.0, float(XPTable.xp_for_level(level + 1)) - PlayerData.get_xp(skill_id))
	var next_level_seconds: float = -1.0
	if xp_to_next > 0.0 and xp_per_action > 0.0 and success > 0.0:
		next_level_seconds = maxf(0.0, ceilf(xp_to_next / xp_per_action) / success * effective_interval - elapsed)

	var consumption: Dictionary = {}
	var input_seconds: Dictionary = {}
	var input_stock: Dictionary = {}
	var supply_seconds: float = -1.0
	var limiting_input: String = ""
	var spend_chance: float = 1.0 if bool(action.get("enchant_job", false)) else 1.0 - preservation * (1.0 if per_plot else success)
	for item_id in (action.get("input_items", {}) as Dictionary):
		var units: int = int(action.input_items[item_id])
		if units <= 0:
			continue
		var have: int = BankManager.count_with_variants(str(item_id))
		var use_per_attempt: float = float(units) * spend_chance
		var seconds: float = -1.0
		if have < units:
			seconds = 0.0
		elif use_per_attempt > 0.0:
			# The activity stops when stock cannot cover another full attempt.
			var attempts: float = ceilf(float(have - units + 1) / use_per_attempt)
			seconds = maxf(0.0, attempts * effective_interval - elapsed)
		consumption[item_id] = use_per_attempt * actions_per_hour
		input_seconds[item_id] = seconds
		input_stock[item_id] = have
		if seconds >= 0.0 and (supply_seconds < 0.0 or seconds < supply_seconds):
			supply_seconds = seconds
			limiting_input = str(item_id)

	return {
		"interval": interval,
		"effective_interval": effective_interval,
		"node_overhead": node_overhead,
		"stun_overhead": stun_overhead,
		"preservation_chance": preservation,
		"gp_per_hour": float(action.get("gp_reward", 0)) * (1.0 + _mod(ModifierKeys.GLOBAL_GP_PERCENT, replacements) / 100.0) * success * actions_per_hour,
		"next_unlock": next_unlock(skill_id, xp_per_action * actions_per_hour * success),
		"actions_per_hour": actions_per_hour,
		"xp_per_action": xp_per_action,
		"xp_per_hour": xp_per_action * actions_per_hour * success,
		"success_chance": success,
		"output_per_hour": primary_per_hour,
		"output_name": primary_name,
		"outputs_per_hour": output,
		"consumption_per_hour": consumption,
		"xp_to_next": xp_to_next,
		"level": level,
		"level_capped": level_capped,
		"next_level_seconds": next_level_seconds,
		"supply_seconds": supply_seconds,
		"limiting_input": limiting_input,
		"input_seconds": input_seconds,
		"input_stock": input_stock,
		"per_plot": per_plot,
		"doubling_chance": doubling,
		"flat_bonus": flat_bonus,
		"xp_multiplier": xp_mult,
		"assumptions": assumptions(skill_id, action),
	}

static func _success_chance(skill_id: String, action: Dictionary, replacements: Dictionary = {}) -> float:
	if action.has("perception"):
		var stealth: float = 50.0 + _mod(ModifierKeys.skill_key(skill_id, "stealth"), replacements)
		return clampf(0.5 + (stealth - float(action["perception"])) / 300.0, 0.05, 0.95)
	var c: float = float(action.get("success_chance", 1.0))
	if action.has("success_chance_percent"):
		c += float(action["success_chance_percent"]) / 100.0
	return clampf(c, 0.0, 1.0)

## What the projection deliberately ignores. Shown in the UI so a rate is never over-claimed.
static func assumptions(skill_id: String, action: Dictionary) -> String:
	var notes: Array[String] = ["assumes current rates, no restocking and continuous repeats"]
	if int(action.get("node_hp", 0)) > 0:
		notes.append("includes expected node depletion and respawn (%.1fs)" % float(action.get("respawn_seconds", 3.0)))
	if not (action.get("secondary_outputs", []) as Array).is_empty():
		notes.append("excludes independent bonus drops")
	if not (action.get("pickpocket_loot", []) as Array).is_empty():
		notes.append("pickpocket item chances apply only after success")
	var interval_floor: float = float(action.get("interval_floor", 0.25))
	if ModifierManager.get_interval(skill_id, float(action.get("base_interval", 3.0)), interval_floor) <= interval_floor + 0.0001:
		notes.append("action time is at the %.2fs floor" % interval_floor)
	return "; ".join(notes)

static func level_forecast(est: Dictionary) -> String:
	if bool(est.get("level_capped", false)):
		return "Level %d · cap reached" % int(est.level)
	var seconds: float = float(est.get("next_level_seconds", -1.0))
	if seconds < 0.0:
		return ""
	return "Lv %d → %d in ≈ %s%s" % [
		int(est.level), int(est.level) + 1, UIStyle.fmt_duration(ceilf(seconds)), " per plot" if bool(est.per_plot) else ""]

static func supply_forecast(est: Dictionary) -> String:
	var item_id: String = str(est.get("limiting_input", ""))
	if item_id.is_empty():
		return "Supplies preserved" if not est.get("input_seconds", {}).is_empty() else ""
	var item: String = str(DataLoader.get_item(item_id).get("name", item_id))
	var seconds: float = float(est.supply_seconds)
	if seconds <= 0.0:
		return "Need more %s" % item
	return "%s lasts ≈ %s%s" % [item, UIStyle.fmt_duration(ceilf(seconds)), " per plot" if bool(est.per_plot) else ""]

## Compact one-line projection for dense rows.
static func summary_line(skill_id: String, action_id: String) -> String:
	var est: Dictionary = for_action(skill_id, action_id)
	if est.is_empty():
		return ""
	var parts: Array[String] = [
		"%.2fs" % float(est["interval"]),
		"%s XP" % UIStyle.fmt(float(est["xp_per_action"])),
		"≈ %s XP/h" % UIStyle.fmt(float(est["xp_per_hour"])),
	]
	if float(est.get("output_per_hour", 0.0)) > 0.0:
		parts.append("≈ %s %s/h" % [UIStyle.fmt(float(est["output_per_hour"])), str(est.get("output_name", ""))])
	return "  ·  ".join(parts)

static func next_unlock(skill_id: String, xp_hour: float) -> Dictionary:
	var next: Dictionary = {}
	for action in DataLoader.get_skill_actions(skill_id):
		var level: int = int(action.get("level_required", 1))
		if level > PlayerData.get_level(skill_id) and level <= PlayerData.get_level_cap(skill_id) and (next.is_empty() or level < int(next.level)):
			next = {"name": str(action.get("name", "")), "level": level, "seconds": (float(XPTable.xp_for_level(level)) - PlayerData.get_xp(skill_id)) / maxf(0.001, xp_hour) * 3600.0}
	return next

## Quantities count successful crafts, matching repeat_target. Failures still spend inputs.
static func batch(skill_id: String, action_id: String, quantity: int) -> Dictionary:
	var est: Dictionary = for_action(skill_id, action_id)
	if est.is_empty(): return {}
	quantity = maxi(1, quantity)
	var success: float = maxf(0.001, float(est.success_chance))
	var attempts: float = quantity / success
	var seconds: float = attempts * float(est.effective_interval)
	var inputs: Dictionary = {}
	var outputs: Dictionary = {}
	var bottleneck: String = ""
	var worst_limit: int = 2147483647
	for id in DataLoader.get_action(skill_id, action_id).get("input_items", {}):
		var units: int = int(DataLoader.get_action(skill_id, action_id).input_items[id])
		inputs[id] = float(units) * (attempts - quantity * float(est.preservation_chance))
		var limit: int = int(est.input_stock.get(id, 0)) / maxi(1, units)
		if limit < worst_limit:
			worst_limit = limit
			bottleneck = str(DataLoader.get_item(str(id)).get("name", id))
	for id in est.outputs_per_hour: outputs[id] = float(est.outputs_per_hour[id]) * seconds / 3600.0
	return {"seconds": seconds, "inputs": inputs, "outputs": outputs, "bottleneck": bottleneck, "attempts": attempts, "worst_limit": worst_limit}

static func _mod(key: String, replacements: Dictionary) -> float:
	return ModifierManager.get_modifier(key) if replacements.is_empty() else ModifierManager.projected_modifier(key, replacements)
