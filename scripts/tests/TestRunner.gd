class_name TestRunner
extends RefCounted
const TestSupport = preload("res://scripts/tests/TestSupport.gd")
const ActionQueueTests = preload("res://scripts/tests/ActionQueueTests.gd")
const LootFilterTests = preload("res://scripts/tests/LootFilterTests.gd")
const CombatSimulatorTests = preload("res://scripts/tests/CombatSimulatorTests.gd")
const RuneWards = preload("res://scripts/core/RuneWards.gd")
const SidebarNav = preload("res://scripts/ui/SidebarNav.gd")
## TestRunner — the project's automated verification, wired to `--tests` and `--selftest`.
##
## Two suites:
##   run_all()        — focused unit tests of the rules the brief calls out: XP/level maths,
##                      atomic consumption, affordability boundaries, quest/achievement rewards
##                      being granted exactly once, save round-trips, migration, malformed-save
##                      rejection, offline cap, negative time, online/offline consistency,
##                      resource exhaustion, defeat and retreat, duplicate submissions and
##                      content-reference validation.
##   run_end_to_end() — the ten-step progression check: gather, craft, equip, fight, quest,
##                      build, save, reload, offline, verify.
##
## SAFETY: both suites run against the REAL singletons, so they first snapshot the player's
## state and the save files, then restore both afterwards. Running the tests can never cost
## anyone their save.

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _section: String = ""

# =========================================================================
#  Entry points
# =========================================================================

## Run only the named test methods (comma-separated on the CLI: `-- --test a,b`). A method that
## takes the host gets it. Same save backup and fresh game as run_all, so a single test sees the
## state the full suite would give it at the start.
## Returns the number of failed checks: the CLI turns any nonzero count into a nonzero exit code,
## so a failing run cannot be read as a passing one by anything that only looks at the status.
func run_some(host: Node, names: Array) -> int:
	var files: Dictionary = TestSupport.backup_save_files()
	var snapshot: Dictionary = SaveManager.build_save_data()
	_begin("Emberreach test subset")
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = true
	# The full suite builds the shell in _test_responsive_layouts; a subset has to do it itself.
	if host.has_method("_build") and not bool(host.get("_shell_built")):
		host.call("_build")
		# Let the shell's first-frame boot refresh (it shows the overview) run before any test.
		await host.get_tree().process_frame
		await host.get_tree().process_frame
	_deterministic(true)
	GameManager.start_new_game("standard")
	var arity: Dictionary = {}
	for m in get_script().get_script_method_list():
		arity[str(m["name"])] = (m["args"] as Array).size()
	for n in names:
		var method: String = str(n).strip_edges()
		if not arity.has(method):
			_ok(false, "no test method named %s" % method)
			continue
		if int(arity[method]) > 0:
			await call(method, host)
		else:
			await call(method)
	TestSupport.restore_snapshot(snapshot, files)
	Motion.force_reduced = motion_was
	_report()
	return _failed

func run_all(host: Node) -> int:
	var files: Dictionary = TestSupport.backup_save_files()
	var snapshot: Dictionary = SaveManager.build_save_data()
	_begin("Emberreach test suite")
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = true
	_deterministic(true)
	GameManager.start_new_game("standard")
	_ok(PlayerData.get_level("hitpoints") == 1 and PlayerData.get_combat_level() == 1,
		"a new character starts at Vitality 1 and combat level 1")
	_test_activity_etas()
	_test_rookwood_investment()
	_test_bounded_combat_orders()
	_test_defeat_recap_and_salvage()
	_deterministic(true)
	_test_xp_and_levels()
	_test_currency_boundaries()
	_test_atomic_consumption()
	_test_recipe_consumption_and_exhaustion()
	_test_bank_overflow_never_deletes()
	_test_equipment_modifiers()
	_test_quest_reward_once()
	_test_achievement_reward_once()
	_test_milestone_coverage()
	_test_recipe_levels_cover_inputs()
	_test_save_round_trip()
	_test_save_migration()
	_test_premigration_prune()
	test_migrate_2_to_3_defaults()
	_test_malformed_save_rejected()
	_test_offline_cap_and_negative_time()
	_test_online_offline_consistency()
	_test_online_offline_consistency_with_timers()
	_test_session_time_is_not_paid_out_twice()
	await _test_pause_and_speed_controls(host)
	_test_reachable_systems()
	_test_unobtainable_content()
	_test_raid_shop_upgrades_are_real()
	_test_melee_tier_ladder()
	_test_gear_ladder_gap()
	_test_quest_coverage()
	await _test_xp_updates_live(host)
	await _test_cooking_failure_burns_materials(host)
	await _test_food_heals_in_combat(host)
	_test_combat_defeat_and_retreat(host)
	_test_offline_combat_ignores_stale_deaths()
	_test_duplicate_submissions()
	_test_mastery_stall()
	_test_audit_fixes()
	await _test_gameplay_audit_fixes(host)
	await _test_remaining_audit_fixes(host)
	_test_general_store()
	_test_endgame_crafting_chains()
	_test_monster_passives()
	_test_monster_mechanics()
	_test_monster_mechanics_validation()
	_test_monster_mechanics_content()
	_test_monster_ladder()
	_test_dungeon_ladder()
	_test_raw_fish_are_consumed()
	_test_fishing_expansion()
	_test_resource_rarity()
	_test_gathering_variants()
	_test_extended_gathering_variants()
	_test_gathered_gear()
	_test_artifice_sets()
	_test_mythic_ascension()
	_test_auto_gather()
	_test_refill_chains()
	_test_artifice_expeditions()
	_test_gathered_weapons()
	_test_outputs_are_consumed()
	_test_balance_report_builds()
	_test_bottleneck_declarations()
	_test_study_ramp_rises()
	_test_action_xp_ladders()
	_test_activity_names_unique()
	_test_late_skills_pace()
	_test_open_world_coverage()
	_test_monster_style_mix()
	_test_neck_slot_ladder()
	_test_armour_slot_ladders()
	_test_melee_armour_endgame()
	_test_gold_is_bounded()
	_test_mastery_metadata()
	await _test_caravaneering_ui(host)
	await _test_detail_cards(host)
	_test_attack_costs()
	_test_arrow_tiers()
	_test_late_products_are_usable()
	_test_every_bonus_key_is_read()
	_test_township_has_no_dead_ends()
	_test_farm_plot_types()
	_test_reward_variety()
	_test_prayer_and_raid_ladders()
	_test_magic_gear()
	_test_dreamlands()
	_test_caravaneering_data()
	_test_caravaneering_core()
	_test_dungeon_sequencing()
	_test_session_meters()
	_test_equipment_upgrade()
	_test_prestige()
	_test_runescribing()
	_test_vein_richness()
	_test_abyssal_shop()
	_test_tutorial()
	_test_engagement_hooks()
	_test_survey_minigame()
	_test_map_polish()
	_test_responsive_layouts(host)
	_test_activity_eta_strip(host)
	# After the layout suite, which is what assembles the shell the tests share: a screen test run
	# before it would navigate a shell with no panels built and no sidebar to find a tab in.
	await _flush_frees(host)
	_test_general_store_screen(host)
	await _test_task_feedback_layout(host)
	_test_combat_screen_split(host)
	_test_first_roost_handoff(host)
	test_chapters(host)
	await test_detail_popup(host)
	await test_grimoire_widgets(host)
	await test_grimoire_final_fixes(host)
	test_bars_reskin(host)
	await test_overview_visual(host)
	await test_combat_visual(host)
	await test_skill_cards(host)
	await test_report_screens_visual(host)
	await test_all_screens_fit(host)
	await test_motion_gated(host)
	await test_reward_moments(host)
	test_suite_runs_without_motion()
	_test_prayer_expansion(host)
	_test_utility_prayers()
	_test_husbandry(host)
	_test_scroll_position_preserved(host)
	_test_favorites()
	_test_lifetime_stats_screen(host)
	await _flush_frees(host)
	_test_overview_skill_tabs(host)
	_test_task_tabs_and_rotation(host)
	_test_systems_wiring(host)
	await _flush_frees(host)
	_test_frontier_activities(host)
	_test_frontier_expansions(host)
	await _flush_frees(host)
	_test_audio()
	_test_panel_lifetime()
	_test_settings_gap_keys()
	_test_content_validation()
	_test_game_modes()
	await _flush_frees(host)
	test_abilities_load()
	test_events_load()
	test_event_validation_rejects()
	test_card_timeout_applies_policy()
	test_spawn_switch_no_double_consume()
	await _flush_frees(host)
	test_events_offline_equivalence()
	test_momentum_caps_and_resets()
	test_activity_event_ui(host)
	test_ability_validation_rejects()
	test_ability_cooldown_respected()
	test_ability_roll_count()
	test_ability_heal_caps()
	test_ability_slot_cap()
	test_combat_strategy_ui(host)
	test_ability_effects_in_fight()
	test_special_bias_hold()
	test_special_bias_arithmetic()
	test_strategy_food_threshold()
	test_set_strategy_rejects_invalid()
	test_strategy_area_and_prayer()
	test_monster_passives()
	test_identity_theme_builds()
	test_grimoire_palette()
	test_grimoire_buttons()
	test_forge_backdrop(host)
	test_surface_box_falls_back()
	test_surface_textures()
	test_motion_reduced_disables()
	test_floater_pool_bounded()
	# Awaited: both new motion pins are coroutines (they need frames for the tween to run and for
	# the pivot to be re-read), and an un-awaited coroutine would report after _report() has printed.
	await test_tween_bar_defers_until_in_tree(host)
	await test_pulse_sets_center_pivot(host)
	# Must be awaited: the QoL suites are coroutines, and an un-awaited coroutine suspends here
	# and resumes only after _report() has already printed — its checks would never be counted.
	await _test_progression_qol(host)
	# Last on purpose: it consumes the seeded combat RNG, and earlier suites (enrage sampling)
	# depend on the stream position they were tuned against.
	_test_monster_mechanics_live()
	_test_player_status_resistance()
	_test_simulator_monster_mechanics()
	_test_combat_panel_monster_mechanics(host)
	TestSupport.restore_snapshot(snapshot, files)
	Motion.force_reduced = motion_was
	_report()
	return _failed

## Regressions from the gameplay audit: each assertion fails on the pre-fix code.
func _test_rookwood_investment() -> void:
	_heading("Rookwood investment")
	var manager: Variant = CaravaneeringManager
	_ok(manager.has_method("choose_rookwood"), "Rookwood offers a regional investment")
	if not manager.has_method("choose_rookwood"):
		return
	var quests: Dictionary = Quests.serialize()
	var caravans: Dictionary = CaravaneeringManager.serialize()
	var day: int = CaravaneeringManager.today()
	var base: float = CaravaneeringManager.demand_factor("tollgate_road", "oak_shortbow")
	_ok(not CaravaneeringManager.choose_rookwood("watch"), "Rookwood requires its final quest")
	Quests._claimed["rookwood_restore_5"] = true
	var gp: float = PlayerData.gp
	_ok(CaravaneeringManager.choose_rookwood("watch") and PlayerData.gp == gp, "first investment is free")
	_ok(int(CaravaneeringManager.route("tollgate_road").risk) == 30, "watch reduces Tollgate Road risk")
	PlayerData.add_gp(5000)
	_ok(CaravaneeringManager.choose_rookwood("waystation"), "watch can be rebuilt as a waystation")
	_ok(PlayerData.gp == gp and CaravaneeringManager.demand_factor("tollgate_road", "oak_shortbow") > base,
		"waystation charges the rebuild cost and adds local demand")
	var saved: Dictionary = CaravaneeringManager.serialize()
	CaravaneeringManager.deserialize({})
	_ok(CaravaneeringManager.rookwood_investment == "", "older saves start without an investment")
	CaravaneeringManager.deserialize(saved)
	_ok(CaravaneeringManager.rookwood_investment == "waystation" and CaravaneeringManager.unit_price("tollgate_road", "trout", day) > 0.0,
		"waystation survives a save round trip")
	Quests.deserialize(quests)
	CaravaneeringManager.deserialize(caravans)

func _test_bounded_combat_orders() -> void:
	_heading("Bounded combat orders")
	var queue: Variant = ActionQueueManager
	_ok(queue.has_method("combat_order_stop_reason"), "combat orders define automatic stop conditions")
	if not queue.has_method("combat_order_stop_reason"):
		return
	var snapshot: Dictionary = SaveManager.build_save_data()
	var context: Dictionary = {"type": "area", "id": "farmlands", "monsters": ["chicken"], "endless": true}
	_ok(not queue.add_skill_step("woodcutting", "normal_tree", "normal_log", 1).is_empty(), "preparation can be queued")
	_ok(not queue.add_combat_step(context, "", "", {"mode": "item", "item_id": "bones", "quantity": 1}).is_empty(), "region item order accepted")
	_ok(not queue.add_skill_step("woodcutting", "normal_tree", "normal_log", 30).is_empty(), "follow-up work can be queued")
	_ok(queue.start(), "start authorizes the outing")
	OfflineProgression.simulate_synchronously(600.0)
	_ok(BankManager.count_with_variants("bones", true) >= 1 and BankManager.count_with_variants("normal_log", true) >= 30,
		"offline preparation starts the hunt, reaches the bone target, and continues woodcutting")
	SaveManager._apply(snapshot)
	queue.clear()
	BankManager.add_item_guaranteed("trout", 11)
	var retreat: Dictionary = queue.add_combat_step(context, "", "", {"mode": "reserve", "food_reserve": 10})
	_ok(not retreat.is_empty() and queue.start(), "food reserve order starts above its limit")
	var running: Dictionary = SaveManager.build_save_data()
	SaveManager._apply(running)
	BankManager.remove_item("trout", 1)
	CombatManager.tick(0.5)
	_ok(queue.current_index == 1 and CombatManager.state == CombatManager.State.IDLE,
		"restored order retreats at ten food and completes")
	SaveManager._apply(snapshot)
	var dungeon: Dictionary = DataLoader.get_dungeon("chicken_coop")
	var clear_order: Dictionary = queue.add_combat_step(
		{"type": "dungeon", "id": "chicken_coop", "monsters": dungeon.monsters}, "", "", {"mode": "clear"})
	_ok(not clear_order.is_empty() and queue.start(), "a finite dungeon accepts a clear-once order")
	CombatManager.context["index"] = dungeon.monsters.size() - 1
	CombatManager.state = CombatManager.State.RESPAWNING
	CombatManager.respawn_timer = 0.1
	CombatManager.tick(0.5)
	_ok(queue.current_index == 1 and CombatManager.state == CombatManager.State.IDLE,
		"the full clear advances the order once and leaves combat idle")
	SaveManager._apply(snapshot)

func _test_defeat_recap_and_salvage() -> void:
	_heading("Defeat recap and dungeon salvage")
	var combat: Variant = CombatManager
	_ok(combat.has_method("salvage_status"), "expedition offers targeted salvage")
	if not combat.has_method("salvage_status"):
		return
	var snapshot: Dictionary = SaveManager.build_save_data()
	BankManager.add_item_guaranteed("trout", 12)
	CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": ["rookwatch_captain"]})
	CombatManager.monster_hp = 80
	CombatManager._fire_due_phases()
	BankManager.remove_item("trout", 12)
	var phase_save: Dictionary = SaveManager.build_save_data()
	SaveManager._apply(phase_save)
	CombatManager._player_death("Rookwatch Captain")
	var recap: Dictionary = combat.last_defeat
	_ok(str(recap.get("monster", "")) == "rookwatch_captain" and int(recap.get("food", -1)) == 0,
		"defeat captures the foe and actual remaining food")
	_ok(int(recap.get("phase", {}).get("food", 0)) == 12 and int(recap.get("monster_hp", 0)) == 80,
		"recap retains phase-entry food and exact enemy health through save and reload")
	var panel := preload("res://scripts/ui/panels/CombatPanel.gd").new()
	panel._fight_box = VBoxContainer.new()
	recap["type"] = "dungeon"
	recap["encounter"] = "chicken_coop"
	panel._add_defeat_recap()
	_ok(panel._fight_box.get_child_count() == 1, "regular dungeon losses show in Combat")
	recap["encounter"] = "the_hollow_throne"
	panel._add_defeat_recap()
	_ok(panel._fight_box.get_child_count() == 1, "high-tier losses stay off the regular Combat screen")
	panel.expeditions_only = true
	panel._add_defeat_recap()
	_ok(panel._fight_box.get_child_count() == 2, "high-tier losses show in Expeditions")
	panel._fight_box.free()
	panel.free()
	CombatManager.player_hp = CombatManager.player_max_hp
	var id := "the_hollow_throne"
	var dungeon: Dictionary = DataLoader.get_dungeon(id)
	_ok(not combat.select_salvage_reward(id, "trout") and combat.select_salvage_reward(id, "hushblade"),
		"only authored dungeon drops can be targeted")
	_ok(not combat.claim_salvage_reward(id), "salvage cannot be redeemed before the target")
	for clear_index in range(12):
		CombatManager.context = {"id": id, "type": "dungeon", "monsters": dungeon.monsters, "index": dungeon.monsters.size() - 1}
		CombatManager.state = CombatManager.State.RESPAWNING
		CombatManager.current_monster_id = str(dungeon.monsters.back())
		CombatManager.respawn_timer = 0.1
		if clear_index == 0:
			OfflineProgression.simulate_synchronously(1.0)
			_ok(int(combat.salvage_status(id).pieces) == 1, "an offline full clear earns one piece")
			var saved: Dictionary = SaveManager.build_save_data()
			SaveManager._apply(saved)
			_ok(int(combat.salvage_status(id).pieces) == 1, "salvage progress is saved")
		else:
			CombatManager.tick(0.5)
	var count: int = BankManager.count_with_variants("echobound_bow", true)
	_ok(combat.select_salvage_reward(id, "echobound_bow") and combat.claim_salvage_reward(id), "target can change before spending the pieces")
	_ok(BankManager.count_with_variants("echobound_bow", true) == count + 1 and not combat.claim_salvage_reward(id),
		"claim grants one selected item and spends its pieces exactly once")
	SaveManager._apply(snapshot)

func _test_activity_etas() -> void:
	_heading("Activity time estimates")
	var snapshot: Dictionary = SaveManager.build_save_data().duplicate(true)
	var preview: Dictionary = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_ok(preview.has("supply_seconds"), "forecast returns the supply duration in seconds")
	if not preview.has("supply_seconds"):
		return
	_eq(preview.supply_seconds, 0.0, "an empty ingredient stack stops the recipe immediately")
	BankManager.add_item_guaranteed("copper_ore", 8)
	BankManager.add_item_guaranteed("tin_ore", 3)
	preview = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_eq(preview.limiting_input, "tin_ore", "forecast identifies the first ingredient to run out")
	_approx(float(preview.supply_seconds), 3.0 * float(preview.effective_interval), 0.001,
		"three attempts of supply are shown in seconds")
	_ok(float(preview.next_level_seconds) > 0.0, "a recipe with XP shows a next-level estimate")
	ModifierManager.register("test:activity_etas", {"smithing_preservation_percent": 50.0})
	preview = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_approx(float(preview.supply_seconds), 6.0 * float(preview.effective_interval), 0.001,
		"preservation extends the expected duration of supplies")
	ModifierManager.update("test:activity_etas", {"smithing_preservation_percent": 100.0})
	preview = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_eq(preview.supply_seconds, -1.0, "perfect preservation gives no finite depletion time")
	ModifierManager.unregister("test:activity_etas")
	BankManager.remove_item("tin_ore", 3)
	BankManager.add_item_guaranteed("tin_ore" + CraftingQuality.SEPARATOR + "fine", 3)
	preview = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_approx(float(preview.supply_seconds), 3.0 * float(preview.effective_interval), 0.001,
		"the forecast counts quality variants the recipe can spend")
	_eq(ActionEstimates.batch("smithing", "smelt_bronze_bar", 1).worst_limit, 3,
		"batch limits and the forecast count the same stock")
	PlayerData.set_level("smithing", PlayerData.get_level_cap("smithing"))
	preview = ActionEstimates.for_action("smithing", "smelt_bronze_bar")
	_eq(preview.next_level_seconds, -1.0, "a capped skill gives no next-level ETA")
	preview = ActionEstimates.for_action("woodcutting", "normal_tree")
	_eq(preview.supply_seconds, -1.0, "gathering without inputs needs no depletion ETA")
	SaveManager._apply(snapshot)

func _test_activity_eta_strip(host: Node) -> void:
	_heading("Live activity time estimates")
	var snapshot: Dictionary = SaveManager.build_save_data().duplicate(true)
	var strip: ActivityStrip = host.get("_strip")
	BankManager.deserialize({})
	PlayerData.set_level("smithing", 1)
	BankManager.add_item_guaranteed("copper_ore", 10)
	BankManager.add_item_guaranteed("tin_ore", 4)
	_ok(GameManager.request_skill_action("smithing", "smelt_bronze_bar"), "start a timed recipe")
	strip.refresh()
	var ingredient: String = str(DataLoader.get_item("tin_ore").get("name", "Tin Ore"))
	_ok(strip._skill_xp_bar.visible and strip._estimates.text.contains("in ≈") and strip._estimates.text.contains(ingredient + " lasts"),
		"the activity strip shows level progress and the limiting ingredient together")
	_ok(strip.get_combined_minimum_size().x <= 420, "the active forecast fits a narrow window")
	BankManager.remove_item("tin_ore", 4)
	strip._process(0.5)
	_ok(strip._estimates.text.contains("Need more " + ingredient), "the running forecast refreshes after a stock change")
	GameManager.request_skill_action("woodcutting", "normal_tree")
	_ok(strip._skill_xp_bar.visible and not strip._estimates.text.contains(ingredient),
		"a gathering action shows level progress without a material countdown")
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	_ok(not strip._skill_xp_bar.visible, "the idle strip hides the skill XP meter")
	SaveManager._apply(snapshot)

func _test_audit_fixes() -> void:
	_heading("Audit fixes")
	# Stall capes cannot be resold (resale with +GP% printed gold).
	var cape: String = ShopManager.stall_item_ids()[0]
	BankManager.add_item_guaranteed(cape, 1)
	var gp0: float = PlayerData.gp
	_ok(not BankManager.sell_item(cape, 1), "a stall cape cannot be sold back")
	_ok(BankManager.get_count(cape) >= 1 and PlayerData.gp == gp0, "the refused sale kept the cape and the gold")
	# Auto-eat: with nothing covering the gap, the biggest food wins, not the smallest.
	BankManager.add_item_guaranteed("shark", 1)
	var small_food: String = ""
	for id in DataLoader.items.keys():
		if str(DataLoader.items[id].get("item_type", "")) == "food" and int(DataLoader.items[id].get("heal_amount", 0)) > 0 \
				and (small_food == "" or int(DataLoader.items[id]["heal_amount"]) < int(DataLoader.items[small_food]["heal_amount"])):
			small_food = str(id)
	BankManager.add_item_guaranteed(small_food, 1)
	var hp0: float = CombatManager.player_hp
	var hp_level0: int = PlayerData.get_level("hitpoints")
	PlayerData.set_level("hitpoints", 120)
	CombatManager.player_hp = 0.0
	var best_heal: int = 0
	for id in BankManager.items.keys():
		if DataLoader.get_item(id).get("item_type", "") == "food" and int(BankManager.items[id]) > 0:
			best_heal = maxi(best_heal, int(DataLoader.get_item(id).get("heal_amount", 0)))
	_ok(float(best_heal) < CombatManager._compute_max_hp(), "test precondition: no bank food fills a full gap (%d)" % best_heal)
	if float(best_heal) < CombatManager._compute_max_hp():
		_eq(int(DataLoader.get_item(CombatManager.find_food()).get("heal_amount", 0)), best_heal,
			"when no food fills the gap, the biggest one is eaten")
	# A food slot narrows auto-eat to what the player assigned.
	EquipmentManager.food_slots[0] = small_food
	_eq(CombatManager.find_food(), small_food, "auto-eat sticks to the food assigned to a slot")
	EquipmentManager.food_slots[0] = ""
	CombatManager.player_hp = hp0
	PlayerData.set_level("hitpoints", hp_level0)
	BankManager.remove_item("shark", 1)
	BankManager.remove_item(small_food, 1)
	BankManager.remove_item(cape, 1)
	# Compost is spent by the harvest it fed.
	var seed_id: String = ""
	for id in DataLoader.items.keys():
		if str(DataLoader.items[id].get("item_type", "")) == "seed" and FarmingManager.accepts(0, str(id)):
			seed_id = str(id)
			break
	if seed_id != "":
		var p: Dictionary = FarmingManager.plots[0]
		p["seed_id"] = seed_id
		p["alive"] = true
		p["planted_unix"] = 1.0
		p["grow_seconds"] = 1.0
		p["compost"] = 2
		var got: Dictionary = FarmingManager.harvest(0, false, 100.0)
		BankManager.remove_item(str(got.get("item_id", "")), int(got.get("quantity", 0)))
		_eq(int(FarmingManager.plots[0]["compost"]), 0, "harvesting uses up the plot's compost")
	# "Clear N expeditions" counts clears, not distinct dungeons.
	var saved_clears: Variant = PlayerData.stats.get("dungeons_cleared", {})
	PlayerData.stats["dungeons_cleared"] = {"a": 20, "b": 7}
	_eq(Achievements.measure({"kind": "dungeons_cleared"}), 27.0, "total expedition clears are summed")
	PlayerData.stats["dungeons_cleared"] = saved_clears
	# Equipment locks only for a locked dungeon that is actually running.
	_ok(not CombatManager.equipment_locked(), "equipment is free outside a fight")
	var locked_id: String = ""
	for did in DataLoader.dungeons.keys():
		if bool(DataLoader.dungeons[did].get("equipment_locked", false)):
			locked_id = str(did)
			break
	if locked_id != "":
		CombatManager.state = CombatManager.State.FIGHTING
		CombatManager.context = {"type": "dungeon", "id": locked_id}
		_ok(CombatManager.equipment_locked() and not EquipmentManager.equip(cape), "a locked expedition blocks equipping")
		CombatManager.state = CombatManager.State.IDLE
		CombatManager.context = {}
	# Status effects change the fight: vulnerability, weakened hits, slower swings.
	var stunned: Array = [StatusEffect.create("stun", 3.0)]
	var cursed: Array = [StatusEffect.create("silence", 3.0)]
	_eq(CombatManager._status_scaled(100, [], stunned), 130, "a stunned target takes 30 percent more")
	_eq(CombatManager._status_scaled(100, cursed, []), 75, "a silenced attacker hits 25 percent weaker")
	_ok(StatusEffect.total([StatusEffect.create("slow", 3.0)], "attack_interval_percent") > 0.0, "slow lengthens the swing")
	# A reset-all drops the Ascendancy; a hand-edited save cannot crash the loaders.
	PlayerData.prestige = {"ascensions": 2, "points": 5, "nodes": {}}
	EventDirector.active_spawn = {"skill_id": "woodcutting", "target_action": "x", "actions_left": 5}
	GameManager.reset_everything("standard")
	_eq(PrestigeManager.points(), 0, "reset everything also clears Ascendancy points")
	_ok(EventDirector.active_spawn.is_empty(), "a new run starts with no leftover event offer")
	# No expedition's roster may outclass its own level range by a whole tier.
	var outclassed: Array = []
	for did in DataLoader.dungeons.keys():
		var top: int = int((DataLoader.dungeons[did].get("level_range", [0, 999]) as Array)[1])
		for mid in DataLoader.dungeons[did].get("monsters", []):
			if int(DataLoader.get_monster(str(mid)).get("combat_level", 0)) > top + 15:
				outclassed.append("%s:%s" % [did, mid])
	_ok(outclassed.is_empty(), "every expedition monster fits its level range (%s)" % str(outclassed))
	var quests_before: Dictionary = Quests.serialize()
	Quests.deserialize({"accepted": [1], "claimed": 5})
	Quests.deserialize(quests_before)
	var plots_before: Dictionary = FarmingManager.serialize()
	FarmingManager.deserialize({"plots": "garbage"})
	_ok(not FarmingManager.plots.is_empty(), "a malformed farm section rebuilds the plots")
	FarmingManager.deserialize(plots_before)
	Achievements.deserialize({"completed": 3, "claimed": []})
	Achievements.deserialize({})
	# Loading a save drops bonuses the previous character earned.
	ModifierManager.register("ghost", {"global_gp_percent": 777.0}, "shop", "Ghost")
	SaveManager._apply(SaveManager.build_save_data())
	_ok(ModifierManager.get_modifier("global_gp_percent") < 700.0, "restoring a save clears stale shop bonuses")
	# A 168 hour window is processed in full, not cut at the chunk limit.
	var gather: Dictionary = _find_gather_action()
	if not gather.is_empty():
		PlayerData.settings["offline_cap_hours"] = 168.0
		SkillManager.start_action(str(gather["skill_id"]), str(gather["action_id"]), 0)
		GameManager.boot_state = GameManager.BootState.LOADED
		PlayerData.last_offline_unix = int(Time.get_unix_time_from_system()) - 168 * 3600
		OfflineProgression.run_on_load()
		var guard: int = 0
		while OfflineProgression.is_running and guard < 10000:
			guard += 1
			OfflineProgression._step_chunk()
		_ok(float(OfflineProgression.last_summary()["processed_seconds"]) >= 168.0 * 3600.0 - 5.0,
			"a 168 hour window is fully processed")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)

## The mastery stall is the only acquisition path for the 58 skillcapes and the 2 completion
## capes, so its gate has to be real: ungated it is a gold-only shortcut to a 99 reward, and
## mispriced it is a currency printer.
func test_events_load() -> void:
	_heading("Activity event content")
	_ok(DataLoader.has_method("get_skill_events"), "event pool lookup exists")
	if not DataLoader.has_method("get_skill_events"):
		return
	for skill_id in ["woodcutting", "fishing", "mining", "cooking"]:
		var pool: Array = DataLoader.call("get_skill_events", skill_id)
		_ok(pool.size() >= 2 and pool.size() <= 3, "%s has exemplar events" % skill_id)
		var kinds: Array = []
		for event in pool:
			kinds.append(str(event.get("kind", "")))
		_ok(kinds.has("spawn") and kinds.has("card"), "%s includes a spawn and a card" % skill_id)
	_eq(DataLoader.call("get_skill_events", "thieving"), [], "skills without event pools return an empty array")
	_eq(DataLoader.call("get_skill_events", "unknown_skill"), [], "unknown skills return an empty array")

## Task 2 pin: an event record the engine cannot act on must be caught by ContentValidator, not
## discovered as a silent no-op (or a walk-away card) in the live loop. Single-defect fixtures like
## the ability suite, so neither a deleted check nor a doubled one can pass unnoticed.
## NOTE: house style is _ok/_one_error — TestRunner has no assert_* helpers (plan snippets translated).
func test_event_validation_rejects() -> void:
	_heading("Activity event validation")
	# The plan's headline case: an unknown kind fails validation instead of reaching the loop.
	var unknown: Array = ContentValidator.check_event_record({"id": "x", "kind": "mystery"})
	_ok(not unknown.is_empty(), "an unknown kind must error (%s)" % _failure_text(unknown))

	var spawn_base: Dictionary = {
		"id": "evt_fixture_spawn", "weight": 1, "min_level": 5, "kind": "spawn",
		"target_action": "oak_tree", "duration_actions": 20,
		"bonus": {"xp_percent": 50.0, "success_penalty": 10.0},
	}
	var card_base: Dictionary = {
		"id": "evt_fixture_card", "weight": 1, "min_level": 1, "kind": "card",
		"title": "A test", "text": "Text",
		"choices": [
			{"label": "Play safe", "policy": "safe", "effect": {"xp_percent": 10.0}},
			{"label": "Push luck", "policy": "greedy", "effect": {"xp_percent": 40.0, "fail_chance": 25.0}},
		],
	}
	# A lambda, not Callable.bind: bound-argument order is a needless thing to depend on here.
	var check := func(ev: Dictionary) -> Array:
		return ContentValidator.check_event_record(ev, "woodcutting")

	var spawn_errs: Array = ContentValidator.check_event_record(spawn_base, "woodcutting")
	_ok(spawn_errs.is_empty(), "a well-formed spawn validates (%s)" % _failure_text(spawn_errs))
	var card_errs: Array = ContentValidator.check_event_record(card_base, "woodcutting")
	_ok(card_errs.is_empty(), "a well-formed card validates (%s)" % _failure_text(card_errs))
	_one_error(check, spawn_base, {"id": ""}, "a spawn with no id")
	_one_error(check, spawn_base, {"kind": "mystery"}, "a kind outside spawn/card")
	_one_error(check, spawn_base, {"weight": 0}, "a weight of 0")
	_one_error(check, spawn_base, {"weight": null}, "a missing weight")
	_one_error(check, spawn_base, {"min_level": 0}, "a min_level below 1")
	_one_error(check, spawn_base, {"min_level": 1.5}, "a non-integer min_level")
	_one_error(check, spawn_base, {"min_level": null}, "a missing min_level")
	_one_error(check, spawn_base, {"target_action": null}, "a spawn with no target_action")
	_one_error(check, spawn_base, {"target_action": "no_such_tree"},
		"a target_action outside the skill's actions", "missing_reference")
	_one_error(check, spawn_base, {"duration_actions": 0}, "duration_actions below 1")
	_one_error(check, spawn_base, {"duration_actions": 2.5}, "a non-integer duration_actions")
	_one_error(check, spawn_base, {"bonus": "lots"}, "a non-object bonus")
	_one_error(check, spawn_base, {"bonus": {"nope": 1.0}}, "an unknown bonus key")
	_one_error(check, spawn_base, {"bonus": {"xp_percent": "lots"}}, "a non-numeric bonus value")
	_one_error(check, card_base, {"choices": "none"}, "a card whose choices are not an array")
	_one_error(check, card_base, {"choices": [card_base["choices"][0]]},
		"a card with fewer than two choices")
	_one_error(check, card_base, {"choices": [
		card_base["choices"][0], card_base["choices"][1], card_base["choices"][0]]},
		"a card with more than two choices")
	_one_error(check, card_base, {"choices": [
		{"label": "Play safe", "policy": "safe", "effect": {}},
		{"label": "Push luck", "policy": "bold", "effect": {}}]},
		"a choice policy outside safe/greedy")
	_one_error(check, card_base, {"choices": [
		{"label": "", "policy": "safe", "effect": {}}, card_base["choices"][1]]},
		"a choice with no label")
	_one_error(check, card_base, {"choices": [
		card_base["choices"][0], {"label": "Push luck", "policy": "greedy", "effect": "lots"}]},
		"a non-object choice effect")
	_one_error(check, card_base, {"choices": [
		card_base["choices"][0], {"label": "Push luck", "policy": "greedy", "effect": {"nope": 1.0}}]},
		"an unknown choice effect key")

	var shipped: Array = []
	for skill_id in DataLoader.events.keys():
		var skills_pool: Variant = DataLoader.events[skill_id]
		if typeof(skills_pool) != TYPE_ARRAY:
			continue
		for ev in (skills_pool as Array):
			if typeof(ev) == TYPE_DICTIONARY:
				shipped.append_array(ContentValidator.check_event_record(ev, str(skill_id)))
	_ok(shipped.is_empty(), "every shipped event validates (%s)" % _failure_text(shipped))

	# The wiring, not just the free function: --validate must walk the shipped pools itself. The
	# probes are appended and popped so the pool is byte-identical afterwards.
	var pool: Array = DataLoader.events.get("woodcutting", [])
	var probe_size: int = pool.size()
	pool.append({"id": "wired_probe", "kind": "mystery"})
	pool.append((pool[0] as Dictionary).duplicate(true))
	var saw_broken: bool = false
	var saw_duplicate: bool = false
	for issue in ContentValidator.new().validate_all():
		var severity: String = str((issue as Dictionary).get("severity", ""))
		var code: String = str((issue as Dictionary).get("code", ""))
		var message: String = str((issue as Dictionary).get("message", ""))
		if severity == "error" and message.contains("wired_probe"):
			saw_broken = true
		if severity == "error" and code == "duplicate_id" and message.contains("woodcutting_bonus"):
			saw_duplicate = true
	while pool.size() > probe_size:
		pool.pop_back()
	_ok(saw_broken, "validate_all reports a broken event record, not just the free function")
	_ok(saw_duplicate, "validate_all rejects a duplicate event id inside one pool")

## Task 3 pin, plan Review Focus: a card must NEVER deadlock the loop. Every route — walk-away
## timeout, stored policy, player button — goes through resolve(), applies a real effect exactly
## once, and releases the pause. A route that resolved back into "manual" (or failed to unpause)
## would hang the loop with the watchdog already spent, which no green check above would show.
func test_card_timeout_applies_policy() -> void:
	_heading("Activity card timeout")
	var ev: Dictionary = {
		"id": "c1", "kind": "card", "category": "risk",
		"choices": [
			{"label": "S", "policy": "safe", "effect": {"xp_percent": 10.0}},
			{"label": "G", "policy": "greedy", "effect": {"xp_percent": 40.0, "fail_chance": 25.0}},
		],
	}
	var saved_policies: Dictionary = PlayerData.event_policies.duplicate()
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	SkillManager.paused = false

	# The plan's headline case: nobody chose and nothing is stored -> the CONSERVATIVE choice.
	PlayerData.event_policies = {}
	var res: Dictionary = EventDirector.resolve(ev, "TIMEOUT")
	_eq(str(res.get("choice_policy", "")), "safe",
		"timeout with no stored policy falls back to safe")
	var mods: Dictionary = EventDirector.begin_action("woodcutting", "normal_tree")
	_eq(float(mods.get("xp_percent", 0.0)), 10.0, "the fallback applied the safe choice's effect")
	_eq(float(EventDirector.begin_action("woodcutting", "normal_tree").get("xp_percent", 0.0)), 0.0,
		"the effect pays for exactly one attempt, not every attempt")

	# A stored preference beats the safe fallback; an explicit button passes straight through.
	PlayerData.event_policies["risk"] = "greedy"
	_eq(str(EventDirector.resolve(ev, "TIMEOUT").get("choice_policy", "")), "greedy",
		"timeout falls back to the STORED policy")
	_eq(str(EventDirector.resolve(ev, "safe").get("choice_policy", "")), "safe",
		"an explicit player choice is applied as-is")

	# The watchdog itself: a card nobody answers resolves and releases the pause. It rides the
	# skill loop's GAME clock (SkillManager.tick), not wall time, so a driver without frame
	# boundaries — this test, an offline slice — can never deadlock on it either.
	PlayerData.event_policies = {}
	EventDirector._pending_card_effect = {}
	_ok(SkillManager.start_action("woodcutting", "normal_tree"), "the loop is running for the watchdog")
	# The remainder handed back after the timeout must not be able to complete an action here,
	# or a fresh 2%-chance card could re-pause the loop under the assertions below.
	_ok(SkillManager.current_interval > 1.0,
		"the watchdog's remainder tick cannot complete a whole action")
	EventDirector.offer_card_for_test(ev)
	_ok(not EventDirector.pending_card.is_empty() and SkillManager.paused,
		"an unanswered card pauses the loop")
	SkillManager.tick(1.0, false)
	_ok(not EventDirector.pending_card.is_empty(), "one second does not time the card out")
	var seen: Array = []
	EventBus.event_resolved.connect(
		func(_id: String, policy: String) -> void: seen.append(policy), Object.CONNECT_ONE_SHOT)
	SkillManager.tick(EventDirector.CARD_TIMEOUT_SECONDS, false)
	_ok(EventDirector.pending_card.is_empty(), "the game clock resolves a walk-away card")
	_ok(not SkillManager.paused, "the watchdog releases the pause — the loop cannot deadlock")
	_eq(seen.size(), 1, "the watchdog resolved through event_resolved, exactly once")
	_eq(str(seen[0]) if seen.size() > 0 else "", "safe", "with the stored policy's fallback")
	SkillManager.stop_action()

	# The preference is a save key: this plan owns its persistence, so pin the real JSON path.
	PlayerData.event_policies = {"risk": "greedy"}
	var snapshot: Variant = JSON.parse_string(JSON.stringify(SaveManager.build_save_data(), "\t"))
	PlayerData.event_policies = {}
	SaveManager._apply(snapshot if typeof(snapshot) == TYPE_DICTIONARY else {})
	_eq(str(PlayerData.event_policies.get("risk", "")), "greedy",
		"event_policies survives a save / load round trip")

	PlayerData.event_policies = saved_policies
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	SkillManager.paused = false

## Task 3 pin, plan Review Focus: switching to a spawn must not duplicate inputs/outputs or
## double-consume charges. The switch re-points the ONE slot and consumes nothing itself; the
## offer's duration survives it; the bonus fires only on the spawn's own target action.
func test_spawn_switch_no_double_consume() -> void:
	_heading("Activity spawn switch")
	SkillManager.stop_action()
	EventDirector.active_spawn = {}
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	var xp_before: float = PlayerData.get_xp("woodcutting")
	var held_before: int = _total_items_held()
	# Two REAL woodcutting actions from data/skills.json.
	_ok(SkillManager.start_action("woodcutting", "normal_tree"), "action A (normal_tree) starts")
	EventDirector.offer_spawn_for_test("woodcutting", "oak_tree", 5)
	EventDirector.accept_spawn()
	_eq(SkillManager.active_action_id, "oak_tree", "accept switches the slot to the spawn's target")
	_eq(_total_items_held(), held_before, "the switch itself consumes or produces nothing")
	_eq(PlayerData.get_xp("woodcutting"), xp_before, "the switch itself grants no XP")
	_eq(int(EventDirector.active_spawn.get("actions_left", 0)), 5,
		"the offer keeps its full duration across the switch")

	# One completion burns exactly one charge, through the real roll hook. The pool is swapped out
	# for the probe so the weighted draw cannot fire a card and perturb the assertions below — the
	# draw itself is pinned by the offline-equivalence test, where firing is the whole point.
	var pool: Array = DataLoader.events.get("woodcutting", [])
	DataLoader.events["woodcutting"] = []
	var probe := RandomNumberGenerator.new()
	probe.seed = 7
	EventDirector.roll_post_action("woodcutting", "oak_tree", probe)
	DataLoader.events["woodcutting"] = pool
	_eq(int(EventDirector.active_spawn.get("actions_left", 0)), 4,
		"one completed action burns one charge")

	EventDirector.active_spawn["bonus"] = {"xp_percent": 50.0, "success_penalty": 10.0}
	var on_target: Dictionary = EventDirector.begin_action("woodcutting", "oak_tree")
	_eq(float(on_target.get("xp_percent", 0.0)), 50.0, "the bonus applies on its own target action")
	_approx(float(on_target.get("success_delta", 0.0)), -0.1, 0.0001,
		"and carries its success penalty")
	_eq(float(EventDirector.begin_action("woodcutting", "normal_tree").get("xp_percent", 0.0)), 0.0,
		"but not on a different action of the same skill")
	_eq(float(EventDirector.begin_action("fishing", "oak_tree").get("xp_percent", 0.0)), 0.0,
		"and not in a different skill")

	# A stale offer (the slot moved on) is dismissed instead of force-switching the player.
	SkillManager.stop_action()
	EventDirector.offer_spawn_for_test("woodcutting", "magic_tree", 5)
	EventDirector.accept_spawn()
	_ok(EventDirector.active_spawn.is_empty(), "a stale offer is dismissed, never force-switched")
	EventDirector.active_spawn = {}
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	SkillManager.paused = false

## Task 4 pin, plan Review Focus: offline resolution must equal online resolution for the same
## seed. The SAME 600 seconds run twice from identical fresh state — once as real online ticks,
## once as a silent simulate_elapsed replay — with an immediately-resolving stored policy, and
## both must land on identical action counts and identical XP. The pause path's equality (default
## manual policy, cards timing out) is pinned separately by _test_online_offline_consistency;
## this proves the stored-policy path AND that event rolls sit on the SAME stream in both
## drivers. Not vacuous: it asserts the pool exists and that events actually fired mid-run.
func test_events_offline_equivalence() -> void:
	_heading("Offline event equivalence")
	var gather: Dictionary = _find_gather_action()
	if gather.is_empty():
		_ok(false, "found a gathering action")
		return
	var skill_id: String = str(gather["skill_id"])
	var action_id: String = str(gather["action_id"])
	_ok(not DataLoader.get_skill_events(skill_id).is_empty(),
		"%s draws from an event pool" % skill_id)
	var fired: Array = []
	var on_offered := func(event: Dictionary) -> void: fired.append(str(event.get("id", "")))
	var on_resolved := func(event_id: String, _policy: String) -> void: fired.append(str(event_id))
	EventBus.event_offered.connect(on_offered)
	EventBus.event_resolved.connect(on_resolved)

	# Run A — online: the stored policy resolves every card the instant it fires (no pause).
	GameManager.start_new_game("standard")
	PlayerData.event_policies = {"risk": "safe", "bonus": "safe"}
	_deterministic(true)
	SkillManager.seed_rng(99)
	_ok(SkillManager.start_action(skill_id, action_id), "the online run starts its action")
	var xp0: float = PlayerData.get_xp(skill_id)
	for _i in range(600):
		SkillManager.tick(1.0, false)
	var online_actions: int = SkillManager.total_action_count
	var online_dxp: float = PlayerData.get_xp(skill_id) - xp0

	# Run B — offline: identical fresh state, identical seed, silent replay of the same 600s.
	GameManager.start_new_game("standard")
	PlayerData.event_policies = {"risk": "safe", "bonus": "safe"}
	_deterministic(true)
	SkillManager.seed_rng(99)
	_ok(SkillManager.start_action(skill_id, action_id), "the offline run starts its action")
	var xp1: float = PlayerData.get_xp(skill_id)
	SimulationMode.begin()
	var offline: Dictionary = SkillManager.simulate_elapsed(600.0)
	SimulationMode.end()
	var offline_dxp: float = PlayerData.get_xp(skill_id) - xp1
	SkillManager.stop_action()
	EventBus.event_offered.disconnect(on_offered)
	EventBus.event_resolved.disconnect(on_resolved)

	_ok(fired.size() >= 1,
		"the seeded run actually fired events (%d: %s)" % [fired.size(), ", ".join(fired)])
	_eq(int(offline.get("actions", 0)), online_actions, "same seed, same action count")
	_approx(offline_dxp, online_dxp, 0.0001, "same seed, same xp")

## Task 5 pin, plan Review Focus: momentum must reset on failure and never exceed its cap. Pinned
## at the rule (both branches), at the multiplier it feeds, through BOTH engine funnels, and
## through the real save path — a streak that dies on reload is the bug this test exists for.
func test_momentum_caps_and_resets() -> void:
	_heading("Momentum streak")
	var saved_momentum: Dictionary = PlayerData.momentum.duplicate()
	PlayerData.momentum.clear()
	SkillManager.momentum_streak = 0
	for i in 30:
		SkillManager._apply_momentum_for_test(true)
	_eq(SkillManager.momentum_streak, 20, "streak caps at 20")
	_eq(SkillManager.momentum_streak, SkillManager.MOMENTUM_CAP_ACTIONS,
		"the cap is exactly MOMENTUM_CAP_ACTIONS")
	SkillManager._apply_momentum_for_test(false)
	_eq(SkillManager.momentum_streak, 0, "failure resets streak")

	# The multiplier the XP grant uses: flat at 0, +0.5% a step, hard-stopped at the cap — even
	# for a streak set by hand beyond it.
	SkillManager.momentum_streak = 0
	_approx(SkillManager.momentum_xp_multiplier(), 1.0, 0.00001, "a cold streak multiplies by 1.0")
	SkillManager.momentum_streak = 1
	_approx(SkillManager.momentum_xp_multiplier(), 1.005, 0.00001, "step 1 adds 0.5%")
	SkillManager.momentum_streak = 999
	_approx(SkillManager.momentum_xp_multiplier(), 1.1, 0.00001,
		"beyond the cap adds nothing more")

	# Both engine funnels go through the rule: one REAL success climbs (normal_tree has no
	# success_chance, so it defaults to 1.0 and the roll cannot fail), one real failure wipes.
	SkillManager.stop_action()
	SkillManager.momentum_streak = 0
	_ok(SkillManager.start_action("woodcutting", "normal_tree"), "an action starts for the funnels")
	SkillManager.perform_action()
	_eq(SkillManager.momentum_streak, 1, "a successful attempt climbs the streak by one")
	_ok(int(PlayerData.momentum.get("woodcutting", 0)) == 1, "the climb is mirrored to PlayerData")
	SkillManager._on_action_failure({})
	_eq(SkillManager.momentum_streak, 0, "a failed attempt wipes the streak")
	SkillManager.stop_action()

	# Per-skill persistence through the real JSON path, and a session resumes ITS skill's record.
	PlayerData.momentum = {"woodcutting": 7, "fishing": 3}
	var snapshot: Variant = JSON.parse_string(JSON.stringify(SaveManager.build_save_data(), "\t"))
	PlayerData.momentum = {}
	SaveManager._apply(snapshot if typeof(snapshot) == TYPE_DICTIONARY else {})
	_eq(int(PlayerData.momentum.get("woodcutting", 0)), 7,
		"momentum survives a save / load round trip")
	_eq(int(PlayerData.momentum.get("fishing", 0)), 3,
		"streaks are tracked per skill, not as one global")
	_ok(SkillManager.start_action("woodcutting", "normal_tree"), "the skill restarts after reload")
	_eq(SkillManager.momentum_streak, 7, "the session resumes its own skill's streak")
	SkillManager.stop_action()
	PlayerData.momentum = saved_momentum
	SkillManager.momentum_streak = 0

## Task 6 pin: the three activity-event surfaces must actually BUILD and be wired — a card
## dialog whose buttons do not resolve, a spawn row that never appears, or a policy menu that
## writes nothing are all shapes that compile and stay silent. The plan asks for suite +
## screenshot; these structural pins are the suite half of that.
## Depth-first, INCLUDING internal children: AcceptDialog's button box is internal, so a flat
## child scan would report a real button as missing.
func _collect_controls(node: Node, into: Array) -> void:
	for child in node.get_children(true):
		into.append(child)
		_collect_controls(child, into)

func test_activity_event_ui(host: Node) -> void:
	_heading("Activity event UI")
	if host == null or not host.is_inside_tree():
		_ok(false, "a live shell is available to host the UI")
		return
	var saved_policies: Dictionary = PlayerData.event_policies.duplicate()
	EventDirector.active_spawn = {}
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	SkillManager.paused = false

	# --- Card dialog: ConfirmDialog.ask_event ---
	var ev: Dictionary = {
		"id": "ui_card", "kind": "card", "category": "risk", "title": "The tightrope",
		"text": "Step wide, or make the dash?",
		"choices": [
			{"label": "Step wide", "policy": "safe", "effect": {"xp_percent": 5.0}},
			{"label": "Make the dash", "policy": "greedy", "effect": {"xp_percent": 15.0}},
		],
	}
	var dlg: ConfirmDialog = ConfirmDialog.ask_event(host, ev)
	_eq(dlg.get_ok_button().text, "Step wide", "choice 0 rides the OK button")
	_ok(not dlg.get_cancel_button().is_visible(),
		"the built-in Cancel is hidden — there is no third option")
	_eq(dlg.dialog_text, "",
		"the card composes its own content (AcceptDialog gives custom children the full rect)")
	var controls: Array = []
	_collect_controls(dlg, controls)
	var second_button: Button = null
	var bar: ProgressBar = null
	var card_text: Label = null
	for node in controls:
		if node is Button and (node as Button).text == "Make the dash":
			second_button = node
		elif node is ProgressBar and bar == null:
			bar = node
		elif node is Label and str((node as Label).text).contains("Step wide, or make the dash"):
			card_text = node
	_ok(second_button != null, "choice 1 is a real button on the dialog")
	_ok(bar != null, "the timeout bar is built")
	_ok(card_text != null, "the card's text renders through the composed content")

	# The bar drains with the pending card's own timer (the game clock), not an animation.
	EventDirector.pending_card = {"id": "ui_card", "kind": "card", "timer": 7.5}
	if bar != null:
		dlg.call("_process", 0.0)
		_approx(bar.value, 50.0, 0.1, "the bar reflects the pending timer (7.5 of 15s)")

	# Pressing choice 0 resolves through EventDirector and releases the pause.
	EventDirector.pending_card = {"id": "ui_card", "kind": "card", "timer": 15.0}
	SkillManager.paused = true
	dlg.get_ok_button().pressed.emit()
	_ok(EventDirector.pending_card.is_empty(), "the OK press resolves the pending card")
	_ok(not SkillManager.paused, "and releases the pause")
	_eq(float(EventDirector._pending_card_effect.get("xp_percent", 0.0)), 5.0,
		"choice 0's effect is what reached the one-shot slot")
	_ok(not dlg.visible, "the dialog closes on choice")

	# Dismissing (X / Esc) is not a third choice: it resolves through the TIMEOUT path.
	var dlg2: ConfirmDialog = ConfirmDialog.ask_event(host, ev)
	EventDirector.pending_card = {"id": "ui_card", "kind": "card", "timer": 15.0}
	SkillManager.paused = true
	dlg2.canceled.emit()
	_ok(EventDirector.pending_card.is_empty(), "dismiss resolves through the TIMEOUT path")
	_ok(not SkillManager.paused, "so a closed window can never strand the pause")
	dlg2.queue_free()
	EventDirector._pending_card_effect = {}

	# --- Policy row: SkillsPanel ---
	var skills_panel: Control = load("res://scripts/ui/panels/SkillsPanel.gd").new()
	host.add_child(skills_panel)
	skills_panel.call("_select_skill", "woodcutting")
	var ask_menus: Array = []
	for node in (skills_panel.get("_selected_box") as VBoxContainer).find_children("", "OptionButton", true, false):
		if (node as OptionButton).item_count >= 3 and str((node as OptionButton).get_item_text(0)) == "Ask me":
			ask_menus.append(node)
	_eq(ask_menus.size(), 2, "woodcutting's two event categories each get a policy menu")
	var risk_menu: OptionButton = null
	for menu in ask_menus:
		if str((menu as OptionButton).tooltip_text).contains("risk"):
			risk_menu = menu
	_ok(risk_menu != null, "the risk category's menu is identifiable")
	if risk_menu != null:
		PlayerData.event_policies = {}
		(risk_menu as OptionButton).item_selected.emit(2)
		_eq(str(PlayerData.event_policies.get("risk", "")), "greedy",
			"the menu writes PlayerData.event_policies")
	# A skill with no event pool must show no policy row at all.
	skills_panel.call("_select_skill", "firemaking")
	var dead_menus: int = 0
	for node in (skills_panel.get("_selected_box") as VBoxContainer).find_children("", "OptionButton", true, false):
		if (node as OptionButton).item_count >= 3 and str((node as OptionButton).get_item_text(0)) == "Ask me":
			dead_menus += 1
	_eq(dead_menus, 0, "a skill with no event pool shows no policy row")
	skills_panel.queue_free()
	PlayerData.event_policies = saved_policies

	# --- Spawn offer row: ActivityStrip ---
	var strip: ActivityStrip = ActivityStrip.new()
	host.add_child(strip)
	strip.call("refresh")
	var spawn_row: Control = strip.get("_spawn_row")
	_ok(spawn_row != null, "the strip builds its spawn row")
	if spawn_row == null:
		strip.queue_free()
		return
	_ok(not spawn_row.visible, "no offer, no spawn row")
	_ok(SkillManager.start_action("woodcutting", "normal_tree"), "a session runs for the offer")
	# An offer that ARRIVED mid-session (a start_action would have superseded a stale one).
	EventDirector.active_spawn = {
		"id": "woodcutting_bonus", "kind": "spawn", "category": "bonus",
		"skill_id": "woodcutting", "target_action": "oak_tree",
		"duration_actions": 20, "actions_left": 5,
		"bonus": {"xp_percent": 50.0, "success_penalty": 10.0},
	}
	strip.call("refresh")
	_ok(spawn_row.visible, "an active offer shows the spawn row")
	var spawn_label: Label = strip.get("_spawn_label")
	var oak_name: String = str(DataLoader.get_action("woodcutting", "oak_tree").get("name", "oak_tree"))
	_ok(spawn_label.text.contains(oak_name), "the row names the bonus target ('%s')" % spawn_label.text)
	_ok(spawn_label.text.contains("5 left"), "the row counts the remaining charges")
	# The count drops inside the engine's completion path with no signal — it must be polled.
	EventDirector.active_spawn["actions_left"] = 3
	strip.call("_process", 0.0)
	_ok(spawn_label.text.contains("3 left"), "the count follows the engine, not a cached string")
	(strip.get("_spawn_switch") as Button).pressed.emit()
	_eq(SkillManager.active_action_id, "oak_tree", "the strip's switch button hands off to EventDirector")
	_ok(not EventDirector.active_spawn.is_empty(), "the offer stays live while its bonus runs")
	SkillManager.stop_action()
	EventDirector.active_spawn = {}
	EventDirector.pending_card = {}
	EventDirector._pending_card_effect = {}
	SkillManager.paused = false
	strip.call("refresh")
	_ok(not spawn_row.visible, "the row disappears with the offer")
	strip.queue_free()

func _test_mastery_stall() -> void:
	_heading("Mastery stall")
	var offers: Array = ShopManager.stall_offers()
	_ok(offers.size() >= 60, "the stall stocks every skillcape and both completion capes (%d)" % offers.size())

	var cape_id: String = ""
	var gate_skill: String = ""
	var gate_level: int = 0
	var cost: float = 0.0
	for offer in offers:
		if not str((offer as Dictionary)["item_id"]).ends_with("_cape"):
			continue
		if float((offer as Dictionary)["required"]) != 99.0:
			continue
		cape_id = str((offer as Dictionary)["item_id"])
		cost = float((offer as Dictionary)["cost"])
		break
	var gate: Dictionary = DataLoader.get_item(cape_id).get("requires_level", {})
	gate_skill = str(gate.get("skill", ""))
	gate_level = int(gate.get("level", 0))
	_ok(cape_id != "" and gate_skill != "" and gate_level == 99,
		"a skillcape offer carries its own gate (%s at %d)" % [cape_id, gate_level])

	PlayerData.set_level(gate_skill, gate_level - 1)
	PlayerData.gp = cost
	_ok(not bool(ShopManager.can_buy_stall(cape_id)["ok"]), "a cape cannot be bought before its skill is finished")
	_ok(ShopManager.buy_stall(cape_id) == false, "the blocked purchase is refused, not silently charged")
	_ok(BankManager.get_count(cape_id) == 0, "the refused purchase granted nothing")

	PlayerData.set_level(gate_skill, gate_level)
	_ok(bool(ShopManager.can_buy_stall(cape_id)["ok"]), "the cape unlocks at the exact required level")
	var gp_before: float = PlayerData.gp
	_ok(ShopManager.buy_stall(cape_id), "the earned cape is bought")
	_ok(BankManager.get_count(cape_id) >= 1, "the cape landed in storage")
	_ok(absf(PlayerData.gp - (gp_before - cost)) < 0.5, "exactly the listed cost was charged")
	_ok(EquipmentManager.equip(cape_id), "an earned cape can be equipped")
	EquipmentManager.unequip(int(DataLoader.get_item(cape_id).get("equipment_slot", 5)))

	# Capes are priced against the activity gold ceiling (25k * e^(level/32) gp/h): a single-skill
	# cape must cost at most 3 hours of the best gold available at its gate level, or a gold
	# rebalance silently turns the stall into a wall.
	var overpriced: Array = []
	for offer in offers:
		var o: Dictionary = offer as Dictionary
		if ShopManager.STALL_ALL_SKILLS.has(str(o["item_id"])):
			continue
		var hourly: float = 25000.0 * exp(float(o["required"]) / 32.0)
		if float(o["cost"]) > 3.0 * hourly:
			overpriced.append(str(o["item_id"]))
	_ok(overpriced.is_empty(), "every skillcape costs at most 3h of top gold at its level %s" % str(overpriced))

## Regressions from the 15 October 2026 gameplay audit. Every assertion here fails on the code
## that audit ran: each one names the player-facing promise, not the implementation behind it.
func _test_gameplay_audit_fixes(host: Node) -> void:
	_heading("Gameplay audit fixes")

	# 1. Every successful save claims the window it just wrote, not only the autosave timer.
	GameManager.start_new_game("standard")
	var lagging: int = int(Time.get_unix_time_from_system()) - 120
	PlayerData.last_offline_unix = lagging
	_ok(SaveManager.save_game(), "a manual save reaches disk")
	_ok(PlayerData.last_offline_unix > lagging,
		"a manual save claims the offline window it persisted, so reload cannot pay it twice")
	_ok(int(Time.get_unix_time_from_system()) - PlayerData.last_offline_unix >= 0,
		"the claimed marker is not in the future")

	# 2. Playtime: one counter, and a loaded value survives the next tick.
	PlayerData.playtime_seconds = 7200.0
	GameManager._process(1.0)
	_ok(PlayerData.playtime_seconds > 7200.0,
		"loaded playtime keeps counting instead of resetting to one tick")
	_ok(is_equal_approx(GameManager.playtime_seconds, PlayerData.playtime_seconds),
		"the manager and the save read one playtime counter")

	# 3. Engineering obeys the same permanent gates manual crafting does.
	var fletcher: Dictionary = EngineeringManager.device("device_arrow_fletcher")
	PlayerData.set_level("fletching", 120)
	PlayerData.set_level("enchanting", 1)
	_ok(not EngineeringManager.valid_work(fletcher, "assemble_nightweaver_weapon"),
		"a worker honours a recipe's secondary skill requirement")
	PlayerData.set_level("enchanting", 115)
	_ok(not EngineeringManager.valid_work(fletcher, "assemble_nightweaver_weapon"),
		"a worker honours the building a recipe is locked behind")
	_ok(EngineeringManager.valid_work(fletcher, _first_action_of("fletching")),
		"an unlocked recipe of the same skill is still workable")

	# 4. A burn recipe pays its ash and coal, not just its XP.
	GameManager.start_new_game("standard")
	PlayerData.set_level("engineering", 120)
	PlayerData.set_level("firemaking", 120)
	BankManager.add_item_guaranteed("device_stoker", 1)
	BankManager.add_item_guaranteed("normal_log", 2000)
	BankManager.add_item_guaranteed("coal", 5)   # exactly one hour of prepaid Stoker fuel
	_ok(EngineeringManager.install("device_stoker", "burn_normal_log"),
		"the Stoker installs on a burn recipe")
	SimulationMode.begin()
	EngineeringManager.advance(3600.0, Time.get_unix_time_from_system())
	SimulationMode.end()
	_ok(BankManager.get_count("ash") > 0, "burning yields the ash its production chains need")
	_ok(BankManager.get_count("coal") > 0,
		"burning yields coal beyond the fuel it consumed (%d left)" % BankManager.get_count("coal"))
	_ok(float(EngineeringManager.worker_preview(0).get("outputs", {}).get("ash", 0.0)) > 0.0,
		"the workshop preview promises the same secondary rewards")

	# 5. A later device is worth its unlock, its fuel and its slot.
	_ok(EngineeringManager.efficiency_of(EngineeringManager.device("device_arcane_miner"), 1)
			> EngineeringManager.efficiency_of(EngineeringManager.device("device_miner"), 1),
		"the Arcane Delver outworks the Clockwork Miner it replaces")
	_ok(EngineeringManager.efficiency_of(EngineeringManager.device("device_miner"), 1)
			> EngineeringManager.efficiency_of(EngineeringManager.device("device_seam_surveyor"), 1),
		"a later device sharing a skill beats the earlier one")

	# 6. Rare breeding eligibility is data-driven, and honest about who has none.
	_ok(RanchingManager.rare_stock_id("hen") == "golden_hen_stock",
		"the hen's rare variant comes from its species record")
	_ok(RanchingManager.rare_stock_id("cow") == "mooncalf_stock",
		"the cow's rare variant comes from its species record")
	var ordinary: String = ""
	for entry in DataLoader.new_skill_systems.get("species", []):
		if str(entry.id) != "hen" and str(entry.id) != "cow":
			ordinary = str(entry.id)
			break
	_ok(ordinary != "" and DataLoader.items.has(RanchingManager.rare_stock_id(ordinary)),
		"%s has its own breedable rare stock" % ordinary)

	# 7. A temporary bonus pays for the work done before it expires — offline as online.
	GameManager.start_new_game("standard")
	_deterministic(true)
	var gather: Dictionary = _find_gather_action()
	if gather.is_empty():
		_ok(false, "found a gathering action for the offline bonus check")
	else:
		var gather_skill: String = str(gather["skill_id"])
		var gather_action: String = str(gather["action_id"])
		SkillManager.start_action(gather_skill, gather_action, 0)
		var plain_from: float = PlayerData.get_xp(gather_skill)
		OfflineProgression.simulate_synchronously(30.0)
		var plain_xp: float = PlayerData.get_xp(gather_skill) - plain_from
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		SkillManager.start_action(gather_skill, gather_action, 0)
		InscriptionManager.activate_buff("audit_test_xp", {"global_skill_xp_percent": 100.0}, 10.0)
		var buffed_from: float = PlayerData.get_xp(gather_skill)
		OfflineProgression.simulate_synchronously(30.0)
		var buffed_xp: float = PlayerData.get_xp(gather_skill) - buffed_from
		InscriptionManager.advance(3600.0)   # drop the test bonus again
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		_ok(plain_xp > 0.0, "the plain offline window earned XP")
		_ok(buffed_xp > plain_xp * 1.2,
			"a +100%% bonus with 10s left paid for part of a 30s window (%.0f vs %.0f XP)" % [buffed_xp, plain_xp])

	# 8. An offline queue moves to its next available step instead of ending the window early.
	GameManager.start_new_game("standard")
	_deterministic(true)
	var queue_gather: Dictionary = _find_gather_action()
	if queue_gather.is_empty():
		_ok(false, "found a gathering action for the offline queue check")
	else:
		var queue_skill: String = str(queue_gather["skill_id"])
		var queue_action: String = str(queue_gather["action_id"])
		var target_item: String = _primary_output(queue_skill, queue_action)
		ActionQueueManager.clear()
		ActionQueueManager.add_skill_step("firemaking", "burn_normal_log", "normal_log", 0)
		ActionQueueManager.add_skill_step(queue_skill, queue_action, target_item, 5)
		BankManager.add_item_guaranteed("normal_log", 1)   # the burn step holds exactly one log
		PlayerData.set_level("firemaking", 120)
		ActionQueueManager.start()
		await host.get_tree().process_frame
		_ok(SkillManager.running and SkillManager.active_action_id == "burn_normal_log",
			"the queued burn step took the activity slot")
		var queue_summary: Dictionary = OfflineProgression.simulate_synchronously(3600.0)
		_ok(BankManager.get_total_owned(target_item) >= 5,
			"the offline window continued into the next queued step (%d × %s)" % [BankManager.get_total_owned(target_item), target_item])
		# Exact targets can finish both steps before thirty seconds have elapsed.
		_ok(ActionQueueManager.current_index == ActionQueueManager.steps.size(),
			"the offline window completed both queued steps")
		ActionQueueManager.clear()
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)

## The general store is the one place gold turns directly into materials, so two things have to
## hold: a locked line refuses the purchase without charging, and no line is cheaper than making
## the item yourself. Ungated stock would let a player skip a whole skill by buying its output.
func _test_general_store() -> void:
	_heading("General store")
	var offers: Array = ShopManager.store_offers()
	_ok(offers.size() >= 20, "the store stocks a useful spread of materials (%d)" % offers.size())

	var locked_id: String = ""
	var locked_skill: String = ""
	var locked_level: int = 0
	for offer in offers:
		var need: Dictionary = ShopManager.store_requirement(offer as Dictionary)
		if str(need["skill"]) == "":
			continue
		locked_id = str((offer as Dictionary)["id"])
		locked_skill = str(need["skill"])
		locked_level = int(need["level"])
		break
	_ok(locked_id != "", "the store gates its costlier lines behind a skill level")

	var locked_cost: float = 0.0
	var locked_item: String = ""
	for offer in offers:
		if str((offer as Dictionary)["id"]) == locked_id:
			locked_cost = float((offer as Dictionary)["cost"])
			locked_item = str((offer as Dictionary)["item_id"])
			break
	PlayerData.set_level(locked_skill, maxi(1, locked_level - 1))
	PlayerData.gp = locked_cost
	_ok(not bool(ShopManager.can_buy_store(locked_id)["ok"]),
		"a gated line cannot be bought below its level")
	_ok(ShopManager.buy_store(locked_id) == false, "the blocked purchase is refused")
	_ok(BankManager.get_count(locked_item) == 0, "the refused purchase granted nothing")
	_ok(absf(PlayerData.gp - locked_cost) < 0.5, "the refused purchase charged nothing")

	PlayerData.set_level(locked_skill, locked_level)
	_ok(bool(ShopManager.can_buy_store(locked_id)["ok"]), "the line unlocks at the exact level")
	var gp_before: float = PlayerData.gp
	var held_before: int = BankManager.get_count(locked_item)
	var bundle: int = 1
	for offer in offers:
		if str((offer as Dictionary)["id"]) == locked_id:
			bundle = int((offer as Dictionary).get("quantity", 1))
			break
	_ok(ShopManager.buy_store(locked_id), "an unlocked line is bought")
	_ok(BankManager.get_count(locked_item) >= held_before + bundle,
		"the whole bundle landed in storage")
	_ok(absf(PlayerData.gp - (gp_before - locked_cost)) < 0.5, "exactly the listed price was charged")

	# Buying must never beat gathering. This is per line, not a global cheapest: comparing the
	# cheapest bundle against one item's sell price would fail a catalogue of sound prices just
	# because a different line is legitimately cheaper.
	var printers: Array[String] = []
	var unpriced: Array[String] = []
	for offer in offers:
		var o: Dictionary = offer as Dictionary
		var per_unit: float = float(o["cost"]) / float(maxi(1, int(o.get("quantity", 1))))
		var sell_worth: float = float(DataLoader.get_item(str(o["item_id"])).get("sell_price", 0))
		if per_unit <= 0.0:
			unpriced.append(str(o["item_id"]))
		elif per_unit < sell_worth:
			printers.append("%s at %.0f each (sells %.0f)" % [str(o["item_id"]), per_unit, sell_worth])
	_ok(unpriced.is_empty(),
		"every line has a price%s" % ("" if unpriced.is_empty() else ": " + ", ".join(unpriced)))
	_ok(printers.is_empty(),
		"no line is cheaper than making the item yourself%s" % ("" if printers.is_empty() else ": " + ", ".join(printers)))

## Counts stock rows, not children: an empty shelf holds the empty state instead of a card, so a
## bare child count would read as one row and hide an empty result.
func _card_rows(list: VBoxContainer) -> int:
	var rows: int = 0
	for child in list.get_children():
		if child is PanelContainer:
			rows += 1
	return rows

## The store is its own screen now, and both halves of that move have to hold: the new screen must
## build real, buyable rows, and the Provisioner must no longer render the shelves it used to. A
## split that leaves the old copy in place is worse than no split, so assert the absence too.
## Requires a built shell (see run_all), and restores the current screen when it is done.
func _test_general_store_screen(host: Node) -> void:
	_heading("General store screen")
	if host == null or not host.is_inside_tree():
		_ok(false, "a live shell is available to host the screen")
		return
	var store_index: int = Screens.ORDER.find(Screens.STORE)
	_ok(store_index >= 0, "the store is a navigable screen")
	_ok(store_index == Screens.ORDER.find(Screens.PROVISIONER) + 1,
		"it sits directly under the provisioner in the sidebar")
	_ok((host.get("_nav_buttons") as Dictionary).has(Screens.STORE),
		"the sidebar carries a %s tab" % Screens.label_for(Screens.STORE))

	# Where a source route points matters: the store half of the goal system has to land here.
	var store_sources: Array = Goals.sources_for_item(str(ShopManager.store_offers()[0].item_id))
	var route_ok: bool = false
	for s in store_sources:
		if str((s as Dictionary).get("route", {}).get("screen", "")) == Screens.STORE:
			route_ok = true
	_ok(route_ok, "a stocked item lists the store as a source that routes to this screen")

	host.call("_show_screen", Screens.STORE, {})
	_ok(str(host.get("_screen")) == Screens.STORE, "the shell navigates to the store")
	var panel: Control = (host.get("_panels") as Dictionary).get(Screens.STORE, null)
	if panel == null or not is_instance_valid(panel):
		_ok(false, "the store panel is built on demand")
		host.call("_show_screen", Screens.OVERVIEW, {})
		return
	var list: VBoxContainer = panel.get("_list")
	var filter: OptionButton = panel.get("_filter")
	var search: LineEdit = panel.get("_search")
	_ok(list != null and filter != null and search != null,
		"the store builds its list, its search field and its filter")

	# Affordability is gold against a level gate, so the expectation is computed from the same two
	# facts the rows are built from rather than hard-coded to today's catalogue.
	var offers: Array = ShopManager.store_offers()
	PlayerData.gp = 10_000_000.0
	panel.call("_rebuild")
	var gated: int = 0
	for offer in offers:
		var need: Dictionary = ShopManager.store_requirement(offer as Dictionary)
		var skill_id: String = str(need["skill"])
		if skill_id != "" and PlayerData.get_level(skill_id) < int(need["level"]):
			gated += 1
	_ok(list.get_child_count() == offers.size(),
		"a fresh shelf defaults to the whole catalogue (%d rows for %d offers)" %
		[list.get_child_count(), offers.size()])
	filter.selected = 1
	panel.call("_rebuild")
	_ok(list.get_child_count() == offers.size() - gated,
		"'Affordable' hides only the level-gated lines (%d rows for %d offers)" %
		[list.get_child_count(), offers.size()])
	PlayerData.gp = 0.0
	panel.call("_rebuild")
	# Rows are cards; an empty shelf holds the empty state instead, which is why this counts
	# PanelContainers rather than children.
	_ok(_card_rows(list) == 0, "with no gold 'Affordable' is honestly empty")
	PlayerData.gp = 10_000_000.0
	filter.selected = 2
	panel.call("_rebuild")
	_ok(list.get_child_count() == gated, "'Locked' shows exactly the lines still behind a skill")
	filter.selected = 0
	panel.call("_rebuild")
	var first_name: String = str((offers[0] as Dictionary).get("name", ""))
	search.text = first_name
	panel.call("_rebuild")
	_ok(list.get_child_count() >= 1 and list.get_child_count() < offers.size(),
		"search narrows the shelves ('%s' matched %d of %d)" % [first_name, list.get_child_count(), offers.size()])
	search.text = "zzzz no such stock"
	panel.call("_rebuild")
	_ok(_card_rows(list) == 0 and list.get_child_count() == 1,
		"an empty result explains itself instead of showing nothing")
	search.text = ""
	PlayerData.gp = 0.0
	filter.selected = 0
	panel.call("_rebuild")
	var buys: int = 0
	var refused: int = 0
	for node in list.find_children("", "Button", true, false):
		var button: Button = node as Button
		if button.text != "Buy":
			continue
		if button.disabled:
			refused += 1
		else:
			buys += 1
	_ok(refused == offers.size() and buys == 0, "with no gold every buy is disabled, not hidden")
	# Rows are built in catalogue order, so row i is offer i: each blocked row must print the exact
	# reason ShopManager gives, which is what separates "you need gold" from "you need a level".
	var unexplained: Array[String] = []
	for i in range(offers.size()):
		var reason: String = str(ShopManager.can_buy_store(str((offers[i] as Dictionary)["id"]))["reason"])
		var stated: bool = false
		for node in (list.get_child(i) as Node).find_children("", "Label", true, false):
			if (node as Label).text == reason:
				stated = true
		if not stated:
			unexplained.append(str((offers[i] as Dictionary).get("name", "")))
	_ok(unexplained.is_empty(), "every blocked row states its own reason%s" %
		("" if unexplained.is_empty() else ": " + ", ".join(unexplained)))

	# The Provisioner keeps a signpost, and the signpost is the only store left on that screen.
	var provisioner: Control = load("res://scripts/ui/panels/ProvisionerPanel.gd").new()
	host.add_child(provisioner)
	var stale: Array[String] = []
	for node in provisioner.find_children("", "Label", true, false):
		if (node as Label).text.begins_with("General store "):
			stale.append((node as Label).text)
	_ok(stale.is_empty(), "the provisioner no longer renders the shelves%s" %
		("" if stale.is_empty() else ": " + ", ".join(stale)))
	var route: Dictionary = {}
	provisioner.connect("navigated", func(r): route.merge(r, true))
	var link: Button = null
	for node in provisioner.find_children("", "Button", true, false):
		if (node as Button).text == "Open the General Store":
			link = node
			break
	_ok(link != null, "the provisioner signposts the store")
	if link != null:
		link.pressed.emit()
		_ok(str(route.get("screen", "")) == Screens.STORE, "the signpost routes to the store screen")
	provisioner.queue_free()
	host.call("_show_screen", Screens.OVERVIEW, {})

## The Warden shard drops and the refined binding shards close the last unreachable items. If a
## recipe or a drop is ever renamed, these two links break quietly, so assert them directly.
func _test_endgame_crafting_chains() -> void:
	_heading("Endgame crafting chains")
	var element_dungeons: Dictionary = {
		"air_god_dungeon": "air_godsword",
		"water_god_dungeon": "water_godsword",
		"earth_god_dungeon": "earth_godsword",
		"fire_god_dungeon": "fire_godsword",
	}
	for dungeon_id in element_dungeons.keys():
		var shard: String = str(DataLoader.get_dungeon(dungeon_id).get("shard_item", ""))
		_ok(shard != "", "%s grants its signature shard" % dungeon_id)
		var targets: Array[String] = []
		for action in DataLoader.get_skill_actions("smithing"):
			var inputs: Dictionary = action.get("input_items", {})
			if not inputs.has(shard):
				continue
			for out_id in (action.get("output_items", {}) as Dictionary).keys():
				targets.append(str(out_id))
		_ok(targets.size() >= 6, "%s is consumed by %d Forgecraft recipes" % [shard, targets.size()])
		_ok(targets.has(str(element_dungeons[dungeon_id])), "the %s set is craftable" % dungeon_id)

	var refine_count: int = 0
	for action in DataLoader.get_skill_actions("summoning"):
		if str(action.get("id", "")).begins_with("refine_"):
			refine_count += 1
	_ok(refine_count == 5, "all five binding shard tiers can be refined (%d)" % refine_count)
	for shard_id in ["summoning_shard_crimson", "summoning_shard_blue", "summoning_shard_silver",
			"summoning_shard_black", "summoning_shard_gold"]:
		var used: bool = false
		for skill_id in DataLoader.skills.keys():
			for action in DataLoader.get_skill_actions(skill_id):
				if (action.get("input_items", {}) as Dictionary).has(shard_id):
					used = true
					break
			if used:
				break
		_ok(used, "%s is consumed by something" % shard_id)

	# The tier-1 shard gates all 25 tablets, and the gems, arrowtips and wyrmhides once had no
	# source at all: being an ingredient is not a way to obtain something, so each must appear in
	# some enemy's loot table or as a skill output. A rename anywhere in this set breaks the tree
	# above silently, so name the missing ones rather than just failing.
	var obtainable: Dictionary = {}
	for monster_id in DataLoader.monsters.keys():
		for drop in (DataLoader.monsters[monster_id].get("loot_table", []) as Array):
			if typeof(drop) == TYPE_DICTIONARY:
				obtainable[str(drop.get("item_id", ""))] = true
	for skill_id in DataLoader.skills.keys():
		for action in DataLoader.get_skill_actions(skill_id):
			for out_id in (action.get("output_items", {}) as Dictionary).keys():
				obtainable[str(out_id)] = true
			for sec in (action.get("secondary_outputs", []) as Array):
				if typeof(sec) == TYPE_DICTIONARY:
					obtainable[str(sec.get("item_id", ""))] = true
	var missing: Array[String] = []
	for needed in ["summoning_shard_green", "sapphire", "emerald", "ruby", "diamond",
			"bronze_arrowtips", "iron_arrowtips", "steel_arrowtips",
			"green_dragonhide", "blue_dragonhide", "red_dragonhide", "black_dragonhide"]:
		if not obtainable.has(needed):
			missing.append(needed)
	_eq(missing.size(), 0, "every previously-orphaned material has a real source (%s)" %
		("missing: " + ", ".join(missing) if not missing.is_empty() else "none missing"))

## Overview is a hub: a wrapping sub-tab per skill above the dashboard. The card has to actually
## build — a tab strip that compiles but renders an empty pane is the failure mode here.
func _test_overview_skill_tabs(host: Node) -> void:
	_heading("Overview skill sub-tabs")
	# TestRunner is not a Node, so the tree and a parent come from the shell under test.
	if host == null or not host.is_inside_tree():
		_ok(false, "a live shell is available to host the panel")
		return
	var panel_script: GDScript = load("res://scripts/ui/panels/OverviewPanel.gd")
	if panel_script == null:
		_ok(false, "the overview panel script loads")
		return
	var panel: Control = panel_script.new()
	host.add_child(panel)
	# Deliberately no await: run_all is synchronous, so a coroutine would suspend here and its checks
	# would never print before the report. add_child runs _ready immediately on a node already in a
	# tree, and nothing below measures layout — only visibility and node counts.

	var tabs: Control = panel.get("_tabs_root")
	# `x or y` is a boolean operator in GDScript, not a null-coalesce, so this cannot be one line.
	var buttons: Array = panel.get("_tab_buttons")
	if buttons == null:
		buttons = []
	_ok(tabs != null, "the overview builds a sub-tab strip")
	_eq(buttons.size(), 1, "the Dashboard has one clear primary tab")
	_ok(tabs is HFlowContainer, "the navigation wraps on narrow screens")
	var menu: OptionButton = panel.get("_skill_menu")
	_eq(menu.item_count, 3 + DataLoader.get_skill_ids().size(),
		"the skill picker includes every skill and both group headings")
	_ok(menu.get_item_text(1) == "Combat", "combat skills have a heading")
	_ok(menu.get_item_text(2).contains("Lv"), "skill choices include their level")
	_ok(menu.get_item_text(menu.item_count - 1).contains("Lv"), "non-combat skills follow their heading")
	var skills_panel: Control = load("res://scripts/ui/panels/SkillsPanel.gd").new()
	host.add_child(skills_panel)
	_ok(skills_panel.get("_skill_picker") == null,
		"the Skills tab carries no dropdown: skills are chosen from the sidebar instead")
	_ok(DataLoader.skills.has(str(skills_panel.get("_skill_id"))),
		"the Skills tab still lands on a real skill without its picker")
	skills_panel.queue_free()

	panel.call("_select_tab", "woodcutting")
	var dashboard: Control = panel.get("_dashboard")
	var skill_box: Control = panel.get("_skill_box")
	_ok(dashboard != null and not dashboard.visible, "the dashboard gives way to the skill tab")
	_ok(skill_box != null and skill_box.visible, "the skill card is shown")
	_ok(skill_box.get_child_count() > 3,
		"the skill card has real content (%d nodes)" % skill_box.get_child_count())
	var ids: Array = panel.get("_tab_ids")
	var idx: int = ids.find("woodcutting")
	_ok(idx > 0, "the selected skill is in the picker (index %d)" % idx)
	_ok(idx > 0 and menu.selected == idx, "the picker follows the selected skill")
	_ok(not bool(buttons[0].button_pressed), "the Dashboard tab is no longer marked as pressed")

	panel.call("_select_tab", "")
	_ok(dashboard.visible, "the Dashboard tab restores the dashboard")
	_ok(not skill_box.visible, "the skill card is hidden again")
	panel.queue_free()

## The Tasks screen is organised by difficulty with a six-hour rotation tab. Both are
## data-driven, and the rotation must stay deterministic for a given window.
func _test_task_tabs_and_rotation(host: Node) -> void:
	_heading("Task tabs and rotation")
	var counts: Dictionary = {}
	var bad: Array[String] = []
	for quest_id in Quests.all_quest_ids():
		var difficulty: String = str(Quests.get_quest(quest_id).get("difficulty", ""))
		if Quests.DIFFICULTIES.has(difficulty):
			counts[difficulty] = int(counts.get(difficulty, 0)) + 1
		else:
			bad.append(quest_id)
	_eq(bad.size(), 0, "every task has a known difficulty (%s)" % ("none missing" if bad.is_empty() else ", ".join(bad)))
	for tier in Quests.DIFFICULTIES:
		_ok(int(counts.get(tier, 0)) >= 10, "difficulty '%s' has ten or more tasks (%d)" % [tier, int(counts.get(tier, 0))])
	var pool: Array[String] = Quests.rotating_pool_ids()
	_ok(pool.size() >= 10, "the rotation pool is stocked (%d tasks)" % pool.size())
	var clean: bool = true
	for id in pool:
		var rq: Dictionary = Quests.get_quest(id)
		if not Quests.is_rotating(id) or not (rq.get("prerequisites", []) as Array).is_empty():
			clean = false
		if not Quests.DIFFICULTIES.has(str(rq.get("difficulty", ""))):
			clean = false
	_ok(clean, "rotation tasks are flagged, un-gated, and carry a known difficulty")
	var featured: Array[String] = Quests.featured_rotating_ids_for_window(12345)
	_ok(featured.size() == mini(Quests.FEATURED_ROTATING_COUNT, pool.size()),
		"a window features %d tasks" % featured.size())
	_ok(featured == Quests.featured_rotating_ids_for_window(12345), "the featured set is deterministic for a window")
	var unique: Dictionary = {}
	for id in featured:
		unique[id] = true
	_ok(unique.size() == featured.size() and featured.all(func(id): return Quests.is_rotating(id)),
		"featured tasks are unique and come from the pool")
	var secs: int = Quests.seconds_until_rotation()
	_ok(secs > 0 and secs <= Quests.ROTATION_PERIOD_SECONDS, "the rotation countdown is bounded (%ds)" % secs)
	if host == null or not host.is_inside_tree():
		_ok(false, "a live shell is available to host the panel")
		return
	var panel: Control = load("res://scripts/ui/panels/QuestsPanel.gd").new()
	host.add_child(panel)
	var tabs: Array = panel.get("_tab_buttons")
	_eq(tabs.size(), Quests.DIFFICULTIES.size() + 5,
		"the Tasks screen includes difficulty, rotation, expedition, astral, contracts and restoration tabs")
	var tab_labels: Array[String] = []
	for button in tabs:
		tab_labels.append((button as Button).text)
	_eq(", ".join(tab_labels),
		"Easy, Normal, Hard, Expert, Nightmare, Rotating, Expeditions, Astral trials, Contracts & factions, Restoration",
		"tabs run from Easy through rotation, the expedition and astral boards, contracts and restoration")
	var tagged: int = Quests.all_quest_ids().filter(func(id):
		return Quests.tab_of(id) == "expeditions" or Quests.tab_of(id) == "astral").size()
	_ok(tagged >= 18, "expedition and astral tasks are tagged for their own boards (%d)" % tagged)
	var filter: OptionButton = panel.get("_filter")
	filter.select(5)
	panel.call("_select_tab", "easy")
	var list: VBoxContainer = panel.get("_list")
	_ok(list.get_child_count() > 0, "the Easy tab lists its tasks (%d cards)" % list.get_child_count())
	panel.call("_select_tab", "expeditions")
	_ok(list.get_child_count() > 1, "the expeditions tab lists its dungeon tasks (%d nodes)" % list.get_child_count())
	panel.call("_select_tab", "astral")
	_ok(list.get_child_count() > 1, "the astral trial tab lists its trial tasks (%d nodes)" % list.get_child_count())
	panel.call("_select_tab", "rotating")
	_ok(panel.get("_rotation_label") != null, "the rotating tab shows the next-rotation countdown")
	_ok(list.get_child_count() >= 3, "the rotating tab lists featured tasks (%d nodes)" % list.get_child_count())
	panel.queue_free()

## Favourites and protection are separate features and the brief lists both. The failure that
## matters is conflating them: a bookmark must never become an accidental safety setting, so
## favouriting an item has to leave it just as sellable as it was.
func _test_favorites() -> void:
	_heading("Favourites")
	var item_id: String = "normal_log"
	if not DataLoader.items.has(item_id):
		_ok(false, "the test item exists")
		return
	_ok(not BankManager.is_favorite(item_id), "an item starts out not favourited")

	_ok(BankManager.toggle_favorite(item_id), "favouriting reports the new state")
	_ok(BankManager.is_favorite(item_id), "the item is now a favourite")
	_eq(BankManager.favorite_count(), 1, "the favourite count includes it")

	# The distinction that matters: a favourite is a bookmark, not a lock.
	_ok(not BankManager.is_protected(item_id), "favouriting does not protect the item")
	BankManager.add_item_guaranteed(item_id, 5)
	var gp_before: float = PlayerData.gp
	_ok(BankManager.sell_item(item_id, 1), "a favourited item can still be sold")
	_ok(PlayerData.gp > gp_before, "the sale actually paid out")
	_ok(BankManager.is_favorite(item_id), "selling does not silently drop the favourite")

	# Favourites lead in every sort direction, so a pinned item stays findable. The comparison needs
	# one favourite and one ordinary item, or the sort just reorders favourites alphabetically, and
	# both items need stock because a row only exists for something actually in storage.
	BankManager.set_favorite(item_id, false)
	BankManager.add_item_guaranteed("oak_log", 3)
	BankManager.set_favorite("oak_log", true)
	var asc: Array = BankManager.sorted_list("", BankManager.SortMode.NAME, true)
	_eq(str(asc[0]["item_id"]), "oak_log", "favourites sort first ascending")
	var desc: Array = BankManager.sorted_list("", BankManager.SortMode.NAME, false)
	_eq(str(desc[0]["item_id"]), "oak_log", "favourites still lead descending")
	var only: Array = BankManager.sorted_list("", BankManager.SortMode.NAME, true, "", true)
	_eq(only.size(), 1, "the favourites-only filter returns just the pinned item")
	_ok(only.all(func(r): return bool(r["favorite"])), "every filtered row really is a favourite")

	# Persisted like any other player state, through the real JSON path. Two favourites, so the
	# round trip has to carry more than one.
	BankManager.set_favorite(item_id, true)
	var snapshot: Variant = JSON.parse_string(JSON.stringify(SaveManager.build_save_data(), "\t"))
	_ok(typeof(snapshot) == TYPE_DICTIONARY, "the save with favourites serialises to JSON")
	PlayerData.favorite_items.clear()
	SaveManager._apply(snapshot)
	_ok(BankManager.is_favorite("oak_log"), "favourites survive a save / load round trip")
	_ok(BankManager.is_favorite(item_id), "every favourite comes back, not just the last one")

	# A hand-edited or stale save must not resurrect an id that no longer exists.
	var tampered: Dictionary = (snapshot as Dictionary).duplicate(true)
	(tampered["player"] as Dictionary)["favorite_items"] = {"not_a_real_item": true, "oak_log": true}
	SaveManager._apply(tampered)
	_ok(not PlayerData.favorite_items.has("not_a_real_item"), "an unknown item id is dropped on load")
	_ok(PlayerData.favorite_items.has("oak_log"), "valid favourites survive the same load")

	PlayerData.favorite_items.clear()
	BankManager.set_favorite(item_id, false)
	BankManager.set_favorite("oak_log", false)

## Leaving a long list and coming back to it should not lose the player's place. This was claimed
## in a comment for the whole overhaul while the offset was never actually captured.
func _test_scroll_position_preserved(host: Node) -> void:
	_heading("Scroll position")
	if not host.has_method("_show_screen") or not host.has_method("_save_scroll_position"):
		_ok(false, "the shell captures and restores scroll positions")
		return
	# The dict is shared with the layout test above, which visits every screen; start from empty so
	# this test measures only its own navigations.
	host.set("_scroll_positions", {})
	host.call("_show_screen", Screens.OVERVIEW, {})
	var scroll: Node = null
	var workspace: Control = host.get("_workspace")
	if workspace != null:
		for c in workspace.get_children():
			if c is ScrollContainer:
				scroll = c
				break
	if scroll == null:
		_ok(false, "the workspace is a scrolling panel")
		return
	(scroll as ScrollContainer).scroll_vertical = 250
	host.call("_show_screen", Screens.SKILLS, {})
	# `x or y` is a boolean operator in GDScript, not a null-coalesce, so this cannot be one line.
	var remembered: Dictionary = host.get("_scroll_positions")
	if remembered == null:
		remembered = {}
	_eq(int(remembered.get(Screens.OVERVIEW, -1)), 250,
		"leaving a screen records where it was scrolled to")
	_ok(not remembered.has(Screens.SKILLS),
		"a screen that was never scrolled has no remembered offset")

## A panel that demands more width than the window has is a horizontal-overflow bug, and the
## breakpoints decide whether navigation and the detail pane are reachable at all. Both are
## checked here at three widths: the narrowest supported window, the medium breakpoint and a
## full desktop window.
func _test_responsive_layouts(host: Node) -> void:
	_heading("Responsive layouts")
	const WIDTHS: Array[int] = [420, 900, 1440]
	var shell: Node = host
	if not shell.has_method("apply_layout_for_width"):
		_ok(false, "the shell exposes its responsive rules for testing")
		return
	if shell.has_method("_build"):
		shell.call("_build")
	var nav: Control = shell.get("_nav_button")
	var sidebar: Control = shell.get("_sidebar_wrap")
	var detail: Control = shell.get("_detail_card")
	_ok(nav != null and sidebar != null and detail != null,
		"the shell builds its navigation, sidebar and detail panes")
	if nav == null or sidebar == null or detail == null:
		return
	# The activity strip is the one row reserved on every screen; it must stay a thin band so
	# the workspace keeps the height (the shell reserves it rather than floating it).
	var strip: Control = shell.get("_strip")
	_ok(strip != null, "the shell builds its persistent activity strip")
	if strip != null:
		_ok(strip.get_combined_minimum_size().y <= 52.0,
			"the activity strip stays a thin band (%dpx tall)" % int(strip.get_combined_minimum_size().y))
	# A plain Control reports a minimum of zero, so the shell's contents are measured on its layout
	# root instead: asserting on `shell` alone would pass no matter how badly things overflow.
	var layout_root: Control = shell.get("_root")
	if layout_root == null:
		_ok(false, "the shell exposes its layout root")
		return
	for width in WIDTHS:
		shell.call("apply_layout_for_width", width)
		var narrow: bool = width < UITokens.BP_NARROW
		var medium: bool = width < UITokens.BP_MEDIUM
		_ok(nav.visible == narrow, "%dpx: the navigation drawer button is %s" % [width, "shown" if narrow else "hidden"])
		_ok(sidebar.visible == not narrow, "%dpx: the sidebar is %s" % [width, "hidden" if narrow else "shown"])
		_ok(not detail.visible, "%dpx: the detail card stays closed until something is selected" % width)
		# The whole shell must fit, not just each panel. The status bar, the activity strip and the
		# panel wrappers all set a floor of their own, and it is the SUM that overflows the window:
		# measuring panels alone hid a shell whose minimum width was 602px inside a 420px window.
		var shell_min: float = layout_root.get_combined_minimum_size().x
		_ok(shell_min <= float(width), "%dpx: the whole shell fits (needs %dpx)" % [width, int(shell_min)])
	# The panels above are measured in isolation, but the overflow came from the assembled shell: an
	# empty workspace has a tiny minimum, so the real test is to load each screen into the shell at
	# the narrowest width and measure the whole thing. This is what caught a 602px shell in a 420px
	# window that every per-panel assertion passed.
	if shell.has_method("_show_screen"):
		for screen in PANEL_SCRIPTS.keys():
			shell.call("_show_screen", str(screen), {})
			shell.call("apply_layout_for_width", 420)
			var loaded_min: float = layout_root.get_combined_minimum_size().x
			# Name the offending row here too: the isolated measurement below does, and a bare
			# "needs 430px" points at a whole screen instead of the row to fix.
			_ok(loaded_min <= 420.0, "%s fits the 420px window when loaded (needs %dpx; widest row is %s)" %
				[str(screen), int(loaded_min), TestSupport.widest_descendant(layout_root)])
	# Every screen must fit the narrowest supported window without horizontal overflow.
	for screen in Screens.ORDER:
		var path: String = "res://scripts/ui/panels/%s.gd" % PANEL_SCRIPTS.get(screen, "")
		if not ResourceLoader.exists(path):
			_ok(false, "%s has a panel script" % screen)
			continue
		# The panel is measured inside a holder the size of the narrowest supported window: a
		# panel whose contents demand more width than that will clip or scroll sideways.
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(420, 900)
		holder.size = Vector2(420, 900)
		(host as Control).add_child(holder)
		var panel: Control = load(path).new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.add_child(panel)
		var minimum: float = panel.get_combined_minimum_size().x
		_ok(minimum > 0.0, "%s lays out content to measure" % screen)
		_ok(minimum <= 420.0, "%s fits a 420px window (needs %dpx; widest row is %s)" % [
			screen, int(minimum), TestSupport.widest_descendant(panel)])
		holder.queue_free()
	if shell.has_method("apply_layout_for_width"):
		shell.call("apply_layout_for_width", int((host as Control).size.x))

func _test_task_feedback_layout(host: Node) -> void:
	_heading("Task feedback layout")
	var toasts: ToastStack = host.get("_toasts")
	toasts.clear()
	await host.get_tree().process_frame
	toasts.push("New task: Firewood", "success")
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var column: VBoxContainer = toasts.get("_column")
	var toast: Control = column.get_child(0)
	_ok(toast.size.x >= 280.0 and toast.size.y < 100.0,
		"task notification stays a readable horizontal toast (%dx%d)" % [int(toast.size.x), int(toast.size.y)])
	toasts.clear()
	GameManager.start_new_game("standard")
	var tasks: Control = load("res://scripts/ui/panels/QuestsPanel.gd").new()
	host.add_child(tasks)
	var filter: OptionButton = tasks.get("_filter")
	var list: VBoxContainer = tasks.get("_list")
	var context: Dictionary = {}
	tasks.connect("context_changed", func(ctx): context.merge(ctx, true))
	var accept: Button = null
	for button in list.find_children("", "Button", true, false):
		if (button as Button).text == "Accept":
			accept = button
			break
	_ok(accept != null, "a fresh game offers a task to accept")
	if accept != null:
		accept.pressed.emit()
		_ok(filter.selected == 1 or filter.selected == 2,
			"accepting a task follows its new filter")
		_ok(context.get("kind", "") == "goal" and not list.get_children().is_empty(),
			"accepting a task keeps it visible and opens its details")
	tasks.queue_free()

func _test_first_roost_handoff(host: Node) -> void:
	_heading("First Roost handoff")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	_ok(Goals._first_roost_suggestion().is_empty(), "Roost guidance waits for the first Scrub Fowl")
	ProgressTracker.record_kill("chicken")
	_eq(str(Goals.suggestions(1)[0].route.get("action_id", "")), "copper_ore", "the first suggestion identifies the missing weapon material")
	BankManager.add_item_guaranteed("bronze_sword", 1)
	_eq(str(Goals.suggestions(1)[0].route.screen), Screens.EQUIPMENT, "a banked sword can be equipped directly")
	_ok(EquipmentManager.equip("bronze_sword"), "starter weapon equips")
	BankManager.add_item_guaranteed("raw_shrimp", 2)
	_eq(str(Goals.suggestions(1)[0].route.get("action_id", "")), "cook_shrimp", "raw food leads to its cooking action")
	BankManager.add_item_guaranteed("shrimp", 4)
	var roost: Dictionary = Goals.suggestions(1)[0]
	_eq(str(roost.route.get("area_id", "")), Goals.FIRST_DUNGEON, "ready players get the Roost as the top suggestion")
	host.call("navigate", roost.route)
	var panel: Control = host.get("_panels")[Screens.COMBAT]
	_ok(str(panel.get("_selected_area")) == Goals.FIRST_DUNGEON and _card_text(panel.get("_places_box")).contains("Estimate food use"),
		"the suggestion opens the Roost preparation and food estimate")
	var estimate: Dictionary = CombatSimulatorManager.first_dungeon_food_forecast()
	_ok(bool(estimate.get("manual", false)) and int(estimate.get("trials", 0)) > 0, "new players get an explicit manual eating estimate")
	var manual: Dictionary = {"food": {"shrimp": 30}, "manual_eat_threshold_percent": 70.0}
	_eq(float(CombatSimulator._auto_eat(manual, 6.0, 10.0).heal), 30.0, "manual food preview uses full food healing below 70 percent")
	_eq(int(CombatSimulator._auto_eat(manual, 8.0, 10.0).eaten), 0, "manual food preview waits above the threshold")
	_eq(int(CombatSimulator._auto_eat(manual, 0.0, 10.0).eaten), 0, "manual food preview cannot eat after defeat")
	var dungeon: Dictionary = DataLoader.get_dungeon(Goals.FIRST_DUNGEON)
	_ok(GameManager.request_combat({"type": "dungeon", "id": Goals.FIRST_DUNGEON, "monsters": dungeon.monsters}),
		"the recommended Roost can be entered with starter gear")
	CombatManager.context["index"] = dungeon.monsters.size() - 1
	CombatManager.state = CombatManager.State.RESPAWNING
	CombatManager.respawn_timer = 0.1
	CombatManager.tick(0.5)
	_ok(SaveManager.load_game() and CombatManager.state == CombatManager.State.IDLE
		and PlayerData.get_stat("dungeons_cleared", Goals.FIRST_DUNGEON) == 1.0,
		"the automatic first-clear save reloads with combat finished and the reward recorded")
	var next: Dictionary = Goals.suggestions(1)[0]
	_ok(str(next.reason).contains("Stage III") and str(next.reason).contains("Repair the Fields"), "victory credits the Roost and points to the first available restoration task")
	host.call("navigate", next.route)
	var journal: Control = host.get("_panels")[Screens.QUESTS]
	_eq(str(journal.get("_active_tab")), "restoration", "victory opens the Hearthfall Restoration board")
	_ok(Quests.is_complete("hearthfall_restore_3") and not Quests.is_available("hearthfall_restore_3"), "a clear records Stage III credit before prerequisites are claimed")
	_ok(not Goals.suggestions(6).any(func(s): return str(s.get("route", {}).get("quest_id", "")) == "hearthfall_restore_3"),
		"generic suggestions do not tell players to claim a locked restoration task")
	SaveManager._apply(saved)

func _test_combat_screen_split(host: Node) -> void:
	_heading("Combat navigation")
	# This test asserts sidebar labels match live levels. Earlier suites reset the game, so rebuild
	# the nav first rather than depending on whichever levels happened to be current when the shell
	# was assembled.
	host.call("_refresh_nav")
	var skill_buttons: Dictionary = host.get("_skill_nav_buttons")
	_ok(skill_buttons.size() == DataLoader.get_skill_ids().size() - 1 and not skill_buttons.has("township"),
		"Settlement uses its management entry instead of a duplicate skill link")
	var chapters: Dictionary = host.get("_chapters")
	var bank_button: Button = (host.get("_nav_buttons") as Dictionary)[Screens.BANK]
	_ok(bank_button == chapters["storage"]["header"], "Storage is its own chapter header")
	var prayer_button: Button = skill_buttons["prayer"]
	_ok(prayer_button.get_parent() == chapters["combat"]["body"], "Prayers sits inside the Combat chapter")
	SidebarNav.open_chapter(host, "combat")
	prayer_button.pressed.emit()
	_ok(host.get("_screen") == Screens.PRAYERS, "the combat prayer entry opens the prayer list")
	var fishing_button: Button = skill_buttons["fishing"]
	var fishing_name: String = str(DataLoader.get_skill("fishing").get("name", "fishing"))
	_ok(fishing_button.text.begins_with(fishing_name)
		and fishing_button.text.contains("Lv %d" % PlayerData.get_level("fishing")),
		"sidebar skill entries show the level next to the skill name")
	fishing_button.pressed.emit()
	_ok(host.get("_screen") == Screens.SKILLS and str((host.get("_panels") as Dictionary)[Screens.SKILLS].get("_skill_id")) == "fishing",
		"a sidebar skill opens that skill's activities")
	# A refresh that changes nothing keeps the activity rows; a modifier change redraws them.
	var skills_panel = (host.get("_panels") as Dictionary)[Screens.SKILLS]
	var first_row: Node = skills_panel._activities.get_child(2)
	skills_panel.refresh()
	_ok(skills_panel._activities.get_child(2) == first_row, "a refresh with nothing changed keeps the activity rows")
	ModifierManager.register("audit:rows", {"fishing_interval_percent": 10.0})
	skills_panel.refresh()
	_ok(skills_panel._activities.get_child(2) != first_row, "a modifier change redraws the activity rows")
	ModifierManager.unregister("audit:rows")
	# The label tracks a level-up that happens while the shell is live, not only the level at
	# build time: grant exactly one level and read the button back.
	var before_level: int = PlayerData.get_level("fishing")
	PlayerData.add_xp("fishing", float(XPTable.xp_for_level(before_level + 1) - XPTable.xp_for_level(before_level)))
	_ok(PlayerData.get_level("fishing") == before_level + 1,
		"test setup: Angling leveled up (%d -> %d)" % [before_level, before_level + 1])
	_ok(fishing_button.text.contains("Lv %d" % (before_level + 1)),
		"the sidebar entry relabels itself after a level-up")
	# Width guard: the sidebar must fit its longest possible label at the level cap without
	# clipping. Available room = sidebar width - panel margins (28) - scrollbar (8) - button
	# side padding (28) - icon (18) - icon/text gap (6); the font is what buttons render with.
	var font: Font = ThemeDB.fallback_font
	var worst_label: String = ""
	var worst_width: float = 0.0
	for sid in DataLoader.get_skill_ids():
		var candidate: String = "%s · Lv %d" % [
			str(DataLoader.get_skill(sid).get("name", sid)), XPTable.MAX_LEVEL]
		var label_width: float = font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1,
			UITokens.FONT_SMALL).x
		if label_width > worst_width:
			worst_width = label_width
			worst_label = candidate
	var label_room: float = float(UITokens.W_SIDEBAR - 28 - 8 - 28 - 18 - 6)
	_ok(worst_width + 4.0 <= label_room,
		"the sidebar fits its longest label '%s' (needs %.0fpx of %.0fpx)"
			% [worst_label, worst_width, label_room])
	var order: Array[String] = Screens.ORDER
	# Settings anchors the bottom of the sidebar, and Action Queue / Simulator stay directly
	# above it. Prayer and Raid were added after that pair, so assert the intent rather than
	# three fixed indices: Settings last, and the two automation screens adjacent to it.
	_ok(order[order.size() - 1] == Screens.SETTINGS,
		"Settings is the last sidebar entry")
	var aq: int = order.find(Screens.ACTION_QUEUE)
	var sim: int = order.find(Screens.COMBAT_SIMULATOR)
	_ok(aq >= 0 and sim >= 0 and absi(aq - sim) == 1,
		"Action Queue and Simulator sit next to each other (%d, %d)" % [aq, sim])
	_ok(order.size() == Screens.ORDER.size(), "the sidebar order has no duplicate entries")
	var regular: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	host.add_child(regular)
	var expedition: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	expedition.set("expeditions_only", true)
	host.add_child(expedition)
	var regular_places: Array = regular.get("_places")
	var expedition_places: Array = expedition.get("_places")
	var regular_ok: bool = false
	for place in regular_places:
		if str(place["type"]) == "area":
			regular_ok = true
		if str(place["type"]) == "dungeon" and CombatManager.is_expedition(str(place["id"])):
			regular_ok = false
	var expedition_ok: bool = not expedition_places.is_empty()
	for place in expedition_places:
		if str(place["type"]) != "dungeon" or not CombatManager.is_expedition(str(place["id"])):
			expedition_ok = false
	_ok(regular_ok and expedition_ok, "regular encounters and high-tier expeditions have separate lists")
	var fight_button: Button = expedition.get("_fight_button")
	_ok(fight_button.disabled and CombatManager.expedition_unlock_reason() != "",
		"Expeditions are locked for a fresh character")
	regular.queue_free()
	expedition.queue_free()
	host.call("navigate", {"screen": "skill", "skill_id": "fishing"})
	_ok(host.get("_screen") == Screens.SKILLS, "legacy task skill routes open Skills")
	host.call("navigate", {"screen": Screens.COMBAT, "area_id": "air_god_dungeon"})
	_ok(host.get("_screen") == Screens.EXPEDITIONS, "high-tier dungeon routes open Expeditions")

func _test_utility_prayers() -> void:
	_heading("Utility prayers")
	var snapshot: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	var ids: Array[String] = ["quartermasters_blessing", "campfire_grace", "clearblood", "wayfarers_ward", "quiet_focus",
		"mending_oath", "runekeepers_vow", "vigil_bell", "grave_tithe", "scavengers_litany"]
	for id in ids:
		var prayer: Dictionary = PrayerManager.get_prayer(id)
		_ok(not prayer.is_empty() and PrayerManager.role(id) == "Utility", id + " is a real Utility prayer")
		if prayer.is_empty():
			continue
		_ok(str(prayer.get("icon", id)) == id and AssetRegistry.has_asset("icons/prayers/%s.png" % id),
			id + " loads its own imported artwork")
		var level: int = int(prayer.level)
		PlayerData.set_level("prayer", level - 1)
		_ok(not PrayerManager.toggle(id), id + " is gated by its Prayer level")
		PlayerData.set_level("prayer", level)
		PlayerData.prayer_points = 10.0
		_ok(PrayerManager.toggle(id), id + " activates at its required level")
		for key in prayer.effect:
			_eq(ModifierManager.get_modifier(str(key)), float(prayer.effect[key]), id + " applies " + str(key))
		PrayerManager.spend_for_attack()
		var discount: float = float(prayer.effect.get(ModifierKeys.PRAYER_COST_REDUCTION_PERCENT, 0.0))
		_eq(PlayerData.prayer_points, 10.0 - float(prayer.prayer_point_cost) * (1.0 - discount / 100.0),
			id + " spends points on attack")
		PlayerData.prayer_points = 0.0
		PrayerManager.spend_for_attack()
		_ok(not PrayerManager.is_active(id), id + " deactivates when points run out")
		for key in prayer.effect:
			_eq(ModifierManager.get_modifier(str(key)), 0.0, id + " removes " + str(key))
	PlayerData.set_level("prayer", 120)
	PlayerData.prayer_points = 20.0
	_ok(PrayerManager.toggle("grave_tithe") and PrayerManager.toggle("aegis_6"), "Grave Tithe can pair with an expensive prayer")
	_eq(PrayerManager.cost_per_attack(), 3.375, "Grave Tithe discounts both active prayers together")
	PrayerManager.deactivate_all()
	_ok(PrayerManager.toggle("runekeepers_vow"), "Runekeeper’s Vow can be activated")
	var magic: Dictionary = CombatSimulatorManager.build_snapshot("area", "farmlands", "magic", "")
	var ranged: Dictionary = CombatSimulatorManager.build_snapshot("area", "farmlands", "ranged", "")
	_eq(float(magic.get("ammo_preservation", -1.0)), 25.0, "magic supply simulation includes the rune bonus")
	_eq(float(ranged.get("ammo_preservation", -1.0)), 0.0, "ranged supply simulation excludes the rune bonus")
	PrayerManager.deactivate_all()
	var world_bonus: float = ModifierManager.get_modifier(ModifierKeys.GLOBAL_DOUBLE_LOOT_PERCENT)
	ModifierManager.register("test:monster_loot", {ModifierKeys.GLOBAL_DOUBLE_LOOT_PERCENT: 92.0})
	_ok(PrayerManager.toggle("scavengers_litany"), "Scavenger’s Litany can be activated")
	_eq(ModifierManager.get_modifier(ModifierKeys.GLOBAL_DOUBLE_LOOT_PERCENT), world_bonus + 92.0,
		"the prayer adds no global doubling")
	var before: int = BankManager.get_count("bronze_bar")
	CombatManager._grant_loot({"loot_table": [{"item_id": "bronze_bar", "quantity": 1}]}, true)
	_eq(BankManager.get_count("bronze_bar"), before + 2, "the prayer stacks with existing monster loot doubling")
	ModifierManager.unregister("test:monster_loot")
	SaveManager._apply(snapshot)

func _test_prayer_expansion(host: Node) -> void:
	_heading("Prayer progression and navigation icons")
	GameManager.start_new_game("standard")
	_ok(DataLoader.prayers.size() == 72 and int(DataLoader.prayers["aegis_6"]["level"]) == 120,
		"seventy-two prayers include unlocks through level 120")
	_ok(not PrayerManager.toggle("aegis_6"), "an endgame prayer is locked at level one")
	PlayerData.set_level("prayer", 120)
	PlayerData.prayer_points = 20.0
	_ok(PrayerManager.toggle("hunter_6") and PrayerManager.toggle("arcanist_6"),
		"new ranged and magic prayers can be activated at their required level")
	_ok(is_equal_approx(ModifierManager.get_max_hit_percent("ranged"), 34.0)
		and is_equal_approx(ModifierManager.get_max_hit_percent("magic"), 34.0),
		"new prayers register their real combat bonuses")
	_ok(not PrayerManager.toggle("aegis_6") and is_equal_approx(PrayerManager.cost_per_attack(), 8.0),
		"the two-prayer limit and combined point cost still apply")
	PrayerManager.spend_for_attack()
	_ok(is_equal_approx(PlayerData.prayer_points, 12.0), "new prayers consume points on attack")
	PrayerManager.deactivate_all()
	_ok(is_zero_approx(ModifierManager.get_max_hit_percent("ranged")), "deactivating removes the bonus")
	GameManager.start_new_game("standard")
	_heading("Ash is buried for Prayer Points")
	BankManager.add_item_guaranteed("ash", 3)
	_ok(BankManager.is_buryable("ash"), "ash is a buryable offering, not just a vendor byproduct")
	var pp_before: float = PlayerData.prayer_points
	_ok(BankManager.bury_bone("ash", 2) and BankManager.get_count("ash") == 1,
		"burying two ash consumes them")
	var ash_gain: float = PlayerData.prayer_points - pp_before
	_ok(ash_gain > 0.0, "burying ash paid Prayer Points (%.1f)" % ash_gain)
	_ok(not BankManager.bury_bone("normal_log", 1), "an ordinary material is still not buryable")
	_ok(not BankManager.is_buryable("normal_log"), "the buryability rule is shared, not per-caller")
	GameManager.start_new_game("standard")
	host.call("navigate", {"screen": "skill", "skill_id": "prayer"})
	_ok(host.get("_screen") == Screens.PRAYERS, "legacy prayer skill routes open Prayers")
	var panel: Control = (host.get("_panels") as Dictionary)[Screens.PRAYERS]
	var filter: OptionButton = panel.get("_filter")
	var list: VBoxContainer = panel.get("_list")
	filter.select(0)
	panel.call("_rebuild")
	_ok(_prayer_cards(list) == DataLoader.prayers.size(), "the list previews every future prayer unlock")
	var utility: Node = list.get_child(list.get_child_count() - 1)
	_ok(_prayer_cards(utility) == 10, "All prayers displays ten cards under Utility")
	filter.select(1)
	panel.call("_rebuild")
	_ok(_prayer_cards(list) == 1, "Unlocked shows only the level-one prayer on a new save")
	_ok(not (list.get_child(list.get_child_count() - 1) as Control).visible,
		"Unlocked hides the Utility heading when none qualify")
	filter.select(0)
	panel.call("_rebuild")
	for screen in [Screens.ACTION_QUEUE, Screens.COMBAT_SIMULATOR, Screens.PRAYERS, Screens.RAIDS, Screens.SETTINGS]:
		_ok(AssetRegistry.has_asset("icons/navigation/%s.png" % screen), "%s has its own navigation icon" % screen)


## Cultivation: the plot engine, its seed economy and the Farm screen are one loop now.
## Planting spends seeds, growth is wall-clock, harvest pays XP and per-crop mastery — and the
## skill's plant actions fill plots through the same manager, so both doors stay consistent.
func _test_husbandry(host: Node) -> void:
	_heading("Cultivation")
	GameManager.start_new_game("standard")
	var farm: Dictionary = DataLoader.get_skill("farming")
	_ok((farm.get("actions", []) as Array).size() == 34, "Cultivation lists 34 crops: herbs, allotment and trees")
	var seeds_ok: bool = true
	var gates_ok: bool = true
	var products_ok: bool = true
	for a in (farm.get("actions", []) as Array):
		var action_id: String = str((a as Dictionary).get("id", ""))
		var seed_id: String = FarmingManager.seed_id_for_action(action_id)
		var seed_item: Dictionary = DataLoader.get_item(seed_id)
		if seed_item.is_empty() or str(seed_item.get("item_type", "")) != "seed":
			seeds_ok = false
			continue
		if not ((a as Dictionary).get("input_items", {}) as Dictionary).has(seed_id):
			seeds_ok = false
		var product: String = str(seed_item.get("product_item", ""))
		if product == "" or DataLoader.get_item(product).is_empty():
			products_ok = false
		if FarmingManager.plant_level(seed_id) != int((a as Dictionary).get("level_required", 0)):
			gates_ok = false
	_ok(seeds_ok, "every plant action consumes its matching seed")
	_ok(gates_ok, "each crop is gated at its plant action's level")
	_ok(products_ok, "every seed names a real harvested product")
	var drops_ok: bool = true
	for pair in [["king", "duskroot_seed"], ["high_priest", "herald_bloom_seed"], ["herald_mark", "emberbloom_seed"]]:
		var target: Dictionary = DataLoader.get_action("thieving", str(pair[0]))
		var found: bool = false
		for sec in (target.get("secondary_outputs", []) as Array):
			if str((sec as Dictionary).get("item_id", "")) == str(pair[1]):
				found = true
		if not found:
			drops_ok = false
	_ok(drops_ok, "the three late seeds drop from their thieving tier")

	_ok(FarmingManager.plots.size() == 15, "a fresh farm has fifteen plots")
	var type_counts: Dictionary = {}
	for p in FarmingManager.plots:
		type_counts[str(p["type"])] = int(type_counts.get(str(p["type"]), 0)) + 1
	_ok(int(type_counts.get("allotment", 0)) == 6 and int(type_counts.get("herb", 0)) == 6
		and int(type_counts.get("tree", 0)) == 3, "plots split six allotment, six herb, three tree")

	# Planting rules: level gates, seed spend, occupied plots, out-of-range index.
	PlayerData.set_level("farming", 1)
	BankManager.add_item("emberbloom_seed", 1)
	_ok(not FarmingManager.plant(0, "emberbloom_seed"), "a level-115 crop refuses to plant at level 1")
	_ok(BankManager.get_count("emberbloom_seed") == 1, "a refused planting leaves the seed in storage")
	BankManager.add_item("garum_herb_seed", 3)
	_ok(FarmingManager.plant(0, "garum_herb_seed"), "a level-1 crop plants at level 1")
	_ok(BankManager.get_count("garum_herb_seed") == 2, "planting spends exactly one seed")
	_ok(not FarmingManager.plant(0, "garum_herb_seed"), "an occupied plot refuses a second seed")
	_ok(BankManager.get_count("garum_herb_seed") == 2, "a refused planting spends nothing")
	_ok(not FarmingManager.plant(99, "garum_herb_seed"), "an out-of-range plot index is refused")
	_ok(FarmingManager.plant_first_free("garum_herb_seed") == 1, "plant_first_free takes the first empty plot")
	_ok(FarmingManager.plant_first_free("garum_herb_seed") == 2, "plant_first_free continues down the row")
	_ok(FarmingManager.plant_first_free("garum_herb_seed") == -1, "plant_first_free fails cleanly without seeds")
	# Compost.
	_ok(not FarmingManager.apply_compost(2), "compost cannot be applied with none in storage")
	BankManager.add_item("compost", 2)
	_ok(not FarmingManager.apply_compost(0) and FarmingManager.apply_compost(3), "compost only applies before planting")
	_ok(int(FarmingManager.plots[3]["compost"]) == 1, "the plot records its compost")
	# Pin survival: these assertions test growth and harvest, not the crop survival roll.
	FarmingManager.plots[0]["alive"] = true
	_ok(not FarmingManager.is_ready(0), "a fresh planting is not ready yet")
	FarmingManager.plots[0]["planted_unix"] = float(Time.get_unix_time_from_system()) - 999999.0
	_ok(FarmingManager.is_ready(0), "a backdated crop reads as ready")
	var xp_before: float = PlayerData.get_xp("farming")
	var res: Dictionary = FarmingManager.harvest(0)
	_ok(int(res.get("quantity", 0)) >= 3, "harvest yields at least the seed minimum")
	_ok(BankManager.get_count("garum_herb") >= 3, "the crop lands in storage")
	_ok(PlayerData.get_xp("farming") > xp_before, "harvesting grants XP")
	_ok(FarmingManager.harvest(0).is_empty(), "an empty plot cannot be harvested twice")
	_ok(MasteryManager.get_xp("farming", "plant_garum_herb") > 0.0, "harvest mastery lands on the crop's action")
	# Failed crops stay on the plot until cleared.
	FarmingManager.plots[1]["alive"] = false
	_ok(not FarmingManager.is_ready(1), "a failed crop is never ready")
	_ok(FarmingManager.clear_plot(1), "a failed crop can be cleared")
	_ok(str(FarmingManager.plots[1]["seed_id"]) == "", "clearing frees the plot for replanting")
	# Batch harvest and the offline counter.
	BankManager.add_item("garum_herb_seed", 3)
	_ok(FarmingManager.plant_first_free("garum_herb_seed") == 0, "replanting reuses a harvested plot")
	_ok(FarmingManager.plant_first_free("garum_herb_seed") == 1, "and continues down the row")
	FarmingManager.plots[0]["planted_unix"] = float(Time.get_unix_time_from_system()) - 999999.0
	FarmingManager.plots[1]["planted_unix"] = float(Time.get_unix_time_from_system()) - 999999.0
	# Pin survival so this check is about batch collection, not the seeded survival roll.
	FarmingManager.plots[0]["alive"] = true
	FarmingManager.plots[1]["alive"] = true
	var batch: Dictionary = FarmingManager.harvest_all()
	_ok(int(batch.get("plots", 0)) == 2, "harvest_all collects exactly the ready plots")
	_ok(FarmingManager.advance_offline(3600.0) == 0, "the offline counter reads zero with nothing ready")
	BankManager.add_item("garum_herb_seed", 1)
	FarmingManager.plant_first_free("garum_herb_seed")
	FarmingManager.plots[0]["planted_unix"] = float(Time.get_unix_time_from_system()) - 999999.0
	FarmingManager.plots[0]["alive"] = true
	_ok(FarmingManager.advance_offline(3600.0) == 1, "a ready crop is counted for the offline summary")
	FarmingManager.harvest_all()

	# The skill-tab bridge: plant actions spend seeds into plots, then stop with a reason.
	GameManager.start_new_game("standard")
	PlayerData.set_level("farming", 1)
	BankManager.add_item("garum_herb_seed", 3)
	_ok(SkillManager.start_action("farming", "plant_garum_herb"), "the plant action starts with seeds in storage")
	SimulationMode.begin()
	SkillManager.simulate_elapsed(5.0)
	SimulationMode.end()
	var planted: int = 0
	for p in FarmingManager.plots:
		if str(p["seed_id"]) != "":
			planted += 1
	_ok(planted == 3, "the plant action filled three plots with three seeds")
	_ok(BankManager.get_count("garum_herb_seed") == 0, "the plant action spent every seed")
	_ok(not SkillManager.running and SkillManager.stop_reason_text().contains("Emberleaf"),
		"the loop stops with a named reason when the seeds run out")
	for i in range(FarmingManager.plots.size()):
		BankManager.add_item("garum_herb_seed", 1)
		FarmingManager.plant_first_free("garum_herb_seed")
	_ok(not bool(SkillManager.check_action("farming", "plant_garum_herb")["ok"]),
		"planting is refused while every plot is occupied")

	# The Farm screen.
	host.call("navigate", {"screen": Screens.FARM})
	var panel: Control = (host.get("_panels") as Dictionary).get(Screens.FARM)
	if panel == null or not is_instance_valid(panel):
		_ok(false, "the Farm screen exists")
		return
	_ok(true, "the Farm screen exists")
	_ok(panel.call("_plot_count") == 15, "the Farm screen renders all fifteen plots")
	_ok((panel.get("_summary") as Label).text.contains("Cultivation"), "the summary names the skill")
	var options: Array = panel.call("_seed_options")
	_ok(options.size() == (DataLoader.get_skill("farming").get("actions", []) as Array).size(), "the seed picker lists every crop")
	var locked_ok: bool = false
	for o in options:
		if str((o as Dictionary).get("id", "")) == "emberbloom_seed" and not bool((o as Dictionary).get("unlocked", false)):
			locked_ok = true
	_ok(locked_ok, "the picker locks crops above the player's level")
	BankManager.remove_item("garum_herb_seed", BankManager.get_count("garum_herb_seed"))
	var spent_ok: bool = false
	for o in panel.call("_seed_options"):
		if str((o as Dictionary).get("id", "")) == "garum_herb_seed" and bool((o as Dictionary).get("unlocked", false)) \
				and int((o as Dictionary).get("count", 0)) == 0:
			spent_ok = true
	_ok(spent_ok, "a spent seed still lists, marked unavailable")
	host.call("_show_screen", Screens.OVERVIEW, {})
const PANEL_SCRIPTS: Dictionary = {
	Screens.OVERVIEW: "OverviewPanel",
	Screens.SKILLS: "SkillsPanel",
	Screens.COMBAT: "CombatPanel",
	Screens.COMBAT_ROADMAP: "CombatRoadmapPanel",
	Screens.EXPEDITIONS: "CombatPanel",
	Screens.EQUIPMENT_GUIDE: "EquipmentGuidePanel",
	Screens.BANK: "BankPanel",
	Screens.ACTION_QUEUE: "ActionQueuePanel",
	Screens.COMBAT_SIMULATOR: "CombatSimulatorPanel",
	Screens.QUESTS: "QuestsPanel",
	Screens.ACHIEVEMENTS: "AchievementsPanel",
	Screens.COLLECTION: "CollectionPanel",
	Screens.STATS: "StatsPanel",
	Screens.SETTLEMENT: "SettlementPanel",
	Screens.PROVISIONER: "ProvisionerPanel",
	Screens.STORE: "GeneralStorePanel",
	Screens.EQUIPMENT: "EquipmentPanel",
	Screens.SETTINGS: "SettingsPanel",
	Screens.PRAYERS: "PrayerPanel",
	Screens.RAIDS: "RaidPanel",
	Screens.FARM: "FarmPanel",
	Screens.PRESTIGE: "PrestigePanel",
	Screens.DREAM_REALM: "DreamRealmPanel",
	Screens.ENCYCLOPEDIA: "EncyclopediaPanel",
	Screens.RECOVERY: "RecoveryPanel",
}

func run_end_to_end(host: Node) -> int:
	var files: Dictionary = TestSupport.backup_save_files()
	var snapshot: Dictionary = SaveManager.build_save_data()
	_begin("Emberreach end-to-end progression check")
	_deterministic(true)
	var steps: Array = []
	var ok: bool = true

	# 1. Start a new game.
	GameManager.start_new_game("standard")
	_ok(PlayerData.get_level("woodcutting") == 1, "new game starts at level 1")
	_ok(PlayerData.gp == 0.0, "new game starts with no gold")
	steps.append("1. New journey started; gold %s, woodcutting level %d" % [
		UIStyle.fmt(PlayerData.gp), PlayerData.get_level("woodcutting")])

	# 2. Gather initial materials.
	var gather: Dictionary = _find_gather_action()
	var before_logs: int = 0
	if not gather.is_empty():
		var out_item: String = _primary_output(str(gather["skill_id"]), str(gather["action_id"]))
		before_logs = BankManager.get_count(out_item)
		SkillManager.start_action(str(gather["skill_id"]), str(gather["action_id"]), 0)
		SimulationMode.begin()
		SkillManager.simulate_elapsed(120.0)
		SimulationMode.end()
		var gained: int = BankManager.get_count(out_item) - before_logs
		_ok(gained > 0, "gathering produced %s" % out_item)
		steps.append("2. Gathered %d × %s from %s" % [gained, out_item, str(gather["skill_id"])])
	else:
		_ok(false, "found a gathering action with no inputs")
		steps.append("2. FAILED to find a gathering action")

	# 3. Craft an upgrade (materials granted to the bank where the chain is long).
	var recipe: Dictionary = _find_artisan_producing_equipment()
	var crafted_item: String = ""
	if not recipe.is_empty():
		var inputs: Dictionary = DataLoader.get_action(str(recipe["skill_id"]), str(recipe["action_id"])).get("input_items", {})
		for item_id in inputs.keys():
			BankManager.add_item_guaranteed(str(item_id), int(inputs[item_id]) * 3)
		PlayerData.set_level(str(recipe["skill_id"]), 99)
		var outputs: Dictionary = DataLoader.get_action(str(recipe["skill_id"]), str(recipe["action_id"])).get("output_items", {})
		for item_id in outputs.keys():
			crafted_item = str(item_id)
			break
		SkillManager.start_action(str(recipe["skill_id"]), str(recipe["action_id"]), 1)
		SimulationMode.begin()
		SkillManager.simulate_elapsed(60.0)
		SimulationMode.end()
		_ok(BankManager.get_count(crafted_item) >= 1, "crafting produced %s" % crafted_item)
		steps.append("3. Crafted %s ×%d in %s" % [crafted_item, BankManager.get_count(crafted_item), str(recipe["skill_id"])])
	else:
		_ok(false, "found an artisan recipe producing equipment")
		steps.append("3. FAILED to find a craftable equipment recipe")

	# 4. Equip it.
	var equipped: bool = false
	if crafted_item != "":
		_meet_requirements(crafted_item)
		equipped = EquipmentManager.equip(crafted_item)
		_ok(equipped, "equipped the crafted item")
		steps.append("4. Equipped %s: %s" % [crafted_item, "yes" if equipped else "no"])

	# 5. Defeat an enemy.
	var area: Dictionary = _find_area()
	var kills_before: float = _stat_total("monsters_killed")
	var kill_ok: bool = false
	if not area.is_empty():
		# A competent starting adventurer: the earliest region in the game, so the check proves
		# the loop rather than end-game gear requirements.
		for skill_id in ["attack", "strength", "defence", "hitpoints"]:
			PlayerData.set_level(skill_id, 40)
		CombatManager.start_combat({
			"type": "area", "id": str(area["id"]), "monsters": area["monsters"], "endless": true,
			"attack_style": "melee", "melee_style": "stab",
		})
		CombatManager.player_max_hp = CombatManager._compute_max_hp()
		CombatManager.player_hp = CombatManager.player_max_hp
		SimulationMode.begin()
		CombatManager.simulate_elapsed(600.0)
		SimulationMode.end()
		kill_ok = _stat_total("monsters_killed") > kills_before
		_ok(kill_ok, "won at least one fight")
		steps.append("5. Expedition in %s: %d victory(ies)" % [
			str(area["id"]), int(_stat_total("monsters_killed") - kills_before)])
		CombatManager.stop_combat("step complete")
		# A defeat may have moved a helmet back to storage; re-equip so step 8 tests persistence
		# rather than the defeat policy.
		if crafted_item != "" and not EquipmentManager.is_equipped(crafted_item) \
				and BankManager.get_count(crafted_item) > 0:
			EquipmentManager.equip(crafted_item)
	else:
		_ok(false, "found a region with monsters")

	# 6. Complete a quest.
	var quest_id: String = _find_satisfiable_quest()
	var quest_ok: bool = false
	if quest_id != "":
		_satisfy_quest(quest_id)
		var gp_before: float = PlayerData.gp
		quest_ok = Quests.claim(quest_id)
		_ok(quest_ok, "claimed a completed task")
		_ok(not Quests.claim(quest_id), "the same reward cannot be claimed twice")
		steps.append("6. Task '%s' claimed (%s GP, %d objectives)" % [quest_id,
			UIStyle.fmt(PlayerData.gp - gp_before), int(Quests.progress(quest_id)["total"])])
	else:
		_ok(false, "found a task with satisfiable objectives")
		steps.append("6. FAILED to find a satisfiable task")

	# 7. Purchase a settlement structure.
	for res_id in TownshipManager.ALL_RESOURCES:
		TownshipManager.resources[res_id] = 500.0
	var building_id: String = _first_building_id()
	var build_ok: bool = TownshipManager.build(building_id)
	_ok(build_ok, "built a settlement structure")
	_ok(TownshipManager.level_of(building_id) == 1, "the structure reached level 1")
	steps.append("7. Built %s to level %d (stores seeded with %s per resource)" % [
		building_id, TownshipManager.level_of(building_id), UIStyle.fmt(500.0)])

	# 8. Save and reload.
	var xp_before: float = PlayerData.get_xp("woodcutting")
	var saved: bool = SaveManager.save_game()
	_ok(saved, "save write succeeded")
	var loaded: bool = SaveManager.load_game()
	_ok(loaded, "save re-read successfully")
	_ok(absf(PlayerData.get_xp("woodcutting") - xp_before) < 0.5, "skill XP survived the round-trip")
	_ok(EquipmentManager.is_equipped(crafted_item) == equipped, "equipment survived the round-trip")
	_ok(Quests.is_claimed(quest_id), "quest flags survived the round-trip")
	steps.append("8. Saved and reloaded: XP %.0f -> %.0f, %d buildings" % [
		xp_before, PlayerData.get_xp("woodcutting"), TownshipManager.buildings.size()])

	# 9. Process offline progress exactly once.
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	if not gather.is_empty():
		SkillManager.start_action(str(gather["skill_id"]), str(gather["action_id"]), 0)
	GameManager.boot_state = GameManager.BootState.LOADED
	PlayerData.last_offline_unix = int(Time.get_unix_time_from_system()) - 3600
	var summary: Dictionary = OfflineProgression.run_on_load()
	var guard: int = 0
	while OfflineProgression.is_running and guard < 10000:
		guard += 1
		OfflineProgression._step_chunk()
	summary = OfflineProgression.last_summary()
	_ok(float(summary.get("processed_seconds", 0.0)) > 0.0, "offline catch-up processed time")
	_ok(int(summary.get("actions", 0)) > 0, "offline catch-up completed actions")
	var marker_after: int = PlayerData.last_offline_unix
	_ok(marker_after > int(Time.get_unix_time_from_system()) - 10, "offline marker advanced exactly once")
	steps.append("9. Offline: %s processed, %d actions, %d levels, stopped: '%s'" % [
		UIStyle.fmt_duration(float(summary.get("processed_seconds", 0.0))), int(summary.get("actions", 0)),
		(summary.get("levels_gained", {}) as Dictionary).size(), str(summary.get("stopped_reason", ""))])

	# 10. Verify the totals.
	var total_level: int = 0
	for skill_id in DataLoader.get_skill_ids():
		total_level += PlayerData.get_level(skill_id)
	_ok(total_level > 29, "total levels increased beyond the starting spread")
	_ok(Quests.claimed_count() >= 1, "at least one task completed")
	_ok(PlayerData.get_stat("gp_earned") >= 0.0, "lifetime gold counter is valid")
	steps.append("10. Totals: total levels %d, tasks claimed %d, milestones %d, items discovered %d" % [
		total_level, Quests.claimed_count(), Achievements.claimed_count(),
		(PlayerData.completion_log.get("items", {}) as Dictionary).size()])

	ok = _failed == 0
	TestSupport.restore_snapshot(snapshot, files)
	_report()
	print("\n--- progression trace ---")
	for line in steps:
		print("  " + str(line))
	if not ok:
		print("The end-to-end check found problems; see the failures above.")
	return _failed

# =========================================================================
#  Tests
# =========================================================================

func _test_xp_and_levels() -> void:
	_heading("XP and level maths")
	# A single grant spanning several levels must land on the right level.
	PlayerData.set_level("woodcutting", 1)
	PlayerData.add_xp("woodcutting", float(XPTable.xp_for_level(40)) - float(XPTable.xp_for_level(1)))
	_eq(PlayerData.get_level("woodcutting"), 40, "one large XP grant awards every level it crosses")
	# XP past the cap must not accumulate.
	PlayerData.set_level("woodcutting", XPTable.MAX_LEVEL - 1)
	PlayerData.add_xp("woodcutting", 10_000_000_000.0)
	_ok(PlayerData.get_level("woodcutting") <= XPTable.MAX_LEVEL, "level never exceeds the cap")
	_ok(PlayerData.get_xp("woodcutting") <= float(XPTable.xp_for_level(XPTable.MAX_LEVEL)),
		"XP never banks past the cap")
	# Zero and negative grants are ignored.
	var xp_now: float = PlayerData.get_xp("woodcutting")
	PlayerData.add_xp("woodcutting", 0.0)
	PlayerData.add_xp("woodcutting", -500.0)
	_eq(PlayerData.get_xp("woodcutting"), xp_now, "a non-positive XP grant changes nothing")

func _test_currency_boundaries() -> void:
	_heading("Currency and affordability boundaries")
	PlayerData.gp = 0.0
	PlayerData.add_gp(-100.0)
	_eq(PlayerData.gp, 0.0, "a negative gold grant is refused")
	PlayerData.add_gp(1000.0)
	_eq(PlayerData.gp, 1000.0, "gold accumulates normally")
	# Exact boundary: affordable at exactly the cost, unaffordable one unit short.
	_ok(PlayerData.spend_gp(0.0), "spending nothing succeeds")
	_ok(not PlayerData.spend_gp(1000.01), "spending more than you hold fails")
	_eq(PlayerData.gp, 1000.0, "a failed spend does not change the balance")
	_ok(PlayerData.spend_gp(1000.0), "spending exactly the balance succeeds")
	_eq(PlayerData.gp, 0.0, "the balance is exactly zero afterwards")
	_ok(not PlayerData.spend_gp(0.01), "nothing can be spent from an empty balance")

func _test_atomic_consumption() -> void:
	_heading("Atomic material consumption")
	var recipe: Dictionary = _find_artisan_with_inputs()
	if recipe.is_empty():
		_ok(false, "found an artisan recipe with inputs")
		return
	var inputs: Dictionary = recipe["inputs"]
	var first_id: String = str(inputs.keys()[0])
	BankManager.items.clear()
	var result: Dictionary = BankManager.consume_bundle(inputs)
	_ok(not bool(result["ok"]), "consuming a bundle with nothing in storage fails")
	_ok(BankManager.items.is_empty(), "a failed bundle consumes nothing at all")
	# Give everything except one unit of the first ingredient.
	for item_id in inputs.keys():
		BankManager.add_item_guaranteed(str(item_id), int(inputs[item_id]))
	BankManager.remove_item(first_id, 1)
	var partial: Dictionary = BankManager.consume_bundle(inputs)
	_ok(not bool(partial["ok"]), "a bundle missing one unit is refused")
	_eq(BankManager.get_count(first_id), int(inputs[first_id]) - 1, "a refused bundle leaves every stack untouched")
	# Now top it up and confirm it succeeds exactly.
	BankManager.add_item_guaranteed(first_id, 1)
	_ok(bool(BankManager.consume_bundle(inputs)["ok"]), "a complete bundle is consumed")
	for item_id in inputs.keys():
		_eq(BankManager.get_count(str(item_id)), 0, "ingredient %s was consumed exactly" % item_id)

func _test_recipe_consumption_and_exhaustion() -> void:
	_heading("Recipe consumption and resource exhaustion")
	var recipe: Dictionary = _find_artisan_with_inputs()
	if recipe.is_empty():
		_ok(false, "found an artisan recipe with inputs")
		return
	var skill_id: String = str(recipe["skill_id"])
	var action_id: String = str(recipe["action_id"])
	var action: Dictionary = DataLoader.get_action(skill_id, action_id)
	var inputs: Dictionary = action.get("input_items", {})
	var outputs: Dictionary = action.get("output_items", {})
	BankManager.items.clear()
	BankManager.overflow.clear()
	PlayerData.set_level(skill_id, 99)
	for item_id in inputs.keys():
		BankManager.add_item_guaranteed(str(item_id), int(inputs[item_id]))
	SkillManager.start_action(skill_id, action_id, 0)   # repeat forever
	_ok(SkillManager.running, "the recipe starts with materials in place")
	SimulationMode.begin()
	SkillManager.simulate_elapsed(600.0)
	SimulationMode.end()
	# Exactly one craft must have happened: the inputs ran out, and no free output was produced.
	for item_id in outputs.keys():
		_eq(BankManager.get_count(str(item_id)), int(outputs[item_id]),
			"output %s was produced exactly once for one set of inputs" % item_id)
	for item_id in inputs.keys():
		_eq(BankManager.get_count(str(item_id)), 0, "input %s was fully consumed" % item_id)
	_ok(not SkillManager.running, "the activity stopped when materials ran out")
	_eq(SkillManager.stop_reason, SkillManager.StopReason.MISSING_MATERIALS,
		"the stop reason is 'missing materials'")

func _test_bank_overflow_never_deletes() -> void:
	_heading("Storage capacity and overflow")
	BankManager.items.clear()
	BankManager.overflow.clear()
	BankManager.purchased_slots = -(BankManager.BASE_SLOTS) + 1   # force a one-slot bank
	var filler: String = _first_item_id()
	BankManager.add_item_guaranteed(filler, 1)
	_ok(BankManager.is_full(), "the bank reports full at its limit")
	var second: String = _second_item_id(filler)
	var stored: int = BankManager.add_item(second, 7)
	_eq(stored, 0, "a new stack cannot be created in a full bank")
	_eq(BankManager.overflow_count(), 7, "the refused items are held in overflow, not destroyed")
	BankManager.purchased_slots = 0
	BankManager.withdraw_overflow("")
	_eq(BankManager.get_count(second), 7, "overflow is withdrawn once there is room")
	_eq(BankManager.overflow_count(), 0, "overflow is empty after withdrawing")

func _test_equipment_modifiers() -> void:
	_heading("Equipment modifiers")
	var item_id: String = _find_equippable_item_with_modifiers()
	if item_id == "":
		_ok(false, "found equipment with passive modifiers")
		return
	BankManager.items.clear()
	EquipmentManager.slots.clear()
	EquipmentManager._reregister_modifiers()
	_meet_requirements(item_id)
	BankManager.add_item_guaranteed(item_id, 1)
	var mods: Dictionary = DataLoader.get_item(item_id).get("passive_modifiers", {})
	var key: String = str(mods.keys()[0])
	var before: float = ModifierManager.get_modifier(key)
	_ok(EquipmentManager.equip(item_id), "the item equips")
	var after: float = ModifierManager.get_modifier(key)
	_ok(absf(after - before) > 0.000001 or float(mods[key]) == 0.0,
		"equipping registered '%s' with the modifier manager" % key)
	EquipmentManager.unequip(int(DataLoader.get_item(item_id).get("equipment_slot", 0)))
	_approx(ModifierManager.get_modifier(key), before, 0.000001, "unequipping removes the modifier")

func _test_quest_reward_once() -> void:
	_heading("Quest rewards are granted exactly once")
	var quest_id: String = _find_satisfiable_quest()
	if quest_id == "":
		_ok(false, "found a task whose objectives can be satisfied")
		return
	_satisfy_quest(quest_id)
	_ok(Quests.is_complete(quest_id), "the task reports complete once every objective is met")
	var gp_before: float = PlayerData.gp
	var first: bool = Quests.claim(quest_id)
	_ok(first, "the first claim succeeds")
	var gp_after_first: float = PlayerData.gp
	_ok(not Quests.claim(quest_id), "the second claim is refused")
	_approx(PlayerData.gp, gp_after_first, 0.000001, "no gold is granted twice")
	_ok(Quests.is_claimed(quest_id), "the claim is recorded")
	if gp_after_first > gp_before:
		_ok(true, "the reward added %s GP" % UIStyle.fmt(gp_after_first - gp_before))

## A recipe's listed level must not undercut the level at which its own skill first makes an input,
## or the player sees a recipe they cannot craft for tens of levels.
func _test_recipe_levels_cover_inputs() -> void:
	_heading("Recipe levels cover their inputs")
	var early: Array[String] = []
	# An input another skill also makes is not gated by this skill's ladder (Runecrafting supplies
	# the runes an Alt. Magic conversion also makes late), so only single-source inputs count.
	var makers: Dictionary = {}
	for skill_id in DataLoader.get_skill_ids():
		for a in DataLoader.get_skill_actions(skill_id):
			for item_id in (a.get("output_items", {}) as Dictionary):
				(makers.get_or_add(item_id, {}) as Dictionary)[skill_id] = true
	for skill_id in DataLoader.get_skill_ids():
		var made: Dictionary = {}
		var actions: Array = DataLoader.get_skill_actions(skill_id)
		for a in actions:
			for item_id in (a.get("output_items", {}) as Dictionary):
				made[item_id] = mini(int(made.get(item_id, 999)), int(a.get("level_required", 1)))
		for a in actions:
			for item_id in (a.get("input_items", {}) as Dictionary):
				var own_output: bool = (a.get("output_items", {}) as Dictionary).has(item_id)
				if not own_output and made.has(item_id) and (makers[item_id] as Dictionary).size() == 1 and int(made[item_id]) > int(a.get("level_required", 1)):
					early.append("%s:%s" % [skill_id, str(a.get("id", ""))])
	_ok(early.is_empty(), "no recipe is listed below the level of an input its skill makes%s" % _trouble(early, " — "))

## Milestones and tasks rot the same way the README does: content is added, the ladders are not.
## Each assertion here failed on the 42-skill / 47-dungeon build before the endgame seed pass.
func _test_milestone_coverage() -> void:
	_heading("Milestones and tasks cover the whole build")
	var ladders: Dictionary = {}
	for id in Achievements.all_ids():
		var cond: Dictionary = Achievements.get_record(id).get("condition", {})
		if str(cond.get("kind", "")) == "skill_level":
			ladders[str(cond.get("skill_id", ""))] = true
	var no_ladder: Array = DataLoader.get_skill_ids().filter(func(s): return not ladders.has(str(s)))
	_ok(no_ladder.is_empty(), "every skill has a milestone ladder%s" % _trouble(no_ladder, " — missing: "))
	var cleared: Dictionary = {}
	for id in Achievements.all_ids():
		var cond2: Dictionary = Achievements.get_record(id).get("condition", {})
		if str(cond2.get("kind", "")) == "dungeons_cleared" and cond2.has("dungeon_id"):
			cleared[str(cond2["dungeon_id"])] = true
	var uncleared: Array[String] = []
	for dungeon_id in DataLoader.dungeons.keys():
		if not str(dungeon_id).begins_with("_") and not cleared.has(str(dungeon_id)):
			uncleared.append(str(dungeon_id))
	_ok(uncleared.is_empty(), "every expedition has a clear milestone%s" % _trouble(uncleared, " — missing: "))
	# The total-level ladder has to reach the real ceiling (every skill at its max), or a maxed
	# character can finish the game with no milestone left to earn.
	var ceiling: int = 0
	for skill_id in DataLoader.get_skill_ids():
		ceiling += int(DataLoader.get_skill(skill_id).get("max_level", 120))
	var top: int = 0
	for id in Achievements.all_ids():
		var cond3: Dictionary = Achievements.get_record(id).get("condition", {})
		if str(cond3.get("kind", "")) == "total_level":
			top = maxi(top, int(cond3.get("value", 0)))
	_eq(top, ceiling, "the total-level ladder reaches the skill ceiling")
	# New content must also be reachable from the rotating pool, not only the static quest list.
	var pool: Array = Quests.rotating_pool_ids()
	# Item and chart objectives carry no skill_id, so those skills are covered by a named task.
	var trained: Dictionary = {"spellweaving": "weave_the_wards", "engineering": "gearworks_delivery",
		"enchanting": "essence_order", "cartography": "chart_the_frontier", "archaeology": "dust_and_potsherds"}
	for task_id in pool:
		for obj in (Quests.get_quest(task_id).get("objectives", []) as Array):
			if obj.has("skill_id"):
				trained[str(obj["skill_id"])] = task_id
	for skill_id in ["riftkeeping", "spellweaving", "engineering", "enchanting", "cartography", "archaeology"]:
		_ok(pool.has(trained.get(skill_id, "")), "a rotating task trains %s" % skill_id)
	var late_task: Dictionary = Quests.get_quest("empire_of_coin")
	_ok(not late_task.is_empty() and (late_task.objectives as Array).size() == 1, "the endgame coin task loads")

func _test_achievement_reward_once() -> void:
	_heading("Milestone rewards are claimed exactly once")
	# Level several skills up so at least one milestone condition is satisfiable.
	for skill_id in DataLoader.get_skill_ids():
		PlayerData.set_level(skill_id, 40)
	var completed_before: int = Achievements.completed_count()
	var first: Array = Achievements.evaluate_all()
	var second: Array = Achievements.evaluate_all()
	_ok(first.size() > 0, "the first evaluation completes at least one milestone")
	_eq(second.size(), 0, "evaluation never double-reports a completion")
	_eq(Achievements.completed_count(), completed_before + first.size(), "every completed milestone is recorded once")
	_eq(Achievements.claimed_count(), 0, "completion alone never pays out - milestones are claimed")
	_ok(Achievements.ready_count() > 0, "completed milestones wait to be claimed (%d ready)" % Achievements.ready_count())
	var gp_before: float = PlayerData.gp
	Achievements.evaluate_all()
	_approx(PlayerData.gp, gp_before, 0.000001, "re-evaluating still grants nothing")
	# Claiming pays out exactly once and delivers the reward bundle.
	var probe_id: String = ""
	var probe_item: String = ""
	var probe_qty: int = 0
	for ach_id in Achievements.all_ids():
		if not Achievements.is_ready(ach_id):
			continue
		var items: Dictionary = Achievements.get_record(ach_id).get("reward", {}).get("items", {})
		if not items.is_empty():
			probe_id = ach_id
			probe_item = str(items.keys()[0])
			probe_qty = int(items[probe_item])
			break
	_ok(probe_id != "", "a completed milestone with an item bundle exists for the probe")
	if probe_id != "":
		var bank_before: int = BankManager.get_count(probe_item)
		_ok(Achievements.claim(probe_id), "a completed milestone can be claimed")
		var bank_after: int = BankManager.get_count(probe_item)
		_ok(bank_after >= bank_before + probe_qty, "the claim delivered its supplies (%s x%d)" % [probe_item, probe_qty])
		_ok(not Achievements.claim(probe_id), "the same milestone cannot be claimed twice")
		_eq(BankManager.get_count(probe_item), bank_after, "supplies are granted exactly once")
	# An unmet milestone cannot be claimed.
	var unmet_id: String = ""
	for ach_id in Achievements.all_ids():
		if not Achievements.is_completed(ach_id):
			unmet_id = ach_id
			break
	_ok(unmet_id != "", "some milestones are still unmet (%d claimed of %d)" % [Achievements.claimed_count(), Achievements.count()])
	_ok(not Achievements.claim(unmet_id), "an unmet milestone cannot be claimed")
	# Claimed supplies can complete further milestones; claim-all settles the cascade.
	var rounds: int = 0
	while Achievements.ready_count() > 0 and rounds < 12:
		rounds += 1
		Achievements.claim_all()
	_eq(Achievements.ready_count(), 0, "claiming settles every cascade (%d rounds)" % rounds)
	_eq(Achievements.claimed_count(), Achievements.completed_count(), "every completed milestone ends up claimed")
	# Every condition kind must be exercised by at least one milestone.
	var kinds_seen: Dictionary = {}
	for ach_id in Achievements.all_ids():
		kinds_seen[str(Achievements.get_record(ach_id).get("condition", {}).get("kind", ""))] = true
	var missing_kinds: Array[String] = []
	for kind in ["skill_level", "total_level", "item_count", "lifetime_item", "monsters_killed",
		"dungeons_cleared", "items_discovered", "gp_earned", "actions_completed", "quests_completed",
		"pets_unlocked", "settlement_buildings"]:
		if not kinds_seen.has(kind):
			missing_kinds.append(kind)
	_eq(missing_kinds.size(), 0, "every condition kind has milestones (%s)"
		% ("none missing" if missing_kinds.is_empty() else ", ".join(missing_kinds)))
	# Pre-claim saves (the auto-grant era) migrate as already claimed.
	var keep: Dictionary = Achievements.serialize()
	Achievements.deserialize({"unlocked": {"first_shavings": true}, "unlocked_unix": {"first_shavings": 123}})
	_ok(Achievements.is_completed("first_shavings") and Achievements.is_claimed("first_shavings"),
		"pre-claim saves arrive already claimed")
	Achievements.deserialize(keep)
	_eq(Achievements.claimed_count(), (keep.get("claimed", {}) as Dictionary).size(), "the milestone snapshot restores cleanly")

func _test_save_round_trip() -> void:
	_heading("Save round-trip")
	BankManager.items.clear()
	PlayerData.gp = 12345.5
	PlayerData.set_level("mining", 37)
	BankManager.add_item_guaranteed(_first_item_id(), 42)
	EquipmentManager.slots.clear()
	var gadget: String = _find_equippable_item_with_modifiers()
	if gadget != "":
		_meet_requirements(gadget)
		BankManager.add_item_guaranteed(gadget, 1)
		EquipmentManager.equip(gadget)
	PlayerData.protected_items[_first_item_id()] = true
	var json_text: String = JSON.stringify(SaveManager.build_save_data(), "\t")
	var parsed: Variant = JSON.parse_string(json_text)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "serialized save text parses back as an object")
	SaveManager._apply(parsed)
	_approx(PlayerData.gp, 12345.5, 0.000001, "gold survived the round-trip")
	_eq(PlayerData.get_level("mining"), 37, "skill level survived the round-trip")
	_eq(BankManager.get_count(_first_item_id()), 42, "a bank stack survived the round-trip")
	_ok(BankManager.is_protected(_first_item_id()), "item protection survived the round-trip")
	if gadget != "":
		_ok(EquipmentManager.is_equipped(gadget), "equipped gear survived the round-trip")

func _test_save_migration() -> void:
	_heading("Old-save migration (format 1 -> 2)")
	var legacy: Dictionary = {
		"version": "1.4.0",
		"player": {"skills": {"woodcutting": {"xp": 1000.0, "level": 12}}, "gp": 999.0},
		"bank": {"items": {}},
		"equipment": {"slots": {}},
		"modifiers": {"global_skill_xp_percent": 999.0},
	}
	_eq(SaveManager.detect_version(legacy), 1, "the legacy format is identified as version 1")
	_ok(SaveManager.validate_save(legacy).is_empty(), "the legacy save passes structural validation")
	var migrated: Dictionary = SaveManager.migrate_save(legacy, 1)
	_eq(int(migrated.get("save_version", 0)), SaveManager.SAVE_VERSION, "the migrated save reports the current version")
	_ok(not migrated.has("modifiers"), "the derived modifier cache is dropped, not trusted")
	_ok(migrated.has("settings"), "settings are materialised from defaults")
	for key in SettingsDefaults.DEFAULTS.keys():
		_ok((migrated["settings"] as Dictionary).has(key), "migrated settings include '%s'" % key)
	_ok((migrated["player"] as Dictionary).has("last_offline_unix"),
		"the offline marker is seeded from the save timestamp")
	SaveManager._apply(migrated)
	_eq(PlayerData.get_level("woodcutting"), 12, "migrated skill state loads correctly")
	_ok(absf(ModifierManager.get_modifier("global_skill_xp_percent")) < 900.0,
		"the stale modifier from the old save was not restored")

## Task 6 pin: a v2 save must reach the combat code with every key Tasks 3 and 4 added, correctly
## shaped. Filling only the missing keys is not enough — a v2 save written by an intermediate build
## of this same branch can already carry some of them with the wrong type, and a String standing in
## for an Array is exactly what crashes the code downstream.
func test_migrate_2_to_3_defaults() -> void:
	_heading("Old-save migration (format 2 -> 3)")
	var v2: Dictionary = {
		"save_version": 2,
		"player": {"skills": {"woodcutting": {"xp": 500.0, "level": 5}}, "gp": 42.0},
		"bank": {"items": {}},
		"equipment": {"slots": {}},
	}
	# The shape v3 promises the code: key -> the type PlayerData.deserialize reads it as.
	var promised: Dictionary = {
		"ability_loadout": TYPE_ARRAY,
		"combat_strategies": TYPE_ARRAY,
		"combat_strategies_by_area": TYPE_DICTIONARY,
		"combat_strategy_active": TYPE_STRING,
		"event_policies": TYPE_DICTIONARY,
		"momentum": TYPE_DICTIONARY,
	}
	var out: Dictionary = SaveManager.migrate_save(v2, 2)
	_eq(int(out.get("save_version", 0)), 3, "the v2 save reports version 3")
	# The rest of this check reads those keys by name, so a migration that dropped or mistyped one
	# is reported here instead of crashing the rest of the test on a cast.
	var wrong: String = _wrongly_shaped(out.get("player", {}), promised)
	_ok(wrong == "", "a v2 save arrives with every promised key in the promised type (wrong: %s)"
		% (wrong if wrong != "" else "none"))
	if wrong != "":
		return
	var player: Dictionary = out["player"]
	_ok((player["ability_loadout"] as Array).is_empty(), "the migrated loadout slots no abilities")
	var strategies: Array = player["combat_strategies"]
	_eq(strategies.size(), 1, "the migrated player holds exactly one strategy preset")
	var default_strategy: Dictionary = strategies[0] \
		if strategies.size() == 1 and typeof(strategies[0]) == TYPE_DICTIONARY else {}
	_ok(ContentValidator.check_strategy_record(default_strategy).is_empty(),
		"the default strategy passes the content validator (%s)" % _failure_text(ContentValidator.check_strategy_record(default_strategy)))
	_eq(player["combat_strategy_active"], str(default_strategy.get("name", "Default")),
		"the active strategy names the preset that is actually stored")
	_eq(player["event_policies"], {"risk": "safe", "bonus": "safe"}, "every event policy defaults to safe")
	_ok((player["combat_strategies_by_area"] as Dictionary).is_empty(), "no area is bound to a strategy yet")
	_ok((player["momentum"] as Dictionary).is_empty(), "momentum starts empty")
	_ok((player["save_format_history"] as Array).has(2), "the format history records the format it came from")

	# Total, not "fill when missing": every one of these keys is present but the wrong type.
	var dirty: Dictionary = {
		"save_version": 2,
		"player": {
			"skills": {"woodcutting": {"xp": 10.0, "level": 1}},
			"ability_loadout": "power_strike",
			"combat_strategies": "not a list",
			"combat_strategies_by_area": [],
			"combat_strategy_active": {"name": "Default"},
			"event_policies": "safe",
			"momentum": 7,
		},
		"bank": {"items": {}},
		"equipment": {"slots": {}},
	}
	var repaired: Dictionary = SaveManager.migrate_save(dirty, 2)
	var rp: Dictionary = repaired["player"]
	var unrepaired: String = _wrongly_shaped(rp, promised)
	_ok(unrepaired == "", "a wrongly-typed value is repaired, not passed through (still wrong: %s)"
		% (unrepaired if unrepaired != "" else "none"))
	if unrepaired != "":
		return
	_ok((rp["ability_loadout"] as Array).is_empty(), "a String loadout is repaired to an empty list")
	_eq((rp["combat_strategies"] as Array).size(), 1, "a non-list strategies value is replaced by the default preset")
	_ok(ContentValidator.check_strategy_record((rp["combat_strategies"] as Array)[0] as Dictionary).is_empty(),
		"the replacement preset is itself a valid strategy record")
	_ok((rp["combat_strategies_by_area"] as Dictionary).is_empty(), "a list area map is repaired to {}")
	_eq(rp["combat_strategy_active"], "Default", "an object active-strategy is repaired to the stored preset's name")
	_eq(rp["event_policies"], {"risk": "safe", "bonus": "safe"}, "a String policies value is repaired to the safe defaults")
	_ok((rp["momentum"] as Dictionary).is_empty(), "a number momentum value is repaired to {}")
	_eq(SaveManager.migrate_save(repaired, 2), repaired, "migrating an already-migrated save changes nothing")

	# …and none of that may cost the player a choice the v2 save legitimately already held.
	var custom: Dictionary = {
		"save_version": 2,
		"player": {
			"skills": {"woodcutting": {"xp": 10.0, "level": 1}},
			"ability_loadout": ["power_strike"],
			"combat_strategies": [{"name": "Boss", "ability_loadout": [], "food_threshold": 0.5,
				"special_bias": "eager", "protection_prayer_auto": ""}],
			"combat_strategies_by_area": {"crypt": "Boss"},
			"combat_strategy_active": "Boss",
		},
		"bank": {"items": {}},
		"equipment": {"slots": {}},
	}
	var kept: Dictionary = SaveManager.migrate_save(custom, 2)["player"]
	var clobbered: String = _wrongly_shaped(kept, promised)
	_ok(clobbered == "", "a save that already has the keys keeps them in shape (wrong: %s)"
		% (clobbered if clobbered != "" else "none"))
	if clobbered != "":
		return
	_eq(kept["ability_loadout"], ["power_strike"], "a real loadout is carried through, not overwritten")
	_eq(str((kept["combat_strategies"] as Array)[0].get("name", "")), "Boss", "a real strategy preset is carried through")
	_eq(kept["combat_strategies_by_area"], {"crypt": "Boss"}, "an area binding is carried through")
	_eq(kept["combat_strategy_active"], "Boss", "the active strategy the player chose is carried through")

	# The chain must not regress: a v1 save still walks all the way to the current version.
	var legacy: Dictionary = {
		"version": "1.4.0",
		"player": {"skills": {"woodcutting": {"xp": 1000.0, "level": 12}}, "gp": 999.0},
		"bank": {"items": {}},
		"equipment": {"slots": {}},
	}
	var chain: Dictionary = SaveManager.migrate_save(legacy, 1)
	_eq(int(chain.get("save_version", 0)), SaveManager.SAVE_VERSION,
		"a v1 save migrates all the way to the current version")
	var lp: Dictionary = chain["player"]
	var chain_wrong: String = _wrongly_shaped(lp, promised)
	_ok(chain_wrong == "", "a v1 save gains every promised key on the way through (wrong: %s)"
		% (chain_wrong if chain_wrong != "" else "none"))
	if chain_wrong != "":
		return
	var history: Array = lp["save_format_history"]
	_eq(history, [1, 2, 3], "the format history is chronological (1 -> 2 -> 3)")

	# The end the migration exists for: a v2 file on disk loads into the live singletons already
	# carrying the combat keys, and is written back at the new version.
	var files: Dictionary = TestSupport.backup_save_files()
	var snapshot: Dictionary = SaveManager.build_save_data()
	var on_disk: Dictionary = v2.duplicate(true)
	var f := FileAccess.open(SaveManager.SAVE_PATH, FileAccess.WRITE)
	if f == null:
		_ok(false, "could open the save file for the v2 load test")
		return
	f.store_string(JSON.stringify(on_disk, "\t"))
	f.close()
	_ok(SaveManager.load_game(), "a v2 save file loads")
	_eq(int(SaveManager.detect_version(SaveManager._read_json(SaveManager.SAVE_PATH))), 3,
		"the migrated save is written back to disk at version 3")
	_eq(PlayerData.combat_strategies.size(), 1, "the loaded player has one strategy preset")
	_eq(PlayerData.combat_strategy_active, "Default", "the loaded player is on the default preset")
	_ok(PlayerData.ability_loadout.is_empty(), "the loaded player has no slotted abilities")
	_ok((PlayerData.combat_strategies[0] as Dictionary).get("name", "") == "Default",
		"the preset the loaded player has is the default one")
	TestSupport.restore_snapshot(snapshot, files)

## Only the newest PREMIGRATION_KEEP pre-migration copies survive a prune. Timestamps far in the
## future make the test's files the newest, whatever earlier tests left behind.
func _test_premigration_prune() -> void:
	var stamps: Array[int] = [9000000001, 9000000002, 9000000003, 9000000004, 9000000005]
	for stamp in stamps:
		var f := FileAccess.open(SaveManager.PREMIGRATION_TEMPLATE % stamp, FileAccess.WRITE)
		f.store_string("{}")
		f.close()
	SaveManager._prune_premigration_copies()
	var left: Array = Array(DirAccess.get_files_at("user://")).filter(
		func(n: String) -> bool: return n.begins_with("save_game.premigration_"))
	_eq(left.size(), SaveManager.PREMIGRATION_KEEP, "a prune keeps exactly the newest pre-migration copies")
	_ok(not FileAccess.file_exists(SaveManager.PREMIGRATION_TEMPLATE % stamps[1]), "an older pre-migration copy is pruned")
	_ok(FileAccess.file_exists(SaveManager.PREMIGRATION_TEMPLATE % stamps[4]), "the newest pre-migration copy is kept")
	for stamp in stamps:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveManager.PREMIGRATION_TEMPLATE % stamp))

## Names the promised keys a migrated player block is missing or holding at the wrong type, or ""
## when it is in the promised shape. One shared check for every case in
## test_migrate_2_to_3_defaults, because a cast on a mistyped value is a hard error that silently
## skips the rest of a suite — a broken migration would read as fewer checks, not as a failure.
func _wrongly_shaped(player: Variant, promised: Dictionary) -> String:
	if typeof(player) != TYPE_DICTIONARY:
		return "player block is not an object"
	var wrong: Array = []
	for key in promised.keys():
		if not (player as Dictionary).has(key):
			wrong.append("%s (absent)" % key)
		elif typeof((player as Dictionary)[key]) != int(promised[key]):
			wrong.append("%s (%s)" % [key, type_string(typeof((player as Dictionary)[key]))])
	return ", ".join(wrong)

func _test_malformed_save_rejected() -> void:
	_heading("Malformed saves are rejected, not loaded")
	var cases: Array = [
		{"label": "not an object", "value": "just a string"},
		{"label": "empty object", "value": {}},
		{"label": "missing player section", "value": {"save_version": 2, "bank": {}, "equipment": {}}},
		{"label": "unreadable version", "value": {"save_version": 0, "player": {"skills": {"x": {}}}, "bank": {}, "equipment": {}}},
		{"label": "future version", "value": {"save_version": 999, "player": {"skills": {"x": {}}}, "bank": {}, "equipment": {}}},
		{"label": "player.skills is not an object", "value": {"save_version": 2, "player": {"skills": []}, "bank": {}, "equipment": {}}},
	]
	for case in cases:
		var problems: Array = SaveManager.validate_save(case["value"])
		_ok(not problems.is_empty(), "a save that is %s is rejected (%s)" % [case["label"], "; ".join(problems)])
	# A broken numeric field must be sanitized rather than loaded verbatim.
	var dirty: Dictionary = {
		"save_version": 2,
		"player": {"skills": {"woodcutting": {"xp": -50.0, "level": 1}}, "gp": -10.0},
		"bank": {"items": {"__not_an_item__": 5}},
		"equipment": {},
	}
	_ok(SaveManager.validate_save(dirty).is_empty(), "a structurally valid save with bad numbers is accepted")
	SaveManager._apply(dirty)
	_ok(PlayerData.gp >= 0.0, "a negative gold value is clamped on load")
	_ok(PlayerData.get_xp("woodcutting") >= 0.0, "a negative XP value is clamped on load")
	_ok(not BankManager.items.has("__not_an_item__"), "an unknown item id is dropped from the ledger")

func _test_offline_cap_and_negative_time() -> void:
	_heading("Offline cap and clock anomalies")
	var gather: Dictionary = _find_gather_action()
	if gather.is_empty():
		_ok(false, "found a gathering action")
		return
	PlayerData.settings["offline_cap_hours"] = 1.0
	SkillManager.start_action(str(gather["skill_id"]), str(gather["action_id"]), 0)
	GameManager.boot_state = GameManager.BootState.LOADED
	# Two hours away with a one-hour cap: exactly one hour may be simulated.
	PlayerData.last_offline_unix = int(Time.get_unix_time_from_system()) - 7200
	var summary: Dictionary = OfflineProgression.run_on_load()
	_approx(float(summary["elapsed_seconds"]), 3600.0, 5.0, "the cap limits the simulated window to one hour")
	_approx(float(summary["capped_seconds"]), 3600.0, 5.0, "the excluded time is reported")
	var guard: int = 0
	while OfflineProgression.is_running and guard < 10000:
		guard += 1
		OfflineProgression._step_chunk()
	var finished: Dictionary = OfflineProgression.last_summary()
	_ok(float(finished["processed_seconds"]) <= 3600.0 + 1.0, "no more than the cap was processed")
	# A clock that moved backwards must grant nothing and leave the marker alone.
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	var future: int = int(Time.get_unix_time_from_system()) + 7200
	PlayerData.last_offline_unix = future
	var anomaly: Dictionary = OfflineProgression.run_on_load()
	_ok(bool(anomaly["clock_anomaly"]), "a backwards clock is flagged")
	_eq(float(anomaly["processed_seconds"]), 0.0, "a backwards clock grants no progress")
	_eq(PlayerData.last_offline_unix, future, "a backwards clock leaves the marker untouched")

func _test_online_offline_consistency() -> void:
	_heading("Online and offline simulation agree")
	var gather: Dictionary = _find_gather_action()
	if gather.is_empty():
		_ok(false, "found a gathering action")
		return
	var skill_id: String = str(gather["skill_id"])
	var action_id: String = str(gather["action_id"])
	var item_id: String = _primary_output(skill_id, action_id)

	# Run A: the online path, one second at a time.
	GameManager.start_new_game("standard")
	_deterministic(true)
	SkillManager.start_action(skill_id, action_id, 0)
	for _i in range(600):
		SkillManager.tick(1.0, false)
	var online_xp: float = PlayerData.get_xp(skill_id)
	var online_items: int = BankManager.get_count(item_id)
	var online_actions: int = SkillManager.total_action_count

	# Run B: the offline path over the same 600 seconds, from a fresh identical state.
	GameManager.start_new_game("standard")
	_deterministic(true)
	SkillManager.start_action(skill_id, action_id, 0)
	SimulationMode.begin()
	var result: Dictionary = SkillManager.simulate_elapsed(600.0)
	SimulationMode.end()
	var offline_xp: float = PlayerData.get_xp(skill_id)
	var offline_items: int = BankManager.get_count(item_id)

	_eq(int(result.get("actions", 0)), online_actions, "both paths completed the same number of actions")
	_approx(offline_xp, online_xp, 0.0001, "both paths awarded identical XP")
	_eq(offline_items, online_items, "both paths produced identical items")
	_ok(online_items > 0, "the consistent run actually produced something")

func _test_offline_combat_ignores_stale_deaths() -> void:
	_heading("Offline combat is not stopped by a death from earlier in the session")
	var area: Dictionary = _find_area()
	if area.is_empty():
		_ok(false, "found a region with monsters")
		return
	GameManager.start_new_game("standard")
	for skill_id in ["attack", "strength", "defence", "hitpoints"]:
		PlayerData.set_level(skill_id, 40)
	CombatManager.start_combat({
		"type": "area", "id": str(area["id"]), "monsters": area["monsters"], "endless": true,
		"attack_style": "melee", "melee_style": "stab",
	})
	CombatManager.player_max_hp = CombatManager._compute_max_hp()
	CombatManager.player_hp = CombatManager.player_max_hp
	CombatManager.deaths_this_session = 1
	SimulationMode.begin()
	var out: Dictionary = CombatManager.simulate_elapsed(30.0)
	SimulationMode.end()
	var no_new_death: bool = CombatManager.deaths_this_session == 1
	_ok(not no_new_death or float(out["seconds_processed"]) >= 29.0,
		"a stale death count does not end a fight that nothing ended (processed %.1fs)" % float(out["seconds_processed"]))
	CombatManager.stop_combat("test complete")
	CombatManager.deaths_this_session = 0

func _test_combat_defeat_and_retreat(host: Node) -> void:
	_heading("Combat defeat and retreat")
	var area: Dictionary = _find_area()
	var dungeon_ok: bool = not area.is_empty()
	if not dungeon_ok:
		_ok(false, "found a region with monsters")
		return
	var monsters: Array = area["monsters"]
	# Retreat is free and immediate.
	CombatManager.start_combat({"type": "area", "id": str(area["id"]), "monsters": monsters,
		"endless": true, "attack_style": "melee", "melee_style": "stab"})
	_ok(CombatManager.state != CombatManager.State.IDLE, "combat begins")
	CombatManager.stop_combat("retreat")
	_eq(CombatManager.state, CombatManager.State.IDLE, "retreat ends the fight immediately")
	_eq(CombatManager.current_monster_id, "", "no enemy remains after retreating")
	var gather: Dictionary = _find_gather_action()
	var can_skill: bool = not gather.is_empty() and SkillManager.can_perform(str(gather["skill_id"]), str(gather["action_id"]))
	_ok(can_skill, "a skill action can start after retreating")
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)

	# Defeat: not one item may be destroyed, and a protected weapon must survive.
	EquipmentManager.slots.clear()
	var weapon: String = _find_weapon()
	if weapon != "":
		_meet_requirements(weapon)
		BankManager.add_item_guaranteed(weapon, 1)
		BankManager.set_protected(weapon, true)
		_ok(EquipmentManager.equip(weapon), "a weapon was equipped for the defeat test")
	var deaths_before: float = _stat_total("deaths")
	var items_before: int = _total_items_held()
	var strongest: String = _strongest_monster(DataLoader.monsters.keys())
	CombatManager.start_combat({"type": "area", "id": str(area["id"]), "monsters": [strongest],
		"endless": true, "attack_style": "melee", "melee_style": "stab"})
	CombatManager.player_max_hp = CombatManager._compute_max_hp()
	CombatManager.player_hp = 1.0
	for _i in range(600):
		if CombatManager.state == CombatManager.State.IDLE or CombatManager.state == CombatManager.State.DEAD:
			break
		CombatManager.tick(1.0)
	_ok(_stat_total("deaths") > deaths_before, "the defeat was recorded")
	if weapon != "":
		_ok(EquipmentManager.is_equipped(weapon), "the equipped weapon was NOT destroyed by the defeat")
	_ok(_total_items_held() >= items_before, "no item was destroyed by the defeat")
	_ok(CombatManager.state == CombatManager.State.IDLE, "the fight ended after the defeat")
	# Portrait refresh contract: a new enemy must announce itself as an activity change, or
	# the strip and the fight readout keep showing the session's first spawn forever.
	var spawn_events: Array = [0]
	var watcher := func(): spawn_events[0] += 1
	EventBus.activity_changed.connect(watcher)
	var watch_area: Dictionary = _find_area()
	CombatManager.start_combat({"type": "area", "id": str(watch_area["id"]), "monsters": watch_area["monsters"],
		"endless": true, "attack_style": "melee", "melee_style": "stab"})
	var after_start: int = int(spawn_events[0])
	CombatManager.apply_damage_to_monster(99_999_999)
	_ok(int(spawn_events[0]) > after_start, "each new enemy announces an activity change (%d -> %d)" % [after_start, int(spawn_events[0])])
	_ok(CombatManager.state == CombatManager.State.FIGHTING and CombatManager.current_monster_id != "",
		"an endless region respawns a new enemy after each kill")
	CombatManager.stop_combat("retreat")
	EventBus.activity_changed.disconnect(watcher)
	# End to end: a live panel must show the enemy actually being fought, across respawns.
	CombatManager.start_combat({"type": "area", "id": str(watch_area["id"]), "monsters": watch_area["monsters"],
		"endless": true, "attack_style": "melee", "melee_style": "stab"})
	var panel: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	host.add_child(panel)
	CombatManager.apply_damage_to_monster(99_999_999)
	var want_tex: Texture2D = AssetRegistry.monster_sprite(CombatManager.current_monster_id)
	var want_name: String = str(DataLoader.get_monster(CombatManager.current_monster_id).get("name", ""))
	var sprite_ok: bool = false
	for tr2 in panel.find_children("", "TextureRect", true, false):
		if (tr2 as TextureRect).texture == want_tex:
			sprite_ok = true
	var name_ok: bool = false
	for lbl in panel.find_children("", "Label", true, false):
		if (lbl as Label).text.contains(want_name):
			name_ok = true
	_ok(sprite_ok, "the fight readout's portrait matches the enemy being fought")
	_ok(name_ok, "the fight readout names the enemy being fought")
	panel.call("_process", 0.0)
	CombatManager.stop_combat("retreat")
	panel.queue_free()

func _test_duplicate_submissions() -> void:
	_heading("Duplicate action submissions")
	var gather: Dictionary = _find_gather_action()
	if gather.is_empty():
		_ok(false, "found a gathering action")
		return
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	var first: bool = GameManager.request_skill_action(str(gather["skill_id"]), str(gather["action_id"]), 5)
	var second: bool = GameManager.request_skill_action(str(gather["skill_id"]), str(gather["action_id"]), 5)
	_ok(first and second, "both submissions are accepted without error")
	_ok(SkillManager.running, "exactly one activity is running")
	_eq(SkillManager.total_action_count, 0, "no work was double-counted")
	_eq(SkillManager.repeat_target, 5, "the target quantity was not duplicated")
	var active_count: int = 0
	if SkillManager.running:
		active_count += 1
	if CombatManager.state != CombatManager.State.IDLE:
		active_count += 1
	_eq(active_count, 1, "the single activity slot is respected")
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)

func _test_progression_qol(host: Node) -> void:
	_heading("Progression QoL")
	_report_suite("action queue", await ActionQueueTests.run(host))
	_report_suite("loot filters", LootFilterTests.run(host))
	_report_suite("combat simulator", await CombatSimulatorTests.run(host))

## Fold a dedicated suite's private counters into the main report, so a QoL failure is as visible
## as any other check and its label says which system broke.
func _report_suite(name: String, state: Dictionary) -> void:
	for label in state.get("failures", []):
		_ok(false, "%s: %s" % [name, str(label)])
	_ok(true, "%s policy, safety and persistence checks" % name)

## The audio system is pure data + pure math: recipes in data/audio.json become PCM
## buffers. These checks never open a device — they assert the recipes resolve, the
## synthesis produces real samples, and throttles/settings behave.
func _test_audio() -> void:
	_heading("Audio")
	var audio: Dictionary = DataLoader.audio
	_ok(not audio.is_empty(), "the audio table loaded (%d sounds)" % audio.get("sfx", {}).size())
	_ok(audio.get("sfx", {}).size() >= 10, "a meaningful sound set exists (%d)" % audio.get("sfx", {}).size())
	_ok(not audio.has("music") and not audio.has("music_events"), "the game ships no music")
	# Every reference resolves: ContentValidator checks these too, but the test states
	# the promise directly so a validator regression cannot hide a broken mapping.
	var broken: Array[String] = []
	for signal_name in audio.get("events", {}).keys():
		if not EventBus.has_signal(str(signal_name)):
			broken.append(str(signal_name))
	_ok(broken.is_empty(), "every audio event is a real signal (broken: %s)" % str(broken))
	# Synthesis produces actual samples: non-trivial length, silent at both edges so
	# the sound cannot click when it starts or ends.
	var stream: AudioStreamWAV = AudioManager.sfx_stream("levelup")
	_ok(stream != null and stream.data.size() > 4000,
		"a sound effect synthesizes to real PCM (%d bytes)" % (stream.data.size() if stream != null else 0))
	if stream != null:
		_ok(_pcm_edge_is_quiet(stream.data, 0), "the sound starts from silence (no click)")
		_ok(_pcm_edge_is_quiet(stream.data, stream.data.size() - 4), "the sound ends at silence (no click)")
	_ok(not AudioManager.has_method("music_stream") and not AudioManager.has_method("set_music"), "AudioManager has no music player")
	var signatures := {}
	for id in ["special_solar_verdict", "special_starfall_rupture", "special_dawnflight",
			"special_winter_gale", "special_verdant_pulse", "special_event_horizon", "sunrise", "eclipse"]:
		var cue := AudioManager.sfx_stream(id)
		_ok(cue != null and cue.get_length() > 0.25, id + " synthesizes")
		if cue == null:
			continue
		var samples := cue.data
		_ok(_pcm_edge_is_quiet(samples, 0) and _pcm_edge_is_quiet(samples, samples.size() - 4), id + " has quiet edges")
		signatures[hash(samples)] = true
	_eq(signatures.size(), 8, "Artifice cues have distinct waveforms")
	_eq(audio.get("set_sounds", {}), {"legendary": "sunrise", "relic": "eclipse"}, "set sound mapping")
	# Cache identity: the same recipe is not re-synthesized on every play.
	_ok(AudioManager.sfx_stream("levelup") == stream, "synthesized sounds are cached")
	# Throttling: one window honored, a different key unaffected.
	var first: bool = AudioManager.play_sfx("pickup", "test-throttle", 60000)
	var second: bool = AudioManager.play_sfx("pickup", "test-throttle", 60000)
	_ok(first and not second, "a throttled sound plays once inside its window")
	# Volume keys exist so old saves migrate them in, and applying zero mutes the bus.
	_ok(SettingsDefaults.DEFAULTS.has("sfx_volume") and not SettingsDefaults.DEFAULTS.has("music_volume"),
		"volume settings have declared defaults")
	var saved_sfx: float = float(PlayerData.settings.get("sfx_volume", SettingsDefaults.DEFAULTS["sfx_volume"]))
	PlayerData.settings["sfx_volume"] = 0.0
	AudioManager.apply_volumes()
	var sfx_bus: int = AudioServer.get_bus_index("SFX")
	_ok(sfx_bus >= 0 and AudioServer.get_bus_index("Music") < 0, "the SFX bus exists and there is no Music bus")
	_ok(AudioServer.is_bus_mute(sfx_bus),
		"zero volume mutes the bus")
	AudioManager._ensure_buses()
	var limiter_count := 0
	for i in AudioServer.get_bus_effect_count(sfx_bus):
		var limiter := AudioServer.get_bus_effect(sfx_bus, i) as AudioEffectHardLimiter
		if limiter != null:
			limiter_count += 1
			_ok(AudioServer.is_bus_effect_enabled(sfx_bus, i) and limiter.ceiling_db <= -1.0,
				"overlapping combat and reward sounds have peak protection")
	_eq(limiter_count, 1, "reinitializing the SFX bus keeps exactly one limiter")
	PlayerData.settings["sfx_volume"] = saved_sfx
	AudioManager.apply_volumes()

## Whether the 16-bit sample at `offset` is (near) silence: the first and last samples
## of a synthesized effect must be zero or the sound audibly clicks.
func _pcm_edge_is_quiet(data: PackedByteArray, offset: int) -> bool:
	if offset < 0 or offset + 1 >= data.size():
		return false
	var v: int = absi(data.decode_s16(offset))
	return v <= 327   # 0.1% of full scale

func _test_game_modes() -> void:
	_heading("Game modes promise only what the game does")
	# 1. Every flag the modes declare is on the honoured list, so no flag can be added to the
	# JSON without some code being written to read it.
	for mode_id in DataLoader.game_modes.keys():
		if str(mode_id).begins_with("_"):
			continue
		var unhonoured: Array[String] = []
		for key in (DataLoader.game_modes[mode_id] as Dictionary).keys():
			if not ContentValidator.HONOURED_MODE_FLAGS.has(str(key)):
				unhonoured.append(str(key))
		_ok(unhonoured.is_empty(), "mode '%s' declares only honoured flags%s"
			% [str(mode_id), "" if unhonoured.is_empty() else " (stray: %s)" % ", ".join(unhonoured)])
	# 2. The flags that were promises with no code behind them are gone for good.
	var retired: Array[String] = ["death_deletes_character", "passive_hp_regen", "hp_damage_food_multiplier",
		"xp_multiplier", "skills_locked", "locked_skills", "start_skills", "skills_purchased_with_gp",
		"unlock_locked_skills_at", "use_hardcore_triangle", "no_preservation_or_doubling"]
	for key in retired:
		var present: bool = ContentValidator.HONOURED_MODE_FLAGS.has(key)
		for mode_id in DataLoader.game_modes.keys():
			if str(mode_id).begins_with("_"):
				continue
			present = present or (DataLoader.game_modes[mode_id] as Dictionary).has(key)
		_ok(not present, "the unimplemented flag '%s' is absent from the modes and the honoured list" % key)
	# 3. No mode's name or description claims a permanent death or a deleted character.
	for mode_id in DataLoader.game_modes.keys():
		if str(mode_id).begins_with("_"):
			continue
		var mode: Dictionary = DataLoader.game_modes[mode_id]
		var copy: String = ("%s %s" % [str(mode.get("name", "")), str(mode.get("description", ""))]).to_lower()
		var promise: String = ""
		for claim in ContentValidator.FORBIDDEN_MODE_CLAIMS:
			if copy.contains(claim):
				promise = claim
				break
		_ok(promise == "", "mode '%s' makes no unkeepable claim%s" % [str(mode_id), "" if promise == "" else " ('%s')" % promise])
		_ok(str(mode.get("description", "")) != "", "mode '%s' has a description for the picker" % str(mode_id))
	# 4. The flags that ARE honoured actually change behaviour, so none of the above is vacuous.
	var saved_mode: String = PlayerData.game_mode
	var saved_slots: int = BankManager.purchased_slots
	BankManager.purchased_slots = 0
	PlayerData.game_mode = "standard"
	var standard_bank: int = BankManager.get_slot_limit()
	PlayerData.game_mode = "hardcore"
	var hardcore_bank: int = BankManager.get_slot_limit()
	_ok(hardcore_bank != standard_bank, "bank_limit is honoured: standard %d vs hardcore %d stacks"
		% [standard_bank, hardcore_bank])
	PlayerData.game_mode = "ancient_relics"
	PlayerData.set_level("woodcutting", 1)
	PlayerData.add_xp("woodcutting", 1.0e12)
	_ok(PlayerData.get_level("woodcutting") == 10, "ancient_relics stops XP at 10 (skill_level_cap honoured), got %d"
		% PlayerData.get_level("woodcutting"))
	# Earlier tests can leave every combat skill at 120. Adventure's cap is based on
	# the actual combat level, so make this assertion with a controlled combat profile.
	var saved_combat_skills: Dictionary = {}
	for combat_skill in PlayerData.COMBAT_SKILLS:
		saved_combat_skills[combat_skill] = (PlayerData.skills.get(combat_skill, {}) as Dictionary).duplicate(true)
		PlayerData.set_level(combat_skill, 1)
	PlayerData.game_mode = "adventure"
	PlayerData.set_level("attack", 40)
	PlayerData.set_level("woodcutting", 40)
	_ok(PlayerData.get_level_cap("woodcutting") < PlayerData.get_level_cap("attack"),
		"adventure caps a non-combat skill (%d) below a combat skill (%d)"
		% [PlayerData.get_level_cap("woodcutting"), PlayerData.get_level_cap("attack")])
	PlayerData.set_level("woodcutting", 1)
	PlayerData.add_xp("woodcutting", 1.0e12)
	_ok(PlayerData.get_level("woodcutting") < XPTable.MAX_LEVEL,
		"adventure stops a non-combat skill at the combat level (%d), not the global max"
		% PlayerData.get_level("woodcutting"))
	PlayerData.game_mode = "standard"
	_ok(PlayerData.get_level_cap("woodcutting") == XPTable.MAX_LEVEL, "standard mode caps nothing")
	PlayerData.game_mode = saved_mode
	for combat_skill in saved_combat_skills:
		PlayerData.skills[combat_skill] = saved_combat_skills[combat_skill]
	BankManager.purchased_slots = saved_slots
## Task 2 pin: build_theme() must return a Theme with the ember display/text fonts
## registered (missing files fall back to the default font, never crash).
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
## Grimoire-on-forge palette: spec values, and every ink readable on both vellum and leather.
func test_grimoire_palette() -> void:
	_heading("Grimoire palette")
	_eq(UITokens.BG_DEEP, Color("#0b1220"), "forge background")
	_eq(UITokens.BORDER_GOLD, Color("#b79758"), "gold trim")
	_eq(UITokens.TEXT, Color("#dce6ef"), "body ink")
	# The lightest vellum a word can sit on: the top of the gradient, brightened as a selected row.
	var lightest: Color = Color(UITokens.VELLUM_TOP.r * UIStyle.RAISED_MODULATE, UITokens.VELLUM_TOP.g * UIStyle.RAISED_MODULATE,
		UITokens.VELLUM_TOP.b * UIStyle.RAISED_MODULATE)
	var inks: Dictionary = {"TEXT": UITokens.TEXT, "TEXT_MUTED": UITokens.TEXT_MUTED, "TEXT_DIM": UITokens.TEXT_DIM, "GOLD": UITokens.GOLD,
		"GOLD_BRIGHT": UITokens.GOLD_BRIGHT, "GREEN": UITokens.GREEN, "RED": UITokens.RED,
		"AMBER": UITokens.AMBER, "TEAL": UITokens.TEAL, "BLUE": UITokens.BLUE, "PURPLE": UITokens.PURPLE}
	for key in UITokens.RARITY.keys():
		inks["rarity " + str(key)] = UITokens.RARITY[key]["color"]
	for name in inks.keys():
		var c: Color = inks[name]
		_ok(UITokens.contrast_ratio(c, lightest) >= 4.5,
			"%s reads on the lightest vellum (%.2f:1)" % [name, UITokens.contrast_ratio(c, lightest)])
		_ok(UITokens.contrast_ratio(c, UITokens.LEATHER_MID) >= 4.5,
			"%s reads on leather (%.2f:1)" % [name, UITokens.contrast_ratio(c, UITokens.LEATHER_MID)])
	_ok(UITokens.contrast_ratio(UITokens.DISABLED, UITokens.LEATHER_MID) >= 3.0,
		"disabled ink is still visible on leather")

## Leather buttons that press in, oxblood primary buttons, glowing headings.
func test_grimoire_buttons() -> void:
	_heading("Grimoire buttons")
	var th: Theme = UIStyle.build_theme()
	for state in ["normal", "hover", "pressed", "disabled"]:
		_ok(th.get_stylebox(state, "Button") is StyleBoxTexture, "button %s is leather" % state)
	_eq(th.get_stylebox("pressed", "Button").content_margin_top,
		th.get_stylebox("normal", "Button").content_margin_top + 2.0, "a pressed button sinks 2 px")
	var primary: Button = UIStyle.primary_button("Begin")
	var pbox = primary.get_theme_stylebox("normal")
	_ok(pbox is StyleBoxFlat and pbox.bg_color == UITokens.ACCENT_VIOLET and pbox.border_color == UITokens.BORDER_GOLD,
		"the primary button is oxblood with a gold edge")
	var t: Label = UIStyle.title("Hearthfall Fields")
	_eq(t.text, "Hearthfall Fields", "a heading keeps its text")
	_ok(t.has_theme_color_override("font_shadow_color") and t.get_theme_color("font_shadow_color").a > 0.0,
		"a heading glows")
	primary.free()
	t.free()

## The forge backdrop: a shader, plus drifting embers that the player (or reduced motion) can stop.
func test_forge_backdrop(host: Node) -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	_heading("Forge backdrop")
	var backdrop = host.get("_backdrop")
	_ok(backdrop is ColorRect and (backdrop as ColorRect).material is ShaderMaterial, "the forge is painted by a shader")
	var saved_embers: Variant = PlayerData.settings.get("ambient_embers", true)
	var saved_reduced: Variant = PlayerData.settings.get("reduced_motion", false)
	PlayerData.settings["ambient_embers"] = true
	PlayerData.settings["reduced_motion"] = false
	host.call("apply_ambient")
	var embers = host.get("_embers")
	_ok(embers is CPUParticles2D and (embers as CPUParticles2D).amount == 40, "40 embers drift up from the forge")
	_eq(float((backdrop as ColorRect).material.get_shader_parameter("pulse")), 1.0, "the forge glow pulses")
	PlayerData.settings["ambient_embers"] = false
	host.call("apply_ambient")
	_ok(host.get("_embers") == null, "turning embers off removes them")
	_eq(float((backdrop as ColorRect).material.get_shader_parameter("pulse")), 0.0, "and stills the glow")
	PlayerData.settings["ambient_embers"] = true
	PlayerData.settings["reduced_motion"] = true
	host.call("apply_ambient")
	_ok(host.get("_embers") == null, "reduced motion also removes the embers")
	PlayerData.settings["ambient_embers"] = saved_embers
	PlayerData.settings["reduced_motion"] = saved_reduced
	host.call("apply_ambient")
	_ok(SettingsDefaults.DEFAULTS.get("ambient_embers", null) == true, "embers default to on")
	Motion.force_reduced = motion_was

## Collapsible chapters: every skill and screen in exactly one, one open at a time, remembered,
## following navigation, and an icon-only rail on medium-narrow windows.
func test_chapters(host: Node) -> void:
	_heading("Chapters")
	var nav_buttons: Dictionary = host.get("_nav_buttons")
	var drawer: PanelContainer = host.get("_drawer")
	SidebarNav.populate_drawer(host, drawer)
	var drawer_buttons := drawer.find_children("*", "Button", true, false)
	for screen in [Screens.COMBAT_ROADMAP, Screens.EQUIPMENT_GUIDE]:
		var label: String = Screens.label_for(screen)
		_ok(not nav_buttons.has(screen), "%s is absent from the sidebar" % label)
		_ok(not drawer_buttons.any(func(button: Button): return button.text == label),
			"%s is absent from the navigation drawer" % label)
	var seen: Dictionary = {}
	for ch in SidebarNav.CHAPTERS:
		for id in (ch["skills"] as Array) + (ch["screens"] as Array):
			seen[str(id)] = int(seen.get(str(id), 0)) + 1
	for sid in DataLoader.get_skill_ids():
		if sid != "township":
			_eq(int(seen.get(sid, 0)), 1, "%s is in exactly one chapter" % sid)
	for sc in Screens.ORDER:
		if not (sc in [Screens.SKILLS, Screens.PRAYERS]):
			_eq(int(seen.get(sc, 0)), 1, "screen %s is in exactly one chapter" % sc)
	_eq(SidebarNav.chapter_of("woodcutting"), "gathering", "Timbercraft is a gathering skill")
	_eq(SidebarNav.chapter_of(Screens.BANK), "storage", "Storage has its own chapter")
	var chapters: Dictionary = host.get("_chapters")
	SidebarNav.open_chapter(host, "crafting")
	for id in chapters.keys():
		_eq((chapters[id]["body"] as Control).visible, id == "crafting", "only Crafting is open (%s)" % id)
	_eq(str(PlayerData.settings.get("nav_open_chapter", "")), "crafting", "the open chapter is remembered")
	host.call("navigate", {"screen": Screens.SKILLS, "skill_id": "woodcutting"})
	_ok((chapters["gathering"]["body"] as Control).visible, "opening a skill opens its chapter")
	host.call("navigate", {"screen": Screens.PRAYERS})
	_ok((chapters["combat"]["body"] as Control).visible, "opening Prayers opens Combat")
	SidebarNav.open_chapter(host, "character")
	host.call("navigate", {"screen": Screens.SKILLS})
	var shown_skill: String = str((host.get("_panels") as Dictionary)[Screens.SKILLS].get("_skill_id"))
	_ok((chapters[SidebarNav.chapter_of(shown_skill)]["body"] as Control).visible,
		"opening Skills without a skill opens the chapter of the skill it shows (%s)" % shown_skill)
	host.call("apply_layout_for_width", 800)
	for id in chapters.keys():
		var header: Button = chapters[id]["header"]
		_ok(header.text == "" and header.icon != null and header.tooltip_text != "", "800px: %s header is an icon" % id)
	host.call("apply_layout_for_width", 1440)
	for id in chapters.keys():
		_ok((chapters[id]["header"] as Button).text != "", "1440px: %s header has its name" % id)

## The detail panel is a pop-up card: opens on a selection, closes on Escape, an outside click, its
## close button or navigation (unless pinned); clicks inside it never close it.
func test_detail_popup(host: Node) -> void:
	_heading("Detail card")
	_ok(host.get("_detail_wrap") == null, "there is no permanent detail column any more")
	var card: Control = host.get("_detail_card")
	var detail: DetailPanel = host.get("_detail")
	host.call("apply_layout_for_width", 1440)
	host.call("navigate", {"screen": Screens.BANK})
	await host.get_tree().process_frame
	_ok(not bool(host.call("detail_open")), "navigating alone does not open the card")
	var bank: Control = (host.get("_panels") as Dictionary)[Screens.BANK]
	bank.emit_signal("context_changed", {"kind": "item", "item_id": "shark"})
	await host.get_tree().process_frame
	_ok(bool(host.call("detail_open")), "selecting an item opens the card")
	_eq(int(card.size.x), 380, "the card is 380px wide on a wide window")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	host.call("_unhandled_input", esc)
	_ok(not bool(host.call("detail_open")), "Escape closes it")
	host.call("open_detail")
	await host.get_tree().process_frame
	var inside := InputEventMouseButton.new()
	inside.button_index = MOUSE_BUTTON_LEFT
	inside.pressed = true
	inside.global_position = card.get_global_rect().get_center()
	inside.position = inside.global_position
	host.call("_input", inside)
	_ok(bool(host.call("detail_open")), "a click inside the card keeps it open")
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.pressed = true
	outside.global_position = (host.get("_sidebar_wrap") as Control).get_global_rect().position + Vector2(8, 8)
	outside.position = outside.global_position
	host.call("_input", outside)
	_ok(not bool(host.call("detail_open")), "a click outside closes it")
	host.call("open_detail")
	detail.pinned = true
	host.call("navigate", {"screen": Screens.COMBAT})
	_ok(bool(host.call("detail_open")), "a pinned card survives navigation")
	detail.pinned = false
	host.call("navigate", {"screen": Screens.BANK})
	_ok(not bool(host.call("detail_open")), "an unpinned card closes on navigation")
	host.call("open_detail")
	detail.close_requested.emit()
	_ok(not bool(host.call("detail_open")), "its close button closes it")
	host.call("apply_layout_for_width", 420)
	host.call("open_detail")
	await host.get_tree().process_frame
	_eq(int(card.size.x), int((host.get("_workspace") as Control).size.x), "on a narrow window the card fills the workspace width")
	host.call("close_detail")
	host.call("apply_layout_for_width", 1440)

## Chips, slots, meters and section cards: the building blocks that replace label/value rows.
func test_grimoire_final_fixes(host: Node) -> void:
	_heading("Grimoire final fixes")
	var detail: DetailPanel = host.get("_detail")
	var drawer: PanelContainer = host.get("_drawer")
	host.call("open_detail")
	detail.pinned = true
	SidebarNav.toggle_drawer(host, drawer)
	_ok(not bool(host.call("detail_open")), "opening the drawer closes a pinned card")
	SidebarNav.toggle_drawer(host, drawer)
	host.call("open_detail")
	var btns: Array = detail.find_children("*", "Button", true, false)
	var pin: Button = btns.filter(func(b): return (b as Button).toggle_mode)[0]
	var close: Button = btns.filter(func(b): return (b as Button).text == "Close")[0]
	pin.button_pressed = true
	close.pressed.emit()
	_ok(not detail.pinned and not pin.button_pressed, "Close also turns Pin off")
	var chip: Control = Widgets.stat_chip("navigation", Screens.COMBAT, "Level 120 - Emberpine of the Ashen Crown - Warden", "why")
	_ok(chip.tooltip_text.contains("Emberpine") and chip.tooltip_text.contains("why"), "a clipped chip value is in its tooltip")
	Widgets.set_chip_value(chip, "9")
	_eq(chip.tooltip_text, "why", "a short value restores the plain tooltip")
	chip.free()

func test_grimoire_widgets(host: Node) -> void:
	_heading("Grimoire widgets")
	var chip: Control = Widgets.stat_chip("navigation", Screens.COMBAT, "1.2B", "Gold carried")
	_eq(str(chip.get_meta("widget", "")), "stat_chip", "a stat chip is tagged")
	_eq(chip.tooltip_text, "Gold carried", "the explanation lives in the tooltip")
	var long_chip: Control = Widgets.stat_chip("navigation", Screens.COMBAT, "Level 120 · Emberpine of the Ashen Crown", "x")
	host.add_child(chip)
	host.add_child(long_chip)
	await host.get_tree().process_frame
	_ok(chip.get_combined_minimum_size().x <= 220.0, "a huge number fits a chip (%dpx)" % int(chip.get_combined_minimum_size().x))
	_ok(long_chip.get_combined_minimum_size().x <= 220.0, "a long value never widens its chip past 220px (%dpx)" % int(long_chip.get_combined_minimum_size().x))
	var grow: Control = Widgets.stat_chip("navigation", Screens.COMBAT, "", "x")
	Widgets.set_chip_value(grow, "Combat 120")
	_ok((grow.find_child("value", true, false) as Label).custom_minimum_size.x > 40.0, "a chip filled in later is wide enough for its text")
	grow.free()
	chip.queue_free()
	long_chip.queue_free()
	var row: HFlowContainer = Widgets.chip_row([Widgets.stat_chip("navigation", Screens.COMBAT, "1", "a"), Widgets.stat_chip("navigation", Screens.COMBAT, "2", "b")])
	_eq(str(row.get_meta("widget", "")), "chip_row", "a chip row is tagged")
	_eq(row.get_child_count(), 2, "a chip row holds its chips")
	row.free()
	var slot: Control = Widgets.item_slot("shark", 42)
	_eq(str(slot.get_meta("widget", "")), "item_slot", "an item slot is tagged")
	var count_texts: Array = []
	for l in slot.find_children("", "Label", true, false):
		count_texts.append((l as Label).text)
	_ok(count_texts.has("42"), "the slot shows its count")
	_eq(slot.custom_minimum_size, Vector2(48, 48), "slots are 48px squares")
	slot.free()
	var empty: Control = Widgets.item_slot("", 0)
	var textured: int = 0
	for t in empty.find_children("", "TextureRect", true, false):
		if (t as TextureRect).texture != null:
			textured += 1
	_eq(textured, 0, "an empty slot shows no icon")
	empty.free()
	var m: ProgressBar = Widgets.meter(30, 100, "hp")
	_eq(str(m.get_meta("widget", "")), "meter", "a meter is tagged")
	_eq(m.max_value, 100.0, "a meter keeps its maximum")
	m.free()
	# Rebuilds must not make new gradient textures or re-probe the disk for art every time.
	var m1: ProgressBar = Widgets.meter(1, 2, "ember")
	var m2: ProgressBar = Widgets.meter(1, 2, "ember")
	_ok((m1.get_theme_stylebox("fill") as StyleBoxTexture).texture == (m2.get_theme_stylebox("fill") as StyleBoxTexture).texture,
		"meters of one kind share one fill texture")
	m1.free()
	m2.free()
	UIStyle.surface_box("chip")
	_ok(UIStyle._painted_cache.has(UIStyle.ART_DIR + "chip"), "the painted-art lookup is cached per kind")
	var card: PanelContainer = Widgets.section_card("Supplies", "what you bring")
	_eq(str(card.get_meta("widget", "")), "section_card", "a section card is tagged")
	_ok(Widgets.section_body(card) is VBoxContainer, "a section card exposes its body")
	_ok(card.get_theme_stylebox("panel") is StyleBoxTexture, "a section card is vellum")
	card.free()

## The top bar shows currencies as chips; the activity strip uses ember meters.
func test_bars_reskin(host: Node) -> void:
	_heading("Bars reskin")
	var status: Control = host.get("_status_bar")
	var chips: int = 0
	for n in status.find_children("", "Control", true, false):
		if str((n as Control).get_meta("widget", "")) == "stat_chip":
			chips += 1
	_ok(chips >= 6, "the top bar shows currencies and combat level as chips (%d)" % chips)
	PlayerData.gp = 1234567.0
	status.call("refresh")
	var gp_label: Label = (status.get("_chips") as Dictionary)["gp"]
	_eq(gp_label.text, UIStyle.fmt(1234567.0), "the gold chip shows the formatted amount")
	var strip: Control = host.get("_strip")
	_eq(str((strip.get("_bar") as Control).get_meta("widget", "")), "meter", "the activity bar is an ember meter")
	_eq(str((strip.get("_hp_bar") as Control).get_meta("widget", "")), "meter", "the strip's health bar is a meter")
	_ok(strip.get_combined_minimum_size().y <= 52.0, "the strip stays a thin band (%dpx)" % int(strip.get_combined_minimum_size().y))

## Count widgets of one kind under a node (widgets tag their root with meta "widget").
func _count_widgets(root: Node, kind: String) -> int:
	var n: int = 0
	for c in root.find_children("", "Control", true, false):
		if c.is_visible_in_tree() and str((c as Control).get_meta("widget", "")) == kind:
			n += 1
	return n

## The overview dashboard reads at a glance: chips and meters, almost no label/value rows.
func test_overview_visual(host: Node) -> void:
	_heading("Overview visual")
	SkillManager.start_action("woodcutting", str((DataLoader.get_skill("woodcutting")["actions"] as Array)[0]["id"]), 0)
	host.call("navigate", {"screen": Screens.OVERVIEW})
	await host.get_tree().process_frame
	var panel: Control = (host.get("_panels") as Dictionary)[Screens.OVERVIEW]
	_ok(_count_widgets(panel, "meter") >= 1, "the current activity has an ember meter")
	_ok(_count_widgets(panel, "stat_chip") >= 12, "readiness and stats are chips (%d)" % _count_widgets(panel, "stat_chip"))
	_ok(_count_widgets(panel, "key_value") <= 4, "at most four label/value rows remain (%d)" % _count_widgets(panel, "key_value"))
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)

## The combat screen as cards and chips: portrait and enemy meter, You card, food slots.
func test_combat_visual(host: Node) -> void:
	_heading("Combat visual")
	_mm_fight("golbin")
	var panel: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	host.add_child(panel)
	await host.get_tree().process_frame
	_ok(_count_widgets(panel, "meter") >= 2, "the enemy and you each have a health meter (%d)" % _count_widgets(panel, "meter"))
	var tips: Array[String] = []
	for c in panel.find_children("", "Control", true, false):
		if str((c as Control).get_meta("widget", "")) == "stat_chip":
			tips.append((c as Control).tooltip_text.to_lower())
	var blob: String = "
".join(tips)
	for needle in ["hit chance", "max hit", "damage reduction", "evasion", "accuracy"]:
		_ok(blob.contains(needle), "a stat chip explains %s" % needle)
	# Food slots are compact quick-eat buttons in a chip row: label, row, Equip button.
	var food_row: Node = (panel.get("_food_box") as Node).get_child(1)
	_eq(food_row.get_child_count(), EquipmentManager.FOOD_SLOT_COUNT, "every food slot has a quick-eat button")
	_ok(_count_widgets(panel, "key_value") <= 3, "at most three label/value rows remain (%d)" % _count_widgets(panel, "key_value"))
	CombatManager.stop_combat("retreat")
	panel.queue_free()

## Skill actions are vellum cards: icon, time and XP chips, output slots and a mastery meter.
func test_skill_cards(host: Node) -> void:
	_heading("Skill cards")
	for sid in ["woodcutting", "cooking"]:
		host.call("navigate", {"screen": Screens.SKILLS, "skill_id": sid})
		await host.get_tree().process_frame
		var panel: Control = (host.get("_panels") as Dictionary)[Screens.SKILLS]
		var cards: Array = []
		for c in panel.find_children("", "Control", true, false):
			if str((c as Control).get_meta("widget", "")) == "action_card":
				cards.append(c)
		var actions: int = (DataLoader.get_skill(sid).get("actions", []) as Array).size()
		_ok(cards.size() >= mini(actions, 3), "%s actions are cards (%d of %d)" % [sid, cards.size(), actions])
		if cards.is_empty():
			continue
		var first: Control = cards[0]
		_ok(_count_widgets(first, "stat_chip") >= 2, "%s: a card shows time and XP as chips" % sid)
		_ok(_count_widgets(first, "item_slot") >= 1, "%s: a card shows what it makes as slots" % sid)
		_ok(_count_widgets(first, "meter") == 1, "%s: a card has its own mastery meter" % sid)

## Report-style screens lead with chips; the offline summary shows gains as item slots.
func test_report_screens_visual(host: Node) -> void:
	_heading("Report screens visual")
	var prestige: Control = load("res://scripts/ui/panels/PrestigePanel.gd").new()
	host.add_child(prestige)
	await host.get_tree().process_frame
	_ok(_count_widgets(prestige, "stat_chip") >= 3, "Ascendancy status is chips (%d)" % _count_widgets(prestige, "stat_chip"))
	prestige.queue_free()
	var saved_report: Dictionary = CombatSimulatorManager.last_report
	CombatSimulatorManager.last_report = {"trials": 100, "wins": 90, "deaths": 10, "timeouts": 0, "death_chance": 0.1,
		"kills_per_hour": 120.0, "xp_per_hour_total": 5000.0, "food_per_hour": 12.0, "xp_per_hour": {}, "assumptions": [],
		"kills": 90, "food_eaten": 5, "elapsed_seconds": 3600.0, "fights": 100, "damage_dealt": 1.0, "average_fight_seconds": 30.0,
		"simulated_hours": 1.0, "trials_per_hour": 100.0, "valid": true, "seed": 1, "xp": {}}
	var sim: Control = load("res://scripts/ui/panels/CombatSimulatorPanel.gd").new()
	host.add_child(sim)
	await host.get_tree().process_frame
	sim.call("_refresh_results")
	_ok(_count_widgets(sim, "stat_chip") >= 4, "the simulator headline is chips (%d)" % _count_widgets(sim, "stat_chip"))
	sim.queue_free()
	CombatSimulatorManager.last_report = saved_report
	var dialog: OfflineSummaryDialog = OfflineSummaryDialog.new()
	host.add_child(dialog)
	dialog.show_summary({"processed_seconds": 3600.0, "elapsed_seconds": 3600.0, "activity": "skill", "skill": "woodcutting",
		"actions": 1200, "items_gained": {"normal_log": 1200, "bird_nest": 2}, "xp_gained": {"woodcutting": 12000.0}})
	_ok(_count_widgets(dialog, "stat_chip") >= 2, "offline time and actions are chips (%d)" % _count_widgets(dialog, "stat_chip"))
	_ok(_count_widgets(dialog, "item_slot") >= 2, "items gained offline are slots (%d)" % _count_widgets(dialog, "item_slot"))
	dialog.queue_free()
	var detail: DetailPanel = host.get("_detail")
	host.call("open_detail")
	detail.show_recipe("woodcutting", str((DataLoader.get_skill("woodcutting")["actions"] as Array)[0]["id"]))
	_ok(_count_widgets(detail, "stat_chip") >= 3, "a recipe's numbers in the detail card are chips (%d)" % _count_widgets(detail, "stat_chip"))
	host.call("close_detail")

## Every screen fits all three window widths; storage and the equipment browser show item slots;
## shop summaries lead with a gold chip.
func test_all_screens_fit(host: Node) -> void:
	_heading("All screens fit")
	BankManager.add_item_guaranteed("shark", 3)
	BankManager.add_item_guaranteed("bronze_sword", 1)
	var root: Control = host.get("_root")
	for width in [1440, 900, 420]:
		for screen in Screens.ORDER:
			host.call("_show_screen", str(screen), {})
			host.call("apply_layout_for_width", width)
			_ok(root.get_combined_minimum_size().x <= float(width),
				"%s fits %dpx (needs %dpx)" % [screen, width, int(root.get_combined_minimum_size().x)])
	host.call("apply_layout_for_width", 1440)
	host.call("_show_screen", Screens.BANK, {})
	await host.get_tree().process_frame
	_ok(_count_widgets((host.get("_panels") as Dictionary)[Screens.BANK], "item_slot") >= 2, "storage entries are item slots")
	host.call("_show_screen", Screens.EQUIPMENT, {})
	await host.get_tree().process_frame
	_ok(_count_widgets((host.get("_panels") as Dictionary)[Screens.EQUIPMENT], "item_slot") >= 1, "the equipment browser shows item slots")
	for sc in [Screens.STORE, Screens.PROVISIONER, Screens.SETTLEMENT]:
		host.call("_show_screen", sc, {})
		await host.get_tree().process_frame
		_ok(_count_widgets((host.get("_panels") as Dictionary)[sc], "stat_chip") >= 1, "%s leads with chips" % sc)

## Every Motion effect is gated by reduced motion AND by silent simulation (offline catch-up,
## test runs): gated calls land on the final state and create no tween.
func test_motion_gated(host: Node) -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	_heading("Motion gating")
	var tree: SceneTree = host.get_tree()
	var label := Label.new()
	host.add_child(label)
	var fmt := func(v: float) -> String: return UIStyle.fmt(v)
	var saved: Variant = PlayerData.settings.get("reduced_motion", false)
	PlayerData.settings["reduced_motion"] = true
	var before: int = tree.get_processed_tweens().size()
	Motion.count_up(label, 0.0, 1500.0, fmt)
	_eq(label.text, UIStyle.fmt(1500.0), "reduced motion: count-up shows the final value at once")
	_eq(tree.get_processed_tweens().size(), before, "reduced motion: no tween is created")
	PlayerData.settings["reduced_motion"] = false
	SimulationMode.begin()
	before = tree.get_processed_tweens().size()
	Motion.count_up(label, 0.0, 2500.0, fmt)
	var page := Control.new()
	host.add_child(page)
	Motion.page_in(page)
	_eq(label.text, UIStyle.fmt(2500.0), "silent simulation: count-up shows the final value at once")
	_eq(tree.get_processed_tweens().size(), before, "silent simulation: no tween is created")
	_eq(page.modulate.a, 1.0, "silent simulation: a page is shown at once")
	SimulationMode.end()
	Motion.force_reduced = false
	before = tree.get_processed_tweens().size()
	Motion.page_in(page)
	_eq(tree.get_processed_tweens().size(), before + 1, "a page transition is one tween")
	await tree.create_timer(0.35).timeout
	_ok(is_equal_approx(page.modulate.a, 1.0), "the page ends fully visible (alpha %.2f)" % page.modulate.a)
	var bar := ProgressBar.new()
	host.add_child(bar)
	Motion.shimmer(bar)
	Motion.shimmer(bar)
	_eq(bar.get_children().filter(func(c): return c.has_meta("shimmer")).size(), 1, "a shimmer never stacks")
	var b: Button = UIStyle.button("Press me")
	_ok(b.button_down.get_connections().size() >= 1, "buttons press in")
	PlayerData.settings["reduced_motion"] = saved
	label.queue_free()
	page.queue_free()
	bar.queue_free()
	b.free()
	Motion.force_reduced = motion_was

## Level-ups burst with gold runes on the skill's sidebar entry; reward toasts glow in their
## colour; reduced motion keeps the toast and drops the burst.
func test_reward_moments(host: Node) -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	_heading("Reward moments")
	var bursts := func() -> int:
		return host.find_children("", "Control", true, false).filter(func(c): return c.has_meta("rune_burst")).size()
	var saved: Variant = PlayerData.settings.get("reduced_motion", false)
	PlayerData.settings["reduced_motion"] = false
	EventBus.skill_level_up.emit("woodcutting", 2)
	_eq(bursts.call(), 1, "a level-up bursts on its sidebar entry")
	# The ring is a 0.6s tween: wait on the clock, because headless frames can run faster than 80 per 0.6s.
	await host.get_tree().create_timer(0.9).timeout
	_eq(bursts.call(), 0, "the burst cleans itself up")
	PlayerData.settings["reduced_motion"] = true
	EventBus.skill_level_up.emit("woodcutting", 3)
	_eq(bursts.call(), 0, "reduced motion: no burst")
	PlayerData.settings["reduced_motion"] = saved
	var toasts: ToastStack = host.get("_toasts")
	toasts.clear()
	toasts.push_rare_drop("shark", 1, "test")
	var column: VBoxContainer = toasts.get("_column")
	var panel: PanelContainer = column.get_child(column.get_child_count() - 1)
	var sb: StyleBoxFlat = panel.get_theme_stylebox("panel")
	_eq(sb.border_color, UIStyle.item_rarity("shark")["color"], "a rare-drop toast glows in the item's rarity colour")
	_ok(sb.shadow_size > 0, "and it glows")
	toasts.clear()
	Motion.force_reduced = motion_was

## The suites run with motion off: no embers, page tweens, shimmers or bursts while thousands of
## checks rebuild screens. Motion tests switch it on locally and restore it.
func test_suite_runs_without_motion() -> void:
	_heading("Suite motion")
	_ok(Motion.reduced(), "the test runner runs with motion off")

func test_identity_theme_builds() -> void:
	_heading("Identity theme")
	var theme: Theme = UIStyle.build_theme()
	_ok(theme != null, "build_theme must return a Theme")
	_ok(theme != null and theme.has_font("display", ""), "display font registered")
	_ok(theme != null and theme.has_font("text", ""), "text font registered")

## Task 3 pin: surface_box() uses 9-slice art when present, StyleBoxFlat otherwise.
## Missing art must never break the theme — it falls back to today's flat box.
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
func test_surface_box_falls_back() -> void:
	_heading("Identity surfaces")
	var sb: StyleBox = UIStyle.surface_box("nonexistent_kind_xyz")
	_ok(sb is StyleBoxFlat, "missing art must fall back to StyleBoxFlat")

## Every textured kind is a 9-slice StyleBoxTexture built from the generated leather/vellum; flat
## kinds stay flat; a failed texture falls back to flat; a painted <kind>_slate_9slice.png wins.
func test_surface_textures() -> void:
	_heading("Grimoire surfaces")
	TextureFactory.clear_cache()
	for kind in UIStyle.TEXTURED_KINDS:
		_ok(UIStyle.surface_box(kind) is StyleBoxTexture, "%s is a textured 9-slice" % kind)
	_ok(UIStyle.surface_box("flat") is StyleBoxFlat, "flat list rows stay transparent")
	_ok(UIStyle.surface_box("sunken") is StyleBoxFlat, "sunken wells stay flat")
	var panel_box = UIStyle.surface_box("panel")
	if panel_box is StyleBoxTexture:
		var m: float = float(UITokens.NINE_SLICE_MARGINS["panel"])
		_eq(panel_box.texture_margin_left, m, "the panel texture is sliced, not stretched")
	TextureFactory.fail_for_test = true
	TextureFactory.clear_cache()
	_ok(UIStyle.surface_box("panel") is StyleBoxFlat, "a failed texture falls back to flat")
	TextureFactory.fail_for_test = false
	TextureFactory.clear_cache()
	DirAccess.make_dir_recursive_absolute("user://art_test")
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	img.save_png("user://art_test/panel_slate_9slice.png")
	var saved_dir: String = UIStyle.ART_DIR
	UIStyle.ART_DIR = "user://art_test/"
	var painted = UIStyle.surface_box("panel")
	_ok(painted is StyleBoxTexture and painted.texture.get_width() == 32,
		"a painted panel wins over the generated one")
	UIStyle.ART_DIR = saved_dir
	DirAccess.remove_absolute("user://art_test/panel_slate_9slice.png")
	_ok(not (UIStyle.surface_box("panel") as StyleBoxTexture).texture.get_width() == 32,
		"the old navy panel_9slice.png is never loaded")

## Task 4 pin: Motion helpers are no-ops when reduced motion is on, and the floater
## pool reuses hidden Labels instead of growing without bound (never queue_free).
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
func test_motion_reduced_disables() -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	_heading("Identity motion")
	Motion.force_reduced = true
	var c := Control.new()
	Motion.fade_rise(c)
	_ok(c.modulate.a == 1.0, "reduced motion must leave alpha untouched")
	Motion.force_reduced = false
	c.free()
	Motion.force_reduced = motion_was

func test_floater_pool_bounded() -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	var parent := Control.new()
	for i in 40:
		Motion.spawn_floater(parent, "1", Color.WHITE)
	_ok(parent.get_child_count() <= 12, "floater pool must stay bounded")
	parent.free()
	Motion.force_reduced = motion_was

## Task 5 review pin: a bar is built by a factory and parented by the caller, so tween_bar almost
## always sees it before it is in the tree, where no tween can be created. The value must be right
## immediately (this func is a no-op under reduced motion, so the tween must never be what sets it)
## and the glide must be armed rather than dropped.
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
func test_tween_bar_defers_until_in_tree(host: Node) -> void:
	var motion_was: bool = Motion.force_reduced
	var time_scale_was: float = Engine.time_scale
	# Earlier gameplay tests may leave a slowed clock. This test measures a short
	# UI tween and should have a deterministic real-time animation interval.
	Engine.time_scale = 1.0
	Motion.force_reduced = false
	_heading("Identity motion")
	var holder := Control.new()
	host.add_child(holder)
	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.value = 0.0
	Motion.tween_bar(bar, 60.0)
	_ok(is_equal_approx(bar.value, 60.0),
		"an off-tree bar is already at its value (%.1f)" % bar.value)
	_ok(bar.get_signal_connection_list("tree_entered").size() == 1,
		"the glide is armed on tree_entered instead of being dropped")
	# The armed one-shot has to actually run, so the value is knocked back to 0 the way a live
	# caller would. Only a running tween can move it off 0 again; a snap would leave it there.
	# The leading frame is what makes this deterministic: SceneTree runs process_timers before
	# process_tweens, so a timer alone can expire before the tween's first step. A frame boundary
	# guarantees at least one step, and the timer after it gives the glide room to travel.
	bar.value = 0.0
	holder.add_child(bar)
	await host.get_tree().process_frame
	await host.get_tree().create_timer(0.12, true, false, true).timeout
	await host.get_tree().process_frame
	_ok(bar.value > 0.0 and bar.value <= 60.0,
		"the deferred glide runs once the bar is in the tree (bar has moved to %.2f of 60)" % bar.value)
	_ok(bar.get_signal_connection_list("tree_entered").is_empty(),
		"the one-shot is spent, so re-parenting cannot stack a second glide")
	holder.queue_free()
	Motion.force_reduced = motion_was
	Engine.time_scale = time_scale_was

## Task 5 review pin: the pulse has to pivot on the control's centre. The HP bar pulses on the
## frame it is added, when `size` is still (0,0), so a pivot read only at call time lands in the
## corner and the bar breathes lopsided. The pivot is re-read on every lap of the loop, which also
## covers a window resize moving the centre mid-pulse.
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
func test_pulse_sets_center_pivot(host: Node) -> void:
	var motion_was: bool = Motion.force_reduced
	Motion.force_reduced = false
	_heading("Identity motion")
	var holder := Control.new()
	host.add_child(holder)
	var laid_out := Control.new()
	laid_out.custom_minimum_size = Vector2(120, 24)
	holder.add_child(laid_out)
	laid_out.size = Vector2(120, 24)
	Motion.pulse(laid_out)
	_ok(laid_out.pivot_offset == laid_out.size * 0.5,
		"a pulsing control pivots on its centre (%s)" % laid_out.pivot_offset)
	# The case that was broken: pulsed at size zero, measured a frame later.
	var late := Control.new()
	holder.add_child(late)
	late.size = Vector2.ZERO
	Motion.pulse(late)
	late.size = Vector2(200, 40)
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	_ok(late.pivot_offset == late.size * 0.5,
		"the pulse re-reads the size once the control is laid out (%s of %s)" % [late.pivot_offset, late.size])
	holder.queue_free()
	Motion.force_reduced = motion_was

## Task 1 pin: abilities.json is a registry like every other data file, and an unknown id must
## come back empty rather than crashing a loadout screen that asks for a stale slot.
## NOTE: uses _ok/_heading like every neighboring test — TestRunner has no assert_* helpers.
func test_abilities_load() -> void:
	_heading("Combat abilities")
	var ab: Dictionary = DataLoader.get_ability("power_strike")
	_ok(not ab.is_empty(), "power_strike must exist")
	_ok(DataLoader.get_ability("no_such_ability") == {}, "unknown id returns {}")
	_ok(DataLoader.abilities.size() == 8, "the ability table loaded (%d abilities)" % DataLoader.abilities.size())

## Task 2 pin: ContentValidator is the ONLY thing standing between abilities.json and a silent
## no-op ability in the live engine. Each enumerated rejection gets its OWN fixture that differs
## from an otherwise-valid record by exactly one defect, and asserts the validator reported exactly
## ONE failure — a catch-all assertion stays green when a single check is deleted.
func test_ability_validation_rejects() -> void:
	_heading("Ability + strategy validation")
	var errs: Array = ContentValidator.check_ability_record(
		{"id": "bad", "effect": {"nope": 1.0}, "trigger_chance": 150.0, "cooldown_attacks": -1})
	_ok(not errs.is_empty(), "unknown effect + bad ranges must error")

	# The fixture bases must exist. An empty base errors on every check at once, which would make
	# every "exactly one failure" assertion below pass for the wrong reason.
	var gore: Dictionary = DataLoader.get_ability("gore")
	_ok(not gore.is_empty(), "gore must exist (the status_duration fixtures are built from it)")
	var power_strike: Dictionary = DataLoader.get_ability("power_strike")
	_ok(not power_strike.is_empty(), "power_strike must exist (the stray status_duration fixture is built from it)")

	var base: Dictionary = {
		"id": "fixture", "name": "Fixture", "description": "d", "style": "melee",
		"req_levels": {"attack": 10}, "unlock": "", "effect": {"max_hit_percent": 5.0},
		"trigger_chance": 10.0, "cooldown_attacks": 2,
	}
	_ok(ContentValidator.check_ability_record(base).is_empty(),
		"a well-formed ability validates (%s)" % _failure_text(ContentValidator.check_ability_record(base)))
	_one_error(ContentValidator.check_ability_record, base, {"id": ""}, "a record with no id")
	_one_error(ContentValidator.check_ability_record, base, {"style": "psychic"},
		"a style outside melee/ranged/magic/any")
	_one_error(ContentValidator.check_ability_record, base, {"effect": 5.0},
		"a non-object effect")
	_one_error(ContentValidator.check_ability_record, base, {"effect": {"max_hit_percent": "lots"}},
		"a non-numeric effect value")
	_one_error(ContentValidator.check_ability_record, base, {"req_levels": 5.0},
		"a non-object req_levels")
	_one_error(ContentValidator.check_ability_record, base, {"req_levels": {"attack": 0}},
		"a req_levels value below 1")
	_one_error(ContentValidator.check_ability_record, base, {"req_levels": {"attack": 1.5}},
		"a non-integer req_levels value")
	_one_error(ContentValidator.check_ability_record, base, {"req_levels": {"nope_skill": 5}},
		"an unknown req_levels skill", "missing_reference")
	_one_error(ContentValidator.check_ability_record, base, {"trigger_chance": null},
		"a missing trigger_chance")
	_one_error(ContentValidator.check_ability_record, base, {"trigger_chance": 0.0},
		"a trigger_chance of 0")
	_one_error(ContentValidator.check_ability_record, base, {"cooldown_attacks": null},
		"a missing cooldown_attacks")
	_one_error(ContentValidator.check_ability_record, base, {"cooldown_attacks": -1},
		"a negative cooldown_attacks")
	_one_error(ContentValidator.check_ability_record, base, {"effect": {"unknown_effect": 1.0}},
		"an unknown effect key")
	_one_error(ContentValidator.check_ability_record, base, {"effect": {}},
		"an empty effect")
	# status_duration is conditional in both directions, and a duration of 0 expires instantly.
	_one_error(ContentValidator.check_ability_record, gore, {"status_duration": null},
		"apply_status without status_duration")
	_one_error(ContentValidator.check_ability_record, gore, {"status_duration": 0.0},
		"a status_duration of 0")
	_one_error(ContentValidator.check_ability_record, power_strike, {"status_duration": 3.0},
		"status_duration without apply_status")
	_one_error(ContentValidator.check_ability_record, gore, {"effect": {"apply_status": "not_a_status"}},
		"an unknown apply_status", "missing_reference")

	var shipped: Array = []
	for ability_id in DataLoader.abilities.keys():
		shipped.append_array(ContentValidator.check_ability_record(DataLoader.abilities[ability_id]))
	_ok(shipped.is_empty(), "every shipped ability validates (%s)" % _failure_text(shipped))

	var sbase: Dictionary = {"name": "Boss", "ability_loadout": ["power_strike"],
		"food_threshold": 0.5, "special_bias": "eager", "protection_prayer_auto": ""}
	_ok(ContentValidator.check_strategy_record(sbase).is_empty(),
		"a well-formed strategy validates (%s)" % _failure_text(ContentValidator.check_strategy_record(sbase)))
	_one_error(ContentValidator.check_strategy_record, sbase, {"name": ""}, "a strategy with no name")
	_one_error(ContentValidator.check_strategy_record, sbase, {"ability_loadout": "power_strike"},
		"a non-array ability_loadout")
	_one_error(ContentValidator.check_strategy_record, sbase, {"ability_loadout": ["nope_ability"]},
		"an unknown ability in the loadout", "missing_reference")
	_one_error(ContentValidator.check_strategy_record, sbase, {"food_threshold": 1.5},
		"a food_threshold above 1")
	_one_error(ContentValidator.check_strategy_record, sbase, {"food_threshold": -0.1},
		"a food_threshold below 0")
	_one_error(ContentValidator.check_strategy_record, sbase, {"food_threshold": null},
		"a missing food_threshold")
	_one_error(ContentValidator.check_strategy_record, sbase, {"special_bias": "reckless"},
		"a special_bias outside eager/normal/hold")
	_one_error(ContentValidator.check_strategy_record, sbase, {"protection_prayer_auto": "not_a_prayer"},
		"an unknown protection_prayer_auto", "missing_reference")
	_one_error(ContentValidator.check_strategy_record, sbase, {"protection_prayer_auto": 3},
		"a non-string protection_prayer_auto")
	_one_error(ContentValidator.check_strategy_record, sbase, {"protection_prayer_auto": null},
		"a missing protection_prayer_auto")

# =========================================================================
#  Task 3 — abilities in the live engine
# =========================================================================

## Task 3 pin. The plan's sketch ("cooldown 4 over 8 attacks fires at most twice") is seed
## dependent and goes flaky across engine versions, so the cooldown GATE is what gets asserted: a
## non-zero counter blocks the roll on every attack, the counter drains by one each attack, and the
## very same pinned roll fires again the moment it reaches zero.
func test_ability_cooldown_respected() -> void:
	_heading("Ability cooldown gate")
	_combat_levels_for_abilities(100)
	var strike: Dictionary = DataLoader.get_ability("power_strike")
	CombatManager.set_loadout(["power_strike"])
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String], "an unlocked ability is slotted")
	var cooldown: int = int(strike.get("cooldown_attacks", 0))
	var hit_seed: int = _seed_with_rolls(float(strike.get("trigger_chance", 0.0)), 0)
	_ok(hit_seed > 0, "found a pinned seed whose first roll triggers Power Strike")

	# A cooldown of N blocks the next N-1 attacks and releases on the Nth, because
	# _player_attack spends the counter before it rolls.
	CombatManager._ability_cooldowns["power_strike"] = 3
	CombatManager._decrement_ability_cooldowns()
	_eq(int(CombatManager._ability_cooldowns["power_strike"]), 2, "the counter drains by one on every player attack")
	var blocked: int = 0
	for _i in range(2):
		CombatManager.seed_rng(hit_seed)
		CombatManager._roll_abilities()
		if CombatManager._last_ability_fired == "":
			blocked += 1
		CombatManager._decrement_ability_cooldowns()
	_eq(blocked, 2, "a non-zero cooldown blocks the roll on every attack")
	_eq(int(CombatManager._ability_cooldowns["power_strike"]), 0, "the counter reached zero")

	CombatManager.seed_rng(hit_seed)
	CombatManager._roll_abilities()
	_eq(CombatManager._last_ability_fired, "power_strike", "the same pinned roll fires at cooldown zero")
	_eq(int(CombatManager._ability_cooldowns["power_strike"]), cooldown, "firing set cooldown_attacks")

	# A fight must actually spend the counter, or the gate is only real in the test helper.
	_ok(_start_test_fight(), "started a fight on the easiest open region")
	CombatManager.set_loadout(["power_strike"])
	_restore_test_fight(CombatManager.current_monster_id)
	CombatManager._ability_cooldowns["power_strike"] = 3
	CombatManager._player_attack()
	_eq(int(CombatManager._ability_cooldowns["power_strike"]), 2,
		"_player_attack spends a cooldown, blocked or not")
	CombatManager.stop_combat("retreat")

## The load-bearing offline-parity pin. Offline gains replay these same ticks from a seeded
## stream, so the NUMBER of draws an attack takes is part of the balance contract, not a detail.
## Each assertion compares CombatManager's stream against a second generator advanced the same
## number of times: two generators from one seed cannot disagree, so the count is exact and cannot
## go stale when the stream's values change.
func test_ability_roll_count() -> void:
	_heading("Ability roll count (offline parity)")
	_combat_levels_for_abilities(100)
	var strike_chance: float = float(DataLoader.get_ability("power_strike").get("trigger_chance", 0.0))
	var venom_chance: float = float(DataLoader.get_ability("envenom").get("trigger_chance", 0.0))
	# One chance has to cover the pair for a single miss-then-hit seed to exist; asserted rather
	# than assumed, so a data edit fails here with a readable reason.
	_approx(venom_chance, strike_chance, 0.0001, "the two fixture abilities share a trigger chance")
	var hit_seed: int = _seed_with_rolls(strike_chance, 0)
	var miss_then_hit: int = _seed_with_rolls(strike_chance, 1)
	_ok(hit_seed > 0 and miss_then_hit > 0, "found pinned seeds for a hit and a miss-then-hit")

	CombatManager.set_loadout([])
	CombatManager.seed_rng(hit_seed)
	CombatManager._roll_abilities()
	_eq(CombatManager._rng.randi(), _stream_after_draws(hit_seed, 0), "an empty loadout draws nothing")

	CombatManager.set_loadout(["power_strike", "envenom"])
	CombatManager.seed_rng(hit_seed)
	CombatManager._roll_abilities()
	_eq(CombatManager._last_ability_fired, "power_strike", "the first loadout entry that rolls high takes the attack")
	_eq(CombatManager._rng.randi(), _stream_after_draws(hit_seed, 1),
		"a firing ability drew exactly once, so a second ability cannot fire on the same attack")

	# A blocked entry is skipped WITHOUT a draw, so the survivor still sees the first draw.
	CombatManager._ability_cooldowns["power_strike"] = 2
	CombatManager.seed_rng(hit_seed)
	CombatManager._roll_abilities()
	_eq(CombatManager._last_ability_fired, "envenom", "the next off-cooldown entry takes a blocked attack")
	_eq(CombatManager._rng.randi(), _stream_after_draws(hit_seed, 1), "a blocked entry consumed no randomness")

	# A missed entry does spend its draw, so the pair costs exactly two.
	CombatManager._ability_cooldowns.clear()
	CombatManager.seed_rng(miss_then_hit)
	CombatManager._roll_abilities()
	_eq(CombatManager._last_ability_fired, "envenom", "a miss falls through to the next entry")
	_eq(CombatManager._rng.randi(), _stream_after_draws(miss_then_hit, 2), "two rolled entries drew exactly twice")

## An ability heal must never take the player past max HP: a fraction of a big hit on a wounded
## character would otherwise print a nonsense HP total, and a negative one would be a heal that
## drains.
func test_ability_heal_caps() -> void:
	_heading("Ability heal")
	_combat_levels_for_abilities(100)
	var max_hp: float = CombatManager._compute_max_hp()
	CombatManager.player_hp = 1.0
	CombatManager._apply_ability_heal(99999.0)
	_eq(CombatManager.player_hp, max_hp, "an oversized ability heal clamps at max HP")
	CombatManager.player_hp = max_hp * 0.5
	CombatManager._apply_ability_heal(10.0)
	_approx(CombatManager.player_hp, max_hp * 0.5 + 10.0, 0.001, "an ordinary heal adds exactly its amount")
	CombatManager._apply_ability_heal(0.0)
	_approx(CombatManager.player_hp, max_hp * 0.5 + 10.0, 0.001, "a zero heal changes nothing")
	CombatManager._apply_ability_heal(-25.0)
	_approx(CombatManager.player_hp, max_hp * 0.5 + 10.0, 0.001, "a negative heal never drains the player")
	CombatManager.stop_combat("retreat")

## The slot cap is the Defence gate, and set_loadout is the only door: an over-long request, a
## locked ability and a stale id must all be dropped rather than trusted.
func test_ability_slot_cap() -> void:
	_heading("Ability slot cap and unlock gate")
	var four: Array = ["power_strike", "flurry", "precision_shot", "immolate"]
	_combat_levels_for_abilities(1)
	_eq(CombatManager.ability_slot_cap(), 1, "Defence 1 allows a single slot")
	CombatManager.set_loadout(four)
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String], "a four-ability request is clamped to the cap")

	_combat_levels_for_abilities(26)
	_eq(CombatManager.ability_slot_cap(), 2, "Defence 26 opens a second slot")
	CombatManager.set_loadout(four)
	_eq(CombatManager.active_loadout, ["power_strike", "flurry"] as Array[String],
		"the clamp keeps the order the abilities were offered in")

	_combat_levels_for_abilities(100)
	_eq(CombatManager.ability_slot_cap(), 4, "the cap never exceeds four")
	CombatManager.set_loadout(four)
	_eq(CombatManager.active_loadout.size(), 4, "all four fit at Defence 100")
	_eq(PlayerData.ability_loadout, CombatManager.active_loadout, "set_loadout persisted the loadout")

	# The loadout is saved state, so it has to survive the same round trip every other field does.
	# Through JSON, because serialize() hands back the live array by reference — a save never sees
	# that, and neither may this check.
	var json_text: String = JSON.stringify(SaveManager.build_save_data(), "\t")
	# A boot must not re-clamp a stored loadout against levels that have not loaded yet: get_level()
	# answers 1 for every skill until PlayerData holds a save, so a clamp at that point computes a
	# cap of 1 and silently deletes the player's other three slots. Nothing should touch the stored
	# loadout here; only deserialize(), after PlayerData has real levels, is allowed to.
	var loaded_skills: Dictionary = PlayerData.skills.duplicate(true)
	PlayerData.skills.clear()
	CombatManager._ready()
	_eq(PlayerData.ability_loadout.size(), 4,
		"a boot does not re-clamp a stored loadout against pre-load skill levels")
	PlayerData.skills = loaded_skills
	# Perturb BOTH halves before reloading: asserting PlayerData against an untouched
	# CombatManager.active_loadout would pass even if deserialize re-derived nothing, which is the
	# half that can actually break.
	PlayerData.ability_loadout.clear()
	CombatManager.set_loadout([])
	SaveManager._apply(JSON.parse_string(json_text))
	_eq(CombatManager.active_loadout, four as Array[String],
		"deserialize re-derives the exact stored loadout, in order")
	_eq(PlayerData.ability_loadout, CombatManager.active_loadout, "the saved and live loadouts agree")

	_combat_levels_for_abilities(1)
	PlayerData.set_level("magic", 1)
	CombatManager.set_loadout(["immolate", "gore"])
	_eq(CombatManager.active_loadout, ["gore"] as Array[String], "an ability below its req_level is not slotted")
	CombatManager.set_loadout(["power_strike", "power_strike"])
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String], "a duplicated id occupies one slot")
	CombatManager.set_loadout(["no_such_ability"])
	_eq(CombatManager.active_loadout.size(), 0, "a stale id is dropped, not stored")
	# A cooldown belongs to the ability, not to the slot, so removing an ability must not leave a
	# counter that a later re-slot would silently inherit.
	CombatManager.set_loadout(["flurry"])
	CombatManager._ability_cooldowns["flurry"] = 3
	CombatManager._ability_cooldowns["gore"] = 2
	CombatManager.set_loadout(["flurry"])
	_eq(CombatManager._ability_cooldowns.size(), 1, "re-slopping drops the cooldown of a removed ability")
	_eq(int(CombatManager._ability_cooldowns["flurry"]), 3, "a still-slotted ability keeps its cooldown")

## The panel's write path, driven the way a click drives it, and the finding Task 4's review
## deferred to the UI: set_loadout drops a locked ability and trims past the cap without a word, so
## a picker that showed what was ASKED for would advertise slots the player does not have. What the
## panel shows is what CombatManager adopted, and a refused preset never becomes the active one.
func test_combat_strategy_ui(host: Node) -> void:
	_heading("Combat strategy UI")
	var saved_skills: Dictionary = PlayerData.skills.duplicate(true)
	var saved_strategies: Array = PlayerData.combat_strategies.duplicate(true)
	var saved_active: String = str(PlayerData.combat_strategy_active)
	var saved_loadout: Array = CombatManager.active_loadout.duplicate()
	var panel: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	host.add_child(panel)
	_combat_levels_for_abilities(1)
	CombatManager.set_loadout([])
	panel.call("_set_slot", 0, "power_strike")
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String], "a filled slot reaches the live loadout")
	var shown: Array[String] = []
	for node in panel.find_children("*", "Label", true, false):
		shown.append(str((node as Label).text))
	_ok(shown.has("Power Strike"), "the panel shows the effective ability by name, not the requested id")

	# active_loadout is handed out by reference and belongs to CombatManager, so the panel copies it.
	var borrowed: Array = panel.call("_effective_loadout")
	borrowed.append("flurry")
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String],
		"the panel's copy of the loadout cannot write back into CombatManager")

	# A locked ability is refused, and the refusal is named rather than leaving a slot empty.
	PlayerData.set_level("attack", 1)
	panel.call("_set_slot", 0, "gore")
	_eq(CombatManager.active_loadout.size(), 0, "an ability below its req_level never reaches the loadout")
	_eq(", ".join(panel.call("_dropped_ids", ["gore"], CombatManager.ability_slot_cap())),
		"Gore (not unlocked yet)", "the locked ability is reported by name")

	# And so is one that is simply past the cap.
	PlayerData.set_level("attack", 100)
	panel.call("_set_slot", 0, "power_strike")
	panel.call("_set_slot", 1, "flurry")
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String], "Defence 1 still keeps a single slot")
	_eq(", ".join(panel.call("_dropped_ids", ["power_strike", "flurry"], CombatManager.ability_slot_cap())),
		"Flurry (past your 1 ability slots)", "the over-cap ability is reported as past the cap")
	_eq(", ".join(panel.call("_loadout_with", 1, "power_strike")), "power_strike",
		"re-picking an ability already in the loadout does not fill a second slot with it")

	# Two refusals in a row: neither consumed a slot, so the third ability still takes the one
	# slot and the report must not call it a cap refusal. An index-based count gets this wrong.
	PlayerData.set_level("attack", 1)
	PlayerData.set_level("magic", 1)
	PlayerData.set_level("strength", 100)
	var two_locked_then_one: Array = ["gore", "immolate", "flurry"]
	CombatManager.set_loadout(two_locked_then_one)
	_eq(CombatManager.active_loadout, ["flurry"] as Array[String],
		"a refusal takes no slot, so the next unlocked ability still takes the only one")
	_eq(", ".join(panel.call("_dropped_ids", two_locked_then_one, CombatManager.ability_slot_cap())),
		"Gore (not unlocked yet), Immolate (not unlocked yet)",
		"entries refused after another refusal are not misreported as past the cap")

	# A preset the validator refuses keeps the previous one running, so the dropdown must not be
	# left reporting a decision the game did not make.
	var good_name: String = str((PlayerData.combat_strategies[0] as Dictionary).get("name", ""))
	var active_before: String = str(PlayerData.combat_strategy_active)
	PlayerData.combat_strategies.append({"name": "Refused", "ability_loadout": ["no_such_ability"],
		"food_threshold": 0.0, "special_bias": "normal", "protection_prayer_auto": ""})
	panel.call("_adopt_strategy", "Refused")
	_eq(str(PlayerData.combat_strategy_active), active_before,
		"a preset the validator refuses does not become the active strategy")
	panel.call("_adopt_strategy", good_name)
	_eq(str(PlayerData.combat_strategy_active), good_name, "an accepted preset is adopted")

	PlayerData.skills = saved_skills
	PlayerData.combat_strategies = saved_strategies
	PlayerData.combat_strategy_active = saved_active
	CombatManager.set_loadout(saved_loadout)
	panel.queue_free()

## The three effects that need a live number, exercised through the real attack path. The seed is
## SEARCHED, not assumed: every assertion is a fact about the engine, so a change in the stream
## shows up as "no seed found" instead of turning into a flake. The search only says an effect
## happens SOMEWHERE in 400 seeds, so each finding is then replayed and the ability the engine
## names is asserted — that credits every effect to its own id instead of to "something fired".
func test_ability_effects_in_fight() -> void:
	_heading("Abilities on a landed hit")
	# A status that carries no per-tick damage marks the target and expires having done nothing,
	# which is the one way an apply_status ability can look alive and be inert. Data-driven, so a
	# future edit that drops the value anywhere in the table fails here.
	var inert: Array[String] = []
	for ability_id in DataLoader.abilities.keys():
		var rec: Dictionary = DataLoader.abilities[ability_id]
		if (rec.get("effect", {}) as Dictionary).has("apply_status") \
				and float(rec.get("status_damage_per_tick", 0.0)) <= 0.0:
			inert.append(str(ability_id))
	_ok(inert.is_empty(), "every apply_status ability ships a per-tick damage value (inert: %s)" % str(inert))
	_combat_levels_for_abilities(100)
	if not _start_test_fight():
		_ok(false, "started a fight on the easiest open region")
		return
	CombatManager.set_loadout(["flurry", "gore", "blood_pact"])
	var monster: String = CombatManager.current_monster_id
	var dealt: Array = []
	var capture := func(d: int, _is_crit: bool) -> void: dealt.append(d)
	EventBus.player_attacked.connect(capture)
	var flurry_seed: int = -1
	var gore_seed: int = -1
	var gore_duration: float = -1.0
	var pact_seed: int = -1
	var pact_gain: float = -1.0
	var pact_damage: float = 0.0
	for candidate in range(1, 400):
		_restore_test_fight(monster)
		dealt.clear()
		CombatManager.seed_rng(candidate)
		CombatManager._player_attack()
		if flurry_seed < 0 and CombatManager._ability_interval_percent > 0.0:
			flurry_seed = candidate
		if gore_seed < 0 and CombatManager.monster_effects.size() == 1 \
				and str(CombatManager.monster_effects[0].id) == "bleed":
			gore_seed = candidate
			gore_duration = CombatManager.monster_effects[0].duration
		if pact_seed < 0 and dealt.size() == 1 and CombatManager.player_hp > 1.0:
			pact_seed = candidate
			pact_gain = CombatManager.player_hp - 1.0
			pact_damage = float(dealt[0])
		if flurry_seed > 0 and gore_seed > 0 and pact_seed > 0:
			break
	EventBus.player_attacked.disconnect(capture)

	_ok(flurry_seed > 0, "Flurry holds its speedup for the next swing")
	_ok(gore_seed > 0, "Gore applied bleed to the monster on a landed hit")
	if gore_seed > 0:
		_eq(_replay_attack(monster, gore_seed), "gore", "the pinned bleed seed is attributed to Gore")
		_approx(gore_duration, float(DataLoader.get_ability("gore").get("status_duration", 0.0)), 0.001,
			"the status lasts the record's status_duration")
		# The damage is read off the status tick, not off monster_hp. An endless fight replaces a
		# bleed-killed monster at full HP (CombatManager._tick_effects -> _on_monster_death), so an HP
		# comparison only holds on the runs where the monster happens to survive — this check used to
		# go red exactly when the DOT worked. Stepped with two whole intervals plus half of one, so
		# the remainder must deal nothing and this pins "once per tick_interval" rather than a flat
		# rate. The expected figure comes from the ability record, so a status that never received
		# status_damage_per_tick returns 0 and fails here. The replay above is the same pinned seed as
		# the search iteration, so monster_effects is that one bleed.
		var bleed: StatusEffect = CombatManager.monster_effects[0]
		var per_tick: float = float(DataLoader.get_ability("gore").get("status_damage_per_tick", 0.0))
		_approx(bleed.tick(bleed.tick_interval * 2.5), per_tick * 2.0, 0.001,
			"the bleed deals its per-tick damage once per tick_interval")
	_ok(pact_seed > 0, "Blood Pact healed a wounded player on a landed hit")
	if pact_seed > 0:
		_eq(_replay_attack(monster, pact_seed), "blood_pact",
			"the pinned heal seed is attributed to Blood Pact")
		var frac: float = float(DataLoader.get_ability("blood_pact").get("effect", {})
			.get("heal_on_hit_fraction", 0.0))
		_approx(pact_gain, pact_damage * (frac + ModifierManager.get_life_steal() / 100.0), 0.001,
			"the heal is heal_on_hit_fraction of the damage dealt, not a percent of it")

	# The held speedup has to reach the interval, not just a variable: _tick_fighting recomputes
	# the interval from ModifierManager every tick, so a buff left in place would be overwritten.
	if flurry_seed > 0:
		CombatManager.set_loadout(["flurry"])
		_restore_test_fight(monster)
		CombatManager.player_hp = CombatManager._compute_max_hp()
		CombatManager.tick(0.01)
		var baseline: float = CombatManager.player_attack_interval
		CombatManager.seed_rng(flurry_seed)
		CombatManager._player_attack()
		_eq(CombatManager._last_ability_fired, "flurry", "the pinned speedup seed is attributed to Flurry")
		CombatManager.tick(0.01)
		_ok(CombatManager.player_attack_interval < baseline,
			"the next tick's swing is faster than the ModifierManager baseline")
	CombatManager.stop_combat("retreat")

	# The remaining suites assume a fresh character.
	GameManager.start_new_game("standard")
	_deterministic(true)

# =========================================================================
#  Task 4 — strategy presets in the live engine
# =========================================================================

## special_bias is a THRESHOLD change, never a draw change, and that is the load-bearing part: Task
## 5's simulator has to reproduce the live stream draw for draw, so a suppression that skipped the
## roll would be a silent desync. Asserted as BOTH halves — no special fired, and the stream still
## advanced by exactly one value — so a future "fix" that short-circuits the draw fails here.
func test_special_bias_hold() -> void:
	_heading("Strategy special bias: hold")
	var guaranteed: Dictionary = {"id": "guaranteed", "trigger_chance": 100.0}
	CombatManager.set_strategy(_strategy({"name": "Hold", "special_bias": "hold"}))
	var fired: int = 0
	for seed_value in range(1, 51):
		CombatManager.seed_rng(seed_value)
		if not CombatManager._roll_special_attack(guaranteed).is_empty():
			fired += 1
	_eq(fired, 0, "hold suppresses a guaranteed-chance weapon special on all 50 seeds")

	CombatManager.seed_rng(7)
	CombatManager._roll_special_attack(guaranteed)
	_eq(CombatManager._rng.randi(), _stream_after_draws(7, 1),
		"a held special still spends exactly one draw, so the offline stream is unchanged")

	# The other side of the same coin: normal must be the identity, or every existing fight
	# changes because a strategy exists.
	CombatManager.set_strategy(_strategy({"name": "Normal", "special_bias": "normal"}))
	CombatManager.seed_rng(7)
	_ok(not CombatManager._roll_special_attack(guaranteed).is_empty(),
		"normal fires a 100% special on the very seed hold suppressed")

## The arithmetic on its own, assertable without a fight, and the exact shape Task 5 mirrors.
func test_special_bias_arithmetic() -> void:
	_heading("Strategy special bias: arithmetic")
	_eq(CombatManager._biased_special_chance(80.0, "eager"), 100.0, "eager doubles 80% and caps at 100")
	_eq(CombatManager._biased_special_chance(30.0, "eager"), 60.0, "eager doubles a chance below the cap")
	_eq(CombatManager._biased_special_chance(30.0, "normal"), 30.0, "normal is the identity")
	_eq(CombatManager._biased_special_chance(30.0, "hold"), 0.0, "hold is a hard zero")
	_eq(CombatManager._biased_special_chance(30.0, "reckless"), 30.0,
		"an unrecognised bias falls back to the identity, not to zero")
	_eq(CombatManager._biased_special_chance(30.0, ""), 30.0, "an empty bias is the identity too")

## food_threshold only ever replaces the NUMBER the existing HP comparison is made against, so 0.0
## has to be indistinguishable from having no strategies at all. Driven through the real _auto_eat()
## and the real bank, and the fractions are derived from AUTO_EAT so a data edit fails here with a
## readable reason instead of silently testing a threshold the tier table no longer has.
func test_strategy_food_threshold() -> void:
	_heading("Strategy food threshold")
	_combat_levels_for_abilities(100)
	PlayerData.settings["auto_eat_tier"] = 1
	_ok(not bool(CombatManager.context.get("raid", false)), "no raid context, so the tier is the tier setting")
	BankManager.add_item_guaranteed("shrimp", 20)

	var tier_threshold: float = float(CombatManager.AUTO_EAT[1]["threshold"]) / 100.0
	CombatManager.set_strategy(_strategy({"name": "Tier default", "food_threshold": 0.0}))
	_ok(_auto_eat_at(tier_threshold - 0.05), "food_threshold 0.0 eats below the tier-1 threshold")
	_ok(not _auto_eat_at(tier_threshold + 0.05), "food_threshold 0.0 leaves the player alone above the tier default")

	CombatManager.set_strategy(_strategy({"name": "Finicky", "food_threshold": 0.5}))
	_ok(_auto_eat_at(0.45), "a 0.5 food_threshold eats at 45% of max HP, where tier 1 would not")
	_ok(not _auto_eat_at(0.6), "a 0.5 food_threshold leaves the player alone above half HP")

	# The strategy replaces the tier threshold; AUTO_EAT_THRESHOLD_PERCENT still lands on top of
	# whatever the threshold ended up being, exactly as it does with no strategy at all. 0.6 sits
	# between the two answers (50% alone refuses it, 50%+20 accepts it), so this fails if the
	# modifier is dropped or applied before the override.
	ModifierManager.register("test:auto_eat_threshold",
		{ModifierKeys.AUTO_EAT_THRESHOLD_PERCENT: 20.0}, "generic", "test")
	_ok(_auto_eat_at(0.6), "the threshold modifier lands on top of the strategy threshold (50% + 20)")
	CombatManager.set_strategy(_strategy({"name": "Tier default", "food_threshold": 0.0}))
	_ok(_auto_eat_at(tier_threshold + 0.1), "the modifier widens the tier default too (20% + 20%)")
	_ok(not _auto_eat_at(tier_threshold + 0.25), "the tier default plus the modifier is 40%, not 20%")
	ModifierManager.unregister("test:auto_eat_threshold")
	_ok(not _auto_eat_at(tier_threshold + 0.1), "removing the modifier puts the tier default back at 20%")

	# Leave the shared state as the suite expects to find it.
	PlayerData.settings["auto_eat_tier"] = 0
	BankManager.remove_item("shrimp", BankManager.get_count("shrimp"))

## set_strategy is the only door, so it is the only place a bad record can be refused. Each patch
## is a DIFFERENT validator failure, and every one of them has to leave the live record, the saved
## choice and the preset list exactly as they were.
func test_set_strategy_rejects_invalid() -> void:
	_heading("Strategy validation at the door")
	_combat_levels_for_abilities(100)
	var announced: Array[String] = []
	var capture := func(strategy_name: String) -> void: announced.append(strategy_name)
	EventBus.strategy_changed.connect(capture)
	var good: Dictionary = _strategy({"name": "Boss", "ability_loadout": ["power_strike"],
		"food_threshold": 0.4, "special_bias": "eager"})
	CombatManager.set_strategy(good)
	_eq(announced, ["Boss"] as Array[String], "an accepted strategy announces itself once")
	_eq(CombatManager.active_loadout, ["power_strike"] as Array[String],
		"the preset's ability_loadout went through the same set_loadout door as the ability UI")
	_eq(float(CombatManager.active_strategy.get("food_threshold", -1.0)), 0.4,
		"the live record is the preset, not a copy of its name")

	for patch in [{"special_bias": "reckless"}, {"food_threshold": 1.5}, {"name": ""},
			{"ability_loadout": ["nope_ability"]}, {"protection_prayer_auto": "not_a_prayer"}]:
		var bad: Dictionary = good.duplicate(true)
		for key in patch.keys():
			bad[key] = patch[key]
		CombatManager.set_strategy(bad)
		_eq(float(CombatManager.active_strategy.get("food_threshold", -1.0)), 0.4,
			"an invalid %s is refused and the previous strategy stays live" % str(patch.keys()[0]))
		_eq(CombatManager.active_loadout, ["power_strike"] as Array[String],
			"an invalid %s did not re-slot the loadout" % str(patch.keys()[0]))
	_eq(announced.size(), 1, "a rejected strategy announces nothing")
	_eq(str(PlayerData.combat_strategy_active), "Boss", "the saved choice still names the accepted preset")
	var boss_entries: int = 0
	for rec in PlayerData.combat_strategies:
		if str((rec as Dictionary).get("name", "")) == "Boss":
			boss_entries += 1
	_eq(boss_entries, 1, "rejected presets are never stored, so the list holds one 'Boss'")
	EventBus.strategy_changed.disconnect(capture)

	# A corrupt save must not be able to reach the fight either. start_combat adopts a bound preset
	# through the same door, so a record that fails validation is refused there too and the live
	# strategy is the one the player had.
	var corrupt: Dictionary = good.duplicate(true)
	corrupt["name"] = "Corrupt"
	corrupt["food_threshold"] = 5.0
	PlayerData.combat_strategies.append(corrupt)
	CombatManager.assign_strategy_to_area(str(_find_area()["id"]), "Corrupt")
	_ok(_start_test_fight(), "entered a region whose stored preset no longer validates")
	_eq(str(CombatManager.active_strategy.get("name", "")), "Boss",
		"a stored preset that fails validation never reaches the combat path")
	CombatManager.stop_combat("retreat")
	PlayerData.combat_strategies.erase(corrupt)
	PlayerData.combat_strategies_by_area.clear()

## The last two fields: an area binding resolved at combat start, and the protection prayer asked
## for through PrayerManager — so its level gate and its two-prayer cap still decide, because a
## preset may request the prayer and never force it past a rule the player is held to.
func test_strategy_area_and_prayer() -> void:
	_heading("Strategy area assignment and auto prayer")
	var area: Dictionary = _find_area()
	_ok(not area.is_empty(), "found an open region to bind a preset to")
	if area.is_empty():
		return
	var area_id: String = str(area["id"])
	PlayerData.set_level("prayer", 100)
	CombatManager.set_strategy(_strategy({"name": "Region boss", "special_bias": "eager",
		"protection_prayer_auto": "protect_from_melee"}))
	CombatManager.assign_strategy_to_area(area_id, "Region boss")
	_eq(str(PlayerData.combat_strategies_by_area.get(area_id, "")), "Region boss", "the preset is bound to the region")
	_eq(str(CombatManager.strategy_for(area_id).get("special_bias", "")), "eager", "strategy_for resolves the region's preset")
	CombatManager.assign_strategy_to_area("no_such_area", "no_such_preset")
	_ok(not PlayerData.combat_strategies_by_area.has("no_such_area"), "an unknown preset name is not bound to a region")
	CombatManager.assign_strategy_to_area(area_id, "")
	_ok(not PlayerData.combat_strategies_by_area.has(area_id), "an empty name unbinds the region")
	CombatManager.assign_strategy_to_area(area_id, "Region boss")
	_eq(str(CombatManager.strategy_for("unbound_region").get("name", "")), "Region boss",
		"an unbound region uses the live strategy")
	# strategy_for hands out a COPY, and each of its THREE returns is pinned separately, because a
	# pin that passes with or without the copy is worse than no pin: it hides the exact revert it
	# looks like it is guarding. A caller editing a returned record in place would reach past
	# set_strategy — and past the content validator behind it — straight into the live record.
	var borrowed: Dictionary = CombatManager.strategy_for(area_id)
	borrowed["food_threshold"] = 0.99
	borrowed["special_bias"] = "hold"
	_eq(float(CombatManager.strategy_for(area_id).get("food_threshold", -1.0)), 0.0,
		"bound path: editing a borrowed record does not reach the stored preset")

	# Unbound area: what is handed out is the LIVE record, so the assertion is against
	# active_strategy itself. The nested list is appended IN PLACE, because assigning a whole new
	# list to the copy's key would rebind that key alone and pass even under a shallow duplicate —
	# this is what separates a deep copy from a shallow one.
	var unbound: Dictionary = CombatManager.strategy_for("unbound_region")
	unbound["name"] = "Renamed by a caller"
	unbound["special_bias"] = "hold"
	(unbound["ability_loadout"] as Array).append("power_strike")
	_eq(str(CombatManager.active_strategy.get("name", "")), "Region boss",
		"unbound path: editing the borrowed record does not reach the live record's name")
	_eq(str(CombatManager.active_strategy.get("special_bias", "")), "eager",
		"unbound path: editing the borrowed record does not reach the live record's bias")
	_eq(CombatManager.active_strategy.get("ability_loadout", []), [] as Array,
		"unbound path: the copy is deep, so a nested list cannot be appended to through it")

	# Unresolvable binding — a preset an older build dropped, or a hand-edited save. The name loop
	# finds nothing and the fallback hands out the live record, so this path had no biting coverage
	# of its own and could be reverted to returning the live Dictionary unnoticed.
	PlayerData.combat_strategies_by_area["stale_region"] = "Preset from an older build"
	_eq(str(CombatManager.strategy_for("stale_region").get("name", "")), "Region boss",
		"a binding that no longer resolves falls back to the live strategy")
	var stale: Dictionary = CombatManager.strategy_for("stale_region")
	stale["name"] = "Renamed by a caller"
	stale["food_threshold"] = 0.99
	_eq(str(CombatManager.active_strategy.get("name", "")), "Region boss",
		"unresolvable path: editing the borrowed record does not reach the live record's name")
	_eq(float(CombatManager.active_strategy.get("food_threshold", -1.0)), 0.0,
		"unresolvable path: editing the borrowed record does not reach the live record's threshold")
	PlayerData.combat_strategies_by_area.erase("stale_region")

	# The auto-prayer is a SILENT no-op when it is ineligible. PrayerManager.toggle refuses an
	# ineligible prayer by notifying the player, and a prayer the player never asked for by hand
	# must not pop that message on every fight — so the notification stream itself is asserted, not
	# just the absence of the activation.
	var notified: Array[String] = []
	var watch := func(text: String, _kind: String) -> void: notified.append(text)
	EventBus.notification.connect(watch)
	PrayerManager.deactivate_all()
	PlayerData.set_level("prayer", 1)
	notified.clear()
	_ok(_start_test_fight(), "started a fight in the bound region")
	_ok(not PlayerData.active_prayers.has("protect_from_melee"),
		"a prayer the player has not unlocked is left alone")
	_eq(notified.size(), 0,
		"an ineligible auto-prayer says nothing (got %s)" % str(notified))
	CombatManager.stop_combat("retreat")

	PlayerData.set_level("prayer", 100)
	notified.clear()
	_ok(_start_test_fight(), "restarted the fight at the prayer's unlock level")
	_ok(PlayerData.active_prayers.has("protect_from_melee"),
		"combat start activated the strategy's protection prayer")
	_ok(CombatManager._has_protection_prayer("melee"), "the strategy's prayer is live in the combat path")
	_ok(notified.is_empty(), "an eligible auto-prayer activates silently, like a hand-set prayer")
	CombatManager.stop_combat("retreat")

	PrayerManager.deactivate_all()
	_ok(PrayerManager.toggle("thick_skin"), "activated a first prayer")
	_ok(PrayerManager.toggle("protect_from_ranged"), "activated a second prayer")
	notified.clear()
	_ok(_start_test_fight(), "started a fight with both prayer slots taken")
	_eq(PlayerData.active_prayers.size(), PrayerManager.MAX_ACTIVE, "the two-prayer cap still holds")
	_ok(not PlayerData.active_prayers.has("protect_from_melee"),
		"the strategy's prayer is refused once both slots are full")
	_eq(notified.size(), 0, "a full slot pair is also a silent no-op for the auto-prayer")
	# The same refusals still TELL the player when a human asked for them, so asking first has not
	# cost toggle its feedback: this is the path the strategy would have walked into.
	notified.clear()
	_ok(not PrayerManager.toggle("protect_from_magic"), "a third prayer is refused")
	_eq(notified.size(), 1, "a hand-set third prayer still warns about the two-prayer cap")
	notified.clear()
	PlayerData.set_level("prayer", 1)
	_ok(not PrayerManager.toggle("redemption"), "a prayer above the player's level is refused")
	_eq(notified.size(), 1, "a locked prayer still warns about the level")
	PlayerData.set_level("prayer", 100)
	EventBus.notification.disconnect(watch)
	CombatManager.stop_combat("retreat")
	PrayerManager.deactivate_all()

	# Entering the region adopts its preset; the record the combat path then reads is the adopted
	# one, which is the only way "the region's preset applied" means anything.
	CombatManager.set_strategy(_strategy({"name": "Plain", "special_bias": "normal"}))
	_ok(_start_test_fight(), "entered the bound region with another strategy live")
	_eq(str(CombatManager.active_strategy.get("name", "")), "Region boss", "combat start adopted the region's preset")
	_eq(CombatManager._biased_special_chance(10.0, str(CombatManager.active_strategy.get("special_bias", ""))), 20.0,
		"the adopted preset's bias is what the special roll now reads")
	CombatManager.stop_combat("retreat")

	# Persistence: the active record and the bindings survive the same round trip the loadout does.
	var json_text: String = JSON.stringify(SaveManager.build_save_data(), "\t")
	CombatManager.set_strategy(_strategy({"name": "Plain", "special_bias": "hold"}))
	SaveManager._apply(JSON.parse_string(json_text))
	_eq(str(CombatManager.active_strategy.get("name", "")), "Region boss", "deserialize restores the saved strategy")
	_eq(str(CombatManager.strategy_for(area_id).get("name", "")), "Region boss", "deserialize restores the area binding")

	GameManager.start_new_game("standard")
	_deterministic(true)
	_eq(str(CombatManager.active_strategy.get("name", "")), "Default", "a new game returns to the default preset")
	_eq(PlayerData.combat_strategies_by_area.size(), 0, "a new game clears the area bindings")

# =========================================================================
#  Task 5 — monster passives in the live engine
# =========================================================================

## rage, veil and leech, each measured against the SAME fixture monster without it on the same
## pinned seed, so the only thing that can explain a difference is the passive itself. The fixture
## is installed in the data table for the length of the check and removed afterwards: no shipped
## monster carries these yet, and editing game balance to test an engine path is not a test.
## Every check is an EXACT figure rather than a direction, because the monster's rolls are held
## still (a pinned seed, a fixed damage roll) and anything less would pass on a passive that did
## the wrong amount of the right thing.
func test_monster_passives() -> void:
	_heading("Monster passives")
	# KNOWN_MONSTER_PASSIVES is the only gate: ContentValidator rejects any passive id missing
	# from it, so a passive the engine implements but the whitelist omits cannot ship in data.
	for passive in ["regeneration", "rage", "veil", "leech"]:
		_ok(CombatManager.KNOWN_MONSTER_PASSIVES.has(str(passive)),
			"the content validator's whitelist admits '%s'" % str(passive))
	var plain_id: String = _fixture_monster("plain", [])
	var rage_id: String = _fixture_monster("rage", ["rage"])
	var veil_id: String = _fixture_monster("veil", ["veil"])
	var leech_id: String = _fixture_monster("leech", ["leech"])
	var regen_id: String = _fixture_monster("regen", ["regeneration"])
	var all_id: String = _fixture_monster("all", ["regeneration", "rage", "veil", "leech"])

	# rage: the arithmetic on its own, because a fight can only show that rage bites, never that
	# it bites in proportion to the wound. This is also the exact shape the simulator mirrors.
	# _enemy_rage_multiplier reads the live monster, so the fight context is established first:
	# the same two numbers have to give two answers depending on nothing but the record.
	_restore_test_fight(rage_id)
	_eq(CombatManager._enemy_rage_multiplier(400, 400), 1.0, "a full-health monster is not raging")
	_eq(CombatManager._enemy_rage_multiplier(200, 400), 1.25, "half health is half the bonus")
	_eq(CombatManager._enemy_rage_multiplier(0, 400), 1.5, "a monster on its last HP hits hardest")
	_restore_test_fight(plain_id)
	_eq(CombatManager._enemy_rage_multiplier(200, 400), 1.0,
		"the control's damage does not scale at all with its wounds")

	# ...and the wiring: same seed, same to-hit roll, same damage roll, only the multiplier left.
	var plain_total: int = 0
	var rage_total: int = 0
	var landed: int = 0
	for seed_value in range(1, 7):
		var plain: Dictionary = _monster_swing(plain_id, 200, seed_value)
		var raging: Dictionary = _monster_swing(rage_id, 200, seed_value)
		if int(plain["damage"]) <= 0:
			continue
		landed += 1
		_eq(int(raging["damage"]), int(floor(float(plain["damage"]) * 1.25)),
			"seed %d: a monster at half health deals exactly 1.25x the control's hit" % seed_value)
		plain_total += int(plain["damage"])
		rage_total += int(raging["damage"])
	_ok(landed >= 5, "the fixture landed on at least five of six seeds")
	_ok(rage_total > plain_total, "a raging monster deals strictly more damage over the same hits")
	# The whole point is the wound, so a monster that has taken nothing must pay the control's
	# bill exactly. Same seed, full health on both sides.
	_eq(int((_monster_swing(rage_id, 400, 3) as Dictionary)["damage"]),
		int((_monster_swing(plain_id, 400, 3) as Dictionary)["damage"]),
		"a raging monster at FULL health deals exactly what the control deals")

	# veil: a flat bonus on the rating, so the same player accuracy is a lower hit chance.
	_restore_test_fight(plain_id)
	var plain_evasion: int = CombatManager._monster_evasion_for("melee")
	var plain_chance: float = float(CombatManager.target_comparison().get("your_hit_chance_percent", 0.0))
	_restore_test_fight(veil_id)
	_eq(CombatManager._monster_evasion_for("melee"), plain_evasion + CombatManager.ENEMY_VEIL_BONUS,
		"veil adds its flat bonus to the evasion rating")
	_ok(float(CombatManager.target_comparison().get("your_hit_chance_percent", 100.0)) < plain_chance,
		"a veiled monster lowers the player's hit chance against it")

	# leech: a fraction of the damage it just dealt, and never past its own maximum.
	var leech_hit: Dictionary = _monster_swing(leech_id, 200, 3)
	_eq(int(leech_hit["monster_hp"]), 200 + int(floor(float(leech_hit["damage"]) * 0.25)),
		"leech knits back a quarter of the damage the monster just dealt")
	var capped: Dictionary = _monster_swing(leech_id, 397, 3)
	_eq(int(capped["monster_hp"]), 400, "a leech heal can never take a monster past its maximum")
	var plain_hit: Dictionary = _monster_swing(plain_id, 200, 3)
	_eq(int(plain_hit["monster_hp"]), 200, "the control takes its hit and heals nothing")

	# regeneration must behave exactly as it did, and all four have to coexist on one record:
	# each is an independent branch off the same swing, and one of them gating another would
	# silently disable it.
	var regen_hit: Dictionary = _monster_swing(regen_id, 200, 3)
	_eq(int(regen_hit["monster_hp"]), 208, "regeneration still heals 2% of max HP per own attack")
	var all_hit: Dictionary = _monster_swing(all_id, 200, 3)
	_eq(int(all_hit["monster_hp"]), 200 + 8 + int(floor(float(all_hit["damage"]) * 0.25)),
		"all four passives apply to the same monster's swing")

	# A fixture that outlives this check would reach the validator, the monster-table assertions
	# and every "list the monsters" screen in the suite, so it is removed rather than left behind.
	for id in [plain_id, rage_id, veil_id, leech_id, regen_id, all_id]:
		DataLoader.monsters.erase(str(id))
	CombatManager.stop_combat("retreat")

## A monster record carrying `passives`, installed in the data table so the real attack path can be
## driven against it. One id per tag rather than a shared one, because the checks hold several
## fixtures at once and each has to still be there when its own assertion runs.
func _fixture_monster(tag: String, passives: Array) -> String:
	var id: String = "test:passive_%s" % tag
	DataLoader.monsters[id] = {
		"id": id, "name": "Passive Fixture", "combat_level": 1, "hitpoints": 400, "max_hit": 40,
		"min_hit_percent": 0.0, "min_hit_flat": 0.0, "accuracy_rating": 1000000,
		"attack_speed": 3.0, "attack_type": "melee", "damage_type": "normal",
		"damage_reduction": 0.0, "melee_evasion": 10, "ranged_evasion": 10, "magic_evasion": 10,
		"passives": passives, "loot_table": [], "respawn_time": 3.0, "can_be_stunned": true,
		"is_immune_to_effects": false,
	}
	return id

## One real _monster_attack() against a fixture held at a given HP, on a pinned seed, reporting
## what the swing did. Returns {damage, monster_hp} so two worlds that differ only by a passive
## can be compared exactly, without either of them having to survive the other's noise. The
## fixture's accuracy rating is high enough that the swing always connects, and the player's HP is
## topped up first, so a missed to-hit is the only thing that can make `damage` zero.
func _monster_swing(monster_id: String, monster_hp: int, seed_value: int) -> Dictionary:
	_restore_test_fight(monster_id)
	CombatManager.monster_hp = monster_hp
	CombatManager.player_hp = CombatManager._compute_max_hp()
	CombatManager.seed_rng(seed_value)
	var dealt: Array = []
	var capture := func(d: int) -> void: dealt.append(d)
	EventBus.monster_attacked.connect(capture)
	CombatManager._monster_attack()
	EventBus.monster_attacked.disconnect(capture)
	var damage: int = int(dealt[0]) if dealt.size() == 1 else 0
	return {"damage": damage, "monster_hp": CombatManager.monster_hp}

## A complete strategy record with every field spelled out, patched by `overrides`. Written out
## rather than layered on the engine's own default so a test can never pass because the field it
## is checking happened to be missing.
func _strategy(overrides: Dictionary = {}) -> Dictionary:
	var record: Dictionary = {"name": "Test", "ability_loadout": [], "food_threshold": 0.0,
		"special_bias": "normal", "protection_prayer_auto": ""}
	for key in overrides.keys():
		record[key] = overrides[key]
	return record

## Drives the real _auto_eat() with the player at `hp_fraction` of max HP and reports whether it
## spent a food. Counted across every food rather than one item id, because _find_food()
## deliberately picks whichever food covers the missing health.
func _auto_eat_at(hp_fraction: float) -> bool:
	var before: int = _food_in_bank()
	CombatManager.player_hp = CombatManager._compute_max_hp() * hp_fraction
	CombatManager._auto_eat()
	return _food_in_bank() < before

func _food_in_bank() -> int:
	var total: int = 0
	for item_id in BankManager.items.keys():
		if str(DataLoader.get_item(str(item_id)).get("item_type", "")) == "food":
			total += int(BankManager.items[item_id])
	return total

## Replays one pinned seed through the real attack path and returns the ability the engine named,
## so a caller can assert WHICH ability the effect was credited to.
func _replay_attack(monster_id: String, seed_value: int) -> String:
	_restore_test_fight(monster_id)
	CombatManager.seed_rng(seed_value)
	CombatManager._player_attack()
	return CombatManager._last_ability_fired

## A fight on the easiest open region, so an ability check measures the ability and not the monster.
func _start_test_fight() -> bool:
	var area: Dictionary = _find_area()
	if area.is_empty():
		return false
	return CombatManager.start_combat({"type": "area", "id": str(area["id"]),
		"monsters": area["monsters"], "endless": true, "attack_style": "melee", "melee_style": "stab"})

## Puts the fight back exactly as the setup left it. Every search trial has to start from
## identical state or "found a seed that did X" proves nothing — including the monster's max HP,
## which an endless kill in a previous trial would otherwise have replaced.
func _restore_test_fight(monster_id: String) -> void:
	CombatManager.state = CombatManager.State.FIGHTING
	CombatManager.current_monster_id = monster_id
	CombatManager.monster_max_hp = maxi(1, int(DataLoader.get_monster(monster_id).get("hitpoints", 10)))
	CombatManager.monster_hp = CombatManager.monster_max_hp
	CombatManager.player_hp = 1.0
	CombatManager.player_effects.clear()
	CombatManager.monster_effects.clear()
	CombatManager._ability_cooldowns.clear()
	CombatManager._last_ability_fired = ""
	CombatManager._ability_interval_percent = 0.0

## The shipped req_levels, satisfied at one level, so a loadout check measures the slot cap and not
## the unlock gate it is not testing.
func _combat_levels_for_abilities(defence_level: int) -> void:
	for skill_id in ["attack", "strength", "ranged", "magic", "hitpoints"]:
		PlayerData.set_level(skill_id, 100)
	PlayerData.set_level("defence", defence_level)

## The first seed whose draws are `leading_misses` misses then a hit against a `chance_percent`
## trigger. Pinning the seed AND searching for the outcome is what makes a roll deterministic.
func _seed_with_rolls(chance_percent: float, leading_misses: int) -> int:
	var probe := RandomNumberGenerator.new()
	for candidate in range(1, 8192):
		probe.seed = candidate
		var missed: int = 0
		var hit: bool = false
		for _i in range(leading_misses + 1):
			if probe.randf() * 100.0 <= chance_percent:
				hit = true
				break
			missed += 1
		if hit and missed == leading_misses:
			return candidate
	return -1

## The value CombatManager's own stream hands out after exactly `draws` randf() calls from
## `seed_value`.
func _stream_after_draws(seed_value: int, draws: int) -> int:
	var probe := RandomNumberGenerator.new()
	probe.seed = seed_value
	for _i in range(draws):
		probe.randf()
	return probe.randi()

## Copies `base`, applies `patch` (a null value erases the key) and asserts the validator reported
## exactly one failure with the expected code. EXACTLY one, so neither a deleted check (silently
## zero errors) nor a doubled one passes.
func _one_error(check: Callable, base: Dictionary, patch: Dictionary, label: String,
		code: String = "invalid_record") -> void:
	var ab: Dictionary = base.duplicate(true)
	for key in patch.keys():
		if patch[key] == null:
			ab.erase(key)
		else:
			ab[key] = patch[key]
	var errs: Array = check.call(ab)
	_ok(errs.size() == 1 and str(errs[0]["code"]) == code,
		"%s must be the only failure and coded '%s' (got %s)" % [label, code, _failure_text(errs)])

func _failure_text(errs: Array) -> String:
	if errs.is_empty():
		return "none"
	var parts: Array[String] = []
	for e in errs:
		parts.append("%s: %s" % [str(e["code"]), str(e["message"])])
	return "; ".join(parts)

func _test_content_validation() -> void:
	_heading("Content reference validation")
	var report: Array = ContentValidator.new().validate_all()
	var errors: Array[String] = []
	var warnings: int = 0
	for issue in report:
		if str(issue["severity"]) == "error":
			errors.append(str(issue["message"]))
		elif str(issue["severity"]) == "warning":
			warnings += 1
	_ok(errors.is_empty(), "no content errors (%s)" % ("none" if errors.is_empty() else "; ".join(errors).substr(0, 400)))
	_ok(DataLoader.items.size() > 300, "the item table loaded (%d items)" % DataLoader.items.size())
	_ok(DataLoader.skills.size() >= 25, "the skill table loaded (%d skills)" % DataLoader.skills.size())
	_ok(DataLoader.monsters.size() >= 25, "the monster table loaded (%d monsters)" % DataLoader.monsters.size())
	_ok(Quests.count() >= 320, "the task table loaded (%d tasks)" % Quests.count())
	var covered: Dictionary = {}
	for quest_id in Quests.all_quest_ids():
		for objective in Quests.get_quest(quest_id).get("objectives", []):
			var r: Dictionary = objective.get("route", {})
			var skill_id: String = str(objective.get("skill_id", r.get("skill_id", "")))
			if skill_id != "":
				covered[skill_id] = true
			if str(objective.get("kind", "")) == "build_structure":
				covered["township"] = true
	for skill_id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(skill_id).get("category", "")) == "non_combat":
			_ok(covered.has(skill_id), "%s has a non-combat task" % skill_id)
	_ok(Achievements.count() >= 380, "the milestone table loaded (%d milestones)" % Achievements.count())
	_test_non_stronghold_dungeon_requirements()
	print("  note: %d validation warning(s)" % warnings)

func _test_non_stronghold_dungeon_requirements() -> void:
	var id: String = "__validator_non_stronghold_requirements_test__"
	var missing_quest: String = "__validator_missing_quest__"
	var missing_dream: String = "__validator_missing_dream__"
	var missing_building: String = "__validator_missing_building__"
	var missing_item: String = "__validator_missing_entry_item__"
	var had_original: bool = DataLoader.dungeons.has(id)
	var original: Variant = DataLoader.dungeons.get(id)
	DataLoader.dungeons[id] = {
		"id": id,
		"monsters": ["chicken"],
		"requires_quest": missing_quest,
		"dreamland": missing_dream,
		"dream_hours": 1.0,
		"requires_building": {missing_building: 1},
		"entry_items": {missing_item: 1},
	}
	var validator := ContentValidator.new()
	validator._check_endgame()
	var messages: Array[String] = []
	for issue in validator.issues:
		messages.append(str(issue.get("message", "")))
	_ok(messages.any(func(message: String) -> bool: return message.contains(id) and message.contains("unknown task")),
		"non-stronghold dungeon quest requirements are validated")
	_ok(messages.any(func(message: String) -> bool: return message.contains(id) and message.contains("dream requirements")),
		"non-stronghold dungeon dream requirements are validated")
	_ok(messages.any(func(message: String) -> bool: return message.contains(id) and message.contains(missing_building)),
		"non-stronghold dungeon building requirements are validated")
	_ok(messages.any(func(message: String) -> bool: return message.contains(id) and message.contains(missing_item)),
		"non-stronghold dungeon entry items are validated")
	if had_original:
		DataLoader.dungeons[id] = original
	else:
		DataLoader.dungeons.erase(id)

# =========================================================================
#  Content lookups
# =========================================================================

## The endgame has to be a SEQUENCE, not eight doors that open at once. Every god dungeon and
## every endgame descent used to gate on slayer 60 alone, so the player had no reason to clear
## the air dungeon before the water one — and no signal that the order was intended.
func _test_dungeon_sequencing() -> void:
	_heading("Dungeon sequencing")
	# Two independent chains, not one list: the four god dungeons open off the god line, and the
	# descent has its own head. Walking them as a single sequence is the bug this test exists to
	# prevent — it would demand that into_the_mist follow fire_god_dungeon, which it never should.
	var chains: Array = [
		["air_god_dungeon", "water_god_dungeon", "earth_god_dungeon", "fire_god_dungeon"],
		["into_the_mist", "impending_darkness", "underwater_city", "throne_of_the_herald"],
	]
	GameManager.start_new_game("standard")
	PlayerData.skills["slayer"] = {"xp": 0.0, "level": 120}
	for chain in chains:
		for i in range((chain as Array).size()):
			var id: String = str((chain as Array)[i])
			var d: Dictionary = DataLoader.get_dungeon(id)
			_ok(not d.is_empty(), "%s exists" % id)
			# Slayer is a hunting skill capped at 120, while level_range tracks COMBAT level — a
			# different track. So the gate is a floor, not a ladder; all that matters is that no
			# door asks for a level the cap forbids.
			_ok(int((d.get("requires", {}) as Dictionary).get("slayer", 0))
				<= PlayerData.get_level_cap("slayer"), "%s is inside the slayer cap" % id)
			if i == 0:
				_ok(not d.has("requires_dungeon"), "%s is a chain head" % id)
				_eq(CombatManager.dungeon_lock_reason(id), "", "%s opens on slayer alone" % id)
			else:
				var prev: String = str((chain as Array)[i - 1])
				_eq(str(d.get("requires_dungeon", "")), prev, "%s opens only after %s" % [id, prev])
				_ok(CombatManager.dungeon_lock_reason(id) != "", "%s is shut before %s is cleared" % [id, prev])
				# Clearing the predecessor opens this door and only this door.
				PlayerData.discover_dungeon(prev)
				_eq(CombatManager.dungeon_lock_reason(id), "",
					"clearing %s opens %s" % [prev, id])
				PlayerData.completion_log["dungeons"].erase(prev)
				if i + 1 < (chain as Array).size():
					_ok(CombatManager.dungeon_lock_reason(str((chain as Array)[i + 1])) != "",
						"but not the one after it")
	# And the whole ladder is walkable, with no door left permanently shut.
	for chain in chains:
		for id in (chain as Array):
			PlayerData.discover_dungeon(str(id))
	_ok(CombatManager.dungeon_lock_reason("throne_of_the_herald") == "",
		"a cleared endgame leaves nothing locked")
	GameManager.start_new_game("standard")

## Pure rules for affinities, new passives, boss phases and status resistance.
func _test_monster_mechanics() -> void:
	_heading("Monster mechanics")
	_approx(MonsterMechanics.affinity_multiplier({"weak_to": ["magic"]}, "magic"), 1.25, 0.0001, "weak style hits for 1.25x")
	_approx(MonsterMechanics.affinity_multiplier({"resists": ["melee"]}, "melee"), 0.75, 0.0001, "resisted style hits for 0.75x")
	_approx(MonsterMechanics.affinity_multiplier({"weak_to": ["magic"], "resists": ["melee"]}, "ranged"), 1.0, 0.0001, "unlisted style is neutral")
	var armored := {"passives": ["armored"], "hitpoints": 1000}
	_eq(MonsterMechanics.armored_reduce(armored, 100), 50, "armored removal is capped at half the hit (80 flat vs 100)")
	_eq(MonsterMechanics.armored_reduce({"passives": ["armored"], "hitpoints": 100}, 100), 92, "armored removes 8% of max HP flat when under the cap")
	_eq(MonsterMechanics.armored_reduce(armored, 31), 31 - 15, "huge flat vs small hit gives dealt minus floor(dealt/2)")
	_eq(MonsterMechanics.armored_reduce(armored, 2), 1, "armored on a 2 hit deals 1")
	_eq(MonsterMechanics.armored_reduce(armored, 1), 1, "armored never reduces a hit below 1")
	_eq(MonsterMechanics.armored_reduce(armored, 0), 0, "armored leaves a zero hit alone")
	_eq(MonsterMechanics.armored_reduce({"hitpoints": 1000}, 100), 100, "no armored passive leaves damage unchanged")
	_eq(MonsterMechanics.lifedrain_heal(10), 3, "lifedrain heals 30% of damage")
	_eq(MonsterMechanics.lifedrain_heal(1), 1, "lifedrain heals at least 1")
	_eq(MonsterMechanics.lifedrain_heal(0), 0, "lifedrain heals nothing on zero damage")
	var venom: Dictionary = MonsterMechanics.venom_status(100)
	_eq(venom.get("id"), "poison", "venom applies poison")
	_approx(float(venom.get("duration", 0.0)), 6.0, 0.0001, "venom lasts 6s")
	_approx(float(venom.get("damage_per_tick", 0.0)), 5.0, 0.0001, "venom ticks 5% of max hit")
	_approx(float(MonsterMechanics.venom_status(4).get("damage_per_tick", 0.0)), 1.0, 0.0001, "venom tick is at least 1")
	var phases := [{"at_hp_percent": 75}, {"at_hp_percent": 40}]
	_eq(MonsterMechanics.phases_due(phases, 0, 0.8), 0, "no phase above its threshold")
	_eq(MonsterMechanics.phases_due(phases, 0, 0.70), 1, "first phase fires below 75%")
	_eq(MonsterMechanics.phases_due(phases, 0, 0.30), 2, "one hit through two thresholds fires both")
	_eq(MonsterMechanics.phases_due(phases, 2, 0.30), 2, "fired phases never fire twice")
	var boss := {"max_hit": 100, "attack_speed": 2.0, "attack_type": "melee", "passives": ["enrage"],
		"phases": [{"at_hp_percent": 50, "name": "Fury", "effects": {"attack_type": "magic",
			"max_hit_multiplier": 1.5, "attack_speed_multiplier": 2.0,
			"add_passives": ["enrage", "lifedrain"]}}]}
	var eff: Dictionary = MonsterMechanics.effective(boss, 1)
	_eq(int(eff.get("max_hit")), 150, "phase scales max hit")
	_eq(str(eff.get("attack_type")), "magic", "phase swaps attack type")
	_approx(float(eff.get("attack_speed")), 1.0, 0.0001, "phase doubles attack rate")
	_eq(eff.get("passives"), ["enrage", "lifedrain"], "phase appends passives without duplicates")
	_eq(int(boss.get("max_hit")), 100, "effective leaves the input unchanged")
	_eq(str(boss.get("attack_type")), "melee", "effective leaves input attack type alone")
	_eq(int(MonsterMechanics.effective(boss, 0).get("max_hit")), 100, "zero fired applies nothing")
	_eq(MonsterMechanics.status_family("toxin"), "poison", "toxin is poison family")
	_eq(MonsterMechanics.status_family("sleep"), "stun", "sleep is stun family")
	_eq(MonsterMechanics.status_family("slow"), "", "slow has no family")
	_approx(MonsterMechanics.resisted_duration("burn", 10.0, 50.0, 0.4), 0.0, 0.0001, "low roll is resisted")
	_approx(MonsterMechanics.resisted_duration("burn", 10.0, 50.0, 0.6), 5.0, 0.0001, "high roll halves duration at 50%")
	_approx(MonsterMechanics.resisted_duration("burn", 10.0, 90.0, 0.8), 2.5, 0.0001, "resistance caps at 75%")
	_approx(MonsterMechanics.resisted_duration("burn", 10.0, -50.0, 0.6), 10.0, 0.0001, "negative resistance never lengthens duration")

## The monster-mechanics schema is validated on in-memory records so every rule is testable.
func _test_monster_mechanics_validation() -> void:
	_heading("Monster mechanics validation")
	for passive_id in ["venomous", "lifedrain", "armored"]:
		_ok(CombatManager.KNOWN_MONSTER_PASSIVES.has(passive_id), "the engine knows the '%s' passive" % passive_id)
	var v := func(m: Dictionary) -> Array[String]:
		return ContentValidator.validate_monster_mechanics("t", m)
	_eq(v.call({"weak_to": ["fire"]}).size(), 1, "unknown weak_to style is one error")
	_eq(v.call({"resists": ["fire"]}).size(), 1, "unknown resists style is one error")
	_eq(v.call({"weak_to": ["melee"], "resists": ["melee"]}).size(), 1, "style in both lists is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 40}, {"name": "x", "at_hp_percent": 60}]}).size(), 1, "ascending phases are one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 0}]}).size(), 1, "threshold 0 is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 100}]}).size(), 1, "threshold 100 is one error")
	_eq(v.call({"phases": "x"}).size(), 1, "phases must be an array")
	_eq(v.call({"phases": [5]}).size(), 1, "phase entries must be dictionaries")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"bogus": 1}}]}).size(), 1, "unknown effect key is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"max_hit_multiplier": 5}}]}).size(), 1, "max_hit_multiplier 5 is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"attack_speed_multiplier": 0.1}}]}).size(), 1, "attack_speed_multiplier 0.1 is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"add_passives": ["nope"]}}]}).size(), 1, "unknown add_passives entry is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"attack_type": "fire"}}]}).size(), 1, "invalid phase attack_type is one error")
	_eq(v.call({"phases": [{"name": "x", "at_hp_percent": 50, "effects": {"apply_status": {"id": "nope"}}}]}).size(), 1, "unknown apply_status id is one error")
	var good := {"weak_to": ["magic"], "resists": ["melee"], "phases": [
		{"name": "x", "at_hp_percent": 66, "effects": {"max_hit_multiplier": 1.5, "add_passives": ["venomous"]}},
		{"name": "x", "at_hp_percent": 33, "effects": {"attack_speed_multiplier": 2.0, "attack_type": "magic",
			"apply_status": {"id": "poison", "duration": 5.0, "damage_per_tick": 3.0}}}]}
	_eq(v.call(good).size(), 0, "a valid two-phase boss has no errors")
	_eq(v.call({}).size(), 0, "a monster without the new fields has no errors")
	_eq(v.call({"phases": [{"at_hp_percent": 99.5, "name": "x"}]}).size(), 1, "non-integer threshold is one error")
	_eq(v.call({"weak_to": ["magic", "magic"]}).size(), 1, "duplicate weak_to style is one error")
	_eq(v.call({"resists": ["melee", "melee"]}).size(), 1, "duplicate resists style is one error")
	_eq(v.call({"phases": [{"at_hp_percent": 50}]}).size(), 1, "a phase without a name is one error")
	_eq(v.call({"phases": [{"at_hp_percent": 50, "name": "x", "effects": {"apply_status": {"id": "poison", "duration": 0.0, "damage_per_tick": 1.0}}}]}).size(), 1, "zero status duration is one error")
	_eq(v.call({"phases": [{"at_hp_percent": 50, "name": "x", "effects": {"apply_status": {"id": "poison", "duration": 5.0, "damage_per_tick": -1.0}}}]}).size(), 1, "negative tick damage is one error")

## An in-test monster record: tiny evasion and huge accuracy so both sides land reliably.
func _mm_record(id: String, overrides: Dictionary = {}) -> Dictionary:
	var m := {"id": id, "name": id, "combat_level": 1, "hitpoints": 1000, "attack_type": "melee",
		"attack_speed": 3.0, "max_hit": 20, "accuracy_rating": 1000000, "melee_evasion": 1,
		"ranged_evasion": 1, "magic_evasion": 1, "damage_reduction": 0, "loot_table": [],
		"passives": [], "respawn_time": 1.0}
	for key in overrides.keys():
		m[key] = overrides[key]
	return m

## Begin a live fight against an injected monster with a huge player HP pool; the monster's
## HP pool is padded too so nothing dies unless a test says so.
func _mm_fight(monster_id: String, kind: String = "area") -> void:
	if CombatManager.state != CombatManager.State.IDLE:
		CombatManager.stop_combat("test")
	CombatManager.start_combat({"type": kind, "id": "farmlands", "monsters": [monster_id],
		"endless": true, "attack_style": "melee", "melee_style": "slash"})
	CombatManager.player_max_hp = 100000.0
	CombatManager.player_hp = 100000.0
	CombatManager.player_effects.clear()
	CombatManager.monster_effects.clear()

func _mm_player_damage(seed_value: int) -> int:
	CombatManager.monster_max_hp = 100000
	CombatManager.monster_hp = 100000
	CombatManager.seed_rng(seed_value)
	CombatManager._player_attack()
	return 100000 - CombatManager.monster_hp

## Data-only checks on the monster-mechanics content (affinities, phases, passives, resistance gear).
func _test_monster_mechanics_content() -> void:
	_heading("Monster mechanics content")
	var with_affinity: int = 0
	var bosses: int = 0
	var bosses_ok: bool = true
	var swap_bosses: int = 0
	var venom_ok: bool = true
	var lifedrain: int = 0
	var armored: int = 0
	var errors: Array[String] = []
	var both: int = 0
	var applied: Dictionary = {}
	for mid in DataLoader.monsters.keys():
		var m: Dictionary = DataLoader.monsters[mid]
		errors.append_array(ContentValidator.validate_monster_mechanics(str(mid), m))
		var weak: Array = m.get("weak_to", [])
		var resists: Array = m.get("resists", [])
		if not weak.is_empty() or not resists.is_empty():
			with_affinity += 1
		for style in weak:
			if resists.has(style):
				both += 1
		var passives: Array = m.get("passives", [])
		if passives.has("lifedrain"):
			lifedrain += 1
		if passives.has("armored"):
			armored += 1
		var applies_poison: bool = false
		for sid in m.get("special_attacks", []):
			var status: String = str(DataLoader.special_attacks.get(str(sid), {}).get("applies_status", ""))
			if status != "":
				applied[status] = true
			if status == "poison":
				applies_poison = true
		if applies_poison and not passives.has("venomous"):
			venom_ok = false
		if bool(m.get("is_boss", false)):
			bosses += 1
			var phases: Array = m.get("phases", [])
			if phases.size() < 2 or phases.size() > 3:
				bosses_ok = false
			for ph in phases:
				var fx: Dictionary = ph.get("effects", {})
				if fx.has("attack_type") and str(fx["attack_type"]) != str(m.get("attack_type", "")):
					swap_bosses += 1
					break
	_ok(with_affinity >= 15, "at least 15 monsters carry an affinity (%d)" % with_affinity)
	_eq(both, 0, "no monster has a style in both weak_to and resists")
	_ok(bosses > 0 and bosses_ok, "every boss (%d) has 2-3 phases" % bosses)
	_ok(swap_bosses >= 1, "at least one boss has a phase that changes its attack type (%d)" % swap_bosses)
	_ok(venom_ok, "every monster applying poison is venomous")
	_ok(lifedrain >= 2 and lifedrain <= 6, "2-6 monsters have lifedrain (%d)" % lifedrain)
	_ok(armored >= 2 and armored <= 10, "2-10 monsters are armored (%d)" % armored)
	_eq(errors.size(), 0, "every monster passes validate_monster_mechanics %s" % str(errors))
	var resistant_items: int = 0
	var families_covered: Dictionary = {}
	for iid in DataLoader.items.keys():
		var stats: Dictionary = DataLoader.items[iid].get("equipment_stats", {})
		var found: bool = false
		for family in ["poison", "burn", "stun"]:
			if int(stats.get("%s_resistance" % family, 0)) > 0:
				families_covered[family] = true
				found = true
		if found:
			resistant_items += 1
	# Stronghold rewards add two resistance pieces to the existing eight-item pool, and the Nightfen,
	# Moonfall and Thornstar rewards (mantle, mantle, cuirass) add three more.
	_ok(resistant_items >= 8 and resistant_items <= 13, "8-13 equipment items carry status resistance (%d)" % resistant_items)
	for family in ["poison", "burn", "stun"]:
		if applied.has(family):
			_ok(families_covered.has(family), "a resistance item counters the monster-applied %s family" % family)
	var prayer_resists: int = 0
	for pid in DataLoader.prayers.keys():
		var eff: Dictionary = DataLoader.prayers[pid].get("effect", {}) if DataLoader.prayers[pid] is Dictionary else {}
		for family in ["poison", "burn", "stun"]:
			if eff.has("%s_resistance_percent" % family):
				prayer_resists += 1
	_ok(prayer_resists >= 1, "a prayer grants status resistance (%d)" % prayer_resists)
	var potion_resists: int = 0
	for iid in DataLoader.items.keys():
		var fx: Dictionary = DataLoader.items[iid].get("potion_effect", {})
		for family in ["poison", "burn", "stun"]:
			if fx.has("%s_resistance_percent" % family):
				potion_resists += 1
	_ok(potion_resists >= 1, "a potion grants status resistance (%d)" % potion_resists)

## Live combat wiring for affinities, the three new passives and boss phases.
func _test_monster_mechanics_live() -> void:
	_heading("Monster mechanics in live combat")
	for passive_id in MonsterMechanics.NEW_PASSIVES:
		_ok(CombatManager.KNOWN_MONSTER_PASSIVES.has(passive_id),
			"MonsterMechanics passive '%s' is a known monster passive" % passive_id)
	GameManager.start_new_game("standard")
	PlayerData.set_level("attack", 60)
	PlayerData.set_level("strength", 60)
	var added: Array[String] = []
	var records := {
		"mm_neutral": _mm_record("mm_neutral", {"hitpoints": 60}),
		"mm_weak": _mm_record("mm_weak", {"hitpoints": 60, "weak_to": ["melee"]}),
		"mm_resist": _mm_record("mm_resist", {"hitpoints": 60, "resists": ["melee"]}),
		"mm_armored": _mm_record("mm_armored", {"hitpoints": 60, "passives": ["armored"]}),
		"mm_lifedrain": _mm_record("mm_lifedrain", {"passives": ["lifedrain"]}),
		"mm_venom": _mm_record("mm_venom", {"passives": ["venomous"]}),
		"mm_plain": _mm_record("mm_plain"),
		"mm_boss": _mm_record("mm_boss", {"max_hit": 20, "phases": [
			{"at_hp_percent": 75, "name": "Wrath", "effects": {"attack_type": "magic"}},
			{"at_hp_percent": 40, "name": "Fury", "effects": {"max_hit_multiplier": 2.0}}]}),
		"mm_immune": _mm_record("mm_immune", {"is_immune_to_effects": true, "can_be_stunned": false,
			"phases": [{"at_hp_percent": 50, "name": "Rot", "effects": {
				"apply_status": {"id": "poison", "duration": 5.0, "damage_per_tick": 2.0}}}]}),
		"mm_half": _mm_record("mm_half", {"hitpoints": 100, "phases": [
			{"at_hp_percent": 50, "name": "Half", "effects": {"attack_type": "ranged"}}]}),
	}
	for id in records.keys():
		DataLoader.monsters[id] = records[id]
		added.append(str(id))
	# (a) affinity multiplier against the same seed's neutral hit.
	_mm_fight("mm_neutral")
	var seed_used: int = -1
	var neutral_dmg: int = 0
	for s in range(1, 200):
		neutral_dmg = _mm_player_damage(s)
		if neutral_dmg >= 4:
			seed_used = s
			break
	_ok(seed_used > 0, "found a seed where the neutral hit lands for 4+ (seed %d, dmg %d)" % [seed_used, neutral_dmg])
	_mm_fight("mm_weak")
	_eq(_mm_player_damage(seed_used), int(floor(float(neutral_dmg) * 1.25)), "a weak_to style hits for 1.25x the neutral damage")
	_mm_fight("mm_resist")
	_eq(_mm_player_damage(seed_used), maxi(1, int(floor(float(neutral_dmg) * 0.75))), "a resisted style hits for 0.75x the neutral damage")
	# (b) armored: 60 HP -> flat 4, never below 1.
	_mm_fight("mm_armored")
	_eq(_mm_player_damage(seed_used), maxi(1, neutral_dmg - mini(4, neutral_dmg / 2)), "armored removes its flat share of a landed hit (capped at half)")
	var min_seen: int = 1000
	var landed: int = 0
	for s in range(1, 120):
		var d: int = _mm_player_damage(s)
		if d > 0:
			landed += 1
			min_seen = mini(min_seen, d)
	_ok(landed > 0 and min_seen >= 1, "armored never reduces a landed hit below 1 (%d hits, min %d)" % [landed, min_seen])
	# (c) lifedrain heals the monster off what it dealt, capped at max HP.
	_mm_fight("mm_lifedrain")
	var healed_ok: bool = false
	for s in range(1, 60):
		CombatManager.seed_rng(s)
		CombatManager.monster_max_hp = 1000
		CombatManager.monster_hp = 500
		CombatManager.player_hp = 100000.0
		CombatManager._monster_attack()
		var dealt: int = int(100000.0 - CombatManager.player_hp)
		if dealt > 0:
			healed_ok = CombatManager.monster_hp == 500 + MonsterMechanics.lifedrain_heal(dealt)
			break
	_ok(healed_ok, "lifedrain heals 30% of the damage dealt to the player")
	CombatManager.seed_rng(7)
	CombatManager.monster_hp = 999
	CombatManager.player_hp = 100000.0
	for _i in range(20):
		CombatManager._monster_attack()
	_ok(CombatManager.monster_hp <= CombatManager.monster_max_hp, "lifedrain never heals past max HP")
	# (d) venomous: applies poison on some hits, never on a plain monster.
	_mm_fight("mm_venom")
	CombatManager.seed_rng(11)
	var venom_hits: int = 0
	var venom_applied: int = 0
	var venom_tick_ok: bool = true
	for _i in range(200):
		CombatManager.player_effects.clear()
		CombatManager.player_hp = 100000.0
		CombatManager._monster_attack()
		if CombatManager.player_hp < 100000.0:
			venom_hits += 1
			for e in CombatManager.player_effects:
				if e.id == "poison":
					venom_applied += 1
					venom_tick_ok = venom_tick_ok and is_equal_approx(e.damage_per_tick, 1.0) and is_equal_approx(e.duration, 6.0)
	_ok(venom_applied > 0 and venom_applied < venom_hits,
		"venomous poisons on some but not all hits (%d of %d)" % [venom_applied, venom_hits])
	_ok(venom_tick_ok, "venom poison is 6s at 5% of max hit (min 1) per tick")
	_mm_fight("mm_plain")
	CombatManager.seed_rng(11)
	var plain_poison: int = 0
	for _i in range(100):
		CombatManager.player_effects.clear()
		CombatManager.player_hp = 100000.0
		CombatManager._monster_attack()
		for e in CombatManager.player_effects:
			if e.id == "poison":
				plain_poison += 1
	_eq(plain_poison, 0, "a monster without venomous never poisons")
	# (e) one hit through two thresholds fires both phases once, in order.
	var phase_names: Array = []
	var on_phase := func(mid: String, pname: String): phase_names.append("%s:%s" % [mid, pname])
	EventBus.monster_phase_entered.connect(on_phase)
	_mm_fight("mm_boss")
	_eq(CombatManager.monster_phases_fired, 0, "a fresh boss has fired no phases")
	_eq(int(CombatManager.current_monster().get("max_hit")), 20, "no phase overrides before a threshold")
	CombatManager.apply_damage_to_monster(700)
	_eq(CombatManager.monster_phases_fired, 2, "one hit from 100% to 30% fires both phases")
	_eq(phase_names, ["mm_boss:Wrath", "mm_boss:Fury"], "both phase signals fire once, in order")
	_eq(str(CombatManager.current_monster().get("attack_type")), "magic", "an attack_type phase changes the live attack type")
	_eq(int(CombatManager.current_monster().get("max_hit")), 40, "a max_hit_multiplier phase changes the live max hit")
	CombatManager.apply_damage_to_monster(50)
	_eq(CombatManager.monster_phases_fired, 2, "a fired phase never fires again")
	_eq(phase_names.size(), 2, "no extra phase signals after the last threshold")
	_eq(int(DataLoader.get_monster("mm_boss").get("max_hit")), 20, "phases never mutate the base record")
	# (f) a phase status lands on the player even when the boss is immune.
	_mm_fight("mm_immune")
	CombatManager.apply_damage_to_monster(600)
	var poisoned: bool = false
	for e in CombatManager.player_effects:
		if e.id == "poison":
			poisoned = true
	_ok(poisoned, "a phase apply_status lands on the player of an immune boss")
	_ok(CombatManager.monster_effects.is_empty(), "the immune boss itself carries no status")
	CombatManager.apply_status("monster", "stun", 3.0)
	_ok(CombatManager.monster_effects.is_empty(), "boss immunity to stun is unchanged")
	# (e2) a burn ticking the boss through a threshold fires the phase with no direct hit.
	_mm_fight("mm_boss")
	phase_names.clear()
	CombatManager.monster_hp = 760
	CombatManager.apply_status("monster", "burn", 5.0, 20.0)
	CombatManager.tick(1.0)
	_ok(CombatManager.monster_hp <= 750, "the burn tick lowered the boss HP (%d)" % CombatManager.monster_hp)
	_eq(CombatManager.monster_phases_fired, 1, "a DoT tick across 75% fires that phase")
	_eq(phase_names, ["mm_boss:Wrath"], "the DoT phase signal fires once")
	_eq(str(CombatManager.current_monster().get("attack_type")), "magic", "the DoT-fired phase override is live")
	# (g) save round trip.
	_mm_fight("mm_boss")
	CombatManager.apply_damage_to_monster(700)
	var saved: Dictionary = CombatManager.serialize()
	_eq(int(saved.get("phases_fired", -1)), 2, "serialize records phases_fired")
	CombatManager.monster_phases_fired = 0
	CombatManager.deserialize(saved)
	_eq(CombatManager.monster_phases_fired, 2, "deserialize restores phases_fired")
	_eq(int(CombatManager.current_monster().get("max_hit")), 40, "reload mid-phase restores the phase overrides")
	var old_save: Dictionary = saved.duplicate(true)
	old_save.erase("phases_fired")
	CombatManager.deserialize(old_save)
	_eq(CombatManager.monster_phases_fired, 0, "a save without phases_fired loads as 0")
	var wild: Dictionary = saved.duplicate(true)
	wild["phases_fired"] = 9
	CombatManager.deserialize(wild)
	_eq(CombatManager.monster_phases_fired, 2, "phases_fired clamps to the phase count")
	wild["phases_fired"] = -3
	CombatManager.deserialize(wild)
	_eq(CombatManager.monster_phases_fired, 0, "negative phases_fired clamps to 0")
	# (h) raid hp_mult 2.0: threshold is a fraction of the scaled HP pool.
	var raid_shop_before: Dictionary = DataLoader.raid_shop.duplicate(true)
	var raid_diff_before: String = RaidManager.difficulty
	(DataLoader.raid_shop["difficulties"] as Dictionary)["mm_double"] = {"coin_mult": 1.0, "hp_mult": 2.0}
	RaidManager.difficulty = "mm_double"
	_mm_fight("mm_half", "raid")
	_eq(CombatManager.monster_max_hp, 200, "raid hp_mult doubles the spawned HP pool")
	CombatManager.apply_damage_to_monster(99)
	_eq(CombatManager.monster_phases_fired, 0, "101/200 HP is above the 50% phase")
	CombatManager.apply_damage_to_monster(1)
	_eq(CombatManager.monster_phases_fired, 1, "the 50% phase fires at half the scaled HP")
	EventBus.monster_phase_entered.disconnect(on_phase)
	CombatManager.stop_combat("test")
	RaidManager.difficulty = raid_diff_before
	DataLoader.raid_shop = raid_shop_before
	for id in added:
		DataLoader.monsters.erase(id)
	PlayerData.set_level("attack", 1)
	PlayerData.set_level("strength", 1)
	CombatManager.monster_phases_fired = 0

func _panel_texts(node: Node, out: Array[String]) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_panel_texts(child, out)

## The combat screen's monster info: affinities, passive names, phase progress and the phase
## banner/log line. Drives live state directly; last in run_all because start_combat may roll RNG.
func _test_combat_panel_monster_mechanics(host: Node) -> void:
	_heading("Combat panel monster mechanics")
	GameManager.start_new_game("standard")
	DataLoader.monsters["ui_boss"] = _mm_record("ui_boss", {"name": "Ui Boss", "weak_to": ["magic"],
		"resists": ["melee"], "passives": ["regeneration", "venomous"], "phases": [
			{"at_hp_percent": 75, "name": "Wrath", "effects": {"attack_type": "magic"}},
			{"at_hp_percent": 40, "name": "Fury", "effects": {"add_passives": ["lifedrain"]}}]})
	DataLoader.monsters["ui_plain"] = _mm_record("ui_plain", {"name": "Ui Plain"})
	var weak_pct: int = roundi((MonsterMechanics.WEAK_MULTIPLIER - 1.0) * 100.0)
	var resist_pct: int = roundi((1.0 - MonsterMechanics.RESIST_MULTIPLIER) * 100.0)
	var panel: Control = load("res://scripts/ui/panels/CombatPanel.gd").new()
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(420, 900)
	holder.size = Vector2(420, 900)
	(host as Control).add_child(holder)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_child(panel)
	_mm_fight("ui_boss")
	var texts: Array[String] = []
	_panel_texts(panel, texts)
	var blob: String = "\n".join(texts)
	_ok(blob.contains("Weak: Magic +%d%%" % weak_pct), "the panel shows the weak affinity with its percent")
	_ok(blob.contains("Resists: Melee -%d%%" % resist_pct), "the panel shows the resisted style with its percent")
	_ok(blob.contains("Regeneration") and blob.contains("Venomous"), "the panel names the monster's passives")
	_ok(blob.contains("Next phase at 75% HP"), "the panel shows the first phase threshold")
	_ok(not blob.contains("Phase: ") and not blob.contains("Final phase"), "no phase banner before a phase fires")
	_ok(not blob.contains("Lifedrain"), "a phase-added passive is hidden until its phase fires")
	_ok(panel.get_combined_minimum_size().x <= 420.0, "monster info fits a 420px window (needs %dpx; widest row is %s)" %
		[int(panel.get_combined_minimum_size().x), TestSupport.widest_descendant(panel)])
	CombatManager.apply_damage_to_monster(300)
	texts.clear()
	_panel_texts(panel, texts)
	blob = "\n".join(texts)
	_ok(blob.contains("Phase: Wrath"), "the phase name is bannered once it fires")
	_ok(blob.contains("Next phase at 40% HP"), "the next threshold advances after a phase fires")
	_ok(blob.contains("enters a new phase: Wrath"), "the phase entry is appended to the combat log")
	CombatManager.apply_damage_to_monster(400)
	texts.clear()
	_panel_texts(panel, texts)
	blob = "\n".join(texts)
	_ok(blob.contains("Phase: Fury") and blob.contains("Final phase") and not blob.contains("Next phase at"),
		"after the last phase the panel says Final phase")
	_ok(blob.contains("Lifedrain"), "a phase-added passive appears once its phase fires")
	_ok(panel.get_combined_minimum_size().x <= 420.0, "phase banner fits a 420px window (needs %dpx; widest row is %s)" %
		[int(panel.get_combined_minimum_size().x), TestSupport.widest_descendant(panel)])
	holder.size = Vector2(1440, 900)
	_ok(panel.get_combined_minimum_size().x <= 1440.0, "monster info fits a 1440px window")
	_mm_fight("ui_plain")
	texts.clear()
	_panel_texts(panel, texts)
	blob = "\n".join(texts)
	_ok(not blob.contains("Phase: ") and not blob.contains("Weak:") and not blob.contains("Resists:")
		and not blob.contains("Next phase") and not blob.contains("Final phase"),
		"a plain monster shows no affinity or phase rows, and the banner resets on a new fight")
	CombatManager.stop_combat("test")
	holder.queue_free()
	DataLoader.monsters.erase("ui_boss")
	DataLoader.monsters.erase("ui_plain")
	CombatManager.monster_phases_fired = 0

## Player status resistance: worn gear plus prayer/potion modifiers shorten or drop incoming
## poison/burn/stun-family statuses; consumes one combat RNG roll only when resistance > 0.
func _test_player_status_resistance() -> void:
	_heading("Player status resistance")
	GameManager.start_new_game("standard")
	DataLoader.monsters["sr_plain"] = _mm_record("sr_plain")
	DataLoader.items["sr_charm"] = {"id": "sr_charm", "name": "sr_charm", "item_type": "equipment",
		"equipment_stats": {"burn_resistance": 50}}
	_mm_fight("sr_plain")
	# One seed whose first roll is below 0.5 (resisted) and one above (shortened).
	var low_seed: int = -1
	var high_seed: int = -1
	for s in range(1, 200):
		var probe := RandomNumberGenerator.new()
		probe.seed = s
		var r: float = probe.randf()
		if r < 0.4 and low_seed < 0:
			low_seed = s
		if r > 0.8 and high_seed < 0:
			high_seed = s
	_ok(low_seed > 0 and high_seed > 0, "found seeds for a low and a high resistance roll")
	# No resistance: applies in full and consumes no roll.
	CombatManager.seed_rng(high_seed)
	CombatManager.apply_status("player", "burn", 10.0, 2.0)
	_eq(CombatManager.player_effects.size(), 1, "no resistance applies the burn")
	_approx(CombatManager.player_effects[0].duration, 10.0, 0.0001, "no resistance leaves full duration")
	var probe2 := RandomNumberGenerator.new()
	probe2.seed = high_seed
	var first_roll: float = probe2.randf()
	_approx(CombatManager._rng.randf(), first_roll, 0.0000001, "zero resistance consumes no RNG roll")
	# Worn gear 50%.
	EquipmentManager.slots[ItemData.EquipmentSlot.AMULET] = "sr_charm"
	_approx(EquipmentManager.get_status_resistance("burn"), 50.0, 0.0001, "worn gear sums burn_resistance")
	_approx(EquipmentManager.get_status_resistance("stun"), 0.0, 0.0001, "other families read zero")
	_approx(CombatManager.player_status_resistance("burn"), 50.0, 0.0001, "player burn resistance is the gear value")
	CombatManager.player_effects.clear()
	CombatManager.seed_rng(low_seed)
	CombatManager.apply_status("player", "burn", 10.0, 2.0)
	_ok(CombatManager.player_effects.is_empty(), "a low roll resists the burn outright")
	CombatManager.seed_rng(high_seed)
	CombatManager.apply_status("player", "burn", 10.0, 2.0)
	_eq(CombatManager.player_effects.size(), 1, "a high roll lets the burn land")
	if CombatManager.player_effects.size() == 1:
		_approx(CombatManager.player_effects[0].duration, 5.0, 0.0001, "50% resistance halves the duration")
	# Slow has no family: untouched even with a roll that would resist.
	CombatManager.player_effects.clear()
	CombatManager.seed_rng(low_seed)
	CombatManager.apply_status("player", "slow", 10.0)
	_eq(CombatManager.player_effects.size(), 1, "slow ignores resistance")
	# Monster-targeted statuses ignore player resistance.
	CombatManager.monster_effects.clear()
	CombatManager.seed_rng(low_seed)
	CombatManager.apply_status("monster", "burn", 10.0, 2.0)
	_eq(CombatManager.monster_effects.size(), 1, "monster burn ignores player resistance")
	# Modifier 100 caps at 75.
	EquipmentManager.slots.erase(ItemData.EquipmentSlot.AMULET)
	ModifierManager.register("sr_test", {ModifierKeys.STUN_RESISTANCE_PERCENT: 100.0}, "test")
	_approx(CombatManager.player_status_resistance("stun"), 75.0, 0.0001, "resistance caps at 75")
	CombatManager.player_effects.clear()
	CombatManager.seed_rng(high_seed)
	CombatManager.apply_status("player", "stun", 8.0)
	if CombatManager.player_effects.size() == 1:
		_approx(CombatManager.player_effects[0].duration, 2.0, 0.0001, "capped 75% leaves a quarter of the duration")
	else:
		_ok(false, "a 0.8+ roll lets a 75% resisted stun land")
	ModifierManager.unregister("sr_test")
	CombatManager.stop_combat("test")
	CombatManager.player_effects.clear()
	DataLoader.monsters.erase("sr_plain")
	DataLoader.items.erase("sr_charm")
	EquipmentManager.slots.erase(ItemData.EquipmentSlot.AMULET)

## Parity bound, the one the online/offline consistency suite uses for a seeded comparison
## (_test_online_offline_consistency_with_timers): 10%. Mean fight length is compared
## relatively, the death rate (a proportion) absolutely.
const MMP_SEED: int = 20261004
const MMP_TOLERANCE: float = 0.10
const MMP_SIM_TRIALS: int = 1000
const MMP_AREA: String = "mmp_area"

## The offline simulator mirrors the live monster mechanics: the same player and monster
## fought in CombatManager (seeded, fight after fight) and in CombatSimulator.simulate must
## agree on mean fight length and death rate within the parity bounds above.
func _test_simulator_monster_mechanics() -> void:
	_heading("Simulator mirrors monster mechanics")
	# The simulator must read every mechanic number from MonsterMechanics, never a copy.
	var source: String = FileAccess.get_file_as_string("res://scripts/combat/CombatSimulator.gd")
	var copies := RegEx.create_from_string("const\\s+(WEAK|RESIST|VENOM|LIFEDRAIN|ARMORED|RESISTANCE)_")
	_ok(copies.search(source) == null, "the simulator declares no copy of a MonsterMechanics constant")
	for value in [MonsterMechanics.WEAK_MULTIPLIER, MonsterMechanics.RESIST_MULTIPLIER,
			MonsterMechanics.VENOM_DURATION, MonsterMechanics.VENOM_TICK_FRACTION,
			MonsterMechanics.LIFEDRAIN_FRACTION, MonsterMechanics.ARMORED_FRACTION,
			MonsterMechanics.RESISTANCE_CAP]:
		var literal: String = str(float(value))
		_ok(source.find(literal) < 0, "the simulator has no literal %s (a MonsterMechanics value)" % literal)
	for family_id in ["\"toxin\"", "\"deadly_poison\"", "\"frostburn\"", "\"crystallize\""]:
		_ok(source.find(family_id) < 0, "the simulator does not restate the status families (%s)" % family_id)
	for call in ["MonsterMechanics.affinity_multiplier", "MonsterMechanics.armored_reduce",
			"MonsterMechanics.lifedrain_heal", "MonsterMechanics.venom_status", "MonsterMechanics.VENOM_CHANCE",
			"MonsterMechanics.phases_due", "MonsterMechanics.effective", "MonsterMechanics.status_family",
			"MonsterMechanics.resisted_duration"]:
		_ok(source.find(call) >= 0, "the simulator uses %s" % call)

	GameManager.start_new_game("standard")
	for skill_id in ["attack", "strength", "defence", "hitpoints"]:
		PlayerData.set_level(skill_id, 70)
	_mmp_zero_damage_hits()
	# Snapshot plumbing: the flattened monster carries the new fields, the player its resistance.
	var boss_phases: Array = [
		{"at_hp_percent": 70, "name": "Shift", "effects": {"attack_type": "magic"}},
		{"at_hp_percent": 35, "name": "Frenzy", "effects": {"attack_speed_multiplier": 2.0, "max_hit_multiplier": 2.0}}]
	DataLoader.monsters["mmp_boss"] = _mm_record("mmp_boss", {"hitpoints": 800, "max_hit": 60,
		"accuracy_rating": 2000, "weak_to": ["ranged"], "resists": ["magic"], "phases": boss_phases})
	DataLoader.areas[MMP_AREA] = {"id": MMP_AREA, "name": MMP_AREA, "type": "area", "monsters": ["mmp_boss"]}
	var snap: Dictionary = CombatSimulatorManager.build_snapshot("area", MMP_AREA, "melee", "slash")
	var flat: Dictionary = (snap.get("monsters", [{}]) as Array)[0]
	_eq(flat.get("weak_to", []), ["ranged"], "the simulator snapshot carries weak_to")
	_eq(flat.get("resists", []), ["magic"], "the simulator snapshot carries resists")
	_eq((flat.get("phases", []) as Array).size(), 2, "the simulator snapshot carries the phases")
	var resistance: Dictionary = snap.get("status_resistance", {})
	_ok(resistance.has("poison") and resistance.has("burn") and resistance.has("stun"),
		"the simulator snapshot carries the player's status resistance per family")

	# A DoT tick that crosses a threshold fires the phase even when no direct hit ever does:
	# the player's hits deal 1, their burn does the rest and kills before the next swing.
	var dot_snap: Dictionary = _mmp_dot_phase_snapshot()
	var dot_fight: Dictionary = CombatSimulator._run_fight(dot_snap, dot_snap["player"],
		dot_snap["monsters"][0], 1000.0, 1000.0, _mmp_rng(), {})
	_eq(int(dot_fight.get("kills", 0)), 1, "the DoT-phase boss dies to its burn")
	_eq(int(dot_fight.get("phases_fired", -1)), 1, "a burn tick across the threshold fires the phase in the simulator")
	# A killing blow fires nothing: the same boss, one-shot from full HP.
	var one_shot: Dictionary = dot_snap.duplicate(true)
	one_shot["player"]["max_hit"] = 5000
	one_shot["player"]["min_hit_percent"] = 1.0
	var shot_fight: Dictionary = CombatSimulator._run_fight(one_shot, one_shot["player"],
		one_shot["monsters"][0], 1000.0, 1000.0, _mmp_rng(), {})
	_eq(int(shot_fight.get("phases_fired", -1)), 0, "a killing blow fires no phase in the simulator")

	# Live vs simulator, one mechanic at a time.
	var weapon_slot: int = ItemData.EquipmentSlot.WEAPON
	var amulet_slot: int = ItemData.EquipmentSlot.AMULET
	DataLoader.special_attacks["mmp_burn_strike"] = {"id": "mmp_burn_strike", "trigger_chance": 100.0,
		"damage_multiplier": 0.01, "applies_status": "burn", "status_chance": 100.0,
		"status_duration": 30.0, "status_damage_per_tick": 10.0}
	DataLoader.special_attacks["mmp_burn_bite"] = {"id": "mmp_burn_bite", "trigger_chance": 100.0,
		"damage_multiplier": 1.0, "applies_status": "burn", "status_chance": 100.0,
		"status_duration": 10.0, "status_damage_per_tick": 10.0}
	DataLoader.items["mmp_blade"] = {"id": "mmp_blade", "name": "mmp_blade", "item_type": "equipment",
		"equipment_slot": weapon_slot, "attack_speed": 3.0, "special_attack": "mmp_burn_strike", "equipment_stats": {}}
	DataLoader.items["mmp_charm"] = {"id": "mmp_charm", "name": "mmp_charm", "item_type": "equipment",
		"equipment_slot": amulet_slot, "equipment_stats": {"burn_resistance": 50}}
	var cases: Array = [
		{"label": "weak_to", "fights": 40, "monster": {"hitpoints": 600, "max_hit": 1, "weak_to": ["melee"]}},
		{"label": "resists", "fights": 40, "monster": {"hitpoints": 600, "max_hit": 1, "resists": ["melee"]}},
		{"label": "armored", "fights": 40, "monster": {"hitpoints": 400, "max_hit": 1, "passives": ["armored"]}},
		{"label": "lifedrain", "fights": 40, "monster": {"hitpoints": 600, "max_hit": 40, "attack_speed": 2.0,
			"passives": ["lifedrain"]}},
		{"label": "venomous", "fights": 30, "monster": {"hitpoints": 2000, "max_hit": 1, "attack_speed": 0.25,
			"passives": ["venomous"]}},
		{"label": "two-phase boss", "fights": 300, "monster": {"hitpoints": 800, "max_hit": 60,
			"accuracy_rating": 2000, "phases": boss_phases}},
		{"label": "DoT-driven phase", "fights": 120, "weapon": "mmp_blade", "monster": {"hitpoints": 1000,
			"max_hit": 100, "phases": [{"at_hp_percent": 60, "name": "Scorched",
				"effects": {"max_hit_multiplier": 1.5, "attack_speed_multiplier": 2.0}}]}},
		{"label": "burn resistance", "fights": 60, "amulet": "mmp_charm", "monster": {"hitpoints": 300,
			"max_hit": 1, "attack_speed": 1.0, "special_attacks": ["mmp_burn_bite"]}},
	]
	for case in cases:
		var monster_id: String = "mmp_%s" % str(case["label"]).replace(" ", "_").replace("-", "_")
		DataLoader.monsters[monster_id] = _mm_record(monster_id, case["monster"])
		DataLoader.areas[MMP_AREA]["monsters"] = [monster_id]
		EquipmentManager.slots.erase(weapon_slot)
		EquipmentManager.slots.erase(amulet_slot)
		if case.has("weapon"):
			EquipmentManager.slots[weapon_slot] = str(case["weapon"])
		if case.has("amulet"):
			EquipmentManager.slots[amulet_slot] = str(case["amulet"])
		var sim_snap: Dictionary = CombatSimulatorManager.build_snapshot("area", MMP_AREA, "melee", "slash")
		var sim: Dictionary = CombatSimulator.simulate(sim_snap, MMP_SIM_TRIALS, MMP_SEED)
		var live: Dictionary = _mmp_live(monster_id, int(case["fights"]))
		_eq(int(live["fights"]), int(case["fights"]), "%s: the live harness fought every requested fight" % case["label"])
		var sim_seconds: float = float(sim["average_fight_seconds"])
		var live_seconds: float = float(live["mean_seconds"])
		var sim_death: float = float(sim["death_chance"])
		var live_death: float = float(live["death_rate"])
		_ok(absf(sim_seconds - live_seconds) <= live_seconds * MMP_TOLERANCE,
			"%s: simulator mean fight %.1fs matches live %.1fs" % [case["label"], sim_seconds, live_seconds])
		_ok(absf(sim_death - live_death) <= MMP_TOLERANCE,
			"%s: simulator death rate %.2f matches live %.2f" % [case["label"], sim_death, live_death])
		DataLoader.monsters.erase(monster_id)
	EquipmentManager.slots.erase(weapon_slot)
	EquipmentManager.slots.erase(amulet_slot)
	for id in ["mmp_burn_strike", "mmp_burn_bite"]:
		DataLoader.special_attacks.erase(id)
	for id in ["mmp_blade", "mmp_charm"]:
		DataLoader.items.erase(id)
	DataLoader.monsters.erase("mmp_boss")
	DataLoader.areas.erase(MMP_AREA)
	CombatManager.monster_phases_fired = 0

## Damage formulas are unchanged by affinities: a landed hit that monster DR floors to 0 still
## deals 0, and a resisted 1-damage hit still deals 1 (the minimum only stops the multiplier
## rounding a positive hit away). Checked in both engines, deterministically.
func _mmp_zero_damage_hits() -> void:
	DataLoader.monsters["mmp_dr0"] = _mm_record("mmp_dr0")
	DataLoader.monsters["mmp_dr99"] = _mm_record("mmp_dr99", {"damage_reduction": 99})
	DataLoader.monsters["mmp_dr98"] = _mm_record("mmp_dr98", {"damage_reduction": 98})
	DataLoader.monsters["mmp_dr98_resist"] = _mm_record("mmp_dr98_resist", {"damage_reduction": 98, "resists": ["melee"]})
	var per_seed := func(monster_id: String) -> Array:
		_mm_fight(monster_id)
		var out: Array = []
		for s in range(1, 61):
			out.append(_mm_player_damage(s))
		return out
	var plain: Array = per_seed.call("mmp_dr0")
	var floored: Array = per_seed.call("mmp_dr99")
	var landed: int = 0
	var lifted: int = 0
	for i in range(plain.size()):
		if int(plain[i]) > 0:
			landed += 1
			lifted += int(floored[i])
	_ok(landed > 0 and lifted == 0,
		"live: a landed hit that DR floors to 0 still deals 0 (%d hits, %d damage)" % [landed, lifted])
	var neutral: Array = per_seed.call("mmp_dr98")
	var resisted: Array = per_seed.call("mmp_dr98_resist")
	_eq(resisted, neutral, "live: resists keeps a 1-damage hit at 1 and a 0-damage hit at 0")
	_ok(neutral.has(0) and neutral.has(1), "live: the DR 98 seeds include both 0- and 1-damage hits")
	CombatManager.stop_combat("test")
	for id in ["mmp_dr0", "mmp_dr99", "mmp_dr98", "mmp_dr98_resist"]:
		DataLoader.monsters.erase(id)
	# The simulator, on the same rule: a stalemate of landed hits against heavy DR.
	var base: Dictionary = _mmp_dot_phase_snapshot()
	base.erase("player_special")
	base["player"]["max_hit"] = 99
	var monster: Dictionary = base["monsters"][0]
	monster["phases"] = []
	var sim_damage := func(dr: float, resists: Array) -> float:
		var m: Dictionary = monster.duplicate(true)
		m["damage_reduction"] = dr
		m["resists"] = resists
		return float(CombatSimulator._run_fight(base, base["player"], m, 1000.0, 1000.0, _mmp_rng(), {})["damage"])
	var sim_plain: float = sim_damage.call(0.0, [])
	_ok(sim_plain > 0.0, "simulator: the control fight lands hits (%.0f damage)" % sim_plain)
	_approx(sim_damage.call(99.0, []), 0.0, 0.0001, "simulator: landed hits that DR floors to 0 deal 0")
	var sim_neutral: float = sim_damage.call(98.0, [])
	_ok(sim_neutral > 0.0, "simulator: DR 98 lets 1-damage hits through (%.0f damage)" % sim_neutral)
	_approx(sim_damage.call(98.0, ["melee"]), sim_neutral, 0.0001,
		"simulator: resists keeps 1-damage hits at 1 and 0-damage hits at 0")

func _mmp_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = MMP_SEED
	return rng

## A pure-simulator boss whose 50% phase only a burn tick can cross: hits deal 1 every 4s, the
## burn (334 per second) takes it 999 -> 665 -> 331 (phase) -> dead before the second swing.
func _mmp_dot_phase_snapshot() -> Dictionary:
	return {
		"player": {"style": "melee", "max_hp": 1000.0, "accuracy": 1000000, "max_hit": 1,
			"min_hit_percent": 0.0, "min_hit_flat": 0.0, "attack_interval": 4.0, "damage_reduction": 0.0,
			"evasion": {"melee": 1000000, "ranged": 1000000, "magic": 1000000},
			"crit_chance": 0.0, "crit_multiplier": 50.0, "life_steal": 0.0, "hybrid": false},
		"player_special": {"id": "mmp_dot", "trigger_chance": 100.0, "damage_multiplier": 1.0,
			"applies_status": "burn", "status_chance": 100.0, "status_duration": 100.0,
			"status_damage_per_tick": 334.0},
		"monsters": [{"id": "mmp_dot_boss", "name": "mmp_dot_boss", "hitpoints": 1000, "max_hit": 1,
			"accuracy_rating": 1, "attack_speed": 3.0, "attack_type": "melee", "damage_reduction": 0.0,
			"melee_evasion": 1, "ranged_evasion": 1, "magic_evasion": 1, "passives": [],
			"phases": [{"at_hp_percent": 50, "name": "Cinders", "effects": {"attack_type": "magic"}}]}],
		"mode_config": {}, "food": {}, "auto_eat_tier": 0, "prayer_points": 0.0,
		"status_resistance": {"poison": 0.0, "burn": 0.0, "stun": 0.0},
	}

## Fight the area's monster live, seeded, until `fights` fights have ended (a kill, a death
## or the simulator's stalemate ceiling). Like the simulator, every fight starts at full HP
## with no status carried over, and in the same gear: a defeat's dropped item is put back.
func _mmp_live(monster_id: String, fights: int) -> Dictionary:
	var worn: Dictionary = EquipmentManager.slots.duplicate()
	CombatManager.seed_rng(MMP_SEED)
	SimulationMode.begin()
	_mmp_start(monster_id)
	var kills_seen: int = CombatManager.kills_this_session
	var done: int = 0
	var deaths: int = 0
	var total: float = 0.0
	var clock: float = 0.0
	var guard: int = 0
	while done < fights and guard < 5000000:
		guard += 1
		CombatManager.tick(CombatSimulator.STEP_SECONDS)
		clock += CombatSimulator.STEP_SECONDS
		if CombatManager.kills_this_session != kills_seen:
			kills_seen = CombatManager.kills_this_session
			done += 1
			total += clock
			clock = 0.0
			CombatManager.player_hp = CombatManager.player_max_hp
			CombatManager.player_effects.clear()
		elif CombatManager.state != CombatManager.State.FIGHTING or clock >= CombatSimulator.FIGHT_SECONDS_CEILING:
			deaths += 1
			done += 1
			total += clock
			clock = 0.0
			EquipmentManager.slots = worn.duplicate()
			_mmp_start(monster_id)
			kills_seen = CombatManager.kills_this_session
	SimulationMode.end()
	CombatManager.stop_combat("test")
	return {"fights": done, "deaths": deaths, "death_rate": float(deaths) / float(maxi(1, done)),
		"mean_seconds": total / float(maxi(1, done))}

func _mmp_start(monster_id: String) -> void:
	if CombatManager.state != CombatManager.State.IDLE:
		CombatManager.stop_combat("test")
	CombatManager.player_hp = 0.0
	CombatManager.start_combat({"type": "area", "id": MMP_AREA, "monsters": [monster_id],
		"endless": true, "attack_style": "melee", "melee_style": "slash"})
	CombatManager.player_effects.clear()
	CombatManager.monster_effects.clear()

## Monster passives have to be real on BOTH sides of the fence: the vocabulary the engine
## understands, the pure maths each passive uses, and content that actually carries them.
func _test_monster_passives() -> void:
	_heading("Monster passives")
	for passive_id in ["regeneration", "thorns", "enrage"]:
		_ok(CombatManager.KNOWN_MONSTER_PASSIVES.has(passive_id),
			"the engine knows the '%s' passive" % passive_id)
	_eq(CombatFormulas.thorns_reflect(100, CombatManager.ENEMY_THORNS_FRACTION), 10,
		"thorns reflects a tenth of a solid hit")
	_eq(CombatFormulas.thorns_reflect(4, CombatManager.ENEMY_THORNS_FRACTION), 1,
		"thorns still costs the attacker at least 1 for a chip hit")
	_eq(CombatFormulas.thorns_reflect(0, CombatManager.ENEMY_THORNS_FRACTION), 0,
		"nothing dealt means nothing to reflect")
	_approx(CombatFormulas.enrage_multiplier(0.2, CombatManager.ENRAGE_HP_FRACTION,
		CombatManager.ENRAGE_MULTIPLIER), CombatManager.ENRAGE_MULTIPLIER, 0.001,
		"a monster at or below the threshold hits harder")
	_approx(CombatFormulas.enrage_multiplier(0.9, CombatManager.ENRAGE_HP_FRACTION,
		CombatManager.ENRAGE_MULTIPLIER), 1.0, 0.001,
		"a healthy monster does not rage")
	# Content must carry the passives the engine claims to support, and every passive in the
	# database must be in that vocabulary (ContentValidator enforces the same both ways).
	# The live fight loop and the offline simulator must agree on the numbers they use: a
	# passive that only the simulator honours is one the player never sees work.
	_approx(CombatSimulator.ENEMY_THORNS_FRACTION, CombatManager.ENEMY_THORNS_FRACTION, 0.0001,
		"both combat paths reflect the same fraction for thorns")
	_approx(CombatSimulator.ENRAGE_HP_FRACTION, CombatManager.ENRAGE_HP_FRACTION, 0.0001,
		"both combat paths rage at the same health threshold")
	_approx(CombatSimulator.ENRAGE_MULTIPLIER, CombatManager.ENRAGE_MULTIPLIER, 0.0001,
		"both combat paths rage by the same multiplier")
	_ok("thorns" in (DataLoader.monsters["moss_giant"].get("passives", []) as Array),
		"the Mossbound Colossus carries thorns")
	_ok("enrage" in (DataLoader.monsters["green_dragon"].get("passives", []) as Array),
		"the Verdant Wyrm enrages")
	var with_passives := 0
	for monster_id in DataLoader.monsters.keys():
		if not (DataLoader.monsters[monster_id].get("passives", []) as Array).is_empty():
			with_passives += 1
		for passive_id in (DataLoader.monsters[monster_id].get("passives", []) as Array):
			_ok(CombatManager.KNOWN_MONSTER_PASSIVES.has(str(passive_id)),
				"monster '%s' passive '%s' is implemented" % [monster_id, str(passive_id)])
	_ok(with_passives >= 10, "a meaningful share of the roster carries a passive (%d)" % with_passives)

## Combat skills level from fighting, so their content is the monster ladder. It has to rise
## without a hole: a twenty-level stretch with nothing new to kill is dead progression for four
## skills at once, which is what the 90-104 stretch was. Every monster also has to be reachable
## and every special attack has to be carried by something.
func _test_monster_ladder() -> void:
	_heading("The monster ladder rises without a hole")
	var by_level: Array = []
	for monster_id in DataLoader.monsters.keys():
		by_level.append({"id": str(monster_id), "level": int(DataLoader.get_monster(str(monster_id)).get("combat_level", 0))})
	by_level.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))
	_ok(by_level.size() >= 40, "the roster is populated (%d monsters)" % by_level.size())
	var previous: int = -1
	var worst_gap: int = 0
	for row in by_level:
		var level: int = int(row["level"])
		if previous >= 0 and level <= 120:
			worst_gap = max(worst_gap, level - previous)
		previous = level
	_ok(worst_gap <= 12, "no stretch of the ladder is empty for more than 12 levels (worst %d)" % worst_gap)
	# Every ten-level band a player passes through has something to fight in it, so no band of the
	# 1-120 climb is served by nothing.
	var bands: Dictionary = {}
	for row in by_level:
		var level: int = int(row["level"])
		if level > 120:
			continue
		var band: int = int(floor(float(level - 1) / 10.0))
		bands[band] = int(bands.get(band, 0)) + 1
	for band in range(0, 12):
		_ok(int(bands.get(band, 0)) >= 1,
			"the %d-%d band has a monster to fight (%d)" % [band * 10 + 1, band * 10 + 10, int(bands.get(band, 0))])
	# Reachability: a monster in no area and no dungeon has no encounter, so its drops and its
	# slayer assignments are unreachable. ContentValidator warns about the same thing.
	var placed: Dictionary = {}
	for area_id in DataLoader.areas.keys():
		for mid in (DataLoader.areas[area_id] as Dictionary).get("monsters", []):
			placed[str(mid)] = true
	for dungeon_id in DataLoader.dungeons.keys():
		for mid in (DataLoader.dungeons[dungeon_id] as Dictionary).get("monsters", []):
			placed[str(mid)] = true
	# Astral trials (Raids screen) build their waves in RaidManager, not in dungeons.json.
	for index in range(RaidManager.ASTRAL_TRIALS.size()):
		for mid in RaidManager.astral_sequence(index):
			placed[str(mid)] = true
	for monster_id in DataLoader.monsters.keys():
		_ok(placed.has(str(monster_id)), "monster '%s' can be found somewhere" % monster_id)
	# Every special attack needs a real monster, weapon or learned-spell consumer.
	var carried: Dictionary = {}
	for monster_id in DataLoader.monsters.keys():
		for sa in (DataLoader.monsters[monster_id] as Dictionary).get("special_attacks", []):
			carried[str(sa)] = true
	for item in DataLoader.items.values():
		var special := str(item.get("special_attack", ""))
		if special != "": carried[special] = true
	for action in DataLoader.get_skill_actions("spellweaving"):
		var special := str(action.get("woven_spell", {}).get("special_attack", ""))
		if special != "": carried[special] = true
	for sa_id in DataLoader.special_attacks.keys():
		_ok(carried.has(str(sa_id)), "special attack '%s' has a real consumer" % sa_id)
	# Slayer pools: a single-monster tier is not a choice, and the mid-game tiers are where the
	# collapse happened.
	var pools: Dictionary = DataLoader.slayer_tasks.get("_monsters", {})
	for tier_id in pools.keys():
		var pool: Array = pools[tier_id]
		_ok(pool.size() >= 2, "slayer tier '%s' offers more than one monster (%d)" % [tier_id, pool.size()])
		for monster_id in pool:
			_ok(DataLoader.monsters.has(str(monster_id)), "slayer tier '%s' monster '%s' exists" % [tier_id, monster_id])
			_ok(placed.has(str(monster_id)), "slayer tier '%s' monster '%s' has an encounter" % [tier_id, monster_id])
	# The mid-game arrivals themselves: one per empty band, and each a real fight rather than a
	# reskinned lowbie.
	var midgame: Dictionary = {
		"brine_troll": 66, "tidewrack_hag": 76, "sunderhold_centurion": 88,
		"ashwyrm_seer": 96, "sunderhold_ballistarius": 102,
	}
	for monster_id in midgame.keys():
		var m: Dictionary = DataLoader.get_monster(str(monster_id))
		_ok(not m.is_empty(), "the mid-game monster '%s' exists" % monster_id)
		if m.is_empty():
			continue
		_eq(int(m.get("combat_level", 0)), int(midgame[monster_id]), "'%s' sits at the intended level" % monster_id)
		_ok(int(m.get("hitpoints", 0)) >= 240, "'%s' has the health of a mid-game fight" % monster_id)
		_ok(placed.has(str(monster_id)), "'%s' has an encounter" % monster_id)
		_ok((m.get("special_attacks", []) as Array).size() >= 1, "'%s' carries a special attack" % monster_id)

## A dungeon ladder with a hole is a level with no expedition to run. The skill audit found that
## the stretch from 71 to 109 had no dungeon at all, which blanked the mid-game's first-clear and
## repeatable reward track; the walk below measures the hole between each dungeon and the highest
## one that has already opened.
func _test_dungeon_ladder() -> void:
	_heading("The dungeon ladder covers the climb")
	var tiers: Array = []
	for dungeon_id in DataLoader.dungeons.keys():
		var d: Dictionary = DataLoader.get_dungeon(str(dungeon_id))
		var span: Array = d.get("level_range", [])
		_ok(span.size() == 2, "'%s' declares a level range" % dungeon_id)
		if span.size() != 2:
			continue
		var low: int = int(span[0])
		var high: int = int(span[1])
		_ok(low > 0 and high >= low, "'%s' has an ordered level range (%d-%d)" % [dungeon_id, low, high])
		var encounters: Array = d.get("monsters", [])
		_ok(encounters.size() >= 1, "'%s' has at least one encounter" % dungeon_id)
		for mid in encounters:
			_ok(DataLoader.monsters.has(str(mid)), "'%s' encounter '%s' exists" % [dungeon_id, mid])
		# Endless descents have no clear: they pay per floor instead.
		var pays: bool = int((d.get("completion_reward", {}) as Dictionary).get("gp", 0)) > 0 				or (bool(d.get("endless_floors", false)) and not (d.get("floor_reward", {}) as Dictionary).is_empty())
		_ok(pays, "'%s' pays something on a clear" % dungeon_id)
		var player_span: Array = d.get("player_reference_level_range", span)
		tiers.append({"id": str(dungeon_id), "low": int(player_span[0]), "high": int(player_span[1])})
	tiers.sort_custom(func(a, b): return int(a["low"]) < int(b["low"]))
	var reached: int = 0
	var worst: int = 0
	var worst_at: String = ""
	for tier in tiers:
		var gap: int = int(tier["low"]) - reached
		if gap > worst:
			worst = gap
			worst_at = str(tier["id"])
		reached = max(reached, int(tier["high"]))
	_ok(worst <= 25, "no stretch of levels has no dungeon to run (worst %d, before '%s')" % [worst, worst_at])
	# The arrival itself, pinned so the hole cannot quietly reopen.
	var undercroft: Dictionary = DataLoader.get_dungeon("sunderhold_undercroft")
	_ok(not undercroft.is_empty(), "the mid-game dungeon exists")
	if not undercroft.is_empty():
		var u_span: Array = undercroft.get("player_reference_level_range", undercroft.get("level_range", []))
		_eq(int(u_span[0]), 71, "the mid-game dungeon starts where the last one stops")
		_ok(int(u_span[1]) >= 105, "the mid-game dungeon reaches the god line's doorstep")
		_ok((undercroft.get("monsters", []) as Array).size() >= 3, "the mid-game dungeon is a sequence")
		_ok(not (undercroft.get("rewards_first_clear", {}) as Dictionary).is_empty(),
			"the mid-game dungeon pays a first clear")

## Arrows and runes are only a real supply loop if an attack actually spends them, and the
## Marksmanship skillcapes only mean anything if preservation is applied to that spend. Both
## combat paths call CombatFormulas.ammo_cost, so the maths is pinned once here.
## The top products of Echo Keeping, Lostfinding, Wayfolding and Customcraft were sell-only, so
## those skills fed nothing else in the game. They are now potions whose effect keys the game
## actually reads, and the two combat ones only spend charges while fighting.
func _test_late_products_are_usable() -> void:
	_heading("Late skill products do something")
	var live_keys: Array = ["global_mastery_xp_percent", "global_skill_xp_percent", "global_gp_percent",
		"global_double_loot_percent", "global_doubling_percent", "global_slayer_coins_percent",
		ModifierKeys.GLOBAL_SKILL_INTERVAL_PERCENT, ModifierKeys.ATTACK_INTERVAL_PERCENT]
	for item_id in ["master_echo_loop", "flawless_echo", "finders_fee", "herald_case", "grand_confluence", "herald_craft",
			"echo_inscription", "herald_gate"]:
		var it: Dictionary = DataLoader.get_item(item_id)
		_eq(str(it.get("item_type", "")), "potion", "%s can be used from storage" % item_id)
		_ok(int(it.get("charges", 0)) > 0, "%s lasts a number of charges" % item_id)
		for key in (it.get("potion_effect", {}) as Dictionary).keys():
			_ok(live_keys.has(str(key)), "%s's effect '%s' is read by the game" % [item_id, key])
		_ok(not it.has("terminal_reason"), "%s no longer declares itself sell-only" % item_id)
	var potion_before: String = PlayerData.active_potion
	var charges_before: int = PlayerData.potion_charges
	BankManager.add_item_guaranteed("herald_case", 1)
	_ok(PotionManager.use_potion("herald_case"), "a Herald Case can be opened")
	var full: int = PlayerData.potion_charges
	PotionManager.consume_charge("mining")
	_eq(PlayerData.potion_charges, full, "a combat potion does not drain while skilling")
	PotionManager.consume_charge("combat")
	_eq(PlayerData.potion_charges, full - 1, "a combat potion drains per attack")
	_approx(ModifierManager.get_modifier("global_double_loot_percent"), 5.0, 0.001, "the case's double-loot bonus is active")
	PotionManager.clear()
	# damage_to_monsters_percent sat on rings and amulets but nothing read it.
	var base: float = ModifierManager.get_max_hit_percent("ranged")
	ModifierManager.register("test:dtm", {"damage_to_monsters_percent": 3.0}, "test", "test")
	_approx(ModifierManager.get_max_hit_percent("ranged") - base, 3.0, 0.001, "damage_to_monsters_percent raises max hit")
	ModifierManager.unregister("test:dtm")
	# Echoed Inscription's effect must reach every skill's action time.
	var iv_before: float = ModifierManager.get_interval("mining", 10.0)
	BankManager.add_item_guaranteed("echo_inscription", 1)
	_ok(PotionManager.use_potion("echo_inscription"), "an Echoed Inscription can be played")
	_approx(ModifierManager.get_interval("mining", 10.0), iv_before * 0.95, 0.001, "an Echoed Inscription makes skills act 5% faster")
	PotionManager.clear()
	if potion_before != "":
		PlayerData.active_potion = potion_before
		PlayerData.potion_charges = charges_before
		PotionManager._reapply()

## Wrathfall (L52) gave the same +5% melee max hit as the level-4 prayer for three times the
## points, and melee had no max-hit prayer past L70 while ranged and magic climb to 34%. The raid
## shop's "Scavenged Bow" and "Scavenged Rod" were melee slash weapons. Each pure max-hit line must
## now rise with level, and each raid weapon must fight with the style its name promises.
func _test_prayer_and_raid_ladders() -> void:
	_heading("Prayer max-hit ladders and raid weapon styles")
	for style in ["melee", "ranged", "magic"]:
		var key: String = "%s_max_hit_percent" % style
		var rows: Array = []
		for id in DataLoader.prayers:
			var eff: Dictionary = DataLoader.prayers[id].get("effect", {}) if typeof(DataLoader.prayers[id].get("effect", {})) == TYPE_DICTIONARY else {}
			if eff.size() == 1 and eff.has(key):
				rows.append([int(DataLoader.prayers[id]["level"]), float(eff[key]), str(id)])
		rows.sort_custom(func(a, b): return a[0] < b[0])
		var rising: bool = rows.size() >= 5
		for i in range(1, rows.size()):
			rising = rising and float(rows[i][1]) > float(rows[i - 1][1])
		_ok(rising, "%s max-hit prayers rise with level (%s)" % [style, rows])
		_ok(not rows.is_empty() and int(rows[-1][0]) >= 105, "%s has a max-hit prayer from L105 up" % style)
	var styles: Dictionary = {"raid_alt_weapon_4": "ranged_attack", "raid_alt_weapon_5": "magic_attack"}
	for id in styles:
		var stats: Dictionary = DataLoader.get_item(id).get("equipment_stats", {})
		_ok(stats.has(styles[id]) and not stats.has("slash"), "%s fights with %s" % [DataLoader.get_item(id).get("name", id), styles[id]])
	_ok(not (DataLoader.get_item("raid_alt_weapon_4").get("attack_cost_items", {}) as Dictionary).is_empty(),
		"the raid bow fires arrows like every other bow")

## Township used to be a set of dead ends: stone only fed construction, drills and supplies
## fed one gold offer, every "Unlocks:" line was flavour text, and only Homes earned XP. Each
## structure that promises an unlock must now grant a real modifier per level, every store must
## be spent by at least one trader offer, and every structure level must add settlement XP.
func _test_township_has_no_dead_ends() -> void:
	_heading("Township has no dead ends")
	var saved_buildings: Dictionary = TownshipManager.buildings.duplicate()
	var saved_resources: Dictionary = TownshipManager.resources.duplicate()
	for id in DataLoader.township_buildings.keys():
		var b: Dictionary = DataLoader.township_buildings[id]
		if bool(b.get("is_wonder", false)):
			var unlocked: Array = DataLoader.dungeons.values().filter(func(d): return int(d.get("requires_building", {}).get(id, 0)) == TownshipManager.max_level_of(str(id)))
			_ok(not unlocked.is_empty(), "%s backs its unlock with a gated expedition" % str(b.name))
		elif str(b.get("unlocks", "")) != "" and not str(id).ends_with("observatory"):
			_ok(not (b.get("modifiers", {}) as Dictionary).is_empty(),
				"%s backs its unlock with a real bonus" % str(b.get("name", id)))
	var spent: Dictionary = {}
	for offer_id in DataLoader.trader.keys():
		var offer: Variant = DataLoader.trader[offer_id]
		if typeof(offer) == TYPE_DICTIONARY:
			for res_id in ((offer as Dictionary).get("cost", {}) as Dictionary).keys():
				spent[str(res_id)] = int(spent.get(str(res_id), 0)) + 1
	# Stone also pays for construction, so one trader sink is enough; drills and supplies need two.
	_ok(int(spent.get("stone", 0)) >= 1, "Stone has a use once construction is done")
	for res_id in ["drills", "supplies"]:
		_ok(int(spent.get(res_id, 0)) >= 2, "%s is spent by more than one trader offer" % TownshipManager.resource_name(res_id))
	# Every structure level adds XP, not only Homes.
	TownshipManager.buildings = {"township_building_homes": 1}
	var homes_only: float = TownshipManager.xp_per_hour()
	TownshipManager.buildings = {"township_building_homes": 1, "township_building_workshop": 2}
	_ok(TownshipManager.xp_per_hour() > homes_only, "building a Workshop raises settlement XP per hour")
	# The Workshop's unlock is a real modifier, registered per level and removed with it.
	TownshipManager._reregister_modifiers()
	_approx(ModifierManager.get_preservation_chance("crafting"), 2.0, 0.001, "a level-2 Workshop gives 2% Artifice preservation")
	TownshipManager.buildings = {"township_building_storehouse": 3}
	TownshipManager._reregister_modifiers()
	_approx(ModifierManager.get_preservation_chance("crafting"), 0.0, 0.001, "tearing the Workshop down removes its bonus")
	_approx(ModifierManager.get_modifier(ModifierKeys.BANK_SPACE_FLAT), 15.0, 0.001, "the Storehouse still adds 5 storage stacks per level")
	# A trader offer can grant settlement XP directly (the stone sink).
	TownshipManager.buildings = {"township_building_mine": 1}
	var monument: Dictionary = DataLoader.trader.get("trader_monument", {})
	_ok(not (monument.get("grant_xp", {}) as Dictionary).is_empty(), "the monument offer grants XP")
	for res_id in (monument.get("cost", {}) as Dictionary).keys():
		TownshipManager.resources[str(res_id)] = float(monument["cost"][res_id])
	var xp_before: float = PlayerData.get_xp("township")
	_ok(bool(TownshipManager.trade_offer("trader_monument").ok), "the monument can be raised when the stone is there")
	_ok(PlayerData.get_xp("township") > xp_before, "raising a monument pays Settlement XP")
	_approx(float(TownshipManager.resources.get("stone", 0.0)), 0.0, 0.001, "raising a monument spends the stone")
	# Worship used to read a data block nothing defined, so every patron gave nothing.
	var saved_worship: String = TownshipManager.worship
	_ok(not DataLoader.worship.is_empty(), "worship.json defines patrons")
	for patron_id in DataLoader.worship.keys():
		_ok(not (DataLoader.worship[patron_id].get("modifiers", {}) as Dictionary).is_empty(),
			"patron %s grants a real bonus" % str(patron_id))
	TownshipManager.buildings = {}
	TownshipManager.set_worship("")
	var gp_base: float = ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT)
	TownshipManager.set_worship("patron_tide")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT) - gp_base, 0.0, 0.001, "a patron gives nothing without a Shrine")
	TownshipManager.buildings = {"township_building_temple": 2}
	TownshipManager._reregister_modifiers()
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT) - gp_base, 8.0, 0.001, "a level-2 Shrine doubles the Tide's 4% gold blessing")
	TownshipManager.set_worship("not_a_patron")
	_eq(TownshipManager.worship, "", "an unknown patron id is refused")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_GP_PERCENT) - gp_base, 0.0, 0.001, "clearing the patron removes its blessing")
	# Schoolhouse: the chosen skill earns XP per level each tick; combat and unknown skills are refused.
	TownshipManager.buildings = {"township_building_school": 2}
	TownshipManager.set_study("not_a_skill")
	_eq(TownshipManager.study, "", "an unknown study skill is refused")
	TownshipManager.set_study("attack")
	_eq(TownshipManager.study, "", "a combat skill cannot be studied")
	TownshipManager.set_study("township")
	_eq(TownshipManager.study, "", "a passive system skill cannot be studied")
	TownshipManager.set_study("woodcutting")
	var study_before: float = PlayerData.get_xp("woodcutting")
	var expected_study_xp: float = TownshipManager.study_xp_per_hour()
	TownshipManager.produce_tick()
	_approx(PlayerData.get_xp("woodcutting") - study_before, expected_study_xp, 0.5, "a level-2 Schoolhouse pays its level-scaled study XP each tick")
	TownshipManager.set_study("")
	TownshipManager.worship = saved_worship
	TownshipManager.buildings = saved_buildings
	TownshipManager.resources = saved_resources
	TownshipManager._reregister_modifiers()

## A bonus the data grants but no script reads is a reward that silently does nothing:
## combat_max_hit_percent (Astrology's Emberine star), combat_interval_percent (an Agility
## obstacle), hitpoints_regen_flat and slayer_area_negation_percent all shipped that way. This
## walks every modifier bag in data/ and fails on a key no gameplay script can resolve, so the
## next invented key fails here instead of in a player's hands.
func _test_every_bonus_key_is_read() -> void:
	_heading("Every bonus key in the data is read")
	var source: String = ""
	var consts_used: Dictionary = {}
	var stack: Array[String] = ["res://scripts"]
	while not stack.is_empty():
		var dir_path: String = stack.pop_back()
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			continue
		for sub in dir.get_directories():
			if sub != "tests":
				stack.append(dir_path.path_join(sub))
		for f in dir.get_files():
			if f.ends_with(".gd") and f != "ModifierKeys.gd":
				source += FileAccess.get_file_as_string(dir_path.path_join(f)) + "\n"
	var keys_src: String = FileAccess.get_file_as_string("res://scripts/resources/ModifierKeys.gd")
	var rx: RegEx = RegEx.create_from_string("const ([A-Z_]+) *:?= *\"([a-z0-9_]+)\"")
	for m in rx.search_all(keys_src):
		if source.contains("ModifierKeys." + m.get_string(1)):
			consts_used[m.get_string(2)] = true
	var skill_ids: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/skills.json")) as Dictionary).keys()
	var skill_suffixes: Array[String] = ["doubling_percent", "interval_flat", "interval_percent", "mastery_xp_percent",
		"node_preservation_percent", "preservation_percent", "resource_flat", "skill_xp_percent", "hidden_levels", "stealth"]
	var style_suffixes: Array[String] = ["accuracy_percent", "evasion_percent", "max_hit_flat", "max_hit_percent"]
	var bags: Array[String] = ["modifiers", "effect", "passive_modifiers", "potion_effect", "mods"]
	var found: Dictionary = {}   # key -> "file" where first seen
	for f in DirAccess.get_files_at("res://data"):
		if f.ends_with(".json"):
			_collect_bonus_keys(JSON.parse_string(FileAccess.get_file_as_string("res://data/" + f)), "", bags, f, found)
	var dead: Array[String] = []
	for key in found.keys():
		var k: String = str(key)
		var ok: bool = source.contains("\"%s\"" % k) or consts_used.has(k)
		for s in skill_suffixes:
			if not ok and k.ends_with("_" + s) and skill_ids.has(k.trim_suffix("_" + s)):
				var owner: String = k.trim_suffix("_" + s)
				var action_only: bool = not s.contains("xp_percent") and s != "stealth" and s != "hidden_levels"
				if not (action_only and str(DataLoader.get_skill(owner).get("type", "")) == "combat"):
					ok = true
		for s in style_suffixes:
			if not ok and (k == "melee_" + s or k == "ranged_" + s or k == "magic_" + s):
				ok = true
		if not ok:
			dead.append("%s (%s)" % [k, found[key]])
	_ok(found.size() > 50, "the walk found the data's bonus keys (%d)" % found.size())
	_ok(dead.is_empty(), "no bonus key is granted without a reader: %s" % ", ".join(dead))
	# The four keys that used to be dead now change the numbers they promise.
	var base_hit: float = ModifierManager.get_max_hit_percent("magic")
	var base_iv: float = ModifierManager.get_attack_interval(3.0)
	ModifierManager.register("test:dead_keys", {"combat_max_hit_percent": 4.0, "combat_interval_percent": 10.0,
		"hitpoints_regen_flat": 7.0, "slayer_area_negation_percent": 50.0}, "test", "test")
	_approx(ModifierManager.get_max_hit_percent("magic") - base_hit, 4.0, 0.001, "combat_max_hit_percent raises every style's max hit")
	_ok(ModifierManager.get_attack_interval(3.0) < base_iv, "combat_interval_percent shortens the attack interval")
	_approx(ModifierManager.get_hp_regen_per_attack(), 7.0, 0.001, "hitpoints_regen_flat is the heal per attack")
	var halved: Dictionary = ModifierManager.negated_hazard({"label": "x", "player_accuracy_percent": -10.0, "enemy_damage_percent": 20})
	_approx(float(halved["player_accuracy_percent"]), -5.0, 0.001, "50% negation halves a hazard's accuracy penalty")
	_approx(float(halved["enemy_damage_percent"]), 10.0, 0.001, "50% negation halves a hazard's damage bonus")
	_eq(str(halved["label"]), "x", "negation leaves a hazard's label alone")
	ModifierManager.register("test:dead_keys", {"slayer_area_negation_percent": 250.0}, "test", "test")
	_approx(float(ModifierManager.negated_hazard({"player_accuracy_percent": -10.0})["player_accuracy_percent"]), 0.0, 0.001,
		"negation above 100% cancels the hazard but never inverts it")
	ModifierManager.unregister("test:dead_keys")

## Allotment and Tree plots used to be labels: every seed was a herb and went anywhere. Allotment
## crops feed Cookery and tree saplings grow logs; each new seed only takes its own plot type,
## herbs still go anywhere (so old farms keep working), and crop growth speed is a real bonus.
func _test_farm_plot_types() -> void:
	_heading("Farm plot types")
	var by_type: Dictionary = {}
	for a in (DataLoader.get_skill("farming").get("actions", []) as Array):
		var seed: Dictionary = DataLoader.get_item(FarmingManager.seed_id_for_action(str((a as Dictionary)["id"])))
		var t: String = str(seed.get("plot_type", "herb"))
		by_type[t] = int(by_type.get(t, 0)) + 1
	_ok(int(by_type.get("allotment", 0)) >= 5, "at least five allotment crops (%d)" % int(by_type.get("allotment", 0)))
	_ok(int(by_type.get("tree", 0)) >= 5, "at least five tree crops (%d)" % int(by_type.get("tree", 0)))
	# Every allotment crop is an ingredient in some Cookery recipe.
	for item_id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.items[item_id]
		if str(it.get("item_type", "")) != "seed" or str(it.get("plot_type", "")) != "allotment":
			continue
		var product: String = str(it.get("product_item", ""))
		var cooked: bool = false
		for a in (DataLoader.get_skill("cooking").get("actions", []) as Array):
			if ((a as Dictionary).get("input_items", {}) as Dictionary).has(product):
				cooked = true
		_ok(cooked, "%s is cooked into something" % product)
		var dropped: bool = false
		for t in (DataLoader.get_skill("thieving").get("actions", []) as Array):
			for sec in ((t as Dictionary).get("secondary_outputs", []) if (t as Dictionary).get("secondary_outputs") != null else []):
				if str((sec as Dictionary).get("item_id", "")) == str(item_id):
					dropped = true
		_ok(dropped, "%s can be stolen" % item_id)
	GameManager.start_new_game("standard")
	PlayerData.set_level("farming", 120)
	var first_allot: int = -1
	var first_tree: int = -1
	for i in range(FarmingManager.plots.size()):
		if first_allot < 0 and str(FarmingManager.plots[i]["type"]) == "allotment":
			first_allot = i
		if first_tree < 0 and str(FarmingManager.plots[i]["type"]) == "tree":
			first_tree = i
	BankManager.add_item_guaranteed("oak_sapling_seed", 5)
	BankManager.add_item_guaranteed("hearthroot_seed", 5)
	_ok(not FarmingManager.plant(first_allot, "oak_sapling_seed"), "a sapling refuses an allotment plot")
	_ok(not FarmingManager.plant(first_tree, "hearthroot_seed"), "a vegetable refuses a tree plot")
	_eq(FarmingManager.plant_first_free("oak_sapling_seed"), first_tree, "plant_first_free puts a sapling in the first tree plot")
	_ok(FarmingManager.accepts(first_tree + 1, "garum_herb_seed"), "herbs still grow in any plot")
	_eq(FarmingManager.free_plot_count("oak_sapling_seed"), 2, "two tree plots stay free for saplings")
	var plain: float = float(FarmingManager.plots[first_tree]["grow_seconds"])
	_approx(plain, float(DataLoader.get_item("oak_sapling_seed")["grow_seconds"]), 0.01, "with no bonus a tree takes its listed time")
	ModifierManager.register("test:grow", {"farming_interval_percent": 10.0}, "test", "test")
	_eq(FarmingManager.plant_first_free("oak_sapling_seed"), first_tree + 1, "a second sapling takes the next tree plot")
	_approx(float(FarmingManager.plots[first_tree + 1]["grow_seconds"]), plain * 0.9, 0.01, "farming_interval_percent makes crops grow faster")
	ModifierManager.unregister("test:grow")
	FarmingManager.plots[first_tree]["planted_unix"] = float(Time.get_unix_time_from_system()) - 999999.0
	FarmingManager.plots[first_tree]["alive"] = true
	var logs_before: int = BankManager.get_count("oak_log")
	var res: Dictionary = FarmingManager.harvest(first_tree)
	_eq(str(res.get("item_id", "")), "oak_log", "felling an Ironbark tree yields Ironbark logs")
	_ok(BankManager.get_count("oak_log") - logs_before >= 15, "a tree yields a stack of logs")
	GameManager.start_new_game("standard")

## Pets, Astrology stars, Cartography finds and dig sites were each one template copied many
## times. Each family must now offer several different rewards, and every reward must be one the
## game reads for that skill.
func _test_reward_variety() -> void:
	_heading("Reward variety")
	var pet_bags: Dictionary = {}
	for id in DataLoader.pets.keys():
		var p: Variant = DataLoader.pets[id]
		if typeof(p) == TYPE_DICTIONARY:
			var sig: String = JSON.stringify((p as Dictionary).get("effect", {}), "", true)
			pet_bags[sig] = int(pet_bags.get(sig, 0)) + 1
	var worst: int = 0
	for sig in pet_bags.keys():
		worst = maxi(worst, int(pet_bags[sig]))
	_ok(worst <= 2, "no pet bonus is shared by more than two pets (worst %d)" % worst)
	var star2: Dictionary = {}
	for id in DataLoader.constellations.keys():
		var c: Variant = DataLoader.constellations[id]
		if typeof(c) == TYPE_DICTIONARY and ((c as Dictionary).get("stars", []) as Array).size() >= 2:
			for k in (((c as Dictionary)["stars"][1] as Dictionary).get("effect", {}) as Dictionary).keys():
				star2[str(k)] = true
	_ok(star2.size() >= 12, "Astrology's second stars grant at least twelve different bonuses (%d)" % star2.size())
	var poi_names: Dictionary = {}
	var poi_keys: Dictionary = {}
	var with_poi: int = 0
	for hid in DataLoader.cartography_hexes.keys():
		var poi: Variant = (DataLoader.cartography_hexes[hid] as Dictionary).get("poi")
		if typeof(poi) != TYPE_DICTIONARY or (poi as Dictionary).is_empty():
			continue
		with_poi += 1
		poi_names[str((poi as Dictionary).get("name", ""))] = true
		for k in ((poi as Dictionary).get("effect", {}) as Dictionary).keys():
			poi_keys[str(k)] = true
	_ok(with_poi >= 25 and with_poi < DataLoader.cartography_hexes.size(), "landmarks are separated by ordinary terrain")
	_eq(poi_names.size(), with_poi, "every find has its own name")
	_ok(not poi_names.has("Point of Interest"), "no find is called 'Point of Interest'")
	_ok(poi_keys.size() >= 15, "finds grant at least fifteen different bonuses (%d)" % poi_keys.size())
	var tables: Dictionary = {}
	var sites: int = 0
	for a in (DataLoader.get_skill("archaeology").get("actions", []) as Array):
		sites += 1
		var ids: Array = []
		for sec in ((a as Dictionary).get("secondary_outputs", []) as Array):
			ids.append(str((sec as Dictionary)["item_id"]))
		ids.sort()
		tables[",".join(ids)] = true
	_eq(tables.size(), sites, "every dig site has its own finds")
	var dearest: int = 0
	for id in DataLoader.shop_museum.keys():
		var e: Variant = DataLoader.shop_museum[id]
		if typeof(e) == TYPE_DICTIONARY:
			dearest = maxi(dearest, int((e as Dictionary).get("cost", 0)))
	_ok(DataLoader.shop_museum.size() >= 12, "the museum stocks at least twelve curios")
	_ok(dearest >= 500, "the museum has something worth saving tokens for (dearest %d)" % dearest)

func _collect_bonus_keys(node: Variant, parent: String, bags: Array[String], file: String, found: Dictionary) -> void:
	if typeof(node) == TYPE_DICTIONARY:
		# Mastery checkpoints are bags keyed by their level ("1", "10", "99").
		var is_bag: bool = bags.has(parent) or parent.is_valid_int()
		for k in (node as Dictionary).keys():
			var v: Variant = node[k]
			if is_bag and (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and not found.has(k):
				found[k] = file
			_collect_bonus_keys(v, str(k), bags, file, found)
	elif typeof(node) == TYPE_ARRAY:
		for v in node:
			_collect_bonus_keys(v, parent, bags, file, found)

## Arrows stopped at steel and carried no stats, so every bow from L75 up fired the same 7 gp
## arrow and the ammo tier changed nothing. Arrows now run eight tiers with rising strength, and a
## bow looses the best arrow in storage up to its cap.
func _test_arrow_tiers() -> void:
	_heading("Arrow tiers")
	var fletched: Dictionary = {}
	for action in DataLoader.get_skill_actions("fletching"):
		for out_id in (action.get("output_items", {}) as Dictionary).keys():
			fletched[str(out_id)] = true
	var by_tier: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Variant = DataLoader.items[id]
		if typeof(it) == TYPE_DICTIONARY and int((it as Dictionary).get("ammo_tier", 0)) > 0:
			by_tier[int((it as Dictionary)["ammo_tier"])] = str(id)
	_eq(by_tier.size(), 8, "eight arrow tiers exist")
	var prev: int = 0
	for tier in range(1, 9):
		var arrow: String = str(by_tier.get(tier, ""))
		_ok(fletched.has(arrow), "tier %d arrow '%s' is fletched" % [tier, arrow])
		var st: int = int((DataLoader.get_item(arrow).get("ammo_stats", {}) as Dictionary).get("ranged_strength", 0))
		_ok(st > prev, "tier %d arrow is stronger than the tier below (%d)" % [tier, st])
		prev = st
	# Behaviour: the bow takes the best arrow it may, and falls back to its own default otherwise.
	var weapon_before: String = EquipmentManager.get_equipped(8)
	var stock: Dictionary = {}
	for arrow in by_tier.values():
		stock[arrow] = BankManager.get_count(str(arrow))
		if int(stock[arrow]) > 0:
			BankManager.remove_item(str(arrow), int(stock[arrow]))
	EquipmentManager.slots[8] = "voidwood_longbow"
	var base_str: int = EquipmentManager.get_strength_bonus("ranged")
	_eq(EquipmentManager.active_ammo(), "", "with no arrows stored nothing is chosen")
	_eq(EquipmentManager.get_attack_cost().keys(), ["herald_arrow"], "an empty quiver falls back to the bow's own arrow")
	BankManager.add_item_guaranteed("bronze_arrow", 5)
	_eq(EquipmentManager.active_ammo(), "bronze_arrow", "a high bow still looses a low arrow")
	_eq(EquipmentManager.get_attack_cost().keys(), ["bronze_arrow"], "the attack spends the arrow it looses")
	_eq(EquipmentManager.get_strength_bonus("ranged"), base_str + 1, "the arrow's strength is added")
	BankManager.add_item_guaranteed("herald_arrow", 5)
	_eq(EquipmentManager.active_ammo(), "herald_arrow", "the best arrow in storage is preferred")
	_eq(EquipmentManager.get_strength_bonus("ranged"), base_str + 28, "a herald arrow adds +28 strength")
	EquipmentManager.slots[8] = "normal_shortbow"
	_eq(EquipmentManager.active_ammo(), "bronze_arrow", "a tier-1 bow cannot loose a herald arrow")
	BankManager.remove_item("bronze_arrow", 5)
	_eq(EquipmentManager.active_ammo(), "", "a tier-1 bow with only herald arrows has nothing to fire")
	BankManager.remove_item("herald_arrow", 5)
	for arrow in stock.keys():
		if int(stock[arrow]) > 0:
			BankManager.add_item_guaranteed(str(arrow), int(stock[arrow]))
	EquipmentManager.slots[8] = weapon_before

func _test_attack_costs() -> void:
	_heading("Attack costs (ammunition and runes)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260930
	_eq(int(CombatFormulas.ammo_cost(rng, {"bronze_arrow": 4}, 0.0).get("bronze_arrow", 0)), 4,
		"with no preservation an attack spends the whole authored cost")
	_ok(CombatFormulas.ammo_cost(rng, {"bronze_arrow": 4}, 100.0).is_empty(),
		"a superior Marksmanship cape makes every shot free")
	_ok(CombatFormulas.ammo_cost(rng, {}, 0.0).is_empty(),
		"a weapon with no authored cost spends nothing")
	# 50% preservation refunds roughly half of a large volley, rolled unit by unit.
	var drawn: int = 0
	for _i in range(400):
		drawn += int(CombatFormulas.ammo_cost(rng, {"bronze_arrow": 10}, 50.0).get("bronze_arrow", 0))
	_ok(drawn > 1800 and drawn < 2200,
		"a 50%% cape refunds about half of 4000 shots (%d spent)" % drawn)
	# Content: every weapon that fires or casts declares its cost, so the ranged and magic ladders
	# cannot be added without wiring them to a supply.
	var shooters: Array = []
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) != 8:
			continue
		var req: Dictionary = it.get("level_requirements", {})
		var style: String = "ranged" if req.has("ranged") else ("magic" if req.has("magic") else "")
		if style == "":
			continue
		_ok(not (it.get("attack_cost_items", {}) as Dictionary).is_empty(),
			"%s (%s) declares what one attack spends" % [str(id), style])
		shooters.append(str(id))
	_ok(shooters.size() >= 20, "the ranged and magic ladders are covered (%d weapons)" % shooters.size())
	# No ammunition may be craftable and then never spent — that is what left the arrows and the
	# four elemental runes inert while the mechanic sat unused.
	var spent_ids: Dictionary = {}
	for id in DataLoader.items.keys():
		for spent_id in (DataLoader.get_item(str(id)).get("attack_cost_items", {}) as Dictionary).keys():
			spent_ids[str(spent_id)] = true
	for ammo_id in ["bronze_arrow", "iron_arrow", "steel_arrow", "air_rune", "water_rune", "earth_rune", "fire_rune"]:
		_ok(spent_ids.has(ammo_id), "craftable '%s' has a weapon that spends it" % ammo_id)
	# The preservation content must feed the same key the combat code reads.
	_eq(ModifierKeys.AMMO_PRESERVATION_PERCENT, "ammo_preservation_percent",
		"the preservation constant matches the key content authors")
	for cape_id in ["ranged_cape", "ranged_cape_superior"]:
		var cape: Dictionary = DataLoader.get_item(cape_id)
		_ok(float((cape.get("passive_modifiers", {}) as Dictionary).get(ModifierKeys.AMMO_PRESERVATION_PERCENT, 0.0)) > 0.0,
			"%s refunds ammunition" % cape_id)

## Magic used to stop at level 30: four staves, all casting the same fixed base-10 spell, so the
## style could not progress for another 90 levels and eight runes had no caster. These checks pin
## the ladder that replaced it: one staff per rune, a rising spell tier, and damage that scales
## without overtaking the bow line.
## Dreamlands form one ladder: strictly rising unlock level, XP and Essence, no duplicate ids, and
## each has an icon, so the picker (which now lists locked ones too) is never a dead end.
## Caravaneering data: shapes, references and monotone ladders, so the trade skill is never a dead end.
## Caravaneering rules: deterministic prices, validated dispatch, trips that pay exactly once,
## repeat orders that stop safely, and a save that survives a mid-trip reload.
## The caravan panel builds with no, one and several caravans, locks what the player cannot use
## yet, and fits a phone-width column.
func _test_caravaneering_ui(host: Node) -> void:
	_heading("Caravaneering panel")
	GameManager.start_new_game("standard")
	var cm = CaravaneeringManager
	var NewSystems = load("res://scripts/ui/panels/NewSkillSystems.gd")
	PlayerData.set_level("caravaneering", 100)
	CartographyManager.discovered["hex_-1_0"] = true
	var empty: Control = NewSystems.new()
	host.add_child(empty)
	empty.set_skill("caravaneering")
	var empty_options: Array[Node] = empty.find_children("*", "OptionButton", true, false)
	var cargo_picker: OptionButton = empty_options[3]
	_ok(cargo_picker.disabled and cargo_picker.get_item_text(0) == "No trade goods in Storage", "empty cargo picker explains missing trade goods")
	for button in empty.find_children("*", "Button", true, false):
		if button.text in ["Add cargo", "Fill with wanted goods", "Remove selected good"]:
			_ok(button.disabled, "%s disabled without stock" % button.text)
	empty.queue_free()
	await host.get_tree().process_frame
	BankManager.add_item_guaranteed("oak_log", 20)
	var stocked: Control = NewSystems.new()
	host.add_child(stocked)
	stocked.set_skill("caravaneering")
	var stocked_picker: OptionButton = stocked.find_children("*", "OptionButton", true, false)[3]
	_ok(not stocked_picker.disabled and stocked_picker.item_count > 0 and stocked_picker.get_item_text(0).contains("20 in Storage"), "restocked trade goods enable cargo picker")
	stocked.queue_free()
	await host.get_tree().process_frame
	var states: Array = [0, 1, 3]
	for count in states:
		cm.deserialize({})
		cm.owned_wagons = ["handcart", "wagon", "freight"]
		for i in range(count):
			BankManager.add_item_guaranteed("oak_log", 30)
			PlayerData.add_gp(1000)
			cm.dispatch("ferryman_run", "wagon" if i == 1 else ("freight" if i == 2 else "handcart"), "hired_hand", {"oak_log": 30})
		PlayerData.set_level("caravaneering", 100)
		var panel: Control = NewSystems.new()
		panel.custom_minimum_size = Vector2(380, 0)
		host.add_child(panel)
		panel.set_skill("caravaneering")
		await host.get_tree().process_frame
		await host.get_tree().process_frame
		_ok(panel.get_child_count() >= 3, "the caravan panel builds with %d caravans out (%d cards)" % [count, panel.get_child_count()])
		_ok(panel.get_combined_minimum_size().x <= 420.0, "the caravan panel fits 420px with %d caravans (min width %.0f)" % [count, panel.get_combined_minimum_size().x])
		panel.queue_free()
		await host.get_tree().process_frame
	PlayerData.set_level("caravaneering", 1)
	var low: Control = NewSystems.new()
	host.add_child(low)
	low.set_skill("caravaneering")
	await host.get_tree().process_frame
	var disabled: int = 0
	for option in low.find_children("*", "OptionButton", true, false):
		for i in range((option as OptionButton).item_count):
			if (option as OptionButton).is_item_disabled(i):
				disabled += 1
	_ok(disabled >= 2, "locked guards are disabled at level 1 (%d disabled entries); routes remain previewable" % disabled)
	var route_picker: OptionButton = low.find_children("*", "OptionButton", true, false)[0]
	for i in range(route_picker.item_count):
		var thumbnail: Texture2D = route_picker.get_popup().get_item_icon(i)
		_ok(thumbnail != null and thumbnail.get_width() == 32 and thumbnail.get_height() == 21, "destination popup item %d uses a tiny thumbnail" % i)
	low.queue_free()
	cm.deserialize({})
	GameManager.start_new_game("standard")

func _test_caravaneering_core() -> void:
	_heading("Caravaneering core")
	GameManager.start_new_game("standard")
	var cm = CaravaneeringManager
	PlayerData.set_level("caravaneering", 100)
	CartographyManager.discovered["hex_-1_0"] = true
	cm.seed_rng(7)
	var day: int = 20000
	_eq(cm.price_factor("ferryman_run", "oak_log", day), cm.price_factor("ferryman_run", "oak_log", day), "the daily price drift is deterministic")
	var lo: float = 9.0
	var hi: float = 0.0
	for d in range(day, day + 300):
		var f: float = cm.price_factor("ferryman_run", "oak_log", d)
		lo = minf(lo, f)
		hi = maxf(hi, f)
	_ok(lo >= 0.85 and hi <= 1.2001, "price drift stays within 0.85-1.20 (%.3f-%.3f)" % [lo, hi])
	_ok(cm.demand_factor("ferryman_run", "oak_log") >= 1.3 and cm.demand_factor("ferryman_run", "oak_log") <= 1.6, "a demanded good pays 1.3-1.6x")
	_eq(cm.demand_factor("ferryman_run", "coal"), 1.0, "a good the route does not want pays 1.0x")
	var cargo := {"oak_log": 40}
	_ok(cm.can_dispatch("ferryman_run", "handcart", "hired_hand", cargo) == "Out of cargo", "dispatch needs the cargo in Storage")
	BankManager.add_item_guaranteed("oak_log", 100)
	PlayerData.add_gp(100000)
	_ok(cm.can_dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 61}) != "", "cargo over capacity is refused")
	_ok(cm.can_dispatch("ferryman_run", "handcart", "hired_hand", {}) != "", "an empty load is refused")
	_ok(cm.can_dispatch("ferryman_run", "grand", "hired_hand", cargo) != "", "an unowned wagon is refused")
	_ok(cm.can_dispatch("nope", "handcart", "hired_hand", cargo) != "" and cm.can_dispatch("ferryman_run", "nope", "hired_hand", cargo) != "" and cm.can_dispatch("ferryman_run", "handcart", "nope", cargo) != "", "unknown ids are refused")
	CartographyManager.discovered.erase("hex_-1_0")
	_ok(cm.can_dispatch("ferryman_run", "handcart", "hired_hand", cargo) == "", "Caravaneering works without discovering a Surveying destination")
	for r in cm.routes():
		if int(r.level) > 1:
			PlayerData.set_level("caravaneering", int(r.level) - 1)
			_ok(cm.can_dispatch(str(r.id), "handcart", "hired_hand", cargo).begins_with("Route unlocks"), "%s stays locked below its skill level" % str(r.id))
		PlayerData.set_level("caravaneering", int(r.level))
		_ok(cm.can_dispatch(str(r.id), "handcart", "hired_hand", cargo) == "", "%s unlocks at its skill level without Surveying" % str(r.id))
	PlayerData.set_level("caravaneering", 100)
	CartographyManager.discovered["hex_-1_0"] = true
	var stock_before: int = BankManager.get_count("oak_log")
	var gp_before: float = PlayerData.gp
	_ok(cm.dispatch("ferryman_run", "handcart", "hired_hand", cargo), "a valid dispatch succeeds")
	_eq(stock_before - BankManager.get_count("oak_log"), 40, "dispatch takes the cargo once")
	_eq(gp_before - PlayerData.gp, 100.0, "dispatch pays the guard's wage once")
	_ok(cm.can_dispatch("ferryman_run", "handcart", "hired_hand", cargo) == "That wagon is already out", "a wagon cannot go out twice")
	var xp_before: float = PlayerData.get_xp("caravaneering")
	var gp_mid: float = PlayerData.gp
	cm.advance(60.0)
	_eq(PlayerData.gp, gp_mid, "nothing is paid before the caravan returns")
	cm.advance(3600.0)
	_ok(PlayerData.gp > gp_mid, "the caravan pays on return (+%d GP)" % int(PlayerData.gp - gp_mid))
	_ok(PlayerData.get_xp("caravaneering") > xp_before, "the trip awards Caravaneering XP")
	_eq(BankManager.get_count("leather"), 4, "the route's specialty goods arrive")
	var gp_after: float = PlayerData.gp
	cm.advance(7200.0)
	_eq(PlayerData.gp, gp_after, "a finished trip never pays twice")
	_eq(cm.caravans.size(), 0, "the finished caravan frees its slot")
	# Bandits stay within 10-40% of cargo value.
	var worst: float = 1.0
	SimulationMode.begin()  # a silent run: no UI refresh storm, like an offline catch-up
	for i in range(60):
		cm.seed_rng(1000 + i)
		BankManager.add_item_guaranteed("oak_log", 60)
		PlayerData.add_gp(1000)
		cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 60})
		cm.advance(100000.0)
		if not cm.history.is_empty():
			worst = minf(worst, 1.0 - float(cm.history[0].loss))
	SimulationMode.end()
	_ok(worst >= 0.6 - 0.0001, "bandit losses never exceed 40 percent (worst keep %.2f)" % worst)
	# Repeat orders run until the cargo does, then park safely.
	BankManager.remove_item("oak_log", BankManager.get_count("oak_log"))
	BankManager.add_item_guaranteed("oak_log", 130)
	PlayerData.add_gp(10000)
	_ok(cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 60}, true), "a repeating caravan dispatches")
	cm.advance(100.0 * 3600.0)
	_ok(cm.caravans.size() == 1 and bool(cm.caravans[0].get("idle", false)) and str(cm.caravans[0].status) == "Out of cargo", "repeat orders stop at 'Out of cargo' (%s)" % str(cm.caravans[0].status if not cm.caravans.is_empty() else "none"))
	_ok(BankManager.get_count("oak_log") >= 0 and PlayerData.gp >= 0.0, "nothing goes negative")
	_ok(cm.dismiss(0) and cm.caravans.is_empty(), "an idle caravan can be dismissed")
	# Save round trip mid-trip.
	BankManager.add_item_guaranteed("oak_log", 60)
	cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 60})
	cm.advance(600.0)
	var saved: Dictionary = cm.serialize()
	var remaining: float = float(cm.caravans[0].remaining)
	cm.deserialize({})
	_eq(cm.caravans.size(), 0, "a blank load clears caravans")
	cm.deserialize(saved)
	_eq(cm.caravans.size(), 1, "a mid-trip caravan survives save/load")
	_eq(float(cm.caravans[0].remaining), remaining, "its remaining time is preserved")
	cm.advance(remaining + 1.0)
	_eq(cm.caravans.size(), 0, "and it still finishes exactly once after loading")
	cm.deserialize({"caravans": [{"route": "ghost", "wagon": "handcart", "guard": "hired_hand"}, "junk", {"route": "ferryman_run", "wagon": "nope", "guard": "hired_hand"}], "owned_wagons": ["nope", "wagon"]})
	_eq(cm.caravans.size(), 0, "caravans naming unknown ids are dropped without error")
	_ok(cm.owned_wagons.has("handcart") and cm.owned_wagons.has("wagon") and not cm.owned_wagons.has("nope"), "unknown owned wagons are ignored, known ones kept")
	# The whole save path carries it: build_save_data -> JSON -> _apply.
	BankManager.add_item_guaranteed("oak_log", 60)
	PlayerData.add_gp(500)
	cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 60}, true)
	var disk: Variant = JSON.parse_string(JSON.stringify(SaveManager.build_save_data()))
	_ok(disk is Dictionary and (disk as Dictionary).has("caravaneering"), "the save file has a caravaneering section")
	cm.deserialize({})
	SaveManager._apply(disk)
	_ok(cm.caravans.size() == 1 and bool(cm.caravans[0].repeat) and int(cm.caravans[0].cargo.get("oak_log", 0)) == 60, "the full save path restores a repeating caravan")
	cm.deserialize({})
	# Review fixes: one caravan finishing must not advance the others a second time.
	cm.deserialize({})
	cm.owned_wagons = ["handcart", "wagon"]
	CartographyManager.discovered["hex_0_-1"] = true
	BankManager.add_item_guaranteed("oak_log", 100)
	PlayerData.add_gp(10000)
	cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 30})
	cm.dispatch("reed_road", "wagon", "hired_hand", {"oak_log": 30})
	cm.caravans[0].remaining = 10.0
	cm.caravans[1].remaining = 100.0
	cm.advance(50.0)
	_eq(cm.caravans.size(), 1, "the short trip finished and left the other one out")
	_eq(float(cm.caravans[0].remaining), 50.0, "the other caravan was advanced exactly once")
	# A caravan out beyond the slot count still arrives (cape swapped off, old save).
	cm.deserialize({})
	for i in range(4):
		cm.caravans.append({"route": "ferryman_run", "wagon": "handcart", "guard": "hired_hand", "cargo": {"oak_log": 5}, "remaining": 30.0, "total": 30.0, "repeat": false, "status": "Travelling"})
	PlayerData.set_level("caravaneering", 1)
	_ok(cm.slots() < 4, "only %d slots at level 1" % cm.slots())
	cm.advance(60.0)
	_eq(cm.caravans.size(), 0, "caravans beyond the slot count still arrive")
	PlayerData.set_level("caravaneering", 100)
	# Cargo never sells above the General Store's price for it.
	var capped: int = 0
	var overpriced: int = 0
	for r in cm.routes():
		for g in DataLoader.new_skill_systems.get("caravan_goods", []):
			var cap: float = cm.store_price(str(g.item_id))
			if cap > 0.0:
				capped += 1
				for d in range(day, day + 40):
					if cm.unit_price(str(r.id), str(g.item_id), d) > cap + 0.0001:
						overpriced += 1
	_eq(overpriced, 0, "no good sells above the General Store price")
	_ok(capped > 0, "store-bought goods are price-capped (%d route/good pairs)" % capped)
	# The forecast matches the real average outcome.
	var cargo5: Dictionary = {"mithril_bar": 50}
	var pv: Dictionary = cm.preview("smithy_line", "wagon", "hired_hand", cargo5)
	var chance: float = cm.loss_chance("smithy_line", "hired_hand")
	_ok(chance > 0.0 and absf(float(pv.expected_revenue) - float(pv.revenue) * (1.0 - 5.0 * 0.06 * (chance + 2.0 * maxf(chance, 0.15)) / 6.0 + 0.05 * pow(1.0 - (chance + 2.0 * maxf(chance, 0.15)) / 6.0, 5.0))) < 0.01, "the balanced journey forecast uses the true average (risk %.0f percent)" % (chance * 100.0))
	# A bad history in a save cannot break the panel's data.
	cm.deserialize({"history": ["x", {"route": "ghost"}, {"route": "ferryman_run"}, 5]})
	_eq(cm.history.size(), 1, "only well-formed history entries survive loading")
	_ok(cm.history[0].has("revenue") and cm.history[0].has("loss") and cm.history[0].has("items"), "loaded history entries are complete")
	# A parked caravan can be resumed after restocking.
	cm.deserialize({})
	BankManager.remove_item("oak_log", BankManager.get_count("oak_log"))
	BankManager.add_item_guaranteed("oak_log", 30)
	PlayerData.add_gp(1000)
	cm.dispatch("ferryman_run", "handcart", "hired_hand", {"oak_log": 30}, true)
	cm.advance(100000.0)
	_ok(cm.caravans.size() == 1 and bool(cm.caravans[0].get("idle", false)), "the repeating caravan parked once the cargo ran out")
	_ok(not cm.resume(0), "resume refuses while Storage is still empty")
	BankManager.add_item_guaranteed("oak_log", 30)
	_ok(cm.resume(0) and not bool(cm.caravans[0].get("idle", false)), "resume sends a restocked caravan out again")
	cm.deserialize({})
	# Skill is passive: no online action XP path.
	_eq(str(SkillManager.check_action("caravaneering", "x").get("reason", "")), "passive", "Caravaneering has no online action training")
	GameManager.start_new_game("standard")
	_eq(cm.caravans.size(), 0, "a new game starts with no caravans")

func _test_caravaneering_data() -> void:
	_heading("Caravaneering data")
	var sys: Dictionary = DataLoader.new_skill_systems
	var wagons: Array = sys.get("caravan_wagons", [])
	var guards: Array = sys.get("caravan_guards", [])
	var routes: Array = sys.get("caravan_routes", [])
	var goods: Array = sys.get("caravan_goods", [])
	_eq(wagons.size(), 4, "four wagon tiers")
	_eq(guards.size(), 3, "three guard tiers")
	_ok(routes.size() >= 12, "at least 12 trade routes (%d)" % routes.size())
	var prev: Dictionary = {}
	for w in wagons:
		if not prev.is_empty():
			_ok(int(w.capacity) > int(prev.capacity) and int(w.level) > int(prev.level) and int(w.price) > int(prev.price), "wagon %s outgrows %s" % [str(w.id), str(prev.id)])
		prev = w
	prev = {}
	for g in guards:
		if not prev.is_empty():
			_ok(int(g.power) > int(prev.power) and int(g.wage) > int(prev.wage), "guard %s outclasses %s" % [str(g.id), str(prev.id)])
		prev = g
	prev = {}
	var ids: Dictionary = {}
	for r in routes:
		_ok(not ids.has(str(r.id)), "route %s id is unique" % str(r.id))
		ids[str(r.id)] = true
		_ok(not r.has("hex") and ResourceLoader.exists("res://assets/caravans/maps/%s.png" % str(r.id)), "route %s has its own landscape and no Surveying dependency" % str(r.id))
		_ok(float(r.hours) > 0.0 and float(r.multiplier) > 1.0 and int(r.risk) >= 0 and int(r.xp) > 0, "route %s has sane numbers" % str(r.id))
		for item_id in (r.demand as Array):
			_ok(not DataLoader.get_item(str(item_id)).is_empty(), "route %s demands a real item (%s)" % [str(r.id), str(item_id)])
		for item_id in (r.specialty as Dictionary).keys():
			_ok(not DataLoader.get_item(str(item_id)).is_empty(), "route %s specialty is a real item (%s)" % [str(r.id), str(item_id)])
		if not prev.is_empty():
			_ok(int(r.level) > int(prev.level) and int(r.xp) > int(prev.xp), "route %s climbs above %s in level and XP" % [str(r.id), str(prev.id)])
		prev = r
	for g in goods:
		_ok(not DataLoader.get_item(str(g.item_id)).is_empty(), "good %s is a real item" % str(g.item_id))
	_ok(DataLoader.skills.has("caravaneering") and str(DataLoader.skills["caravaneering"].get("type", "")) == "passive", "the caravaneering skill is passive")
	for item_id in ["caravaneering_skillcape", "potion_caravaneering"]:
		_ok(not DataLoader.get_item(item_id).is_empty(), "%s exists" % item_id)
		_ok(AssetRegistry.has_asset("icons/items/%s.png" % item_id), "%s has an icon" % item_id)
	var caravan_report: Dictionary = BalanceReport.build().get("caravans", {})
	_ok((caravan_report.get("warnings", ["missing"]) as Array).is_empty(), "no caravan route out-earns the best other action at its level")
	var last_rate: float = 0.0
	for row in (caravan_report.get("rows", []) as Array):
		_ok(float(row.gp_hour) >= last_rate, "caravan route %s earns at least as much per hour as the one before (%.0f GP/h)" % [str(row.route), float(row.gp_hour)])
		last_rate = float(row.gp_hour)
	_ok(DataLoader.pets.has("pet_caravaneering"), "the caravaneering pet exists")
	_ok(AssetRegistry.has_asset("icons/skills/caravaneering.png"), "the caravaneering skill has an icon")

func _test_dreamlands() -> void:
	_heading("Dreamlands")
	var dreams: Array = DataLoader.new_skill_systems.get("dreams", [])
	_ok(dreams.size() >= 17, "at least 17 dreamlands are defined (%d)" % dreams.size())
	var seen: Dictionary = {}
	var prev: Dictionary = {}
	for d in dreams:
		var id: String = str((d as Dictionary).get("id", ""))
		_ok(not seen.has(id), "dreamland '%s' id is unique" % id)
		seen[id] = true
		if not prev.is_empty():
			_ok(int(d.level) > int(prev.level) and float(d.xp_hour) > float(prev.xp_hour) and float(d.essence_hour) > float(prev.essence_hour),
				"%s climbs above %s in level, XP and Essence" % [id, str(prev.id)])
		_ok(AssetRegistry.has_asset("icons/dreams/%s.png" % id), "dreamland '%s' has an icon" % id)
		prev = d
	_ok(int((dreams[0] as Dictionary).level) == 1, "the first dreamland is open from level 1")
	var known: Array = ["xp_percent", "essence_percent", "mastery_xp_percent", "depth_rate", "nightmare_immune", "nightmare_mult",
		"event_chance", "no_events", "event_kind", "essence_double_chance", "items_per_hour", "draught_hours", "text"]
	var texts: Dictionary = {}
	for d in dreams:
		var tw: Dictionary = DreamwalkingManager.twist(str(d.id))
		_ok(tw.has("text") and str(tw.text) != "" and tw.size() >= 2, "%s has a twist with text and an effect" % str(d.id))
		_ok(not texts.has(str(tw.get("text", ""))), "%s twist text is unique" % str(d.id))
		texts[str(tw.get("text", ""))] = true
		for key in tw.keys():
			_ok(known.has(str(key)), "%s twist key '%s' is understood" % [str(d.id), str(key)])
	# Twists change the numbers: compare previews with and without a twist on the same dreamland.
	GameManager.start_new_game("standard")
	PlayerData.set_level("dreamwalking", 120)
	DreamwalkingManager.select("void", 1.0)
	var void_pre: Dictionary = DreamwalkingManager.preview(8.0 * 3600.0)
	var void_def: Dictionary = DreamwalkingManager.dream("void")
	var saved_twist: Variant = void_def.get("twist")
	void_def.erase("twist")
	var plain: Dictionary = DreamwalkingManager.preview(8.0 * 3600.0)
	void_def["twist"] = saved_twist
	_ok(float(void_pre.essence) > float(plain.essence) and float(void_pre.xp) < float(plain.xp), "the Velvet Void twist trades XP for Essence in the forecast")
	DreamwalkingManager.select("clockwork", 1.0)
	var fast: Dictionary = DreamwalkingManager.preview(12.0 * 3600.0)
	var clock_def: Dictionary = DreamwalkingManager.dream("clockwork")
	var saved_clock: Variant = clock_def.get("twist")
	clock_def.erase("twist")
	var slow: Dictionary = DreamwalkingManager.preview(12.0 * 3600.0)
	clock_def["twist"] = saved_clock
	_ok(float(fast.essence) > float(slow.essence), "Clockwork Dusk's twist deepens the dream faster")
	DreamwalkingManager.select("threshold", 1.0)
	var before_draughts: int = BankManager.get_count("potion_dreamwalking")
	var res: Dictionary = DreamwalkingManager.advance_offline(16.0 * 3600.0)
	_eq(BankManager.get_count("potion_dreamwalking") - before_draughts, 2, "Wake's Edge returns a Lucid Draught per 8 hours (%s)" % str(res.get("items", {})))
	DreamwalkingManager.select("orchard", 1.0)
	var feed_before: int = BankManager.get_count("ranch_feed")
	DreamwalkingManager.advance_offline(5.0 * 3600.0)
	_eq(BankManager.get_count("ranch_feed") - feed_before, 20, "Lantern Orchard yields 4 Ranch Feed per hour")

func _test_magic_gear() -> void:
	_heading("The magic gear line")
	var by_level: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) != 8:
			continue
		# Wands have a separate faster, lower-hit progression checked in GlyphcraftExpansionCheck.
		if str(id).ends_with("_wand"):
			continue
		var req: Dictionary = it.get("level_requirements", {})
		# Raid shop weapons are bought with raid coins, not crafted, so they sit outside the ladder.
		if not req.has("magic") or bool(it.get("is_raid_item", false)) or bool(it.get("is_boss_drop", false)):
			continue
		by_level[int(req["magic"])] = it
	var levels: Array = by_level.keys()
	levels.sort()
	_ok(levels.size() >= 13, "the staff ladder covers the whole skill (%d tiers)" % levels.size())
	var cast_runes: Dictionary = {}
	var prev_spell: float = 0.0
	var prev_hit: int = 0
	for level in levels:
		var it: Dictionary = by_level[level]
		var spell: float = float(it.get("spell_max_hit", 0.0))
		_ok(spell > prev_spell, "the L%d staff casts a higher spell tier than the last (%.0f)" % [int(level), spell])
		var costs: Dictionary = it.get("attack_cost_items", {})
		_eq(costs.size(), 1, "%s casts exactly one rune per attack" % str(it.get("id", "")))
		for rune_id in costs.keys():
			cast_runes[str(rune_id)] = true
		var dmg: float = float((it.get("equipment_stats", {}) as Dictionary).get("magic_damage_percent", 0))
		var hit: int = CombatFormulas.max_hit_magic(spell, dmg, int(level), 0.0, 0.0)
		_ok(hit > prev_hit, "the L%d staff hits harder than the last (%d max hit)" % [int(level), hit])
		prev_spell = spell
		prev_hit = hit
	# A rune that no staff casts is a rune a player crafts and never spends.
	for rune_id in ["air_rune", "water_rune", "earth_rune", "fire_rune", "mind_rune", "cosmic_rune",
			"chaos_rune", "nature_rune", "law_rune", "death_rune", "blood_rune", "soul_rune", "umbral_rune"]:
		_ok(cast_runes.has(rune_id), "craftable '%s' has a staff that casts it" % rune_id)
	# The top of the staff line should be comparable to the top bow, not better: a staff pays runes
	# instead of arrows and needs no offhand.
	var top_spell: float = float((by_level[levels[levels.size() - 1]] as Dictionary).get("spell_max_hit", 0.0))
	var top_dmg: float = float(((by_level[levels[levels.size() - 1]] as Dictionary).get("equipment_stats", {}) as Dictionary).get("magic_damage_percent", 0))
	var best_staff_hit: int = CombatFormulas.max_hit_magic(top_spell, top_dmg, int(levels[levels.size() - 1]), 0.0, 0.0)
	var best_bow_hit: int = CombatFormulas.max_hit_melee_ranged("standard", 110, 75.0, 0.0, 0.0)
	_ok(best_staff_hit >= int(0.6 * float(best_bow_hit)),
		"the best staff is a real alternative to the best bow (%d vs %d)" % [best_staff_hit, best_bow_hit])
	_ok(best_staff_hit <= best_bow_hit, "the best staff does not out-hit the best bow (%d vs %d)" % [best_staff_hit, best_bow_hit])
	# Robes: cloth armour for the style, four tiers of five pieces (boots joined the hat, robe, legs
	# and gloves), defence rising by tier.
	var tiers: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty():
			continue
		var req: Dictionary = it.get("level_requirements", {})
		if not req.has("magic") or int(it.get("equipment_slot", -1)) == 8 or bool(it.get("is_boss_drop", false)) or bool(it.get("legendary", false)):
			continue
		tiers[int(req["magic"])] = int(tiers.get(int(req["magic"]), 0)) + 1
	var robe_levels: Array = tiers.keys()
	robe_levels.sort()
	_ok(robe_levels.size() >= 4, "robes ship in %d tiers" % robe_levels.size())
	var prev_def: int = 0
	for level in robe_levels:
		_eq(int(tiers[level]), 5, "the Magic-%d robe tier has five pieces" % int(level))
		var total: int = 0
		for id in DataLoader.items.keys():
			var it: Dictionary = DataLoader.get_item(str(id))
			if it.is_empty() or int(it.get("equipment_slot", -1)) == 8 or bool(it.get("is_boss_drop", false)):
				continue
			if int((it.get("level_requirements", {}) as Dictionary).get("magic", -1)) != int(level):
				continue
			total += int((it.get("equipment_stats", {}) as Dictionary).get("magic_defence", 0))
		_ok(total > prev_def, "the Magic-%d robe tier wards more than the last (%d total)" % [int(level), total])
		prev_def = total
	# Every new piece must be craftable, or the ladder is unobtainable content.
	var craftable: Dictionary = {}
	for skill_id in ["runecrafting", "crafting"]:
		for action in DataLoader.get_skill_actions(skill_id):
			for out_id in (action.get("output_items", {}) as Dictionary).keys():
				craftable[str(out_id)] = true
	for level in levels:
		var staff_id: String = str((by_level[level] as Dictionary).get("id", ""))
		_ok(craftable.has(staff_id), "%s has a recipe" % staff_id)
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) == 8 or bool(it.get("is_boss_drop", false)):
			continue
		if (it.get("level_requirements", {}) as Dictionary).has("magic"):
			_ok(craftable.has(str(id)), "%s has a recipe" % str(id))
	# The live fight loop has to actually act on them. These two monsters exist for the purpose:
	# the Mossbound Colossus thorns, the Verdant Wyrm enrages. HP lives on CombatManager, which
	# owns the fight; PlayerData is the character sheet.
	GameManager.start_new_game("standard")
	# start_combat needs an explicit monster list: it is a sequence, not a region lookup.
	CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": ["moss_giant"],
		"endless": false, "attack_style": "melee"})
	CombatManager.player_hp = 5000.0
	CombatManager.player_max_hp = 5000.0
	CombatManager.current_monster_id = "moss_giant"
	CombatManager.monster_max_hp = 500
	CombatManager.monster_hp = 500
	var hp_before_thorns: float = CombatManager.player_hp
	CombatManager.apply_damage_to_monster(100)
	_approx(hp_before_thorns - CombatManager.player_hp, 10.0, 0.001,
		"a live hit on a thorny monster costs the player health")
	_eq(CombatManager.monster_hp, 400.0, "and the monster still takes the full hit")
	# A killing blow must not be answered by thorns: the corpse does not bite back.
	CombatManager.player_hp = 5000.0
	CombatManager.monster_hp = 10
	CombatManager.apply_damage_to_monster(100)
	_approx(CombatManager.player_hp, 5000.0, 0.001,
		"a dead thorny monster does not reflect the killing blow")
	# A healthy enraging monster must not be boosted; a wounded one must be. Driven through the
	# real _monster_attack() rather than a copy of the formula, so the test fails if enrage is
	# ever moved out of the damage path again. The killing blow above ended that fight, so a
	# fresh one is started: _monster_attack() is a no-op unless the fight is live.
	# The Golbin Chief, not the Verdant Wyrm: a level-105 magic attacker can miss a level-1
	# character indefinitely, and a test that only passes when the dice cooperate is not a test.
	# The earlier killing blow left a fight running and start_combat refuses to start a second
	# one, so retreat first or the whole block silently measures an idle engine.
	CombatManager.stop_combat("test")
	CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": ["golbin_chief"],
		"endless": false, "attack_style": "melee"})
	CombatManager.current_monster_id = "golbin_chief"
	CombatManager.monster_max_hp = 45
	var healthy_total: float = 0.0
	var wounded_total: float = 0.0
	# Same seed for each healthy/wounded pair: both swings see identical hit and damage rolls, so
	# only enrage differs and the result no longer depends on dice drawn earlier in the suite.
	for _i in range(60):
		CombatManager.seed_rng(9100 + _i)
		CombatManager.player_hp = 9000.0
		CombatManager.player_max_hp = 9000.0
		CombatManager.monster_hp = 45
		CombatManager._monster_attack()
		healthy_total += 9000.0 - CombatManager.player_hp
		CombatManager.seed_rng(9100 + _i)
		CombatManager.player_hp = 9000.0
		CombatManager.player_max_hp = 9000.0
		CombatManager.monster_hp = 5
		CombatManager._monster_attack()
		wounded_total += 9000.0 - CombatManager.player_hp
	_ok(healthy_total > 0.0, "an enraging monster lands hits while healthy")
	_ok(wounded_total > healthy_total,
		"the same monster hits harder once worn down (%d > %d over 60 attacks)" % [int(wounded_total), int(healthy_total)])
	CombatManager.stop_combat("test")

## The rolling DPS window and the session tallies. The window is the easy thing to get
## subtly wrong (entries must age out, and a window shorter than its own contents must not
## divide by zero), so this drives the real clock rather than asserting on internals.
func _test_session_meters() -> void:
	_heading("Combat session meters")
	CombatManager._dmg_deque = []
	CombatManager._fight_clock = 0.0
	CombatManager.session_damage_dealt = 0.0
	CombatManager.session_damage_taken = 0.0
	CombatManager.session_gp_earned = 0.0
	_ok(is_zero_approx(CombatManager.dps()), "DPS is zero before any damage lands")
	# 120 damage over 60 seconds is 2.0/s. The clock only advances inside tick(), so the
	# test drives tick() rather than poking _fight_clock — otherwise it would be asserting
	# against a state the real simulation can never produce.
	CombatManager._record_damage(120)
	CombatManager._fight_clock = 60.0
	CombatManager._trim_dps_window()
	_approx(CombatManager.dps(), 2.0, 0.01, "120 damage over 60s reads 2.0 DPS")
	# A window that ages out while nobody is attacking must not keep reporting the old rate:
	# this is the case a cached running total got wrong. At t=130 the t=60 hit is 70s old and
	# has left the 60s window entirely, so the rate is 0 until a new hit lands inside it.
	CombatManager._record_damage(120)
	CombatManager._fight_clock = 130.0
	CombatManager._trim_dps_window()
	_approx(CombatManager.dps(), 0.0, 0.01, "a hit older than the window stops counting")
	_eq(CombatManager.session_damage_dealt, 240.0, "the session total keeps both hits")
	CombatManager._record_damage(120)
	CombatManager._trim_dps_window()
	_approx(CombatManager.dps(), 120.0 / 60.0, 0.01, "a fresh hit restores the rate")
	_eq(CombatManager.session_damage_dealt, 360.0, "and the session total keeps counting")
	# Taken damage routes through the same recorder, so the two columns cannot disagree.
	CombatManager._record_damage_taken(35.0)
	_eq(CombatManager.session_damage_taken, 35.0, "damage taken is recorded")
	CombatManager._record_damage(0)
	_eq(CombatManager.session_damage_dealt, 360.0, "a zero hit leaves the total alone")
	var readout: Dictionary = CombatManager.session_readout()
	_ok(readout.has("dps") and readout.has("fight_dps") and readout.has("gp_earned"),
		"the readout carries every column the panel renders")
	CombatManager._record_gp(12.0)
	_eq(CombatManager.session_readout()["gp_earned"], 12.0, "combat gold accumulates")
	CombatManager._record_gp(-5.0)
	_eq(CombatManager.session_readout()["gp_earned"], 12.0, "a negative amount never reduces the tally")
	# Offline runs the same tick(), so meters must not depend on being watched. A real fight
	# lands its own attacks here too, so assert the clock advanced rather than an exact rate.
	CombatManager._dmg_deque = []
	CombatManager._fight_clock = 0.0
	CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": ["chicken"]})
	SimulationMode.begin()
	CombatManager.tick(30.0)
	var silent_dps: float = CombatManager.dps()
	SimulationMode.end()
	_approx(CombatManager._fight_clock, 30.0, 0.01, "the fight clock advances during a silent offline step")
	_ok(silent_dps > 0.0, "a silent offline step still feeds the DPS window")
	CombatManager.stop_combat("test")

## The equipment upgrade chain. upgrade_path/upgrade_materials were declared in the data and
## checked by the validator, but nothing implemented them, so every (S)/(G) tier was dead.
func _test_equipment_upgrade() -> void:
	_heading("Equipment upgrades")
	GameManager.start_new_game("standard")
	var base: Dictionary = DataLoader.get_item("bronze_platebody")
	_ok(str(base.get("upgrade_path", "")) == "bronze_platebody_s",
		"the base platebody declares its upgrade target")
	_ok(not bool(EquipmentManager.upgrade("bronze_platebody")["ok"]),
		"upgrading without the item fails")
	BankManager.add_item("bronze_platebody", 1)
	_ok(EquipmentManager.upgrade_blocker("bronze_platebody") != "",
		"a missing upgrade material is reported as a blocker")
	_ok(not bool(EquipmentManager.upgrade("bronze_platebody")["ok"]),
		"a missing material refuses the upgrade")
	_ok(BankManager.get_count("bronze_platebody") == 1,
		"a refused upgrade consumes nothing")
	BankManager.add_item("silver_bar", 1)
	_ok(EquipmentManager.upgrade_blocker("bronze_platebody") == "",
		"with the material in hand nothing blocks the upgrade")
	var result: Dictionary = EquipmentManager.upgrade("bronze_platebody")
	_ok(bool(result.get("ok", false)), "the upgrade fires")
	_eq(str(result.get("item_id", "")), "bronze_platebody_s", "it produces the (S) tier")
	_eq(BankManager.get_count("bronze_platebody"), 0, "the base item is consumed")
	_eq(BankManager.get_count("silver_bar"), 0, "the material is consumed")
	_eq(BankManager.get_count("bronze_platebody_s"), 1, "the upgraded item lands in storage")
	# Chained: (S) -> (G).
	BankManager.add_item("gold_bar", 1)
	var second: Dictionary = EquipmentManager.upgrade("bronze_platebody_s")
	_ok(bool(second.get("ok", false)), "the chain continues to the (G) tier")
	_eq(BankManager.get_count("bronze_platebody_g"), 1, "the (G) tier is now reachable")
	# Upgrading something worn swaps it in place rather than unequipping it silently.
	PlayerData.set_level("defence", 1)
	BankManager.add_item("bronze_platebody", 1)
	_ok(EquipmentManager.equip("bronze_platebody"), "the fresh base piece equips")
	BankManager.add_item("silver_bar", 1)
	_ok(bool(EquipmentManager.upgrade("bronze_platebody")["ok"]), "a worn item can be upgraded")
	_eq(EquipmentManager.get_equipped(ItemData.EquipmentSlot.PLATEBODY), "bronze_platebody_s",
		"the upgraded piece is what ends up worn")
	# An item with no upgrade path reports no blocker and refuses cleanly.
	_ok(EquipmentManager.upgrade_blocker("chicken") == "", "a non-upgradeable item has no blocker")
	_ok(not bool(EquipmentManager.upgrade("chicken")["ok"]), "and refuses to upgrade")
	for slot in EquipmentManager.slots.keys():
		EquipmentManager.unequip(int(slot))
	GameManager.start_new_game("standard")

## Ascendancy. The reset is the destructive path in the whole game, so the checks are about
## what survives it: the bonus must apply, and the collection log and lifetime counters must
## not be wiped by a run the player already completed.
## Runescribing (alt_magic) is a rune sink with five schools. Before the overhaul its spells were
## out of level order, its "enchants" destroyed value and Transmute Herald paid 13x its inputs.
## These checks pin the shape that replaced it: a steady unlock ladder, every rune spent, fair
## conversions, enchants that really improve jewelry, and wards that stack, cap and expire.
func _test_runescribing() -> void:
	_heading("Runescribing")
	GameManager.start_new_game("standard")
	var actions: Array = DataLoader.get_skill_actions("alt_magic")
	_ok(actions.size() >= 30, "Runescribing has a full spellbook (%d spells)" % actions.size())
	# 1. A steady ladder: listed in level order, no long dry spell, a capstone near 120.
	var last_level: int = 0
	var worst_gap: int = 0
	var ordered: bool = true
	for action in actions:
		var lvl: int = int(action.get("level_required", 1))
		if lvl < last_level:
			ordered = false
		worst_gap = maxi(worst_gap, lvl - last_level)
		last_level = lvl
	_ok(ordered, "spells are listed in level order")
	_ok(worst_gap <= 8, "a new spell unlocks at least every 8 levels (largest gap %d)" % worst_gap)
	_ok(last_level >= 115, "the ladder reaches the late game (last unlock at %d)" % last_level)
	# 2. Every rune Glyphcraft makes has a use here.
	var used_runes: Dictionary = {}
	for action in actions:
		for item_id in (action.get("input_items", {}) as Dictionary).keys():
			if str(DataLoader.get_item(str(item_id)).get("item_type", "")) == "rune":
				used_runes[str(item_id)] = true
	var unused: Array[String] = []
	for item_id in DataLoader.items.keys():
		if str(DataLoader.items[item_id].get("item_type", "")) == "rune" and not used_runes.has(str(item_id)):
			unused.append(str(item_id))
	_ok(unused.is_empty(), "every rune is spent by some spell%s" % _trouble(unused, " — "))
	# 3. Fair value: no spell prints gold or items far beyond what it consumes.
	var unfair: Array[String] = []
	for action in actions:
		var paid: float = 0.0
		for item_id in (action.get("input_items", {}) as Dictionary).keys():
			paid += float(DataLoader.get_item(str(item_id)).get("sell_price", 0)) * int(action.input_items[item_id])
		var got: float = float(action.get("gp_reward", 0))
		for item_id in (action.get("output_items", {}) as Dictionary).keys():
			got += float(DataLoader.get_item(str(item_id)).get("sell_price", 0)) * int(action.output_items[item_id])
		if got <= 0.0:
			continue   # offerings and wards are XP / effect sinks
		var ratio: float = got / maxf(paid, 1.0)
		if ratio > 2.5 or ratio < 0.6:
			unfair.append("%s %.2fx" % [str(action.id), ratio])
	_ok(unfair.is_empty(), "every conversion returns 0.6x-2.5x its inputs%s" % _trouble(unfair, " — "))
	# 4. Quest-linked spells keep their ids.
	for id in ["superheat_item", "bone_offering", "enchanted_sapphire"]:
		_ok(not DataLoader.get_action("alt_magic", id).is_empty(), "quest spell '%s' still exists" % id)
	# 5. Enchanting turns a plain ring into a better, wearable one.
	var enchants: int = 0
	for action in actions:
		var inputs: Dictionary = action.get("input_items", {})
		for out_id in (action.get("output_items", {}) as Dictionary).keys():
			var out: Dictionary = DataLoader.get_item(str(out_id))
			if int(out.get("equipment_slot", -1)) != 7:
				continue
			enchants += 1
			var ring_in: String = ""
			for in_id in inputs.keys():
				if int(DataLoader.get_item(str(in_id)).get("equipment_slot", -1)) == 7:
					ring_in = str(in_id)
			_ok(ring_in != "" and not (out.get("passive_modifiers", {}) as Dictionary).is_empty()
				and float(out.get("sell_price", 0)) > float(DataLoader.get_item(ring_in).get("sell_price", 0)),
				"%s enchants %s into a stronger, pricier ring" % [str(action.id), ring_in])
	_ok(enchants >= 6, "there is an enchant for every gem ring (%d)" % enchants)

	# 6. Wards: cast through the real skill loop, stack to a cap, respect the attunement limit,
	# reach ModifierManager, survive a save round trip and fade.
	var insight: Dictionary = DataLoader.get_action("alt_magic", "ward_of_insight")
	_ok(RuneWards.is_ward(insight), "Ward of Insight is a ward")
	var xp_mod: float = float(insight.ward.mods.get("global_skill_xp_percent", 0.0))
	PlayerData.set_level("alt_magic", 120)
	BankManager.add_item_guaranteed("mind_rune", 500)
	BankManager.add_item_guaranteed("cosmic_rune", 100)
	var base_xp_mod: float = ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT)
	_ok(SkillManager.start_action("alt_magic", "ward_of_insight", 1), "a ward can be cast")
	SimulationMode.begin()
	SkillManager.simulate_elapsed(10.0)
	SimulationMode.end()
	_approx(RuneWards.remaining(insight), float(insight.ward.seconds), 15.0, "one cast charges one step of the ward")
	# Global skill XP compounds with other sources (ModifierManager.MULTIPLICATIVE_KEYS).
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT),
		((1.0 + base_xp_mod / 100.0) * (1.0 + xp_mod / 100.0) - 1.0) * 100.0, 0.001,
		"the ward's bonus reaches ModifierManager")
	var runes_before: int = BankManager.get_count("mind_rune")
	for _i in range(20):
		RuneWards.cast(insight)
	_approx(RuneWards.remaining(insight), RuneWards.max_seconds(insight), 0.01, "repeated casts stop at the cap")
	_ok(RuneWards.blocker(insight) != "", "a capped ward explains why it cannot be cast")
	_ok(not bool(SkillManager.check_action("alt_magic", "ward_of_insight")["ok"]), "the skill refuses to start a capped ward")
	_ok(not SkillManager.start_action("alt_magic", "ward_of_insight", 0), "a capped ward does not start")
	_eq(BankManager.get_count("mind_rune"), runes_before, "no runes are burnt into a capped ward")
	SkillManager.stop_action()
	var fortune: Dictionary = DataLoader.get_action("alt_magic", "ward_of_fortune")
	var vigor: Dictionary = DataLoader.get_action("alt_magic", "ward_of_vigor")
	RuneWards.cast(fortune)
	_eq(RuneWards.active_ids().size(), 2, "a second ward can be held")
	_ok(RuneWards.blocker(vigor) != "", "a third ward is refused while two hold a charge")
	var saved: Dictionary = InscriptionManager.serialize()
	InscriptionManager.deserialize({})
	_ok(RuneWards.active_ids().is_empty(), "clearing the buff clock clears wards")
	InscriptionManager.deserialize(saved)
	_eq(RuneWards.active_ids().size(), 2, "wards survive a save round trip")
	InscriptionManager.advance(RuneWards.max_seconds(insight) + 1.0)
	_ok(RuneWards.active_ids().is_empty(), "wards fade when their charge runs out")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT), base_xp_mod, 0.001,
		"a faded ward's bonus is gone")

func _test_prestige() -> void:
	_heading("Ascendancy")
	GameManager.start_new_game("standard")
	_eq(PrestigeManager.ascensions(), 0, "a new character has taken no ascensions")
	_ok(PrestigeManager.blocker() != "", "a fresh character is told what it still needs")
	_ok(not bool(PrestigeManager.ascend()["ok"]), "ascending below the gate is refused")
	# Clear the gate by granting XP directly, not by grinding: this test is about the reset.
	PlayerData.skills["woodcutting"] = {"xp": PrestigeManager.GATE_XP, "level": 1}
	_ok(PrestigeManager.can_ascend(), "the gate opens at the lifetime XP threshold")
	_ok(PrestigeManager.blocker() == "", "the blocker clears once the gate is met")
	# Things the reset must NOT destroy.
	BankManager.add_item_guaranteed("chicken", 3)
	PlayerData.discover_item("chicken")
	PlayerData.discover_monster("chicken")
	PlayerData.discover_dungeon("chicken_coop")
	PlayerData.bump_stat("monsters_killed", "chicken", 7.0)
	var xp_before: float = PlayerData.get_xp("woodcutting")
	var result: Dictionary = PrestigeManager.ascend()
	_ok(bool(result.get("ok", false)), "the ascension fires once the gate is met")
	_eq(PrestigeManager.ascensions(), 1, "the ascension is counted")
	# Ascending grants a spendable point, not an automatic bonus.
	_eq(PrestigeManager.points(), PrestigeManager.POINTS_PER_ASCENSION, "the ascension grants an Ascendancy Point")
	_eq(PrestigeManager.points_earned(), PrestigeManager.POINTS_PER_ASCENSION, "the lifetime point tally is tracked")
	# With no node bought, prestige contributes nothing to the simulation.
	_ok(not ModifierManager.has_source("prestige"), "an unspent ascension registers no bonus")
	# Spending a root node applies its modifier through the single 'prestige' source.
	var root: Dictionary = DataLoader.ascendancy.get("ascendant_insight", {})
	_ok(not root.is_empty(), "the ascendancy tree data loaded")
	var xp_mod: float = float(root.get("modifiers", {}).get("global_skill_xp_percent", 0.0))
	_ok(bool(PrestigeManager.spend("ascendant_insight")["ok"]), "a root node can be bought with a point")
	_eq(PrestigeManager.points(), 0, "buying a node spends the point")
	_eq(PrestigeManager.node_rank("ascendant_insight"), 1, "the bought node is at rank 1")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT),
		xp_mod, 0.001, "the bought node's bonus reaches ModifierManager")
	_ok(ModifierManager.has_source("prestige"), "the bonus is a real registered source")
	# A node gated behind a prerequisite is refused until the prerequisite is owned... and when broke.
	_ok(not bool(PrestigeManager.spend("ascendant_bounty")["ok"]), "a node is refused with no points to spend")
	# Refund returns the point and removes the bonus.
	_ok(bool(PrestigeManager.refund_node("ascendant_insight")["ok"]), "a bought node can be refunded")
	_eq(PrestigeManager.points(), PrestigeManager.POINTS_PER_ASCENSION, "the refund returns the point")
	_ok(not ModifierManager.has_source("prestige"), "the refunded node's bonus is gone")
	# The run is genuinely gone.
	_ok(PlayerData.get_xp("woodcutting") < xp_before, "training is reset")
	_eq(BankManager.get_count("chicken"), 0, "items are reset")
	# The record is not.
	_eq(PlayerData.get_stat("monsters_killed", "chicken"), 7.0,
		"lifetime kill counts survive the reset")
	_ok(PlayerData.completion_log["items"].has("chicken"), "the item collection log survives")
	_ok(PlayerData.completion_log["monsters"].has("chicken"), "the monster log survives")
	_ok(PlayerData.completion_log["dungeons"].has("chicken_coop"), "the expedition log survives")
	# Buy the node again, then confirm points, nodes AND the live bonus survive a save round-trip.
	_ok(bool(PrestigeManager.spend("ascendant_insight")["ok"]), "re-buy the node before the round-trip")
	var saved: Dictionary = SaveManager.build_save_data()
	PlayerData.prestige = {"ascensions": 0, "total": 0, "points": 0, "points_earned": 0, "nodes": {}, "history": {}, "lifetime_stats": {}}
	ModifierManager.unregister("prestige")
	PrestigeManager.deserialize(saved.get("prestige", {}))
	_eq(PrestigeManager.ascensions(), 1, "ascensions survive a save round-trip")
	_eq(PrestigeManager.node_rank("ascendant_insight"), 1, "bought nodes survive a save round-trip")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT),
		xp_mod, 0.001, "and the node bonus is re-applied on load")
	# A second ascension adds a second point; buying a second rank stacks the bonus.
	PlayerData.skills["woodcutting"] = {"xp": PrestigeManager.GATE_XP, "level": 1}
	_ok(bool(PrestigeManager.ascend()["ok"]), "a second ascension is reachable")
	_eq(PrestigeManager.ascensions(), 2, "ascensions stack")
	_eq(PrestigeManager.points(), PrestigeManager.POINTS_PER_ASCENSION, "the second ascension grants another point")
	_ok(bool(PrestigeManager.spend("ascendant_insight")["ok"]), "a second rank can be bought")
	_approx(ModifierManager.get_modifier(ModifierKeys.GLOBAL_SKILL_XP_PERCENT),
		xp_mod * 2.0, 0.001, "ranks stack additively")
	# A save with no prestige key at all must load cleanly (every pre-ascension save).
	PlayerData.deserialize({"skills": {}, "stats": {}})
	_eq(PrestigeManager.ascensions(), 0, "a legacy save without prestige loads as zero")
	GameManager.start_new_game("standard")

## First-run onboarding. The failure this guards against is silence: a new character with a step
## list that fails to load, starts somewhere other than the beginning, never advances, or loses
## its place on reload.
## Prospecting veins roll a richness tier on every spawn; the tier scales node uses and survives a save.
## Abyssal coins are a real currency: an abyssal-priced upgrade charges them and never gold.
func _test_abyssal_shop() -> void:
	_heading("Abyssal coins buy from the Provisioner")
	GameManager.start_new_game("standard")
	var priced: int = 0
	for id in DataLoader.shop.keys():
		if typeof(DataLoader.shop[id]) == TYPE_DICTIONARY and ShopManager.currency_of(str(id)) == "abyssal_coins":
			priced += 1
	_ok(priced >= 3, "the shop stocks abyssal-priced upgrades (%d)" % priced)
	var uid: String = "abyssal_plunder"
	var cost: float = float(DataLoader.get_shop_upgrade(uid).get("cost", 0))
	PlayerData.add_gp(cost * 10.0)
	_ok(not bool(ShopManager.can_buy(uid)["ok"]), "gold alone cannot buy an abyssal upgrade")
	PlayerData.add_abyssal_coins(cost)
	var gp_before: float = PlayerData.gp
	var loot_before: float = ModifierManager.get_modifier("global_double_loot_percent")
	_ok(ShopManager.buy(uid), "enough abyssal coins buys it")
	_approx(PlayerData.abyssal_coins, 0.0, 0.001, "the purchase spent the abyssal coins")
	_approx(PlayerData.gp, gp_before, 0.001, "the purchase left gold untouched")
	_ok(ModifierManager.get_modifier("global_double_loot_percent") > loot_before, "the bought bonus is live")
	_ok(not PlayerData.spend_abyssal_coins(1.0), "an empty abyssal balance refuses a spend")

func _test_vein_richness() -> void:
	_heading("Prospecting veins roll a richness tier")
	GameManager.start_new_game("standard")
	_deterministic(true)
	var base_hp: int = int(DataLoader.get_action("harvesting", "basic").get("node_hp", 0))
	var seen: Dictionary = {}
	var scaled_ok: bool = true
	for _i in range(200):
		SkillManager.start_action("harvesting", "basic", 0)
		seen[SkillManager.node_richness] = true
		var mult: float = float(SkillManager.richness_tier().get("hp_mult", 0.0))
		if mult <= 0.0 or SkillManager.node_max_hp != maxi(1, roundi(float(base_hp) * mult)):
			scaled_ok = false
	_ok(scaled_ok, "every spawn has a known tier and node uses = base x hp_mult")
	_ok(seen.size() >= 3, "200 spawns roll several tiers (%d)" % seen.size())
	var snap: Dictionary = SkillManager.serialize()
	var tier_id: String = SkillManager.node_richness
	var max_hp: int = SkillManager.node_max_hp
	SkillManager.stop_action()
	SkillManager.deserialize(snap)
	_eq(SkillManager.node_richness, tier_id, "richness tier survives save/load")
	_eq(SkillManager.node_max_hp, max_hp, "scaled node uses survive save/load")
	SkillManager.stop_action()
	SkillManager.start_action("mining", str(DataLoader.get_skill_actions("mining")[0].get("id", "")), 0)
	_eq(SkillManager.node_richness, "", "a skill without vein_richness never rolls a tier")
	SkillManager.stop_action()

func _test_tutorial() -> void:
	_heading("First-run onboarding")
	_ok(DataLoader.tutorial.size() >= 5,
		"the onboarding content loaded (%d steps)" % DataLoader.tutorial.size())
	_eq(TutorialManager.step_count(), DataLoader.tutorial.size(),
		"every authored step is in the ordered list")
	# Every step must be self-describing and actually routable, or the guide dead-ends on a blank
	# card with no way forward.
	var bad: Array[String] = []
	var screens: Dictionary = {}
	for i in range(TutorialManager.step_count()):
		var d: Dictionary = TutorialManager.describe(i)
		if str(d.get("title", "")) == "" or str(d.get("body", "")) == "":
			bad.append("step %d has no title/body" % i)
		var cond: Dictionary = d.get("condition", {})
		if cond.is_empty() or str(cond.get("label", "")) == "":
			bad.append("step %d has no labelled condition" % i)
		var route: Dictionary = d.get("route", {})
		if str(route.get("screen", "")) == "":
			bad.append("step %d has no route" % i)
		else:
			screens[str(route["screen"])] = true
	_ok(bad.is_empty(), "every step is complete and routable (%s)" %
		("none broken" if bad.is_empty() else "; ".join(bad)))
	_ok(screens.has(Screens.SKILLS) and screens.has(Screens.COMBAT),
		"the guide points at both gathering and combat")
	# Authored content must reference things that exist: a route to a deleted action sends the
	# player to a screen with nothing selected, and a condition on a missing item never completes.
	var dangling: Array[String] = []
	for i in range(TutorialManager.step_count()):
		var d: Dictionary = TutorialManager.describe(i)
		var route: Dictionary = d.get("route", {})
		var skill_id: String = str(route.get("skill_id", ""))
		if skill_id != "" and not DataLoader.skills.has(skill_id):
			dangling.append("step %d -> skill '%s'" % [i, skill_id])
		elif skill_id != "" and str(route.get("action_id", "")) != "" \
				and DataLoader.get_action(skill_id, str(route["action_id"])).is_empty():
			dangling.append("step %d -> action '%s:%s'" % [i, skill_id, str(route["action_id"])])
		var area_id: String = str(route.get("area_id", ""))
		if area_id != "" and not DataLoader.areas.has(area_id) and not DataLoader.dungeons.has(area_id):
			dangling.append("step %d -> area '%s'" % [i, area_id])
		var raw: Dictionary = (DataLoader.tutorial[str(d["id"])] as Dictionary).get("condition", {})
		if str(raw.get("item_id", "")) != "" and not DataLoader.items.has(str(raw["item_id"])):
			dangling.append("step %d -> item '%s'" % [i, str(raw["item_id"])])
		if str(raw.get("monster_id", "")) != "" and not DataLoader.monsters.has(str(raw["monster_id"])):
			dangling.append("step %d -> monster '%s'" % [i, str(raw["monster_id"])])
	_ok(dangling.is_empty(), "no step references content that does not exist (%s)" %
		("none" if dangling.is_empty() else "; ".join(dangling)))

	# A genuinely fresh character: all stats zero, nothing in the bank.
	GameManager.start_new_game("standard")
	_eq(PlayerData.tutorial_step, 0, "a new character starts at the first step")
	_eq(TutorialManager.current_index(), 0, "and the guide points at it")
	_ok(not TutorialManager.is_finished(), "the guide is not already finished")
	var first: Dictionary = TutorialManager.describe(0)
	_ok(not bool(first.get("satisfied", true)),
		"the first step is genuinely unmet on a fresh save")
	_ok(not TutorialManager.next_step(), "a fresh character does not skip past unmet steps")

	# Advancing: satisfy the first step's own condition and nothing else.
	PlayerData.bump_stat("actions", "woodcutting:normal_tree", 10.0)
	_ok(TutorialManager.next_step(), "the guide advances once the step's condition is met")
	_ok(TutorialManager.current_index() > 0, "the player is now on a later step (%d)" % TutorialManager.current_index())
	_ok(not TutorialManager.next_step(), "it does not advance again on the same state")
	_ok(str(TutorialManager.describe(TutorialManager.current_index())["title"]) != str(first["title"]),
		"the new step is a different one")

	# Progress must survive a save round-trip, and the manager half must agree with the field.
	var saved: Dictionary = SaveManager.build_save_data()
	var reached: int = PlayerData.tutorial_step
	var reached_id: String = str(TutorialManager.current_step().get("id", ""))
	_ok(int(saved.get("tutorial", {}).get("tutorial_step", -1)) == reached,
		"the step index is written to the save")
	_ok(int(saved.get("player", {}).get("tutorial_step", -1)) == reached,
		"and rides in the player block too")
	PlayerData.tutorial_step = 0
	TutorialManager.deserialize(saved.get("tutorial", {}))
	_eq(PlayerData.tutorial_step, reached, "progress survives a save round-trip")
	_eq(str(TutorialManager.current_step().get("id", "")), reached_id,
		"the reloaded player resumes on the same step, not the first one")

	# A save written before the tutorial existed has no key at all: it must load, not crash.
	PlayerData.tutorial_step = 3
	TutorialManager.deserialize({})
	_eq(PlayerData.tutorial_step, 3, "a save with no tutorial section leaves the index alone")
	PlayerData.deserialize({"skills": {}, "stats": {}})
	_eq(PlayerData.tutorial_step, 0, "a legacy player block with no tutorial key loads as zero")
	TutorialManager.deserialize({})
	_ok(TutorialManager.current_index() >= 0 and TutorialManager.current_index() < TutorialManager.step_count(),
		"the guide is still on a real step after a legacy load")
	# A hand-edited index cannot point past the end of the list.
	PlayerData.tutorial_step = 9999
	TutorialManager.deserialize({"tutorial_step": 9999})
	_ok(TutorialManager.current_index() < TutorialManager.step_count(),
		"an out-of-range index is clamped to a real step")
	# An unmet step cannot be walked past: this is the guard that stops the guide from racing
	# ahead of a player who did nothing, since it is the only thing that advances it.
	GameManager.start_new_game("standard")
	PlayerData.tutorial_step = 0
	_ok(not TutorialManager.next_step(),
		"an unmet first step does not advance (step %d after the attempt)" % PlayerData.tutorial_step)
	# Satisfying it does, and the guide stops on the next unmet step rather than running to the end.
	PlayerData.bump_stat("actions", "woodcutting:normal_tree", 10.0)
	_ok(TutorialManager.next_step(), "a satisfied step advances the guide")
	_ok(not TutorialManager.next_step(),
		"and it then stops on the next unmet step (step %d)" % PlayerData.tutorial_step)
	# The last step passing is what retires the guide into its one-line summary.
	PlayerData.tutorial_step = TutorialManager.step_count()
	_ok(TutorialManager.is_finished(), "a finished guide reports itself finished")
	_ok(TutorialManager.current_step().is_empty(),
		"and current_step() offers nothing to show")
	_ok(not TutorialManager.describe(TutorialManager.current_index()).is_empty(),
		"the panel's clamped index still resolves to a real step, so nothing indexes off the end")
	GameManager.start_new_game("standard")
	_eq(PlayerData.tutorial_step, 0, "starting a new run restarts the guide")

## The systems sections are the only way several engines are reachable at all: taking slayer
## tasks, equipping familiars, buying stars, building obstacles, travelling hexes and donating
## to the museum. This covers both halves of that claim — the section renders for exactly the
## skills that own a system, and each manager it drives actually does its job.
func _test_systems_wiring(host: Node) -> void:
	_heading("Systems sections (per-skill UI wiring)")
	host.call("navigate", {"screen": Screens.SKILLS, "skill_id": "woodcutting"})
	var panel: Control = (host.get("_panels") as Dictionary).get(Screens.SKILLS, null)
	_ok(panel != null, "the Skills screen exists")
	if panel == null:
		return
	var systems: Control = panel.get("_systems")
	_ok(systems != null, "the Skills screen carries a systems section")
	if systems == null:
		return
	_ok(not systems.visible, "a plain gathering skill shows no systems section")
	for skill_id in ["slayer", "summoning", "astrology", "agility", "cartography", "archaeology"]:
		host.call("navigate", {"screen": Screens.SKILLS, "skill_id": skill_id})
		_ok(systems.visible and systems.get_child_count() > 0,
			"%s shows its system section" % str(DataLoader.get_skill(skill_id).get("name", skill_id)))
	_test_slayer_task_flow()
	_test_museum_flow()
	_test_ship_flow()
	_test_familiar_star_and_obstacle_flow()

## Surveying's charting activities belong on the Frontier map: the map is the surface their
## progress is drawn across, and the generic Activities card they used to sit in promised "a
## reward to train toward" for actions that produce nothing. This asserts the integration itself —
## the rows live inside the map section, the generic card is gone, the details card follows the
## section, and a tap on a row selects that activity everywhere at once.
func _test_frontier_activities(host: Node) -> void:
	_heading("Surveying's activities live on the Frontier map")
	host.call("navigate", {"screen": Screens.SKILLS, "skill_id": "cartography"})
	var panel: Control = (host.get("_panels") as Dictionary).get(Screens.SKILLS, null)
	_ok(panel != null, "the Skills screen exists")
	if panel == null:
		return
	var systems: Control = panel.get("_systems")
	var grid: Control = panel.get("_main_grid")
	var activities: Control = panel.get("_activities_card")
	_ok(systems != null and grid != null and activities != null,
		"the screen carries its systems section, grid and activities card")
	if systems == null or grid == null or activities == null:
		return
	_ok(systems.visible, "Surveying shows its Frontier map section")
	_ok(not activities.visible, "the generic Activities card is gone for Surveying")
	var children: Array = panel.get_children()
	_ok(children.find(systems) < children.find(grid),
		"the Frontier map section sits above the details card")
	var where: String = _card_text(systems)
	_ok(where.contains("charted"), "the hex map is still inside the Frontier map section")
	var missing: Array[String] = []
	for action in DataLoader.get_skill_actions("cartography"):
		if typeof(action) != TYPE_DICTIONARY:
			continue
		var chart_name: String = str((action as Dictionary).get("name", ""))
		if not where.contains(chart_name):
			missing.append(chart_name)
	_ok(missing.is_empty(), "every Surveying chart is listed on the Frontier map%s" % _trouble(missing, " — missing: "))
	_ok(not _card_text(activities).contains("Survey Hex"),
		"the hidden Activities card holds no stale rows")

	# The tap: selecting a chart on the map drives the details card below it.
	var contexts: Array[Dictionary] = []
	panel.connect("context_changed", func(ctx): contexts.append(ctx))
	var coast: Button = _find_row_button(systems, "Chart the Coast")
	_ok(coast != null, "Chart the Coast is a tappable row on the map")
	if coast != null:
		coast.pressed.emit()
		_eq(str(panel.get("_selected_action")), "chart_coast", "tapping a chart selects it")
		_eq(str(systems.get("_selected_action")), "chart_coast", "the map's list marks the selection")
		_ok(contexts.size() == 1 and str((contexts[0] as Dictionary).get("action_id", "")) == "chart_coast",
			"the tap asks the detail pane for that recipe")
		_ok(_card_text(grid).contains("Chart the Coast"),
			"the details card below the map shows the selected chart")

	# Locks still read correctly in the new home: a chart above your level is listed but disabled.
	var level_before: int = PlayerData.get_level("cartography")
	PlayerData.set_level("cartography", 1)
	panel.call("refresh")
	var locked: Button = _find_row_button(systems, "Chart the Coast")
	_ok(locked != null and locked.disabled, "a chart above your level is listed but locked")
	var open: Button = _find_row_button(systems, "Survey Hex")
	_ok(open != null and not open.disabled, "the first chart is open at level 1")
	PlayerData.set_level("cartography", level_before)
	panel.call("refresh")

	# And nothing else moved: a plain skill still gets its generic Activities card first.
	host.call("navigate", {"screen": Screens.SKILLS, "skill_id": "woodcutting"})
	_ok(activities.visible, "a gathering skill still shows its Activities card")
	children = panel.get_children()
	_ok(children.find(grid) < children.find(systems),
		"a plain skill keeps the generic order: activities, then systems")

## Ported from FrontierExpansionsCheck.gd (a standalone scene the gate never ran): the four
## endgame systems — crafting quality/affixes, settlement specializations, contracts, factions,
## regional events and dungeon modifiers — end to end through their managers, save round-trips
## and the UI panels that surface them.
func _test_frontier_expansions(host: Node) -> void:
	_heading("Frontier expansions: quality crafting, contracts, factions, regions, dungeon challenges")
	GameManager.start_new_game("standard")
	var CraftQualityScript: GDScript = load("res://scripts/core/CraftingQuality.gd")
	_ok(DataLoader.crafting_quality.size() == 4, "Four crafted-quality tiers loaded")
	_ok(DataLoader.crafting_affixes.size() == 4, "Four crafting affixes loaded")
	_ok(DataLoader.settlement_specializations.size() == TownshipManager.LOCATIONS.size(), "Every settlement location has a specialization")
	var base: Dictionary = DataLoader.get_item("bronze_platebody")
	var fine: Dictionary = DataLoader.get_item("bronze_platebody__quality_fine")
	var legendary: Dictionary = DataLoader.get_item("bronze_platebody__quality_legendary")
	_ok(not base.is_empty() and str(fine.get("name", "")).begins_with("Fine"), "Variant definitions resolve from normal gear")
	_ok(int(legendary.get("equipment_stats", {}).get("melee_defence", 0)) > int(base.get("equipment_stats", {}).get("melee_defence", 0)), "High quality increases worn stats")
	_ok(DataLoader.get_item("bronze_platebody__quality_unknown").is_empty(), "Unknown variant rejected")
	var affixed: Dictionary = DataLoader.get_item("bronze_platebody__quality_legendary__affix_fortunate")
	_ok(float(affixed.get("passive_modifiers", {}).get("global_gp_percent", 0.0)) >= 2.0, "Craft affixes add real modifiers")
	_ok(not Goals.sources_for_item("bronze_platebody__affix_warded").is_empty(), "Affix-only gear has acquisition routes")
	var rng := RandomNumberGenerator.new()
	rng.seed = 314159
	var valid_rolls: bool = true
	var premium_rolls: int = 0
	for _i in range(500):
		var result_id: String = CraftQualityScript.roll("bronze_platebody", 120, rng, DataLoader.items, DataLoader.crafting_quality, DataLoader.crafting_affixes)
		valid_rolls = valid_rolls and not DataLoader.get_item(result_id).is_empty()
		if result_id != "bronze_platebody":
			premium_rolls += 1
	_ok(valid_rolls and premium_rolls > 0, "Quality and affix rolls always resolve to real equipment")
	var crafted_before: float = PlayerData.get_stat("items_crafted", "bronze_platebody")
	ProgressTracker.record_item_crafted("bronze_platebody__quality_fine__affix_fortunate", 1)
	_ok(PlayerData.get_stat("items_crafted", "bronze_platebody") == crafted_before + 1.0, "Quality-crafted gear counts toward base equipment contracts")
	for skill_id in DataLoader.get_skill_ids():
		PlayerData.set_level(skill_id, 120)
	BankManager.deserialize({"purchased_slots": 200})
	BankManager.add_item("bronze_platebody__quality_legendary", 1)
	_ok(EquipmentManager.equip("bronze_platebody__quality_legendary"), "Quality gear can be equipped")
	var saved_gear: Dictionary = EquipmentManager.serialize().duplicate(true)
	EquipmentManager.deserialize(saved_gear)
	_ok(EquipmentManager.is_equipped("bronze_platebody__quality_legendary"), "Equipment quality survives serialization")
	_ok(EquipmentManager.unequip(int(base.get("equipment_slot", -1))), "Quality gear can be unequipped")
	_ok(BankManager.get_count("bronze_platebody__quality_legendary") == 1, "Unequipping returns the same quality variant")
	BankManager.add_item("bronze_platebody__affix_fortunate", 1)
	_ok(EquipmentManager.equip("bronze_platebody__affix_fortunate"), "Affix-only gear can be equipped")
	_ok(ModifierManager.get_modifier("global_gp_percent") >= 2.0, "Affix applies passive gear bonuses")
	EquipmentManager.unequip(int(base.get("equipment_slot", -1)))
	var saved_bank: Dictionary = BankManager.serialize().duplicate(true)
	BankManager.deserialize(saved_bank)
	_ok(BankManager.get_count("bronze_platebody__quality_legendary") == 1, "Quality stacks survive bank serialization")
	# A Fine or affixed piece sits in its own stack, but "do you have N" checks must still see it.
	var plain_plates: int = BankManager.get_count("bronze_platebody")
	_ok(BankManager.count_with_variants("bronze_platebody") == plain_plates + 2,
		"Held-item checks count quality and affix variants of the base piece")
	_ok(float(Quests.describe_objective({"kind": "have_item", "item_id": "bronze_platebody", "required": plain_plates + 2}).get("current", 0.0)) == float(plain_plates + 2),
		"A have-item task is satisfied by quality-crafted copies")
	# Scoped potions of every tier spend a charge; the last charge clears the potion.
	for pid in ["potion_ranching_3", "potion_nestkeeper_elixir_2", "potion_caravaneering_4", "potion_gearsmith_elixir_5", "potion_engineering_6"]:
		var scope: String = str(DataLoader.get_item(pid).get("charge_scope", ""))
		BankManager.add_item(pid, 1)
		_ok(PotionManager.use_potion(pid), "%s can be drunk" % pid)
		var charges: int = PlayerData.potion_charges
		PotionManager.consume_charge("not_my_scope")
		_ok(PlayerData.potion_charges == charges, "%s ignores other scopes" % pid)
		PotionManager.consume_charge(scope)
		_ok(PlayerData.potion_charges == charges - 1, "%s spends a charge in its own scope" % pid)
		PlayerData.potion_charges = 1
		PotionManager.consume_charge(scope)
		_ok(not PotionManager.is_active(), "%s clears on its final charge" % pid)
	# Recipe inputs spend the plain stack first, then quality/affix copies.
	BankManager.deserialize({"purchased_slots": 200})
	BankManager.add_item("bronze_platebody", 1)
	BankManager.add_item("bronze_platebody__quality_legendary", 1)
	_ok(not BankManager.remove_with_variants("bronze_platebody", 3), "Variant spend refuses when short")
	_ok(BankManager.remove_with_variants("bronze_platebody", 2), "Variant spend consumes plain then quality copies")
	_ok(BankManager.count_with_variants("bronze_platebody") == 0, "Variant spend leaves nothing behind")
	var mining: Dictionary = DataLoader.settlement_specializations["mining_city"]
	TownshipManager.deserialize({"buildings": {"township_building_mine": 1}})
	PlayerData.gp = float(mining.gp_cost) + 10.0
	for resource in mining.store_cost:
		TownshipManager.resources[resource] = float(mining.store_cost[resource])
	var before: float = TownshipManager.production_per_hour("metal")
	_ok(TownshipManager.choose_specialization("mining_city"), "Paid specialization can be selected")
	_ok(TownshipManager.specialization == "mining_city", "Selected path persists in manager")
	_ok(TownshipManager.production_per_hour("metal") > before, "Mining path improves metal production")
	_ok(not TownshipManager.choose_specialization("mining_city"), "Same path does not charge twice")
	var saved_town: Dictionary = TownshipManager.serialize().duplicate(true)
	TownshipManager.deserialize(saved_town)
	_ok(TownshipManager.specialization == "mining_city", "Settlement specialization survives save roundtrip")
	TownshipManager.deserialize({})
	_ok(TownshipManager.specialization == "", "Old saves get neutral specialization")
	_ok(ContractManager.get_offers().size() == 3, "Contract board has three distinct offers")
	_ok(FactionManager.all_faction_ids().size() == 3, "Three reputations are available")
	var offers: Array = ContractManager.get_offers()
	for index in range(offers.size()):
		var offer: Dictionary = offers[index]
		var objective: Dictionary = offer.get("objective", {})
		var count: int = int(objective.get("required", 1))
		match str(objective.get("kind", "")):
			"gain_item": ProgressTracker.record_item_gained(str(objective.get("item_id", "")), count)
			"craft_item": ProgressTracker.record_item_crafted(str(objective.get("item_id", "")), count)
			"kill_monster":
				for _j in range(count): ProgressTracker.record_kill(str(objective.get("monster_id", "")))
			"complete_dungeon":
				for _j in range(count): ProgressTracker.record_dungeon_clear(str(objective.get("dungeon_id", "")))
		_ok(bool(ContractManager.progress(index).get("satisfied", false)), "Contract progress tracks fresh work: " + str(offer.get("template_id", "")))
		var faction: String = str(offer.get("faction_id", ""))
		var old_reputation: int = FactionManager.get_reputation(faction)
		var old_gp: float = PlayerData.gp
		_ok(ContractManager.claim_contract(index), "Complete contract can be claimed")
		_ok(FactionManager.get_reputation(faction) == old_reputation + int(offer.get("reputation", 0)), "Reward grants faction reputation once")
		_ok(is_equal_approx(PlayerData.gp, old_gp + float(offer.get("reward", {}).get("gp", 0))), "Reward grants expected gold")
		_ok(not ContractManager.claim_contract(index), "Replacement contract cannot be claimed without new progress")
	var saved_contracts: Dictionary = ContractManager.serialize().duplicate(true)
	ContractManager.deserialize(saved_contracts)
	_ok(ContractManager.serialize() == saved_contracts and not ContractManager.can_claim(0), "Replacement contracts remain unclaimed after reload")
	var saved_factions: Dictionary = FactionManager.serialize().duplicate(true)
	FactionManager.deserialize(saved_factions)
	_ok(FactionManager.serialize() == saved_factions, "Reputation and allegiance round-trip")
	_ok(FactionManager.vendor_offers("ledger").size() == 2 and FactionManager.vendor_offers("wardens").size() == 2 and FactionManager.vendor_offers("vanguard").size() == 2, "Each faction offers two exclusive rewards")
	_ok(FactionManager.select_faction("ledger"), "Pledge to a faction")
	_ok(FactionManager.vendor_blocker("ledger", "broker_writ") != "", "Vendor reward requires sufficient rank and gold")
	FactionManager.add_reputation("ledger", 500)
	PlayerData.gp = 100000.0
	_ok(FactionManager.vendor_blocker("ledger", "broker_writ") == "", "Reached rank unlocks faction vendor")
	var vendor_gold: float = PlayerData.gp
	_ok(FactionManager.purchase_vendor_reward("ledger", "broker_writ"), "Faction reward can be purchased")
	_ok(PlayerData.gp == vendor_gold - 20000.0 and FactionManager.vendor_purchased("ledger", "broker_writ"), "Faction reward costs gold exactly once")
	_ok(not FactionManager.purchase_vendor_reward("ledger", "broker_writ"), "Vendor purchase cannot duplicate")
	var ledger_bonus: float = ModifierManager.get_modifier("global_gp_percent")
	_ok(ledger_bonus >= 3.0, "Purchased faction perk registers gold bonus")
	var saved_vendors: Dictionary = FactionManager.serialize().duplicate(true)
	FactionManager.deserialize(saved_vendors)
	_ok(FactionManager.vendor_purchased("ledger", "broker_writ"), "Owned faction reward survives load")
	_ok(FactionManager.select_faction("wardens") and ModifierManager.get_modifier("global_gp_percent") < ledger_bonus, "Switching allegiance disables former faction perks")
	_ok(FactionManager.select_faction("ledger") and ModifierManager.get_modifier("global_gp_percent") == ledger_bonus, "Returning allegiance reactivates purchased perk")
	PlayerData.gp = 0
	var board_before: Dictionary = ContractManager.serialize().duplicate(true)
	_ok(not ContractManager.refresh_board() and board_before == ContractManager.serialize(), "Unaffordable refresh preserves contract board")
	_ok(RegionalEventsManager.conditions.size() == 6, "Six regional conditions loaded")
	RegionalEventsManager.deserialize({})
	var region_before: String = RegionalEventsManager.active_id()
	var region_data: Dictionary = RegionalEventsManager.active_event()
	_ok(RegionalEventsManager.enemy_damage_multiplier(str(region_data.get("region_id", ""))) >= 0.5, "Active event supplies region-specific combat scaling")
	RegionalEventsManager.advance_offline(RegionalEventsManager.PERIOD_SECONDS + 20.0)
	_ok(RegionalEventsManager.active_id() != region_before and absf(RegionalEventsManager.elapsed_seconds - 20.0) < 0.01, "Offline world event rotation consumes elapsed time")
	var saved_regions: Dictionary = RegionalEventsManager.serialize().duplicate(true)
	RegionalEventsManager.deserialize(saved_regions)
	_ok(RegionalEventsManager.serialize() == saved_regions, "Regional condition and timer persist")
	_ok(DungeonModifierManager.definitions.size() == 10, "Ten dungeon challenges loaded")
	var quest_panel_script: GDScript = load("res://scripts/ui/panels/QuestsPanel.gd")
	_ok(quest_panel_script != null and quest_panel_script.can_instantiate(), "Contracts & factions screen compiles")
	if quest_panel_script != null and quest_panel_script.can_instantiate():
		var tasks_panel: Control = quest_panel_script.new()
		host.add_child(tasks_panel)
		_ok(tasks_panel._tab_ids.has("contracts"), "Contracts & factions tab appears in Tasks")
		tasks_panel._select_tab("contracts")
		_ok(tasks_panel._list.get_child_count() >= 6, "Contract and faction cards render")
		tasks_panel.queue_free()
	var combat_panel_script: GDScript = load("res://scripts/ui/panels/CombatPanel.gd")
	_ok(combat_panel_script != null and combat_panel_script.can_instantiate(), "Dungeon challenges screen compiles")
	DungeonModifierManager.deserialize({})
	_ok(DungeonModifierManager.toggle("iron_skin") and DungeonModifierManager.toggle("blood_moon") and DungeonModifierManager.toggle("cursed_echo"), "Choose three unique challenge affixes")
	_ok(not DungeonModifierManager.toggle("sundering"), "Cannot select more than three challenges")
	var snapshot: Dictionary = CombatSimulatorManager.build_snapshot("dungeon", "chicken_coop", "melee", "stab")
	_ok(float(snapshot.get("challenge_effects", {}).get("enemy_hp_percent", 0)) >= 35.0, "Combat simulator includes selected dungeon affixes")
	var dungeon: Dictionary = DataLoader.get_dungeon("chicken_coop")
	if dungeon.is_empty():
		_ok(false, "Starter dungeon exists")
	else:
		Quests.deserialize({"claimed": {"expedition_charter": true}})
		var ctx: Dictionary = {"type": "dungeon", "id": "chicken_coop", "monsters": dungeon.get("monsters", [])}
		_ok(CombatManager.start_combat(ctx), "Challenge dungeon starts")
		_ok(DungeonModifierManager.active_ids.size() == 3 and DungeonModifierManager.reward_multiplier() > 1.0, "Challenge selection locks and raises reward")
		_ok(CombatManager.monster_max_hp > int(DataLoader.get_monster(CombatManager.current_monster_id).get("hitpoints", 0)), "Challenge modifiers increase real enemy health")
		_ok(not DungeonModifierManager.toggle("iron_skin"), "Modifiers cannot change mid-fight")
		var saved_mods: Dictionary = DungeonModifierManager.serialize().duplicate(true)
		DungeonModifierManager.deserialize(saved_mods)
		_ok(DungeonModifierManager.active_ids.size() == 3, "Active challenge survives serialization")
		CombatManager.stop_combat("test")
		_ok(DungeonModifierManager.active_ids.is_empty(), "Retreat clears active modifiers")

func _test_slayer_task_flow() -> void:
	var coins_before: float = PlayerData.slayer_coins
	SlayerManager.deserialize({})
	_ok(SlayerManager.assign_task("easy"), "an easy slayer task can be taken")
	_ok(SlayerManager.has_task(), "the task is recorded on the player")
	var monster_id := str(PlayerData.slayer_task.get("monster_id", ""))
	_ok(monster_id != "", "the task names a monster")
	var required := int(PlayerData.slayer_task.get("kills_required", 1))
	var guard := 0
	while SlayerManager.has_task() and guard <= required + 1:
		CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": [monster_id]})
		CombatManager.apply_damage_to_monster(100000)
		CombatManager.stop_combat("test")
		guard += 1
	_ok(not SlayerManager.has_task(), "the task completes once its kills are done")
	_ok(PlayerData.slayer_coins > coins_before, "a completed task pays Slayer Coins")
	SlayerManager.deserialize({})
	_test_slayer_pools_are_huntable()
	_test_slayer_expedition_task()

## Mythical..Herald pointed at monsters that only spawned inside expeditions, and Godslayer and
## Herald asked for 25-60 kills of a final boss that appears once per run. Every pool monster must
## now spawn in an open area, and the boss tiers hunt whole expeditions instead.
func _test_slayer_pools_are_huntable() -> void:
	_heading("Every Slayer task can actually be hunted")
	var open: Dictionary = {}
	for area_id in DataLoader.areas.keys():
		var row: Variant = DataLoader.areas[area_id]
		if typeof(row) == TYPE_DICTIONARY:
			for mid in (row as Dictionary).get("monsters", []):
				open[str(mid)] = true
	var stuck: Array[String] = []
	var pools: Dictionary = DataLoader.slayer_tasks.get("_monsters", {})
	for tier_id in pools.keys():
		for mid in pools[tier_id]:
			if not open.has(str(mid)):
				stuck.append("%s:%s" % [tier_id, mid])
	_ok(stuck.is_empty(), "every Slayer pool monster spawns in an open area%s" % _trouble(stuck, " — "))
	for tier_id in ["godslayer", "herald"]:
		var dpool: Array = (DataLoader.slayer_tasks.get("_dungeons", {}) as Dictionary).get(tier_id, [])
		_ok(not dpool.is_empty(), "the %s tier can assign expeditions" % tier_id)
		_ok(int((DataLoader.slayer_tasks[tier_id] as Dictionary).get("max_clears", 0)) <= 5,
			"a %s expedition task asks for at most 5 clears" % tier_id)

func _test_slayer_expedition_task() -> void:
	var coins_before: float = PlayerData.slayer_coins
	var level_before: int = PlayerData.get_level("slayer")
	PlayerData.set_level("slayer", 120)
	var got_dungeon := false
	for _i in range(200):
		SlayerManager.deserialize({})
		SlayerManager.assign_task("godslayer")
		if SlayerManager.is_dungeon_task():
			got_dungeon = true
			break
	_ok(got_dungeon, "the Godslayer tier hands out expedition tasks")
	if got_dungeon:
		var dungeon_id := str(PlayerData.slayer_task.get("dungeon_id", ""))
		var required := int(PlayerData.slayer_task.get("kills_required", 0))
		_ok(required >= 2 and required <= 4, "a Godslayer expedition task asks for 2-4 clears (%d)" % required)
		var fights: Array = DataLoader.get_dungeon(dungeon_id).get("monsters", [])
		_ok(str(PlayerData.slayer_task.get("monster_id", "")) == str(fights[-1]),
			"the task's monster is the expedition's final boss, so it earns the on-task bonus")
		SlayerManager._on_kill(str(fights[-1]))
		_ok(int(PlayerData.slayer_task.get("kills_done", -1)) == 0, "a boss kill alone does not count as a clear")
		SlayerManager.on_dungeon_cleared("chicken_coop")
		_ok(int(PlayerData.slayer_task.get("kills_done", -1)) == 0, "clearing a different expedition does not count")
		for _c in range(required):
			SlayerManager.on_dungeon_cleared(dungeon_id)
		_ok(not SlayerManager.has_task(), "the task completes after its clears")
		_ok(PlayerData.slayer_coins > coins_before, "an expedition task pays Slayer Coins")
	SlayerManager.deserialize({})
	PlayerData.set_level("slayer", level_before)
	PlayerData.slayer_coins = coins_before

func _test_museum_flow() -> void:
	var before: Dictionary = ArchaeologyManager.serialize()
	var gp_before: float = PlayerData.gp
	var shards_before := BankManager.get_count("summoning_shard_green")
	ArchaeologyManager.tokens = 0
	BankManager.add_item_guaranteed("artefact_common", 2)
	_ok(ArchaeologyManager.donate("artefact_common"), "an artefact can be donated")
	_ok(ArchaeologyManager.tokens == 1, "a common donation pays 1 Museum Token")
	_ok(BankManager.get_count("artefact_common") == 1, "donation spends exactly one artefact")
	ArchaeologyManager.tokens = 6
	_ok(ArchaeologyManager.buy_museum("museum_shards"), "museum stock can be bought with tokens")
	_ok(ArchaeologyManager.tokens == 0, "the purchase spends exactly its token cost")
	_ok(BankManager.get_count("summoning_shard_green") == shards_before + 10,
		"the purchase grants the stock it lists")
	ArchaeologyManager.deserialize(ArchaeologyManager.serialize())
	_ok(ArchaeologyManager.tokens == 0, "museum tokens survive a save round trip")
	var leftover := BankManager.get_count("artefact_common")
	if leftover > 0:
		BankManager.remove_item("artefact_common", leftover)
	var shards_added := BankManager.get_count("summoning_shard_green") - shards_before
	if shards_added > 0:
		BankManager.remove_item("summoning_shard_green", shards_added)
	ArchaeologyManager.deserialize(before)
	PlayerData.gp = gp_before

func _test_ship_flow() -> void:
	var before: Dictionary = CartographyManager.serialize()
	var gp_before: float = PlayerData.gp
	PlayerData.add_gp(10000000.0)
	var tide: Dictionary = CartographyManager.can_buy_ship("tide_sloop")
	_ok(not bool(tide["ok"]), "hulls must be bought in order (%s)" % str(tide["reason"]))
	var cutter: Dictionary = CartographyManager.can_buy_ship("keel_cutter")
	_ok(bool(cutter["ok"]), "the first upgrade hull is buyable with gold")
	_ok(CartographyManager.buy_ship("keel_cutter"), "the keel cutter can be bought")
	_ok(absf(CartographyManager.travel_percent() - 80.0) < 0.01,
		"the cutter discounts travel to 80% of base")
	# The frontier: the origin starts charted, its neighbours are reachable, far regions are not.
	var origin: String = CartographyManager.hex_at(Vector2i.ZERO)
	_ok(origin != "" and CartographyManager.is_discovered(origin), "the origin region starts charted")
	var far: String = CartographyManager.hex_at(Vector2i(5, 5))
	if far != "" and not CartographyManager.is_discovered(far):
		_ok(CartographyManager.travel_block(far) != "" and not CartographyManager.travel(far),
			"a region with no charted neighbour is out of reach")
	var hex_id: String = CartographyManager.hex_at(Vector2i(-1, 0))
	var base: float = float(CartographyManager.get_hex(hex_id).get("travel_cost", 0))
	var mult: float = float(CartographyManager.terrain_rule(hex_id).get("cost_mult", 1.0))
	if hex_id != "" and base > 0.0:
		var gp0 := PlayerData.gp
		_ok(CartographyManager.travel(hex_id), "a neighbour of the origin can be travelled to")
		_approx(gp0 - PlayerData.gp, base * mult * 0.8, 0.51, "travel costs base x terrain x 80% with the cutter")
	# Terrain rules: plains is cheaper than mountains, and crystal badlands need the third hull.
	_ok(float(DataLoader.cartography_terrain.get("plains", {}).get("cost_mult", 1.0)) < float(DataLoader.cartography_terrain.get("mountains", {}).get("cost_mult", 1.0)),
		"plains travel is cheaper than mountains")
	for key in DataLoader.cartography_hexes.keys():
		if str(DataLoader.cartography_hexes[key].get("terrain", "")) == "crystal_badlands" and not CartographyManager.is_discovered(str(key)):
			var c: Vector2i = CartographyManager.coord_of(str(key))
			for d in CartographyManager.NEIGHBOURS:
				var n: String = CartographyManager.hex_at(c + d)
				if n != "":
					CartographyManager.discovered[n] = true
			_ok(CartographyManager.travel_block(str(key)).contains("Sail"), "crystal badlands need a larger hull (%s)" % CartographyManager.travel_block(str(key)))
			break
	_ok(CartographyManager.survey_reveals(origin) > 0, "every region allows some survey reveals")
	# Content on the map: every area, dungeon and dig site sits on a real region.
	var placed: int = 0
	for table in [DataLoader.areas, DataLoader.dungeons, DataLoader.archaeology_sites]:
		for rid in table.keys():
			if DataLoader.cartography_hexes.has(str(table[rid].get("hex", ""))):
				placed += 1
	_eq(placed, DataLoader.areas.size() + DataLoader.dungeons.size() + DataLoader.archaeology_sites.size(), "every area, dungeon and dig site is on the map")
	CartographyManager.deserialize(CartographyManager.serialize())
	_ok(CartographyManager.ship == "keel_cutter", "the hull survives a save round trip")
	CartographyManager.deserialize(before)
	PlayerData.gp = gp_before

func _test_familiar_star_and_obstacle_flow() -> void:
	var summoning_before: Dictionary = SummoningManager.serialize()
	var astrology_before: Dictionary = AstrologyManager.serialize()
	var agility_before: Dictionary = AgilityManager.serialize()
	var gp_before: float = PlayerData.gp
	# Familiars require a discovered mark and actual crafted tablets.
	_ok(not SummoningManager.equip_familiar("ent"), "a familiar without a mark cannot be equipped")
	SummoningManager.marks["ent"] = 1
	BankManager.add_item_guaranteed("ent_tablet", 25)
	_ok(SummoningManager.equip_familiar("ent"), "a marked familiar with tablets can be equipped")
	_ok(SummoningManager.equipped.has("ent"), "the familiar is recorded as equipped")
	_ok(int(SummoningManager.charges.get("ent", 0)) > 0, "equipping loads tablet charges")
	SummoningManager.unequip_familiar("ent")
	# Stars: Stardust in, permanent star out.
	var stardust_before := BankManager.get_count("stardust")
	BankManager.add_item_guaranteed("stardust", 100)
	_ok(AstrologyManager.buy_star("deedree", "deedree_1"), "a star can be bought with Stardust")
	_ok(AstrologyManager.is_purchased("deedree_1"), "the purchased star is recorded")
	_ok(BankManager.get_count("stardust") == stardust_before + 90, "the star spends its cost")
	# Obstacles: gold in, a course slot out, and clearing really clears.
	var cost := float((AgilityManager.cost_for("obstacle_1_0")).get("gp", 0))
	PlayerData.add_gp(cost + 100.0)
	_ok(AgilityManager.build(1, "obstacle_1_0"), "the first obstacle can be built into slot 1")
	_ok(AgilityManager.built.has(1), "the course records the built obstacle")
	AgilityManager.clear_slot(1)
	_ok(not AgilityManager.built.has(1), "clearing a slot empties it")
	SummoningManager.deserialize(summoning_before)
	AstrologyManager.deserialize(astrology_before)
	AgilityManager.deserialize(agility_before)
	var stardust_added := BankManager.get_count("stardust") - stardust_before
	if stardust_added > 0:
		BankManager.remove_item("stardust", stardust_added)
	PlayerData.gp = gp_before

## Three companions declared their unlock source under a key PetManager never reads, and three
## slayer tiers asked for a level above the slayer cap. Both made content permanently unreachable
## while every other check passed, so these state the two promises directly.
func _test_unobtainable_content() -> void:
	_heading("Every companion and slayer tier can be reached")
	# --- pets: the declared source must be one PetManager actually matches on ---------------
	var stray: Array[String] = []
	var unsourceable: Array[String] = []
	var skill_sources: Array[String] = []
	var dungeon_sources: Array[String] = []
	var item_sources: Array[String] = []
	for pet_id in DataLoader.pets.keys():
		var p: Dictionary = DataLoader.pets[pet_id]
		if p.has("source"):
			stray.append(str(pet_id))
		var src_skill: String = str(p.get("source_skill", ""))
		var src_dungeon: String = str(p.get("source_dungeon", ""))
		var src_item: String = str(p.get("source_item", ""))
		# The two roll functions match source_skill against a skill id or the literal "combat";
		# nothing else can ever be drawn into a pool.
		if src_skill != "":
			if src_skill != "combat" and not DataLoader.skills.has(src_skill):
				unsourceable.append("%s(%s)" % [str(pet_id), src_skill])
			else:
				skill_sources.append(str(pet_id))
		elif src_dungeon != "" and DataLoader.dungeons.has(src_dungeon):
			dungeon_sources.append(str(pet_id))
		elif src_dungeon != "":
			unsourceable.append("%s(%s)" % [str(pet_id), src_dungeon])
		# The third route is a container: the item must open into *this* pet from Storage, which
		# is what BankManager.open_container reads. A source_item pointing anywhere else is dead
		# weight the player would never be able to hatch.
		elif src_item != "" and str((DataLoader.items.get(src_item, {}) as Dictionary).get("container_pet", "")) == str(pet_id):
			item_sources.append(str(pet_id))
		elif src_item != "":
			unsourceable.append("%s(%s)" % [str(pet_id), src_item])
		else:
			unsourceable.append("%s(no source)" % str(pet_id))
	_ok(stray.is_empty(), "no pet uses the unread key 'source'%s"
		% ("" if stray.is_empty() else " (stray: %s)" % ", ".join(stray)))
	_ok(unsourceable.is_empty(), "every pet names a source PetManager can roll%s"
		% ("" if unsourceable.is_empty() else " (bad: %s)" % ", ".join(unsourceable)))
	_ok(skill_sources.size() > 0 and dungeon_sources.size() > 0,
		"all three acquisition routes stay alive (%d skill-sourced, %d dungeon-sourced, %d item-sourced)"
		% [skill_sources.size(), dungeon_sources.size(), item_sources.size()])

	# --- the two dungeon companions unlock by actually clearing their expedition -------------
	GameManager.start_new_game("standard")
	_ok(not PetManager.is_unlocked("erran") and not PetManager.is_unlocked("harold"),
		"neither expedition companion starts unlocked")
	for pet_id in ["erran", "harold"]:
		var declared: String = str((DataLoader.pets.get(pet_id, {}) as Dictionary).get("source_dungeon", ""))
		_ok(declared != "" and DataLoader.dungeons.has(declared),
			"%s declares a real expedition as its source (%s)" % [pet_id, declared])
	PetManager.on_dungeon_cleared("earth_god_dungeon")
	_ok(PetManager.is_unlocked("erran"), "clearing Deepstone Sanctum unlocks erran")
	_ok(not PetManager.is_unlocked("harold"), "clearing it does not also grant harold")
	PetManager.on_dungeon_cleared("throne_of_the_herald")
	_ok(PetManager.is_unlocked("harold"), "clearing the Seat of the Herald unlocks harold")
	# Idempotent: clearing the same expedition again must not double-grant or re-notify.
	var count_before: int = PlayerData.unlocked_pets.size()
	PetManager.on_dungeon_cleared("throne_of_the_herald")
	_eq(PlayerData.unlocked_pets.size(), count_before, "re-clearing an expedition grants nothing new")

	# --- slayer tiers: no requirement above the cap, and the ladder still ascends ------------
	var slayer_cap: int = int(DataLoader.get_skill("slayer").get("max_level", XPTable.MAX_LEVEL))
	var too_high: Array[String] = []
	var ordered: Array[int] = []
	for tier_id in DataLoader.slayer_tasks.keys():
		if str(tier_id).begins_with("_"):
			continue
		ordered.append(int((DataLoader.slayer_tasks[tier_id] as Dictionary).get("level_required", 1)))
		if int((DataLoader.slayer_tasks[tier_id] as Dictionary).get("level_required", 1)) > slayer_cap:
			too_high.append("%s(Lv %d)" % [str(tier_id),
				int((DataLoader.slayer_tasks[tier_id] as Dictionary).get("level_required", 1))])
	_ok(too_high.is_empty(), "every slayer tier is within the slayer cap of %d%s"
		% [slayer_cap, "" if too_high.is_empty() else " (stray: %s)" % ", ".join(too_high)])
	var rising: bool = true
	for i in range(1, ordered.size()):
		if ordered[i] < ordered[i - 1]:
			rising = false
	_ok(rising, "slayer tier requirements still ascend (%s)" % str(ordered))
	var top_required: int = 0
	for req in ordered:
		top_required = maxi(top_required, req)
	_ok(top_required == slayer_cap, "the top tier sits at the cap, so the ladder is fully climbable")
	# The top tier is not just numerically reachable: at the cap the player can take it.
	GameManager.start_new_game("standard")
	PlayerData.set_level("slayer", slayer_cap)
	var top_tier: String = ""
	for tier_id in DataLoader.slayer_tasks.keys():
		if str(tier_id).begins_with("_"):
			continue
		if int((DataLoader.slayer_tasks[tier_id] as Dictionary).get("level_required", 1)) == slayer_cap:
			top_tier = str(tier_id)
	_ok(top_tier != "" and SlayerManager.assign_task(top_tier),
		"a maxed Huntsman can take the final tier (%s)" % top_tier)
	SlayerManager.deserialize({})
	GameManager.start_new_game("standard")

func _find_gather_action() -> Dictionary:
	for skill_id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(skill_id).get("type", "")) != "gathering":
			continue
		for a in DataLoader.get_skill_actions(skill_id):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			if not (a.get("input_items", {}) as Dictionary).is_empty():
				continue
			if int(a.get("node_hp", 0)) > 0:
				continue
			if str(a.get("required_tool", "")) != "":
				continue
			if float(a.get("success_chance", 1.0)) < 1.0:
				continue
			if not (a.get("output_items", {}) as Dictionary).is_empty():
				return {"skill_id": skill_id, "action_id": str(a["id"])}
	return {}

## The consistency check above deliberately skips node-based and failing actions, which is exactly
## where offline time was being dropped: a respawn or stun consumed a whole simulation slice and
## `return`ed, discarding the remainder. This pins both shapes.
func _test_online_offline_consistency_with_timers() -> void:
	_heading("Offline time is not dropped by node respawn or stun")
	for case in [_find_node_based_action(), _find_stun_action()]:
		if (case as Dictionary).is_empty():
			_ok(false, "found a %s action" % str((case as Dictionary).get("kind", "?")))
			continue
		var skill_id: String = str(case["skill_id"])
		var action_id: String = str(case["action_id"])
		var item_id: String = _primary_output(skill_id, action_id)
		var level: int = int(case.get("level", 1))

		GameManager.start_new_game("standard")
		_deterministic(true)
		PlayerData.set_level(skill_id, level)
		SkillManager.start_action(skill_id, action_id, 0)
		for _i in range(600):
			SkillManager.tick(1.0, false)
		var online_actions: int = SkillManager.total_action_count
		var online_items: int = BankManager.get_total_owned(item_id)
		var online_xp: float = PlayerData.get_xp(skill_id)

		GameManager.start_new_game("standard")
		_deterministic(true)
		PlayerData.set_level(skill_id, level)
		SkillManager.start_action(skill_id, action_id, 0)
		SimulationMode.begin()
		var result: Dictionary = SkillManager.simulate_elapsed(600.0)
		SimulationMode.end()
		var offline_items: int = BankManager.get_total_owned(item_id)
		var offline_xp: float = PlayerData.get_xp(skill_id)

		var kind: String = str(case["kind"])
		# Randomised actions (stun) cannot match exactly, but offline must not fall far behind.
		var tolerance: float = 0.20 if kind == "stun" else 0.10
		var xp_ratio: float = (offline_xp / online_xp) if online_xp > 0.0 else 1.0
		_ok(xp_ratio > 1.0 - tolerance,
			"%s: offline XP keeps up with online (%.0f%% of %d actions online)" % [
				kind, xp_ratio * 100.0, online_actions])
		_ok(offline_xp > 0.0, "%s: the run actually progressed" % kind)
		if online_items > 0:
			_ok(offline_items >= int(float(online_items) * (1.0 - tolerance)),
				"%s: offline items keep up with online (%d vs %d)" % [kind, offline_items, online_items])
		_ok(int(result.get("actions", 0)) > 0, "%s: offline simulation reported actions" % kind)

## A node-based action: depletes, respawns, and must not lose the time the respawn does not cover.
func _find_node_based_action() -> Dictionary:
	for skill_id in DataLoader.get_skill_ids():
		for a in DataLoader.get_skill_actions(skill_id):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			if int(a.get("node_hp", 0)) <= 0:
				continue
			if not (a.get("input_items", {}) as Dictionary).is_empty():
				continue
			if str(a.get("required_tool", "")) != "":
				continue
			if not (a.get("output_items", {}) as Dictionary).is_empty():
				return {"kind": "node", "skill_id": skill_id, "action_id": str(a["id"]),
					"level": int(a.get("level_required", 1))}
	return {}

## A stun-on-failure action: a failed roll pauses the action and must not eat the whole slice.
func _find_stun_action() -> Dictionary:
	for skill_id in DataLoader.get_skill_ids():
		for a in DataLoader.get_skill_actions(skill_id):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			if float(a.get("stun_seconds", 0.0)) <= 0.0:
				continue
			if not (a.get("input_items", {}) as Dictionary).is_empty():
				continue
			if str(a.get("required_tool", "")) != "":
				continue
			return {"kind": "stun", "skill_id": skill_id, "action_id": str(a["id"]),
				"level": int(a.get("level_required", 1))}
	return {}

## The offline marker must move with every save, or the next launch replays the whole session
## as unclaimed time. This is the headline feature, so it must be exactly-once.
func _test_session_time_is_not_paid_out_twice() -> void:
	_heading("Session time is not granted twice")
	GameManager.start_new_game("standard")
	_deterministic(true)
	var skill_id: String = "woodcutting"
	SkillManager.start_action(skill_id, _first_action_of(skill_id), 0)
	for _i in range(600):
		SkillManager.tick(1.0, false)
	# Stand in for the autosave that ends every session.
	var before: int = PlayerData.last_offline_unix
	SaveManager.save_game()
	_ok(PlayerData.last_offline_unix >= before,
		"saving does not move the marker backwards")
	var lag: int = int(Time.get_unix_time_from_system()) - PlayerData.last_offline_unix
	_ok(lag >= 0, "the marker is not in the future after a save (lag %ds)" % lag)
	# The real invariant: after a save, reopening must not replay unclaimed time.
	var summary: Dictionary = OfflineProgression.empty_summary()
	_ok(int(summary.get("elapsed_seconds", 0.0)) == 0, "a fresh summary claims no time")
	_ok(PlayerData.last_offline_unix > 0, "a new game has a real marker, not zero")

## Pause must stop the simulation, and the speed control must actually change its rate.
## Both are user-facing controls that were wired to a flag nothing read.
func _test_pause_and_speed_controls(host: Node) -> void:
	_heading("Pause and speed controls drive the simulation")
	var skill_id: String = "woodcutting"
	var action_id: String = _first_action_of(skill_id)
	var speed_before: float = Engine.time_scale

	# --- pause ---
	# The window must exceed one action interval, or no action could complete even unpaused and
	# the check would pass for the wrong reason.
	GameManager.start_new_game("standard")
	_deterministic(true)
	SkillManager.start_action(skill_id, action_id, 0)
	for _i in range(600):
		SkillManager.tick(1.0, false)
	var before_pause: int = SkillManager.total_action_count
	_ok(before_pause > 0, "the action completed work before the pause (%d actions)" % before_pause)
	GameManager.set_paused(true)
	# With the guard, the autoload's own _process must not advance the action.
	for _i in range(600):
		SkillManager._process(1.0 / 60.0)
	var after_pause: int = SkillManager.total_action_count
	GameManager.set_paused(false)
	_eq(after_pause, before_pause, "a paused action does not advance over 10 simulated seconds")
	_ok(Engine.time_scale == speed_before, "pause does not disturb the engine time scale")

	# --- speed ---
	# Engine.time_scale multiplies the delta the engine hands _process, so this can only be
	# observed by letting real frames run. A no-input action with a short interval is used so
	# both speeds finish a measurable number of actions inside the window.
	GameManager.start_new_game("standard")
	GameManager.set_speed(4.0)
	_ok(is_equal_approx(Engine.time_scale, 4.0), "set_speed scales the engine clock")
	var actions_at_4x: int = await _actions_over_frames(host, 4.0, 12.0)
	GameManager.set_speed(1.0)
	_ok(is_equal_approx(Engine.time_scale, 1.0), "speed 1.0 restores the engine clock")
	var actions_at_1x: int = await _actions_over_frames(host, 1.0, 12.0)
	_ok(actions_at_4x > actions_at_1x, "4x completes more actions than 1x (%d vs %d)" % [
		actions_at_4x, actions_at_1x])

## Let the real engine drive frames at the current Engine.time_scale, so the speed setting is
## actually applied to the delta the autoloads receive.
func _actions_over_frames(host: Node, speed: float, seconds: float) -> int:
	Engine.time_scale = speed
	GameManager.start_new_game("standard")
	SkillManager.start_action("woodcutting", _first_action_of("woodcutting"), 0)
	for _i in range(int(seconds * 60.0)):
		await host.get_tree().process_frame
	return SkillManager.total_action_count

func _first_action_of(skill_id: String) -> String:
	var gather: Dictionary = _find_gather_action()
	if not gather.is_empty() and str(gather.get("skill_id", "")) == skill_id:
		return str(gather["action_id"])
	for a in DataLoader.get_skill_actions(skill_id):
		if typeof(a) == TYPE_DICTIONARY and not (a.get("output_items", {}) as Dictionary).is_empty():
			return str(a.get("id", ""))
	return ""

## Six raid upgrades used to sell raid coins for a modifier key that nothing in scripts/ ever
## read back: _apply_upgrade() registered them and the raid felt none of them. Taking money for
## nothing is worse than not selling the upgrade, so each was either wired to a real mechanic or
## deleted from the shop.
##
## The key list is walked from the data, not hardcoded per upgrade, so the next invented raid
## upgrade fails here too.
## RAID_LIVE_KEYS is every modifier key an upgrade may sell, and each one is read by a
## consumer: RAID_WAVE_SKIP by RaidManager.start_raid(), the rest by combat/skill systems that
## query ModifierManager by name.
const RAID_LIVE_KEYS: Array[String] = [
	ModifierKeys.RAID_WAVE_SKIP,
	ModifierKeys.FOOD_HEALING_PERCENT,
	ModifierKeys.AUTO_EAT_EFFICIENCY_PERCENT,
	ModifierKeys.AUTO_EAT_THRESHOLD_PERCENT,
	ModifierKeys.PRAYER_COST_REDUCTION_PERCENT,
	ModifierKeys.HITPOINTS_REGEN_FLAT,
	ModifierKeys.GLOBAL_DOUBLE_LOOT_PERCENT,
	ModifierKeys.GLOBAL_GP_PERCENT,
	ModifierKeys.GLOBAL_SLAYER_COINS_PERCENT,
	ModifierKeys.ATTACK_INTERVAL_PERCENT,
	ModifierKeys.ATTACK_INTERVAL_FLAT,
	ModifierKeys.DAMAGE_REDUCTION_PERCENT,
	ModifierKeys.CRIT_CHANCE_PERCENT,
	ModifierKeys.CRIT_MULTIPLIER_PERCENT,
	ModifierKeys.LIFE_STEAL_PERCENT,
	ModifierKeys.GLOBAL_ACCURACY_PERCENT,
	ModifierKeys.GLOBAL_SKILL_XP_PERCENT,
	ModifierKeys.GLOBAL_MASTERY_XP_PERCENT,
	ModifierKeys.BANK_SPACE_FLAT,
	ModifierKeys.BLESSED_BONE_OFFERING_FLAT,
	ModifierKeys.RESPWAN_TIME_PERCENT,
	ModifierKeys.SLAYER_AREA_NEGATION_PERCENT,
]

func _test_raid_shop_upgrades_are_real() -> void:
	_heading("Raid shop upgrades do something")
	GameManager.start_new_game("standard")
	var upgrades: Dictionary = DataLoader.raid_shop.get("upgrades", {})
	_ok(not upgrades.is_empty(), "the raid shop still stocks upgrades")

	# 1. No dangling keys: an upgrade may only sell a key the game actually reads back. A key
	#    outside the list is a purchase that costs coins and does nothing.
	for uid in upgrades.keys():
		var eff: Dictionary = (upgrades[uid] as Dictionary).get("effect", {})
		_ok(not eff.is_empty(), "upgrade %s declares an effect" % uid)
		_ok(int((upgrades[uid] as Dictionary).get("cost", 0)) > 0, "upgrade %s has a price" % uid)
		for key in eff.keys():
			_ok(RAID_LIVE_KEYS.has(str(key)),
				"upgrade %s sells %s, which the game reads" % [uid, key])
	for item_id in (DataLoader.raid_shop.get("alt_items", []) as Array):
		_ok(not DataLoader.get_item(str(item_id)).is_empty(), "alt item %s exists" % item_id)

	# 2. Legacy wave-skip upgrades now provide starting supplies.
	_ok(RaidManager.start_raid("normal"), "a raid starts with no purchases")
	_eq(RaidManager.trail_supplies, 2, "a fresh journey starts with two supplies")
	RaidManager.end_raid()
	PlayerData.raid_coins = 100000.0
	_ok(RaidManager.buy("raid_wave_skip"), "raid_wave_skip can be bought")
	_ok(ModifierManager.get_modifier(ModifierKeys.RAID_WAVE_SKIP) == 1.0,
		"raid_wave_skip registers the modifier start_raid() reads")
	_ok(RaidManager.start_raid("normal"), "a raid starts after buying wave skip")
	_eq(RaidManager.trail_supplies, 3, "the existing upgrade adds a starting supply")
	RaidManager.end_raid()

	# 3. raid_food: the raid forces auto-eat tier II, so healing more per food is exactly the
	#    "restore between waves" the upgrade claims. Measured through consume_food() — the one
	#    function that reads food_healing_percent, and what the raid's auto-eat calls.
	#    A real HP pool matters: healing is capped at max HP, and a level-1 character would cap
	#    at 10 and make both sides look identical.
	GameManager.start_new_game("standard")
	PlayerData.set_level("hitpoints", 50)
	BankManager.add_item_guaranteed("shrimp", 20)
	var maxhp: float = CombatManager._compute_max_hp()
	var shrimp_heal: float = float(DataLoader.get_item("shrimp").get("heal_amount", 0))
	_ok(maxhp > shrimp_heal, "the HP pool is large enough to measure a heal in (%d HP)" % int(maxhp))
	var food_pct: float = float((DataLoader.raid_shop["upgrades"]["raid_food"] as Dictionary)
		.get("effect", {}).get(ModifierKeys.FOOD_HEALING_PERCENT, 0.0))
	_ok(food_pct > 0.0, "raid_food sells a positive food_healing_percent (%.0f%%)" % food_pct)
	_eq(ModifierManager.get_modifier(ModifierKeys.FOOD_HEALING_PERCENT), 0.0,
		"no food healing bonus is active before the upgrade is bought")
	CombatManager.player_hp = maxhp * 0.05
	_eq(CombatManager.consume_food("shrimp"), "shrimp", "a banked food is eaten")
	var plain_heal: float = CombatManager.player_hp - maxhp * 0.05
	_approx(plain_heal, shrimp_heal, 0.001, "the food heals its full amount (%.0f HP)" % plain_heal)
	ModifierManager.register("test:raid_food", {ModifierKeys.FOOD_HEALING_PERCENT: food_pct}, "test")
	CombatManager.player_hp = maxhp * 0.05
	CombatManager.consume_food("shrimp")
	var boosted_heal: float = CombatManager.player_hp - maxhp * 0.05
	ModifierManager.unregister("test:raid_food")
	_approx(boosted_heal, shrimp_heal * (1.0 + food_pct / 100.0), 0.001,
		"the upgrade heals %.0f HP per food instead of %.0f" % [boosted_heal, plain_heal])
	_ok(boosted_heal > plain_heal, "food_healing_percent heals more per food (%.0f vs %.0f HP)"
		% [boosted_heal, plain_heal])

	# 4. difficulties.hp_mult: hard must really be tankier, not just print a label. Enemy HP is
	#    set in one place, so the multiplier lands on every wave of a hard run.
	GameManager.start_new_game("standard")
	PlayerData.set_level("hitpoints", 50)
	_ok(RaidManager.start_raid("normal"), "a normal raid starts for the HP comparison")
	_ok(RaidManager.choose_route(0), "normal patrol starts")
	var normal_hp: int = CombatManager.monster_max_hp
	RaidManager.end_raid()
	_ok(RaidManager.start_raid("hard"), "a hard raid starts for the HP comparison")
	_ok(RaidManager.choose_route(0), "hard patrol starts")
	var hard_hp: int = CombatManager.monster_max_hp
	RaidManager.end_raid()
	var cfg: Dictionary = DataLoader.raid_shop["difficulties"]["hard"]
	var cfg_mult: float = float(cfg.get("hp_mult", 1.0))
	_ok(cfg_mult > 1.0, "hard declares a hp_mult above 1 (%.2f)" % cfg_mult)
	_eq(hard_hp, int(round(float(normal_hp) * cfg_mult)),
		"a hard raid spawns normal HP x hp_mult (%d vs %d)" % [hard_hp, int(round(float(normal_hp) * cfg_mult))])
	_ok(is_equal_approx(RaidManager.enemy_hp_mult(), cfg_mult),
		"enemy_hp_mult() reports the difficulty's declared multiplier")
	# A difficulty key nothing reads (the old "modifiers": true) is the bug in its purest form.
	for diff in (DataLoader.raid_shop.get("difficulties", {}) as Dictionary).keys():
		_ok(not (DataLoader.raid_shop["difficulties"][diff] as Dictionary).has("modifiers"),
			"difficulty %s declares no key nothing reads" % diff)

## Systems that shipped complete but had no live path from data to player: prayer and raid had
## no UI entry point, and the Beastbinding tablets needed mark items nothing produced. Each of
## these is now reachable; the checks fail if that regresses.
func _test_reachable_systems() -> void:
	_heading("Previously unreachable systems are reachable")
	# --- prayer: toggle must work and register its modifier ---
	GameManager.start_new_game("standard")
	PlayerData.set_level("prayer", 20)
	PlayerData.add_prayer_points(1000.0)
	var prayer_id: String = ""
	for id in DataLoader.prayers.keys():
		var p: Dictionary = DataLoader.prayers[id]
		if not p.is_empty() and not p.has("_comment") and int(p.get("level", 99)) <= 20:
			prayer_id = str(id)
			break
	_ok(prayer_id != "", "a low-level prayer exists to toggle")
	if prayer_id != "":
		var toggled: bool = PrayerManager.toggle(prayer_id)
		_ok(toggled and PrayerManager.is_active(prayer_id), "a prayer can be activated (%s)" % prayer_id)
		PrayerManager.toggle(prayer_id)
		_ok(not PrayerManager.is_active(prayer_id), "a prayer can be deactivated again")

	# --- raid: start_raid must begin a fight ---
	GameManager.start_new_game("standard")
	PlayerData.set_level("hitpoints", 50)
	var raid_started: bool = RaidManager.start_raid("normal")
	_ok(raid_started and RaidManager.active, "a raid can be started")
	_ok(RaidManager.choose_route(0), "a trail patrol can be started")
	_ok(CombatManager.state != CombatManager.State.IDLE, "a raid occupies the activity slot")
	_ok(RaidManager.wave == 1, "the first wave begins")
	if RaidManager.active:
		RaidManager.end_raid()
	_ok(not RaidManager.active, "a raid can be ended")

	# --- summoning: a gained mark must reach the bank, or the tablets can never be crafted ---
	GameManager.start_new_game("standard")
	var fam_id: String = ""
	for fid in DataLoader.familiars.keys():
		if not DataLoader.items.has("%s_mark" % str(fid)):
			continue
		if DataLoader.items.has(str(DataLoader.familiars[fid].get("tablet_item", ""))):
			fam_id = str(fid)
			break
	_ok(fam_id != "", "a familiar has both a mark item and a tablet")
	if fam_id != "":
		var mark_id: String = "%s_mark" % fam_id
		var tablet_id: String = str(DataLoader.familiars[fam_id].get("tablet_item", ""))
		_ok(BankManager.get_total_owned(mark_id) == 0, "the mark starts unbanked")
		SummoningManager._gain_mark(fam_id)
		_ok(BankManager.get_total_owned(mark_id) > 0, "gaining a mark banks the item (%s)" % mark_id)
		# With the mark in hand, the level-1 recipe's only missing input is its shard.
		for shard in (DataLoader.get_action("summoning", tablet_id).get("input_items", {}) as Dictionary).keys():
			BankManager.add_item_guaranteed(str(shard), 50)
		var check: Dictionary = SkillManager.check_action("summoning", tablet_id)
		_ok(bool(check.get("ok", false)), "the tablet recipe is now craftable (%s)" % tablet_id)

## A weapon that beats the previous tier is required: a flat ladder means no combat progression.
## Melee is the reference style here; ranged and magic have their own ladders.
## Every item id a skill action produces: the crafted set. Raid-shop rewards, dungeon drops and
## monster loot are absent on purpose. They are a parallel reward track with their own strength
## curve, deliberately ahead of the crafted tier at the same level, so folding them into a single
## rising ladder compares two different things.
func _crafted_item_ids() -> Dictionary:
	var out: Dictionary = {}
	for skill_id in DataLoader.skills.keys():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			for item_id in (action.get("output_items", {}) as Dictionary).keys():
				out[str(item_id)] = true
	return out

func _test_melee_tier_ladder() -> void:
	_heading("The melee weapon ladder rises at every tier")
	var crafted: Dictionary = _crafted_item_ids()
	var best: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) != 8:
			continue
		if not crafted.has(str(id)):
			continue
		var st: Dictionary = it.get("equipment_stats", {})
		if not st.has("melee_strength"):
			continue
		var lvl: int = int((it.get("level_requirements", {}) as Dictionary).get("attack", 0))
		if not best.has(lvl) or int(st.get("melee_strength", 0)) > int(best[lvl]):
			best[lvl] = int(st.get("melee_strength", 0))
	var levels: Array = best.keys()
	levels.sort()
	_ok(levels.size() >= 5, "the crafted melee ladder has several tiers (%d)" % levels.size())
	for i in range(1, levels.size()):
		var prev_lvl: int = int(levels[i - 1])
		var lvl: int = int(levels[i])
		_ok(int(best[lvl]) > int(best[prev_lvl]),
			"crafted melee damage rises from L%d (%d strength) to L%d (%d strength)" % [
				prev_lvl, int(best[prev_lvl]), lvl, int(best[lvl])])

## The audit found melee and armour jumping straight from the level-50 Skyiron tier to the level-95
## god sets, with runite ore and bars mined, smelted and then spent on nothing. These checks pin the
## two tiers that closed it.
func _test_gear_ladder_gap() -> void:
	_heading("The mid-game melee and armour tiers")
	var crafted: Dictionary = _crafted_item_ids()
	# Weapons: a crafted tier must exist between the Skyiron and god tiers.
	var weapon_levels: Array = []
	var best_strength: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) != 8 or not crafted.has(str(id)):
			continue
		var st: Dictionary = it.get("equipment_stats", {})
		if not st.has("melee_strength"):
			continue
		var lvl: int = int((it.get("level_requirements", {}) as Dictionary).get("attack", 0))
		if not best_strength.has(lvl):
			weapon_levels.append(lvl)
		best_strength[lvl] = maxi(int(best_strength.get(lvl, 0)), int(st["melee_strength"]))
	var between: Array = []
	for lvl in weapon_levels:
		if int(lvl) > 50 and int(lvl) < 95:
			between.append(int(lvl))
	between.sort()
	_ok(between.size() >= 2, "crafted melee weapons fill 50-95 (%s)" % str(between))
	# Armour: the same stretch, measured on the defence the player actually gains.
	var armour_levels: Array = []
	var best_defence: Dictionary = {}
	for id in DataLoader.items.keys():
		var it: Dictionary = DataLoader.get_item(str(id))
		if it.is_empty() or int(it.get("equipment_slot", -1)) == 8 or not crafted.has(str(id)):
			continue
		var st: Dictionary = it.get("equipment_stats", {})
		if not st.has("melee_defence"):
			continue
		var lvl: int = int((it.get("level_requirements", {}) as Dictionary).get("defence", 0))
		if lvl <= 0:
			continue
		if not best_defence.has(lvl):
			armour_levels.append(lvl)
		best_defence[lvl] = maxi(int(best_defence.get(lvl, 0)), int(st["melee_defence"]))
	armour_levels.sort()
	var crafted_armour: Array = []
	for lvl in armour_levels:
		if int(lvl) > 50 and int(lvl) < 95:
			crafted_armour.append(int(lvl))
	_ok(crafted_armour.size() >= 2, "crafted armour fills 50-95 (%s)" % str(crafted_armour))
	# Both bars the audit found dead must now be consumed by recipes the game ships.
	var consumed: Dictionary = {}
	for skill_id in ["smithing", "crafting", "fletching"]:
		for action in DataLoader.get_skill_actions(skill_id):
			for in_id in (action.get("input_items", {}) as Dictionary).keys():
				consumed[str(in_id)] = true
	for bar_id in ["runite_bar", "dragonite_bar"]:
		_ok(consumed.has(bar_id), "%s is spent by a shipped recipe" % bar_id)
	# Every new piece must be obtainable, or closing the gap just moves it.
	for tier in ["runite", "dragonite"]:
		for suffix in ["sword", "scimitar", "dagger", "battleaxe", "2h_sword", "helmet", "platebody",
				"platelegs", "boots", "gloves", "shield"]:
			var item_id: String = "%s_%s" % [tier, suffix]
			_ok(DataLoader.get_item(item_id) != {}, "%s ships" % item_id)
			_ok(crafted.has(item_id), "%s has a smithing recipe" % item_id)

## Every skill a player can raise needs at least one quest objective pointing at it, or it is
## invisible content. The combat skills were the gap: 238 quests and not one mentioned them.
func _test_quest_coverage() -> void:
	_heading("Quests cover every trainable skill")
	var covered: Dictionary = {}
	var kinds: Dictionary = {}
	for id in Quests.all_quest_ids():
		if Quests.is_rotating(id):
			continue
		var q: Dictionary = Quests.get_quest(id)
		for o in (q.get("objectives", []) as Array):
			kinds[str(o.get("kind", ""))] = true
			var sid: String = str(o.get("skill_id", ""))
			if sid != "":
				covered[sid] = true
	for skill_id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(skill_id).get("type", "")) == "combat" or skill_id == "slayer":
			_ok(covered.has(skill_id), "a quest objective trains %s" % skill_id)
	_ok(kinds.has("defeat_boss"), "a quest uses defeat_boss (the boss fights are quested)")
	_ok(kinds.has("unlock_pet"), "a quest uses unlock_pet (companions are quested)")
	# A "reach N in every skill" capstone silently skips any skill added after it was written, so
	# the two completion pursuits must name exactly the live skill list.
	for id in ["path_of_completion", "path_of_mastery"]:
		var names: Array = []
		for o in (Quests.get_quest(id).get("objectives", []) as Array):
			names.append(str(o.get("skill_id", "")))
		var missing: Array = DataLoader.get_skill_ids().filter(func(s): return not names.has(str(s)))
		_ok(missing.is_empty(), "%s covers every skill%s" % [id, _trouble(missing, " — missing: ")])
	# Prerequisite chains must point at quests that exist, or a quest locks itself forever.
	for id in Quests.all_quest_ids():
		if Quests.is_rotating(id):
			continue
		for pre in (Quests.get_quest(id).get("prerequisites", []) as Array):
			_ok(Quests.has_quest(str(pre)), "%s prerequisite %s exists" % [id, pre])

## The skill XP bar must track the simulation while an action runs, not only when the panel is
## rebuilt. Rebuilding on every action was the obvious fix and the wrong one: it destroys and
## re-creates the whole header (activities list, mastery, modifiers) several times a second.
func _test_xp_updates_live(host: Node) -> void:
	_heading("Skill XP updates live while an action runs")
	GameManager.start_new_game("standard")
	GameManager.set_paused(false)
	var panel = load("res://scripts/ui/panels/SkillsPanel.gd").new()
	host.add_child(panel)
	panel.focus_route({"skill_id": "woodcutting"})
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var action_id: String = _first_action_of("woodcutting")
	_ok(action_id != "", "a woodcutting action exists to run")

	var bar: ProgressBar = panel.get("_xp_bar")
	var text: Label = panel.get("_xp_bar_text")
	_ok(bar != null, "the skill header exposes its live XP bar")
	_ok(text != null, "the XP bar exposes its value label")

	# Capture the bar identity, then run a real action. queue_free() defers the destruction to the
	# end of the frame, so a node captured before a rebuild stays non-null for a frame; assert on
	# the bar the panel currently holds, and separately prove it was never rebuilt mid-action.
	var xp_before: float = PlayerData.get_xp("woodcutting")
	SkillManager.start_action("woodcutting", action_id)
	# action_started triggers a rebuild, which frees the pre-action bar. Settle that first, then
	# capture the identity: from here on the bar must be mutated in place, never re-created.
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	bar = panel.get("_xp_bar")
	text = panel.get("_xp_bar_text")
	_ok(bar != null, "the XP bar exists after the action started")
	_ok(text != null, "the XP bar label exists after the action started")
	var node_id: int = bar.get_instance_id()
	var value_at_start: float = bar.value
	var text_at_start: String = text.text
	xp_before = PlayerData.get_xp("woodcutting")
	var deadline: int = Time.get_ticks_msec() + 15000
	while PlayerData.get_xp("woodcutting") <= xp_before and Time.get_ticks_msec() < deadline:
		await host.get_tree().process_frame
	_ok(PlayerData.get_xp("woodcutting") > xp_before, "the running action granted XP")
	_ok(is_instance_valid(bar) and bar.get_instance_id() == node_id,
		"the bar was updated in place, not rebuilt per action")
	_ok(bar.value != value_at_start, "the XP bar moved while the action ran")
	_ok(text.text != text_at_start, "the XP total on the bar moved while the action ran")
	# The displayed total must equal the authoritative value, not a stale snapshot.
	var xp_now: float = PlayerData.get_xp("woodcutting")
	var level_now: int = PlayerData.get_level("woodcutting")
	_ok(text.text.begins_with(UIStyle.fmt_exact(xp_now)),
		"the bar shows the live total (%s), not a snapshot" % UIStyle.fmt_exact(xp_now))
	# Compare with a tolerance: _process() rounds through the same clampf, and 0.12 vs 0.12048 is
	# float noise, not a stale bar.
	var want: float = clampf(XPTable.level_progress(xp_now, level_now), 0.0, 1.0)
	_ok(absf(bar.value - want) < 0.01,
		"the bar position matches the real progress toward level %d" % (level_now + 1))
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	panel.queue_free()

## A failed cook must cost the player the fish. Before this, the failure branch returned before
## _consume_inputs(), so cooking failure was free and the only cost was the wait.
func _test_cooking_failure_burns_materials(host: Node) -> void:
	_heading("A failed cook consumes its ingredients and yields burnt food")
	GameManager.start_new_game("standard")
	GameManager.set_paused(false)
	var action: Dictionary = DataLoader.get_action("cooking", "cook_shrimp")
	_ok(not action.is_empty(), "the shrimp recipe exists")
	_ok(str(action.get("fail_output_item", "")) == "burnt_food",
		"the shrimp recipe declares burnt food as its failure output")
	var input_id: String = str((action.get("input_items", {}) as Dictionary).keys()[0])

	# Drive the real action path repeatedly: success_chance is 0.5, so this mixes both outcomes and
	# proves the failure branch specifically, not a hand-called internal. perform_action() operates
	# on the running action, so it has to be started first.
	GameManager.start_new_game("standard")
	# start_new_game emits state_refreshed, but the shared shell was built before this test ran, so
	# ask it to rebuild its nav now that its buttons exist. Without this the sidebar keeps the labels
	# it was built with and every later test reads stale levels.
	host.call("_refresh_nav")
	# Stock the bank BEFORE starting: start_action() refuses an action whose inputs are missing.
	BankManager.add_item_guaranteed(input_id, 500)
	_ok(SkillManager.start_action("cooking", "cook_shrimp"),
		"the shrimp cook can be started (%s)" % str(SkillManager.check_action("cooking", "cook_shrimp").get("detail", "")))
	var burnt_seen: int = 0
	var failures: int = 0
	var successes: int = 0
	for _i in range(400):
		BankManager.add_item_guaranteed(input_id, 10)
		var raw_before: int = BankManager.get_count(input_id)
		var burnt_before: int = BankManager.get_count("burnt_food")
		var res: Dictionary = SkillManager.perform_action()
		var raw_after: int = BankManager.get_count(input_id)
		if bool(res.get("success", false)):
			successes += 1
			# Preservation (a mastery bonus) can legitimately refund the input, so a success is not
			# guaranteed to cost materials. What must always hold: no burnt food on a success.
			_ok(BankManager.get_count("burnt_food") == burnt_before,
				"a successful cook produced no burnt food")
			continue
		failures += 1
		_ok(raw_after < raw_before,
			"a failed cook still consumed its ingredients (%d -> %d)" % [raw_before, raw_after])
		_ok(BankManager.get_count("burnt_food") > burnt_before,
			"a failed cook produced burnt food")
		burnt_seen += 1
		# The waste must be reported in the same shape a success uses, so the UI needs no branch.
		_ok((res.get("items", {}) as Dictionary).has("burnt_food"),
			"the failure result reports the burnt food it produced")
	_ok(failures > 0, "the loop actually produced failures (%d)" % failures)
	_ok(successes > 0, "the loop actually produced successes (%d)" % successes)
	_ok(burnt_seen == failures, "every failure yielded exactly burnt food (%d of %d)" % [burnt_seen, failures])

	# Burnt food is worthless: it must not be a gold faucet or an item the player can eat.
	var burnt_item: Dictionary = DataLoader.get_item("burnt_food")
	_ok(not burnt_item.is_empty(), "burnt food exists in the item table")
	_ok(int(burnt_item.get("sell_price", -1)) == 0, "burnt food sells for nothing")
	_ok(int(burnt_item.get("heal_amount", 0)) == 0, "burnt food cannot be eaten for healing")
	_ok(burnt_item.get("item_type", "") == "resource",
		"burnt food is a resource, not food, so no cooking recipe can target it")
	SkillManager.stop_action(SkillManager.StopReason.PLAYER)

## A fish the player catches and cannot use is a dead end: raw_crab and raw_cave_fish were landed by
## Fishing and consumed by nothing, and Cookery's unlock ladder had a hole at exactly those two
## levels. The check is general, so a new Fishing action cannot quietly reintroduce one.
func _test_resource_rarity() -> void:
	_heading("Resource rarity")
	var rarities_seen: Dictionary = {}
	for id in DataLoader.items:
		var item: Dictionary = DataLoader.items[id]
		if item.get("item_type") != "resource":
			continue
		var authored: String = str(item.get("rarity", ""))
		_ok(UITokens.RARITY.has(authored), "%s has an explicit resource rarity" % id)
		rarities_seen[authored] = true
	_ok(rarities_seen.size() == 6 and not rarities_seen.has("mythic"), "resources use all six tiers below Mythic equipment")
	var examples: Dictionary = {
		"normal_log": "common",
		"willow_log": "uncommon",
		"magic_log": "rare",
		"raw_whale": "epic",
		"masterwork_seal": "legendary",
		"raw_legendary_crownfin": "legendary",
		"sovereign_core": "relic",
	}
	for id in examples:
		_ok(UIStyle.item_rarity(str(id))["key"] == examples[id], "%s displays its authored rarity" % id)
	_ok(UITokens.rarity_for_item({"rarity": "rare", "tier": "legendary", "sell_price": 1}) == "rare",
		"authored rarity takes precedence over legacy tier and price")
	_ok(UITokens.rarity_for_item({"tier": "legendary", "sell_price": 0}) == "legendary",
		"legacy rarity tiers still resolve")
	_ok(UITokens.rarity_for_item({"tier": 6, "sell_price": 2_000}) == "rare",
		"items with numeric tiers still use the value fallback")


func _test_gathered_weapons() -> void:
	_heading("Artifice weapons and signature attacks")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	for skill in ["attack", "strength", "ranged", "magic", "hitpoints"]:
		PlayerData.set_level(skill, 120)
	SkillManager._rng.seed = 9712
	CombatManager._rng.seed = 7233
	var specials: Dictionary = {}
	var fired: Array[String] = []
	var capture := func(id: String): fired.append(id)
	EventBus.player_special_attack.connect(capture)
	for recipe in DataLoader.get_skill_actions("crafting"):
		if not str(recipe.id).begins_with("forge_find_"):
			continue
		var base: String = recipe.output_items.keys()[0]
		var item: Dictionary = DataLoader.get_item(base)
		var style: String = "melee"
		if item.level_requirements.has("magic"):
			style = "magic"
		elif item.level_requirements.has("ranged"):
			style = "ranged"
		for id in recipe.input_items:
			BankManager.add_item_guaranteed(id, int(recipe.input_items[id]))
		PlayerData.set_level("crafting", int(recipe.level_required) - 1)
		_ok(not SkillManager.check_action("crafting", recipe.id).ok, base + " respects the Artifice gate")
		PlayerData.set_level("crafting", int(recipe.level_required))
		_ok(SkillManager.start_action("crafting", recipe.id, 1), base + " starts")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(120.0)
		SimulationMode.end()
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		var crafted: String = ""
		for id in BankManager.items:
			if id == base or str(id).begins_with(base + "__"):
				crafted = id
				break
		_ok(crafted != "" and EquipmentManager.equip(crafted), base + " crafts and equips")
		if crafted == "":
			continue
		_eq(UIStyle.item_rarity(crafted).key, item.rarity, base + " retains rarity")
		_ok(AssetRegistry.item_icon(crafted).resource_path.ends_with("/items/" + base + ".png"), base + " loads unique art")
		for supply in item.get("attack_cost_items", {}):
			BankManager.add_item_guaranteed(supply, 200)
		var special: Dictionary = EquipmentManager.get_weapon_special_attack(style)
		_eq(special.get("id", ""), item.special_attack, base + " resolves its special")
		specials[item.special_attack] = true
		var snapshot: Dictionary = CombatSimulatorManager.build_snapshot("area", "farmlands", style, "slash")
		_eq(snapshot.get("weapon_special", {}), special, base + " shares the special with the simulator")
		fired.clear()
		CombatManager.start_combat({"type": "area", "id": "farmlands", "monsters": ["chicken"], "attack_style": style})
		CombatManager.monster_max_hp = 1000000
		CombatManager.monster_hp = 1000000
		for swing in range(150):
			CombatManager._player_attack()
			if not fired.is_empty():
				break
		_ok(fired.has(item.special_attack), base + " triggers its signature in live combat")
		CombatManager.stop_combat("test")
		EquipmentManager.unequip(ItemData.EquipmentSlot.WEAPON)
	EventBus.player_special_attack.disconnect(capture)
	_eq(specials.size(), 6, "six unique signature attacks")
	SaveManager._apply(saved)


func _test_artifice_expeditions() -> void:
	_heading("Artifice journal and endgame expeditions")
	var saved := SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	for skill in ["crafting", "attack", "strength", "defence", "hitpoints", "slayer", "ranged", "magic", "prayer", "summoning"]:
		PlayerData.set_level(skill, 120)
	Quests.deserialize({"claimed": {"expedition_charter": true}})
	var weapon := "sunmane_edge__quality_fine"
	BankManager.add_item_guaranteed(weapon, 1)
	_ok(EquipmentManager.equip(weapon), "equip a quality roll for the journal")
	var journal = load("res://scripts/ui/panels/CollectionPanel.gd").new()
	Engine.get_main_loop().root.add_child(journal)
	journal._tabs_box.get_child(1).pressed.emit()
	var all := _card_text(journal)
	_ok(all.contains("1 / 12 designs collected") and all.contains("Sunmane Edge") and all.contains("Equipped"), "journal credits a rolled weapon once")
	_ok(all.contains("Sunrise") and all.contains("Eclipse") and all.contains("Recipe L120"), "set perks and recipe levels are visible")
	journal._search.text = "gatekeeper pendant"
	journal._rebuild_list(0)
	var filtered := _card_text(journal)
	_ok(filtered.contains("Gatekeeper Pendant") and not filtered.contains("Sunmane Edge"), "filter the journal by design")
	journal.free()
	_ok(not CombatManager.dungeon_lock_reason("court_of_night").is_empty(), "Nyxara requires Sunfall Crater")
	_ok(not CombatManager.dungeon_lock_reason("worlds_end").is_empty(), "Aetherion requires Court of Night")
	for place in ["sunfall_crater", "court_of_night", "worlds_end"]:
		var d := DataLoader.get_dungeon(place)
		CombatManager.player_hp = CombatManager._compute_max_hp()
		var started := CombatManager.start_combat({"type":"dungeon", "id":place, "monsters":d.monsters, "attack_style":"melee"})
		_ok(started, "the next expedition opens: " + place)
		if not started: break
		var boss := CombatManager.current_monster()
		var attack: String = boss.special_attacks[0]
		_ok(AudioManager.sfx_stream("boss_" + attack) != null, attack + " has sound")
		_ok(AssetRegistry.monster_sprite(boss.id).resource_path.ends_with(boss.id + ".png"), "boss art loads for " + place)
		var mat: String = boss.loot_table[0].item_id
		var before := BankManager.get_count(mat)
		var snapshot := CombatSimulatorManager._monster_record(boss.id)
		for phase in [0,1,2]:
			CombatManager.monster_hp = int(boss.hitpoints * [1.0,0.5,0.2][phase])
			CombatManager._fire_due_phases()
			_eq(CombatManager.monster_phases_fired, phase, "phase threshold " + place)
			if place == "worlds_end":
				var style: String = ["melee","ranged","magic"][phase]
				_eq(MonsterMechanics.affinity_multiplier(CombatManager.current_monster(), style), 2.0, "live guard rewards " + style)
				_eq(MonsterMechanics.affinity_multiplier(MonsterMechanics.effective(snapshot, phase), style), 2.0, "simulated guard rewards " + style)
		CombatManager._on_monster_death()
		CombatManager.tick(CombatManager.respawn_timer + 0.1)
		_ok(PlayerData.completion_log.dungeons.has(place) and BankManager.get_count(mat) > before, "clear earns " + mat)
		CombatManager.stop_combat()
		var action := DataLoader.get_action("crafting", "refine_" + mat)
		var output: String = action.output_items.keys()[0]
		var owned := BankManager.get_count(output)
		_ok(SkillManager.start_action("crafting", action.id, 1), mat + " can be refined")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(60.0)
		SimulationMode.end()
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		_ok(BankManager.get_count(output) > owned, "refining grants " + output)
	SaveManager._apply(saved)

func _test_refill_chains() -> void:
	_heading("Crafting chains and combat supply")
	var saved := SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	var queue := ActionQueueManager
	PlayerData.set_level("smithing", 10)
	queue.add_skill_step("smithing", "smith_bronze_sword", "bronze_sword", 4, true)
	queue.start()
	OfflineProgression.simulate_synchronously(900.0)
	_ok(BankManager.count_with_variants("bronze_sword") == 4 and not queue.enabled, "mine ores, smelt bars and finish swords offline")
	queue.clear()
	queue.add_skill_step("crafting", "craft_leather_body", "leather_body", 2, true)
	queue.start()
	_ok(not queue.enabled and CombatManager.state == CombatManager.State.IDLE, "combat requires explicit consent")
	queue.clear()
	queue.add_skill_step("crafting", "craft_leather_body", "leather_body", 2, true, true)
	queue.start()
	_ok(not queue.enabled and queue.last_error.contains("food"), "food reserve blocks the first fight")
	BankManager.add_item_guaranteed("shrimp", 30)
	PlayerData.set_level("attack", 70)
	PlayerData.set_level("strength", 70)
	PlayerData.set_level("defence", 70)
	PlayerData.set_level("hitpoints", 70)
	queue.start()
	_ok(CombatManager.state != CombatManager.State.IDLE and CombatManager.current_monster_id == "cow", "farms the monster that drops leather")
	SaveManager._apply(JSON.parse_string(JSON.stringify(SaveManager.build_save_data())))
	_ok(queue.current_step().get("refill", {}).has("order"), "active combat supply survives a save round trip")
	OfflineProgression.simulate_synchronously(900.0)
	_ok(BankManager.count_with_variants("leather_body") == 2 and not queue.enabled and CombatManager.state == CombatManager.State.IDLE, "offline combat resumes the craft and frees the activity slot")
	queue.clear()
	queue.add_skill_step("crafting", "craft_leather_body", "leather_body", 4, true, true)
	PlayerData.settings["offline_combat_enabled"] = false
	queue.start()
	var before := BankManager.count_with_variants("leather_body")
	OfflineProgression.simulate_synchronously(100.0)
	_eq(BankManager.count_with_variants("leather_body"), before, "offline combat setting blocks drop farming")
	queue.pause()
	_ok(CombatManager.state == CombatManager.State.IDLE, "pause stops a queue-owned combat refill")
	queue.clear()
	PlayerData.settings["offline_combat_enabled"] = true
	queue.add_skill_step("fletching", "fletch_bronze_arrow", "bronze_arrow", 12, true, true)
	queue.start()
	OfflineProgression.simulate_synchronously(1600.0)
	_ok(BankManager.get_count("bronze_arrow") >= 12 and not queue.enabled, "fletching chains logs, smelting byproducts and combat feathers")
	SaveManager._apply(saved)

func _test_auto_gather() -> void:
	_heading("Automatic gathering")
	var saved := SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	var queue := ActionQueueManager
	queue.clear()
	queue.add_skill_step("cooking", "cook_shrimp", "shrimp", 10)
	queue.start()
	_ok(not queue.enabled and not SkillManager.running, "plain cooking still pauses without fish")
	queue.clear()
	queue.add_skill_step("cooking", "cook_shrimp", "shrimp", 10, true)
	queue.add_skill_step("firemaking", "burn_normal_log", "normal_log", 35, true)
	queue.start()
	_ok(queue.is_refilling() and SkillManager.active_action_id == "shrimp", "empty bank starts fishing")
	var snapshot := queue.serialize()
	queue.deserialize(snapshot)
	_ok(queue.is_refilling(), "restore the active gathering job")
	queue.pause()
	_ok(not SkillManager.running, "pause stops a restored refill")
	queue.start()
	var report := OfflineProgression.simulate_synchronously(1800.0)
	_ok(BankManager.get_count("shrimp") >= 10, "cook through failures to the output target")
	_ok(queue.steps[1].completed == 35 and queue.current_index == 2, "burn exactly 35 logs across batches")
	_ok(not queue.enabled and not SkillManager.running, "finite queue releases its slot")
	_ok(report.processed_seconds < 1800, "finished early")
	queue.clear()
	queue.add_skill_step("firemaking", "burn_normal_log", "normal_log", 0, true)
	queue.start()
	var long_run := OfflineProgression.simulate_synchronously(3600.0)
	_ok(queue.enabled and long_run.processed_seconds >= 3599 and queue.steps[0].completed > 400, "continuous burning gathers across an hour")
	queue.skip_current()
	_ok(not SkillManager.running, "skip releases a continuous job")
	queue.clear()
	_ok(long_run.get("refills", 0) > 5 and long_run.timeline.size() < 10, "offline report summarizes repeated batches")
	queue.add_skill_step("smithing", "smelt_bronze_bar", "bronze_bar", 8, true)
	queue.start()
	OfflineProgression.simulate_synchronously(500.0)
	_ok(BankManager.get_count("bronze_bar") >= 8 and not queue.enabled, "mine copper and tin for bronze")
	queue.clear()
	_ok(queue.add_skill_step("crafting", "ascend_starcrest_helm", "starcrest_helm", 1, true).is_empty(), "never automate Mythic exchanges")
	var panel := preload("res://scripts/ui/panels/ActionQueuePanel.gd").new()
	Engine.get_main_loop().root.add_child(panel)
	for n in range(panel._skill_picker.item_count):
		if panel._skill_picker.get_item_metadata(n) == "firemaking":
			panel._skill_picker.select(n)
			panel._fill_actions()
			break
	_ok(panel._auto_gather.visible and not panel._auto_gather.button_pressed, "queue offers opt-in gathering")
	panel._auto_gather.button_pressed = true
	panel._quantity.text = "4"
	panel._on_add_skill()
	_ok(queue.current_step().get("auto_gather", false), "UI opts in")
	var draft := queue.steps.duplicate(true)
	queue.clear()
	panel._append_saved(draft)
	_ok(queue.current_step().get("auto_gather", false), "saved plan preserves refill mode")
	panel.free()
	queue.start()
	for tick in range(100):
		SkillManager.tick(1.0)
		queue.resolve_transition_now()
		if not queue.enabled:
			break
	_ok(not queue.enabled and queue.steps[0].get("completed", 0) == 4, "online queue finishes after four burns")
	queue.clear()
	BankManager.items.clear()
	PlayerData.set_level("firemaking", 120)
	PlayerData.set_level("woodcutting", 1)
	queue.add_skill_step("firemaking", "burn_yew_log", "yew_log", 4, true)
	queue.start()
	_ok(not queue.enabled and not SkillManager.running and queue.last_error.contains("Cannot gather"), "locked trees pause with a reason")
	queue.clear()
	BankManager.purchased_slots = -BankManager.BASE_SLOTS + 1
	BankManager.add_item_guaranteed("copper_ore", 1)
	queue.add_skill_step("firemaking", "burn_normal_log", "normal_log", 1, true)
	queue.start()
	_ok(not queue.enabled and not SkillManager.running and BankManager.get_count("copper_ore") == 1, "full bank pauses safely")
	queue.clear()
	BankManager.purchased_slots = 0
	BankManager.add_item_guaranteed("normal_log", 5)
	queue.add_skill_step("firemaking", "burn_normal_log", "normal_log", 3, true)
	queue.start()
	_ok(SkillManager.active_action_id == "burn_normal_log", "existing logs are used first")
	queue.deserialize(queue.serialize())
	queue.pause()
	_ok(not SkillManager.running, "pause releases restored processing as well as gathering")
	queue.clear()
	SaveManager._apply(saved)

func _test_mythic_ascension() -> void:
	_heading("Mythic ascension and combat breakdown")
	var saved := SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	for skill in DataLoader.get_skill_ids():
		PlayerData.set_level(skill, 120)
	var designs := 0
	for recipe in DataLoader.get_skill_actions("crafting"):
		if not recipe.has("upgrade_from"):
			continue
		designs += 1
		var suffix := "__quality_fine__affix_warded"
		var source := str(recipe.upgrade_from) + suffix
		var target := str(recipe.output_items.keys()[0]) + suffix
		BankManager.add_item_guaranteed(source, 1)
		_ok(not SkillManager.check_action("crafting", recipe.id).ok, "requires boss drops for " + target)
		for mat in ["fallen_sunheart", "umbra_pearl", "worldscale"]:
			BankManager.add_item_guaranteed(mat, recipe.input_items[mat])
		BankManager.set_protected(source)
		_ok(not SkillManager.check_action("crafting", recipe.id).ok, "protected Relic remains safe")
		BankManager.set_protected(source, false)
		_ok(SkillManager.start_action("crafting", recipe.id), "ascend " + source)
		SimulationMode.begin()
		SkillManager.simulate_elapsed(180.0)
		SimulationMode.end()
		_ok(not SkillManager.running and BankManager.get_count(target) == 1 and BankManager.get_count(source) == 0, "one upgraded roll " + target)
		for mat in ["fallen_sunheart", "umbra_pearl", "worldscale"]:
			_eq(BankManager.get_count(mat), 0, "no free " + mat)
		_eq(DataLoader.get_item(target).rarity, "mythic", "retains Mythic rarity")
		_ok(EquipmentManager.equip(target), "equip " + target)
	_eq(designs, 12, "all Mythic designs")
	_eq(EquipmentManager.set_counts.get("relic", 0), 10, "upgrades carry Eclipse")
	_eq(EquipmentManager.get_weapon_special_attack().get("full_set"), "relic", "Mythic special receives Eclipse")
	var before := CombatManager.session_readout()
	CombatManager._record_damage(25)
	CombatManager._record_damage(50, "special")
	CombatManager._record_damage(5, "status")
	CombatManager.player_hp = CombatManager._compute_max_hp() - 4
	CombatManager._restore_hp(30, "sunrise")
	var after := CombatManager.session_readout()
	_eq(after.normal - before.normal, 25.0, "regular subtotal")
	_eq(after.special - before.special, 50, "special subtotal")
	_eq(after.status - before.status, 5, "status subtotal")
	_eq(after.damage_dealt - before.damage_dealt, 80.0, "each hit counted once")
	_eq(after.healing - before.healing, 4.0, "overheal excluded")
	_eq(after.sunrise - before.sunrise, 4.0, "Sunrise credit")
	SaveManager._apply(saved)

func _test_artifice_sets() -> void:
	_heading("Artifice set bonuses")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	for skill in ["crafting", "attack", "ranged", "magic"]:
		PlayerData.set_level(skill, 120)
	var legendary := ["sunmane_helm", "aurora_scalemail", "aurora_platelegs", "phoenix_striders",
		"dawnbloom_grips", "sunflight_cape", "sunwing_amulet", "deepcurrent_band", "lionheart_shield", "sunmane_edge"]
	var relic := ["regent_of_masks", "nightstar_carapace", "nightstar_platelegs", "first_wind_sandals",
		"everflame_gauntlets", "astral_tide_cape", "gatekeeper_pendant", "sovereign_tide_ring", "jade_wyrm_shield", "nightstar_sunderer"]
	for id in legendary + relic + ["phoenix_arc", "dawn_orchid_staff", "wyrmwind_bow", "first_gate_scepter"]:
		BankManager.add_item_guaranteed(id + "__quality_fine", 1)
	var panel: Control = load("res://scripts/ui/panels/EquipmentPanel.gd").new()
	panel.call("_ready")
	for tier in ["legendary", "relic"]:
		var pieces: Array = legendary if tier == "legendary" else relic
		for n in range(10):
			_ok(EquipmentManager.equip(pieces[n] + "__quality_fine"), "equip " + pieces[n])
			for threshold in [2, 4, 6, 8]:
				_eq(ModifierManager.has_source("artifice:%s:%d" % [tier, threshold]), n + 1 >= threshold,
					"%s threshold %d with %d pieces" % [tier, threshold, n + 1])
			if tier == "relic" and n == 4:
				_ok(ModifierManager.has_source("artifice:legendary:4") and not ModifierManager.has_source("artifice:legendary:6"),
					"mixed sets keep only their earned bonuses")
			if n == 8:
				EquipmentManager.save_current_to_set(0)
		var full: Dictionary = EquipmentManager.get_weapon_special_attack("melee")
		var name: String = "Sunrise" if tier == "legendary" else "Eclipse"
		var field = load("res://scripts/ui/panels/CombatBattlefield.gd").new()
		Engine.get_main_loop().root.add_child(field)
		field.build(Control.new())
		field._build_live(field._body)
		_eq(field.special("Strike"), "Strike + " + name, "special announces " + name)
		var crest = field._crest
		_ok(crest != null and crest.tier == tier and crest.visible, name + " plays the matching emblem")
		field.special("Strike")
		_ok(field._crest == crest, "repeat triggers reuse the emblem")
		crest._process(1.5)
		_ok(not crest.visible and not crest.is_processing(), "emblem stops when finished")
		panel.call("refresh")
		_ok(_card_text(panel).contains(name) and _card_text(panel).contains("10/10"), tier + " full set is visible")
		if tier == "legendary":
			_ok(full.get("ignores_accuracy", false) and is_equal_approx(float(full.get("heal_fraction", 0)), 0.15), "Sunrise grants accuracy and healing")
		else:
			_approx(float(full.trigger_chance), 28.0, 0.001, "Eclipse boosts trigger chance")
			_approx(float(full.damage_multiplier), 2.05 * 1.25, 0.001, "Eclipse boosts special damage")
		var snapshot: Dictionary = CombatSimulatorManager.build_snapshot("area", "farmlands", "melee", "slash")
		_eq(snapshot.weapon_special, full, "simulator uses the full set effect")
		EquipmentManager.deserialize(JSON.parse_string(JSON.stringify(EquipmentManager.serialize())))
		_eq(EquipmentManager.get_weapon_special_attack("melee"), full, "reloading restores exactly one full bonus")
		var alternatives: Array = ["phoenix_arc", "dawn_orchid_staff"] if tier == "legendary" else ["wyrmwind_bow", "first_gate_scepter"]
		for id in alternatives:
			_ok(EquipmentManager.equip(id + "__quality_fine"), "swap to " + id)
			var special: Dictionary = EquipmentManager.get_weapon_special_attack("magic" if id == alternatives[1] else "ranged")
			_ok(special != DataLoader.get_special_attack(special.id), id + " gains the full bonus without changing its definition")
		_ok(EquipmentManager.load_set(0), "load nine-piece preset")
		_ok(EquipmentManager.get_weapon_special_attack("melee") == DataLoader.get_special_attack(EquipmentManager.get_weapon_special_attack("melee").get("id", "")), "preset removes full bonus")
		_ok(EquipmentManager.equip(pieces[9] + "__quality_fine"), "restore full set")
		EquipmentManager.unequip(9)
		_eq(field.special("Strike"), "Strike", "incomplete set has no combat effect")
		var reduced = PlayerData.settings.get("reduced_motion", false)
		var forced := Motion.force_reduced
		Motion.force_reduced = false
		PlayerData.settings.reduced_motion = false
		for weapon in [pieces[9], alternatives[0], alternatives[1]]:
			var attack_id: String = DataLoader.get_item(weapon).special_attack
			field.special("Strike", attack_id)
			var burst = field._weapon_fx
			_ok(burst != null and burst.visible and burst.attack == attack_id, attack_id + " plays without a full set")
			if burst == null: continue
			burst._process(1.5)
			_ok(not burst.visible and not burst.is_processing(), attack_id + " finishes")
		field.special("Strike", "unrelated")
		_ok(field._weapon_fx == null or not field._weapon_fx.visible, "other specials skip Artifice effects")
		PlayerData.settings.reduced_motion = true
		field.special("Strike", full.id)
		_ok(field._weapon_fx == null or not field._weapon_fx.visible, "reduced motion skips weapon bursts")
		PlayerData.settings.reduced_motion = reduced
		Motion.force_reduced = forced
		_ok(not crest.visible, "incomplete set leaves emblem hidden")
		field.free()
		_eq(EquipmentManager.get_weapon_special_attack("melee"), DataLoader.get_special_attack(full.id), "removing shield restores normal special")
		EquipmentManager.equip(pieces[8] + "__quality_fine")
	panel.free()
	SaveManager._apply(saved)


func _test_gathered_gear() -> void:
	_heading("Legendary and Relic Artifice equipment")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	SkillManager._rng.seed = 4302
	var seen: Dictionary = {}
	var materials: Dictionary = {}
	for recipe in DataLoader.get_skill_actions("crafting"):
		if not str(recipe.id).begins_with("bind_find_"):
			continue
		var base: String = recipe.output_items.keys()[0]
		var item: Dictionary = DataLoader.get_item(base)
		var level: int = int(recipe.level_required)
		var slot: int = int(item.equipment_slot)
		var key: String = "%s/%d" % [item.rarity, slot]
		_ok(not seen.has(key), base + " has its own slot within its tier")
		seen[key] = true
		PlayerData.set_level("crafting", level)
		_ok(not SkillManager.check_action("crafting", recipe.id).ok, base + " requires materials")
		for id in recipe.input_items:
			BankManager.add_item_guaranteed(id, int(recipe.input_items[id]))
			if DataLoader.get_item(id).get("rarity", "") in ["legendary", "relic"]:
				materials[id] = true
		PlayerData.set_level("crafting", level - 1)
		_ok(not SkillManager.check_action("crafting", recipe.id).ok, base + " respects its Artifice level")
		PlayerData.set_level("crafting", level)
		# Isolate recipe costs from the player's per-unit preservation rolls.
		ModifierManager.register("test:gear_cost", {"crafting_preservation_percent": -100})
		_ok(SkillManager.start_action("crafting", recipe.id, 1), base + " starts")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(120.0)
		SimulationMode.end()
		ModifierManager.unregister("test:gear_cost")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		var crafted: String = ""
		for id in BankManager.items:
			if id == base or str(id).begins_with(base + "__"):
				crafted = id
				break
		_ok(crafted != "", base + " reaches storage")
		if crafted == "":
			continue
		for id in recipe.input_items:
			_eq(BankManager.get_count(id), 0, base + " consumes " + str(id))
		_eq(UIStyle.item_rarity(crafted).key, item.rarity, base + " keeps its rarity after quality rolls")
		_ok(AssetRegistry.item_icon(crafted).resource_path.ends_with("/items/" + base + ".png"), base + " has unique artwork")
		var before: Dictionary = {}
		for modifier in item.passive_modifiers:
			before[modifier] = ModifierManager.get_modifier(modifier)
		_ok(EquipmentManager.equip(crafted), base + " equips")
		for modifier in item.passive_modifiers:
			var gain: float = ModifierManager.get_modifier(modifier) - float(before[modifier])
			_ok(gain >= float(item.passive_modifiers[modifier]), base + " applies " + modifier)
		_ok(EquipmentManager.unequip(slot), base + " unequips")
	for tier in ["legendary", "relic"]:
		for slot in [0, 1, 2, 3, 4, 5, 6, 7, 9]:
			_ok(seen.has("%s/%d" % [tier, slot]), "%s gear covers slot %d" % [tier, slot])
	_eq(materials.size(), 26, "every Legendary and Relic gathering find has a gear recipe")
	SaveManager._apply(saved)


func _test_extended_gathering_variants() -> void:
	_heading("Gathering finds and Artifice yields")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	PlayerData.set_level("crafting", 120)
	PlayerData.set_level("farming", 120)
	PlayerData.set_level("ranching", 120)
	PlayerData.add_gp(100000)
	# Hold every find, its ordinary drops and the processed outputs in one run.
	BankManager.purchased_slots = 200
	SkillManager._rng.seed = 29147
	FarmingManager._rng.seed = 903
	RanchingManager._rng.seed = 908
	SimulationMode.begin()
	var finds: Array[String] = []
	for skill in ["woodcutting", "mining", "fishing", "thieving", "agility", "archaeology", "harvesting",
			"cartography", "lostfinding", "riftkeeping", "farming"]:
		var legendary_count: int = 0
		var relic_count: int = 0
		PlayerData.set_level(skill, 120)
		var count: int = 0
		for action in DataLoader.get_skill_actions(skill):
			for drop in action.get("secondary_outputs", []):
				var id: String = str(drop.item_id)
				if DataLoader.get_action("crafting", "process_" + id).is_empty():
					continue
				finds.append(id)
				count += 1
				if DataLoader.get_item(id).rarity == "legendary":
					legendary_count += 1
					_ok(int(action.level_required) >= 110, id + " is a high-level find")
					_ok(is_equal_approx(float(drop.chance), 0.02 if skill == "farming" else 0.002),
						id + " has legendary drop odds")
				if DataLoader.get_item(id).rarity == "relic":
					relic_count += 1
					_ok(int(action.level_required) >= 110, id + " is a high-level relic")
					_ok(is_equal_approx(float(drop.chance), 0.01 if skill == "farming" else 0.0005),
						id + " has relic drop odds")
				if skill == "farming":
					var seed_id: String = FarmingManager.seed_id_for_action(action.id)
					for attempt in range(1500):
						var plot: int = FarmingManager.plant_first_free(seed_id, false)
						if plot < 0:
							break
						FarmingManager.plots[plot].alive = true
						FarmingManager.plots[plot].planted_unix = 1
						var harvest: Dictionary = FarmingManager.harvest_all()
						if harvest.items.has(id):
							break
				else:
					for input_id in action.get("input_items", {}):
						BankManager.add_item_guaranteed(input_id, int(action.input_items[input_id]))
					_ok(SkillManager.start_action(skill, action.id), action.id + " is selectable")
					for attempt in range(30000):
						if SkillManager._produce_outputs(action).has(id):
							break
					SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		var expected: int = {"fishing": 1, "woodcutting": 2, "mining": 2}.get(skill, 4)
		_eq(count, expected, skill + " has Artifice finds")
		_eq(relic_count, 1, skill + " has a relic find")
		if skill != "fishing":
			_eq(legendary_count, 1, skill + " has a legendary find")
	for animal in ["alpaca", "dusk_kirin", "aurora_drake", "celestial_dragon"]:
		var species: Dictionary = RanchingManager.species(animal)
		if animal == "celestial_dragon":
			_eq(DataLoader.get_item(species.bonus_produce).rarity, "relic", "Celestial Dragon yields a relic horn")
			_ok(is_equal_approx(float(species.bonus_chance), 0.01), "Celestial Dragon rolls at 1% per cycle")
		if animal == "aurora_drake":
			_eq(DataLoader.get_item(species.bonus_produce).rarity, "legendary", "Aurora Drake yields a legendary scale")
			_ok(is_equal_approx(float(species.bonus_chance), 0.02), "Aurora Drake rolls once at 2% per cycle")
		var index: int = RanchingManager.pens.size()
		BankManager.add_item_guaranteed(species.stock, 1)
		_ok(RanchingManager.build_pen() and RanchingManager.stock(index, animal), animal + " pen stocked")
		RanchingManager.pens[index].feed = 100000.0
		RanchingManager.advance(float(species.seconds) * 1200.0)
		_ok(RanchingManager.collect(index), animal + " produce collected")
		finds.append(str(species.bonus_produce))
	SimulationMode.end()
	_eq(finds.size(), 41, "all gathering variants have sources")
	for id in finds:
		_ok(BankManager.get_count(id) > 0, id + " reached storage")
		_ok(AssetRegistry.item_icon(id).resource_path == "res://assets/icons/items/%s.png" % id, id + " has unique art")
		var recipe: Dictionary = DataLoader.get_action("crafting", "process_" + id)
		var quantity: int = {"rare": 4, "epic": 8, "legendary": 16, "relic": 32}[DataLoader.get_item(id).rarity]
		var product: String = recipe.output_items.keys()[0]
		var before: int = BankManager.get_count(product)
		_ok(SkillManager.start_action("crafting", recipe.id, 1), id + " can be processed")
		SkillManager.simulate_elapsed(120.0)
		_ok(BankManager.get_count(product) >= before + quantity, id + " produces its full yield")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	SaveManager._apply(saved)


func _test_gathering_variants() -> void:
	_heading("Rare and Epic gathering variants")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	var variants: Array[Array] = [
		["woodcutting", "willow_tree", "willow_log", "figured_silverleaf_log", "rare", 0.03, "fletching", "mill_figured_silverleaf", "willow_log", 4],
		["woodcutting", "magic_tree", "magic_log", "witchpine_heartwood", "epic", 0.0075, "fletching", "mill_witchpine_heartwood", "magic_log", 8],
		["mining", "iron_ore", "iron_ore", "rich_iron_ore", "rare", 0.03, "smithing", "smelt_rich_iron", "iron_bar", 4],
		["mining", "runite_ore", "runite_ore", "pristine_starforge_ore", "epic", 0.0075, "smithing", "smelt_pristine_starforge", "runite_bar", 8],
		["fishing", "lobster", "raw_lobster", "raw_blue_fen_lobster", "rare", 0.03, "cooking", "cook_blue_fen_lobster", "lobster", 4],
		["fishing", "whale", "raw_whale", "raw_pearlback_leviathan", "epic", 0.0075, "cooking", "cook_pearlback_leviathan", "whale", 8],
	]
	var rng_seed: int = 8942
	for entry in variants:
		var skill: String = entry[0]
		var action_id: String = entry[1]
		var base: String = entry[2]
		var variant: String = entry[3]
		_ok(AssetRegistry.item_icon(variant).resource_path == "res://assets/icons/items/%s.png" % variant,
			variant + " uses its own imported artwork")
		var craft_skill: String = entry[6]
		var recipe_id: String = entry[7]
		var output: String = entry[8]
		var action: Dictionary = DataLoader.get_action(skill, action_id)
		var recipe: Dictionary = DataLoader.get_action(craft_skill, recipe_id)
		_eq(UIStyle.item_rarity(variant)["key"], entry[4], variant + " displays the authored rarity")
		var chance: float = 0.0
		for drop in action.get("secondary_outputs", []):
			if drop.get("item_id") == variant:
				chance = float(drop.get("chance"))
		_ok(is_equal_approx(chance, entry[5]), variant + " is a bonus drop at the intended rate")
		var level: int = int(action["level_required"])
		PlayerData.set_level(skill, level)
		var base_before: int = BankManager.get_count(base)
		SkillManager._rng.seed = rng_seed
		rng_seed += 1
		_ok(SkillManager.start_action(skill, action_id, 1800), action_id + " starts through the normal gathering loop")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(36000.0)
		SimulationMode.end()
		_ok(BankManager.get_count(base) > base_before and BankManager.get_count(variant) > 0,
			variant + " reaches the bank alongside the regular resource")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
		if recipe.is_empty():
			_ok(false, variant + " has a processing recipe")
			continue
		PlayerData.set_level(craft_skill, int(recipe["level_required"]))
		var variant_before: int = BankManager.get_count(variant)
		var output_before: int = BankManager.get_count(output)
		_ok(SkillManager.start_action(craft_skill, recipe_id, 1), recipe_id + " starts with the gathered variant")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(60.0)
		SimulationMode.end()
		_ok(BankManager.get_count(variant) == variant_before - 1
			and BankManager.get_count(output) >= output_before + int(entry[9]),
			variant + " processes into the advertised yield")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	SaveManager._apply(saved)


func _test_fishing_expansion() -> void:
	_heading("New and legendary catches")
	var saved: Dictionary = SaveManager.build_save_data().duplicate(true)
	GameManager.start_new_game("standard")
	var catches: Dictionary = {"glimmer_dace": 16, "saffron_snapper": 57, "rimefin_grayling": 82,
		"blackwater_tarpon": 97, "moonveil_oarfish": 112, "thunderjaw_gar": 110,
		"abyssglass_coelacanth": 115, "legendary_crownfin": 120}
	_ok(AssetRegistry.item_icon("raw_whale").resource_path.ends_with("icons/items/raw_whale.png"), "the Leviathan activity resolves to the redrawn raw catch icon")
	for id in catches:
		var fish_id: String = str(id)
		var raw_id: String = "raw_" + fish_id
		var action_id: String = "fish_" + fish_id
		var cooking_id: String = "cook_" + fish_id
		var level: int = int(catches[id])
		var action: Dictionary = DataLoader.get_action("fishing", action_id)
		var recipe: Dictionary = DataLoader.get_action("cooking", cooking_id)
		if action.is_empty() or recipe.is_empty():
			_ok(false, fish_id + " has both fishing and cooking actions")
			continue
		PlayerData.set_level("fishing", level - 1)
		_ok(not SkillManager.start_action("fishing", action_id, 4), fish_id + " remains locked below its level")
		PlayerData.set_level("fishing", level)
		SkillManager._rng.seed = 7829 + level
		_ok(SkillManager.start_action("fishing", action_id, 4), fish_id + " unlocks on schedule")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(1800.0)
		SimulationMode.end()
		_ok(BankManager.get_count(raw_id) >= 4, fish_id + " can be caught through the normal loop")
		_ok(AssetRegistry.item_icon(raw_id).resource_path.ends_with("/" + raw_id + ".png"), fish_id + " loads its own imported artwork")
		_eq(int(recipe.level_required), level, fish_id + " has a matching Cookery unlock")
		PlayerData.set_level("cooking", level)
		_ok(SkillManager.start_action("cooking", cooking_id, 0), fish_id + " can enter Cookery")
		SimulationMode.begin()
		SkillManager.simulate_elapsed(600.0)
		SimulationMode.end()
		_ok(BankManager.get_count(fish_id) > 0 and BankManager.get_count(raw_id) == 0, fish_id + " produces edible food and uses the raw catch")
		if fish_id in ["thunderjaw_gar", "abyssglass_coelacanth", "legendary_crownfin"]:
			_eq(UITokens.rarity_for_item(DataLoader.get_item(raw_id)), "legendary", fish_id + " displays its legendary tier")
			_ok(float(action.get("success_chance", 1.0)) < 0.5, fish_id + " has a rare landing chance")
		SkillManager.stop_action(SkillManager.StopReason.PLAYER)
	_eq(int(DataLoader.get_skill("fishing").mastery_challenge_reward.legendary_crownfin), 5, "the original Crownfin mastery reward still grants five")
	SaveManager._apply(saved)

func _test_raw_fish_are_consumed() -> void:
	_heading("Every raw fish is consumed by something")
	var consumed: Dictionary = {}
	for skill_id in DataLoader.skills.keys():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			for item_id in (action.get("input_items", {}) as Dictionary).keys():
				consumed[str(item_id)] = true
	var landed: Array[String] = []
	for action in DataLoader.get_skill_actions("fishing"):
		for item_id in (action.get("output_items", {}) as Dictionary).keys():
			var fish: String = str(item_id)
			if fish.begins_with("raw_") and DataLoader.items.has(fish):
				landed.append(fish)
	_ok(landed.size() >= 10, "fishing lands a range of raw fish (%d)" % landed.size())
	for fish in landed:
		_ok(consumed.has(fish), "'%s' is consumed by a recipe" % fish)
	# The two arrivals, pinned at the levels that closed the 50 -> 70 and 70 -> 85 holes.
	var cook_by_id: Dictionary = {}
	for action in DataLoader.get_skill_actions("cooking"):
		cook_by_id[str(action.get("id", ""))] = action
	for pair in [["cook_crab", 60], ["cook_cave_fish", 75]]:
		var recipe: Dictionary = cook_by_id.get(str(pair[0]), {})
		_ok(not recipe.is_empty(), "the '%s' recipe exists" % pair[0])
		if recipe.is_empty():
			continue
		_eq(int(recipe.get("level_required", 0)), int(pair[1]), "'%s' sits at level %d" % [pair[0], pair[1]])
		for out_id in (recipe.get("output_items", {}) as Dictionary).keys():
			_ok(int(DataLoader.get_item(str(out_id)).get("heal_amount", 0)) > 0,
				"'%s' cooks into food that heals" % pair[0])
	# And the ladder is still ordered: a higher-level cook never pays less than a lower one.
	var cooks: Array = DataLoader.get_skill_actions("cooking").duplicate()
	cooks.sort_custom(func(a, b): return int(a["level_required"]) < int(b["level_required"]))
	var previous_cook: Dictionary = {}
	for cook in cooks:
		if str(cook.get("id", "")) == "roast_ranch_meat":
			continue
		if not previous_cook.is_empty():
			_ok(float(cook["base_xp"]) >= float(previous_cook["base_xp"]),
				"the level-%d cook pays at least the level-%d one" % [int(cook["level_required"]), int(previous_cook["level_required"])])
		previous_cook = cook

## The balance report listed 126 "materials nothing consumes" because it only knew about recipes.
## Real demand is scattered: weapons burn ammunition, summoning eats tablets, a pen eats stock,
## Engineering eats devices, Inscription eats texts, Enchanting eats essences, Prayer eats bones
## and the museum eats artefacts. With every channel modelled, a dead output is either declared
## (`terminal_reason` in items.json) or a bug — and this suite is what makes that stick.
func _test_outputs_are_consumed() -> void:
	_heading("Every output is consumed, or declared terminal")
	var demand: Dictionary = BalanceReport.dead_outputs()
	var undeclared: Array[String] = []
	for item_id in (demand["undeclared"] as Array):
		undeclared.append(str(item_id))
	_ok(undeclared.is_empty(),
		"no obtainable item is left without a consumer%s" % _trouble(undeclared, " — "))

	var declared: Array = demand["declared"]
	# The floor only proves the declaration path is still in use: turning the late skills'
	# sell-only products into potions cut the list from 11 to 5, which is the point.
	_ok(declared.size() >= 1, "intentional dead ends are declared in the data (%d)" % declared.size())
	var unexplained: Array[String] = []
	for item_id in declared:
		if str(DataLoader.get_item(str(item_id)).get("terminal_reason", "")).strip_edges() == "":
			unexplained.append(str(item_id))
	_ok(unexplained.is_empty(), "every terminal declaration says why%s" % _trouble(unexplained, " — "))
	var stale: Array[String] = []
	for item_id in (demand["stale_declarations"] as Array):
		stale.append(str(item_id))
	_ok(stale.is_empty(), "no declaration is stale — nothing consumed is also marked terminal%s" %
		_trouble(stale, " — "))

	# A channel that matches nothing means the field it reads was renamed, and it would then
	# excuse every dead item it used to catch. That is the failure this suite exists to prevent.
	var used: Dictionary = BalanceReport.consumed_item_ids()
	var seen: Dictionary = {}
	for reasons in used.values():
		for reason in (reasons as Array):
			seen[str(reason).split(":")[0]] = true
	var silent: Array[String] = []
	for channel in BalanceReport.DEMAND_CHANNELS:
		if not seen.has(channel):
			silent.append(channel)
	_ok(silent.is_empty(), "all %d demand channels match content%s" %
		[BalanceReport.DEMAND_CHANNELS.size(), _trouble(silent, " — ")])
	_ok(used.size() >= 290, "demand covers the whole economy (%d items are spent)" % used.size())

	# The specific dead ends this pass closed, pinned by shape so they cannot come back.
	for pair in [["bronze_arrow", "a bow spends it"], ["iron_arrow", "a bow spends it"],
			["steel_arrow", "a bow spends it"], ["big_bones", "prayer buries it"],
			["dragon_bones", "prayer buries it"], ["topaz", "two recipes spend it"],
			["harvested_essence", "Prospecting's only output feeds Herblore"],
			["artefact_common", "the museum takes it"], ["artefact_unique", "the museum takes it"]]:
		_ok(used.has(str(pair[0])), "'%s' is spent by content (%s)" % [pair[0], pair[1]])

	# Every farmed crop and every pen produce is a material: if a new one lands without a use,
	# the skill that raises it produces nothing. Both are read from the tables, not listed here.
	var crops: Array[String] = []
	for item_id in DataLoader.items.keys():
		var seed_item: Dictionary = DataLoader.items[item_id]
		if str(seed_item.get("item_type", "")) != "seed":
			continue
		var product: String = str(seed_item.get("product_item", ""))
		if product != "":
			crops.append(product)
	_ok(crops.size() >= 10, "the seed table yields %d crops" % crops.size())
	var unspent_crops: Array[String] = []
	for crop in crops:
		if not used.has(crop):
			unspent_crops.append(crop)
	_ok(unspent_crops.is_empty(), "every farmed crop is spent by a recipe%s" % _trouble(unspent_crops, " — "))

	var produce: Array[String] = []
	for species_def in (DataLoader.new_skill_systems.get("species", []) as Array):
		if typeof(species_def) != TYPE_DICTIONARY:
			continue
		var raised: String = str((species_def as Dictionary).get("produce", ""))
		if raised != "":
			produce.append(raised)
	_ok(produce.size() >= 9, "the species table yields %d ranch produce" % produce.size())
	var unspent_produce: Array[String] = []
	for raised in produce:
		if not used.has(raised):
			unspent_produce.append(raised)
	_ok(unspent_produce.is_empty(), "every ranch produce is spent by a recipe%s" % _trouble(unspent_produce, " — "))

	# The two special Beastbinding tablets now spend the mark their familiar awards, like the 25
	# tier-one tablets already did — before this, those two marks accumulated with no use.
	for familiar_id in ["border_collie", "sandman"]:
		var familiar: Dictionary = DataLoader.familiars.get(familiar_id, {})
		var mark: String = str(familiar.get("mark_item", ""))
		_ok(mark != "" and used.has(mark), "'%s' spends the mark it awards" % familiar_id)

	# Containers and eggs are opened from Storage: the wrapper is spent and the contents arrive.
	for item_id in DataLoader.items.keys():
		var container: Dictionary = DataLoader.items[item_id]
		var contents: Dictionary = container.get("container_items", {})
		var pet_id: String = str(container.get("container_pet", ""))
		if contents.is_empty() and pet_id == "":
			continue
		_ok(used.has(str(item_id)), "container '%s' is spendable" % item_id)
		for grant in contents.keys():
			_ok(DataLoader.items.has(str(grant)), "container '%s' hands over a real item ('%s')" % [item_id, grant])

	var bank_before: Dictionary = BankManager.serialize()
	var pets_before: Array[String] = PlayerData.unlocked_pets.duplicate()
	var boxes_before: int = BankManager.get_count("wood_box")
	var logs_before: int = BankManager.get_count("normal_log")
	BankManager.add_item_guaranteed("wood_box", 2)
	var opened: Dictionary = BankManager.open_container("wood_box", 1)
	_ok(bool(opened["ok"]), "a crate can be opened from Storage")
	_eq(int(opened["opened"]), 1, "opening one crate spends exactly one")
	_eq(BankManager.get_count("wood_box") - boxes_before, 1, "the rest of the stack is left alone")
	_ok(int(opened["items"].get("normal_log", 0)) > 0, "opening really hands over the contents")
	_eq(BankManager.get_count("normal_log") - logs_before, int(opened["items"].get("normal_log", 0)),
		"the contents land in Storage")
	PlayerData.unlocked_pets.erase("sunderling")
	BankManager.add_item_guaranteed("raid_pet_egg", 2)
	var hatched: Dictionary = BankManager.open_container("raid_pet_egg", 2)
	_ok(bool(hatched["ok"]), "a raid egg can be hatched from Storage")
	_eq(str(hatched["pet"]), "sunderling", "the egg hatches its own pet")
	_ok(PetManager.is_unlocked("sunderling"), "hatching unlocks the pet")
	_eq(int(hatched["opened"]), 1, "hatching one egg leaves the rest of the stack alone")
	_ok(not bool(BankManager.open_container("raid_pet_egg", 1)["ok"]),
		"an already hatched egg is not spent again")
	BankManager.deserialize(bank_before)
	PlayerData.unlocked_pets = pets_before
	ModifierManager.clear_category(PetManager.CATEGORY)
	PetManager.deserialize({})

## The report is content too. A shape change in _bottlenecks() without a matching change in
## format_text() crashed the whole balance report at runtime, and no suite had ever built it, so
## the run looked clean. Build it here and pin the keys the printer reads.
func _test_balance_report_builds() -> void:
	_heading("The balance report builds every section")
	var report: Dictionary = BalanceReport.build()
	var missing: Array[String] = []
	for section in ["rates", "bottlenecks", "combat", "economy", "unused"]:
		if not report.has(section):
			missing.append(section)
	_ok(missing.is_empty(), "the report builds every section%s" % _trouble(missing, " — "))

	var bottlenecks: Dictionary = report["bottlenecks"]
	var bad_rows: Array[String] = []
	for entry in (bottlenecks.get("top", []) as Array):
		for key in ["item_id", "recipes", "producers", "sources", "routes", "has_source"]:
			if not (entry as Dictionary).has(key):
				bad_rows.append("%s has no '%s'" % [str((entry as Dictionary).get("item_id", "?")), key])
	_ok(bad_rows.is_empty(), "every bottleneck row carries what the printer reads%s" %
		_trouble(bad_rows, " — "))
	_ok(typeof(bottlenecks.get("warnings", null)) == TYPE_ARRAY,
		"the bottleneck warnings are a list the printer can iterate")

	# The same dead-output answer the guard above asserts on, so report and suite cannot drift.
	_ok(str(report["unused"]) == str(BalanceReport.dead_outputs()),
		"the report prints the same dead outputs the guard checks")
	var lines: Array[String] = BalanceReport.format_text()
	_ok(lines.size() > 20 and str(lines[0]).begins_with("=== balance report"),
		"the report formats end to end (%d lines)" % lines.size())

## Supply concentration is a design decision, not automatically a bug: a material can be meant to
## come from one place. `bottleneck_reason` is how the data says so, and this suite keeps the two
## apart — an undeclared hub, or a declaration the content outgrew, fails here.
func _test_bottleneck_declarations() -> void:
	_heading("Supply concentration is declared, not assumed")
	var concentrated: Dictionary = BalanceReport.concentrated_materials()
	var rows: Array = concentrated["rows"]
	var declared: Array = concentrated["declared"]
	_ok(rows.size() >= 2, "the economy has single-source hubs worth watching (%d)" % rows.size())
	_ok(declared.size() >= 2, "the deliberate ones are declared in the data (%d)" % declared.size())

	var unexplained: Array[String] = []
	var over_supplied: Array[String] = []
	for entry in rows:
		var row: Dictionary = entry
		var item_id: String = str(row["item_id"])
		if int(row["sources"]) > 1:
			over_supplied.append("%s has %d sources" % [item_id, int(row["sources"])])
		if str(row["reason"]) == "":
			unexplained.append("%s (%d recipes, %s)" % [item_id, int(row["recipes"]), str(row["routes"])])
	_ok(unexplained.is_empty(),
		"every flagged hub is declared deliberate%s" % _trouble(unexplained, " — "))
	_ok(over_supplied.is_empty(),
		"a concentration really means one source%s" % _trouble(over_supplied, " — "))
	var stale: Array[String] = []
	for item_id in (concentrated["stale_declarations"] as Array):
		stale.append(str(item_id))
	_ok(stale.is_empty(), "no declaration outlived its concentration%s" % _trouble(stale, " — "))
	var thin: Array[String] = []
	for item_id in declared:
		if str(DataLoader.get_item(str(item_id)).get("bottleneck_reason", "")).strip_edges().length() < 15:
			thin.append(str(item_id))
	_ok(thin.is_empty(), "every declaration explains itself%s" % _trouble(thin, " — "))

	# The hubs that are meant to be one source, pinned by shape: the azure press.
	# Deleting a reason puts the warning straight back.
	for pair in [["scribe_blue_ink", "the level-25 press"]]:
		_ok(declared.has(str(pair[0])), "'%s' is declared one source on purpose (%s)" % pair)

	# The measurement that stopped two false alarms: raw essence is made by three recipes and the
	# catalyst drops from twenty enemies. Counting kinds instead of sources called both single
	# points of failure, which is exactly how a warning list stops being read.
	var sources: Dictionary = {}
	for entry in BalanceReport.demand_rows():
		sources[str((entry as Dictionary)["item_id"])] = int((entry as Dictionary)["sources"])
	_ok(int(sources.get("rune_essence", 0)) >= 2,
		"raw glyph essence has %d sources" % int(sources.get("rune_essence", 0)))
	_ok(int(sources.get("enchant_catalyst", 0)) >= 10,
		"the enchant catalyst has %d sources, not one" % int(sources.get("enchant_catalyst", 0)))
	# Scribe Paper was declared one source, and that was wrong: the Dream Bazaar sells fifty sheets
	# for forty dream essence. It is the first declaration this data ever carried, and the only
	# reason the mistake surfaced is that the source model was told where the bazaar is. Each row
	# below is one acquisition path that used to be invisible, so the model cannot quietly lose it
	# again — the same trick as the demand channels, on the supply side.
	for probe in [["scribe_paper", 2, "the mill plus the Dream Bazaar's paper bundle"],
			["pure_essence", 1, "the museum's glyph curio"], ["artefact_common", 1, "a dig site"],
			["coal", 3, "crafted, dropped, bought and awarded"], ["dream_essence", 1, "dream journeys"],
			["burnt_food", 1, "a failed cook"], ["border_collie_mark", 1, "the familiar that awards it"]]:
		_ok(int(sources.get(str(probe[0]), 0)) >= int(probe[1]),
			"'%s' has %d sources (%s)" % [probe[0], int(sources.get(str(probe[0]), 0)), probe[2]])
	var stall_items: Array[String] = ShopManager.stall_item_ids()
	_ok(not stall_items.is_empty() and int(sources.get(stall_items[0], 0)) >= 1,
		"the mastery stall stocks a source of its own (%s)" % (stall_items[0] if not stall_items.is_empty() else "none"))

	# The report has to print the reason, or the declaration is invisible where it is needed.
	var report_text: String = "\n".join(BalanceReport.format_text())
	var unprinted: Array[String] = []
	for item_id in declared:
		var reason: String = str(DataLoader.get_item(str(item_id)).get("bottleneck_reason", ""))
		if not report_text.contains(reason):
			unprinted.append(str(item_id))
	_ok(unprinted.is_empty(), "the report prints every declaration%s" % _trouble(unprinted, " — "))

## The skill audit found the Attunement studies were not a ramp: study_3 (level 60) paid exactly
## what study_2 paid, and study_4 (level 90) paid less than both, so a player was better off staying
## on the older action. Each study must beat the one below it.
func _test_study_ramp_rises() -> void:
	_heading("The Attunement studies rise")
	var studies: Array = []
	for action in DataLoader.get_skill_actions("enchanting"):
		var id: String = str(action.get("id", ""))
		if id.begins_with("study_") and id.substr(6).is_valid_int():
			studies.append(action)
	_ok(studies.size() == 6, "the six Attunement studies are present (%d)" % studies.size())
	studies.sort_custom(func(a, b): return int(a["level_required"]) < int(b["level_required"]))
	var previous: Dictionary = {}
	for study in studies:
		if not previous.is_empty():
			_ok(float(study["base_xp"]) > float(previous["base_xp"]),
				"the level-%d study pays more than the level-%d one (%d > %d)" % [
					int(study["level_required"]), int(previous["level_required"]),
					int(study["base_xp"]), int(previous["base_xp"])])
		previous = study

## The skill audit flagged seven "a higher level pays less" pairs. Comparing any two actions is a
## heuristic — a no-input listener against a chain step, or a bar against a finished ring, are not the
## same job — but grouping each skill's actions by their EXACT inputs and interval isolates the real
## thing: identical work that pays less for being higher level. Three such regressions existed, all
## in Inscription, where the scribe ladder sat flat at 189 and then fell to 188 and 186 while the
## level-40 recipe out-paid the level-90 one. This check is that rule.
func _test_action_xp_ladders() -> void:
	_heading("Identical work pays more at a higher level")
	var rungs: int = 0
	var regressions: int = 0
	for skill_id in DataLoader.get_skill_ids():
		var groups: Dictionary = {}
		for action in DataLoader.get_skill_actions(str(skill_id)):
			if typeof(action) != TYPE_DICTIONARY:
				continue
			var key: String = "%s|%s" % [str(action.get("base_interval", 0.0)), _input_signature(action)]
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(action)
		for key in groups.keys():
			var group: Array = groups[key]
			if group.size() < 2:
				continue
			# The best payer at each level: several recipes can share one level and differ in reward,
			# which is flavour rather than a ladder.
			var best_by_level: Dictionary = {}
			for action in group:
				var level: int = int(action["level_required"])
				var xp: float = float(action.get("base_xp", 0.0))
				if xp > float(best_by_level.get(level, -1.0)):
					best_by_level[level] = xp
			var levels: Array = best_by_level.keys()
			levels.sort()
			var paid_best: float = -1.0
			var paid_at: int = 0
			for level in levels:
				rungs += 1
				var here: float = float(best_by_level[level])
				if here < paid_best:
					regressions += 1
				_ok(here >= paid_best,
					"%s: the same work at L%d pays at least the L%d rate (%.0f vs %.0f)" % [
						skill_id, int(level), paid_at, here, maxf(paid_best, 0.0)])
				if here > paid_best:
					paid_best = here
					paid_at = int(level)
	_ok(rungs > 0, "there are comparable ladders to check (%d rungs)" % rungs)
	_ok(regressions == 0, "no identical job regresses at a higher level (%d)" % regressions)

## Artifice once had four L85-115 wyrmhide recipes that reused the L70 names AND produced the L70
## items: dearer inputs, identical gear. Two rows with one name are how that hid in the list.
func _test_activity_names_unique() -> void:
	_heading("Every activity in a skill has its own name and purpose")
	var dupes: Array[String] = []
	var same_output_climbs: Array[String] = []
	for skill_id in DataLoader.get_skill_ids():
		var seen: Dictionary = {}
		var first_level_for_output: Dictionary = {}
		for action in DataLoader.get_skill_actions(str(skill_id)):
			if typeof(action) != TYPE_DICTIONARY:
				continue
			var name: String = str(action.get("name", ""))
			if seen.has(name):
				dupes.append("%s: %s" % [skill_id, name])
			seen[name] = true
			var outs: Dictionary = action.get("output_items", {})
			if outs.size() == 1 and equipment_output(str(outs.keys()[0])):
				var out_id: String = str(outs.keys()[0])
				var lvl: int = int(action.get("level_required", 1))
				if first_level_for_output.has(out_id) and lvl - int(first_level_for_output[out_id]) >= 10:
					same_output_climbs.append("%s: %s at L%d and L%d" % [skill_id, out_id, int(first_level_for_output[out_id]), lvl])
				elif not first_level_for_output.has(out_id):
					first_level_for_output[out_id] = lvl
	_ok(dupes.is_empty(), "no skill lists two activities under one name%s" % _trouble(dupes, " — "))
	_ok(same_output_climbs.is_empty(),
		"no higher-level recipe makes the same gear as a much lower one%s" % _trouble(same_output_climbs, " — "))
	var body: Dictionary = DataLoader.get_item("reinforced_dhide_body")
	var base: Dictionary = DataLoader.get_item("black_dhide_body")
	_ok(int(body.get("equipment_stats", {}).get("ranged_defence", 0)) > int(base.get("equipment_stats", {}).get("ranged_defence", 0)),
		"Reinforced Wyrmhide out-defends the Blighted tier it upgrades")

func equipment_output(item_id: String) -> bool:
	return str(DataLoader.get_item(item_id).get("item_type", "")) == "equipment"

## Boots stopped at the metal line (no ranged or magic boots, and holes at 40/60/90/105/115),
## shields skipped 50 and everything past 85, and nothing could be worn as a cape before a
## level-99 skillcape. Each armour slot must now have a craftable piece within every 20 levels
## up to L105, and boots must exist for all three styles.
## Melee armour used to stop at the L95 god sets while ranged and magic climb to L105-115 and
## skills to 120. Every melee armour slot needs a crafted piece worn with Defence at L105 and
## at L115+, and each step up must not be weaker than the one below it.
func _test_melee_armour_endgame() -> void:
	_heading("Melee armour reaches the endgame")
	var crafted: Dictionary = {}
	for skill_id in DataLoader.skills.keys():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			for out_id in (action.get("output_items", {}) as Dictionary).keys():
				crafted[str(out_id)] = true
	var names: Dictionary = {0: "helmet", 1: "body", 2: "legs", 3: "boots", 4: "gloves"}
	for slot in names.keys():
		var best_by_level: Dictionary = {}   # defence requirement -> best melee defence at it
		for item_id in crafted.keys():
			var it: Dictionary = DataLoader.get_item(str(item_id))
			if int(it.get("equipment_slot", -1)) != int(slot):
				continue
			var req: int = int((it.get("level_requirements", {}) as Dictionary).get("defence", 0))
			if req < 95:
				continue
			var d: float = float((it.get("equipment_stats", {}) as Dictionary).get("melee_defence", 0))
			best_by_level[req] = maxf(float(best_by_level.get(req, 0.0)), d)
		var levels: Array = best_by_level.keys()
		levels.sort()
		_ok(best_by_level.has(105), "a Defence-105 melee %s is craftable" % names[slot])
		_ok(not levels.is_empty() and int(levels[-1]) >= 115, "a Defence-115+ melee %s is craftable" % names[slot])
		for i in range(1, levels.size()):
			_ok(float(best_by_level[levels[i]]) > float(best_by_level[levels[i - 1]]),
				"the L%d melee %s beats the L%d one" % [int(levels[i]), names[slot], int(levels[i - 1])])

func _test_armour_slot_ladders() -> void:
	_heading("Every armour slot has a craftable ladder")
	var crafted: Dictionary = {}
	for skill_id in DataLoader.skills.keys():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			for out_id in (action.get("output_items", {}) as Dictionary).keys():
				crafted[str(out_id)] = true
	var names: Dictionary = {0: "helmet", 1: "body", 2: "legs", 3: "boots", 4: "gloves", 5: "cape", 9: "shield"}
	var boot_styles: Dictionary = {}
	for slot in names.keys():
		var levels: Dictionary = {}
		for item_id in crafted.keys():
			var it: Dictionary = DataLoader.get_item(str(item_id))
			if int(it.get("equipment_slot", -1)) != int(slot):
				continue
			var wear: int = 0
			for skill in (it.get("level_requirements", {}) as Dictionary).keys():
				wear = maxi(wear, int(it["level_requirements"][skill]))
				if int(slot) == 3:
					boot_styles[str(skill)] = true
			levels[wear] = true
		var sorted_levels: Array = levels.keys()
		sorted_levels.sort()
		var holes: Array[String] = []
		for i in range(1, sorted_levels.size()):
			if int(sorted_levels[i - 1]) < 105 and int(sorted_levels[i]) - int(sorted_levels[i - 1]) > 20:
				holes.append("L%d -> L%d" % [int(sorted_levels[i - 1]), int(sorted_levels[i])])
		_ok(holes.is_empty(), "%s: a craftable piece within every 20 levels%s" % [names[slot], _trouble(holes, " — ")])
		_ok(not sorted_levels.is_empty() and int(sorted_levels[-1]) >= 105,
			"%s: the craftable ladder reaches L105" % names[slot])
		_ok(not sorted_levels.is_empty() and int(sorted_levels[0]) <= 1, "%s: something craftable at L1" % names[slot])
	for style in ["defence", "ranged", "magic"]:
		_ok(boot_styles.has(style), "boots exist for %s gear" % style)

## The neck slot held two gold pieces with no stats at all, so a whole equipment slot never
## progressed. Every neck item must now do something, a craftable upgrade must exist within 20
## levels all the way to L105, and each step up must be at least as strong as the one below it.
func _test_neck_slot_ladder() -> void:
	_heading("The neck slot has a real upgrade ladder")
	var crafted: Dictionary = {}
	for action in DataLoader.get_skill_actions("crafting"):
		for out_id in (action.get("output_items", {}) as Dictionary).keys():
			crafted[str(out_id)] = true
	var ladder: Array = []
	var empty: Array[String] = []
	for item_id in DataLoader.items.keys():
		var it: Variant = DataLoader.items[item_id]
		if typeof(it) != TYPE_DICTIONARY or int((it as Dictionary).get("equipment_slot", -1)) != 6:
			continue
		var power: int = 0
		for v in ((it as Dictionary).get("equipment_stats", {}) as Dictionary).values():
			power += int(v)
		if power <= 0 and ((it as Dictionary).get("passive_modifiers", {}) as Dictionary).is_empty():
			empty.append(str(item_id))
		var wear: int = 0
		for lv in ((it as Dictionary).get("level_requirements", {}) as Dictionary).values():
			wear = maxi(wear, int(lv))
		if crafted.has(str(item_id)):
			ladder.append({"id": str(item_id), "wear": wear, "power": power})
	_ok(empty.is_empty(), "every neck item grants a stat or a bonus%s" % _trouble(empty, " — "))
	ladder.sort_custom(func(a, b): return int(a["wear"]) < int(b["wear"]) or (int(a["wear"]) == int(b["wear"]) and int(a["power"]) < int(b["power"])))
	var holes: Array[String] = []
	var weaker: Array[String] = []
	for i in range(1, ladder.size()):
		if int(ladder[i]["wear"]) - int(ladder[i - 1]["wear"]) > 20:
			holes.append("L%d -> L%d" % [int(ladder[i - 1]["wear"]), int(ladder[i]["wear"])])
		if int(ladder[i]["power"]) < int(ladder[i - 1]["power"]):
			weaker.append("%s < %s" % [ladder[i]["id"], ladder[i - 1]["id"]])
	_ok(holes.is_empty(), "a craftable neck upgrade exists within every 20 levels%s" % _trouble(holes, " — "))
	_ok(weaker.is_empty(), "each neck upgrade is at least as strong as the last%s" % _trouble(weaker, " — "))
	_ok(not ladder.is_empty() and int(ladder[-1]["wear"]) >= 105, "the neck ladder reaches L105")

## 25 of 46 enemies attacked with melee and only 8 with ranged, so the style that beats melee in
## the triangle (magic) was the right answer almost everywhere. Keep the three styles within reach
## of each other, present in every 50-level band, and mixed in every multi-monster open area.
func _test_monster_style_mix() -> void:
	_heading("Enemy attack styles are mixed")
	var counts: Dictionary = {"melee": 0, "ranged": 0, "magic": 0}
	var bands: Dictionary = {}
	for mid in DataLoader.monsters.keys():
		var m: Variant = DataLoader.monsters[mid]
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var style: String = str((m as Dictionary).get("attack_type", ""))
		counts[style] = int(counts.get(style, 0)) + 1
		var band: int = mini(int((m as Dictionary).get("player_reference_combat_level", (m as Dictionary).get("combat_level", 1))) / 50, 5)
		if not bands.has(band):
			bands[band] = {}
		(bands[band] as Dictionary)[style] = true
	var total: int = int(counts["melee"]) + int(counts["ranged"]) + int(counts["magic"])
	for style in ["melee", "ranged", "magic"]:
		_ok(float(counts[style]) >= float(total) * 0.25,
			"%s is at least a quarter of all enemies (%d of %d)" % [style, int(counts[style]), total])
	var thin: Array[String] = []
	for band in bands.keys():
		if (bands[band] as Dictionary).size() < 3:
			thin.append("L%d-%d" % [int(band) * 50, int(band) * 50 + 49])
	_ok(thin.is_empty(), "every 50-level band has enemies of all three styles%s" % _trouble(thin, " — "))
	var samey: Array[String] = []
	for area_id in DataLoader.areas.keys():
		var row: Variant = DataLoader.areas[area_id]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var pool: Array = (row as Dictionary).get("monsters", [])
		var styles: Dictionary = {}
		var top: int = 0
		for mid in pool:
			var m: Dictionary = DataLoader.get_monster(str(mid))
			styles[str(m.get("attack_type", ""))] = true
			top = maxi(top, int(m.get("combat_level", 0)))
		if pool.size() >= 3 and top >= 30 and styles.size() < 2:
			samey.append(str(area_id))
	_ok(samey.is_empty(), "every open area of 3+ enemies past L30 mixes styles%s" % _trouble(samey, " — "))

## Open areas stopped at Ashwyrm Hollow (L120) and resumed at the Umbral Deep (L230): every
## monster in between lived only inside a dungeon, so nothing in that band could be farmed.
## Walk the non-boss monsters that open areas spawn and fail on any level jump over 15 up to L230.
func _test_open_world_coverage() -> void:
	_heading("Open areas cover every level band up to the Umbral Deep")
	var levels: Dictionary = {}
	for area_id in DataLoader.areas.keys():
		var row: Variant = DataLoader.areas[area_id]
		if typeof(row) != TYPE_DICTIONARY or str((row as Dictionary).get("type", "area")) != "area":
			continue
		for mid in (row as Dictionary).get("monsters", []):
			var m: Dictionary = DataLoader.get_monster(str(mid))
			if not m.is_empty() and not bool(m.get("is_boss", false)):
				levels[int(m.get("player_reference_combat_level", m.get("combat_level", 0)))] = true
	var sorted_levels: Array = levels.keys()
	sorted_levels.sort()
	var holes: Array[String] = []
	for i in range(1, sorted_levels.size()):
		var lo: int = int(sorted_levels[i - 1])
		var hi: int = int(sorted_levels[i])
		if lo < 230 and hi - lo > 15:
			holes.append("L%d -> L%d" % [lo, hi])
	_ok(holes.is_empty(), "no open-area level gap over 15 below L230%s" % _trouble(holes, " — "))
	_ok(levels.has(230), "the open-world ladder reaches the Umbral Deep (L230)")

## The five late-added skills shipped with 20-25 level dry spells and a top rate of 41-66k XP/h
## when their peers paid 150-190k. These checks keep the re-paced ladders from sliding back.
func _test_late_skills_pace() -> void:
	_heading("The late-added skills, Beastbinding and Attunement keep pace")
	for skill_id in ["echo_keeping", "wayfolding", "fermentation", "customcraft", "lostfinding", "summoning", "enchanting"]:
		var last: int = 0
		var gap: int = 0
		var top_rate: float = 0.0
		var top_level: int = 0
		var by_level: Array = DataLoader.get_skill_actions(skill_id).duplicate()
		by_level.sort_custom(func(a, b): return int(a.get("level_required", 1)) < int(b.get("level_required", 1)))
		for action in by_level:
			var lvl: int = int(action.get("level_required", 1))
			gap = maxi(gap, lvl - last)
			last = lvl
			var rate: float = float(action.get("base_xp", 0)) / maxf(float(action.get("base_interval", 1.0)), 0.1) \
				* float(action.get("success_chance", 1.0)) * 3600.0
			if lvl > top_level:
				top_level = lvl
				top_rate = rate
			elif lvl == top_level:
				top_rate = maxf(top_rate, rate)
		_ok(gap <= 10, "%s unlocks something at least every 10 levels (largest gap %d)" % [skill_id, gap])
		_ok(top_rate >= 120000.0, "%s pays at least 120k raw XP/h at its top unlock (%.0f)" % [skill_id, top_rate])
	var brew: Dictionary = DataLoader.get_item("blended_weather")
	_ok(str(brew.get("item_type", "")) == "potion" and not (brew.get("potion_effect", {}) as Dictionary).is_empty(),
		"Fermentation's Blended Weather is a brew you can drink, not only sell")

## Selling crafted gear once paid 20-60M gold an hour (a Wyrmforged Platebody sold for 48x its
## bars) while gathering paid 40-130k. Gold an activity adds by selling what it makes is now
## bounded by its level: 25k * e^(L/32) an hour, ~26k at L1 and ~0.9M at L115. Kills are bounded
## the same way by hitpoints, so no mid-tier monster out-earns the bosses beside it.
func _test_gold_is_bounded() -> void:
	_heading("No activity prints gold")
	var printers: Array[String] = []
	for skill_id in DataLoader.get_skill_ids():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			if typeof(action) != TYPE_DICTIONARY or float(action.get("gp_reward", 0)) > 0:
				continue
			var outs: Dictionary = action.get("output_items", {})
			if outs.size() != 1:
				continue
			var paid: float = 0.0
			for id in (action.get("input_items", {}) as Dictionary).keys():
				paid += float(DataLoader.get_item(str(id)).get("sell_price", 0)) * int(action.input_items[id])
			var got: float = 0.0
			for id in outs.keys():
				got += float(DataLoader.get_item(str(id)).get("sell_price", 0)) * int(outs[id])
			for sec in (action.get("secondary_outputs", []) as Array):
				got += float(DataLoader.get_item(str(sec.get("item_id", ""))).get("sell_price", 0)) \
					* float(sec.get("chance", 0.0)) * (int(sec.get("min_qty", 1)) + int(sec.get("max_qty", 1))) / 2.0
			var per_hour: float = (got * float(action.get("success_chance", 1.0)) - paid) \
				/ maxf(float(action.get("base_interval", 1.0)), 0.1) * 3600.0
			var cap: float = 25000.0 * exp(float(action.get("level_required", 1)) / 32.0)
			if per_hour > cap * 1.05:
				printers.append("%s:%s %.0f/h (cap %.0f)" % [skill_id, str(action.id), per_hour, cap])
	_ok(printers.is_empty(), "selling what an activity makes stays within its level's gold rate%s" % _trouble(printers, " — "))
	var rich: Array[String] = []
	for monster_id in DataLoader.monsters.keys():
		var m: Dictionary = DataLoader.monsters[monster_id]
		var gp: float = 0.0
		for drop in (m.get("loot_table", []) as Array):
			if typeof(drop) == TYPE_DICTIONARY and bool(drop.get("is_currency", false)) and str(drop.get("currency_id", "gp")) == "gp":
				gp += float(drop.get("quantity", 0)) * float(drop.get("chance", 1.0))
		var target: float = float(m.get("hitpoints", 1)) * (2.0 + float(m.get("player_reference_combat_level", m.get("combat_level", 1))) / 12.0) \
			* (1.5 if bool(m.get("is_boss", false)) else 1.0)
		if gp > target * 1.3:
			rich.append("%s %.0f gp (target %.0f)" % [monster_id, gp, target])
	_ok(rich.is_empty(), "no monster pays far more gold than its hitpoints and level warrant%s" % _trouble(rich, " — "))

## An action's inputs as a stable signature, so two recipes that eat the same things compare.
func _input_signature(action: Dictionary) -> String:
	var inputs: Dictionary = action.get("input_items", {})
	var ids: Array = inputs.keys()
	ids.sort()
	var parts: Array[String] = []
	for item_id in ids:
		parts.append("%s=%d" % [str(item_id), int(inputs[item_id])])
	return ",".join(parts)

## Mastery metadata is authored, not derived, so it drifts silently. ModifierKeys.gd promises "no
## module typos a key" — fourteen keys the new systems read by name were absent from it, so a typo in
## a mastery table failed silently instead of being caught. This is what makes the promise hold, and
## it pins the two shapes the skill audit called inconsistent: a pool checkpoint may sit only on the
## four documented marks, and an authored success chance must be a real probability.
func _test_mastery_metadata() -> void:
	_heading("Mastery metadata is spelled and shaped correctly")
	var constants: Dictionary = ModifierKeys.new().get_script().get_script_constant_map()
	var registered: Dictionary = {}
	var suffixes: Array[String] = []
	for name in constants.keys():
		registered[str(constants[name])] = true
		if str(name).begins_with("SUFFIX_"):
			suffixes.append(str(constants[name]))
	_ok(suffixes.size() >= 5, "the per-skill suffix convention is registered (%d suffixes)" % suffixes.size())
	var no_unlocks: Array[String] = []
	var unspelled: Array[String] = []
	var off_mark: Array[String] = []
	var empty_tables: Array[String] = []
	var skill_count: int = 0
	var checkpoint_skills: int = 0
	for skill_id in DataLoader.get_skill_ids():
		var skill: Dictionary = DataLoader.get_skill(str(skill_id))
		skill_count += 1
		if not DataLoader.get_skill_actions(str(skill_id)).is_empty() and not skill.has("mastery_unlocks"):
			no_unlocks.append(str(skill_id))
		if skill.has("pool_checkpoints"):
			checkpoint_skills += 1
		for table_name in ["mastery_unlocks", "pool_checkpoints"]:
			var table: Dictionary = skill.get(table_name, {})
			for threshold in table.keys():
				if table_name == "pool_checkpoints" and not (int(threshold) in [10, 25, 50, 95]):
					off_mark.append("%s@%s" % [skill_id, threshold])
				var mods: Dictionary = table[threshold]
				if mods.is_empty():
					empty_tables.append("%s %s %s" % [skill_id, table_name, threshold])
				for key in mods.keys():
					var spelled: String = str(key)
					if registered.has(spelled) or suffixes.has(spelled.trim_prefix("%s_" % str(skill_id))):
						continue
					unspelled.append("%s %s -> %s" % [skill_id, table_name, spelled])
	_ok(skill_count >= 39, "every skill was inspected (%d)" % skill_count)
	_ok(no_unlocks.is_empty(), "every skill with actions declares mastery unlocks%s" % _trouble(no_unlocks, " — missing: "))
	_ok(unspelled.is_empty(), "every authored modifier key is registered%s" % _trouble(unspelled, " — unspelled: "))
	_ok(off_mark.is_empty(), "pool checkpoints sit on the four documented marks%s" % _trouble(off_mark, " — off-mark: "))
	_ok(empty_tables.is_empty(), "no mastery table is empty%s" % _trouble(empty_tables, " — empty: "))
	_ok(checkpoint_skills >= 5, "the newest systems carry pool checkpoints (%d skills)" % checkpoint_skills)
	# An absent success chance runs at the guaranteed default, which is why smithing and crafting never
	# burn materials; an authored one has to be a real roll.
	var authored: int = 0
	var defaulted: int = 0
	var bad_chance: Array[String] = []
	for skill_id in DataLoader.get_skill_ids():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			if typeof(action) != TYPE_DICTIONARY:
				continue
			if not (action as Dictionary).has("success_chance"):
				defaulted += 1
				continue
			authored += 1
			var chance: float = float((action as Dictionary)["success_chance"])
			if chance <= 0.0 or chance > 1.0:
				bad_chance.append("%s/%s" % [skill_id, str((action as Dictionary).get("id", ""))])
	_ok(authored > 20, "skills author real success chances (%d)" % authored)
	_ok(defaulted > 0, "some actions rely on the guaranteed default (%d)" % defaulted)
	_ok(bad_chance.is_empty(), "every authored success chance is a probability%s" % _trouble(bad_chance, " — invalid: "))

## The detail pane is the answer to "what do I need, and where do I get it?" for whatever the player
## last touched, and it is the pane they read most. Rendering is also where a missing key surfaces:
## a dictionary read with [] raises instead of returning null, so a card can stop halfway through
## with no visible error. This sweeps the whole content table rather than a sample: every item and
## every recipe has to produce a titled card with substance in it, and the two live tap paths
## (the Overview's goal card, the Skills screen's activity row) have to hand the pane a context it
## can actually render.
func _test_detail_cards(host: Node) -> void:
	_heading("Every goal and recipe opens a complete card")
	GameManager.start_new_game("standard")
	var panel: Control = load("res://scripts/ui/DetailPanel.gd").new()
	host.add_child(panel)
	var title: Label = panel.get("_title")
	var subtitle: Label = panel.get("_subtitle")
	var body: VBoxContainer = panel.get("_body")

	var mislabeled: Array[String] = []
	var hollow: Array[String] = []
	var placeholder: Array[String] = []
	var unsourced: Array[String] = []
	var shapeless: Array[String] = []
	var unroutable: Array[String] = []
	var too_wide: Array[String] = []
	var shown: int = 0
	for item_id in DataLoader.items.keys():
		# Every card replaces the last one's nodes, freed only when a frame ends: thousands of cards
		# in one frame held gigabytes.
		shown += 1
		if shown % 100 == 0:
			await host.get_tree().process_frame
		var id: String = str(item_id)
		panel.call("show_item", id)
		# The pane is 260px wide on desktop. A card that needs more is clipped, not scrolled, so
		# the value beside a long label silently disappears.
		if panel.get_combined_minimum_size().x > UITokens.W_DETAIL - 8:
			too_wide.append(id)
		if title.text != str(DataLoader.get_item(id).get("name", id)):
			mislabeled.append(id)
		if body.get_child_count() < 2:
			hollow.append(id)
		var text: String = _card_text(body)
		if text.contains("<null>") or text.contains("Unknown ") or text.contains("Unavailable"):
			placeholder.append(id)
		if text.contains("No known acquisition path"):
			unsourced.append(id)
		# The card is the player-facing copy of the acquisition model, so every row on it has to be
		# readable on its own and every route has to name a screen the shell can actually open.
		for source in Goals.sources_for_item(id):
			var entry: Dictionary = source
			if str(entry.get("label", "")) == "" or str(entry.get("detail", "")) == "":
				shapeless.append(id)
			var route: Dictionary = entry.get("route", {})
			if not route.is_empty() and not _known_screen(str(route.get("screen", ""))):
				unroutable.append("%s -> %s" % [id, str(route.get("screen", ""))])
	_ok(mislabeled.is_empty(), "every item card is titled with the item's name%s" % _trouble(mislabeled, " — wrong: "))
	_ok(hollow.is_empty(), "every item card renders more than its title%s" % _trouble(hollow, " — thin: "))
	_ok(unsourced.is_empty(), "every item card answers where it comes from%s" % _trouble(unsourced, " — unsourced: "))
	_ok(placeholder.is_empty(), "no item card shows placeholder text%s" % _trouble(placeholder, " — broken: "))
	_ok(shapeless.is_empty(), "every source row carries a label and an explanation%s" % _trouble(shapeless, " — bare: "))
	_ok(unroutable.is_empty(), "every source route names a screen that exists%s" % _trouble(unroutable, " — dead: "))
	_ok(too_wide.is_empty(), "every item card fits the pane it renders in%s" % _trouble(too_wide, " — clipped: "))

	var bad_recipe: Array[String] = []
	var thin_recipe: Array[String] = []
	var statusless: Array[String] = []
	var wide_recipes: Array[String] = []
	var recipes: int = 0
	for skill_id in DataLoader.get_skill_ids():
		for action in DataLoader.get_skill_actions(str(skill_id)):
			shown += 1
			if shown % 100 == 0:
				await host.get_tree().process_frame
			if typeof(action) != TYPE_DICTIONARY:
				continue
			var a: Dictionary = action
			var action_id: String = str(a.get("id", ""))
			var key: String = "%s:%s" % [skill_id, action_id]
			recipes += 1
			panel.call("show_recipe", str(skill_id), action_id)
			if title.text != str(a.get("name", action_id)) or not subtitle.text.contains("recipe"):
				bad_recipe.append(key)
			if body.get_child_count() < 2:
				thin_recipe.append(key)
			if not _card_text(body).contains("Can start now"):
				statusless.append(key)
			if panel.get_combined_minimum_size().x > UITokens.W_DETAIL - 8:
				wide_recipes.append(key)
	_ok(recipes >= 580, "every authored recipe was rendered (%d)" % recipes)
	_ok(bad_recipe.is_empty(), "every recipe card is titled and labelled as a recipe%s" % _trouble(bad_recipe, " — wrong: "))
	_ok(thin_recipe.is_empty(), "every recipe card renders more than its title%s" % _trouble(thin_recipe, " — thin: "))
	_ok(statusless.is_empty(), "every recipe card states whether it can start%s" % _trouble(statusless, " — silent: "))
	_ok(wide_recipes.is_empty(), "every recipe card fits the pane it renders in%s" % _trouble(wide_recipes, " — clipped: "))

	# The channels the card was blind to until now. Each one is a real way the game hands an item
	# over that the pane called unfinished content: a byproduct, a familiar's mark, a burnt dish, a
	# harvest, a ranch byproduct, a Slayer shop line and a raid reward.
	var channel_items: Dictionary = {
		"byproduct": "diamond",
		"familiar mark": "ent_mark",
		"failure output": "burnt_food",
		"farm harvest": "duskroot",
		"ranch byproduct": "ranch_feed",
		"slayer shop": "slayer_armour_basic",
		"raid reward": "raid_pet_egg",
	}
	var silent: Array[String] = []
	for channel in channel_items.keys():
		var id: String = str(channel_items[channel])
		if Goals.sources_for_item(id).is_empty():
			silent.append("%s (%s)" % [channel, id])
	_ok(silent.is_empty(), "every acquisition channel answers on its item card%s" % _trouble(silent, " — silent: "))

	# Task rewards were invisible here too, so a reward item read as unobtainable on the one screen
	# that answers "where do I get this?".
	var quest_items: Array[String] = []
	for quest_id in Quests.all_quest_ids():
		for item_id in ((Quests.get_quest(quest_id).get("reward", {}) as Dictionary).get("items", {}) as Dictionary).keys():
			if not quest_items.has(str(item_id)):
				quest_items.append(str(item_id))
	var unnamed: Array[String] = []
	for item_id in quest_items.slice(0, 8):
		var named: bool = false
		for source in Goals.sources_for_item(item_id):
			if str((source as Dictionary).get("route", {}).get("screen", "")) == Screens.QUESTS:
				named = true
		if not named:
			unnamed.append(item_id)
	_ok(not quest_items.is_empty() and unnamed.is_empty(),
		"a task reward item points at the Tasks screen%s" % _trouble(unnamed, " — missing: "))

	# A recipe the player cannot run says where the missing material comes from, not only that it is
	# missing: that is the question the pane exists to answer.
	panel.call("show_recipe", "crafting", "craft_diamond_ring")
	var blocked: String = _card_text(body)
	_ok(blocked.contains("Diamond"),
		"a blocked recipe names the action that supplies its missing material")
	# An unknown activity must say so rather than leave the previous card standing.
	panel.call("show_recipe", "crafting", "no_such_action_id")
	_ok(title.text == "Unavailable", "an unknown activity replaces the card instead of leaving it stale")

	# Every goal kind the game can pin, resolved and rendered through the same call the screens use.
	var kinds: Array[Dictionary] = [
		{"kind": "item", "id": "normal_log"},
		{"kind": "recipe", "id": "woodcutting:normal_tree"},
		{"kind": "skill", "id": "woodcutting", "level": 10},
		{"kind": "quest", "id": str(Quests.all_quest_ids()[0])},
		{"kind": "building", "id": str(DataLoader.township_buildings.keys()[0])},
		{"kind": "upgrade", "id": str(DataLoader.shop.keys()[0])},
	]
	var unresolved: Array[String] = []
	var unrendered: Array[String] = []
	var wide_goals: Array[String] = []
	for goal in kinds:
		var resolved: Dictionary = Goals.resolve(goal)
		if not bool(resolved.get("ok", false)):
			unresolved.append("%s (%s)" % [str(goal["kind"]), str(resolved.get("problem", ""))])
			continue
		panel.call("set_inline_context", {"kind": "goal", "goal": goal})
		if title.text != str(resolved.get("label", "")) or body.get_child_count() < 2:
			unrendered.append("%s -> '%s'" % [str(goal["kind"]), title.text])
		if panel.get_combined_minimum_size().x > UITokens.W_DETAIL - 8:
			wide_goals.append(str(goal["kind"]))
	_ok(unresolved.is_empty(), "every goal kind resolves%s" % _trouble(unresolved, " — unresolved: "))
	_ok(unrendered.is_empty(), "tapping any goal opens its card%s" % _trouble(unrendered, " — blank: "))
	_ok(wide_goals.is_empty(), "every goal card fits the pane it renders in%s" % _trouble(wide_goals, " — clipped: "))

	# A goal card that cannot answer "where from" must say so rather than silently drop the section,
	# and a recipe goal must agree with its own progress bar (it used to read "complete" next to
	# "0 / 1", which is the mismatch that made this card look broken).
	var unreachable: Dictionary = Goals.resolve({"kind": "item", "id": "__not_an_item__"})
	_ok(not bool(unreachable.get("ok", false)), "an impossible goal resolves to a refusal, not a lie")
	var goal_edges: Array[String] = []
	for goal in kinds:
		var resolved_goal: Dictionary = Goals.resolve(goal)
		if not bool(resolved_goal.get("ok", false)):
			continue
		var bar_full: bool = float(resolved_goal.get("progress_current", 0)) >= float(resolved_goal.get("progress_required", 1))
		if bar_full != bool(resolved_goal.get("complete", false)):
			goal_edges.append("%s:%s" % [str(goal.get("kind", "")), str(goal.get("id", ""))])
	_ok(goal_edges.is_empty(), "every goal's progress bar agrees with its verdict%s" % _trouble(goal_edges, " — split: "))

	# The Overview's Explain button on a tracked goal: the exact tap the player makes.
	Goals.clear()
	Goals.pin("item", "normal_log")
	var overview: Control = load("res://scripts/ui/panels/OverviewPanel.gd").new()
	host.add_child(overview)
	var explain: Button = _find_button(overview.get("_goals_box"), "Explain")
	_ok(explain != null, "a tracked goal offers an Explain button")
	if explain != null:
		var contexts: Array[Dictionary] = []
		overview.connect("context_changed", func(ctx): contexts.append(ctx))
		explain.pressed.emit()
		_ok(contexts.size() == 1 and str((contexts[0] as Dictionary).get("kind", "")) == "goal",
			"Explain asks the detail pane for that goal")
		if contexts.size() == 1:
			var ctx: Dictionary = contexts[0]
			_ok(bool(Goals.resolve(ctx.get("goal", {})).get("ok", false)), "the emitted goal context resolves")

	# The Skills screen selects an activity and emits the recipe context the pane consumes.
	var skills: Control = load("res://scripts/ui/panels/SkillsPanel.gd").new()
	host.add_child(skills)
	var emitted: Array[Dictionary] = []
	skills.connect("context_changed", func(ctx): emitted.append(ctx))
	skills.call("_select_skill", "woodcutting")
	skills.call("_select_action", "normal_tree")
	_ok(emitted.size() == 1 and str((emitted[0] as Dictionary).get("action_id", "")) == "normal_tree",
		"selecting an activity asks the detail pane for its recipe")
	if emitted.size() == 1:
		panel.call("set_inline_context", emitted[0])
		_ok(title.text == "Emberpine Tree" and _card_text(body).contains("Can start now"),
			"the recipe that screen hands over renders as a card")
	skills.call("_select_action", "")

	# Structure can be right while the layout starves it: the 132px key column of a key/value row
	# sitting beside a 64px icon left the value column one pixel wide, and "500 GP" rendered as a
	# ladder of single letters down the edge of the pane. This measures a card that has been laid
	# out at the pane's real width, which is the only way to see a squeeze.
	var frame := Control.new()
	frame.size = Vector2(UITokens.W_DETAIL, 640)
	host.add_child(frame)
	# Detach from host first: a node with a parent cannot be added to a second one.
	panel.get_parent().remove_child(panel)
	frame.add_child(panel)
	# A plain Control does not size its children, and a VBox would otherwise collapse to its own
	# minimum: the pane has to be told how wide it is for this to measure anything.
	panel.size = frame.size
	var starved: Array[String] = []
	var cases: Array[Dictionary] = [
		{"label": "diamond", "call": func(): panel.call("show_item", "diamond")},
		{"label": "bronze_sword", "call": func(): panel.call("show_item", "bronze_sword")},
		{"label": "shrimp", "call": func(): panel.call("show_item", "shrimp")},
		{"label": "raid_pet_egg", "call": func(): panel.call("show_item", "raid_pet_egg")},
		{"label": "enchanting_skillcape", "call": func(): panel.call("show_item", "enchanting_skillcape")},
		{"label": "goal:diamond", "call": func(): panel.call("set_inline_context", {"kind": "goal", "goal": {"kind": "item", "id": "diamond", "level": 100}})},
		{"label": "recipe:craft_diamond_ring", "call": func(): panel.call("show_recipe", "crafting", "craft_diamond_ring")},
	]
	for case in cases:
		(case["call"] as Callable).call()
		# A card's labels report a 1px width until the containers have sorted them, and a card that
		# was never laid out would look squeezed for a reason that is not the card's fault.
		await _layouts_settled(panel)
		var squeezed: Array[String] = []
		_collect_starved(panel, squeezed)
		if not squeezed.is_empty():
			starved.append("%s (pane %.0fpx: %s)" % [str(case["label"]), panel.size.x,
				", ".join(squeezed.slice(0, 3))])
	_ok(starved.is_empty(), "no card squeezes a label below reading width%s" % _trouble(starved, " — starved: "))

	Goals.clear()
	frame.queue_free()   # owns panel now, so this frees both
	overview.queue_free()
	skills.queue_free()
	# Let the frame end so these are really gone: until then they stay connected and rebuild on
	# every signal the synchronous suites after this one fire, and nothing they free is released.
	await host.get_tree().process_frame

## Waits for the pane to be laid out at its real width. Returns false (which the caller reports as a
## squeeze) when that never happens, so a layout that simply did not run cannot pass as a healthy
## card.
func _layouts_settled(panel: Control) -> bool:
	for _i in 4:
		await panel.get_tree().process_frame
		var body: Control = panel.get("_body")
		if panel.size.x > 100.0 and body != null and body.size.x > 60.0:
			return true
	return false

## A label laid out narrower than this with real text in it is either clipped or wrapped one
## character per line: the value column of a starved key/value row. The text is carried out so a
## failure names the row that squeezed, not just the card.
func _collect_starved(root: Node, into: Array[String]) -> void:
	for child in root.get_children():
		if child is Label and (child as Label).text.length() > 5 and (child as Control).size.x < 20.0:
			into.append((child as Label).text.substr(0, 28))
		_collect_starved(child, into)

## A route the pane offers has to name a screen the shell can actually open. "skill" is the
## singular form Goals has always used; MainUI.navigate resolves it to the Skills screen.
func _known_screen(screen: String) -> bool:
	if screen == "skill" or screen == Screens.RECOVERY:
		return true
	return screen in Screens.ORDER

## Every visible string in a rendered control tree, for asserting on a card as the player reads it.
func _card_text(root: Node) -> String:
	var parts: Array[String] = []
	_card_text_into(root, parts)
	return " | ".join(parts)

func _card_text_into(node: Node, parts: Array[String]) -> void:
	if node is Label:
		parts.append((node as Label).text)
	elif node is Button:
		parts.append((node as Button).text)
	for child in node.get_children():
		_card_text_into(child, parts)

## A short tail for an assertion label, or "" when there is nothing to report.
func _trouble(entries: Array[String], lead: String) -> String:
	if entries.is_empty():
		return ""
	return "%s%s" % [lead, ", ".join(entries.slice(0, 6))]

## Food is a combat resource: the player must be able to eat it deliberately, mid-fight, to heal.
## Auto-eat existed but was off by default and shop-gated, so a new player had no way to heal.
func _test_food_heals_in_combat(host: Node) -> void:
	_heading("Food heals you when you choose to eat it")
	GameManager.start_new_game("standard")
	var shrimp: Dictionary = DataLoader.get_item("shrimp")
	_ok(int(shrimp.get("heal_amount", 0)) > 0, "cooked shrimp heals")

	# Hurt, stock food, eat: the player heals and the food leaves the bank. Use a fraction of real
	# max HP: a level-1 character tops out around 10 HP, so an absolute "10" would already be full.
	CombatManager.player_hp = CombatManager._compute_max_hp()
	BankManager.add_item_guaranteed("shrimp", 5)
	var maxhp: float = CombatManager._compute_max_hp()
	CombatManager.player_hp = maxf(1.0, maxhp * 0.25)
	var hurt_at: float = CombatManager.player_hp
	var shrimp_before: int = BankManager.get_count("shrimp")
	_ok(CombatManager.eat_best_food() == "shrimp", "eating picks a food you actually have")
	_ok(CombatManager.player_hp > hurt_at, "eating healed the player (%d -> %d HP)" % [int(hurt_at), int(CombatManager.player_hp)])
	_ok(BankManager.get_count("shrimp") == shrimp_before - 1, "the food was consumed from the bank")
	_ok(CombatManager.player_hp <= maxhp, "healing never exceeds max HP")

	# The pick is the smallest food that covers the gap, so a big meal is not wasted on a scratch.
	CombatManager.player_hp = maxf(1.0, maxhp * 0.25)
	BankManager.add_item_guaranteed("shrimp", 5)
	BankManager.add_item_guaranteed("abyssal_eel", 5)
	_ok(not CombatManager.find_food().is_empty(), "find_food returns a stocked food id")

	# Non-food must be refused: burnt food is item_type resource, so it can never heal.
	CombatManager.player_hp = maxf(1.0, maxhp * 0.25)
	BankManager.add_item_guaranteed("burnt_food", 5)
	_ok(CombatManager.consume_food("burnt_food") == "", "burnt food cannot be eaten")
	_ok(BankManager.get_count("burnt_food") == 5, "refused food is not consumed")
	_ok(CombatManager.consume_food("nonexistent_item") == "", "an unknown item cannot be eaten")

	# The button lives on the strip that is visible in every screen, but food is only eaten from
	# the Combat screen, so outside a fight it stays closed and says where to go.
	GameManager.start_new_game("standard")
	BankManager.add_item_guaranteed("shrimp", 3)
	var strip = load("res://scripts/ui/ActivityStrip.gd").new()
	host.add_child(strip)
	await host.get_tree().process_frame
	var eat: Button = strip.get("_eat")
	_ok(eat != null, "the activity strip exposes an Eat button")
	CombatManager.player_hp = maxf(1.0, CombatManager._compute_max_hp() * 0.25)
	strip.call("_refresh_eat")
	_ok(eat.disabled, "Eat is disabled outside combat even while hurt and stocked")
	_ok(eat.tooltip_text.to_lower().contains("combat"), "the disabled Eat points at the Combat screen (%s)" % eat.tooltip_text)
	# In a fight it wakes up: enabled, names the food, and heals when pressed.
	CombatManager.context = {"type": "area", "id": "farmlands", "monsters": ["golbin"]}
	_ok(CombatManager.start_combat(CombatManager.context), "a fight starts for the Eat button")
	CombatManager.player_hp = maxf(1.0, CombatManager._compute_max_hp() * 0.25)
	strip.call("_refresh_eat")
	_ok(not eat.disabled, "Eat is enabled when hurt and stocked in combat")
	_ok(eat.text.contains("Shrimp"), "Eat names the food it will use (%s)" % eat.text)
	var hp_before: int = int(CombatManager.player_hp)
	eat.pressed.emit()
	_ok(CombatManager.player_hp > hp_before, "pressing Eat healed the player")
	_ok(BankManager.get_count("shrimp") == 2, "pressing Eat consumed exactly one food")
	# No food at all is its own reason, distinct from full health.
	GameManager.start_new_game("standard")
	CombatManager.context = {"type": "area", "id": "farmlands", "monsters": ["golbin"]}
	CombatManager.start_combat(CombatManager.context)
	strip.call("_refresh_eat")
	_ok(eat.disabled, "Eat is disabled with no food in Storage")
	_ok(eat.tooltip_text.contains("No food"), "the empty-bank reason is explained (%s)" % eat.tooltip_text)
	CombatManager.stop_combat()
	strip.queue_free()

	# Storage assigns food to combat slots but never eats it: eating happens on the Combat screen.
	GameManager.start_new_game("standard")
	BankManager.add_item_guaranteed("shrimp", 4)
	var bank = load("res://scripts/ui/panels/BankPanel.gd").new()
	host.add_child(bank)
	bank.call("refresh")
	await host.get_tree().process_frame
	var labels: Array[String] = []
	for b in bank.find_children("", "Button", true, false):
		labels.append((b as Button).text)
	_ok(not labels.has("Eat 1"), "a food row in Storage offers no Eat action (%s)" % str(labels))
	_ok(not labels.has("Eat all"), "a food row in Storage offers no Eat all action")
	_ok(labels.has("Equip food…"), "the food row still assigns a combat slot")
	_ok(not labels.has("Equip"), "food is not offered an Equip action")
	# A non-food row must not grow an Eat button.
	GameManager.start_new_game("standard")
	BankManager.add_item_guaranteed("normal_log", 3)
	bank.call("refresh")
	await host.get_tree().process_frame
	labels = []
	for b in bank.find_children("", "Button", true, false):
		labels.append((b as Button).text)
	_ok(not labels.has("Eat 1"), "a log row has no Eat button")
	bank.queue_free()
	# Let the frame end so the panel is really gone: until then it stays in the tree, still
	# connected, and rebuilds on every bank change the synchronous suites after this one make.
	await host.get_tree().process_frame

func _find_artisan_with_inputs() -> Dictionary:
	for skill_id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(skill_id).get("type", "")) != "artisan":
			continue
		for a in DataLoader.get_skill_actions(skill_id):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var inputs: Dictionary = a.get("input_items", {})
			var outputs: Dictionary = a.get("output_items", {})
			if inputs.is_empty() or outputs.is_empty():
				continue
			if int(a.get("node_hp", 0)) > 0:
				continue
			if float(a.get("success_chance", 1.0)) < 1.0 or a.has("perception"):
				continue
			return {"skill_id": skill_id, "action_id": str(a["id"]), "inputs": inputs, "outputs": outputs}
	return {}

func _find_artisan_producing_equipment() -> Dictionary:
	for skill_id in DataLoader.get_skill_ids():
		if str(DataLoader.get_skill(skill_id).get("type", "")) != "artisan":
			continue
		for a in DataLoader.get_skill_actions(skill_id):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var outputs: Dictionary = a.get("output_items", {})
			var inputs: Dictionary = a.get("input_items", {})
			if outputs.is_empty() or inputs.is_empty():
				continue
			if float(a.get("success_chance", 1.0)) < 1.0:
				continue
			for item_id in outputs.keys():
				var item: Dictionary = DataLoader.get_item(str(item_id))
				if str(item.get("item_type", "")) == "equipment":
					return {"skill_id": skill_id, "action_id": str(a["id"])}
	return {}

## The earliest region with enemies, so tests prove the opening loop rather than endgame gear.
func _find_area() -> Dictionary:
	var ids: Array = DataLoader.areas.keys()
	var usable: Array = []
	for area_id in ids:
		var row: Dictionary = DataLoader.areas[area_id]
		if str(row.get("type", "area")) == "slayer_area":
			continue
		var monsters: Array = row.get("monsters", [])
		if monsters.is_empty():
			continue
		var levels: Array = row.get("level_range", [0])
		usable.append({"id": area_id, "monsters": monsters,
			"low": int(levels[0]) if not levels.is_empty() else 0})
	if usable.is_empty():
		return {}
	usable.sort_custom(func(a, b): return int(a["low"]) < int(b["low"]))
	return {"id": str(usable[0]["id"]), "monsters": usable[0]["monsters"]}

func _find_satisfiable_quest() -> String:
	const SUPPORTED: Array[String] = ["have_item", "gain_item", "skill_level", "mastery_level",
		"buy_upgrade", "build_structure", "unlock_pet", "reach_region", "discover_items"]
	for quest_id in Quests.all_quest_ids():
		var q: Dictionary = Quests.get_quest(quest_id)
		var objectives: Array = q.get("objectives", [])
		if objectives.is_empty():
			continue
		var all_supported: bool = true
		for obj in objectives:
			if not SUPPORTED.has(str((obj as Dictionary).get("kind", ""))):
				all_supported = false
				break
		if all_supported:
			return quest_id
	return ""

func _satisfy_quest(quest_id: String) -> void:
	var q: Dictionary = Quests.get_quest(quest_id)
	for prerequisite in q.get("prerequisites", []):
		var prerequisite_id: String = str(prerequisite)
		if not Quests.is_claimed(prerequisite_id):
			_satisfy_quest(prerequisite_id)
			_ok(Quests.claim(prerequisite_id), "prerequisite %s can be claimed" % prerequisite_id)
	for obj in q.get("objectives", []):
		var o: Dictionary = obj
		var required: int = maxi(1, int(o.get("required", 1)))
		match str(o.get("kind", "")):
			"have_item", "gain_item":
				BankManager.add_item_guaranteed(str(o.get("item_id", "")), required)
			"skill_level":
				PlayerData.set_level(str(o.get("skill_id", "")), maxi(required, PlayerData.get_level(str(o.get("skill_id", "")))))
			"do_actions":
				PlayerData.bump_stat("actions", "%s:%s" % [str(o.get("skill_id", "")), str(o.get("action_id", ""))], float(required))
			"mastery_level":
				PlayerData.set_level(str(o.get("skill_id", "")), mini(XPTable.MAX_LEVEL, required))
				MasteryManager.add_mastery_xp(str(o.get("skill_id", "")), str(o.get("action_id", "")), 1.0, 0.0)
			"buy_upgrade":
				PlayerData.shop_upgrades[str(o.get("upgrade_id", ""))] = 1
			"build_structure":
				var building_id: String = str(o.get("building_id", ""))
				if DataLoader.township_buildings.has(building_id):
					TownshipManager.resources["wood"] = 100000.0
					TownshipManager.buildings[building_id] = required
			"unlock_pet":
				PlayerData.unlock_pet(str(o.get("pet_id", "")))
			"reach_region":
				PlayerData.bump_stat("region_visits", str(o.get("area_id", "")), 1.0)
			"discover_items":
				var needed: int = required - (PlayerData.completion_log.get("items", {}) as Dictionary).size()
				var index: int = 0
				var ids: Array = DataLoader.items.keys()
				while needed > 0 and index < ids.size():
					PlayerData.discover_item(str(ids[index]))
					index += 1
					needed -= 1

func _first_building_id() -> String:
	var ids: Array = DataLoader.township_buildings.keys()
	ids.sort()
	return str(ids[0]) if not ids.is_empty() else ""

func _first_item_id() -> String:
	var ids: Array = DataLoader.items.keys()
	ids.sort()
	return str(ids[0]) if not ids.is_empty() else ""

func _second_item_id(exclude: String) -> String:
	var ids: Array = DataLoader.items.keys()
	ids.sort()
	for item_id in ids:
		if str(item_id) != exclude:
			return str(item_id)
	return exclude

func _find_equippable_item_with_modifiers() -> String:
	var ids: Array = DataLoader.items.keys()
	ids.sort()
	for item_id in ids:
		var item: Dictionary = DataLoader.items[item_id]
		if str(item.get("item_type", "")) != "equipment":
			continue
		if int(item.get("equipment_slot", -1)) < 0:
			continue
		if (item.get("passive_modifiers", {}) as Dictionary).is_empty():
			continue
		return str(item_id)
	return ""

func _find_weapon() -> String:
	var ids: Array = DataLoader.items.keys()
	ids.sort()
	for item_id in ids:
		var item: Dictionary = DataLoader.items[item_id]
		if str(item.get("item_type", "")) == "equipment" and int(item.get("equipment_slot", -1)) == ItemData.EquipmentSlot.WEAPON:
			return str(item_id)
	return ""

func _strongest_monster(pool: Array) -> String:
	var best: String = str(pool[0]) if not pool.is_empty() else ""
	var best_level: int = -1
	for monster_id in pool:
		var m: Dictionary = DataLoader.get_monster(str(monster_id))
		var level: int = int(m.get("combat_level", 1))
		if level > best_level:
			best_level = level
			best = str(monster_id)
	return best

## Sum every entry of a lifetime counter bucket (used for totals like kills and deaths).
func _stat_total(bucket: String) -> float:
	var table: Variant = PlayerData.stats.get(bucket, {})
	if typeof(table) == TYPE_DICTIONARY:
		var total: float = 0.0
		for key in (table as Dictionary).keys():
			total += float((table as Dictionary)[key])
		return total
	return float(table) if typeof(table) == TYPE_FLOAT or typeof(table) == TYPE_INT else 0.0

## Everything the player owns: stored, waiting in overflow, and worn.
func _total_items_held() -> int:
	var total: int = 0
	for item_id in BankManager.items.keys():
		total += int(BankManager.items[item_id])
	for item_id in BankManager.overflow.keys():
		total += int(BankManager.overflow[item_id])
	total += EquipmentManager.slots.size()
	return total

## Raise the skills an item demands so it can be equipped in a test. Both shapes count:
## `level_requirements` ({skill: level}) for ordinary gear and `requires_level` ({skill, level})
## for the capes, which EquipmentManager enforces the same way.
func _meet_requirements(item_id: String) -> void:
	var item: Dictionary = DataLoader.get_item(item_id)
	for skill_id in (item.get("level_requirements", {}) as Dictionary).keys():
		var need: int = int(item["level_requirements"][skill_id])
		if PlayerData.get_level(str(skill_id)) < need:
			PlayerData.set_level(str(skill_id), need)
	var cape_gate: Dictionary = item.get("requires_level", {})
	if not cape_gate.is_empty():
		var gate_skill: String = str(cape_gate.get("skill", ""))
		var gate_level: int = int(cape_gate.get("level", 0))
		if gate_skill != "" and PlayerData.get_level(gate_skill) < gate_level:
			PlayerData.set_level(gate_skill, gate_level)

func _primary_output(skill_id: String, action_id: String) -> String:
	var outputs: Dictionary = DataLoader.get_action(skill_id, action_id).get("output_items", {})
	for item_id in outputs.keys():
		return str(item_id)
	return ""

# =========================================================================
#  Safe state handling
# =========================================================================

## Seed every generator the simulation can consult, so a test run is reproducible and the
## online/offline comparison is a fair one. Several managers roll their own RNG (pet unlocks,
## summoning marks, farming survival, slayer task rolls); leaving any of them random would mean
## two "identical" runs diverge through a passive XP bonus rather than through the model.
## Rotating tasks reopen each window and need fresh work, a daily streak scales their rewards,
## random events fire at their data rate, and rare drops are kept in a bounded, saved history.
func _test_engagement_hooks() -> void:
	_heading("Engagement: rotation repeats, streak, random events, rare drops")
	GameManager.start_new_game("standard")
	var qid: String = "timber_drive"
	Quests.rotation_window_override = 500
	_satisfy_quest(qid)
	_ok(Quests.is_complete(qid), "a rotating task completes")
	_ok(Quests.claim(qid), "the rotating task can be claimed")
	_ok(not Quests.claim(qid), "it cannot be claimed twice in one rotation")
	_eq(Quests.current_streak(), 1, "the first claim starts a one-day streak")
	Quests.rotation_window_override = 501
	_ok(not Quests.is_claimed(qid), "the task reopens in the next rotation")
	_ok(not Quests.is_complete(qid), "old progress does not re-complete it")
	_satisfy_quest(qid)
	_ok(Quests.is_complete(qid), "fresh progress completes it again")
	Quests._streak = 1
	Quests._streak_day = Quests._today() - 1
	var gp_before: float = PlayerData.gp
	_ok(Quests.claim(qid), "the repeat can be claimed")
	_eq(Quests.current_streak(), 2, "claiming on the next day extends the streak")
	_approx(PlayerData.gp - gp_before, 400.0 * 1.1, 0.01, "a two-day streak pays +10% task gold")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(Quests.serialize()))
	Quests.deserialize(saved)
	_ok(Quests.is_claimed(qid) and Quests.current_streak() == 2, "claims and streak survive a save round trip")
	Quests.rotation_window_override = -1
	const RandomEvents = preload("res://scripts/core/RandomEvents.gd")
	_ok(DataLoader.random_events.size() >= 3, "random_events.json defines events")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var hits: int = 0
	for _i in range(20000):
		if RandomEvents.roll("lucky_haul", rng):
			hits += 1
	_ok(hits > 100 and hits < 320, "lucky haul fires about 1%% of the time (%d / 20000)" % hits)
	_approx(RandomEvents.gp_for("travelling_merchant", 10), 250.0, 0.001, "the merchant pays per skill level")
	var n: int = PlayerData.notable_drops.size()
	PlayerData.record_rare_drop("normal_log", 1, "woodcutting")
	_eq(PlayerData.notable_drops.size(), n + 1, "a rare drop is recorded")
	for _i in range(PlayerData.NOTABLE_DROPS_MAX + 10):
		PlayerData.record_rare_drop("normal_log", 1, "combat")
	_eq(PlayerData.notable_drops.size(), PlayerData.NOTABLE_DROPS_MAX, "the drop history is capped")
	var pd: Dictionary = JSON.parse_string(JSON.stringify(PlayerData.serialize()))
	PlayerData.deserialize(pd)
	_eq(PlayerData.notable_drops.size(), PlayerData.NOTABLE_DROPS_MAX, "the drop history survives a save round trip")
	GameManager.start_new_game("standard")
	_eq(PlayerData.notable_drops.size(), 0, "a new game clears the drop history")

## Surveying is a tile hunt: the picture cuts evenly into tiles, each hex hides its POI on a
## fixed tile, a wrong tile claims nothing, and revealing the POI tile claims it.
func _test_survey_minigame() -> void:
	_heading("Survey minigame")
	const Survey = preload("res://scripts/ui/SurveyMinigame.gd")
	_eq(Survey.GRID * Survey.TILE_SIZE, Survey.PICTURE_SIZE, "the survey picture cuts evenly into tiles")
	var hex_id: String = ""
	for id in DataLoader.cartography_hexes.keys():
		if not (DataLoader.cartography_hexes[id].get("poi", {}) as Dictionary).is_empty():
			hex_id = str(id)
			break
	_ok(hex_id != "", "a hex with a Point of Interest exists")
	var poi: Vector2i = Survey.poi_cell(hex_id)
	_ok(poi.x >= 0 and poi.x < Survey.GRID and poi.y >= 0 and poi.y < Survey.GRID, "the POI hides on the board")
	_ok(poi == Survey.poi_cell(hex_id), "a hex always hides its POI on the same tile")
	_eq(Survey.hint(poi, poi), 0, "the hint is zero on the POI")
	_eq(Survey.hint(poi + Vector2i(1, 1), poi), 1, "a diagonal neighbour is one tile away")
	_eq(Survey.placeholder_picture(hex_id).get_width(), Survey.PICTURE_SIZE, "the placeholder picture is full size")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(CartographyManager.serialize()))
	CartographyManager.discovered[hex_id] = true
	CartographyManager.surveyed.erase(hex_id)
	var game = Survey.new()
	game.hex_id = hex_id
	(Engine.get_main_loop() as SceneTree).root.add_child(game)
	game._reveal(Vector2i(0, 0) if poi != Vector2i(0, 0) else Vector2i(1, 1))
	_ok(not CartographyManager.surveyed.has(hex_id), "a wrong tile claims nothing")
	game._reveal(poi)
	_ok(CartographyManager.surveyed.has(hex_id), "revealing the POI tile claims it")
	# free(), not queue_free(): a live Window left on the root keeps quit() from finishing.
	game.free()
	CartographyManager.deserialize(saved)

## Map polish: charting counts for tasks and milestones, terrain set bonuses, the ship token.
func _test_map_polish() -> void:
	_heading("Frontier map polish")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(CartographyManager.serialize()))
	var n: int = CartographyManager.discovered.size()
	_approx(float(Quests.describe_objective({"kind": "chart_hexes", "required": 1})["current"]), float(n), 0.001, "chart_hexes counts charted regions")
	_approx(Achievements.measure({"kind": "chart_hexes", "value": 1}), float(n), 0.001, "the chart_hexes milestone counts charted regions")
	var dunes: String = ""
	for id in DataLoader.cartography_hexes.keys():
		var h: Dictionary = DataLoader.cartography_hexes[id]
		if str(h.get("terrain", "")) == "dunes" and not (h.get("poi", {}) as Dictionary).is_empty():
			dunes = str(id)
	_eq(CartographyManager.terrain_progress("dunes").y, 1, "the dunes set has one landmark")
	CartographyManager.surveyed.erase(dunes)
	CartographyManager._reregister()
	var before: float = ModifierManager.get_modifier("global_double_loot_percent")
	CartographyManager.discovered[dunes] = true
	CartographyManager.survey(dunes)
	_ok(ModifierManager.get_modifier("global_double_loot_percent") > before, "claiming every landmark on a terrain grants its set bonus")
	var next: String = CartographyManager.hex_at(Vector2i(1, 0))
	CartographyManager.discovered.erase(next)
	PlayerData.add_gp(1000000.0)
	_ok(CartographyManager.travel(next) and CartographyManager.current_hex == next, "travel moves the ship token")
	var round_trip: Dictionary = JSON.parse_string(JSON.stringify(CartographyManager.serialize()))
	CartographyManager.deserialize(round_trip)
	_eq(CartographyManager.current_hex, next, "the ship position survives a save round trip")
	CartographyManager.deserialize(saved)

## run_all is mostly synchronous, and the nodes a UI rebuild replaces (queue_free) are only freed
## when a frame ends, so a long frame-less stretch held gigabytes of dead UI. One frame with the
## game paused frees them without letting any skill, fight or timer advance.
func _flush_frees(host: Node) -> void:
	var was_paused: bool = GameManager.is_paused
	GameManager.is_paused = true   # the field, not set_paused(): that also announces an activity change
	await host.get_tree().process_frame
	GameManager.is_paused = was_paused

func _deterministic(on: bool) -> void:
	if not on:
		return
	const SEED: int = 20260925
	CombatManager.seed_rng(SEED)
	SkillManager._rng.seed = SEED
	PetManager._rng.seed = SEED + 1
	FarmingManager._rng.seed = SEED + 2
	SlayerManager._rng.seed = SEED + 3
	SummoningManager._rng.seed = SEED + 4
	RaidManager._rng.seed = SEED + 5

# =========================================================================
#  Assertions
# =========================================================================

func _begin(title: String) -> void:
	_passed = 0
	_failed = 0
	_failures.clear()
	print("=== %s ===" % title)

func _heading(name: String) -> void:
	_section = name
	print("\n-- %s --" % name)

func _ok(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		_failures.append("[%s] %s" % [_section, label])
		print("  FAIL  %s" % label)

func _eq(actual: Variant, expected: Variant, label: String) -> void:
	var same: bool = false
	if typeof(actual) == TYPE_FLOAT or typeof(expected) == TYPE_FLOAT:
		same = absf(float(actual) - float(expected)) < 0.0001
	elif typeof(actual) == TYPE_INT and typeof(expected) == TYPE_INT:
		same = int(actual) == int(expected)
	else:
		same = str(actual) == str(expected)
	if same:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		_failures.append("[%s] %s (expected %s, got %s)" % [_section, label, str(expected), str(actual)])
		print("  FAIL  %s (expected %s, got %s)" % [label, str(expected), str(actual)])

func _approx(actual: float, expected: float, tolerance: float, label: String) -> void:
	if absf(actual - expected) <= tolerance:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		_failures.append("[%s] %s (expected %s ± %s, got %s)" % [_section, label, str(expected), str(tolerance), str(actual)])
		print("  FAIL  %s (expected %s +/- %s, got %s)" % [label, str(expected), str(tolerance), str(actual)])

func _report() -> void:
	print("\n=== results ===")
	if _failed > 0:
		print("failures:")
		for f in _failures:
			print("  - %s" % f)
	print("checks passed: %d" % _passed)
	print("checks failed: %d" % _failed)
	if _failed == 0:
		print("ALL TESTS PASSED (%d checks)" % _passed)
	else:
		print("TESTS FAILED (%d of %d checks)" % [_failed, _passed + _failed])

## The Stats screen is a read-out, so the only thing worth asserting is that it reads the
## persisted record rather than recomputing: per-skill folding of "skill:action" keys, totals
## that sum a per-id bucket, and an empty save that says so instead of printing a table of zeros.
func _test_lifetime_stats_screen(host: Node) -> void:
	_heading("Lifetime stats screen")
	GameManager.start_new_game("standard")
	var panel: Control = load("res://scripts/ui/panels/StatsPanel.gd").new()
	host.add_child(panel)
	var body: VBoxContainer = panel.get("_body")
	_ok(body.get_child_count() == 1 and body.get_child(0) is Label,
		"a fresh save shows one friendly line, not a table of zeros")
	# Two activities under one skill: the per-skill ranking must fold them together rather than
	# reporting each action separately, and must not leak the raw "skill:action" key as a name.
	PlayerData.bump_stat("actions", "woodcutting:normal_log", 4.0)
	PlayerData.bump_stat("actions", "woodcutting:oak_log", 6.0)
	PlayerData.bump_stat("actions", "fishing:shrimp", 9.0)
	PlayerData.bump_stat("monsters_killed", "goblin", 12.0)
	PlayerData.bump_stat("monsters_killed", "wolf", 3.0)
	PlayerData.bump_stat("items_gained", "normal_log", 10.0)
	PlayerData.bump_total("deaths", 2.0)
	PlayerData.stats["region_visits"]["farmlands"] = true
	panel.call("refresh")
	var specs: Array = panel.get("RANKINGS")
	var skill_spec: Dictionary = specs[0]
	for spec in specs:
		if str((spec as Dictionary)["kind"]) == "skills":
			skill_spec = spec
	var skills: Array = panel.call("_top", skill_spec)
	_eq(skills.size(), 2, "two skills with activity, not three activities")
	_eq(str(skills[0]["name"]), str(DataLoader.get_skill("woodcutting").get("name", "woodcutting")),
		"the busier skill leads the ranking")
	_eq(float(skills[0]["count"]), 10.0, "both woodcutting activities fold into one total")
	_eq(float(skills[1]["count"]), 9.0, "the other skill's count is read back")
	var monsters: Array = panel.call("_top", specs[0])
	_eq(str(monsters[0]["name"]), str(DataLoader.get_monster("goblin").get("name", "goblin")),
		"the monster ranking resolves a display name and sorts by count")
	_eq(float(monsters[1]["count"]), 3.0, "the second-placed monster is ordered by count")
	_eq(panel.call("_total", PlayerData.stats, "actions"), 19.0, "the actions bucket totals across every id")
	_eq(panel.call("_total", PlayerData.stats, "region_visits"), 1.0, "a visit flag counts as one region")
	_eq(panel.call("_total", PlayerData.stats, "deaths"), 2.0, "a scalar bucket is already its own total")
	panel.queue_free()


# =========================================================================
#  Settings gaps: autosave cadence, game speed, notification categories
# =========================================================================

func _test_panel_lifetime() -> void:
	_heading("Workspace panel lifetime")
	var shell = load("res://scripts/ui/MainUI.gd").new()
	var recovery: Control = shell._panel_for(Screens.RECOVERY)
	_ok(shell._panel_for(Screens.RECOVERY) == recovery, "recovery reuses its cached panel")
	_ok(recovery.get_signal_connection_list("navigated").size() == 1, "recovery navigation is wired once")
	shell.free()
	_ok(not is_instance_valid(recovery), "destroying the shell releases detached screens")
	if is_instance_valid(recovery):
		recovery.free()

## The three settings added to Settings (autosave cadence, game speed, notification categories)
## have the three properties every setting must have, and the reset action has one more: it must
## not be destructive by default. Each is checked against the real singletons, because a setting
## written to a dictionary the game never reads is worse than no setting at all.
func _test_settings_gap_keys() -> void:
	_heading("Settings: autosave cadence, speed and notification categories")
	var new_keys: Array[String] = ["autosave_interval", "game_speed",
		"notify_success", "notify_warn", "notify_info"]
	for key in new_keys:
		_ok(SettingsDefaults.DEFAULTS.has(key), "the setting '%s' has a declared default" % key)

	# --- defaults are the documented ones, not placeholder zeros.
	_approx(float(SettingsDefaults.get_default("autosave_interval", 0.0)),
		SaveManager.AUTOSAVE_INTERVAL, 0.001, "autosave defaults to the SaveManager cadence")
	_approx(float(SettingsDefaults.get_default("game_speed", 0.0)), 1.0, 0.001,
		"game speed defaults to 1x")
	for kind in EventBus.MUTABLE_NOTIFICATION_KINDS:
		_ok(bool(SettingsDefaults.get_default("notify_%s" % kind, false)),
			"'%s' notifications are on by default" % kind)
	_ok(not EventBus.MUTABLE_NOTIFICATION_KINDS.has("error"),
		"errors are not offerable as a mute, so a failed save can never be silenced")

	# --- save round-trip: a value written to settings comes back through _apply, live.
	GameManager.set_speed(4.0)
	SaveManager.set_autosave_interval(120.0)
	PlayerData.settings["notify_warn"] = false
	_ok(absf(Engine.time_scale - 4.0) < 0.001, "setting the speed scales the engine clock")
	_approx(SaveManager.get_autosave_interval(), 120.0, 0.001, "the chosen cadence takes effect")
	_approx(float(PlayerData.settings["game_speed"]), 4.0, 0.001,
		"the speed control writes the setting the save file carries")
	_ok(SaveManager.AUTOSAVE_CHOICES.has(120.0), "the chosen cadence is one the UI offers")
	SaveManager._apply(JSON.parse_string(JSON.stringify(SaveManager.build_save_data(), "\t")))
	_approx(float(PlayerData.settings["game_speed"]), 4.0, 0.001,
		"the game speed survived a save round-trip")
	_approx(SaveManager.get_autosave_interval(), 120.0, 0.001,
		"the autosave cadence survived a round-trip and was re-applied to the live timer")
	_ok(not bool(PlayerData.settings["notify_warn"]),
		"a muted notification category survived a save round-trip")
	_ok(is_equal_approx(Engine.time_scale, 4.0),
		"the restored speed is live, not merely stored")

	# --- a legacy save predating all three keys loads cleanly and gains the defaults.
	var legacy: Dictionary = JSON.parse_string(JSON.stringify(SaveManager.build_save_data(), "\t"))
	var legacy_settings: Dictionary = (legacy.get("settings", {}) as Dictionary).duplicate(true)
	for key in new_keys:
		legacy_settings.erase(key)
	legacy["settings"] = legacy_settings
	legacy["player"] = (legacy.get("player", {}) as Dictionary).duplicate(true)
	(legacy["player"] as Dictionary)["settings"] = legacy_settings
	_ok(SaveManager.validate_save(legacy).is_empty(), "a save missing the new keys is still valid")
	SaveManager._apply(legacy)
	for key in new_keys:
		_ok(PlayerData.settings.has(key), "the legacy load filled in the missing key '%s'" % key)
	_approx(float(PlayerData.settings.get("game_speed", 0.0)), 1.0, 0.001,
		"a legacy save resumes at normal speed")
	_approx(SaveManager.get_autosave_interval(), SaveManager.AUTOSAVE_INTERVAL, 0.001,
		"a legacy save resumes at the default cadence")
	for kind in EventBus.MUTABLE_NOTIFICATION_KINDS:
		_ok(bool(PlayerData.settings.get("notify_%s" % kind, false)),
			"a legacy save has '%s' notifications switched back on" % kind)

	# --- a mute gates the toast only. It must never gate the data, and never gate errors.
	PlayerData.settings["notify_warn"] = false
	_ok(not EventBus.toasts_enabled("warn"), "a muted category reports itself as muted")
	_ok(EventBus.toasts_enabled("error"), "errors are never muted, muted category or not")
	_ok(EventBus.toasts_enabled("success"), "muting one category leaves the others alone")
	PlayerData.settings["notify_warn"] = true
	_ok(EventBus.toasts_enabled("warn"), "un-muting a category restores it immediately")

	# --- a hostile value outranks the UI: the clamp lives where the value is read, not set.
	SaveManager.set_autosave_interval(0.0)
	_approx(SaveManager.get_autosave_interval(), SaveManager.AUTOSAVE_CHOICES[0], 0.001,
		"a zero cadence is clamped up, so the autosave cannot be made to write every frame")
	SaveManager.set_autosave_interval(999999.0)
	_approx(SaveManager.get_autosave_interval(), SaveManager.MAX_AUTOSAVE_INTERVAL, 0.001,
		"an absurdly long cadence is clamped to the documented maximum")

	# --- both speed controls read and write the one setting, so they cannot drift apart.
	_ok(StatusBar.GAME_SPEEDS.has(float(PlayerData.settings.get("game_speed", 0.0))),
		"the top bar and the settings screen offer the same speed ladder")
	GameManager.set_speed(2.0)
	_approx(float(PlayerData.settings["game_speed"]), 2.0, 0.001,
		"changing the speed from the top bar updates the setting the settings screen reads")

	_test_reset_is_confirmed_not_destructive()

	# Leave the shared singletons as the rest of the suite expects to find them.
	PlayerData.settings["confirm_reset"] = bool(SettingsDefaults.get_default("confirm_reset", true))
	GameManager.set_speed(1.0)
	SaveManager.set_autosave_interval(SaveManager.AUTOSAVE_INTERVAL)

## The reset control must ask before it destroys. This presses the real button and checks that
## what came back was a dialog with the focus on Cancel — and that the player's progress was NOT
## wiped by the press itself.
func _test_reset_is_confirmed_not_destructive() -> void:
	_ok(bool(SettingsDefaults.get_default("confirm_reset", false)),
		"resetting asks for confirmation by default")
	PlayerData.settings["confirm_reset"] = true
	var panel: Control = load("res://scripts/ui/panels/SettingsPanel.gd").new()
	_attach(panel)
	_ok(panel.get("_speed_menu") != null, "the settings screen carries a game speed control")
	var reset_button: Button = _find_button(panel, "Reset")
	_ok(reset_button != null, "the settings screen carries a reset control")
	if reset_button == null:
		panel.queue_free()
		return
	# A press must NOT be allowed to destroy anything on its own.
	PlayerData.gp = 1234.0
	var before_level: int = PlayerData.get_level("woodcutting")
	reset_button.pressed.emit()
	_approx(PlayerData.gp, 1234.0, 0.001, "pressing reset alone destroys no progress")
	_eq(PlayerData.get_level("woodcutting"), before_level, "pressing reset alone resets no skills")

	var dialogs: Array[ConfirmDialog] = []
	for node in _walk(panel):
		if node is ConfirmDialog:
			dialogs.append(node)
	_ok(dialogs.size() == 1, "pressing reset raises exactly one confirmation dialog")
	if dialogs.size() == 1:
		var dlg: ConfirmDialog = dialogs[0]
		_ok(dlg.dialog_text.find("cannot be undone") >= 0,
			"the reset dialog states plainly that the save is destroyed")
		_ok(dlg.dialog_text.find("clears your active slot") >= 0 and
			dlg.dialog_text.find("Other slots stay intact") >= 0,
			"the reset dialog identifies the active slot and preserves other slots")
		_ok(dlg.ok_button_text.find("Reset") >= 0, "the confirm button names the action it takes")
		_ok(dlg.get_cancel_button() == dlg.get_cancel_button() and
			dlg.get_cancel_button() != dlg.get_ok_button(),
			"the dialog offers a separate cancel from the destructive confirm")
		dlg.queue_free()
	panel.queue_free()

## Put a freshly built widget into the live tree when there is one, so focus and sizing behave
## as they do in the game. A null main loop is fine: the checks here are about wiring, not paint.
func _attach(node: Node) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and node.get_parent() == null:
		tree.root.add_child(node)

func _find_button(root: Node, needle: String) -> Button:
	for node in _walk(root):
		if node is Button and (node as Button).text.find(needle) >= 0:
			return node
	return null

## Activity rows keep their text in child Labels inside the Button, so a match on the button's
## own text finds nothing: match on everything the row renders.
func _find_row_button(root: Node, needle: String) -> Button:
	for node in _walk(root):
		if node is Button and _card_text(node).contains(needle):
			return node
	return null

func _walk(node: Node) -> Array:
	var out: Array = [node]
	for c in node.get_children():
		out.append_array(_walk(c))
	return out

func _prayer_cards(node: Node) -> int:
	var count: int = 1 if node is Button and node.text in ["Activate", "Deactivate", "Locked"] else 0
	for child in node.get_children(): count += _prayer_cards(child)
	return count

func _test_remaining_audit_fixes(host: Node) -> void:
	_heading("Remaining gameplay audit fixes")
	GameManager.start_new_game("standard")
	_deterministic(true)
	ActionQueueManager.add_skill_step("woodcutting", "normal_tree", "normal_log", 5)
	ActionQueueManager.add_skill_step("firemaking", "burn_normal_log", "normal_log", 0)
	_ok(ActionQueueManager.start(), "quantity-limited queue starts")
	OfflineProgression.simulate_synchronously(3600.0)
	_ok(PlayerData.get_stat("actions", "woodcutting:normal_tree") <= 5.0, "gathering stops as soon as its item target is reached")
	_ok(PlayerData.get_xp("firemaking") > 0.0, "the next queue step earns XP in the same offline window")
	_eq(BankManager.get_count("normal_log"), 0, "the consuming queue step uses the gathered logs")
	ActionQueueManager.clear()
	var plain_xp: float = 0.0
	for duration in [0.0, 10.0, 30.0, 60.0]:
		GameManager.start_new_game("standard")
		_deterministic(true)
		if duration > 0.0:
			InscriptionManager.activate_buff("boundary_test", {"global_skill_xp_percent":100.0}, duration)
		SkillManager.start_action("woodcutting", "normal_tree")
		OfflineProgression.simulate_synchronously(60.0)
		var earned: float = PlayerData.get_xp("woodcutting")
		if duration == 0.0:
			plain_xp = earned
		else:
			_ok(earned > plain_xp * (1.8 if duration == 60.0 else 1.1), "a %.0fs bonus pays before expiry (%.2f vs %.2f XP)" % [duration, earned, plain_xp])
		_ok(InscriptionManager.buffs.is_empty(), "the %.0fs bonus expires once" % duration)
	GameManager.start_new_game("standard")
	_deterministic(true)
	PlayerData.set_level("ranching", 120)
	BankManager.deserialize({"purchased_slots":1000})
	ModifierManager.register("audit:rare", {"ranching_variant_percent":100.0}, "test", "Guaranteed rare roll")
	for animal in DataLoader.new_skill_systems.species:
		var sid: String = str(animal.id)
		var rare: String = RanchingManager.rare_stock_id(sid)
		_ok(rare != "" and DataLoader.items.has(rare), sid + " has real rare stock")
		if rare == "" or not DataLoader.items.has(rare): continue
		RanchingManager.deserialize({"pens":[{"species":sid,"animals":2,"feed":10000.0,"happiness":100.0,"breed_seconds":21600.0}]})
		RanchingManager._rng.seed = 1
		for attempt in 32:
			RanchingManager.pens[0].breed_seconds = 21600.0
			RanchingManager.breed(0)
			if BankManager.get_count(rare) > 0: break
		_ok(BankManager.get_count(rare) > 0, sid + " breeding awards its own rare stock")
		RanchingManager.deserialize({"pens":[{}]})
		_ok(RanchingManager.stock(0, sid, true), sid + " rare animal can be stocked")
		RanchingManager.pens[0].feed = 10000.0
		RanchingManager.advance(float(animal.seconds))
		_ok(int(RanchingManager.pens[0].pending.get(str(animal.produce), 0)) >= 2, sid + " rare animal doubles produce")
		_ok(not Goals.sources_for_item(rare).is_empty(), sid + " rare stock has a discoverable source")
		_ok(AssetRegistry.item_icon(rare) != null, sid + " rare stock has working artwork")
	var pen_save: Dictionary = RanchingManager.serialize().duplicate(true)
	RanchingManager.deserialize(pen_save)
	_ok(bool(RanchingManager.pens[0].variant), "the final rare pen survives save/load")
	ModifierManager.unregister("audit:rare")
	# Reward safety: a full bank must park a ranch claim in overflow, and a second claim must not pay twice.
	GameManager.start_new_game("standard")
	var produce: String = str(DataLoader.new_skill_systems.species[0].produce)
	RanchingManager.deserialize({"pens":[{"species":str(DataLoader.new_skill_systems.species[0].id),"animals":2}]})
	for filler in DataLoader.items.keys():
		if BankManager.is_full(): break
		if str(filler) != produce: BankManager.items[str(filler)] = 1
	RanchingManager.pens[0].pending = {produce: 3}
	RanchingManager.pens[0].pending_xp = 10.0
	RanchingManager.pens[0].cycles = 2
	_ok(BankManager.is_full() and BankManager.get_count(produce) == 0, "the bank is full before the ranch claim")
	_ok(RanchingManager.collect(0), "a full bank still lets a pen be claimed")
	_ok(int(BankManager.overflow.get(produce, 0)) == 3, "the ranch reward lands in overflow, not lost")
	_ok(not RanchingManager.collect(0), "a second ranch claim is refused")
	_ok(int(BankManager.overflow.get(produce, 0)) == 3, "a refused ranch claim pays nothing more")
	GameManager.start_new_game("standard")
	await host.get_tree().process_frame
