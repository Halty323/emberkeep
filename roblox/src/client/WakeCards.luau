--!nonstrict
-- The cards for what sleeps in the tower (shared Waking): shown on the
-- results after a climb, and in the Hearth while a choice is still waiting.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Items = require(Shared.Items)
local Relics = require(Shared.Relics)
local Waking = require(Shared.Waking)

local Icons = require(script.Parent.Icons)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local WakeCards = {}

WakeCards.TALL = 272

local KINDS = { elite = "Elite trait", champion = "Champion", foe = "Foe", floor = "Another floor" }

function WakeCards.kind(thing): string
	return KINDS[thing.kind]
end

-- The name of what a woken thing leaves, and what that does.
function WakeCards.gift(thing): (string, string)
	local gift = if thing.gift.kind == "relic" then Relics.byId[thing.gift.id] else Items.activeById[thing.gift.id]
	return gift.name, gift.description
end

-- What to say once one is chosen.
function WakeCards.woken(thing): string
	local gift = WakeCards.gift(thing)
	return if thing.kind == "elite"
		then `{thing.name} wake. Follow the blue mark on your next climb's map: {gift} is offered there.`
		elseif thing.kind == "foe" then `{thing.name} wakes. Follow the blue mark on your next climb's map: {gift} is offered there.`
		elseif thing.kind == "floor" then `{thing.name} opens. Your next climb goes through it, and its boss leaves {gift}.`
		else `{thing.name} wakes. Follow the gold mark on your next climb's map to win {gift}.`
end

local function centred(face: Instance, text: string, size: number, color: Color3, y: number, h: number, wrap: boolean?): TextLabel
	return Ui.text(face, text, size, color, {
		Position = UDim2.fromOffset(14, y),
		Size = UDim2.new(1, -28, 0, h),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = if wrap then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		TextWrapped = wrap == true,
		Font = if wrap then Ui.bodyFont else Ui.font,
	})
end

-- One card, filling `place`. `onPick` runs once.
function WakeCards.card(place: Instance, id: string, onPick: () -> ()): TextButton
	local thing = Waking.byId[id]
	local b, face = Ui.tile(place, {
		Name = "Wake_" .. id,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromHex("3a3d36"),
		BackgroundTransparency = 0.06,
	}, thing.color:Lerp(Ui.colors.panelEdge, 0.35), 6)
	Ui.pins(face)
	centred(face, string.upper(KINDS[thing.kind]), 12, thing.color, 12, 16)
	Icons.medallion(face, UDim2.new(0.5, 0, 0, 72), thing.color, false, id)
	centred(face, thing.name, 20, Ui.colors.text, 114, 28).Font = Ui.headFont
	centred(face, thing.line, 15, Ui.colors.muted:Lerp(Ui.colors.text, 0.45), 144, 40, true)
	Ui.rule(face, { Position = UDim2.fromOffset(22, 189), Size = UDim2.new(1, -44, 0, 1) })
	local name, says = WakeCards.gift(thing)
	centred(face, `Brings {name}`, 15, Ui.colors.gold, 194, 20)
	centred(face, says, 13, Ui.colors.muted, 214, 48, true)
	b.Activated:Connect(function()
		if b:GetAttribute("Off") then
			return
		end
		Sounds.play("click")
		onPick()
	end)
	return b
end

-- Marks the card that was taken, and puts the others back to sleep.
function WakeCards.taken(cards: { [string]: TextButton }, id: string)
	for other, b in cards do
		b:SetAttribute("Off", true)
		if other == id then
			Ui.choose(b, Waking.byId[id].color)
		else
			Ui.unchoose(b, Ui.colors.ring)
		end
	end
end

return WakeCards
