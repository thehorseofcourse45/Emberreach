extends VBoxContainer
## CollectionPanel — the collection log: what you have discovered, and what remains.
##
## Undiscovered enemies and expeditions are counted together until discovered; items retain
## silhouettes, with the separate Missing items tab available for named searches.

signal navigated(route: Dictionary)
signal context_changed(ctx: Dictionary)

const EquipmentView = preload("res://scripts/ui/panels/EquipmentPanel.gd")

var _tabs_box: HFlowContainer
var _list: VBoxContainer
var _summary: VBoxContainer
var _tab: String = "items"
var _search: LineEdit
var _built: bool = false

func _ready() -> void:
	add_theme_constant_override("separation", UITokens.SP_5)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_built = true
	add_child(UIStyle.title("Collection log", UITokens.FONT_DISPLAY))
	_search = Widgets.search_bar("Filter…", func(_t): _rebuild_list(0), 260)
	add_child(_search)
	_tabs_box = HFlowContainer.new()
	add_child(_tabs_box)
	for entry in [["pursuits", "Pursuits"], ["sets", "Set journal"], ["items", "Items"], ["missing", "Missing items"], ["monsters", "Enemies"], ["dungeons", "Expeditions"], ["pets", "Companions"], ["history", "Unlock history"]]:
		var b := UIStyle.mini_button(str(entry[1]))
		var key: String = str(entry[0])
		b.pressed.connect(func():
			_tab = key
			_rebuild())
		_tabs_box.add_child(b)
	_summary = UIStyle.vbox(UITokens.SP_2)
	add_child(_summary)
	_list = UIStyle.vbox(UITokens.SP_2)
	add_child(_list)
	EventBus.item_discovered.connect(func(_i): _rebuild())
	EventBus.item_equipped.connect(func(_slot, _id): _refresh_sets())
	EventBus.item_unequipped.connect(func(_slot, _id): _refresh_sets())
	EventBus.monster_discovered.connect(func(_i): _rebuild())
	EventBus.dungeon_discovered.connect(func(_i): _rebuild())
	EventBus.pet_unlocked.connect(func(_i): _rebuild())
	EventBus.state_refreshed.connect(_rebuild)
	EventBus.goal_changed.connect(func():
		if _tab in ["missing", "pursuits"]: _rebuild_list(0))
	_rebuild()

func detail_context() -> Dictionary:
	return {"kind": "text", "title": "Collection log",
		"body": "Recorded on first acquisition or first defeat. Undiscovered enemies and expeditions are counted until found; use Missing items to find and track items."}

func _rebuild() -> void:
	if Widgets.defer_offscreen_rebuild(self, _rebuild):
		return
	_rebuild_summary()
	_rebuild_list(0)

func _rebuild_summary() -> void:
	for c in _summary.get_children():
		_summary.remove_child(c)
		c.queue_free()
	var log: Dictionary = PlayerData.completion_log
	_summary.add_child(_summary_row("Items", (log.get("items", {}) as Dictionary).size(), DataLoader.items.size(), UITokens.TEAL))
	_summary.add_child(_summary_row("Enemies", (log.get("monsters", {}) as Dictionary).size(), DataLoader.monsters.size(), UITokens.RED))
	_summary.add_child(_summary_row("Expeditions", (log.get("dungeons", {}) as Dictionary).size(), DataLoader.dungeons.size(), UITokens.BLUE))
	_summary.add_child(_summary_row("Companions", (log.get("pets", {}) as Dictionary).size(), DataLoader.pets.size(), UITokens.PURPLE))

func _summary_row(label: String, got: int, total: int, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITokens.SP_4)
	var l := UIStyle.label(label, true, UITokens.FONT_SMALL)
	l.custom_minimum_size = Vector2(120, 0)
	row.add_child(l)
	var bar := Widgets.progress_bar(float(got), float(maxi(total, 1)), color,
		"%d / %d" % [got, total], 12)
	bar.custom_minimum_size = Vector2(220, 12)
	row.add_child(bar)
	return row

func _rebuild_list(_depth: int) -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var query: String = _search.text.to_lower().strip_edges()
	if _tab == "sets":
		_rebuild_sets(query)
		return
	if _tab == "pursuits":
		_rebuild_pursuits(query)
		return
	if _tab == "missing":
		_rebuild_missing(query)
		return
	if _tab == "history":
		var entries: Array = PlayerData.unlock_history.duplicate()
		entries.reverse()
		for entry in entries:
			if query != "" and not str(entry.text).to_lower().contains(query): continue
			_list.add_child(UIStyle.label(Time.get_datetime_string_from_unix_time(int(entry.get("unix", 0))).replace("T", " ") + " · " + str(entry.text), true, UITokens.FONT_SMALL))
		if entries.is_empty(): _list.add_child(UIStyle.label("New skill levels and discoveries appear here; older saves keep their collection log.", true, UITokens.FONT_SMALL))
		return
	var shown: int = 0
	# Undiscovered entries are shown first so the next goal is obvious.
	var entries: Array = []
	for key in _keys_for(_tab):
		var discovered: bool = PlayerData.completion_log.get(_tab, {}).has(str(key))
		entries.append({"id": str(key), "discovered": discovered})
	if _tab in ["monsters", "dungeons"]:
		var hidden: int = 0
		for entry in entries:
			if not bool(entry.discovered): hidden += 1
		entries = entries.filter(func(entry): return bool(entry.discovered))
		if hidden > 0 and (query == "" or "unknown undiscovered".contains(query)):
			var category: String = "enemies" if _tab == "monsters" else "expeditions"
			_list.add_child(UIStyle.section("%d undiscovered %s" % [hidden, category],
				"Entries appear here as you discover them."))
	entries.sort_custom(func(a, b): return bool(a["discovered"]) == false and bool(b["discovered"]) == true)
	for e in entries:
		var item_id: String = str(e["id"])
		var discovered: bool = bool(e["discovered"])
		var label: String = _display_name(item_id, discovered)
		if query != "" and not label.to_lower().contains(query):
			continue
		if shown >= 60:
			_list.add_child(UIStyle.label("…%d more (use the filter)" % (entries.size() - shown), true, UITokens.FONT_MICRO))
			break
		shown += 1
		var card := UIStyle.card(false)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", UITokens.SP_4)
		card.add_child(row)
		var icon := TextureRect.new()
		icon.texture = _icon_for(item_id)
		icon.custom_minimum_size = Vector2(UITokens.ICON_MD, UITokens.ICON_MD)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if not discovered:
			icon.modulate = Color(1, 1, 1, 0.25)
		row.add_child(icon)
		var col := UIStyle.vbox(UITokens.SP_1)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_label := UIStyle.label(label, not discovered, UITokens.FONT_SMALL)
		col.add_child(name_label)
		col.add_child(UIStyle.label(_subtitle_for(item_id, discovered), true, UITokens.FONT_MICRO))
		row.add_child(col)
		if discovered:
			var explain := UIStyle.mini_button("Details")
			explain.pressed.connect(_explain_entry.bind(item_id, label))
			row.add_child(explain)
			if _tab == "items":
				var track := UIStyle.mini_button("Track")
				var iid2: String = item_id
				track.pressed.connect(func(): Goals.pin("item", iid2))
				row.add_child(track)
		_list.add_child(card)

func _refresh_sets() -> void:
	if _tab == "sets":
		Widgets.rebuild_once_per_frame(_rebuild)

func _rebuild_sets(query: String) -> void:
	var help := UIStyle.label("Search by set, slot, material or status. Select an ingredient to see where to find it.", true, UITokens.FONT_SMALL)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(help)
	var found := {}
	for id in PlayerData.completion_log.get("items", {}):
		found[str(id).get_slice("__", 0)] = true
	var recipes := {}
	for recipe in DataLoader.get_skill_actions("crafting"):
		for id in recipe.get("output_items", {}):
			if DataLoader.get_item(id).has("gear_set"):
				recipes[id] = recipe
	var any_match := false
	for tier in EquipmentManager.SET_BONUSES.keys() + ["mythic"]:
		var pieces: Array[String] = []
		var collected := 0
		for id in recipes:
			var item := DataLoader.get_item(id)
			if item.rarity != tier:
				continue
			pieces.append(id)
			if found.has(id):
				collected += 1
		var box: VBoxContainer
		if tier == "mythic":
			box = UIStyle.section("Mythic Ascension")
			box.add_child(UIStyle.colored_label("Counts toward Relic Artifice and Eclipse", UITokens.rarity("mythic").color, UITokens.FONT_SMALL))
		else:
			box = EquipmentView.set_progress(tier, int(EquipmentManager.set_counts.get(tier, 0)))
		var card := UIStyle.card()
		card.add_child(box)
		box.add_child(UIStyle.colored_label("%d / %d designs collected" % [collected, pieces.size()], UITokens.GOLD_BRIGHT, UITokens.FONT_SMALL))
		var matches := 0
		for id in pieces:
			var item := DataLoader.get_item(id)
			var slot: int = item.equipment_slot
			var label := "%s / %s" % [EquipmentView.SLOT_NAMES[slot], item.name]
			var worn := EquipmentManager.get_equipped(slot).get_slice("__", 0) == id
			var status := "Equipped" if worn else ("Collected" if found.has(id) else "Missing")
			var search := "%s %s %s %s" % [tier, label, status, recipes[id].name]
			for material in recipes[id].input_items:
				search += " " + str(DataLoader.get_item(material).name)
			if not query.is_empty() and not search.to_lower().contains(query):
				continue
			matches += 1
			_set_piece(box, id, recipes[id], label, status)
		if matches == 0:
			card.free()
		else:
			any_match = true
			_list.add_child(card)
	if not any_match:
		_list.add_child(UIStyle.label("No matching designs.", true, UITokens.FONT_SMALL))

func _set_piece(box: VBoxContainer, id: String, recipe: Dictionary, title: String, status: String) -> void:
	var row := UIStyle.hbox(UITokens.SP_3)
	box.add_child(row)
	row.add_child(Widgets.item_icon(id, 40))
	var body := UIStyle.vbox(UITokens.SP_1)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(body)
	var label := UIStyle.colored_label(title + " - " + status, UITokens.TEAL if status == "Equipped" else UITokens.TEXT_STRONG, UITokens.FONT_SMALL)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(label)
	var controls := HFlowContainer.new()
	body.add_child(controls)
	var craft := UIStyle.mini_button("Recipe L%d" % int(recipe.level_required))
	craft.pressed.connect(func(): navigated.emit({"screen": Screens.SKILLS, "skill_id": "crafting", "action_id": recipe.id}))
	controls.add_child(craft)
	var inspect := UIStyle.mini_button("Details")
	inspect.pressed.connect(func(): context_changed.emit({"kind": "item", "item_id": id}))
	controls.add_child(inspect)
	for key in recipe.input_items:
		var material := str(key)
		var source := UIStyle.mini_button("%s x%d" % [DataLoader.get_item(material).name, int(recipe.input_items[key])])
		source.tooltip_text = "Show sources for " + str(DataLoader.get_item(material).name)
		source.pressed.connect(func(): context_changed.emit({"kind": "item", "item_id": material}))
		controls.add_child(source)

func _rebuild_missing(query: String) -> void:
	var intro := UIStyle.label("Choose an undiscovered item to track its first acquisition. Sources can include drops, activities, shops, and rewards.", true, UITokens.FONT_SMALL)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(intro)
	var missing: Array = []
	var discovered: Dictionary = PlayerData.completion_log.get("items", {})
	for id in DataLoader.items:
		var item_id: String = str(id)
		var item_name: String = str(DataLoader.get_item(item_id).get("name", item_id)).to_lower()
		if not discovered.has(item_id) and (query == "" or item_name.contains(query) or item_id.to_lower().contains(query)):
			missing.append({"id":item_id, "sort_name":item_name})
	missing.sort_custom(func(a, b): return str(a.sort_name) < str(b.sort_name))
	_list.add_child(UIStyle.label("%d missing items%s" % [missing.size(), " · showing first 60; filter to narrow" if missing.size() > 60 else ""], true, UITokens.FONT_SMALL))
	if missing.is_empty(): _list.add_child(UIStyle.label("No missing items match this filter.", true, UITokens.FONT_SMALL))
	for item in missing.slice(0, 60):
		var id: String = str(item.id)
		var card := UIStyle.card(false)
		_list.add_child(card)
		var col := UIStyle.vbox(UITokens.SP_2)
		card.add_child(col)
		var title := HBoxContainer.new()
		col.add_child(title)
		title.add_child(Widgets.item_icon(id, 32))
		var name := UIStyle.label(str(DataLoader.get_item(id).get("name", id)), false, UITokens.FONT_SMALL)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_child(name)
		var controls := HFlowContainer.new()
		col.add_child(controls)
		var track := UIStyle.mini_button("Untrack discovery" if Goals.is_pinned("collection_item", id) else "Track discovery")
		track.pressed.connect(func(): Goals.toggle("collection_item", id))
		controls.add_child(track)
		var sources := UIStyle.mini_button("Find sources")
		sources.pressed.connect(func(): context_changed.emit({"kind": "goal", "goal": {"kind": "collection_item", "id": id}}))
		controls.add_child(sources)

## Push this entry into the detail pane, in the shape that matches the current tab.
func _explain_entry(item_id: String, label: String) -> void:
	if _tab == "items":
		context_changed.emit({"kind": "item", "item_id": item_id})
		return
	if _tab == "monsters":
		context_changed.emit({"kind": "region", "area_id": _area_for_monster(item_id)})
		return
	if _tab == "dungeons":
		context_changed.emit({"kind": "region", "area_id": item_id})
		return
	context_changed.emit({"kind": "text", "title": label,
		"body": "Companion unlocked. Its passive effect is registered while it is active."})

func _keys_for(tab: String) -> Array:
	match tab:
		"items": return DataLoader.items.keys()
		"monsters": return DataLoader.monsters.keys()
		"dungeons": return DataLoader.dungeons.keys()
		"pets": return DataLoader.pets.keys()
	return []

func _display_name(id: String, discovered: bool) -> String:
	if not discovered:
		return "Unknown"
	match _tab:
		"items": return str(DataLoader.get_item(id).get("name", id))
		"monsters": return str(DataLoader.get_monster(id).get("name", id))
		"dungeons": return str(DataLoader.get_dungeon(id).get("name", id))
		"pets": return str(DataLoader.pets.get(id, {}).get("name", id))
	return id

func _subtitle_for(id: String, discovered: bool) -> String:
	if not discovered:
		return "Not yet recorded"
	match _tab:
		"items":
			var item: Dictionary = DataLoader.get_item(id)
			return "%s · sells for %s GP" % [str(item.get("item_type", "")).capitalize(), UIStyle.fmt(float(item.get("sell_price", 0)))]
		"monsters":
			var m: Dictionary = DataLoader.get_monster(id)
			return "Level %s · %d HP · %s" % [UIStyle.fmt_exact(float(m.get("combat_level", 1))), int(m.get("hitpoints", 0)), str(m.get("attack_type", ""))]
		"dungeons":
			var d: Dictionary = DataLoader.get_dungeon(id)
			return "%d encounters" % (d.get("monsters", []) as Array).size()
		"pets":
			var eff: Dictionary = DataLoader.pets.get(id, {}).get("effect", {})
			return UIStyle.describe_modifier_table(eff) if not eff.is_empty() else "Passive companion"
	return ""

func _icon_for(id: String) -> Texture2D:
	match _tab:
		"items": return AssetRegistry.item_icon(id)
		"monsters": return AssetRegistry.monster_sprite(id)
		"dungeons": return AssetRegistry.icon("dungeons", id)
		"pets": return AssetRegistry.icon("pets", id)
	return AssetRegistry.icon("status", "idle")

func _area_for_monster(monster_id: String) -> String:
	for index in range(RaidManager.ASTRAL_TRIALS.size()):
		if RaidManager.astral_sequence(index).has(monster_id):
			return str(RaidManager.ASTRAL_TRIALS[index].id)
	for area_id in DataLoader.areas.keys():
		if (DataLoader.areas[area_id].get("monsters", []) as Array).has(monster_id):
			return str(area_id)
	return ""

func _rebuild_pursuits(query: String) -> void:
	for qid in Quests.all_quest_ids():
		var q: Dictionary = Quests.get_quest(qid)
		if str(q.get("category", "")) != "collection" or (query != "" and not str(q.name).to_lower().contains(query)): continue
		var card := UIStyle.section(str(q.name), str(q.description))
		_list.add_child(card)
		var state: Dictionary = Quests.progress(qid)
		var progress: Dictionary = state.objectives[0]
		card.add_child(Widgets.meter(float(progress.current), float(progress.required), "mastery", "%d / %d discovered" % [int(progress.current), int(progress.required)], 16))
		var entries := HFlowContainer.new()
		card.add_child(entries)
		for iid in q.objectives[0].item_ids:
			var item_id: String = str(iid)
			var found: bool = PlayerData.completion_log.get("items", {}).has(item_id)
			var row := UIStyle.hbox(UITokens.SP_2)
			entries.add_child(row)
			var icon := Widgets.item_icon(str(iid), 32)
			icon.modulate.a = 1.0 if found else 0.3
			row.add_child(icon)
			row.add_child(UIStyle.label(("✓ " if found else "• ") + str(DataLoader.get_item(str(iid)).get("name", iid)), true, UITokens.FONT_SMALL))
			var source := UIStyle.mini_button("Sources")
			source.pressed.connect(func():
				if found: context_changed.emit({"kind": "item", "item_id": item_id})
				else: context_changed.emit({"kind": "goal", "goal": {"kind": "collection_item", "id": item_id}}))
			row.add_child(source)
			if not found:
				var track := UIStyle.mini_button("Untrack" if Goals.is_pinned("collection_item", item_id) else "Track")
				track.pressed.connect(func(): Goals.toggle("collection_item", item_id))
				row.add_child(track)
		card.add_child(Widgets.item_rewards(q.reward.items))
		var claim := UIStyle.button("Trophy collected" if Quests.is_claimed(qid) else "Claim pursuit rewards")
		claim.disabled = Quests.is_claimed(qid) or not bool(state.all_satisfied)
		claim.pressed.connect(func():
			Quests.claim(qid)
			_rebuild())
		card.add_child(claim)
