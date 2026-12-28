class_name UITokens
extends RefCounted
## UITokens — the single source of truth for the visual language.
##
## Nothing in the UI hardcodes a colour, a radius, a gap or a duration. Changing a value here
## changes it everywhere, which is what makes a large game feel like one product instead of a
## collection of unrelated panels.
##
## Direction: Midnight slate. Quiet blue surfaces, fine texture and restrained gold trim.
## Cool blue marks progress; warm gold marks headings and milestones. The token
## NAMES are the long-standing ones (GOLD = "the primary accent", SURFACE_2 = "a card on a panel"),
## so every panel inherits the look with no edits.

# ---------------------------------------------------------------- colour: ground & surface
const BG_DEEP := Color("#0b1220")        ## forge, behind everything
const BG := Color("#121e30")             ## forge, upper half
const FORGE_GLOW := Color(0.22, 0.40, 0.60, 0.10)  ## the glow rising from the forge floor
const SURFACE := Color("#15263a")        ## leather panel (mid-tone of the leather gradient)
const SURFACE_2 := Color("#1c3047")      ## smoked-vellum card (mid-tone of the vellum gradient)
const SURFACE_3 := Color("#29435e")      ## hover / selected row
const SURFACE_SUNKEN := Color("#101d2e") ## wells, logs, empty slots
const BORDER := Color("#3a526d")         ## vellum edge
const BORDER_STRONG := Color("#b79758")
const BORDER_GOLD := Color("#b79758")    ## gold trim
## Gradient stops the generated textures are painted from; the *_MID values are what text sits on.
const LEATHER_TOP := Color("#1a2c42")
const LEATHER_BOTTOM := Color("#122136")
const LEATHER_MID := Color("#15263a")
const VELLUM_TOP := Color("#20354b")
const VELLUM_BOTTOM := Color("#192b40")
const VELLUM_MID := Color("#1c3047")

# ---------------------------------------------------------------- colour: text
const TEXT := Color("#dce6ef")           ## body ink
const TEXT_STRONG := Color("#f3f6fb")
const TEXT_MUTED := Color("#adbed0")
const TEXT_DIM := Color("#a1b3c7")
const TEXT_ON_GOLD := Color("#f3e8ce")   ## text on a filled (oxblood) primary button

# ---------------------------------------------------------------- colour: semantics
## Every ink below reaches 4.5:1 on leather and on the lightest vellum, a selected row's brightened top
## (VELLUM_TOP x UIStyle.RAISED_MODULATE) — pinned by test_grimoire_palette.
const GOLD := Color("#ddae64")           ## primary accent: milestones, primary actions, goals
const GOLD_BRIGHT := Color("#f0c870")    ## heading ink and highlighted values
const TEAL := Color("#66c6b6")           ## gathering, recovery, positive passive
const BLUE := Color("#8ebaeb")           ## crafting, arcane
const AMBER := Color("#e2ac56")          ## caution / blocked
const RED := Color("#eda398")            ## danger ink (a light ember-rose: readable on dark vellum)
const GREEN := Color("#7fc683")          ## success, satisfied requirement
const PURPLE := Color("#c7a9eb")         ## rare / mastery
const DISABLED := Color("#8b9bb0")

# ---------------------------------------------------------------- colour: forge extras
## Kept names from the glass era, remapped: callers that asked for "the accent fill" or "the glow"
## get the forge equivalent.
const ACCENT_VIOLET := Color("#294058")  ## filled primary button (oxblood)
const ACCENT_PINK := Color("#3c617e")    ## the far end of the accent gradient (ember)
const GLOW := Color("#83a7c6")           ## glow colour around panels and focus
const BG_GLOW_A := Color("#1c344d")
const BG_GLOW_B := Color("#121e30")
const CURRENCY := Color("#ffe39a")       ## real gold, for coin values and relic loot
const DANGER_FILL := Color("#562831")    ## filled destructive button
const EMBER_BAR_A := Color("#355b7c")    ## progress gradient: cold end
const EMBER_BAR_B := Color("#83b7d7")
const EMBER_BAR_C := Color("#e1cf96")    ## progress gradient: hot end

# ---------------------------------------------------------------- rarity (presentation only)
## Rarity is a presentation layer derived from data we already have (explicit tier, then sell
## value band). It is documented here so nobody mistakes it for a gameplay stat.
const RARITY: Dictionary = {
	"common": {"label": "Common", "color": Color("#c0b5a1")},
	"uncommon": {"label": "Uncommon", "color": TEAL},
	"rare": {"label": "Rare", "color": BLUE},
	"epic": {"label": "Epic", "color": PURPLE},
	"legendary": {"label": "Legendary", "color": Color("#ffc845")},
	"relic": {"label": "Relic", "color": CURRENCY},
	"mythic": {"label": "Mythic", "color": Color("#ff738d")},
}

## WCAG 2 contrast ratio between two opaque colours (1.0 .. 21.0).
static func contrast_ratio(a: Color, b: Color) -> float:
	var la: float = _luminance(a)
	var lb: float = _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

static func _luminance(c: Color) -> float:
	var ch := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * ch.call(c.r) + 0.7152 * ch.call(c.g) + 0.0722 * ch.call(c.b)

# ---------------------------------------------------------------- spacing
const SP_1 := 2
const SP_2 := 4
const SP_3 := 6
const SP_4 := 8
const SP_5 := 14
const SP_6 := 18
const SP_7 := 26
const SP_8 := 34

# ---------------------------------------------------------------- radius
const R_SM := 5
const R_MD := 10
const R_LG := 14
const R_PILL := 999

# ---------------------------------------------------------------- nine-slice
## Texture margin per surface kind: how much of each edge is the frame that must not stretch.
const NINE_SLICE_MARGINS := {"panel": 12, "overlay": 12, "button": 8, "header": 10, "card": 10,
	"chip": 6, "row": 6, "raised": 8, "slot": 6}

# ---------------------------------------------------------------- type
const FONT_MICRO := 11
const FONT_SMALL := 13
const FONT_BODY := 14
const FONT_SUBHEAD := 16
const FONT_HEAD := 19
const FONT_DISPLAY := 23
const FONT_NUMERIC := 13

# ---------------------------------------------------------------- motion
const DUR_FAST := 0.10
const DUR_NORMAL := 0.18
const DUR_SLOW := 0.32

# ---------------------------------------------------------------- layering
const Z_BASE := 0
const Z_RAISED := 10
const Z_STRIP := 40
const Z_OVERLAY := 100
const Z_DIALOG := 200
const Z_TOAST := 300

# ---------------------------------------------------------------- component sizes
const H_CONTROL := 32
const H_ROW := 36
const H_HEADER := 38
const H_STRIP := 40
## Wide enough for the longest label at the level cap ("Marksmanship · Lv 120") with
## slack; the sidebar scrolls vertically, so only width decides whether a label clips.
const W_SIDEBAR := 240
const W_SIDEBAR_COMPACT := 56
## The contextual detail pane. It was wide enough to compete with the workspace for attention, so
## it is deliberately the smaller half of the window: the workspace is where the game is played.
const W_DETAIL := 260
## The pop-up detail card on wide windows.
const W_DETAIL_CARD := 380
const ICON_SM := 18
const ICON_MD := 26
const ICON_LG := 40
const ICON_XL := 64

## Layout breakpoints (viewport width in CSS pixels).
const BP_NARROW := 760      ## below this: drawer navigation, stacked layout
const BP_RAIL := 900        ## below this (and above BP_NARROW): icon-only chapter rail
const BP_MEDIUM := 1080     ## below this: detail panel collapses under the workspace

static func rarity(key: String) -> Dictionary:
	return RARITY.get(key, RARITY["common"])

## Prefer content rarity and fall back to the legacy tier or sell value.
static func rarity_for_item(item: Dictionary) -> String:
	var authored: String = str(item.get("rarity", "")).to_lower()
	if RARITY.has(authored):
		return authored
	var tier: String = str(item.get("tier", "")).to_lower()
	if RARITY.has(tier):
		return tier
	var value: int = int(item.get("sell_price", 0))
	if value >= 10_000_000:
		return "relic"
	if value >= 500_000:
		return "legendary"
	if value >= 50_000:
		return "epic"
	if value >= 2_000:
		return "rare"
	if value >= 100:
		return "uncommon"
	return "common"
