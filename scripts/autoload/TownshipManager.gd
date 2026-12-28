extends Node
## TownshipManager — Emberreach's settlement simulation.
##
## The settlement is a self-contained economy: it produces its own stores on real elapsed time
## (one tick per hour, online or offline) and spends those stores on structures that feed the
## main game's bottlenecks. It never meters progress behind a second grind — every structure
## either produces a resource another system consumes, raises storage, or unlocks a convenience.
##
## Production for offline time is applied from elapsed seconds, not from rendered frames, so a
## closed game and an open game advance the settlement identically.

const SECONDS_PER_TICK: float = 3600.0
const DEFAULT_LOCATION := "emberreach"
const LOCATIONS := {
	"emberreach": {"name": "City of Emberreach", "art": "town.webp", "icon": "township_building_homes", "role": "Homes, trade and civic life"},
	"valley": {"name": "Willowmere Valley", "art": "valley.webp", "icon": "township_building_farm", "role": "Timber, farms and arcane study"},
	"mountain": {"name": "Greyharrow Peaks", "art": "mountain.webp", "icon": "township_building_mine", "role": "Quarrying, smelting and workshops"},
	"pass": {"name": "Ashwatch Pass", "art": "pass.webp", "icon": "military_fortress", "role": "Training and expedition supplies"},
	"harbor": {"name": "Cinderwake Harbor", "art": "harbor.webp", "icon": "township_building_tide_docks", "role": "Coastal trade and expedition freight"},
	"marsh": {"name": "Lanternfen", "art": "marsh.webp", "icon": "township_building_lantern_causeway", "role": "Marsh herbs and lantern-lit pilgrim routes"},
}
## Population is 4–24 in this town; each resident supplies hourly skill XP.
const XP_PER_RESIDENT: float = 2500.0
## Every level of a non-housing structure also adds hourly XP, so the whole town levels the
## skill: a fully built settlement earns about 130k XP/h instead of stalling at 60k from Homes.
const XP_PER_STRUCTURE_LEVEL: float = 1500.0
const CATEGORY: String = "township"
const DEFAULT_MAX_LEVEL: int = 5
## The Schoolhouse pays its studied skill this much XP per level per tick (before that skill's XP bonuses).
const SCHOOL_ID: String = "township_building_school"
const XP_PER_SCHOOL_LEVEL: float = 4000.0

## Every resource the settlement can hold. Population is deliberately NOT here: it is a gate
## (a derived count), not a spendable store, and the panel shows it separately.
const ALL_RESOURCES: Array[String] = [
	"wood", "stone", "metal", "food",
	"goods", "reagents", "drills", "supplies",
	"faith", "astral_dust",
]

const RESOURCE_NAMES: Dictionary = {
	"wood": "Timber",
	"stone": "Stone",
	"metal": "Metal",
	"food": "Provisions",
	"goods": "Trade Goods",
	"reagents": "Reagents",
	"drills": "Drill Hours",
	"supplies": "Expedition Supplies",
	"faith": "Faith",
	"astral_dust": "Astral Dust",
	"population": "Residents",
}

## What each resource is FOR, so a store is never a mystery number on a dashboard.
const RESOURCE_ROLES: Dictionary = {
	"wood": "Construction & Kilncraft",
	"stone": "Construction & monuments",
	"metal": "Forgecraft inputs",
	"food": "Population & crates",
	"goods": "Trader crates",
	"reagents": "Apothecary inputs",
	"drills": "Huntsman coins (trader)",
	"supplies": "Combat draughts (trader)",
	"faith": "Devotion points (trader)",
	"astral_dust": "Sifted into Starreading dust",
	"population": "Gates larger structures",
}

var resources: Dictionary = {}
var buildings: Dictionary = {}       # building_id -> level
var population: int = 0
var worship: String = ""
var study: String = ""
var _specializations: Dictionary = {}
## Legacy single-selection field for existing callers and older readers.
var specialization: String:
	get:
		return "" if _specializations.is_empty() else str(_specializations.values()[0])
var _tick_accumulator: float = 0.0

func _ready() -> void:
	_reset_resources()
	EventBus.game_loaded.connect(_reregister_modifiers)

func _process(delta: float) -> void:
	if GameManager.is_paused or OfflineProgression.is_running or SimulationMode.is_silent(): return
	_tick_accumulator += delta / maxf(0.001, Engine.time_scale)
	while _tick_accumulator >= SECONDS_PER_TICK:
		_tick_accumulator -= SECONDS_PER_TICK
		produce_tick()

func _reset_resources() -> void:
	for res_id in ALL_RESOURCES:
		if not resources.has(res_id):
			resources[res_id] = 0.0

# =========================================================================
#  Queries used by the UI and by goals
# =========================================================================

func buildings_data() -> Dictionary:
	return DataLoader.township_buildings

func location_of(definition: Dictionary) -> String:
	var id: String = str(definition.get("location", DEFAULT_LOCATION))
	return id if LOCATIONS.has(id) else DEFAULT_LOCATION


func specialization_at(location: String) -> String:
	return str(_specializations.get(location, ""))


func resource_name(res_id: String) -> String:
	return str(RESOURCE_NAMES.get(res_id, res_id.capitalize()))

func resource_role(res_id: String) -> String:
	return str(RESOURCE_ROLES.get(res_id, ""))

func max_level_of(building_id: String) -> int:
	return int(buildings_data().get(building_id, {}).get("max_level", DEFAULT_MAX_LEVEL))

func level_of(building_id: String) -> int:
	return int(buildings.get(building_id, 0))

func is_max_level(building_id: String) -> bool:
	return level_of(building_id) >= max_level_of(building_id)

## Total hourly output of one resource across every structure. This is the number the panel
## shows next to the store, so the settlement's rate is never implied.
func production_per_hour(res_id: String) -> float:
	var total: float = 0.0
	for building_id in buildings.keys():
		var def: Dictionary = buildings_data().get(building_id, {})
		var per_level: float = float((def.get("production", {}) as Dictionary).get(res_id, 0.0))
		total += per_level * float(level_of(str(building_id)))
	return total * _specialization_production_multiplier(res_id)

func _specialization_production_multiplier(res_id: String) -> float:
	var bonus := 0.0
	for id in _specializations.values():
		var spec: Dictionary = DataLoader.settlement_specializations[id]
		bonus += float((spec.get("production_bonus", {}) as Dictionary).get(res_id, 0.0))
	return 1.0 + bonus / 100.0

func specialization_blocker(spec_id: String) -> String:
	var spec: Dictionary = DataLoader.settlement_specializations.get(spec_id, {})
	if spec.is_empty():
		return "Unknown specialization"
	if specialization_at(location_of(spec)) == spec_id:
		return "Already selected"
	if PlayerData.get_level("township") < int(spec.get("requires_level", 20)):
		return "Requires Township %d" % int(spec.get("requires_level", 20))
	if PlayerData.gp < float(spec.get("gp_cost", 0)):
		return "Not enough gold"
	for res_id in (spec.get("store_cost", {}) as Dictionary):
		if float(resources.get(res_id, 0.0)) < float(spec.store_cost[res_id]):
			return "Needs %s" % resource_name(str(res_id))
	return ""

## Each location can adopt a specialization by paying its full cost.
func choose_specialization(spec_id: String) -> bool:
	var blocker: String = specialization_blocker(spec_id)
	if blocker != "":
		EventBus.notify("Cannot specialize: " + blocker, "warn")
		return false
	var spec: Dictionary = DataLoader.settlement_specializations[spec_id]
	for res_id in (spec.get("store_cost", {}) as Dictionary):
		resources[res_id] = float(resources.get(res_id, 0.0)) - float(spec.store_cost[res_id])
	PlayerData.spend_gp(float(spec.get("gp_cost", 0)))
	_specializations[location_of(spec)] = spec_id
	_reregister_modifiers()
	EventBus.notify("%s adopted %s." % [LOCATIONS[location_of(spec)].name, spec.get("name", spec_id)], "success")
	EventBus.state_refreshed.emit()
	return true

## Cost of the NEXT level of a structure, grown by `cost_growth` per level already built.
func scaled_cost(building_id: String) -> Dictionary:
	var def: Dictionary = buildings_data().get(building_id, {})
	if def.is_empty():
		return {}
	var base: Dictionary = def.get("cost", {})
	var growth: float = float(def.get("cost_growth", 1.0))
	var level: int = level_of(building_id)
	var factor: float = pow(maxf(growth, 1.0), float(level))
	var out: Dictionary = {}
	for res_id in base.keys():
		out[str(res_id)] = maxf(1.0, ceil(float(base[res_id]) * factor))
	return out

func can_build(building_id: String) -> Dictionary:
	if not buildings_data().has(building_id):
		return {"ok": false, "reason": "Unknown structure"}
	if is_max_level(building_id):
		return {"ok": false, "reason": "Fully built"}
	var def: Dictionary = buildings_data()[building_id]
	for skill_id in def.get("requires", {}):
		if PlayerData.get_level(str(skill_id)) < int(def.requires[skill_id]):
			return {"ok": false, "reason": "Reach %s %d" % [DataLoader.get_skill(str(skill_id)).get("name", skill_id), int(def.requires[skill_id])]}
	for item_id in project_item_cost(building_id):
		if not BankManager.has_item(str(item_id), int(project_item_cost(building_id)[item_id])):
			return {"ok": false, "reason": "Needs %s" % DataLoader.get_item(str(item_id)).get("name", item_id)}
	if PlayerData.gp < project_gp_cost(building_id):
		return {"ok": false, "reason": "Not enough gold"}
	var cost: Dictionary = scaled_cost(building_id)
	for res_id in cost.keys():
		var have: float = float(resources.get(res_id, 0.0))
		if have < float(cost[res_id]):
			return {"ok": false, "reason": "Not enough %s (%s / %s)" % [
				resource_name(str(res_id)), UIStyle.fmt(have), UIStyle.fmt(float(cost[res_id]))]}
	return {"ok": true, "reason": ""}

func seconds_to_next_tick() -> float:
	return maxf(0.0, SECONDS_PER_TICK - _tick_accumulator)

func total_stored() -> float:
	var total: float = 0.0
	for res_id in ALL_RESOURCES:
		total += float(resources.get(res_id, 0.0))
	return total

# =========================================================================
#  Production
# =========================================================================

func produce_tick() -> void:
	for building_id in buildings.keys():
		var def: Dictionary = buildings_data().get(building_id, {})
		var production: Dictionary = def.get("production", {})
		for res in production.keys():
			if str(res) == "population":
				continue   # population is derived, never stored as a spendable resource
			resources[str(res)] = float(resources.get(str(res), 0.0)) \
				+ float(production[res]) * float(level_of(str(building_id))) * _specialization_production_multiplier(str(res))
	population = int(productions_population())
	var xp: float = xp_per_hour()
	if xp > 0.0:
		PlayerData.add_xp("township", xp)
	PlayerData.add_xp(study, study_xp_per_hour())   # add_xp ignores "" and non-positive amounts

func xp_per_hour() -> float:
	var structure_levels: int = 0
	for building_id in buildings.keys():
		var def: Dictionary = buildings_data().get(building_id, {})
		if int((def.get("production", {}) as Dictionary).get("population", 0)) <= 0:
			structure_levels += level_of(str(building_id))
	var production_xp: float = float(productions_population()) * XP_PER_RESIDENT + float(structure_levels) * XP_PER_STRUCTURE_LEVEL
	# Ramp early payouts while keeping every building upgrade valuable.
	return production_xp * _progression_factor() * ModifierManager.get_skill_xp_multiplier("township")

func _progression_factor() -> float:
	var development: float = clampf(float(PlayerData.get_level("township") - 1) / 74.0, 0.0, 1.0)
	return 0.015 + 0.985 * pow(development, 1.5)

func _trade_xp(skill_id: String, amount: float) -> float:
	return amount * (_progression_factor() if skill_id == "township" else 1.0) * ModifierManager.get_skill_xp_multiplier(skill_id)

func productions_population() -> int:
	var pop: int = 0
	for building_id in buildings.keys():
		var def: Dictionary = buildings_data().get(building_id, {})
		pop += int((def.get("production", {}) as Dictionary).get("population", 0)) * level_of(str(building_id))
	return pop

# =========================================================================
#  Build
# =========================================================================

func build(building_id: String) -> bool:
	var def: Dictionary = buildings_data().get(building_id, {})
	if def.is_empty():
		EventBus.notify("Unknown structure.", "warn")
		return false
	if is_max_level(building_id):
		EventBus.notify("%s is already fully built." % def.get("name", building_id), "info")
		return false
	# One validation pass on the SAME numbers the panel displayed, then one atomic spend.
	var check: Dictionary = can_build(building_id)
	if not bool(check["ok"]):
		EventBus.notify("Cannot build: %s" % str(check["reason"]), "warn")
		return false
	var cost: Dictionary = scaled_cost(building_id)
	for res in cost.keys():
		resources[res] = float(resources.get(res, 0.0)) - float(cost[res])
	for item_id in project_item_cost(building_id):
		BankManager.remove_item(str(item_id), int(project_item_cost(building_id)[item_id]))
	PlayerData.spend_gp(project_gp_cost(building_id))
	buildings[building_id] = level_of(building_id) + 1
	PlayerData.add_xp("township", 25.0 * float(level_of(building_id)) * ModifierManager.get_skill_xp_multiplier("township"))
	population = int(productions_population())
	_reregister_modifiers()
	ProgressTracker.record_building(building_id)
	EventBus.notify("Built %s (level %d)." % [def.get("name", building_id), level_of(building_id)], "success")
	EventBus.state_refreshed.emit()
	EventBus.activity_changed.emit()
	return true

## A structure's "modifiers" in shop_township.json are what its "Unlocks:" line promises,
## granted once per level built (the Storehouse's storage stacks, the Workshop's Artifice
## preservation, ...). Derived state: re-registered from the levels on build and on load.
func _reregister_modifiers() -> void:
	for building_id in buildings_data().keys():
		ModifierManager.unregister("%s:%s" % [CATEGORY, building_id])
		var mods: Dictionary = buildings_data()[building_id].get("modifiers", {})
		var level: int = level_of(str(building_id))
		if mods.is_empty() or level <= 0:
			continue
		var scaled: Dictionary = {}
		for key in mods.keys():
			scaled[str(key)] = float(mods[key]) * float(level)
		ModifierManager.register("%s:%s" % [CATEGORY, building_id], scaled, CATEGORY,
			"%s (level %d)" % [str(buildings_data()[building_id].get("name", building_id)), level])
	_apply_worship()
	_apply_specialization()

func _apply_specialization() -> void:
	ModifierManager.unregister("township:specialization")
	for location in LOCATIONS:
		var source := "township:specialization:" + str(location)
		ModifierManager.unregister(source)
		var id := specialization_at(location)
		var spec: Dictionary = DataLoader.settlement_specializations.get(id, {})
		if not (spec.get("modifiers", {}) as Dictionary).is_empty():
			ModifierManager.register(source, spec.modifiers, CATEGORY,
				"%s: %s" % [LOCATIONS[location].name, spec.get("name", id)])

# =========================================================================
#  Offline
# =========================================================================

## Advance the settlement by `elapsed` real seconds. Returns the number of full ticks applied.
func advance_offline(elapsed: float) -> int:
	if elapsed <= 0.0:
		return 0
	_tick_accumulator += elapsed
	var ticks: int = int(floor(_tick_accumulator / SECONDS_PER_TICK))
	if ticks <= 0:
		return 0
	_tick_accumulator -= float(ticks) * SECONDS_PER_TICK
	for _i in range(ticks):
		produce_tick()
	return ticks

# =========================================================================
#  Trader & worship
# =========================================================================

# =========================================================================
#  Trader — what gives the settlement's stores a purpose
# =========================================================================

## Every offer the settlement can fulfil, in catalogue order.
func offers() -> Array:
	var out: Array = []
	for offer_id in DataLoader.trader.keys():
		var offer: Variant = DataLoader.trader[offer_id]
		if typeof(offer) == TYPE_DICTIONARY and _trade_quest_ready(offer):
			out.append(offer)
	return out

func _trade_quest_ready(offer: Dictionary) -> bool:
	var required := str(offer.get("requires_quest", ""))
	return required == "" or Quests.is_claimed(required)

## A trader offer needs the structure that produces its goods, then the stores themselves.
func can_trade(offer_id: String) -> Dictionary:
	var offer: Dictionary = DataLoader.trader.get(offer_id, {})
	if offer.is_empty():
		return {"ok": false, "reason": "Unknown offer"}
	if not _trade_quest_ready(offer):
		var quest: String = str(offer.requires_quest)
		return {"ok": false, "reason": "Complete %s" % Quests.get_quest(quest).get("name", quest)}
	var required: String = str(offer.get("requires_building", ""))
	if required != "" and level_of(required) <= 0:
		return {"ok": false, "reason": "Requires a %s" % str(buildings_data().get(required, {}).get("name", required))}
	for res_id in (offer.get("cost", {}) as Dictionary).keys():
		var have: float = float(resources.get(res_id, 0.0))
		var need: float = float(offer["cost"][res_id])
		if have < need:
			return {"ok": false, "reason": "Not enough %s (%s / %s)" % [
				resource_name(str(res_id)), UIStyle.fmt(have), UIStyle.fmt(need)]}
	return {"ok": true, "reason": ""}

## Spend the stores and grant the reward. Validates first, so a shortfall never half-pays.
func trade_offer(offer_id: String) -> Dictionary:
	var offer: Dictionary = DataLoader.trader.get(offer_id, {})
	if offer.is_empty():
		return {"ok": false, "reason": "Unknown offer", "granted": ""}
	var check: Dictionary = can_trade(offer_id)
	if not bool(check["ok"]):
		return {"ok": false, "reason": str(check["reason"]), "granted": ""}
	for res_id in (offer.get("cost", {}) as Dictionary).keys():
		resources[str(res_id)] = float(resources.get(str(res_id), 0.0)) - float(offer["cost"][res_id])
	var granted: Array[String] = []
	for item_id in (offer.get("grant_items", {}) as Dictionary).keys():
		var qty: int = int(offer["grant_items"][item_id])
		BankManager.add_item_guaranteed(str(item_id), qty)
		granted.append("%s ×%d" % [DataLoader.get_item(str(item_id)).get("name", item_id), qty])
	for currency in (offer.get("grant_currency", {}) as Dictionary).keys():
		var amount: float = float(offer["grant_currency"][currency])
		match str(currency):
			"gp":
				PlayerData.add_gp(amount)
				granted.append("%s GP" % UIStyle.fmt(amount))
			"prayer_points":
				PlayerData.add_prayer_points(amount)
				granted.append("%s Devotion points" % UIStyle.fmt(amount))
			"slayer_coins":
				PlayerData.add_slayer_coins(amount)
				granted.append("%s Huntsman coins" % UIStyle.fmt(amount))
	for skill_id in (offer.get("grant_xp", {}) as Dictionary).keys():
		var xp: float = _trade_xp(str(skill_id), float(offer["grant_xp"][skill_id]))
		PlayerData.add_xp(str(skill_id), xp)
		granted.append("%s %s XP" % [UIStyle.fmt(xp), str(DataLoader.skills.get(skill_id, {}).get("name", skill_id))])
	EventBus.notify("Traded: %s" % ", ".join(granted), "success")
	EventBus.state_refreshed.emit()
	return {"ok": true, "reason": "", "granted": ", ".join(granted)}

## Human-readable summary of what an offer gives, for the panel and for goal hints.
func describe_offer(offer: Dictionary) -> String:
	var parts: Array[String] = []
	for item_id in (offer.get("grant_items", {}) as Dictionary).keys():
		parts.append("%s ×%d" % [DataLoader.get_item(str(item_id)).get("name", item_id),
			int(offer["grant_items"][item_id])])
	for currency in (offer.get("grant_currency", {}) as Dictionary).keys():
		parts.append("%s %s" % [UIStyle.fmt(float(offer["grant_currency"][currency])),
			str(currency).replace("_", " ")])
	for skill_id in (offer.get("grant_xp", {}) as Dictionary).keys():
		parts.append("%s %s XP" % [UIStyle.fmt(_trade_xp(str(skill_id), float(offer["grant_xp"][skill_id]))),
			str(DataLoader.skills.get(skill_id, {}).get("name", skill_id))])
	return ", ".join(parts) if not parts.is_empty() else "Nothing"

## The Schoolhouse: residents study one non-combat skill and pay it XP every tick.
func study_options() -> Array[String]:
	var out: Array[String] = []
	for id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(id).get("type", "")) in ["gathering", "artisan", "processing"]:
			out.append(str(id))
	return out

func study_xp_per_hour() -> float:
	if study == "":
		return 0.0
	var study_budget: float = 50.0 * float(level_of(SCHOOL_ID)) * pow(1.0 + float(PlayerData.get_level(study) - 1) / 5.0, 2.0)
	return minf(float(level_of(SCHOOL_ID)) * XP_PER_SCHOOL_LEVEL, study_budget) * ModifierManager.get_skill_xp_multiplier(study)

func set_study(skill_id: String) -> void:
	study = skill_id if study_options().has(skill_id) else ""
	EventBus.state_refreshed.emit()

## Patrons live in data/worship.json. An unknown id clears the patron rather than saving junk.
func set_worship(god_id: String) -> void:
	worship = god_id if DataLoader.worship.has(god_id) else ""
	_apply_worship()
	EventBus.state_refreshed.emit()

## The blessing is granted per Shrine level, so it is re-applied whenever buildings change.
func _apply_worship() -> void:
	ModifierManager.unregister("%s:worship" % CATEGORY)
	var shrine: int = level_of("township_building_temple")
	var patron: Dictionary = DataLoader.worship.get(worship, {})
	if shrine <= 0 or patron.is_empty():
		return
	var scaled: Dictionary = {}
	for key in (patron.get("modifiers", {}) as Dictionary).keys():
		scaled[str(key)] = float(patron["modifiers"][key]) * float(shrine)
	ModifierManager.register("%s:worship" % CATEGORY, scaled, CATEGORY,
		"Worship: %s (Shrine %d)" % [str(patron.get("name", worship)), shrine])

# =========================================================================
#  Persistence
# =========================================================================

func serialize() -> Dictionary:
	return {
		"resources": resources,
		"buildings": buildings,
		"population": population,
		"worship": worship,
		"study": study,
		"specialization": specialization,
		"specializations": _specializations.duplicate(),
		"tick_accumulator": _tick_accumulator,
	}

func deserialize(d: Dictionary) -> void:
	_reset_resources()
	var src: Variant = d.get("resources", {})
	if typeof(src) == TYPE_DICTIONARY:
		for res_id in (src as Dictionary).keys():
			var v: float = float((src as Dictionary)[res_id])
			resources[str(res_id)] = v if is_finite(v) and v >= 0.0 else 0.0
	buildings = {}
	var bid_src: Variant = d.get("buildings", {})
	if typeof(bid_src) == TYPE_DICTIONARY:
		for building_id in (bid_src as Dictionary).keys():
			var level: int = int((bid_src as Dictionary)[building_id])
			if level > 0 and DataLoader.township_buildings.has(str(building_id)):
				buildings[str(building_id)] = mini(level, max_level_of(str(building_id)))
	population = int(productions_population())
	var saved_patron: String = str(d.get("worship", ""))
	worship = saved_patron if DataLoader.worship.has(saved_patron) else ""
	var acc: float = float(d.get("tick_accumulator", 0.0))
	_tick_accumulator = clampf(acc, 0.0, SECONDS_PER_TICK) if is_finite(acc) else 0.0
	study = str(d.get("study", ""))
	if not study_options().has(study):
		study = ""
	_restore_specializations(d)
	_reregister_modifiers()   # also applies the patron


func _restore_specializations(data: Dictionary) -> void:
	_specializations.clear()
	var saved: Variant = data.get("specializations")
	if saved is Dictionary:
		for location in saved:
			var id := str(saved[location])
			var spec: Dictionary = DataLoader.settlement_specializations.get(id, {})
			if not spec.is_empty() and location_of(spec) == location:
				_specializations[location] = id
		return
	var legacy_id := str(data.get("specialization", ""))
	var legacy: Dictionary = DataLoader.settlement_specializations.get(legacy_id, {})
	if not legacy.is_empty():
		_specializations[location_of(legacy)] = legacy_id

func build_preview(building_id: String) -> Dictionary:
	var cost: Dictionary = scaled_cost(building_id)
	var wait: float = 0
	var bottleneck: String = "none"
	var payoff: float = 0
	var output: Dictionary = buildings_data().get(building_id, {}).get("production", {})
	for id in cost:
		var deficit: float = maxf(0.0, float(cost[id]) - float(resources.get(id, 0)))
		var hours: float = deficit / production_per_hour(str(id)) if production_per_hour(str(id)) > 0 else (INF if deficit > 0 else 0.0)
		if hours > wait: wait = hours; bottleneck = resource_name(str(id))
		if float(output.get(id, 0)) > 0: payoff = maxf(payoff, float(cost[id]) / float(output[id]))
	return {"wait_hours": wait, "bottleneck": bottleneck, "payoff_hours": payoff, "affordable": bool(can_build(building_id).ok)}

## Wonder materials scale alongside the displayed settlement cost.
func project_item_cost(building_id: String) -> Dictionary:
	var def: Dictionary = buildings_data().get(building_id, {})
	var out: Dictionary = {}
	var factor: float = pow(float(def.get("cost_growth", 1.0)), level_of(building_id))
	for id in def.get("project_items", {}):
		out[str(id)] = ceili(float(def.project_items[id]) * factor)
	if level_of(building_id) == max_level_of(building_id) - 1:
		for id in def.get("project_final_items", {}): out[str(id)] = int(def.project_final_items[id])
	return out

func project_gp_cost(building_id: String) -> float:
	var def: Dictionary = buildings_data().get(building_id, {})
	return ceil(float(def.get("project_gp", 0.0)) * pow(float(def.get("cost_growth", 1.0)), level_of(building_id)))
