extends VBoxContainer
## CombatPanel — expedition preparation and the live fight.
##
## The design pillar is "combat rewards preparation rather than frantic clicking": there is no
## input during a fight. This screen is therefore built as a preparation sheet (style, loadout,
## supplies, rules) plus a live readout. Retreat is one button and costs nothing.

signal navigated(route: Dictionary)
signal context_changed(ctx: Dictionary)

const Battlefield = preload("res://scripts/ui/panels/CombatBattlefield.gd")
const FEATURED_ENCOUNTERS := {
	"Expeditions": "into_the_mist", "Strongholds": "ashward_fortress", "Raids": "infernal_crucible",
}

var _battle: Battlefield
var _dashboard: BoxContainer
var _readiness: PanelContainer
var _encounter_button: Button
var _encounter_panel: PanelContainer
var _eat_button: Button
var _retreat_button: Button
var _inspect_button: Button
var _food_warning: Label
var _entry_notice: Label
var _entry_terms: Label
var _mode_buttons: Dictionary = {}
var _quick_food_slots: Array[Dictionary] = []
var _combat_controls_tick := 0.0
var _strategy_open := false

var _place_list: ItemList
var _places: Array = []
var _style_menu: OptionButton
var _melee_menu: OptionButton
var _area_menu: OptionButton
var _fight_button: Button
var _fight_box: VBoxContainer
var _food_box: VBoxContainer
var _prep_box: VBoxContainer
var _places_box: VBoxContainer
var _log: Dictionary
var _triggers: Dictionary
var _selected_area: String = ""
var _built: bool = false
var _enemy_bar: ProgressBar = null
var _enemy_text: Label = null
var _player_bar: ProgressBar = null
var _player_text: Label = null
## Live meter rows (DPS etc). Polled in _process like the HP bars, so the numbers can never
## disagree with the fight that produced them.
var _meter_box: VBoxContainer = null
var _meter_labels: Dictionary = {}
var expeditions_only: bool = false
var _strongholds_only: bool = false
var _raids_only: bool = false
var _dungeons_only: bool = false
var _challenge_expanded: bool = false

func _ready() -> void:
	_log = Widgets.event_log(40)
	_triggers = Widgets.event_log(30)
	add_theme_constant_override("separation", UITokens.SP_5)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build()
	EventBus.combat_started.connect(func(_c): _log["push"].call("Fight begun."); refresh())
	EventBus.combat_ended.connect(func(c): _log["push"].call("Fight ended (%s)." % str(c.get("reason", ""))); refresh())
	EventBus.monster_killed.connect(func(m): _log["push"].call("Defeated %s." % str(DataLoader.get_monster(m).get("name", m))))
	EventBus.monster_attacked.connect(_on_monster_attacked)
	EventBus.player_attacked.connect(_on_player_attacked)
	EventBus.player_died.connect(func(c): _log["push"].call("Defeated by %s." % str(c.get("killer", "an enemy"))))
	EventBus.dungeon_completed.connect(func(d):
		_log["push"].call("%s cleared." % str(DataLoader.get_dungeon(d).get("name", d)))
		if str(d) == _selected_area and (_raids_only or str(d) == Goals.FIRST_DUNGEON or not CombatManager.salvage_status(str(d)).is_empty()):
			call_deferred("_rebuild_places"))
	EventBus.ability_triggered.connect(_on_ability_triggered)
	EventBus.player_special_attack.connect(_on_special_attack)
	EventBus.monster_special_attack.connect(_battle.boss_special)
	# An adopted preset rewrites the active strategy and the effective loadout, so both are read
	# back here rather than assumed: this panel displays what CombatManager actually adopted.
	EventBus.strategy_changed.connect(func(_name): refresh())
	EventBus.state_refreshed.connect(refresh)
	EventBus.activity_changed.connect(_refresh_fight)
	EventBus.monster_phase_entered.connect(_on_monster_phase)
	EventBus.bank_changed.connect(_update_food_controls)
	refresh()

func _process(_delta: float) -> void:
	# Bars are polled from the live simulation (same contract as the activity strip): the
	# readout must never disagree with the fight that grants rewards.
	if not _built or not is_visible_in_tree():
		return
	if _battle != null:
		_battle.refresh()
		_battle.tick()
		_combat_controls_tick += _delta
		if _combat_controls_tick >= 0.20:
			_combat_controls_tick = 0.0
			_update_battle_controls()
	if CombatManager.state == CombatManager.State.FIGHTING:
		_live_bar(_enemy_bar, _enemy_text, CombatManager.monster_hp, maxf(1.0, float(CombatManager.monster_max_hp)),
			"%s / %s" % [UIStyle.fmt(CombatManager.monster_hp), UIStyle.fmt(CombatManager.monster_max_hp)])
		_live_bar(_player_bar, _player_text, CombatManager.player_hp, maxf(1.0, CombatManager._compute_max_hp()),
			"Your HP %s / %s" % [UIStyle.fmt(CombatManager.player_hp), UIStyle.fmt(CombatManager._compute_max_hp())])
	_update_food_controls()
	_refresh_meters()

## Damage-per-second and session tallies. Reuses CombatManager.session_readout() so the
## rolling window is computed once, in the simulation, not re-derived per frame per widget.
func _refresh_meters() -> void:
	if _meter_box == null or not is_instance_valid(_meter_box):
		return
	var r: Dictionary = CombatManager.session_readout()
	var values: Dictionary = {
		"dps": "%.1f/s" % float(r["dps"]),
		"fight_dps": "%.1f/s" % float(r["fight_dps"]),
		"damage_dealt": UIStyle.fmt(float(r["damage_dealt"])),
		"normal": UIStyle.fmt(r.normal),
		"special": "%s (%d hits)" % [UIStyle.fmt(r.special), r.special_hits],
		"status": UIStyle.fmt(r.status),
		"healing": UIStyle.fmt(r.healing),
		"food_healing": UIStyle.fmt(r.food_healing),
		"sunrise": "+%s HP (%d hits)" % [UIStyle.fmt(r.sunrise), r.sunrise_hits],
		"eclipse": "+%s dmg (%d extra casts)" % [UIStyle.fmt(r.eclipse), r.eclipse_extra],
		"damage_taken": UIStyle.fmt(float(r["damage_taken"])),
		"gp_earned": UIStyle.fmt(float(r["gp_earned"])),
		"kills": "%d" % int(r["kills"]),
		"deaths": "%d" % int(r["deaths"]),
		"fight_time": UIStyle.fmt_duration(float(r["fight_time"])),
	}
	for key in _meter_labels.keys():
		var node: Variant = _meter_labels[key]
		if node is Label and is_instance_valid(node):
			(node as Label).text = str(values.get(str(key), "—"))

func _live_bar(bar: ProgressBar, text_node: Label, value: float, maximum: float, text: String) -> void:
	if bar != null and is_instance_valid(bar):
		bar.max_value = maximum
		bar.value = value
	if text_node != null and is_instance_valid(text_node):
		text_node.text = text

func focus_route(route: Dictionary) -> void:
	var area_id: String = str(route.get("area_id", ""))
	if area_id != "":
		_selected_area = area_id
		_dungeons_only = DataLoader.dungeons.has(area_id)
		_strongholds_only = bool(DataLoader.get_dungeon(area_id).get("stronghold", false))
		_raids_only = bool(DataLoader.get_dungeon(area_id).get("raid", false))
		_rebuild_places()
		_rebuild_prep()

func detail_context() -> Dictionary:
	if CombatManager.current_monster_id != "":
		return {"kind": "region", "area_id": str(CombatManager.context.get("id", _selected_area))}
	if _selected_area != "":
		return {"kind": "region", "area_id": _selected_area}
	return {}

func _build() -> void:
	_built = true
	if expeditions_only:
		_build_expedition_tabs()
	_build_battle_layout()


func _build_expedition_tabs() -> void:
	var tabs := Widgets.chip_row([])
	var group := ButtonGroup.new()
	for mode: String in FEATURED_ENCOUNTERS:
		var button := UIStyle.button(mode)
		button.icon = AssetRegistry.icon("dungeons", FEATURED_ENCOUNTERS[mode])
		button.add_theme_constant_override("icon_max_width", UITokens.ICON_SM)
		button.add_theme_stylebox_override("pressed", UIStyle.flat_box("raised", true))
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_select_expedition_mode.bind(mode))
		_mode_buttons[mode] = button
		tabs.add_child(button)
	add_child(tabs)


func _select_expedition_mode(mode: String) -> void:
	if mode == "Raids":
		_show_raids()
	else:
		_show_strongholds(mode == "Strongholds")


func _expedition_mode() -> String:
	return "Raids" if _raids_only else ("Strongholds" if _strongholds_only else "Expeditions")


func _build_battle_layout() -> void:
	_dashboard = BoxContainer.new()
	_dashboard.vertical = true
	_dashboard.add_theme_constant_override("separation", UITokens.SP_5)
	add_child(_dashboard)

	var actions := Widgets.chip_row([])
	_fight_button = UIStyle.primary_button("Start fight")
	_fight_button.pressed.connect(_on_fight)
	actions.add_child(_fight_button)
	_eat_button = UIStyle.primary_button("Eat")
	_eat_button.pressed.connect(func(): CombatManager.eat_best_food())
	actions.add_child(_eat_button)
	_retreat_button = UIStyle.danger_button("Retreat", "End the current encounter")
	_retreat_button.pressed.connect(func(): CombatManager.stop_combat("retreat"))
	actions.add_child(_retreat_button)
	_encounter_button = UIStyle.button("Change encounter")
	_encounter_button.toggle_mode = true
	_encounter_button.toggled.connect(func(open): _encounter_panel.visible = open)
	actions.add_child(_encounter_button)
	_inspect_button = UIStyle.mini_button("Inspect encounter")
	_inspect_button.pressed.connect(func():
		var id: String = str(CombatManager.context.get("id", _selected_area))
		if id != "":
			context_changed.emit({"kind": "region", "area_id": id}))
	actions.add_child(_inspect_button)
	_battle = Battlefield.new()
	_battle.build(actions)
	_dashboard.add_child(_battle)

	_readiness = UIStyle.panel()
	_readiness.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_dashboard.add_child(_readiness)
	var column := UIStyle.vbox(UITokens.SP_4)
	_readiness.add_child(column)
	column.add_child(UIStyle.section("Readiness"))
	_entry_notice = _wrapped("", UITokens.AMBER)
	_entry_notice.hide()
	column.add_child(_entry_notice)
	if expeditions_only:
		_entry_terms = _wrapped("", UITokens.TEXT_MUTED)
		_entry_terms.hide()
		column.add_child(_entry_terms)
	_food_warning = _wrapped("", UITokens.AMBER)
	column.add_child(_food_warning)
	_food_box = UIStyle.vbox(UITokens.SP_3)
	column.add_child(_food_box)
	_prep_box = UIStyle.vbox(UITokens.SP_4)
	column.add_child(_prep_box)

	_encounter_panel = UIStyle.panel()
	_encounter_panel.hide()
	add_child(_encounter_panel)
	_places_box = UIStyle.vbox(UITokens.SP_4)
	_encounter_panel.add_child(_places_box)

	var diagnostic_card := UIStyle.panel()
	add_child(diagnostic_card)
	var diagnostic_body := UIStyle.vbox(UITokens.SP_3)
	diagnostic_card.add_child(diagnostic_body)
	var diagnostics := UIStyle.button("Fight details, meters & log")
	diagnostics.toggle_mode = true
	diagnostic_body.add_child(diagnostics)
	_fight_box = UIStyle.vbox(UITokens.SP_3)
	_fight_box.hide()
	diagnostic_body.add_child(_fight_box)
	diagnostics.toggled.connect(func(open): _fight_box.visible = open)
	resized.connect(_reflow_battle)
	_reflow_battle()
	_update_battle_controls()


func _reflow_battle() -> void:
	_dashboard.vertical = size.x < 900
	_readiness.custom_minimum_size.x = 0 if _dashboard.vertical else 298


func _update_battle_controls() -> void:
	var active: bool = CombatManager.state != CombatManager.State.IDLE
	_fight_button.visible = not active
	_encounter_button.visible = not active
	if active and _encounter_button.button_pressed:
		_encounter_button.button_pressed = false
	if expeditions_only:
		var selected := _expedition_mode()
		for mode in _mode_buttons:
			var button: Button = _mode_buttons[mode]
			button.set_pressed_no_signal(mode == selected)
			button.disabled = active
		_entry_terms.visible = not active and _entry_terms.text != ""
	_update_entry_notice(active)
	_retreat_button.visible = active
	_eat_button.visible = active
	if active:
		var food: String = CombatManager.find_food()
		_eat_button.disabled = food == "" or CombatManager.player_hp >= CombatManager._compute_max_hp()
		_eat_button.tooltip_text = "No usable food" if food == "" else str(DataLoader.get_item(food).get("name", food))
	var slotted := false
	for id in EquipmentManager.food_slots:
		if id != "" and BankManager.has_item(id, 1):
			slotted = true
			break
	var warning := "" if slotted else ("No food equipped · food available in Storage" if _food_count() > 0 else "No food equipped · defeat ends the run")
	if _food_warning.text != warning:
		_food_warning.text = warning
	_food_warning.visible = warning != ""


# =========================================================================
#  Refresh
# =========================================================================

func refresh() -> void:
	if not _built or Widgets.defer_offscreen_rebuild(self, refresh):
		return
	_rebuild_food()
	_rebuild_prep()
	_refresh_fight()
	_rebuild_places()
	if _battle != null:
		_update_battle_controls()

func _update_entry_notice(active: bool) -> void:
	var message := ""
	if active and CombatManager.equipment_locked():
		message = "Equipment locked for this run"
	elif not active and _fight_button.disabled and _fight_button.tooltip_text != "":
		message = _fight_button.tooltip_text
	if _entry_notice.text != message:
		_entry_notice.text = message
	_entry_notice.visible = message != ""


func _add_dungeon_challenges() -> void:
	if not (expeditions_only or DataLoader.dungeons.has(_selected_area)):
		return
	var heading := UIStyle.button("Dungeon challenges (%d/%d) %s" % [DungeonModifierManager.selected_ids.size(), DungeonModifierManager.MAX_SELECTED, "▾" if _challenge_expanded else "▸"])
	heading.pressed.connect(func():
		_challenge_expanded = not _challenge_expanded
		_rebuild_prep())
	_prep_box.add_child(heading)
	if not _challenge_expanded:
		return
	_prep_box.add_child(UIStyle.label("Choose up to three modifiers before entering a dungeon. More danger increases the GP paid on each full clear.", true, UITokens.FONT_SMALL))
	for id in DungeonModifierManager.definitions:
		var entry: Dictionary = DungeonModifierManager.definitions[id]
		var modifier_id: String = str(id)
		var enabled: bool = DungeonModifierManager.selected_ids.has(modifier_id)
		var button := UIStyle.button(("✓ " if enabled else "○ ") + str(entry.get("name", id)) + " · +%d%% clear GP" % int(entry.get("reward_bonus_percent", 0)))
		button.disabled = DungeonModifierManager.active_dungeon != ""
		button.tooltip_text = str(entry.get("description", ""))
		button.pressed.connect(func(): DungeonModifierManager.toggle(modifier_id))
		_prep_box.add_child(button)

func _rebuild_prep() -> void:
	_clear(_prep_box)
	var row := UIStyle.vbox(UITokens.SP_2)
	row.add_child(UIStyle.label("Attack style", true, UITokens.FONT_SMALL))
	_style_menu = Widgets.option_menu(["Melee", "Ranged", "Magic"], func(i):
		CombatManager.attack_style = ["melee", "ranged", "magic"][i]
		_refresh_fight(), _style_index())
	_style_menu.tooltip_text = "Combat triangle: melee beats ranged, ranged beats magic, magic beats melee"
	row.add_child(_style_menu)
	_melee_menu = Widgets.option_menu(["Stab (Bladework)", "Slash (Might)", "Block (Warding)"], func(i):
		CombatManager.melee_style = ["stab", "slash", "block"][i]
		_refresh_fight(), maxi(0, ["stab", "slash", "block"].find(CombatManager.melee_style)))
	_melee_menu.tooltip_text = "Which melee skill trains while you fight"
	row.add_child(_melee_menu)
	_prep_box.add_child(row)
	var preset := _wrapped("Preset · " + str(CombatManager.active_strategy.get("name", "Default")), UITokens.TEXT_MUTED)
	_prep_box.add_child(preset)
	var strategy := UIStyle.button("Strategy & stats")
	strategy.toggle_mode = true
	strategy.set_pressed_no_signal(_strategy_open)
	_prep_box.add_child(strategy)
	var details := UIStyle.vbox(UITokens.SP_3)
	details.visible = _strategy_open
	_prep_box.add_child(details)
	strategy.toggled.connect(func(open):
		_strategy_open = open
		details.visible = open)
	details.add_child(_build_strategy())
	_add_dungeon_challenges()

	# Supplies and rules, stated explicitly.
	var summary: Dictionary = CombatManager.player_combat_summary()
	var evasion: Dictionary = summary["evasion"]
	var forecast: Dictionary = PrayerManager.runway()
	var you := Widgets.section_card("You", "your numbers for this fight")
	details.add_child(you)
	Widgets.section_body(you).add_child(Widgets.chip_row([
		Widgets.stat_chip("skills", "strength", UIStyle.fmt(float(summary["max_hit"])), "Your max hit", UITokens.RED),
		Widgets.stat_chip("skills", "attack", UIStyle.fmt(float(summary["accuracy"])), "Your accuracy rating"),
		Widgets.stat_chip("slots", "shield", "%s / %s / %s" % [UIStyle.fmt(float(evasion["melee"])), UIStyle.fmt(float(evasion["ranged"])), UIStyle.fmt(float(evasion["magic"]))],
			"Your evasion against melee / ranged / magic"),
		Widgets.stat_chip("skills", "defence", UIStyle.fmt_percent(float(summary["damage_reduction"]) / 100.0), "Your damage reduction", UITokens.TEAL),
		Widgets.stat_chip("skills", "prayer", "%.0f pts" % PlayerData.prayer_points,
			"Prayer supply: %.1f points per minute · %s" % [float(forecast.per_minute), "no drain" if is_inf(float(forecast.seconds)) else "lasts " + UIStyle.fmt_duration(float(forecast.seconds))]),
	]))
	var target: String = CombatManager.current_monster_id
	if target == "" and _selected_area != "":
		var place: Dictionary = DataLoader.get_dungeon(_selected_area) if DataLoader.dungeons.has(_selected_area) else DataLoader.areas.get(_selected_area, {})
		if not place.get("monsters", []).is_empty(): target = str(place.monsters[0])
	if target != "":
		var enemy: Dictionary = DataLoader.get_monster(target)
		var evasion_key: String = str(summary.style) + "_evasion"
		var tri: Dictionary = CombatFormulas.triangle(str(summary.style), str(enemy.get("attack_type", "melee")), DataLoader.game_modes.get(PlayerData.game_mode, {}))
		var chance: float = clampf(CombatFormulas.chance_to_hit(float(summary.accuracy), float(enemy.get(evasion_key, 10))) + float(tri.accuracy_percent) + float(CombatManager._active_hazard().get("player_accuracy_percent", 0)), 0, 100)
		var mh: int = maxi(1, floori(float(summary.max_hit) * (1.0 + float(tri.damage_percent) / 100.0)))
		var mn: int = CombatFormulas.min_hit(mh, ModifierManager.get_modifier(ModifierKeys.MIN_HIT_PERCENT_OF_MAX) / 100.0, ModifierManager.get_modifier(ModifierKeys.MIN_HIT_FLAT))
		Widgets.section_body(you).add_child(Widgets.chip_row([
			Widgets.stat_chip("skills", "attack", "≈ %.1f dmg" % (float(mn + mh) * 0.5 * chance / 100.0 * (1.0 - float(enemy.get("damage_reduction", 0)) / 100.0)),
				"Expected damage per swing against %s" % str(enemy.get("name", target)), UITokens.RED),
			Widgets.stat_chip("skills", "ranged", "%.1f%%" % chance, "Your hit chance against %s" % str(enemy.get("name", target)), UITokens.TEAL),
		]))
		# Combat-triangle guidance: the relation is already computed above (`tri`), but the
		# player never sees WHY their numbers are low. State it plainly so a disadvantage is a
		# choice, not a surprise. melee>ranged>magic>melee.
		var enemy_style: String = str(enemy.get("attack_type", "melee"))
		var style_name := {"melee": "Melee", "ranged": "Ranged", "magic": "Magic"}
		match str(tri.get("relation", "neutral")):
			"disadvantage":
				details.add_child(UIStyle.colored_label(
					"⚠ Triangle disadvantage: your %s is weak against this %s enemy (−%d%% accuracy, −%d%% damage). %s would counter it." % [
						style_name.get(str(summary.style), str(summary.style)), style_name.get(enemy_style, enemy_style),
						int(absf(float(tri.accuracy_percent))), int(absf(float(tri.damage_percent))),
						style_name.get({"melee": "magic", "ranged": "melee", "magic": "ranged"}.get(enemy_style, "Melee"), "Melee")],
					UITokens.AMBER, UITokens.FONT_SMALL))
			"advantage":
				details.add_child(UIStyle.colored_label(
					"✓ Triangle advantage: your %s counters this %s enemy (+%d%% accuracy, +%d%% damage)." % [
						style_name.get(str(summary.style), str(summary.style)), style_name.get(enemy_style, enemy_style),
						int(float(tri.accuracy_percent)), int(float(tri.damage_percent))],
					UITokens.GREEN, UITokens.FONT_SMALL))
			_:
				pass
	var food: int = _food_count()
	if food <= 0:
		details.add_child(UIStyle.colored_label(
			"No food. A defeat ends the fight and, offline, ends the whole session — bring supplies or train Vitality first.",
			UITokens.AMBER, UITokens.FONT_SMALL))

	# The auto-eat rule is derived from the tier the player owns; it is stated, not guessed at.
	var tier: int = int(PlayerData.settings.get("auto_eat_tier", 0))
	var rule: String = "not purchased"
	if tier > 0 and CombatManager.AUTO_EAT.has(tier):
		var cfg: Dictionary = CombatManager.AUTO_EAT[tier]
		rule = "eats below %s%% HP, heals to %s%% at %s%% efficiency" % [
			UIStyle.fmt(float(cfg["threshold"])), UIStyle.fmt(float(cfg["heal_to"])), UIStyle.fmt(float(cfg["efficiency"]))]
	# A count of 0 is not self-evidently a problem, so the glyph states it, not just the colour.
	details.add_child(Widgets.chip_row([
		Widgets.stat_chip("skills", "cooking", "%s %s" % [UIStyle.fmt_exact(float(food)), "✓" if food > 0 else "✗ none"],
			"Food in storage", UITokens.GREEN if food > 0 else UITokens.RED),
		Widgets.stat_chip("skills", "hitpoints", "auto-eat " + ("off" if tier <= 0 else "tier %d" % tier),
			"Auto-eat rule: " + rule, UITokens.GREEN if tier > 0 else UITokens.AMBER),
		Widgets.stat_chip("status", "idle", "offline " + ("on" if bool(PlayerData.settings.get("offline_combat_enabled", true)) else "off"),
			"Offline combat " + ("is enabled and stops at the first defeat" if bool(PlayerData.settings.get("offline_combat_enabled", true)) else "is disabled") + ". Change this in Settings → Offline.",
			UITokens.TEXT_MUTED),
	]))
	details.add_child(UIStyle.colored_label(
		"Combat always stops on defeat, and offline combat stops permanently at the first defeat. Endless automatic deaths are impossible.",
		UITokens.TEXT_MUTED, UITokens.FONT_MICRO))

func _style_index() -> int:
	match CombatManager.attack_style:
		"ranged": return 1
		"magic": return 2
	return 0

# =========================================================================
#  Strategy bar, ability slots, trigger feed
# =========================================================================

## The decision half of the panel: which preset is running, its levers, and the ability slots the
## player owns. Every write goes through set_strategy / set_loadout and every read of the live
## loadout goes through active_loadout, because those two are silent — set_strategy keeps the old
## record when the validator refuses one, and set_loadout drops a locked ability and trims past the
## cap without a word. A dropdown or a slot showing what was ASKED for would be a lie about what
## the engine will actually roll.
func _build_strategy() -> Control:
	var box := UIStyle.section("Strategy", "Presets are validated on adoption; the slots are the ones your Defence has unlocked.")
	var names: Array[String] = []
	for rec in PlayerData.combat_strategies:
		names.append(str((rec as Dictionary).get("name", "")))
	var active: String = str(PlayerData.combat_strategy_active)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", UITokens.SP_4)
	row.add_theme_constant_override("v_separation", UITokens.SP_3)
	row.add_child(UIStyle.label("Preset", true, UITokens.FONT_SMALL))
	if names.is_empty():
		row.add_child(UIStyle.label("none stored", true, UITokens.FONT_SMALL))
	else:
		var preset_menu := Widgets.option_menu(names, func(i): _adopt_strategy(names[i]))
		preset_menu.tooltip_text = "Adopted through CombatManager.set_strategy, which refuses a record the validator rejects"
		# select(-1) on a miss, because option_menu clamps a bad index to 0: showing the FIRST
		# preset while the levers below report another one would be the card contradicting itself.
		var found: int = names.find(active)
		preset_menu.select(found)
		row.add_child(preset_menu)
		if found < 0:
			row.add_child(UIStyle.colored_label("active '%s' is not in the stored list" % active,
				UITokens.AMBER, UITokens.FONT_MICRO))
	box.add_child(row)

	# The GLOBAL active preset, not a per-area binding: nothing in the UI binds areas, so the card
	# reports the one record every fight starts from and nothing more.
	var current: Dictionary = CombatManager.strategy_for("")
	var bias: String = str(current.get("special_bias", "normal"))
	var prayer: String = str(current.get("protection_prayer_auto", ""))
	box.add_child(Widgets.chip_row([
		Widgets.stat_chip("skills", "attack", "special: " + bias,
			"Special attack bias: eager doubles the special's trigger chance, hold sets it to zero, normal leaves it alone",
			UITokens.GOLD_BRIGHT if bias == "eager" else (UITokens.AMBER if bias == "hold" else UITokens.TEXT_MUTED)),
		Widgets.stat_chip("skills", "hitpoints", "eat at " + UIStyle.fmt_percent(float(current.get("food_threshold", 0.0))),
			"Auto-eat threshold set by this preset (0% defers to your auto-eat tier)"),
		Widgets.stat_chip("navigation", Screens.PRAYERS, "off" if prayer == "" else str(DataLoader.prayers.get(prayer, {}).get("name", prayer)),
			"Protection prayer this preset switches on"),
	]))

	var cap: int = CombatManager.ability_slot_cap()
	var effective: Array[String] = _effective_loadout()
	var unlocked: Array[String] = _unlocked_ability_ids()
	var slots := HFlowContainer.new()
	slots.add_theme_constant_override("h_separation", UITokens.SP_4)
	slots.add_theme_constant_override("v_separation", UITokens.SP_3)
	slots.add_child(UIStyle.label("Abilities", true, UITokens.FONT_SMALL))
	if unlocked.is_empty():
		slots.add_child(UIStyle.label("none unlocked yet", true, UITokens.FONT_SMALL))
	for slot in range(cap):
		var options: Array[String] = ["— empty —"]
		for ability_id in unlocked:
			options.append(str(DataLoader.get_ability(ability_id).get("name", ability_id)))
		var slotted: String = effective[slot] if slot < effective.size() else ""
		# The index, not the name, is what option_menu takes; -1 (a stale id) falls back to empty.
		var index: int = 1 + unlocked.find(slotted) if slotted != "" else 0
		var slot_menu := Widgets.option_menu(options, _on_slot_picked.bind(slot, unlocked), maxi(0, index))
		slot_menu.tooltip_text = str(DataLoader.get_ability(slotted).get("description", "One slot. Empty slots do nothing."))
		slots.add_child(slot_menu)
	box.add_child(slots)
	var cap_note: String = "%d of %d slots — the cap" % [effective.size(), cap]
	if cap < CombatManager.ABILITY_SLOT_MAX:
		cap_note = "%d of %d slots — one more at Defence %d" % [effective.size(), cap, 25 * cap]
	box.add_child(Widgets.key_value("Active abilities",
		"none — nothing can fire" if effective.is_empty() else ", ".join(_ability_names(effective)),
		UITokens.TEAL, cap_note))
	# The preset's nominal list is only worth showing when the two disagree, which is exactly the
	# case the engine decides silently: locked abilities and anything past the cap are dropped.
	var dropped: Array[String] = _dropped_ids(current.get("ability_loadout", []) as Array, cap)
	for note in dropped:
		box.add_child(UIStyle.colored_label("Preset asks for %s — not slotted." % note, UITokens.AMBER, UITokens.FONT_MICRO))
	return box

## Adopt a stored preset, by its full record rather than its name: set_strategy is the only path
## that runs the content validator. It returns nothing, so the accepted name is read back rather
## than assumed — a refusal leaves the previous preset running, and a dropdown left showing the
## refused value would report a decision the game did not make.
func _adopt_strategy(strategy_name: String) -> void:
	var record: Dictionary = {}
	for rec in PlayerData.combat_strategies:
		if str((rec as Dictionary).get("name", "")) == strategy_name:
			record = (rec as Dictionary).duplicate(true)
			break
	if record.is_empty():
		EventBus.notify("No strategy preset named '%s'." % strategy_name, "warn")
		refresh()
		return
	CombatManager.set_strategy(record)
	if str(PlayerData.combat_strategy_active) != strategy_name:
		EventBus.notify("Strategy '%s' was refused — still on '%s'." % [strategy_name, str(PlayerData.combat_strategy_active)], "warn")
		refresh()

## `slot` and `unlocked` are bound rather than captured, so each menu reports its own slot.
func _on_slot_picked(index: int, slot: int, unlocked: Array) -> void:
	_set_slot(slot, "" if index <= 0 else str(unlocked[index - 1]))

## Fill or clear one slot, then report what survived. The trimmed list is read back rather than
## shown as asked, because set_loadout is silent and a slot the player just filled that comes back
## empty with no explanation is indistinguishable from a broken picker.
func _set_slot(slot: int, ability_id: String) -> void:
	var requested: Array = _loadout_with(slot, ability_id)
	CombatManager.set_loadout(requested)
	var dropped: Array[String] = _dropped_ids(requested, CombatManager.ability_slot_cap())
	if not dropped.is_empty():
		EventBus.notify("Not slotted: %s." % ", ".join(dropped), "warn")
	refresh()

## The loadout the player is asking for: the effective one with `slot` replaced. Blanks and repeats
## are squeezed out here because a repeat would otherwise occupy the slot the player just filled.
func _loadout_with(slot: int, ability_id: String) -> Array:
	var current: Array = _effective_loadout()
	while current.size() <= slot:
		current.append("")
	current[slot] = ability_id
	var packed: Array = []
	for entry in current:
		if str(entry) != "" and not packed.has(str(entry)):
			packed.append(str(entry))
	return packed

## A copy of the live loadout. active_loadout belongs to CombatManager and is handed out by
## reference, so it is only ever read, and into a fresh list.
func _effective_loadout() -> Array[String]:
	var out: Array[String] = []
	for entry in CombatManager.active_loadout:
		out.append(str(entry))
	return out

## Which of the requested ids the engine did not take, and why. This walks set_loadout's own rules
## in its own order, keeping a SURVIVOR count rather than reading the input position: the cap is
## tested against what has been kept so far, so an entry refused for its lock consumes no slot and
## cannot push a later, slot-eligible entry over the cap here. Reading the index instead tells the
## player to grind Defence for a slot the engine never refused on cap grounds.
func _dropped_ids(requested: Array, cap: int) -> Array[String]:
	var out: Array[String] = []
	var kept: Array[String] = []
	for entry in requested:
		var id: String = str(entry)
		var ab: Dictionary = DataLoader.get_ability(id)
		var label: String = str(ab.get("name", id))
		if kept.size() >= cap:
			# set_loadout breaks here, so everything past this point goes unslotted on cap grounds
			# whatever its own req_levels say.
			out.append("%s (past your %d ability slots)" % [label, cap])
		elif kept.has(id):
			# A repeat takes no slot and is no refusal worth a line.
			continue
		elif ab.is_empty():
			# Dropped by the engine, and unselectable here too, so there is nothing to explain.
			continue
		elif not CombatManager._ability_unlocked(ab):
			out.append("%s (not unlocked yet)" % label)
		else:
			kept.append(id)
	return out

## Abilities the player owns, in id order. The unlock test is CombatManager's own, so this list
## and the engine's admission rule cannot drift apart — a re-implemented req_levels check here would
## be a second rule to keep in step.
func _unlocked_ability_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in DataLoader.abilities.keys():
		var id: String = str(entry)
		var ab: Dictionary = DataLoader.get_ability(id)
		if not ab.is_empty() and CombatManager._ability_unlocked(ab):
			ids.append(id)
	ids.sort()
	return ids

func _ability_names(ids: Array) -> Array[String]:
	var out: Array[String] = []
	for entry in ids:
		out.append(str(DataLoader.get_ability(str(entry)).get("name", str(entry))))
	return out

func _on_ability_triggered(ability_id: String) -> void:
	var name: String = str(DataLoader.get_ability(ability_id).get("name", ability_id))
	_triggers["push"].call("%s fires." % name)
	if _battle != null:
		_battle.cue(name)

func _on_special_attack(sa_id: String) -> void:
	var name: String = str(DataLoader.get_special_attack(sa_id).get("name", sa_id))
	if _battle != null:
		name = _battle.special(name, sa_id)
	_triggers["push"].call("Special: %s." % name)

## The trigger feed, kept beside the fight log. The label is lifted out with the log BEFORE the
## clear below frees the box's children, so the feed survives the readout's wholesale rebuild
## instead of being re-created empty on every refresh.
func _add_triggers(box: VBoxContainer) -> void:
	box.add_child(UIStyle.label("Abilities and specials", true, UITokens.FONT_MICRO))
	box.add_child(_triggers["root"])

func _refresh_fight() -> void:
	if _battle != null:
		_battle.refresh()
		_update_battle_controls()
	# The log is cached across rebuilds, so lift it out before the clear frees the box's children.
	Widgets.detach(_log["root"])
	Widgets.detach(_triggers["root"])
	_clear(_fight_box)
	_enemy_bar = null
	_enemy_text = null
	_player_bar = null
	_player_text = null
	_meter_box = null
	_meter_labels = {}
	_fight_box.add_child(UIStyle.section("Current expedition" if expeditions_only else "Current fight"))
	var fighting: bool = CombatManager.state != CombatManager.State.IDLE
	if not fighting:
		_fight_box.add_child(UIStyle.label("No fight in progress. Choose an encounter below and check your preparation.",
			true, UITokens.FONT_SMALL))
		# Session meters outlive the fight: "what did that run earn" is the question asked
		# immediately after retreating, and an empty panel would answer nothing.
		_add_defeat_recap()
		_build_meters()
		_fight_box.add_child(_log["root"])
		_add_triggers(_fight_box)
		return
	var siege: Dictionary = DataLoader.get_dungeon(str(CombatManager.context.get("id", "")))
	if bool(siege.get("stronghold", false)):
		var stage_index: int = clampi(int(CombatManager.context.get("index", 0)), 0, siege.stages.size()-1)
		_fight_box.add_child(UIStyle.title("Stronghold · Stage %d/%d · %s" % [stage_index+1, siege.stages.size(), siege.stages[stage_index].name], UITokens.FONT_BODY))
	var cmp: Dictionary = CombatManager.target_comparison()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITokens.SP_5)
	var sprite := TextureRect.new()
	sprite.texture = AssetRegistry.monster_sprite(CombatManager.current_monster_id)
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.custom_minimum_size = Vector2(UITokens.ICON_XL, UITokens.ICON_XL)
	head.add_child(sprite)
	var col := UIStyle.vbox(UITokens.SP_2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not cmp.is_empty():
		col.add_child(UIStyle.title("%s — level %s" % [str(cmp["monster_name"]), UIStyle.fmt_exact(float(cmp["monster_level"]))], UITokens.FONT_SUBHEAD))
		_enemy_bar = Widgets.meter(float(CombatManager.monster_hp),
			maxf(1.0, float(CombatManager.monster_max_hp)), "enemy_hp",
			"%s / %s" % [UIStyle.fmt(CombatManager.monster_hp), UIStyle.fmt(CombatManager.monster_max_hp)])
		_enemy_bar.tooltip_text = "Enemy health"
		_enemy_text = (_enemy_bar.get_child(0) as Label) if _enemy_bar.get_child_count() > 0 else null
		col.add_child(_enemy_bar)
		var dtype: String = str(cmp["monster_damage_type"])
		col.add_child(Widgets.chip_row([
			Widgets.stat_chip("skills", {"melee": "attack", "ranged": "ranged", "magic": "magic"}.get(dtype, "attack"), dtype.capitalize(), "It deals %s damage" % dtype),
			Widgets.stat_chip("skills", "strength", str(int(cmp["monster_max_hit"])), "Its max hit", UITokens.RED),
			Widgets.stat_chip("skills", "defence", UIStyle.fmt_percent(float(cmp["monster_damage_reduction"]) / 100.0), "Its damage reduction"),
			Widgets.stat_chip("skills", "attack", UIStyle.fmt_percent(float(cmp["your_hit_chance_percent"]) / 100.0),
				"Your hit chance against it (from the live combat model)", UITokens.TEAL),
			Widgets.stat_chip("status", "danger", UIStyle.fmt_percent(float(cmp["their_hit_chance_percent"]) / 100.0),
				"Its hit chance against you", UITokens.AMBER),
		]))
		# The effective record, so a passive a phase adds shows up once that phase has fired.
		var live: Dictionary = CombatManager.current_monster()
		var passives: Array = live.get("passives", [])
		if not passives.is_empty():
			var passive_row := UIStyle.hbox(UITokens.SP_3)
			for passive_id in passives:
				var pid := str(passive_id)
				passive_row.add_child(Widgets.badge(pid.capitalize(), _passive_color(pid), _passive_tip(pid)))
			col.add_child(passive_row)
		for line in _mechanic_lines(live):
			col.add_child(line)
	head.add_child(col)
	_fight_box.add_child(head)
	var maxhp: float = CombatManager._compute_max_hp()
	_player_bar = Widgets.meter(CombatManager.player_hp, maxhp, "hp",
		"Your HP %s / %s" % [UIStyle.fmt(CombatManager.player_hp), UIStyle.fmt(maxhp)], 16)
	_player_text = (_player_bar.get_child(0) as Label) if _player_bar.get_child_count() > 0 else null
	_fight_box.add_child(_player_bar)
	# Nearly dead: a looping call for attention. Motion drops it under reduced motion, and the bar is
	# rebuilt (and so re-evaluated) on every refresh, so healing above the line stops it.
	if maxhp > 0.0 and CombatManager.player_hp / maxhp < 0.25:
		Motion.pulse(_player_bar)
	if not CombatManager.player_effects.is_empty():
		var effects: Array[String] = []
		for e in CombatManager.player_effects:
			effects.append("%s (%.1fs)" % [str(e.id).replace("_", " "), float(e.duration)])
		_fight_box.add_child(Widgets.stat_chip("status", "warning", ", ".join(effects), "Active effects on you", UITokens.PURPLE))
	if not CombatManager.monster_effects.is_empty():
		var meffects: Array[String] = []
		for e in CombatManager.monster_effects:
			meffects.append("%s (%.1fs)" % [str(e.id).replace("_", " "), float(e.duration)])
		_fight_box.add_child(Widgets.stat_chip("status", "ok", ", ".join(meffects), "Active effects on the enemy", UITokens.PURPLE))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", UITokens.SP_3)
	var retreat := UIStyle.danger_button("Retreat now", "End the fight immediately. Nothing is lost.")
	retreat.pressed.connect(func():
		CombatManager.stop_combat("retreat")
		refresh())
	buttons.add_child(retreat)
	var kill_switch := UIStyle.mini_button("Stop after this enemy", "Retreat once the current enemy is defeated or the fight ends")
	kill_switch.pressed.connect(func():
		CombatManager.combat_enabled = false
		EventBus.notify("Combat auto-repeat paused. Press 'Resume combat' to continue.", "info"))
	buttons.add_child(kill_switch)
	if not CombatManager.combat_enabled:
		var resume := UIStyle.mini_button("Resume combat")
		resume.pressed.connect(func(): CombatManager.combat_enabled = true)
		buttons.add_child(resume)
	_fight_box.add_child(buttons)
	_build_meters()
	_fight_box.add_child(_log["root"])
	_add_triggers(_fight_box)

## A rolling DPS window and session tallies. The combat log above already narrates each
## exchange; these answer the question the log cannot — is the fight going faster than the
## last one, and what has the session actually earned.
func _add_defeat_recap() -> void:
	var recap: Dictionary = CombatManager.last_defeat
	if recap.is_empty():
		return
	var expedition: bool = str(recap.get("type", "")) == "dungeon" and CombatManager.is_expedition(str(recap.get("encounter", "")))
	if expedition != expeditions_only:
		return
	var monster: Dictionary = DataLoader.get_monster(str(recap.get("monster", "")))
	var foe: String = str(monster.get("name", recap.get("killer", "the enemy")))
	var hp_percent: int = roundi(100.0 * float(recap.get("monster_hp", 0)) / maxf(1.0, float(recap.get("monster_max_hp", 1))))
	var food: int = int(recap.get("food", 0))
	var phase: Variant = recap.get("phase", {})
	var details: String = "%s had %d%% HP left. You had %d usable food." % [foe, hp_percent, food]
	if phase is Dictionary and str(phase.get("name", "")) != "":
		details += " You entered %s with %d food." % [str(phase.name), int(phase.get("food", 0))]
	var section := UIStyle.section("Last defeat")
	section.add_child(_wrapped(details, UITokens.TEXT_MUTED))
	var route: Dictionary = {"screen": Screens.EQUIPMENT}
	var action: String = "Review your equipment"
	if food == 0:
		route = {"screen": Screens.SKILLS, "skill_id": "cooking"}
		action = "Cook more food"
	elif not bool(recap.get("auto_eat", false)):
		route = {"screen": Screens.STORE}
		action = "Find Auto Eat upgrades"
	var button := UIStyle.button(action)
	button.pressed.connect(func(): navigated.emit(route))
	section.add_child(button)
	_fight_box.add_child(section)

func _build_meters() -> void:
	_meter_labels = {}
	_meter_box = UIStyle.vbox(UITokens.SP_2)
	_meter_box.add_child(UIStyle.label("Meters", true, UITokens.FONT_MICRO))
	var rows: Array = [
		["dps", "DPS (60s window)"],
		["fight_dps", "DPS (this fight)"],
		["fight_time", "Fight time"],
		["damage_dealt", "Damage dealt"],
		["normal", "    Regular hits"],
		["special", "    Specials"],
		["status", "    Status effects"],
		["healing", "HP restored"],
		["food_healing", "    From food"],
		["sunrise", "Sunrise"],
		["eclipse", "Eclipse"],
		["damage_taken", "Damage taken"],
		["gp_earned", "Gold from combat"],
		["kills", "Kills this session"],
		["deaths", "Deaths this session"],
	]
	var r: Dictionary = CombatManager.session_readout()
	for row in rows:
		var key: String = str(row[0])
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", UITokens.SP_3)
		var name_label := UIStyle.label(str(row[1]), true, UITokens.FONT_SMALL)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var value_label := UIStyle.label("—", false, UITokens.FONT_SMALL)
		line.add_child(value_label)
		_meter_labels[key] = value_label
		if key in ["sunrise", "eclipse"]:
			line.tooltip_text = "Included in totals. Sunrise shows effective bonus healing. Eclipse shows multiplier damage and additional special triggers."
		_meter_box.add_child(line)
	_fight_box.add_child(_meter_box)
	_refresh_meters()

func _show_dungeons(value: bool) -> void:
	_dungeons_only = value
	_selected_area = ""
	_rebuild_places()
	_rebuild_prep()

func _show_strongholds(value: bool) -> void:
	_strongholds_only = value
	_raids_only = false
	_selected_area = ""
	_rebuild_places()
	_rebuild_prep()

func _show_raids() -> void:
	_strongholds_only = false
	_raids_only = true
	_selected_area = ""
	_rebuild_places()
	_rebuild_prep()

func _rebuild_places() -> void:
	_clear(_places_box)
	if not expeditions_only:
		var tabs := UIStyle.hbox(UITokens.SP_3)
		var regions := UIStyle.mini_button("Regions")
		var dungeons := UIStyle.mini_button("Dungeons")
		regions.disabled = not _dungeons_only
		dungeons.disabled = _dungeons_only
		regions.pressed.connect(_show_dungeons.bind(false))
		dungeons.pressed.connect(_show_dungeons.bind(true))
		tabs.add_child(regions)
		tabs.add_child(dungeons)
		_places_box.add_child(tabs)
	_places_box.add_child(UIStyle.section(("Raids" if _raids_only else ("Strongholds" if _strongholds_only else "High-tier expeditions")) if expeditions_only else ("Dungeons" if _dungeons_only else "Regions")))
	if expeditions_only:
		var unlock_reason: String = CombatManager.expedition_unlock_reason()
		if unlock_reason != "":
			_places_box.add_child(UIStyle.colored_label("Locked — %s. Complete the Expedition Charter task to enter." % unlock_reason,
				UITokens.AMBER, UITokens.FONT_SMALL))
	_place_list = ItemList.new()
	_place_list.custom_minimum_size = Vector2(0, 220)
	_place_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_place_list.max_columns = 1
	_place_list.fixed_icon_size = Vector2i(36, 36)
	_places.clear()
	if not expeditions_only and not _dungeons_only:
		for area_id in DataLoader.areas.keys():
			var area: Dictionary = DataLoader.areas[area_id]
			if str(area.get("type", "area")) == "slayer_area":
				continue
			_places.append({"type": "area", "id": area_id,
				"level": int((area.get("level_range", [0]) as Array)[0])})
	for dungeon_id in DataLoader.dungeons.keys():
		if not expeditions_only and not _dungeons_only:
			continue
		if CombatManager.is_expedition(str(dungeon_id)) != expeditions_only:
			continue
		var dungeon: Dictionary = DataLoader.dungeons[dungeon_id]
		if expeditions_only and bool(dungeon.get("raid", false)) != _raids_only:
			continue
		if expeditions_only and bool(dungeon.get("stronghold", false)) != _strongholds_only:
			continue
		_places.append({"type": "dungeon", "id": dungeon_id,
			"level": int((dungeon.get("level_range", [0]) as Array)[0])})
	if expeditions_only and _raids_only:
		_places.sort_custom(func(a, b): return DataLoader.get_dungeon(str(a.id)).get("monsters", []).size() < DataLoader.get_dungeon(str(b.id)).get("monsters", []).size())
	else:
		_places.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))
	for place in _places:
		var id: String = str(place["id"])
		if str(place["type"]) == "area":
			_place_list.add_item("Region · %s" % str(DataLoader.areas[id].get("name", id)),
				AssetRegistry.icon("areas", id))
		else:
			_place_list.add_item((("Raid · " if _raids_only else ("Stronghold · " if _strongholds_only else "Expedition · ")) if expeditions_only else "Dungeon · ")
				+ str(DataLoader.dungeons[id].get("name", id)), AssetRegistry.icon("dungeons", id))
	if _selected_area == "" and not _places.is_empty():
		var suggested: String = FEATURED_ENCOUNTERS[_expedition_mode()] if expeditions_only else ""
		_selected_area = suggested if _places.any(func(place): return place.id == suggested) else str(_places[0]["id"])
	var initial: int = 0
	for i in range(_places.size()):
		if str(_places[i]["id"]) == _selected_area:
			initial = i
	_place_list.select(initial)
	_place_list.item_selected.connect(func(i):
		_selected_area = str(_places[i]["id"])
		_rebuild_places()
		_rebuild_prep()
		_encounter_button.button_pressed = false
		_encounter_button.grab_focus())
	_places_box.add_child(_place_list)
	_place_list.call_deferred("ensure_current_is_visible")
	_fight_button.disabled = _selected_area == ""
	_fight_button.text = "Start fight"
	_fight_button.tooltip_text = ""
	if expeditions_only:
		var details: Dictionary = DataLoader.get_dungeon(_selected_area)
		var terms: PackedStringArray = []
		for item in details.get("entry_items", {}):
			terms.append("%d × %s" % [details.entry_items[item], DataLoader.get_item(item).get("name", item)])
		_entry_terms.text = "Entry cost · " + ", ".join(terms) if not terms.is_empty() else ""
		if bool(details.get("equipment_locked", false)):
			_entry_terms.text += ("\n" if _entry_terms.text != "" else "") + "Equipment locks when the run begins"
	_battle.select(_selected_area)
	_update_battle_controls()

	if _selected_area == "":
		return
	var is_dungeon: bool = DataLoader.dungeons.has(_selected_area)
	var place: Dictionary = DataLoader.get_dungeon(_selected_area) if is_dungeon else DataLoader.areas.get(_selected_area, {})
	var card := UIStyle.card()
	var col := UIStyle.vbox(UITokens.SP_2)
	card.add_child(col)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UITokens.SP_3)
	var icon := UIStyle.icon_texture("dungeons" if is_dungeon else "areas", _selected_area)
	icon.custom_minimum_size = Vector2(64, 64)
	header.add_child(icon)
	header.add_child(UIStyle.title(str(place.get("name", _selected_area)), UITokens.FONT_SUBHEAD))
	col.add_child(header)
	if str(place.get("flavour", "")) != "":
		var f := UIStyle.label(str(place["flavour"]), true, UITokens.FONT_SMALL)
		f.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(f)
	if bool(place.get("stronghold", false)):
		col.add_child(UIStyle.section("Siege stages"))
		for i in range(place.stages.size()):
			var stage: Dictionary = place.stages[i]
			var row := UIStyle.hbox(UITokens.SP_3)
			var portrait := TextureRect.new()
			portrait.texture = AssetRegistry.monster_sprite(str(stage.monster))
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.custom_minimum_size = Vector2(48,48)
			row.add_child(portrait)
			var text := UIStyle.vbox(UITokens.SP_1)
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var stage_title := UIStyle.title("%d · %s" % [i+1, str(stage.get("name", "Stage"))], UITokens.FONT_BODY)
			stage_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text.add_child(stage_title)
			text.add_child(UIStyle.label(str(DataLoader.get_monster(str(stage.monster)).name), false, UITokens.FONT_SMALL))
			var note := UIStyle.label(str(stage.briefing), true, UITokens.FONT_SMALL)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text.add_child(note)
			row.add_child(text)
			col.add_child(row)
	var levels: Array = place.get("level_range", [])
	if levels.size() == 2:
		col.add_child(Widgets.key_value("Enemy levels", "%s – %s" % [UIStyle.fmt_exact(float(levels[0])), UIStyle.fmt_exact(float(levels[1]))]))
		if int(levels[1]) > 120:
			col.add_child(UIStyle.label("Enemy levels use their own scale; player combat skills still cap at 120.", true, UITokens.FONT_MICRO))
	var identity: Dictionary = {}
	for monster_id in place.get("monsters", []):
		for drop in DataLoader.get_monster(str(monster_id)).get("loot_table", []):
			var id: String = str(drop.get("item_id", ""))
			if id != "": identity[id] = 1
	if not identity.is_empty():
		col.add_child(UIStyle.label("Encounter rewards", true, UITokens.FONT_MICRO))
		col.add_child(Widgets.item_rewards(identity))
	if is_dungeon:
		var cleared: bool = PlayerData.completion_log.get("dungeons", {}).has(_selected_area)
		col.add_child(Widgets.requirement_row("First clear recorded", 1.0 if cleared else 0.0, 1.0, cleared))
		if bool(place.get("raid", false)):
			_add_raid_mastery(col, _selected_area)
		elif PlayerData.dungeon_mastery_eligible(_selected_area):
			_add_dungeon_mastery(col, _selected_area)
	if not is_dungeon:
		var defeated: int = 0
		for id in place.get("monsters", []):
			if PlayerData.completion_log.get("monsters", {}).has(str(id)): defeated += 1
		col.add_child(Widgets.requirement_row("First defeat checklist", defeated, place.get("monsters", []).size(), defeated == place.get("monsters", []).size()))
	col.add_child(Widgets.key_value("Enemies in this zone", str((place.get("monsters", []) as Array).size())))
	if not is_dungeon and typeof(place.get("hazard", {})) == TYPE_DICTIONARY and not (place.get("hazard", {}) as Dictionary).is_empty():
		col.add_child(UIStyle.colored_label("Hazard — %s" % str((place["hazard"] as Dictionary).get("label", "hostile ground")),
			UITokens.AMBER, UITokens.FONT_SMALL))
	if is_dungeon:
		var reqs: Variant = place.get("requires", {})
		var prev: String = str(place.get("requires_dungeon", ""))
		var locked: bool = false
		if (typeof(reqs) == TYPE_DICTIONARY and not (reqs as Dictionary).is_empty()) or prev != "":
			col.add_child(UIStyle.section("Unlock requirements"))
			for skill_id in (reqs as Dictionary).keys():
				var level: int = PlayerData.get_level(str(skill_id))
				var needed: int = int(reqs[skill_id])
				if level < needed:
					locked = true
				col.add_child(Widgets.requirement_row(
					"%s %d" % [str(DataLoader.get_skill(str(skill_id)).get("name", skill_id)), needed],
					float(level), float(needed), level >= needed))
			if prev != "":
				var cleared: bool = (PlayerData.completion_log.get("dungeons", {}) as Dictionary).has(prev)
				if not cleared:
					locked = true
				col.add_child(Widgets.requirement_row(
					"Clear %s" % str(DataLoader.get_dungeon(prev).get("name", prev)),
					1.0 if cleared else 0.0, 1.0, cleared, "Open Expeditions to attempt it"))
		if bool(place.get("equipment_locked", false)):
			col.add_child(UIStyle.colored_label("Equipment cannot be changed during this run.",
				UITokens.AMBER, UITokens.FONT_SMALL))
		if locked:
			col.add_child(UIStyle.colored_label("Locked — %s" % CombatManager.dungeon_lock_reason(_selected_area),
				UITokens.AMBER, UITokens.FONT_SMALL))
		for bid in place.get("requires_building", {}):
			col.add_child(Widgets.requirement_row(str(DataLoader.township_buildings.get(bid, {}).get("name", bid)), TownshipManager.level_of(str(bid)), int(place.requires_building[bid]), TownshipManager.level_of(str(bid)) >= int(place.requires_building[bid])))
		if not place.get("entry_items", {}).is_empty():
			col.add_child(UIStyle.label("Entry provisions (spent each attempt)", true, UITokens.FONT_SMALL))
			for item_id in place.entry_items:
				col.add_child(Widgets.requirement_row(str(DataLoader.get_item(str(item_id)).get("name", item_id)), BankManager.get_count(str(item_id)), int(place.entry_items[item_id]), BankManager.has_item(str(item_id), int(place.entry_items[item_id]))))
		if place.has("requires_quest"):
			var task := UIStyle.mini_button("Open regional threat tasks")
			task.pressed.connect(func(): navigated.emit({"screen": Screens.QUESTS, "quest_id": str(place.requires_quest)}))
			col.add_child(task)
		if bool(place.get("endless_floors", false)):
			col.add_child(UIStyle.title("Best floor: %d" % int(PlayerData.get_stat("endless_best", _selected_area)), UITokens.FONT_BODY))
			col.add_child(UIStyle.label("+12% enemy HP / +4% damage per floor. Loot is banked each floor; every tenth floor pays six times the floor reward. Retreat whenever you want. Simulator previews floor 1.", true, UITokens.FONT_SMALL))
		var reason: String = CombatManager.dungeon_lock_reason(_selected_area)
		if reason != "" and not locked: col.add_child(UIStyle.colored_label(reason, UITokens.AMBER, UITokens.FONT_SMALL))
		var gate: String = CombatManager.expedition_unlock_reason() if expeditions_only else ""
		var blocker: String = gate if gate != "" else reason
		_fight_button.disabled = blocker != ""
		_fight_button.tooltip_text = blocker
		var start_text: String = "Start dungeon"
		if expeditions_only:
			start_text = {"Raids": "Begin raid", "Strongholds": "Begin stronghold", "Expeditions": "Begin expedition"}[_expedition_mode()]
		_fight_button.text = "Locked" if blocker != "" else start_text
		_update_entry_notice(CombatManager.state != CombatManager.State.IDLE)
		var endless: bool = bool(place.get("endless_floors", false))
		var repeat: Dictionary = place.get("floor_reward" if endless else "completion_reward", {})
		if not repeat.is_empty():
			col.add_child(UIStyle.section("Base reward per floor" if endless else "Base reward per clear", "Guaranteed in addition to enemy drops; modifiers may increase GP."))
			if repeat.has("gp"):
				col.add_child(Widgets.key_value("Gold", "%s GP" % UIStyle.fmt(float(repeat.gp)), UITokens.GOLD_BRIGHT))
			if not (repeat.get("items", {}) as Dictionary).is_empty():
				col.add_child(Widgets.item_rewards(repeat.items))
				var item_names: Array[String] = []
				for item_id in repeat.items:
					item_names.append("%s ×%d" % [DataLoader.get_item(str(item_id)).get("name", item_id), int(repeat.items[item_id])])
				var reward_names := UIStyle.label(", ".join(item_names), true, UITokens.FONT_SMALL)
				reward_names.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				col.add_child(reward_names)
		if _selected_area == Goals.FIRST_DUNGEON:
			_add_roost_preparation(col)
		_add_dungeon_salvage(col, _selected_area)
		var reward: Dictionary = place.get("rewards_first_clear", {})
		if bool(place.get("stronghold", false)) or bool(place.get("raid", false)):
			col.add_child(Widgets.item_rewards(reward.get("items", {})))
		if not reward.is_empty():
			var parts: Array[String] = []
			if reward.has("gp"):
				parts.append("%s GP" % UIStyle.fmt(float(reward["gp"])))
			for item_id in (reward.get("items", {}) as Dictionary).keys():
				parts.append("%s ×%s" % [str(DataLoader.get_item(str(item_id)).get("name", item_id)),
					UIStyle.fmt_exact(float(reward["items"][item_id]))])
			col.add_child(Widgets.key_value("First clear", " · ".join(parts), UITokens.GOLD_BRIGHT))
		col.add_child(UIStyle.colored_label("Endless descent continues automatically until retreat or defeat." if bool(place.get("endless_floors", false)) else "Dungeons run their encounter list in order and stop at the end.",
			UITokens.TEXT_MUTED, UITokens.FONT_MICRO))
	else:
		col.add_child(UIStyle.colored_label("Regions spawn endlessly from their enemy pool until you retreat.",
			UITokens.TEXT_MUTED, UITokens.FONT_MICRO))
	_places_box.add_child(card)

func _add_roost_preparation(col: VBoxContainer) -> void:
	var cleared: bool = PlayerData.get_stat("dungeons_cleared", Goals.FIRST_DUNGEON) > 0.0
	if cleared:
		var victory := UIStyle.section("Hearthfall’s roost is secure", "Your clear counts toward Stage III of Hearthfall Restoration.")
		var open := UIStyle.button("Open Hearthfall Restoration")
		open.pressed.connect(func(): navigated.emit({"screen": Screens.QUESTS, "restoration": Goals.HEARTHFALL_RESTORATION}))
		victory.add_child(open)
		col.add_child(victory)
		return
	var prep := UIStyle.section("Prepare for the Warchief")
	prep.add_child(_wrapped("%d usable food in Storage. Food, stronger gear, or prayers can help you finish the run." % CombatManager.available_food(), UITokens.TEXT_MUTED))
	var buttons := HFlowContainer.new()
	for choice in [["Get food", Goals.roost_food_route()], ["Equipment", {"screen": Screens.EQUIPMENT}], ["Prayers", {"screen": Screens.PRAYERS}]]:
		var route: Dictionary = choice[1]
		var button := UIStyle.mini_button(str(choice[0]))
		button.pressed.connect(func(): navigated.emit(route))
		buttons.add_child(button)
	var result := _wrapped("", UITokens.TEXT_MUTED)
	result.hide()
	var estimate := UIStyle.mini_button("Estimate food use")
	estimate.pressed.connect(func():
		var report: Dictionary = CombatSimulatorManager.first_dungeon_food_forecast()
		if report.is_empty():
			return
		var eating: String = "Eating at 70% health" if bool(report.manual) else "Using your Auto Eat settings"
		result.text = "≈ %.1f × %s per attempt. %d of %d attempts cleared. %s, assuming full starting health and supplies." % [
			float(report.food_per_attempt), str(report.food_name), int(report.wins), int(report.trials), eating]
		result.show())
	buttons.add_child(estimate)
	prep.add_child(buttons)
	prep.add_child(result)
	col.add_child(prep)

func _add_dungeon_salvage(col: VBoxContainer, dungeon_id: String) -> void:
	var status: Dictionary = CombatManager.salvage_status(dungeon_id)
	if status.is_empty():
		return
	var section := UIStyle.section("Hollow Throne salvage", "Choose a reward to start collecting one piece per full clear. You keep your pieces if you change your choice.")
	var picker := OptionButton.new()
	picker.add_item("Choose a reward")
	picker.set_item_disabled(0, true)
	picker.select(0)
	for value in status.rewards:
		var item_id: String = str(value)
		picker.add_item(str(DataLoader.get_item(item_id).get("name", item_id)))
		picker.set_item_metadata(picker.item_count - 1, item_id)
		if item_id == str(status.target):
			picker.select(picker.item_count - 1)
	picker.item_selected.connect(func(index: int):
		if CombatManager.select_salvage_reward(dungeon_id, str(picker.get_item_metadata(index))):
			SaveManager.save_game(true)
			call_deferred("_rebuild_places"))
	section.add_child(picker)
	var pieces: int = int(status.pieces)
	var required: int = int(status.required)
	section.add_child(Widgets.progress_bar(float(pieces), float(required), UITokens.GOLD_BRIGHT,
		"%d / %d salvage pieces" % [pieces, required], 16, "Dungeon salvage"))
	var claim := UIStyle.button("Claim selected reward")
	claim.disabled = str(status.target).is_empty() or pieces < required
	claim.pressed.connect(func():
		if CombatManager.claim_salvage_reward(dungeon_id):
			SaveManager.save_game(true)
			EventBus.notify("Salvage reward added to storage.", "success")
			call_deferred("_rebuild_places"))
	section.add_child(claim)
	col.add_child(section)

func _add_dungeon_mastery(col: VBoxContainer, dungeon_id: String) -> void:
	var clears: int = PlayerData.dungeon_mastery_clears(dungeon_id)
	col.add_child(UIStyle.section("Dungeon mastery", "Recorded past clears count. Claim each milestone once."))
	col.add_child(Widgets.key_value("Total clears", str(clears)))
	var repeat: Dictionary = PlayerData.dungeon_mastery_repeat_reward(dungeon_id)
	if not repeat.is_empty():
		var repeat_text := UIStyle.label("Every clear: %d Enchantment Catalyst · used for high-tier Attunement." % int(repeat.enchant_catalyst), true, UITokens.FONT_SMALL)
		repeat_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(repeat_text)
	for index in range(PlayerData.DUNGEON_MASTERY_THRESHOLDS.size()):
		var required: int = PlayerData.DUNGEON_MASTERY_THRESHOLDS[index]
		var reward: Dictionary = PlayerData.dungeon_mastery_reward(dungeon_id, index)
		var claimed: bool = PlayerData.dungeon_mastery_claimed(dungeon_id, index)
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", UITokens.SP_3)
		row.add_theme_constant_override("v_separation", UITokens.SP_2)
		var item_name: String = str(DataLoader.get_item(str(reward.item_id)).get("name", reward.item_id))
		row.add_child(UIStyle.label("%d / %d clears · %s ×%d" % [mini(clears, required), required, item_name, int(reward.quantity)], true, UITokens.FONT_SMALL))
		var button := UIStyle.mini_button("Claimed" if claimed else ("Claim" if clears >= required else "Locked"))
		button.disabled = claimed or clears < required
		button.pressed.connect(_claim_dungeon_mastery.bind(dungeon_id, index))
		row.add_child(button)
		col.add_child(row)

func _claim_dungeon_mastery(dungeon_id: String, index: int) -> void:
	if PlayerData.claim_dungeon_mastery(dungeon_id, index):
		EventBus.notify("Dungeon mastery reward claimed.", "success")
	_rebuild_places()

func _add_raid_mastery(col: VBoxContainer, raid_id: String) -> void:
	var clears := PlayerData.raid_clear_count(raid_id)
	var marks := PlayerData.raid_marks(raid_id)
	col.add_child(UIStyle.section("Raid mastery", "Past recorded clears count. Each clear earns 1 mark for this raid."))
	col.add_child(Widgets.key_value("Clears / marks", "%d / %d" % [clears, marks]))
	for milestone in [[1, 1], [5, 2], [10, 3], [25, 5]]:
		var count: int = int(milestone[0])
		var bonus: int = int(milestone[1])
		col.add_child(Widgets.requirement_row("%d %s: +%d %s" % [count, "clear" if count == 1 else "clears", bonus, "mark" if bonus == 1 else "marks"], min(clears, count), count, clears >= count))
	col.add_child(UIStyle.section("Raid reward exchange", "Spend this raid's marks to obtain missing final-boss rewards. Each has its own drop chance too."))
	for choice in PlayerData.raid_exchange_items(raid_id):
		var id: String = str(choice.item_id)
		var owned: bool = BankManager.get_total_owned(id) > 0 or EquipmentManager.is_equipped(id)
		var row := UIStyle.hbox(UITokens.SP_3)
		var icon := TextureRect.new()
		icon.texture = AssetRegistry.item_icon(id)
		icon.custom_minimum_size = Vector2(32, 32)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		row.add_child(icon)
		var label := UIStyle.label(str(DataLoader.get_item(id).get("name", id)), false, UITokens.FONT_SMALL)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := UIStyle.mini_button("Owned" if owned else "%d marks" % int(choice.cost))
		button.disabled = owned or marks < int(choice.cost)
		button.pressed.connect(_exchange_raid_reward.bind(raid_id, id))
		row.add_child(button)
		col.add_child(row)

func _exchange_raid_reward(raid_id: String, item_id: String) -> void:
	if PlayerData.exchange_raid_reward(raid_id, item_id):
		EventBus.notify("Exchanged raid marks for %s." % str(DataLoader.get_item(item_id).get("name", item_id)), "success")
	_rebuild_places()

func _on_fight() -> void:
	if _selected_area == "":
		return
	if expeditions_only and CombatManager.expedition_unlock_reason() != "":
		EventBus.notify("Expedition locked: %s" % CombatManager.expedition_unlock_reason(), "warn")
		return
	if CombatManager.state != CombatManager.State.IDLE:
		CombatManager.stop_combat("retreat")
		return
	var is_dungeon: bool = DataLoader.dungeons.has(_selected_area)
	var place: Dictionary = DataLoader.get_dungeon(_selected_area) if is_dungeon else DataLoader.areas.get(_selected_area, {})
	GameManager.request_combat({
		"type": "dungeon" if is_dungeon else "area",
		"id": _selected_area,
		"monsters": place.get("monsters", []),
		"endless": not is_dungeon,
		"attack_style": CombatManager.attack_style,
		"melee_style": CombatManager.melee_style,
	})
	refresh()

func _food_count() -> int:
	var n: int = 0
	for item_id in BankManager.items.keys():
		if str(DataLoader.get_item(item_id).get("item_type", "")) == "food":
			n += int(BankManager.items[item_id])
	return n

## Affinity, phase-progress and phase-banner rows for the monster info column. Wrapped labels,
## so a long affinity list can never push the column wider than a 420px window.
func _mechanic_lines(live: Dictionary) -> Array[Control]:
	var lines: Array[Control] = []
	var weak: String = _style_list(live.get("weak_to", []))
	if weak != "":
		lines.append(_wrapped("Weak: %s +%d%%" % [weak, roundi((MonsterMechanics.WEAK_MULTIPLIER - 1.0) * 100.0)], UITokens.GREEN))
	var resists: String = _style_list(live.get("resists", []))
	if resists != "":
		lines.append(_wrapped("Resists: %s -%d%%" % [resists, roundi((1.0 - MonsterMechanics.RESIST_MULTIPLIER) * 100.0)], UITokens.AMBER))
	var phases: Array = DataLoader.get_monster(CombatManager.current_monster_id).get("phases", [])
	if not phases.is_empty():
		var fired: int = clampi(CombatManager.monster_phases_fired, 0, phases.size())
		if fired > 0:
			# Derived from the fight state, so it ends with the monster that earned it.
			lines.append(_wrapped("Phase: %s" % _phase_label(str((phases[fired - 1] as Dictionary).get("name", ""))), UITokens.RED))
		if fired < phases.size():
			lines.append(_wrapped("Next phase at %d%% HP" % int((phases[fired] as Dictionary).get("at_hp_percent", 0)), UITokens.TEXT_MUTED))
		else:
			lines.append(_wrapped("Final phase", UITokens.TEXT_MUTED))
	return lines

func _style_list(styles: Array) -> String:
	var names: Array[String] = []
	for s in styles:
		names.append(str(s).capitalize())
	return ", ".join(names)

func _wrapped(text: String, color: Color) -> Label:
	var l := UIStyle.label(text, false, UITokens.FONT_SMALL)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## One shared fallback so the banner and the log line never disagree on an unnamed phase.
func _phase_label(phase_name: String) -> String:
	return phase_name if phase_name != "" else "Enraged"

func _on_monster_phase(monster_id: String, phase_name: String) -> void:
	if _battle != null and DataLoader.get_monster(monster_id).get("rotating_guard", false):
		_battle.cue(phase_name)
	_log["push"].call("%s enters a new phase: %s!" % [str(DataLoader.get_monster(monster_id).get("name", monster_id)), _phase_label(phase_name)])
	_refresh_fight()

## Passive tooltips: a mechanic the player cannot see is a mechanic that feels like a bug.
func _passive_tip(passive_id: String) -> String:
	match passive_id:
		"venomous": return "A quarter of its hits poison you."
		"lifedrain": return "Heals for 30% of the damage it deals."
		"armored": return "Shrugs off up to 8% of its maximum health from every hit, but never more than half of any one hit."
		"regeneration": return "Heals 2% of its maximum health after every attack it makes."
		"thorns": return "Reflects 10% of the damage it takes back at you while it stands."
		"enrage": return "Hits 50% harder once it is at or below 25% health."
	return passive_id.capitalize()

func _passive_color(passive_id: String) -> Color:
	match passive_id:
		"regeneration": return UITokens.GREEN
		"thorns": return UITokens.AMBER
		"enrage": return UITokens.RED
		"venomous": return UITokens.GREEN
		"lifedrain": return UITokens.RED
		"armored": return UITokens.AMBER
	return UITokens.PURPLE

func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

func _rebuild_food() -> void:
	_clear(_food_box)
	_quick_food_slots.clear()
	_food_box.add_child(UIStyle.label("Food slots", true, UITokens.FONT_SMALL))
	var slots := Widgets.chip_row([])
	_food_box.add_child(slots)
	for slot in range(EquipmentManager.FOOD_SLOT_COUNT):
		var id: String = EquipmentManager.food_slots[slot]
		var item: Dictionary = DataLoader.get_item(id)
		var button := UIStyle.mini_button(str(slot + 1) if id == "" else "")
		button.icon = AssetRegistry.skill_icon("cooking") if id == "" else AssetRegistry.item_icon(id)
		button.add_theme_constant_override("icon_max_width", 19)
		button.tooltip_text = "Slot %d · %s" % [slot + 1, str(item.get("name", "Empty"))]
		if id != "":
			var index := slot
			_quick_food_slots.append({"button": button, "id": id})
			button.pressed.connect(func(): EquipmentManager.eat_food_slot(index))
			var clear := UIStyle.mini_button("×", "Clear food slot %d" % (slot + 1))
			clear.pressed.connect(func(): EquipmentManager.equip_food(index, ""))
			var pair := UIStyle.hbox(UITokens.SP_1)
			pair.add_child(button)
			pair.add_child(clear)
			slots.add_child(pair)
		else:
			button.pressed.connect(func(): navigated.emit({"screen": Screens.BANK}))
			slots.add_child(button)
	var equip := UIStyle.button("Equip food", "Choose food in Storage")
	equip.pressed.connect(func(): navigated.emit({"screen": Screens.BANK}))
	_food_box.add_child(equip)
	_update_food_controls()


func _update_food_controls() -> void:
	for slot in _quick_food_slots:
		var button: Button = slot.button
		var quantity: int = BankManager.get_count(slot.id)
		button.text = UIStyle.fmt(float(quantity))
		button.disabled = quantity <= 0 or CombatManager.player_hp >= CombatManager._compute_max_hp()
# =========================================================================
#  Combat motion
# =========================================================================

func _on_player_attacked(damage: int, is_crit: bool) -> void:
	_log["push"].call("You hit for %d%s." % [damage, " (critical)" if is_crit else ""])
	_battle.hit(true, damage, is_crit)

func _on_monster_attacked(damage: int) -> void:
	if damage <= 0:
		return
	_log["push"].call("You take %d damage." % damage)
	_battle.hit(false, damage)
