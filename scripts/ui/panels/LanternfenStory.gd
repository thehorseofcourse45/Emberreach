extends PanelContainer

signal navigated(route: Dictionary)
signal market_requested

const Art = preload("res://scripts/ui/panels/SettlementArt.gd")
const TIMBER := "lanternfen_causeway_timber"
const REOPEN := "lanternfen_causeway_reopen"
const TITLES := ["Causeway flooded", "Causeway under repair", "Causeway reopened"]
const LANDSCAPES := ["marsh_flooded.webp", "marsh_repair.webp", "marsh.webp"]
const KEEPER := [
	"The water took three spans last night. Bring the Ironbark cutters down to the landing and I can start on the pilings.",
	"The pilings are ready. Send Ironbark logs along the Silver Reed Road so we can lay the new deck.",
	"The last lantern is lit. The traders are crossing again, and the seed stall has brought out its first stock.",
]

var _body: VBoxContainer
var _last_view: Array = []

static func stage() -> int:
	if Quests.is_claimed(REOPEN):
		return 2
	return 1 if Quests.is_claimed(TIMBER) else 0

func _ready() -> void:
	add_theme_stylebox_override("panel", UIStyle.flat_box("raised", true))
	_body = UIStyle.vbox(UITokens.SP_3)
	add_child(_body)

func refresh() -> void:
	if not is_visible_in_tree():
		return
	var current := stage()
	var task := TIMBER if current == 0 else REOPEN
	var progress: Dictionary = Quests.progress(task)
	var view := [current, progress]
	if view == _last_view:
		return
	_last_view = view
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_body.add_child(Art.card_heading("Keeper Mara", Art.structure_icon("township_building_lantern_causeway"),
		TITLES[current], true))
	_body.add_child(Art.copy(KEEPER[current], UITokens.TEXT_STRONG))
	if current == 2:
		var market := UIStyle.primary_button("Visit the seed trader")
		market.pressed.connect(func(): market_requested.emit())
		_body.add_child(market)
		return

	var quest: Dictionary = Quests.get_quest(task)
	_body.add_child(Art.copy(str(quest.get("name", "")), UITokens.GOLD_BRIGHT))
	for row in progress.get("objectives", []):
		_body.add_child(Widgets.requirement_row(str(row.label), float(row.current), float(row.required),
			bool(row.satisfied), str(row.hint)))
	var actions := Widgets.chip_row([])
	var ready := bool(progress.get("all_satisfied", false))
	if not ready:
		var source := UIStyle.button("Find Ironbark trees" if current == 0 else "Plan the repair Caravan")
		source.pressed.connect(func():
			var objective: Array = Quests.objectives_for(task)
			if not objective.is_empty():
				navigated.emit(objective[0].get("route", {})))
		actions.add_child(source)
	var claim := UIStyle.primary_button("Start repairs" if current == 0 else "Reopen the causeway")
	claim.disabled = not ready
	claim.pressed.connect(func(): Quests.claim(task))
	actions.add_child(claim)
	_body.add_child(actions)
