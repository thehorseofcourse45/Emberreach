class_name Widgets
extends RefCounted
## Widgets — the reusable component set the brief asks for, as pure static factories.
##
## Everything the game shows is composed from these: resource chips, icon + rarity treatments,
## progress rows, skill rows, activity/recipe rows, key-value rows, tabs, search bars, badges,
## empty states and requirement lines. Using factories rather than a scene per component keeps
## 700+ content records renderable without a scene-tree explosion, and guarantees an item looks
## identical everywhere it appears.

## The narrowest a control may demand before the row containing it becomes the layout problem.
const MIN_CONTROL_W: int = 148
const _Nav = preload("res://scripts/ui/SidebarNav.gd")

## True when `panel` is a cached screen that is off-screen (built, then detached by the shell):
## the caller skips its rebuild, which instead runs once when the panel is next shown. Off-screen
## panels stay subscribed, and the nodes a rebuild replaces are only freed when a frame ends, so a
## burst of bank or state signals with no frame between them piled up gigabytes of dead screens.
static func defer_offscreen_rebuild(panel: Node, rebuild: Callable) -> bool:
	if panel.is_inside_tree() or not panel.is_node_ready():
		return false
	if not panel.tree_entered.is_connected(rebuild):
		panel.tree_entered.connect(rebuild, Object.CONNECT_ONE_SHOT)
	return true

## Runs `rebuild` (a panel method) once at the end of the frame however many times this is called
## before then. For signals that fire in bursts (an action start that stops the previous one, a
## loop of starts): each rebuild replaces hundreds of nodes, freed only when the frame ends.
static func rebuild_once_per_frame(rebuild: Callable) -> void:
	var owner: Object = rebuild.get_object()
	var key: StringName = StringName("_queued_" + str(rebuild.get_method()))
	if owner.has_meta(key):
		return
	owner.set_meta(key, true)
	# Bound methods, not a lambda: the queue drops both if the panel is freed first.
	owner.remove_meta.call_deferred(key)
	rebuild.call_deferred()

# =========================================================================
#  Grimoire building blocks (chips, slots, meters, section cards)
# =========================================================================
## Each root is tagged with meta "widget" so screen tests can count what a screen is built from.

const CHIP_MAX_W: int = 220
const SLOT_SIZE: int = 48

## Icon + value in a vellum pill; the explanation lives in the tooltip. Long values are clipped
## with an ellipsis rather than widening the row they sit in.
static func stat_chip(icon_kind: String, icon_id: String, value: String, tooltip: String,
		color: Color = UITokens.TEXT) -> Control:
	var chip := PanelContainer.new()
	chip.set_meta("widget", "stat_chip")
	chip.add_theme_stylebox_override("panel", UIStyle.surface_box("chip"))
	chip.tooltip_text = tooltip
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITokens.SP_2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	var icon := TextureRect.new()
	# "navigation" ids are screen ids; resolve them the way the sidebar does, since most screens
	# have no file of their own under icons/navigation.
	if icon_kind == "navigation":
		icon.texture = AssetRegistry.icon(_Nav._icon_kind_for(icon_id), _Nav._icon_id_for(icon_id))
	else:
		icon.texture = AssetRegistry.icon(icon_kind, icon_id)
	icon.custom_minimum_size = Vector2(UITokens.ICON_SM, UITokens.ICON_SM)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var l := Label.new()
	l.name = "value"
	l.text = value
	l.add_theme_font_size_override("font_size", UITokens.FONT_SMALL)
	l.add_theme_color_override("font_color", color)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	set_chip_value(chip, value)
	return chip

## Change a chip's value. The value label clips (so a long value cannot widen its row), which
## means its width is set here from the text rather than measured by the label itself.
static func set_chip_value(chip: Control, value: String) -> void:
	var l := chip.find_child("value", true, false) as Label
	if l == null:
		return
	l.text = value
	var room: float = float(CHIP_MAX_W - UITokens.ICON_SM - UITokens.SP_2 - 20)
	var need: float = ThemeDB.fallback_font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, UITokens.FONT_SMALL).x + 2.0
	l.custom_minimum_size = Vector2(minf(need, room), 0)
	if not chip.has_meta("base_tip"):
		chip.set_meta("base_tip", chip.tooltip_text)
	var base: String = str(chip.get_meta("base_tip"))
	chip.tooltip_text = base if need <= room else (value + "
" + base).strip_edges()

## A wrapping row of chips.
static func chip_row(chips: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.set_meta("widget", "chip_row")
	flow.add_theme_constant_override("h_separation", UITokens.SP_2)
	flow.add_theme_constant_override("v_separation", UITokens.SP_2)
	for c in chips:
		flow.add_child(c)
	return flow

## A square slot showing one item with its count; empty id = an empty slot.
static func item_slot(item_id: String, count: int, on_press: Callable = Callable()) -> Control:
	var slot := Control.new()
	slot.set_meta("widget", "item_slot")
	slot.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	var bg := Panel.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_theme_stylebox_override("panel", UIStyle.surface_box("slot" if item_id != "" else "sunken"))
	slot.add_child(bg)
	if item_id == "":
		slot.tooltip_text = "Empty slot"
	else:
		var icon: Control = item_icon(item_id, UITokens.ICON_LG)
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 4
		icon.offset_top = 4
		icon.offset_right = -4
		icon.offset_bottom = -4
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(icon)
		slot.tooltip_text = item_tooltip(item_id)
		if count > 1:
			var badge_label := Label.new()
			badge_label.text = UIStyle.fmt(float(count))
			badge_label.add_theme_font_size_override("font_size", UITokens.FONT_MICRO)
			badge_label.add_theme_color_override("font_color", UITokens.TEXT_STRONG)
			badge_label.add_theme_color_override("font_outline_color", Color.BLACK)
			badge_label.add_theme_constant_override("outline_size", 4)
			badge_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			badge_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			badge_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
			badge_label.offset_right = -3
			badge_label.offset_bottom = -1
			badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(badge_label)
	if on_press.is_valid():
		slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		slot.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				on_press.call())
	return slot

const _METER_STOPS: Dictionary = {
	"ember": [UITokens.EMBER_BAR_A, UITokens.EMBER_BAR_B, UITokens.EMBER_BAR_C],
	"hp": [Color("#2f7a3a"), UITokens.GREEN],
	"enemy_hp": [Color("#8a1a10"), Color("#ff5a3a")],
	"xp": [Color("#8a5a14"), UITokens.GOLD_BRIGHT],
}

static var _meter_fills: Dictionary = {}

static func _meter_fill(kind: String) -> StyleBoxTexture:
	if _meter_fills.has(kind):
		return _meter_fills[kind]
	var grad := Gradient.new()
	var stops: Array = _METER_STOPS.get(kind, _METER_STOPS["ember"])
	grad.colors = PackedColorArray(stops)
	var offsets := PackedFloat32Array()
	for i in range(stops.size()):
		offsets.append(float(i) / float(maxi(1, stops.size() - 1)))
	grad.offsets = offsets
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 64
	tex.height = 4
	var fill := StyleBoxTexture.new()
	fill.texture = tex
	_meter_fills[kind] = fill
	return fill

## A bar with a gradient fill: ember (progress), hp, enemy_hp or xp.
static func meter(value: float, maximum: float, kind: String = "ember", text: String = "", height: int = 14, animate: bool = true) -> ProgressBar:
	var bar := progress_bar(value, maximum, UITokens.EMBER_BAR_B, text, height, "", animate)
	bar.set_meta("widget", "meter")
	var weak_bar: WeakRef = weakref(bar)
	var shimmer := func() -> void:
		var live_bar = weak_bar.get_ref()
		if is_instance_valid(live_bar) and not live_bar.is_queued_for_deletion():
			Motion.shimmer(live_bar)
	bar.tree_entered.connect(func() -> void: shimmer.call_deferred(), Object.CONNECT_ONE_SHOT)
	var fill := _meter_fill(kind)
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = UITokens.SURFACE_SUNKEN
	bg.border_color = UITokens.BORDER
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(UITokens.R_SM)
	bar.add_theme_stylebox_override("background", bg)
	return bar

## A vellum card with a gold heading. Add content to section_body(card).
static func section_card(title: String, hint: String = "") -> PanelContainer:
	var card := PanelContainer.new()
	card.set_meta("widget", "section_card")
	card.add_theme_stylebox_override("panel", UIStyle.surface_box("card"))
	var body := UIStyle.vbox(UITokens.SP_3)
	card.add_child(body)
	body.add_child(UIStyle.title(title, UITokens.FONT_SUBHEAD))
	if hint != "":
		var h := UIStyle.label(hint, true, UITokens.FONT_MICRO)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(h)
	card.set_meta("body", body)
	return card

static func section_body(card: PanelContainer) -> VBoxContainer:
	return card.get_meta("body") as VBoxContainer

# =========================================================================
#  Resource chip / status bar items
# =========================================================================

static func resource_chip(icon_kind: String, icon_id: String, text: String,
		tooltip := "", color: Color = UITokens.TEXT) -> Control:
	var chip := HBoxContainer.new()
	chip.add_theme_constant_override("separation", UITokens.SP_3)
	chip.tooltip_text = tooltip if tooltip != "" else text
	var icon := TextureRect.new()
	icon.texture = AssetRegistry.icon(icon_kind, icon_id)
	icon.custom_minimum_size = Vector2(UITokens.ICON_SM, UITokens.ICON_SM)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chip.add_child(icon)
	var l := UIStyle.label(text, false, UITokens.FONT_BODY)
	l.add_theme_color_override("font_color", color)
	l.name = "value"
	chip.add_child(l)
	return chip

## Key=value row used in tables and detail panes.
## A key longer than the column below is not a key any more: "Enchanting Catalyst Reduction
## Percent" is wider than the 260px detail pane, and a Label that cannot wrap sets the minimum
## width of every container it sits in, so the whole card overflows and its values are clipped.
const KEY_COLUMN: int = 132
const KEY_WRAP_CHARS: int = 22

static func key_value(key: String, value: String, value_color: Color = UITokens.TEXT,
		value_tooltip := "") -> Control:
	var row := HBoxContainer.new()
	row.set_meta("widget", "key_value")
	row.add_theme_constant_override("separation", UITokens.SP_4)
	var k := UIStyle.label(key, true, UITokens.FONT_SMALL)
	if key.length() > KEY_WRAP_CHARS:
		k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		k.custom_minimum_size = Vector2(KEY_COLUMN, 0)
	row.add_child(k)
	var v := UIStyle.label(value, false, UITokens.FONT_SMALL)
	v.add_theme_color_override("font_color", value_color)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if value_tooltip != "":
		v.tooltip_text = value_tooltip
	row.add_child(v)
	return row

static func badge(text: String, color: Color, tooltip := "") -> Control:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITokens.FONT_MICRO)
	l.add_theme_color_override("font_color", color)
	l.add_theme_stylebox_override("normal", UIStyle.chip_box(Color(color.r, color.g, color.b, 0.16)))
	if tooltip != "":
		l.tooltip_text = tooltip
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

## A labelled bar. `color` communicates category; the numeric label carries the same
## information in text so nothing depends on colour alone.
static func progress_bar(value: float, maximum: float, color: Color, text := "",
		height := 14, tooltip := "", animate := true) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = maxf(1.0, maximum)
	bar.value = clampf(value, 0.0, maxf(1.0, maximum))
	# Set-then-tween: the value above is authoritative (the tween is a full no-op
	# when reduced motion is on), Motion only adds the visual glide.
	if animate:
		Motion.tween_bar(bar, bar.value)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, maxi(height, 18) if text != "" else height)
	bar.add_theme_stylebox_override("fill", UIStyle.glow_fill(color))
	bar.tooltip_text = tooltip if tooltip != "" else text
	if text != "":
		var overlay := Label.new()
		overlay.text = text
		overlay.add_theme_font_size_override("font_size", UITokens.FONT_MICRO)
		overlay.add_theme_color_override("font_color", UITokens.TEXT_STRONG)
		overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(overlay)
	return bar

## Requirement line: current / required, satisfied marker, and an explanation hint.
static func requirement_row(label: String, current: float, required: float, satisfied: bool,
		hint := "", route: Dictionary = {}) -> Control:
	var box := UIStyle.vbox(UITokens.SP_1)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITokens.SP_3)
	var color: Color = UITokens.GREEN if satisfied else UITokens.AMBER
	var mark := Label.new()
	mark.text = "✓" if satisfied else "✗"
	mark.add_theme_font_size_override("font_size", UITokens.FONT_SMALL)
	mark.add_theme_color_override("font_color", color)
	mark.custom_minimum_size = Vector2(14, 0)
	row.add_child(mark)
	var name_label := UIStyle.label(label, false, UITokens.FONT_SMALL)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(name_label)
	var numbers := UIStyle.label(UIStyle.fmt_requirement(current, required, satisfied), false, UITokens.FONT_SMALL)
	numbers.add_theme_color_override("font_color", color)
	numbers.name = "numbers"
	row.add_child(numbers)
	box.add_child(row)
	if hint != "":
		var h := UIStyle.label("    " + hint, true, UITokens.FONT_MICRO)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(h)
	if not satisfied and not route.is_empty():
		var go := UIStyle.mini_button("Go")
		go.tooltip_text = "Open the activity that resolves this requirement"
		var r: Dictionary = route
		go.pressed.connect(func(): Screens.go(r))
		var holder := HBoxContainer.new()
		holder.add_theme_constant_override("separation", UITokens.SP_3)
		holder.add_child(Control.new())
		holder.add_child(go)
		box.add_child(holder)
	return box

# =========================================================================
#  Items
# =========================================================================

## Item icon with the rarity treatment: a coloured border and a corner notch, so rarity is
## visible without colour alone (the tooltip states the rarity in words).
static func item_icon(item_id: String, size := UITokens.ICON_MD) -> Control:
	var rarity: Dictionary = UIStyle.item_rarity(item_id)
	var frame := PanelContainer.new()
	var sb: StyleBoxFlat = UIStyle.surface_box("sunken")
	sb.set_corner_radius_all(UITokens.R_SM)
	sb.border_color = rarity["color"]
	sb.set_border_width_all(2 if rarity["key"] != "common" else 1)
	sb.content_margin_left = 1
	sb.content_margin_right = 1
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	frame.add_theme_stylebox_override("panel", sb)
	frame.custom_minimum_size = Vector2(size, size)
	var tex_rect := TextureRect.new()
	tex_rect.texture = AssetRegistry.item_icon(item_id)
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.add_child(tex_rect)
	frame.tooltip_text = item_tooltip(item_id)
	return frame

static func item_tooltip(item_id: String) -> String:
	var item: Dictionary = DataLoader.get_item(item_id)
	if item.is_empty():
		return item_id
	var rarity: Dictionary = UIStyle.item_rarity(item_id)
	var lines: Array[String] = [str(item.get("name", item_id))]
	lines.append("%s · %s" % [rarity["label"], str(item.get("item_type", "item")).capitalize()])
	if str(item.get("description", "")) != "":
		lines.append(str(item["description"]))
	var stats: Dictionary = item.get("equipment_stats", {})
	if not stats.is_empty():
		var parts: Array[String] = []
		for key in stats.keys():
			parts.append("%s %s" % [str(key).replace("_", " "), UIStyle.fmt_signed(float(stats[key]))])
		lines.append(" · ".join(parts))
	if not (item.get("passive_modifiers", {}) as Dictionary).is_empty():
		lines.append("Passive: " + UIStyle.describe_modifier_table(item["passive_modifiers"]))
	for skill_id in (item.get("level_requirements", {}) as Dictionary).keys():
		lines.append("Requires %s %d" % [DataLoader.get_skill(str(skill_id)).get("name", skill_id), int(item["level_requirements"][skill_id])])
	if int(item.get("sell_price", 0)) > 0:
		lines.append("Sells for %s GP" % UIStyle.fmt_exact(float(item["sell_price"])))
	return "\n".join(lines)

## One row describing an item and a quantity, with rarity colour and an optional action.
static func item_row(item_id: String, quantity: int, action_text := "",
		action: Callable = Callable(), selected := false, subtitle := "") -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UIStyle.surface_box("raised" if selected else "row"))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", UITokens.SP_4)
	row.add_child(h)
	var icon := item_icon(item_id)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(icon)
	var text_col := UIStyle.vbox(UITokens.SP_1)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := UIStyle.label(DataLoader.get_item(item_id).get("name", item_id), false, UITokens.FONT_BODY)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(name_label)
	var rarity: Dictionary = UIStyle.item_rarity(item_id)
	var metadata := HFlowContainer.new()
	metadata.add_theme_constant_override("h_separation", UITokens.SP_3)
	metadata.add_theme_constant_override("v_separation", UITokens.SP_1)
	metadata.add_child(badge(str(rarity["label"]), rarity["color"], "Item rarity"))
	var sub: String = subtitle
	if sub == "":
		var item: Dictionary = DataLoader.get_item(item_id)
		sub = str(item.get("item_type", "")).capitalize()
		if int(item.get("sell_price", 0)) > 0:
			sub += " · %s GP each" % UIStyle.fmt(float(item["sell_price"]))
	var sub_label := UIStyle.label(sub, true, UITokens.FONT_MICRO)
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(sub_label)
	h.add_child(text_col)
	metadata.add_child(UIStyle.colored_label("×%s" % UIStyle.fmt_exact(float(quantity)), UITokens.TEXT_STRONG, UITokens.FONT_BODY))
	if action_text != "" and action.is_valid():
		var b := UIStyle.mini_button(action_text)
		b.pressed.connect(action)
		metadata.add_child(b)
	text_col.add_child(metadata)
	return row

# =========================================================================
#  Skills & activities
# =========================================================================

static func skill_row(skill_id: String, selected: bool, on_press: Callable) -> Control:
	var skill: Dictionary = DataLoader.get_skill(skill_id)
	var level: int = PlayerData.get_level(skill_id)
	var xp: float = PlayerData.get_xp(skill_id)
	var row := Button.new()
	row.toggle_mode = false
	row.custom_minimum_size = Vector2(0, UITokens.H_ROW + 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_stylebox_override("normal", UIStyle.surface_box("raised" if selected else "row"))
	row.add_theme_stylebox_override("hover", UIStyle.surface_box("raised"))
	row.add_theme_stylebox_override("pressed", UIStyle.surface_box("raised", true))
	row.add_theme_stylebox_override("focus", UIStyle.surface_box("raised", true))
	if selected:
		row.add_theme_stylebox_override("normal", UIStyle.surface_box("raised", true))
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", UITokens.SP_4)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = UITokens.SP_4
	content.offset_right = -UITokens.SP_4
	var icon := TextureRect.new()
	icon.texture = AssetRegistry.skill_icon(skill_id)
	icon.custom_minimum_size = Vector2(UITokens.ICON_SM, UITokens.ICON_SM)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(icon)
	var col := UIStyle.vbox(UITokens.SP_1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := UIStyle.label(skill.get("name", skill_id), false, UITokens.FONT_SMALL)
	col.add_child(name_label)
	col.add_child(progress_bar(XPTable.level_progress(xp, level), 1.0,
		UITokens.GOLD if str(skill.get("category", "")) == "combat" else UITokens.TEAL, "", 5))
	content.add_child(col)
	var lvl := UIStyle.label(str(level), false, UITokens.FONT_BODY)
	lvl.add_theme_color_override("font_color", UITokens.TEXT_STRONG)
	lvl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(lvl)
	row.add_child(content)
	row.pressed.connect(on_press)
	row.tooltip_text = "%s — level %d\nXP %s / %s" % [
		skill.get("name", skill_id), level,
		UIStyle.fmt_exact(xp), UIStyle.fmt_exact(float(XPTable.xp_for_level(mini(level + 1, XPTable.MAX_LEVEL))))]
	return row

## An action/recipe row. Shows level requirement, mastery, and why it might be locked.
static func activity_row(skill_id: String, action: Dictionary, selected: bool,
		on_press: Callable) -> Control:
	var action_id: String = str(action.get("id", ""))
	var level: int = PlayerData.get_level(skill_id)
	var req: int = int(action.get("level_required", 1))
	var unlocked: bool = level >= req
	var mastery: int = MasteryManager.get_level(skill_id, action_id)
	var card := VBoxContainer.new()
	card.set_meta("widget", "action_card")
	card.add_theme_constant_override("separation", UITokens.SP_1)
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 60)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.disabled = not unlocked
	row.add_theme_stylebox_override("normal", UIStyle.surface_box("raised" if selected else "row"))
	row.add_theme_stylebox_override("hover", UIStyle.surface_box("raised"))
	row.add_theme_stylebox_override("pressed", UIStyle.surface_box("raised", true))
	row.add_theme_stylebox_override("focus", UIStyle.surface_box("raised", true))
	row.add_theme_stylebox_override("disabled", UIStyle.surface_box("row"))
	if selected:
		row.add_theme_stylebox_override("normal", UIStyle.surface_box("raised", true))
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", UITokens.SP_4)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = UITokens.SP_4
	content.offset_right = -UITokens.SP_4
	var outputs: Dictionary = action.get("output_items", {})
	var preview := UIStyle.icon_texture("skills", skill_id)
	if skill_id == "inscription" and action.has("research_unlock"):
		preview.texture = AssetRegistry.item_icon("scribe_" + str(action.research_unlock) + "_inked")
	elif action.get("icon_activity", false):
		preview.texture = AssetRegistry.icon(skill_id, action_id)
	elif action.has("icon_obstacle"):
		preview.texture = AssetRegistry.icon("obstacles", str(action.icon_obstacle))
	elif action.has("icon_item"):
		preview.texture = AssetRegistry.item_icon(str(action.icon_item))
	elif not outputs.is_empty():
		preview.texture = AssetRegistry.item_icon(str(outputs.keys()[0]))
	if action.has("icon_tint"):
		var material := ShaderMaterial.new()
		# Create the shader on the UI thread. Preloading it while the splash
		# loads MainUI on a worker leaves a RefCounted alive at shutdown.
		material.shader = load("res://assets/shaders/stardust_tint.gdshader")
		material.set_shader_parameter("dust_color", Color(str(action.icon_tint)))
		preview.material = material
	preview.custom_minimum_size = Vector2(40, 40)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.modulate.a = 1.0 if unlocked else 0.4
	content.add_child(preview)
	var name_label := UIStyle.label(str(action.get("name", action_id)), false, UITokens.FONT_SMALL)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not unlocked:
		name_label.add_theme_color_override("font_color", UITokens.DISABLED)
	content.add_child(name_label)
	if not unlocked:
		var lock := badge("Lv %d" % req, UITokens.AMBER, "Requires %s %d — you are %d" % [
			DataLoader.get_skill(skill_id).get("name", skill_id), req, level])
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(lock)
	var estimate: Dictionary = ActionEstimates.for_action(skill_id, action_id)
	var interval: float = float(estimate.get("effective_interval", action.get("base_interval", 3.0)))
	# What it makes, as a slot (the first output), then time and XP as chips.
	if not outputs.is_empty():
		var out_id: String = str(outputs.keys()[0])
		var out_slot: Control = item_slot(out_id, int(outputs[out_id]))
		out_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		out_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		content.add_child(out_slot)
	var numbers := UIStyle.vbox(UITokens.SP_1)
	numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	numbers.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	numbers.add_child(stat_chip("status", "action_time", "%.1fs" % interval, "Time per action"))
	numbers.add_child(stat_chip("skills", skill_id, "≈ %s XP/h" % UIStyle.fmt(float(estimate.get("xp_per_hour", 0))),
		"Projected XP per hour", UITokens.TEAL))
	for chip in numbers.get_children():
		(chip as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(numbers)
	row.add_child(content)
	row.custom_minimum_size = Vector2(0, 64)
	row.pressed.connect(func(): on_press.call(action_id))
	var tips: Array[String] = [str(action.get("name", action_id))]
	if str(action.get("description", "")) != "":
		tips.append(str(action["description"]))
	tips.append(ActionEstimates.summary_line(skill_id, action_id))
	tips.append("Expected respawn %.2fs + failure stun %.2fs per attempt" % [float(estimate.get("node_overhead", 0)), float(estimate.get("stun_overhead", 0))])
	if not estimate.get("next_unlock", {}).is_empty(): tips.append("Next unlock: %s · %s" % [str(estimate.next_unlock.name), UIStyle.fmt_duration(float(estimate.next_unlock.seconds))])
	if not (action.get("input_items", {}) as Dictionary).is_empty():
		tips.append("Consumes: " + _item_list(action["input_items"]))
	if not (action.get("output_items", {}) as Dictionary).is_empty():
		tips.append("Produces: " + _item_list(action["output_items"]))
	if not (action.get("pickpocket_loot", []) as Array).is_empty():
		var loot_names: Array[String] = []
		for drop in (action.get("pickpocket_loot", []) as Array):
			loot_names.append("%s %.1f%%" % [
				str(DataLoader.get_item(str(drop.get("item_id", ""))).get("name", drop.get("item_id", ""))),
				float(drop.get("chance", 0.0)) * 100.0])
		tips.append("Pickpocket pool (one item per success): " + ", ".join(loot_names))
	if not (action.get("secondary_outputs", []) as Array).is_empty():
		var sec_parts: Array[String] = []
		for sec in action["secondary_outputs"]:
			if typeof(sec) == TYPE_DICTIONARY:
				sec_parts.append("%s (%.2f%%)" % [
					DataLoader.get_item(str(sec.get("item_id", ""))).get("name", "?"),
					float(sec.get("chance", 0.0)) * 100.0])
		tips.append("Bonus drops · " + ", ".join(sec_parts))
	if typeof(action.get("ward", null)) == TYPE_DICTIONARY:
		var ward: Dictionary = action["ward"]
		tips.append("Ward: %s · each cast adds %s, holds up to %s" % [
			UIStyle.describe_modifier_table(ward.get("mods", {})),
			UIStyle.fmt_duration(float(ward.get("seconds", 0))),
			UIStyle.fmt_duration(float(ward.get("max_seconds", 0)))])
	if float(action.get("gp_reward", 0)) > 0:
		tips.append("Pays %s gold per cast" % UIStyle.fmt(float(action["gp_reward"])))
	if not unlocked:
		tips.append("LOCKED — requires %s %d" % [DataLoader.get_skill(skill_id).get("name", skill_id), req])
	row.tooltip_text = "\n".join(tips)
	card.add_child(row)
	card.add_child(mastery_progress(skill_id, action_id))
	return card

static func _item_list(items: Dictionary) -> String:
	var parts: Array[String] = []
	for item_id in items.keys():
		parts.append("%s ×%s" % [DataLoader.get_item(str(item_id)).get("name", item_id), UIStyle.fmt_exact(float(items[item_id]))])
	return ", ".join(parts)

# =========================================================================
#  Tabs, search, empty states
# =========================================================================

## Segmented tab strip. Returns {root, buttons} so the caller can drive selection.
static func tab_strip(labels: Array, on_select: Callable, selected_index := 0) -> Dictionary:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", UITokens.SP_2)
	var buttons: Array[Button] = []
	for i in range(labels.size()):
		var b := Button.new()
		b.text = str(labels[i])
		b.toggle_mode = true
		b.button_pressed = i == selected_index
		b.custom_minimum_size = Vector2(0, UITokens.H_CONTROL)
		b.add_theme_font_size_override("font_size", UITokens.FONT_SMALL)
		var idx: int = i
		b.pressed.connect(func(): on_select.call(idx))
		buttons.append(b)
		root.add_child(b)
	root.set_meta("buttons", buttons)
	return {"root": root, "buttons": buttons}

## Same contract as tab_strip, but the strip WRAPS. A fixed HBox is fine for four or five tabs and
## catastrophic for thirty: it sums every tab's minimum width into the panel's minimum, which is
## exactly how a narrow window ends up with a horizontal scrollbar.
static func tab_flow(labels: Array, on_select: Callable, selected_index := 0) -> Dictionary:
	var root := HFlowContainer.new()
	root.add_theme_constant_override("h_separation", UITokens.SP_2)
	root.add_theme_constant_override("v_separation", UITokens.SP_2)
	var buttons: Array[Button] = []
	for i in range(labels.size()):
		var b := Button.new()
		b.text = str(labels[i])
		b.toggle_mode = true
		b.button_pressed = i == selected_index
		b.custom_minimum_size = Vector2(0, UITokens.H_CONTROL)
		b.add_theme_font_size_override("font_size", UITokens.FONT_SMALL)
		var idx: int = i
		b.pressed.connect(func(): on_select.call(idx))
		buttons.append(b)
		root.add_child(b)
	root.set_meta("buttons", buttons)
	return {"root": root, "buttons": buttons}

## `width` is a preferred width, not a floor: a search field that cannot shrink is what forces a
## panel to overflow a narrow window.
static func search_bar(placeholder: String, on_change: Callable, width := 220) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.custom_minimum_size = Vector2(mini(width, MIN_CONTROL_W), UITokens.H_CONTROL)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(on_change)
	le.tooltip_text = placeholder
	return le

static func option_menu(options: Array, on_select: Callable, selected := 0) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(MIN_CONTROL_W, UITokens.H_CONTROL)
	# Long option names must not dictate the width of the screen that contains them.
	ob.clip_text = true
	ob.fit_to_longest_item = false
	for o in options:
		ob.add_item(str(o))
	ob.selected = clampi(selected, 0, maxi(0, options.size() - 1))
	ob.item_selected.connect(on_select)
	return ob

## A MenuButton whose popup reports an id every time it is chosen — unlike an OptionButton,
## the same entry can be picked repeatedly ("Sell 1" five times in a row must work).
static func quantity_menu(entries: Array, on_id: Callable, tooltip := "") -> MenuButton:
	var mb := MenuButton.new()
	mb.text = str(entries[0].get("label", "Choose…")) if not entries.is_empty() else "Choose…"
	mb.flat = false
	mb.custom_minimum_size = Vector2(112, UITokens.H_CONTROL - 6)
	mb.add_theme_font_size_override("font_size", UITokens.FONT_SMALL)
	mb.tooltip_text = tooltip
	var popup := mb.get_popup()
	popup.clear()
	for i in range(entries.size()):
		popup.add_item(str(entries[i].get("label", "?")), i)
		if entries[i].has("tooltip"):
			popup.set_item_tooltip(i, str(entries[i]["tooltip"]))
	popup.id_pressed.connect(func(id: int): on_id.call(id))
	return mb

static func empty_state(title: String, body: String, action_text := "",
		action: Callable = Callable()) -> Control:
	var box := UIStyle.vbox(UITokens.SP_4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(UIStyle.spacer())
	var t := UIStyle.label(title, true, UITokens.FONT_SUBHEAD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	if body != "":
		var b := UIStyle.label(body, true, UITokens.FONT_SMALL)
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(b)
	if action_text != "" and action.is_valid():
		var btn := UIStyle.primary_button(action_text)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		btn.pressed.connect(action)
		box.add_child(btn)
	box.add_child(UIStyle.spacer())
	return box

## Detach a cached widget from wherever it currently sits so it can be re-seated safely.
## A panel that keeps a widget in a member (the bounded event log) rebuilds its box with a clear
## that frees every child: without this, the clear destroys the cached widget, and a later
## add_child fails because the widget is still parented to the box that is being torn down.
static func detach(node: Node) -> void:
	if node != null and node.get_parent() != null:
		node.get_parent().remove_child(node)

## Bounded event log. The UI never keeps an unbounded list in memory.
static func event_log(max_lines := 60) -> Dictionary:
	var box := UIStyle.vbox(UITokens.SP_2)
	var lines: Array[String] = []
	var label := UIStyle.label("", true, UITokens.FONT_SMALL)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)
	var api := {
		"root": box,
		"push": func(text: String):
			lines.insert(0, text)
			while lines.size() > max_lines:
				lines.pop_back()
			label.text = "\n".join(lines),
		"clear": func():
			lines.clear()
			label.text = "",
	}
	return api

## Compact number cards that wrap instead of forcing narrow screens wider.
static func stat_card(caption: String, value: String, color: Color = UITokens.GOLD) -> Control:
	var card := UIStyle.card()
	card.custom_minimum_size = Vector2(148, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UIStyle.vbox(UITokens.SP_2)
	card.add_child(col)
	var number := UIStyle.colored_label(value, color, UITokens.FONT_HEAD)
	number.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(number)
	col.add_child(UIStyle.label(caption, true, UITokens.FONT_MICRO))
	return card

static func item_rewards(items: Dictionary) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UITokens.SP_4)
	flow.add_theme_constant_override("v_separation", UITokens.SP_3)
	for item_id in items:
		var chip := UIStyle.card()
		var row := UIStyle.hbox()
		chip.add_child(row)
		row.add_child(item_icon(str(item_id), 40))
		row.add_child(UIStyle.colored_label("×%s" % UIStyle.fmt_exact(float(items[item_id])), UITokens.GOLD_BRIGHT))
		chip.tooltip_text = item_tooltip(str(item_id))
		flow.add_child(chip)
	return flow

static func mastery_progress(skill_id: String, action_id: String) -> Control:
	var readout = preload("res://scripts/ui/ActivityMastery.gd").new()
	readout.configure(skill_id, action_id)
	return readout
