extends VBoxContainer

const Crest = preload("res://scripts/ui/ArtificeCrest.gd")
## EquipmentPanel — loadout, combat stats, equippable bank gear, saved sets.
## All mutations go through EquipmentManager; failures toast and refresh.

signal navigated(route: Dictionary)
signal context_changed(ctx: Dictionary)

const SLOT_NAMES: Dictionary = {
	0: "Helmet", 1: "Platebody", 2: "Platelegs", 3: "Boots", 4: "Gloves",
	5: "Cape", 6: "Amulet", 7: "Ring", 8: "Weapon", 9: "Shield", 10: "Quiver",
	11: "Summon 1", 12: "Summon 2", 13: "Passive", 14: "Consumable",
}

## Slot index -> icons/slots/<id>.png outline shown when the slot is empty.
const SLOT_ICONS: Dictionary = {
	0: "helmet", 1: "platebody", 2: "platelegs", 3: "boots", 4: "gloves",
	5: "cape", 6: "amulet", 7: "ring", 8: "weapon", 9: "shield", 10: "quiver",
	11: "summon_1", 12: "summon_2", 13: "passive", 14: "consumable",
}

const CELL_SIZE: int = 64

var _loadout_box: VBoxContainer
var _stats_box: VBoxContainer
var _browser_box: VBoxContainer
var _sets_box: VBoxContainer
var _built: bool = false

func _ready() -> void:
	add_theme_constant_override("separation", UITokens.SP_5)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_built = true
	add_child(UIStyle.title("Equipment", UITokens.FONT_DISPLAY))
	var guide := UIStyle.mini_button("Equipment progression guide")
	guide.pressed.connect(func(): navigated.emit({"screen": Screens.EQUIPMENT_GUIDE}))
	add_child(guide)
	add_child(UIStyle.label("What you wear, what it gives, and what the bank can offer.",
		true, UITokens.FONT_SMALL))
	var stats_toggle := UIStyle.button("View Equipment Stats", "Show or hide combat stats")
	stats_toggle.pressed.connect(func(): _stats_box.visible = not _stats_box.visible)
	add_child(stats_toggle)
	_loadout_box = UIStyle.section("Loadout", "tap a worn piece to unequip it")
	add_child(_loadout_box)
	_stats_box = UIStyle.section("Stats", "attack, strength, defence")
	add_child(_stats_box)
	_browser_box = UIStyle.section("Equippable", "bank gear you can wear")
	add_child(_browser_box)
	_sets_box = UIStyle.section("Sets", "saved loadouts")
	add_child(_sets_box)
	EventBus.state_refreshed.connect(refresh)
	EventBus.bank_changed.connect(refresh)
	EventBus.item_equipped.connect(func(_s, _i): refresh())
	EventBus.item_unequipped.connect(func(_s, _i): refresh())
	refresh()

func detail_context() -> Dictionary:
	return {"kind": "text", "title": "Equipment",
		"body": "Equip from the bank, unequip back to it, and keep named sets for different fights."}

func refresh() -> void:
	if not _built:
		return
	_rebuild_loadout()
	_rebuild_stats()
	_rebuild_browser()
	_rebuild_sets()

func _clear(box: VBoxContainer) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

func _slot_name(slot: int) -> String:
	return str(SLOT_NAMES.get(slot, "Slot %d" % slot))

func _item_name(item_id: String) -> String:
	return str(DataLoader.get_item(item_id).get("name", item_id))

func _rebuild_loadout() -> void:
	_clear(_loadout_box)
	var grid_wrap := CenterContainer.new()
	_loadout_box.add_child(grid_wrap)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", UITokens.SP_4)
	grid.add_theme_constant_override("v_separation", UITokens.SP_4)
	grid_wrap.add_child(grid)
	for slot in range(EquipmentManager.SLOT_COUNT):
		grid.add_child(_slot_cell(slot))
	var center := CenterContainer.new()
	_loadout_box.add_child(center)
	var all := UIStyle.button("↻ Unequip all", "Return everything worn to the bank")
	all.pressed.connect(func():
		for slot_key in EquipmentManager.slots.keys():
			EquipmentManager.unequip(int(slot_key))
		refresh())
	center.add_child(all)
	for tier in EquipmentManager.SET_BONUSES:
		var count: int = int(EquipmentManager.set_counts.get(tier, 0))
		if count > 0:
			_loadout_box.add_child(set_progress(tier, count))

static func set_progress(tier: String, count: int) -> VBoxContainer:
	var rarity: Dictionary = UITokens.rarity(tier)
	var box := UIStyle.section("%s Artifice · %d/%d" % [rarity.label, count, EquipmentManager.FULL_SET_SIZE])
	var bonuses: Dictionary = EquipmentManager.SET_BONUSES[tier]
	for threshold in bonuses:
		var effect := UIStyle.describe_modifier_table(bonuses[threshold])
		_add_bonus_line(box, threshold, effect, count, rarity.color)
	var full: String
	if tier == "legendary":
		full = "Sunrise · Specials always hit and heal for an extra %d%% of their damage." % roundi(EquipmentManager.SUNRISE_HEAL * 100)
	else:
		full = "Eclipse · Specials gain %d percentage points of trigger chance and deal %d%% more damage." % [
			EquipmentManager.ECLIPSE_CHANCE, roundi((EquipmentManager.ECLIPSE_DAMAGE - 1.0) * 100)]
	var row := UIStyle.hbox(UITokens.SP_2)
	box.add_child(row)
	var icon := Crest.new(tier)
	icon.custom_minimum_size = Vector2(42, 42)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if count < EquipmentManager.FULL_SET_SIZE:
		icon.modulate.a = 0.55
	row.add_child(icon)
	_add_bonus_line(row, EquipmentManager.FULL_SET_SIZE, full, count, rarity.color)
	var hint := UIStyle.label("Equip all nine matching armor and accessory pieces plus any matching weapon.",
		true, UITokens.FONT_SMALL)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return box

static func _add_bonus_line(box: Container, threshold: int, effect: String, count: int, color: Color) -> void:
	var active := count >= threshold
	var text := "%d pieces · %s" % [threshold, effect]
	var line := UIStyle.colored_label(("✓ " if active else "") + text, color if active else UITokens.TEXT_MUTED, UITokens.FONT_SMALL)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(line)

## One grid cell: the worn item icon, or the slot outline when empty, with a
## red bank-quantity badge. Clicking a worn piece unequips it.
func _slot_cell(slot: int) -> Control:
	var equipped: String = EquipmentManager.get_equipped(slot)
	var b := Button.new()
	b.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
	b.expand_icon = true
	if equipped != "":
		b.icon = AssetRegistry.item_icon(equipped)
		b.tooltip_text = "%s — %s (click to unequip)" % [_slot_name(slot), _item_name(equipped)]
		var badge := Label.new()
		badge.text = UIStyle.fmt(float(BankManager.get_count(equipped)))
		badge.add_theme_font_size_override("font_size", UITokens.FONT_MICRO)
		badge.add_theme_color_override("font_color", Color.WHITE)
		var bg := StyleBoxFlat.new()
		bg.bg_color = UITokens.RED
		bg.set_corner_radius_all(4)
		badge.add_theme_stylebox_override("normal", bg)
		badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		badge.offset_left = -38.0
		badge.offset_top = -18.0
		badge.offset_right = -2.0
		badge.offset_bottom = -2.0
		b.add_child(badge)
		var slot_idx: int = slot
		b.pressed.connect(func():
			EquipmentManager.unequip(slot_idx)
			refresh())
	else:
		b.icon = AssetRegistry.icon("slots", str(SLOT_ICONS.get(slot, "weapon")))
		b.tooltip_text = "%s — empty" % _slot_name(slot)
		var empty_slot: int = slot
		b.pressed.connect(func():
			EventBus.notify("Empty %s — gear for it appears below." % _slot_name(empty_slot), "info"))
	return b

func _rebuild_stats() -> void:
	_clear(_stats_box)
	var lines: Array[String] = [
		"Attack (stab/slash/block): %d / %d / %d" % [
			EquipmentManager.get_attack_bonus("stab"),
			EquipmentManager.get_attack_bonus("slash"),
			EquipmentManager.get_attack_bonus("block")],
		"Strength (melee/ranged/magic): %d / %d / %d" % [
			EquipmentManager.get_strength_bonus("melee"),
			EquipmentManager.get_strength_bonus("ranged"),
			EquipmentManager.get_strength_bonus("magic")],
		"Defence (melee/ranged/magic): %d / %d / %d" % [
			EquipmentManager.get_defence_bonus("melee"),
			EquipmentManager.get_defence_bonus("ranged"),
			EquipmentManager.get_defence_bonus("magic")],
		"Attack speed: %.1fs" % EquipmentManager.get_weapon_attack_speed(),
	]
	var sa: Dictionary = EquipmentManager.get_weapon_special_attack()
	lines.append("Special: %s" % str(sa.get("name", "none")))
	for line in lines:
		_stats_box.add_child(UIStyle.label(line, false, UITokens.FONT_SMALL))

func _rebuild_browser() -> void:
	_clear(_browser_box)
	var rows: Array = BankManager.sorted_list("", BankManager.SortMode.NAME, true, "equipment")
	if rows.is_empty():
		_browser_box.add_child(UIStyle.label("No equippable gear in the bank.",
			true, UITokens.FONT_SMALL))
		return
	var by_slot: Dictionary = {}
	for r in rows:
		var slot: int = int((r["data"] as Dictionary).get("equipment_slot", -1))
		if slot < 0:
			continue
		if not by_slot.has(slot):
			by_slot[slot] = []
		(by_slot[slot] as Array).append(r)
	for slot in by_slot.keys():
		_browser_box.add_child(UIStyle.label(_slot_name(int(slot)), true, UITokens.FONT_MICRO))
		for r in (by_slot[slot] as Array):
			var item_id: String = str(r["item_id"])
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", UITokens.SP_4)
			_browser_box.add_child(row)
			row.add_child(Widgets.item_slot(item_id, int(r["quantity"])))
			var label := UIStyle.label("%s ×%d" % [_item_name(item_id), int(r["quantity"])],
				false, UITokens.FONT_SMALL)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(label)
			if bool(r["equipped"]):
				row.add_child(Widgets.badge("Equipped", UITokens.GOLD_BRIGHT))
			else:
				var target: String = item_id
				var b := UIStyle.button("Equip", "Equip %s" % _item_name(item_id))
				b.pressed.connect(func():
					if not EquipmentManager.equip(target):
						EventBus.notify("Cannot equip %s — check requirements and storage space." % _item_name(target), "warn")
					refresh())
				row.add_child(b)
			row.add_child(_upgrade_button(item_id))

## The (S)/(G) upgrade sits next to the item it applies to, disabled with the exact reason
## when materials are missing, so the recipe is discoverable instead of silently absent.
func _upgrade_button(item_id: String) -> Control:
	var data: Dictionary = DataLoader.get_item(item_id)
	var target: String = str(data.get("upgrade_path", ""))
	if target == "" or DataLoader.get_item(target).is_empty():
		return Control.new()
	var blocker: String = EquipmentManager.upgrade_blocker(item_id)
	var b := UIStyle.button("Upgrade",
		"Upgrade to %s — %s" % [
			DataLoader.get_item(target).get("name", target),
			"ready" if blocker == "" else blocker])
	b.disabled = blocker != ""
	var source: String = item_id
	b.pressed.connect(func():
		var result: Dictionary = EquipmentManager.upgrade(source)
		if not bool(result.get("ok", false)):
			EventBus.notify(str(result.get("reason", "Upgrade failed")), "warn")
		refresh())
	return b

func _rebuild_sets() -> void:
	_clear(_sets_box)
	_sets_box.add_child(UIStyle.label("Change Equipment Set", false, UITokens.FONT_SMALL))
	var sets: Array = EquipmentManager.sets
	var pager := HFlowContainer.new()
	pager.add_theme_constant_override("h_separation", UITokens.SP_2)
	pager.add_theme_constant_override("v_separation", UITokens.SP_2)
	_sets_box.add_child(pager)
	for i in range(sets.size()):
		var idx: int = i
		var plan: Dictionary = EquipmentManager.set_preview(idx)
		var load_b := UIStyle.button(str(idx + 1), "Equip set %d. %s Food/prayers/familiars: %s" % [idx + 1, str(plan.reason), str(EquipmentManager.set_support.get(str(idx), {}))])
		load_b.disabled = not bool(plan.ok)
		if bool(plan.ok): load_b.tooltip_text += "\nGear before: %s\nGear after: %s" % [str(plan.before), str(plan.after)]
		if idx == EquipmentManager.active_set:
			# The set number alone carries no meaning, so colour must not be the only signal:
			# a check mark says "worn" in any palette.
			load_b.text = "%d ✓" % [idx + 1]
			load_b.add_theme_color_override("font_color", UITokens.GREEN)
		load_b.pressed.connect(func():
			if not EquipmentManager.load_set(idx):
				EventBus.notify("Could not load set %d." % [idx + 1], "warn")
			refresh())
		pager.add_child(load_b)
	var save_b := UIStyle.button("Save current", "Save the worn loadout as a set")
	save_b.pressed.connect(func():
		var index: int = EquipmentManager.active_set if not sets.is_empty() else EquipmentManager.add_set()
		EquipmentManager.save_current_to_set(index)
		EventBus.notify("Set %d saved." % [index + 1], "success")
		refresh())
	_sets_box.add_child(save_b)
