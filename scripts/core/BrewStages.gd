extends RefCounted

const SKILL := "herblore"
const BASIC := ["prepare", "simmer", "bottle"]
const STANDARD := ["prepare", "simmer", "strain", "bottle"]
const COMPLEX := ["prepare", "simmer", "steep", "distill", "bottle"]
const DETAILS := {
	"prepare": ["Prepare", "Crush and measure the ingredients.", "Add ingredients"],
	"simmer": ["Simmer", "Bring the mixture to a gentle simmer.", "Finish simmering"],
	"steep": ["Steep", "Let the ingredients infuse.", "Finish steeping"],
	"strain": ["Strain", "Filter the mixture through the strainer.", "Strain mixture"],
	"distill": ["Distill", "Collect the concentrated essence.", "Collect distillate"],
	"bottle": ["Bottle", "Let the batch settle before sealing it.", "Bottle potion"],
}

static func recipe(action: Dictionary) -> Array:
	var tier := 1
	for id in action.get("output_items", {}):
		tier = maxi(tier, int(DataLoader.get_item(str(id)).get("potion_tier", 1)))
	if tier >= 5 or action.get("input_items", {}).size() >= 3:
		return COMPLEX
	return STANDARD if tier >= 3 else BASIC
