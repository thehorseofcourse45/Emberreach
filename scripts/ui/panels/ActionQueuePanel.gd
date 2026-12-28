extends VBoxContainer
## ActionQueuePanel — the "set it and forget it" surface for the FIFO planner.
##
## This is a thin adapter: it builds controls and renders ActionQueueManager's state. Every rule
## (ordering, target conditions, the combat gate) lives in the manager, so the planner behaves the
## same whether it is driven from here, from a save load, or from an offline slice.

signal navigated(route: Dictionary)
signal context_changed(ctx: Dictionary)

var _header: VBoxContainer
var _steps_box: VBoxContainer
var _status_box: VBoxContainer
var _add_box: VBoxContainer
var _queue: VBoxContainer
var _plan_box: VBoxContainer
var _plan_goal: Dictionary = {}
var _plan_choices: Dictionary = {}
var _plan: Dictionary = {}
var _saved_box: VBoxContainer
var _saved_name: LineEdit
var _saved_edit: Dictionary = {}
var _saved_index: int = -1

var _skill_picker: OptionButton
var _action_picker: OptionButton
var _item_picker: OptionButton
var _quantity: LineEdit
var _auto_gather: CheckBox
var _combat_refill: CheckBox
var _target_hint: Label
var _place_picker: OptionButton
var _kind_toggle: Button
var _skill_row: HFlowContainer
var _target_row: HFlowContainer
var _place_row: HFlowContainer
var _order_row: HFlowContainer
var _order_mode: OptionButton
var _hunt_item: OptionButton
var _hunt_quantity: LineEdit
var _food_reserve: LineEdit
var _showing_combat: bool = false

const QUANTITY_PRESETS: Array[int] = [1, 100, 1000, 5000]
## `var`, not `const`: the place list is rebuilt every time the picker is filled, and a const
## array is read-only in Godot 4.
var _places: Array[Dictionary] = []

func _ready() -> void:
	add_theme_constant_override("separation", UITokens.SP_6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build()
	EventBus.state_refreshed.connect(refresh)
	ActionQueueManager.queue_changed.connect(refresh)
	ActionQueueManager.queue_paused.connect(func(reason: String): _on_paused(reason))
	ActionQueueManager.saved_plans_changed.connect(func():
		_saved_index = -1; _saved_edit.clear(); _render_saved())
	refresh()

func focus_route(route: Dictionary) -> void:
	if str(route.get("screen", "")) == Screens.ACTION_QUEUE:
		if route.get("plan_goal", {}) is Dictionary and not (route.get("plan_goal", {}) as Dictionary).is_empty():
			_plan_goal = (route["plan_goal"] as Dictionary).duplicate(true)
			_plan_choices.clear()
			_recalculate_plan()
		refresh()

func detail_context() -> Dictionary:
	var step: Dictionary = ActionQueueManager.current_step()
	if step.is_empty():
		return {"kind": "text", "title": "Action queue",
			"body": "Nothing is running. Add a step, then press Start to hand the activity slot to the queue."}
	return {"kind": "text", "title": "Current step",
		"body": "%s — %s" % [ActionQueueManager.step_label(step), _status_sentence()]}

# =========================================================================
#  Build
# =========================================================================

func _build() -> void:
	var intro := UIStyle.card()
	add_child(intro)
	var intro_col := UIStyle.vbox(UITokens.SP_2)
	intro.add_child(intro_col)
	intro_col.add_child(UIStyle.title("ACTION QUEUE", UITokens.FONT_SUBHEAD))
	var blurb := UIStyle.label(
		"Queue steps in order. Select Auto-gather on supported recipes to replenish ingredients while you play or while away.",
		true, UITokens.FONT_SMALL)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_col.add_child(blurb)
	_plan_box = UIStyle.vbox(UITokens.SP_3)
	add_child(_plan_box)
	_saved_box = UIStyle.vbox(UITokens.SP_3)
	add_child(_saved_box)
	_render_saved()

	_add_box = UIStyle.vbox(UITokens.SP_4)
	add_child(_add_box)
	_build_add_controls()

	_header = UIStyle.vbox(UITokens.SP_4)
	add_child(_header)
	_status_box = UIStyle.vbox(UITokens.SP_3)
	_header.add_child(_status_box)
	_steps_box = UIStyle.vbox(UITokens.SP_3)
	_header.add_child(_steps_box)
	_build_control_row()

	_queue = UIStyle.vbox(UITokens.SP_6)
	add_child(_queue)

func _render_saved() -> void:
	UIPanelClear(_saved_box)
	var box := UIStyle.section("Saved queue plans", "Save the whole current queue, including completed steps. Item targets are total storage quantities, not additional amounts.")
	_saved_box.add_child(box)
	var save_row := HFlowContainer.new()
	box.add_child(save_row)
	_saved_name = LineEdit.new()
	_saved_name.placeholder_text = "Plan name"
	_saved_name.max_length = 48
	_saved_name.custom_minimum_size.x = 150
	save_row.add_child(_saved_name)
	var save_current := UIStyle.button("Save current queue")
	save_current.pressed.connect(func():
		var name := _saved_name.text.strip_edges()
		if name == "" or ActionQueueManager.steps.is_empty():
			EventBus.notify("Enter a name and add queue steps first.", "warn")
			return
		for plan in ActionQueueManager.saved_plans:
			if str(plan.name).to_lower() == name.to_lower():
				EventBus.notify("A plan already has that name.", "warn")
				return
		var template := ActionQueueManager.steps.duplicate(true)
		for entry in template:
			entry.erase("completed")
			entry.erase("refill")
		ActionQueueManager.saved_plans.append({"name": name, "steps": template})
		_persist_saved()
		EventBus.notify("Saved queue plan \"%s\"." % name, "success")
		_render_saved())
	save_row.add_child(save_current)
	for i in range(ActionQueueManager.saved_plans.size()):
		var index: int = i
		var plan: Dictionary = ActionQueueManager.saved_plans[index]
		var row := HFlowContainer.new()
		box.add_child(row)
		row.add_child(UIStyle.label("%s · %d steps" % [str(plan.name), (plan.steps as Array).size()], true, UITokens.FONT_SMALL))
		var review := UIStyle.mini_button("Review / edit")
		review.pressed.connect(func():
			_saved_index = index
			_saved_edit = plan.duplicate(true)
			_render_saved())
		row.add_child(review)
	if _saved_index < 0 or _saved_edit.is_empty(): return
	var editor := UIStyle.section("Review saved plan", "Changes stay in this preview until you save them. Appending does not start the queue; a running queue can reach appended steps.")
	box.add_child(editor)
	var name_edit := LineEdit.new()
	name_edit.max_length = 48
	name_edit.text = str(_saved_edit.name)
	name_edit.text_changed.connect(func(value): _saved_edit.name = value)
	editor.add_child(name_edit)
	var draft: Array = _saved_edit.steps
	var invalid := false
	for i in range(draft.size()):
		var index: int = i
		if not draft[index] is Dictionary:
			invalid = true
			var bad := UIStyle.mini_button("Remove malformed step")
			bad.pressed.connect(func(): draft.remove_at(index); _render_saved())
			editor.add_child(bad)
			continue
		var step: Dictionary = draft[index]
		var valid: bool = _valid_saved_step(step)
		if not valid: invalid = true
		var row := UIStyle.vbox(UITokens.SP_2)
		editor.add_child(row)
		var label := UIStyle.label("%d. %s" % [index + 1, ActionQueueManager.step_label(step) if valid else "Unavailable step: " + str(step.get("action_id", step.get("kind", "unknown")))], true, UITokens.FONT_SMALL)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		if valid and str(step.get("kind", "")) == "skill":
			var gate: Dictionary = SkillManager.check_action(str(step.skill_id), str(step.action_id))
			if not bool(gate.get("ok", false)) and not (step.get("auto_gather", false) and gate.get("reason") == "materials"):
				var warning := UIStyle.colored_label("Currently unavailable: " + str(gate.get("detail", "check requirements")), UITokens.AMBER, UITokens.FONT_SMALL)
				warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				row.add_child(warning)
		var controls := HFlowContainer.new()
		row.add_child(controls)
		if str(step.get("kind", "")) == "skill":
			controls.add_child(UIStyle.label("Target (0 = continuous)" if step.get("auto_gather", false) else "Stop at (0 = all)", true, UITokens.FONT_SMALL))
			var target := SpinBox.new()
			target.min_value = 0
			target.max_value = 1000000
			target.value = int(step.get("target_quantity", 0))
			target.value_changed.connect(func(value): step.target_quantity = int(value))
			controls.add_child(target)
		var up := UIStyle.mini_button("Up")
		up.disabled = index == 0
		up.pressed.connect(func(): draft[index] = draft[index - 1]; draft[index - 1] = step; _render_saved())
		controls.add_child(up)
		var down := UIStyle.mini_button("Down")
		down.disabled = index == draft.size() - 1
		down.pressed.connect(func(): draft[index] = draft[index + 1]; draft[index + 1] = step; _render_saved())
		controls.add_child(down)
		var remove := UIStyle.mini_button("Remove")
		remove.pressed.connect(func(): draft.remove_at(index); _render_saved())
		controls.add_child(remove)
	var buttons := HFlowContainer.new()
	editor.add_child(buttons)
	var save_edits := UIStyle.button("Save edits")
	save_edits.pressed.connect(func():
		var name := str(_saved_edit.name).strip_edges()
		if name == "" or draft.is_empty():
			EventBus.notify("Enter a name and keep at least one step.", "warn"); return
		for i in range(ActionQueueManager.saved_plans.size()):
			if i != _saved_index and str(ActionQueueManager.saved_plans[i].name).to_lower() == name.to_lower():
				EventBus.notify("A plan already has that name.", "warn"); return
		_saved_edit.name = name
		ActionQueueManager.saved_plans[_saved_index] = _saved_edit.duplicate(true)
		_persist_saved(); _render_saved())
	buttons.add_child(save_edits)
	var append := UIStyle.primary_button("Add reviewed steps")
	append.disabled = invalid or draft.is_empty()
	append.pressed.connect(func(): _append_saved(draft))
	buttons.add_child(append)
	var close := UIStyle.button("Close review")
	close.pressed.connect(func(): _saved_index = -1; _saved_edit.clear(); _render_saved())
	buttons.add_child(close)
	var delete := UIStyle.button("Delete plan")
	delete.pressed.connect(func():
		if delete.text != "Confirm delete":
			delete.text = "Confirm delete"; return
		ActionQueueManager.saved_plans.remove_at(_saved_index)
		_saved_index = -1; _saved_edit.clear(); _persist_saved(); _render_saved())
	buttons.add_child(delete)

func _persist_saved() -> void:
	if not SaveManager.save_game():
		EventBus.notify("Could not save the plan to disk; it remains in memory.", "warn")

func _valid_saved_step(step: Variant) -> bool:
	if not step is Dictionary: return false
	if str(step.get("kind", "")) == "skill":
		return not DataLoader.get_action(str(step.get("skill_id", "")), str(step.get("action_id", ""))).is_empty() and DataLoader.items.has(str(step.get("target_item_id", "")))
	if str(step.get("kind", "")) == "combat":
		var ctx: Variant = step.get("context", {})
		return ctx is Dictionary and ctx.get("monsters", null) is Array and ActionQueueManager._valid_combat_context(ctx)
	return false

func _append_saved(draft: Array) -> void:
	for step in draft:
		if not _valid_saved_step(step):
			EventBus.notify("A step is unavailable; the queue was not changed.", "warn"); return
	var added: Array[String] = []
	for step in draft:
		var created: Dictionary = {}
		if str(step.kind) == "skill":
			created = ActionQueueManager.add_skill_step(str(step.skill_id), str(step.action_id), str(step.target_item_id), int(step.target_quantity), bool(step.get("auto_gather", false)), bool(step.get("combat_refill", false)))
		else:
			created = ActionQueueManager.add_combat_step(step.context, str(step.get("attack_style", "")), str(step.get("melee_style", "")), step.get("order", {}))
		if created.is_empty():
			for id in added: ActionQueueManager.remove_step(id)
			EventBus.notify("The plan could not be added; the queue was left unchanged.", "warn"); return
		added.append(str(created.id))
	_saved_index = -1
	_saved_edit.clear()
	_render_saved()
	EventBus.notify("Added %d reviewed steps to the queue." % added.size(), "success")

func _recalculate_plan() -> void:
	_plan = preload("res://scripts/core/GoalQueuePlanner.gd").build(_plan_goal, _plan_choices)
	_render_plan()

func _render_plan() -> void:
	UIPanelClear(_plan_box)
	if _plan_goal.is_empty(): return
	var box := UIStyle.section("Review queue plan", "Targets count storage and overflow, not equipped items. Clear overflow and keep storage space free. Editing or reordering steps does not recalculate inputs. Changing quantity or source rebuilds the draft.")
	_plan_box.add_child(box)
	if ActionQueueManager.enabled:
		box.add_child(UIStyle.colored_label("The queue is running: appended steps will run when reached.", UITokens.AMBER, UITokens.FONT_SMALL))
	if _plan.has("target"):
		var target_row := HFlowContainer.new()
		box.add_child(target_row)
		target_row.add_child(UIStyle.label("Desired total: " + str(DataLoader.get_item(str(_plan.target_item)).get("name", _plan.target_item)), true, UITokens.FONT_SMALL))
		var target_quantity := SpinBox.new()
		target_quantity.min_value = 1
		target_quantity.max_value = 1000000
		target_quantity.value = int(_plan.target)
		target_quantity.value_changed.connect(func(value):
			_plan_goal["target_quantity"] = int(value)
			_recalculate_plan())
		target_row.add_child(target_quantity)
	for warning in _plan.get("warnings", []):
		var text := UIStyle.colored_label(str(warning), UITokens.AMBER, UITokens.FONT_SMALL)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(text)
	for problem in _plan.get("errors", []):
		var text := UIStyle.colored_label(str(problem), UITokens.RED, UITokens.FONT_SMALL)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(text)
	var steps: Array = _plan.get("steps", [])
	if steps.is_empty() and (_plan.get("errors", []) as Array).is_empty():
		box.add_child(UIStyle.label("The target is already held.", true, UITokens.FONT_SMALL))
	for i in range(steps.size()):
		var index: int = i
		var step: Dictionary = steps[index]
		var row := UIStyle.vbox(UITokens.SP_2)
		box.add_child(row)
		var item_id: String = str(step.item_id)
		var item_name: String = str(DataLoader.get_item(item_id).get("name", item_id))
		row.add_child(UIStyle.label("%d. %s · target %s" % [index + 1, DataLoader.get_action(str(step.skill_id), str(step.action_id)).get("name", step.action_id), item_name], false, UITokens.FONT_SMALL))
		var options: Array = (_plan.get("choices", {}) as Dictionary).get(item_id, [])
		var fixed_recipe: bool = str(_plan_goal.get("kind", "")) == "recipe" and str(step.skill_id) + ":" + str(step.action_id) == str(_plan_goal.get("id", ""))
		if options.size() > 1 and not fixed_recipe:
			var picker := OptionButton.new()
			picker.clip_text = true
			picker.fit_to_longest_item = false
			for j in range(options.size()):
				var option: Dictionary = options[j]
				picker.add_item("%s · %s%s" % [DataLoader.get_skill(str(option.skill_id)).get("name", option.skill_id), option.action.get("name", option.action_id), " (random)" if bool(option.get("byproduct", false)) else ""])
				if str(option.skill_id) == str(step.skill_id) and str(option.action_id) == str(step.action_id): picker.select(j)
			picker.item_selected.connect(func(selected):
				var option: Dictionary = options[selected]
				_plan_choices[item_id] = str(option.skill_id) + ":" + str(option.action_id)
				_recalculate_plan())
			row.add_child(picker)
		var other_sources: Array = []
		for source in Goals.sources_for_item(item_id):
			var route: Dictionary = source.get("route", {})
			if not route.is_empty() and str(route.get("screen", "")) not in ["skill", "skills"]:
				other_sources.append(source)
		if not other_sources.is_empty():
			var source_names: Array[String] = []
			for source in other_sources.slice(0, 2): source_names.append(str(source.label))
			var other := UIStyle.label("Other sources: " + ", ".join(source_names) + ". Obtain these separately; the plan queues skill actions only.", true, UITokens.FONT_MICRO)
			other.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.add_child(other)
			var inspect := UIStyle.mini_button("View item sources")
			inspect.pressed.connect(func(): context_changed.emit({"kind": "item", "item_id": item_id}))
			row.add_child(inspect)
		var controls := HFlowContainer.new()
		controls.add_theme_constant_override("h_separation", UITokens.SP_2)
		controls.add_theme_constant_override("v_separation", UITokens.SP_2)
		row.add_child(controls)
		controls.add_child(UIStyle.label("Stop at", true, UITokens.FONT_SMALL))
		var quantity := SpinBox.new()
		quantity.min_value = 1
		quantity.max_value = 1000000
		quantity.value = int(step.target)
		quantity.value_changed.connect(func(value): step.target = int(value))
		controls.add_child(quantity)
		var up := UIStyle.mini_button("Up")
		up.disabled = index == 0
		up.pressed.connect(func():
			steps[index] = steps[index - 1]
			steps[index - 1] = step
			_render_plan())
		controls.add_child(up)
		var down := UIStyle.mini_button("Down")
		down.disabled = index == steps.size() - 1
		down.pressed.connect(func():
			steps[index] = steps[index + 1]
			steps[index + 1] = step
			_render_plan())
		controls.add_child(down)
		var remove := UIStyle.mini_button("Remove")
		remove.pressed.connect(func(): steps.remove_at(index); _render_plan())
		controls.add_child(remove)
	var buttons := HFlowContainer.new()
	box.add_child(buttons)
	var add := UIStyle.primary_button("Add reviewed steps", "Append this draft to the existing queue without starting it")
	add.disabled = steps.is_empty() or not (_plan.get("errors", []) as Array).is_empty()
	add.pressed.connect(func(): _append_plan())
	buttons.add_child(add)
	var cancel := UIStyle.button("Discard preview")
	cancel.pressed.connect(func(): _plan_goal.clear(); _render_plan())
	buttons.add_child(cancel)

func _append_plan() -> void:
	var added: Array[String] = []
	for step in _plan.get("steps", []):
		var created: Dictionary = ActionQueueManager.add_skill_step(str(step.skill_id), str(step.action_id), str(step.item_id), int(step.target))
		if created.is_empty():
			for id in added: ActionQueueManager.remove_step(id)
			EventBus.notify("The plan could not be added; the queue was left unchanged.", "warn")
			return
		added.append(str(created.id))
	_plan_goal.clear()
	_render_plan()
	EventBus.notify("Added %d reviewed steps to the queue." % added.size(), "success")

func _build_add_controls() -> void:
	UIPanelClear(_add_box)
	var card := UIStyle.card(true)
	_add_box.add_child(card)
	var col := UIStyle.vbox(UITokens.SP_3)
	card.add_child(col)
	col.add_child(UIStyle.section("Add a step"))

	_kind_toggle = UIStyle.mini_button("Step type: Skill", "Switch between a skill step and a combat step")
	_kind_toggle.pressed.connect(_on_kind_toggled)
	col.add_child(_kind_toggle)

	# Skill controls.
	# Flow containers, not fixed rows: on a 420px window the controls wrap onto a second line
	# instead of forcing the panel wider than the window.
	_skill_row = _flow_row()
	col.add_child(_skill_row)
	var skill_row: HFlowContainer = _skill_row
	_skill_picker = OptionButton.new()
	_skill_picker.custom_minimum_size = Vector2(0, UITokens.H_HEADER + 8)
	_skill_picker.clip_text = true
	_skill_picker.fit_to_longest_item = false
	_skill_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skill_picker.item_selected.connect(func(_i): _fill_actions())
	skill_row.add_child(_skill_picker)
	_action_picker = OptionButton.new()
	_action_picker.custom_minimum_size = Vector2(0, UITokens.H_HEADER + 8)
	_action_picker.clip_text = true
	_action_picker.fit_to_longest_item = false
	_action_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_picker.item_selected.connect(func(_i): _fill_items())
	skill_row.add_child(_action_picker)
	var add_skill := UIStyle.primary_button("Add skill step", "Append this step to the end of the queue")
	add_skill.pressed.connect(_on_add_skill)
	skill_row.add_child(add_skill)

	var target_row := _flow_row()
	col.add_child(target_row)
	_target_row = target_row
	target_row.add_child(UIStyle.label("Stop when", true, UITokens.FONT_SMALL))
	_item_picker = OptionButton.new()
	_item_picker.custom_minimum_size = Vector2(0, UITokens.H_HEADER + 8)
	_item_picker.clip_text = true
	_item_picker.fit_to_longest_item = false
	_item_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_picker.item_selected.connect(func(_i): _refresh_target_hint())
	target_row.add_child(_item_picker)
	_quantity = LineEdit.new()
	_quantity.placeholder_text = "0 = all"
	_quantity.custom_minimum_size = Vector2(84, UITokens.H_HEADER + 8)
	_quantity.tooltip_text = "Stop once you own this many. 0 means burn the whole stack."
	target_row.add_child(_quantity)
	for preset in QUANTITY_PRESETS:
		var chip := UIStyle.mini_button(UIStyle.fmt_exact(float(preset)))
		chip.pressed.connect(func(): _quantity.text = str(preset))
		target_row.add_child(chip)
	_auto_gather = CheckBox.new()
	_auto_gather.text = "Auto-gather"
	_auto_gather.toggled.connect(func(_on): _refresh_target_hint())
	target_row.add_child(_auto_gather)
	_combat_refill = CheckBox.new()
	_combat_refill.text = "Combat drops"
	_combat_refill.tooltip_text = "Allow combat with your current loadout to replenish ingredients. Stops at five usable food or on defeat."
	_combat_refill.toggled.connect(func(_on): _refresh_target_hint())
	target_row.add_child(_combat_refill)
	_target_hint = UIStyle.label("", true, UITokens.FONT_MICRO)
	_target_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_target_hint.custom_minimum_size.x = 200
	target_row.add_child(_target_hint)

	# Combat controls.
	var place_row := _flow_row()
	col.add_child(place_row)
	_place_row = place_row
	place_row.add_child(UIStyle.label("Fight in", true, UITokens.FONT_SMALL))
	_place_picker = OptionButton.new()
	_place_picker.custom_minimum_size = Vector2(0, UITokens.H_HEADER + 8)
	_place_picker.clip_text = true
	_place_picker.fit_to_longest_item = false
	_place_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place_row.add_child(_place_picker)
	var add_combat := UIStyle.button("Add combat step", "Append a fight step to the end of the queue")
	add_combat.pressed.connect(_on_add_combat)
	var order_row := _flow_row()
	col.add_child(order_row)
	_order_row = order_row
	_order_mode = OptionButton.new()
	order_row.add_child(_order_mode)
	_hunt_item = OptionButton.new()
	_hunt_item.fit_to_longest_item = false
	_hunt_item.custom_minimum_size.x = 160
	order_row.add_child(_hunt_item)
	_hunt_quantity = LineEdit.new()
	_hunt_quantity.placeholder_text = "Total owned"
	_hunt_quantity.text = "1"
	_hunt_quantity.custom_minimum_size.x = 90
	order_row.add_child(_hunt_quantity)
	_food_reserve = LineEdit.new()
	_food_reserve.placeholder_text = "Food reserve"
	_food_reserve.text = "10"
	_food_reserve.tooltip_text = "Stop combat at this many usable food. 0 disables the reserve."
	_food_reserve.custom_minimum_size.x = 95
	order_row.add_child(_food_reserve)
	order_row.add_child(add_combat)
	_place_picker.item_selected.connect(func(_index): _fill_combat_orders())
	_order_mode.item_selected.connect(func(_index): _update_order_fields())

	_fill_skills()
	_fill_places()
	_showing_combat = false
	_apply_kind_visibility()

func _apply_kind_visibility() -> void:
	if _kind_toggle == null:
		return
	_kind_toggle.text = "Step type: Combat" if _showing_combat else "Step type: Skill"
	_skill_row.visible = not _showing_combat
	_target_row.visible = not _showing_combat
	_place_row.visible = _showing_combat
	_order_row.visible = _showing_combat

func _build_control_row() -> void:
	var card := UIStyle.card()
	_header.add_child(card)
	var row := _flow_row()
	card.add_child(row)
	var start := UIStyle.primary_button("Start", "Authorize combat orders and start the queue. Ordered fights can start during offline progress if offline combat is enabled.")
	start.pressed.connect(_on_start)
	row.add_child(start)
	var cont := UIStyle.button("Continue", "Resolve the current combat gate and move to the next step")
	cont.pressed.connect(func(): _on_continue())
	row.add_child(cont)
	var skip := UIStyle.button("Skip step", "Abandon the current step and move to the next one")
	skip.pressed.connect(_on_skip)
	row.add_child(skip)
	var pause := UIStyle.button("Pause", "Stop queue automation and keep the remaining steps")
	pause.pressed.connect(func():
		ActionQueueManager.pause("Paused by player")
		refresh())
	row.add_child(pause)
	var clear := UIStyle.button("Clear queue", "Remove every step and stop queue-owned activity")
	clear.pressed.connect(func():
		ActionQueueManager.clear()
		refresh())
	row.add_child(clear)

# =========================================================================
#  Refresh
# =========================================================================

func refresh() -> void:
	if not is_inside_tree():
		return
	_refresh_status()
	_refresh_steps()

func _refresh_status() -> void:
	UIPanelClear(_status_box)
	var status: String = ActionQueueManager.status
	var color: Color = UITokens.GOLD_BRIGHT
	match status:
		ActionQueueManager.STATUS_RUNNING: color = UITokens.GREEN
		ActionQueueManager.STATUS_COMBAT_WAITING: color = UITokens.AMBER
		ActionQueueManager.STATUS_PAUSED: color = UITokens.RED
		ActionQueueManager.STATUS_IDLE: color = UITokens.TEXT_MUTED
	var row := UIStyle.hbox(UITokens.SP_4)
	_status_box.add_child(row)
	var badge := Widgets.badge(status.replace("_", " ").capitalize(), color,
		"Queue state: idle, ready, running, paused or waiting on a combat decision")
	row.add_child(badge)
	row.add_child(UIStyle.label(_status_sentence(), false, UITokens.FONT_SMALL))
	if ActionQueueManager.last_error != "":
		# A deliberate pause is a note, not a failure — only true errors get the red.
		var is_error: bool = ActionQueueManager.status != ActionQueueManager.STATUS_PAUSED
		var tone: Color = UITokens.RED if is_error else UITokens.TEXT_MUTED
		var err := UIStyle.colored_label(ActionQueueManager.last_error, tone, UITokens.FONT_MICRO)
		err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status_box.add_child(err)

func _status_sentence() -> String:
	if ActionQueueManager.waiting_for_combat():
		return "Waiting to start the ordered fight." if not (ActionQueueManager.current_step().get("order", {}) as Dictionary).is_empty() else "Advance this fight with Continue or Skip."
	match ActionQueueManager.status:
		ActionQueueManager.STATUS_RUNNING:
			return "Running step %d of %d." % [ActionQueueManager.current_index + 1, ActionQueueManager.size()]
		ActionQueueManager.STATUS_READY:
			return "Ready — press Start to hand over the activity slot."
		ActionQueueManager.STATUS_PAUSED:
			if ActionQueueManager.current_step().get("auto_gather", false):
				return "Paused. Press Start to resume."
			return "Paused. Remaining steps are kept. Press Start to restart."
		ActionQueueManager.STATUS_COMBAT_WAITING:
			return "Waiting on a combat decision."
	if ActionQueueManager.is_empty():
		return "No steps queued."
	if not ActionQueueManager.has_pending_work():
		return "Every step is done. The activity slot is free."
	return "%d step(s) waiting." % (ActionQueueManager.size() - ActionQueueManager.current_index)

func _refresh_steps() -> void:
	UIPanelClear(_steps_box)
	var steps: Array = ActionQueueManager.steps
	if steps.is_empty():
		_steps_box.add_child(Widgets.empty_state("Nothing queued yet",
			"Add a skill step above, then press Start. The queue runs one step at a time and switches for you."))
		return
	for i in range(steps.size()):
		_steps_box.add_child(_step_row(i, steps[i]))
	var note := UIStyle.label("Stop conditions use owned stock; offline quantity targets can overshoot by up to one 30-second slice. Material exhaustion and one-shot research still stop immediately.", true, UITokens.FONT_MICRO)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_steps_box.add_child(note)

func _step_row(index: int, step: Dictionary) -> Control:
	var is_current: bool = index == ActionQueueManager.current_index and ActionQueueManager.enabled
	var is_next: bool = index == ActionQueueManager.current_index
	var card := UIStyle.card(is_current)
	var col := UIStyle.vbox(UITokens.SP_2)
	card.add_child(col)
	var row := _flow_row()
	col.add_child(row)
	row.add_child(UIStyle.colored_label(str(index + 1), UITokens.GOLD, UITokens.FONT_SUBHEAD))
	var text := UIStyle.vbox(UITokens.SP_1)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var title := UIStyle.label(ActionQueueManager.step_label(step), is_next, UITokens.FONT_BODY)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(title)
	var kind: String = str(step.get("kind", ""))
	var detail: String = ""
	if kind == "skill":
		var item_name: String = str(DataLoader.get_item(str(step.get("target_item_id", ""))).get("name", "?"))
		detail = "%s · stop at %s %s (you have %s)" % [str(step.get("skill_id", "")).capitalize(),
			item_name,
			"all" if int(step.get("target_quantity", 0)) == 0 else UIStyle.fmt_exact(float(step.get("target_quantity", 0))),
			UIStyle.fmt_exact(float(BankManager.get_total_owned(str(step.get("target_item_id", "")))))]
	else:
		var ctx: Dictionary = step.get("context", {})
		detail = "%s · %s" % [str(ctx.get("type", "area")).capitalize(), str(ctx.get("id", "?"))]
	if step.get("auto_gather", false):
		detail = "%s completed" % UIStyle.fmt_exact(float(step.get("completed", 0)))
		if step.get("combat_refill", false):
			detail += " / Combat drops allowed"
		if is_current and step.get("refill", {}).has("context"):
			var job: Dictionary = step.refill
			detail += " / Fighting %s for %s (%d/%d)" % [
				DataLoader.get_monster(job.context.monsters[0]).name,
				DataLoader.get_item(job.item).name, BankManager.count_with_variants(job.item), job.goal]
		elif is_current and ActionQueueManager.is_refilling():
			var job: Dictionary = step.refill
			detail += " / Supplying %s (%d/%d)" % [DataLoader.get_item(job.item).name, BankManager.count_with_variants(job.item), job.goal]
		elif DataLoader.get_action(step.skill_id, step.action_id).get("output_items", {}).has(step.target_item_id):
			detail += " / %d in storage" % BankManager.count_with_variants(step.target_item_id, true)
	var progress := UIStyle.label(detail, true, UITokens.FONT_MICRO)
	progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(progress)
	if kind == "skill":
		var sid: String = str(step.get("skill_id", ""))
		var aid: String = str(step.get("action_id", ""))
		var action: Dictionary = DataLoader.get_action(sid, aid)
		var inputs: String = Goals._input_summary(action.get("input_items", {}))
		var recipe := UIStyle.label("Inputs: %s · makes: %s" % [inputs if inputs != "" else "none",
			Goals._input_summary(action.get("output_items", {}))], true, UITokens.FONT_MICRO)
		recipe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(recipe)
		var check: Dictionary = SkillManager.check_action(sid, aid)
		if not bool(check.ok) and not (step.get("auto_gather", false) and check.get("reason") == "materials"): text.add_child(UIStyle.colored_label("Current blocker: " + str(check.detail), UITokens.AMBER, UITokens.FONT_MICRO))
	if is_current:
		row.add_child(Widgets.badge("Current", UITokens.GOLD_BRIGHT))
	var step_id: String = str(step.get("id", ""))
	var actions := _flow_row()
	col.add_child(actions)
	var up := UIStyle.mini_button("Move up", "Move this step earlier in the queue")
	up.disabled = index == 0
	up.pressed.connect(func():
		ActionQueueManager.move_step(step_id, -1)
		refresh())
	actions.add_child(up)
	var down := UIStyle.mini_button("Move down", "Move this step later in the queue")
	down.disabled = index == steps_size() - 1
	down.pressed.connect(func():
		ActionQueueManager.move_step(step_id, 1)
		refresh())
	actions.add_child(down)
	var remove := UIStyle.mini_button("Remove", "Remove this step from the queue")
	remove.pressed.connect(func():
		ActionQueueManager.remove_step(step_id)
		refresh())
	actions.add_child(remove)
	return card

## Indirection so the panel never touches another screen's node tree.
func steps_size() -> int:
	return ActionQueueManager.steps.size()

# =========================================================================
#  Populating the pickers
# =========================================================================

func _fill_skills() -> void:
	_skill_picker.clear()
	for skill_id in DataLoader.get_skill_ids():
		_skill_picker.add_item(str(DataLoader.get_skill(str(skill_id)).get("name", skill_id)))
		_skill_picker.set_item_metadata(_skill_picker.item_count - 1, str(skill_id))
	_fill_actions()

func _fill_actions() -> void:
	_action_picker.clear()
	var skill_id: String = _selected_skill()
	for action_id in _action_ids(skill_id):
		_action_picker.add_item(str(DataLoader.get_action(skill_id, action_id).get("name", action_id)))
		_action_picker.set_item_metadata(_action_picker.item_count - 1, action_id)
	_fill_items()

## The target list is the action's inputs and outputs, which covers gather, craft and burn
## flows without a searchable item browser.
func _fill_items() -> void:
	_item_picker.clear()
	var skill_id: String = _selected_skill()
	var action_id: String = _selected_action()
	var action: Dictionary = DataLoader.get_action(skill_id, action_id)
	if action.is_empty():
		return
	var seen: Dictionary = {}
	for source in [action.get("output_items", {}), action.get("input_items", {})]:
		for item_id in (source as Dictionary).keys():
			var id_str: String = str(item_id)
			if seen.has(id_str):
				continue
			seen[id_str] = true
			_item_picker.add_item(str(DataLoader.get_item(id_str).get("name", id_str)))
			_item_picker.set_item_metadata(_item_picker.item_count - 1, id_str)
	if _item_picker.item_count > 0:
		_item_picker.select(0)
	_auto_gather.set_pressed_no_signal(false)
	_auto_gather.visible = ActionQueueManager.can_refill(skill_id, action)
	_refresh_target_hint()

func _refresh_target_hint() -> void:
	_combat_refill.visible = _auto_gather.visible and _auto_gather.button_pressed
	if not _combat_refill.visible:
		_combat_refill.set_pressed_no_signal(false)
	var help := "0 uses all remaining supplies."
	if _auto_gather.button_pressed:
		var recipe := DataLoader.get_action(_selected_skill(), _selected_action())
		help = "Count successful actions." if recipe.input_items.has(_selected_item()) else "Stop at this stock level."
		help += " Gather or craft missing inputs. Enter 0 to repeat until paused or skipped."
	if _combat_refill.button_pressed:
		help += " Combat uses your current loadout and keeps five food in reserve."
	_quantity.placeholder_text = "Quantity" if _auto_gather.button_pressed else "0 = all"
	_quantity.tooltip_text = help
	_target_hint.text = help

func _fill_places() -> void:
	_places.clear()
	_place_picker.clear()
	var area_ids: Array = DataLoader.areas.keys()
	area_ids.sort_custom(func(a, b):
		return int((DataLoader.areas[a].get("level_range", [0]) as Array)[0]) < int((DataLoader.areas[b].get("level_range", [0]) as Array)[0]))
	for area_id in area_ids:
		if str(DataLoader.areas[area_id].get("type", "area")) == "slayer_area":
			continue
		_places.append({"type": "area", "id": str(area_id)})
		_place_picker.add_item("Region · %s" % str(DataLoader.areas[area_id].get("name", area_id)))
	var dungeon_ids: Array = DataLoader.dungeons.keys()
	dungeon_ids.sort()
	for dungeon_id in dungeon_ids:
		_places.append({"type": "dungeon", "id": str(dungeon_id)})
		_place_picker.add_item("Expedition · %s" % str(DataLoader.dungeons[dungeon_id].get("name", dungeon_id)))
	if _place_picker.item_count > 0:
		_place_picker.select(0)
	_fill_combat_orders()

func _fill_combat_orders() -> void:
	_order_mode.clear()
	_hunt_item.clear()
	_add_order_mode("Manual", "")
	if _place_picker.selected >= 0:
		var place: Dictionary = _places[_place_picker.selected]
		var dungeon: bool = str(place.type) == "dungeon"
		var id: String = str(place.id)
		var data: Dictionary = DataLoader.get_dungeon(id) if dungeon else DataLoader.areas.get(id, {})
		if not bool(data.get("raid", false)):
			if dungeon and not bool(data.get("endless_floors", false)):
				_add_order_mode("Clear once", "clear")
			elif not dungeon:
				var items: Array[String] = ActionQueueManager.combat_target_items(data)
				for item_id in items:
					_hunt_item.add_item(str(DataLoader.get_item(item_id).get("name", item_id)))
					_hunt_item.set_item_metadata(_hunt_item.item_count - 1, item_id)
				if _hunt_item.item_count > 0:
					_hunt_item.select(0)
					_add_order_mode("Hunt for an item", "item")
			if not dungeon or bool(data.get("endless_floors", false)):
				_add_order_mode("Retreat at food reserve", "reserve")
	_order_mode.select(0)
	_update_order_fields()

func _add_order_mode(label: String, mode: String) -> void:
	_order_mode.add_item(label)
	_order_mode.set_item_metadata(_order_mode.item_count - 1, mode)

func _update_order_fields() -> void:
	var mode: String = str(_order_mode.get_selected_metadata())
	_hunt_item.visible = mode == "item"
	_hunt_quantity.visible = mode == "item"
	_food_reserve.visible = mode != ""

func _selected_skill() -> String:
	if _skill_picker == null or _skill_picker.selected < 0:
		return ""
	return str(_skill_picker.get_item_metadata(_skill_picker.selected))

func _selected_action() -> String:
	if _action_picker == null or _action_picker.selected < 0:
		return ""
	return str(_action_picker.get_item_metadata(_action_picker.selected))

func _selected_item() -> String:
	if _item_picker == null or _item_picker.selected < 0:
		return ""
	return str(_item_picker.get_item_metadata(_item_picker.selected))

## get_skill_actions() returns an Array of action records, so read the id off each entry.
func _action_ids(skill_id: String) -> Array:
	var out: Array = []
	if skill_id == "":
		return out
	for action in DataLoader.get_skill_actions(skill_id):
		if typeof(action) == TYPE_DICTIONARY:
			out.append(str(action.get("id", "")))
	return out

# =========================================================================
#  Commands
# =========================================================================

func _on_kind_toggled() -> void:
	_showing_combat = not _showing_combat
	_apply_kind_visibility()

func _on_add_skill() -> void:
	if _auto_gather.button_pressed and (not _quantity.text.strip_edges().is_valid_int() or int(_quantity.text) < 0):
		EventBus.notify("Enter a target or enter 0 for continuous gathering.", "warn")
		return
	var step: Dictionary = ActionQueueManager.add_skill_step(_selected_skill(), _selected_action(),
		_selected_item(), _quantity_value(), _auto_gather.button_pressed, _combat_refill.button_pressed)
	if step.is_empty():
		EventBus.notify("That step is not valid — pick a real skill, action and item.", "warn")
		return
	_quantity.text = ""
	refresh()

func _on_add_combat() -> void:
	if _place_picker.selected < 0 or _place_picker.selected >= _places.size():
		EventBus.notify("Pick a region or expedition first.", "warn")
		return
	var place: Dictionary = _places[_place_picker.selected]
	var place_id: String = str(place["id"])
	var is_dungeon: bool = str(place["type"]) == "dungeon"
	var source: Dictionary = DataLoader.get_dungeon(place_id) if is_dungeon else DataLoader.areas.get(place_id, {})
	var mode: String = str(_order_mode.get_selected_metadata())
	var order: Dictionary = {}
	if mode != "":
		order = {"mode": mode, "food_reserve": maxi(0, int(_food_reserve.text))}
	if mode == "item":
		order["item_id"] = str(_hunt_item.get_selected_metadata())
		order["quantity"] = maxi(1, int(_hunt_quantity.text))
	var step: Dictionary = ActionQueueManager.add_combat_step({
		"type": "dungeon" if is_dungeon else "area",
		"id": place_id,
		"monsters": source.get("monsters", []),
		"endless": not is_dungeon,
		"attack_style": CombatManager.attack_style,
		"melee_style": CombatManager.melee_style,
	}, "", "", order)
	if step.is_empty():
		EventBus.notify("Check the location and combat order. A reserve-only order needs a positive food reserve.", "warn")
		return
	refresh()

func _on_start() -> void:
	if ActionQueueManager.is_empty():
		EventBus.notify("Add at least one step first.", "warn")
		return
	if not ActionQueueManager.start():
		EventBus.notify(ActionQueueManager.last_error, "warn")
		return
	refresh()

func _on_continue() -> void:
	if ActionQueueManager.continue_queue():
		refresh()
	else:
		EventBus.notify("There is nothing to continue.", "warn")

func _on_skip() -> void:
	if ActionQueueManager.skip_current():
		refresh()
	else:
		EventBus.notify("There is nothing to skip.", "warn")

func _on_paused(reason: String) -> void:
	EventBus.notify("Action queue paused: %s" % reason, "info")
	refresh()

func _quantity_value() -> int:
	if _quantity == null:
		return 0
	return maxi(0, int(_quantity.text.strip_edges()))

## A wrapping row. Narrow controls must wrap, not widen the panel past the window.
func _flow_row() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", UITokens.SP_3)
	row.add_theme_constant_override("v_separation", UITokens.SP_2)
	return row

## Local clear: a panel only ever clears its own containers.
func UIPanelClear(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
