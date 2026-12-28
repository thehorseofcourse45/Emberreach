extends Node
## FarmingManager — real-time crop growth (timestamps), so growth continues offline
## with zero extra simulation. Plots: allotment / herb / tree.
##
## Seeds carry a plot_type: allotment crops only take allotment plots and tree saplings only
## take tree plots. Herb seeds (no plot_type) still take any plot, as they always have.
##
## Two entry points reach these plots now: the Farm screen calls plant()/harvest()/clear_plot()
## directly, and the skill's plant_* actions bridge through SkillManager — the action's
## input_items spend the seed, then plant_first_free(consume_from_bank = false) lands it.
## Planting never pays XP; harvesting does. Per-crop mastery (doubling / +1 resource) is
## read at harvest time from the crop's own action, so it works from either entry point.

signal plots_changed()

const METHODS := {
	"balanced": {"name": "Balanced", "survival": 0.0, "yield": 0, "time": 1.0},
	"careful": {"name": "Careful", "survival": 0.20, "yield": 0, "time": 1.15},
	"intensive": {"name": "Intensive", "survival": -0.15, "yield": 35, "time": 1.20}
}
const UPGRADES := [
	{"name": "Cultivated beds", "level": 20, "cost": 5000},
	{"name": "Irrigated beds", "level": 50, "cost": 25000},
	{"name": "Enchanted soil", "level": 90, "cost": 100000}
]

const PLOT_COUNTS := {"allotment": 6, "herb": 6, "tree": 3}

# Array of plot dictionaries: {type, seed_id, planted_unix, grow_seconds, compost, alive, harvested}
var plots: Array = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	if plots.is_empty():
		_build_plots()

func _build_plots() -> void:
	plots.clear()
	for type_id in PLOT_COUNTS.keys():
		for _i in range(PLOT_COUNTS[type_id]):
			plots.append({"type": type_id, "seed_id": "", "planted_unix": 0.0,
				"grow_seconds": 0.0, "compost": 0, "alive": true, "harvested": false})

# =========================================================================
#  Seed / action helpers
# =========================================================================

## plant_garum_herb -> garum_herb_seed; anything else names no seed.
func seed_id_for_action(action_id: String) -> String:
	if not action_id.begins_with("plant_"):
		return ""
	return action_id.trim_prefix("plant_") + "_seed"

## garum_herb_seed -> plant_garum_herb; anything else grows under no action.
func action_id_for_seed(seed_id: String) -> String:
	if not seed_id.ends_with("_seed"):
		return ""
	return "plant_" + seed_id.trim_suffix("_seed")

## The crop's own level gate, read from its plant action (0 when there is no action).
func plant_level(seed_id: String) -> int:
	return int(DataLoader.get_action("farming", action_id_for_seed(seed_id)).get("level_required", 0))

## The plot type a seed needs, or "" for a herb seed that grows anywhere.
func seed_plot_type(seed_id: String) -> String:
	var t: String = str(DataLoader.get_item(seed_id).get("plot_type", ""))
	return "" if t == "herb" else t

## Whether plot `index` is empty and of a type this seed grows in.
func accepts(index: int, seed_id: String) -> bool:
	if index < 0 or index >= plots.size() or str(plots[index]["seed_id"]) != "":
		return false
	var need: String = seed_plot_type(seed_id)
	return need == "" or str(plots[index]["type"]) == need

func has_free_plot(seed_id: String = "") -> bool:
	return free_plot_count(seed_id) > 0

## Empty plots, or with a seed id only the empty plots that seed can go in.
func free_plot_count(seed_id: String = "") -> int:
	var n: int = 0
	for i in range(plots.size()):
		if str(plots[i]["seed_id"]) == "" and (seed_id == "" or accepts(i, seed_id)):
			n += 1
	return n

## Growth time after crop-speed bonuses (farming_interval_percent), capped at half the base.
func grow_seconds_for(seed_id: String) -> float:
	var base: float = float(DataLoader.get_item(seed_id).get("grow_seconds", 3600))
	var pct: float = clampf(ModifierManager.get_modifier(ModifierKeys.skill_key("farming", ModifierKeys.SUFFIX_INTERVAL_PERCENT)), 0.0, 50.0)
	return base * (1.0 - pct / 100.0)

func ready_count() -> int:
	var n: int = 0
	for i in range(plots.size()):
		if is_ready(i):
			n += 1
	return n

# =========================================================================
#  Actions
# =========================================================================

## Plant a seed into a specific plot. `consume_from_bank` is false only for the skill-tab
## bridge, where the seed was already paid through the action's input_items.
func plant(index: int, seed_id: String, consume_from_bank: bool = true) -> bool:
	if index < 0 or index >= plots.size():
		return false
	var plot: Dictionary = plots[index]
	if plot["seed_id"] != "" or not accepts(index, seed_id):
		return false
	var seed_data: Dictionary = DataLoader.get_item(seed_id)
	if seed_data.is_empty() or seed_data.get("item_type", "") != "seed":
		return false
	var need: int = plant_level(seed_id)
	if need > 0 and PlayerData.get_level("farming") < need:
		return false
	if consume_from_bank and not BankManager.remove_item(seed_id, 1):
		return false
	_occupy(index, seed_id)
	plots_changed.emit()
	return true

func _occupy(index: int, seed_id: String) -> void:
	var plot: Dictionary = plots[index]
	var preview: Dictionary = planting_preview(index, seed_id)
	plot["crop_yield_bonus"] = int(preview.yield_bonus)
	plot["crop_survival"] = float(preview.survival)
	plot["seed_id"] = seed_id
	plot["planted_unix"] = Time.get_unix_time_from_system()
	plot["grow_seconds"] = float(preview.seconds)
	plot["harvested"] = false
	plot["alive"] = _rng.randf() <= float(preview.survival)

## First empty plot this seed can grow in wins. Returns the plot index, or -1 when nothing was plantable.
func plant_first_free(seed_id: String, consume_from_bank: bool = true) -> int:
	for i in range(plots.size()):
		if accepts(i, seed_id):
			if plant(i, seed_id, consume_from_bank):
				return i
			return -1
	return -1

func apply_manure(plot_index: int) -> bool:
	if plot_index < 0 or plot_index >= plots.size() or str(plots[plot_index].seed_id) != "" or bool(plots[plot_index].get("manure", false)) or not BankManager.has_item("ranch_manure", 1):
		return false
	BankManager.remove_item("ranch_manure", 1)
	plots[plot_index]["manure"] = true
	plots_changed.emit()
	return true

func apply_compost(plot_index: int) -> bool:
	if plot_index < 0 or plot_index >= plots.size():
		return false
	if str(plots[plot_index].seed_id) != "" or int(plots[plot_index].compost) >= 5: return false
	if not BankManager.has_item("compost", 1):
		return false
	BankManager.remove_item("compost", 1)
	plots[plot_index]["compost"] = int(plots[plot_index]["compost"]) + 1
	plots_changed.emit()
	return true

func is_ready(plot_index: int, at_time: float = 0.0) -> bool:
	if plot_index < 0 or plot_index >= plots.size():
		return false
	var p: Dictionary = plots[plot_index]
	if p["seed_id"] == "" or not p["alive"]:
		return false
	return (at_time if at_time > 0 else Time.get_unix_time_from_system()) >= float(p["planted_unix"]) + float(p["grow_seconds"])

## A crop that failed its survival roll stays on the plot until explicitly cleared.
func clear_plot(plot_index: int) -> bool:
	if plot_index < 0 or plot_index >= plots.size():
		return false
	var p: Dictionary = plots[plot_index]
	if p["seed_id"] == "" or p["alive"]:
		return false
	p["seed_id"] = ""
	p["planted_unix"] = 0.0
	p["grow_seconds"] = 0.0
	p["compost"] = 0
	p["manure"] = false
	p["alive"] = true
	p["harvested"] = false
	plots_changed.emit()
	return true

## Per-crop mastery bonuses, summed the way update_item_mastery_source sums them for an
## active action — but computed at harvest time from the crop's own mastery.
func _crop_mastery_bonus(action_id: String) -> Dictionary:
	var unlocks: Dictionary = DataLoader.get_skill("farming").get("mastery_unlocks", {})
	var lvl: int = MasteryManager.get_level("farming", action_id)
	var doubling: float = 0.0
	var flat: int = 0
	for threshold in unlocks.keys():
		if lvl >= int(threshold):
			var mods: Dictionary = unlocks[threshold]
			doubling += float(mods.get("farming_doubling_percent", 0.0))
			flat += int(mods.get("farming_resource_flat", 0))
	return {"doubling": doubling, "flat": flat}

func harvest(plot_index: int, player_modifiers: bool = true, at_time: float = 0.0) -> Dictionary:
	if not is_ready(plot_index, at_time):
		return {}
	var p: Dictionary = plots[plot_index]
	var seed_data: Dictionary = DataLoader.get_item(p["seed_id"])
	var action_id: String = action_id_for_seed(str(p["seed_id"]))
	var bonus: Dictionary = _crop_mastery_bonus(action_id) if player_modifiers else {"flat": 0, "doubling": 0.0}
	var yield_qty: int = maxi(1, _rng.randi_range(int(seed_data.get("min_yield", 1)), int(seed_data.get("max_yield", 3))) + int(bonus["flat"]))
	var yield_pct: int = int(p.get("crop_yield_bonus", 10 if bool(p.get("manure", false)) else 0))
	var extra: float = float(yield_qty) * float(yield_pct) / 100.0
	yield_qty += floori(extra) + (1 if _rng.randf() < fmod(extra, 1.0) else 0)
	# Per-unit doubling, mirroring SkillManager._produce_outputs.
	var total: int = 0
	for _i in range(yield_qty):
		total += 2 if _rng.randf() * 100.0 < float(bonus["doubling"]) else 1
	var out_item: String = seed_data.get("product_item", "")
	if out_item != "" and total > 0:
		BankManager.add_item(out_item, total)
		SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, out_item, float(total))
	var extras: Dictionary = {}
	for drop in DataLoader.get_action("farming", action_id).get("secondary_outputs", []):
		if _rng.randf() < float(drop.chance):
			var id: String = str(drop.item_id)
			var count: int = _rng.randi_range(int(drop.min_qty), int(drop.max_qty))
			BankManager.add_item_guaranteed(id, count)
			extras[id] = count
			SimulationMode.bump(SimulationMode.BUCKET_ITEMS_PRODUCED, id, float(count))
	var xp: float = float(seed_data.get("harvest_xp", 0.0)) * (ModifierManager.get_skill_xp_multiplier("farming") if player_modifiers else 1.0)
	if xp > 0.0:
		PlayerData.add_xp("farming", xp)
	MasteryManager.add_mastery_xp("farming", action_id, float(p["grow_seconds"]) / 3600.0, 0.0)
	p["last_seed"] = str(p["seed_id"])
	p["seed_id"] = ""
	p["harvested"] = true
	p["manure"] = false
	p["compost"] = 0   # compost is spent by the crop it fed, like manure
	plots_changed.emit()
	return {"item_id": out_item, "quantity": total, "xp": xp, "extras": extras}

## One pass over every plot; returns {plots, items, xp} covering only the ready crops.
func harvest_all() -> Dictionary:
	var out: Dictionary = {"plots": 0, "items": {}, "xp": 0.0}
	for i in range(plots.size()):
		if not is_ready(i):
			continue
		var res: Dictionary = harvest(i)
		if res.is_empty():
			continue
		out["plots"] = int(out["plots"]) + 1
		out["xp"] = float(out["xp"]) + float(res.get("xp", 0.0))
		for id in res.extras:
			out.items[id] = int(out.items.get(id, 0)) + int(res.extras[id])
		var item_id: String = str(res.get("item_id", ""))
		if item_id != "":
			out["items"][item_id] = int(out["items"].get(item_id, 0)) + int(res.get("quantity", 0))
	return out

## Growth is time-based, so offline advancement only needs to detect newly-ready plots.
func advance_offline(_elapsed: float) -> int:
	return ready_count()

func serialize() -> Dictionary:
	return {"plots": plots}

func deserialize(d: Dictionary) -> void:
	var saved: Variant = d.get("plots", [])
	plots = []
	if typeof(saved) == TYPE_ARRAY:
		for p in saved:
			if typeof(p) == TYPE_DICTIONARY and (p as Dictionary).has("seed_id"):
				p["upgrade"] = clampi(int(p.get("upgrade", 0)), 0, UPGRADES.size())
				if not METHODS.has(str(p.get("method", "balanced"))): p["method"] = "balanced"
				plots.append(p)
	if plots.is_empty():
		_build_plots()

func set_method(index: int, method: String) -> bool:
	if index < 0 or index >= plots.size() or not METHODS.has(method) or str(plots[index].seed_id) != "": return false
	plots[index]["method"] = method
	plots_changed.emit()
	return true

func upgrade_plot(index: int) -> bool:
	if index < 0 or index >= plots.size() or str(plots[index].seed_id) != "": return false
	var tier: int = int(plots[index].get("upgrade", 0))
	if tier >= UPGRADES.size(): return false
	var next: Dictionary = UPGRADES[tier]
	if PlayerData.get_level("farming") < int(next.level) or not PlayerData.spend_gp(float(next.cost)): return false
	plots[index]["upgrade"] = tier + 1
	plots_changed.emit()
	return true

func planting_preview(plot_index: int, seed_id: String) -> Dictionary:
	if plot_index < 0 or plot_index >= plots.size(): return {}
	var seed: Dictionary = DataLoader.get_item(seed_id)
	var plot: Dictionary = plots[plot_index]
	var method: Dictionary = METHODS[str(plot.get("method", "balanced"))]
	var tier: int = int(plot.get("upgrade", 0))
	var rotated: bool = str(plot.get("last_seed", "")) != "" and str(plot.last_seed) != seed_id
	var survival: float = float(seed.get("base_survival", 0.5)) + int(plot.compost) * 0.1
	survival += (0.25 if bool(plot.get("manure", false)) else 0.0) + float(method.survival) + tier * 0.05 + (0.10 if rotated else 0.0)
	var yield_bonus: int = (10 if bool(plot.get("manure", false)) else 0) + int(method["yield"]) + tier * 10 + (15 if rotated else 0)
	return {"survival": clampf(survival, 0, 1), "seconds": grow_seconds_for(seed_id) * float(method.time) * (1.0 - tier * 0.05), "yield_bonus": yield_bonus, "rotated": rotated}

func harvest_replant(plot_index: int) -> bool:
	if not is_ready(plot_index): return false
	var seed: String = str(plots[plot_index].seed_id)
	if harvest(plot_index).is_empty(): return false
	return plant(plot_index, seed)
