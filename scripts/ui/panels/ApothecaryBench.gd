extends PanelContainer

signal brew_pressed

const BrewStages = preload("res://scripts/core/BrewStages.gd")

var hands_on: bool = true
var _selected: String = ""
var _displayed: String = ""
var _stages: Array = []
var _last_stage: int = -1
var _title: Label
var _potion: TextureRect
var _workstation: TextureRect
var _step_title: Label
var _description: Label
var _progress: ProgressBar
var _steps: HFlowContainer
var _confirm: Button
var _brew: Button
var _mode: OptionButton
var _mode_status: Label
var _completed: Label
var _blocker: Label

func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.flat_box("raised", true))
	var body := UIStyle.vbox(UITokens.SP_4)
	add_child(body)
	var heading := UIStyle.hbox(UITokens.SP_4)
	_potion = _picture(Vector2(44, 44))
	heading.add_child(_potion)
	_title = UIStyle.title("Brewing bench", UITokens.FONT_SUBHEAD)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_title)
	body.add_child(heading)

	var scene := UIStyle.hbox(UITokens.SP_4)
	_workstation = _picture(Vector2(110, 110))
	scene.add_child(_workstation)
	var detail := UIStyle.vbox(UITokens.SP_3)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene.add_child(detail)
	_step_title = _label(UITokens.GOLD_BRIGHT)
	detail.add_child(_step_title)
	_description = _label(UITokens.TEXT_MUTED)
	detail.add_child(_description)
	_progress = Widgets.progress_bar(0.0, 1.0, UITokens.TEAL, "", 11)
	detail.add_child(_progress)
	_mode_status = _label(UITokens.TEXT_MUTED)
	detail.add_child(_mode_status)
	body.add_child(scene)

	_steps = HFlowContainer.new()
	_steps.add_theme_constant_override("h_separation", UITokens.SP_3)
	body.add_child(_steps)
	var controls := HFlowContainer.new()
	controls.add_theme_constant_override("h_separation", UITokens.SP_3)
	controls.add_theme_constant_override("v_separation", UITokens.SP_3)
	body.add_child(controls)
	_brew = UIStyle.primary_button("Begin brewing")
	_brew.pressed.connect(func(): brew_pressed.emit())
	controls.add_child(_brew)
	_mode = Widgets.option_menu(["Hands-on", "Automatic"], _choose_mode)
	_mode.tooltip_text = "Hands-on waits for you at each step. Automatic brewing advances while idle and offline."
	controls.add_child(_mode)
	_confirm = UIStyle.primary_button("Add ingredients")
	_confirm.pressed.connect(func(): SkillManager.confirm_brew_step())
	controls.add_child(_confirm)
	_completed = _label(UITokens.TEAL)
	body.add_child(_completed)
	_blocker = _label(UITokens.AMBER)
	body.add_child(_blocker)

func set_recipe(action_id: String) -> void:
	_selected = action_id
	_update_controls(_active())

func _active() -> bool:
	return SkillManager.running and SkillManager.active_skill == BrewStages.SKILL

func _choose_mode(index: int) -> void:
	hands_on = index == 0

func _update_controls(active: bool) -> void:
	_brew.text = "Stop brewing" if active else "Begin brewing"
	_mode.disabled = active
	if active:
		_mode.select(0 if SkillManager.brew_hands_on else 1)
	else:
		_mode.select(0 if hands_on else 1)
	var check: Dictionary = SkillManager.check_action(BrewStages.SKILL, _selected) if not active else {"ok": true}
	_brew.disabled = not bool(check["ok"])
	_blocker.text = str(check.get("detail", ""))
	_blocker.visible = _blocker.text != ""

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var active := _active()
	var recipe_id := SkillManager.active_action_id if active else _selected
	if recipe_id != _displayed:
		_displayed = recipe_id
		var recipe := DataLoader.get_action(BrewStages.SKILL, recipe_id)
		_stages = BrewStages.recipe(recipe)
		_title.text = str(recipe.get("name", "Brewing bench"))
		var rewards: Dictionary = recipe.get("output_items", {})
		_potion.texture = AssetRegistry.item_icon(str(rewards.keys()[0])) if not rewards.is_empty() else null
		_last_stage = -1
	if _stages.is_empty():
		return
	var handcraft := active and SkillManager.brew_hands_on
	var scaled := clampf(SkillManager.progress / maxf(SkillManager.current_interval, 0.001), 0.0, 1.0) * _stages.size() if active else 0.0
	var step := mini(SkillManager.brew_step if handcraft else int(scaled), _stages.size() - 1)
	if step != _last_stage:
		_show_step(step)
	var metadata: Array = BrewStages.DETAILS[_stages[step]]
	_progress.value = clampf(scaled - step, 0.0, 1.0)
	var waiting := handcraft and SkillManager.brew_waiting()
	_confirm.visible = handcraft
	_confirm.disabled = not waiting or GameManager.is_paused or SkillManager.paused
	_confirm.text = str(metadata[2])
	_mode_status.text = "Ready for your input" if waiting else ("Brewing automatically" if active and not handcraft else
		("Working…" if active else ("Waits for your input after each step." if hands_on else "Advances through each step automatically.")))
	_completed.visible = active
	_completed.text = "%d batches completed" % SkillManager.total_action_count

func _show_step(step: int) -> void:
	_last_stage = step
	var id: String = _stages[step]
	var metadata: Array = BrewStages.DETAILS[id]
	_step_title.text = "Step %d of %d · %s" % [step + 1, _stages.size(), metadata[0]]
	_description.text = str(metadata[1])
	var path := "res://assets/apothecary/stages/%s.png" % id
	_workstation.texture = load(path) if ResourceLoader.exists(path) else AssetRegistry.skill_icon(BrewStages.SKILL)
	for child in _steps.get_children():
		_steps.remove_child(child)
		child.queue_free()
	for i in _stages.size():
		var text := str(BrewStages.DETAILS[_stages[i]][0])
		_steps.add_child(Widgets.badge(("✓ " if i < step else "") + text,
			UITokens.GOLD_BRIGHT if i == step else (UITokens.TEAL if i < step else UITokens.TEXT_MUTED)))

func _picture(dimensions: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.custom_minimum_size = dimensions
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return picture

func _label(color: Color) -> Label:
	var label := UIStyle.colored_label("", color, UITokens.FONT_SMALL)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
