extends Node
## Run headless with a disposable APPDATA directory and --path . res://scripts/tests/progression_soak.tscn
func _ready() -> void:
	GameManager.cli_mode = true
	GameManager.is_paused = true
	SaveManager.autosave_enabled = false
	SaveManager.save_on_major_event = false
	if "--refill" in OS.get_cmdline_user_args():
		call_deferred("_refill")
		return
	call_deferred("_combat" if "--combat" in OS.get_cmdline_user_args() else "_run")

func _run() -> void:
	GameManager.start_new_game("standard")
	SaveManager.autosave_enabled = false
	SaveManager.save_on_major_event = false
	SkillManager._rng.seed = 54321
	var faults := 0
	var paired := "--paired" in OS.get_cmdline_user_args()
	print("SOAK,hour,skill,action,level,xp_gain,seconds,input_used,output_gained")
	for hour in range(360):
		var skill: String = ["fishing","cooking","woodcutting","firemaking","mining"][hour % 5]
		var usable := {}
		if paired and skill in ["fishing", "woodcutting"]:
			var artisan := "cooking" if skill == "fishing" else "firemaking"
			for recipe in DataLoader.get_skill_actions(artisan):
				if PlayerData.get_level(artisan) >= recipe.level_required:
					for id in recipe.get("input_items", {}):
						usable[id] = true
		var best := {}
		var rate := 0.0
		for a in DataLoader.get_skill_actions(skill):
			if not SkillManager.check_action(skill, a.id).ok:
				continue
			if not usable.is_empty() and not a.get("output_items", {}).keys().any(func(key): return usable.has(key)):
				continue
			var score := float(a.base_xp) / float(a.base_interval)
			for id in a.get("input_items", {}):
				score *= minf(1.0, BankManager.count_with_variants(id) * float(a.base_interval) / (3600 * a.input_items[id]))
			if score > rate:
				best = a
				rate = score
		if best.is_empty() or not SkillManager.start_action(skill, best.id):
			print("BLOCKED ", hour, " ", skill)
			continue
		var before := PlayerData.get_xp(skill)
		var inputs := _count(best.get("input_items", {}))
		var outputs := _count(best.get("output_items", {}))
		var summary := OfflineProgression.simulate_synchronously(3600)
		var used := inputs - _count(best.get("input_items", {}))
		var gain := _count(best.get("output_items", {})) - outputs
		var xp := PlayerData.get_xp(skill) - before
		print("SOAK,%d,%s,%s,%d,%d,%.2f,%d,%d" % [hour+1,skill,best.id,PlayerData.get_level(skill),xp,summary.processed_seconds,used,gain])
		if xp < 0 or used < 0 or used > inputs or summary.processed_seconds > 3600.01 or (inputs > 0 and used == 0 and gain > 0):
			print("ANOMALY ", hour)
			faults += 1
		SkillManager.stop_action()
	print("SOAK END faults=",faults)
	get_tree().quit(int(faults > 0))

func _count(items: Dictionary) -> int:
	var n := 0
	for id in items:
		n += BankManager.count_with_variants(id)
	return n

## Exercise real attack rolls against a repeatable target without waiting for respawns.
func _combat() -> void:
	GameManager.start_new_game("standard")
	PlayerData.settings["sfx_volume"] = 0
	for skill in DataLoader.get_skill_ids():
		PlayerData.set_level(skill, 120)
	BankManager.add_item_guaranteed("herald_arrow", 5000)
	BankManager.add_item_guaranteed("umbral_rune", 5000)
	CombatManager._rng.seed = 872001
	var faults := 0
	SimulationMode.begin()
	for tier in ["legendary", "relic", "mythic"]:
		for style in ["melee", "ranged", "magic"]:
			var weapon_skill: String = "attack" if style == "melee" else style
			for id in DataLoader.items:
				var item := DataLoader.get_item(id)
				if not item.has("gear_set") or item.rarity != tier:
					continue
				if item.equipment_slot == 8 and not item.level_requirements.has(weapon_skill):
					continue
				if EquipmentManager.is_equipped(id):
					continue
				BankManager.add_item_guaranteed(id, 1)
				if not EquipmentManager.equip(id):
					faults += 1
			var boss: String = DataLoader.get_dungeon("sunfall_crater").monsters[0]
			if not CombatManager.start_combat({"type":"area", "id":"farmlands", "monsters":[boss], "attack_style":style}):
				faults += 1
				continue
			var prior := CombatManager.session_readout()
			for n in range(300):
				CombatManager.player_hp = CombatManager.player_max_hp * 0.5
				CombatManager.monster_hp = CombatManager.monster_max_hp
				CombatManager._player_attack()
			var stats := CombatManager.session_readout()
			var surge: float = stats.sunrise - prior.sunrise if tier == "legendary" else stats.eclipse - prior.eclipse
			var triggers: int = stats.sunrise_hits - prior.sunrise_hits if tier == "legendary" else stats.eclipse_extra - prior.eclipse_extra
			print("METER ",tier," ",style," special damage=",stats.special-prior.special," bonus=",surge," triggers=",triggers)
			if surge <= 0 or triggers <= 0 or stats.special <= prior.special or stats.normal + stats.special + stats.status != stats.damage_dealt:
				faults += 1
			CombatManager.stop_combat()
	SimulationMode.end()
	print("METER END faults=",faults)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(int(faults > 0))

## --refill exercises continuous steps through real save round trips and offline catch-up.
func _refill() -> void:
	GameManager.start_new_game("standard")
	PlayerData.settings["sfx_volume"] = 0
	SkillManager._rng.seed = 54321
	var queue := ActionQueueManager
	var faults := 0
	print("REFILL,skill,hour,seconds,batches,completions,restored_activity")
	for row in [["cooking", "cook_shrimp", "shrimp"], ["firemaking", "burn_normal_log", "normal_log"], ["smithing", "smelt_bronze_bar", "bronze_bar"]]:
		queue.clear()
		queue.add_skill_step(row[0], row[1], row[2], 0, true)
		queue.start()
		for hour in range(8):
			var before := int(queue.current_step().get("completed", 0))
			var report := OfflineProgression.simulate_synchronously(3600.0)
			var count := int(queue.current_step().get("completed", 0))
			var activity := SkillManager.active_action_id
			SaveManager._apply(JSON.parse_string(JSON.stringify(SaveManager.build_save_data())))
			print("REFILL,%s,%d,%.2f,%d,%d,%s" % [row[0], hour + 1, report.processed_seconds, report.get("refills", 0), count - before, SkillManager.active_action_id])
			if not queue.enabled or not SkillManager.running or activity != SkillManager.active_action_id or count <= before or queue.current_step().get("completed") != count or report.processed_seconds < 3599.99:
				faults += 1
				print("REFILL failure ", queue.last_error, " ", report.stopped_reason)
				break
	queue.clear()
	print("REFILL END faults=", faults)
	get_tree().quit(int(faults > 0))
