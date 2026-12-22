--!nonstrict
-- Looking at a painting (Shared/Paintings): the whole picture in its own
-- proportions, and beside it what it is. Opens when you look at one in the
-- tower, and from Keepsakes in the Satchel for those you have found.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Paintings = require(Shared.Paintings)

local Sounds = require(script.Parent.Parent.Sounds)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local PaintingPanel = {}

local C = Ui.colors
local GILT = Color3.fromHex("8a6a3c")
local PICTURE_WIDTH, PICTURE_HEIGHT = 440, 436
local GAP = 24

export type View = { id: string, embers: number?, found: number?, back: (() -> ())? }

local function build(body: ScrollingFrame, view: View)
	local work = Paintings.byId[view.id]
	local row = Panel.row(body, PICTURE_HEIGHT + 12)
	local w, h = Paintings.fit(work.aspect, PICTURE_WIDTH, PICTURE_HEIGHT)
	local image = Paintings.image(work.id)
	local place = {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, PICTURE_WIDTH / 2 + 6, 0.5, 0),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = Color3.fromHex("5c5348"),
	}
	local canvas = Ui.frame(row, place)
	Ui.stroke(canvas, GILT, 5)
	if image then
		local picture = Instance.new("ImageLabel")
		picture.BackgroundTransparency = 1
		picture.Size = place.Size
		picture.Image = image
		picture.Parent = canvas
	else
		for i = -1, 1 do
			Ui.frame(canvas, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5 + i * 0.28, 0.54),
				Size = UDim2.fromScale(0.08, 0.92),
				BackgroundColor3 = Color3.fromHex("6b6155"),
			})
		end
	end
	local side = Ui.frame(row, {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PICTURE_WIDTH + GAP, 0),
		Size = UDim2.new(1, -PICTURE_WIDTH - GAP, 1, 0),
	})
	Ui.list(side, Enum.FillDirection.Vertical, 10)
	Panel.para(side, `{work.artist}, {work.date}`, C.text, 19)
	Panel.para(side, work.caption, nil, 17)
	Panel.para(side, work.holding, nil, 15)
	if not image then
		Panel.para(side, "This one is still under its dust cloth.", nil, 15)
	end
	if (view.embers or 0) > 0 then
		Panel.para(side, `First look: +{view.embers} Embers`, C.gold, 18)
	end
	if view.found then
		local left = #Paintings.list - view.found
		Panel.para(side, `Found: {view.found} of {#Paintings.list}{if left == 0 then ", every one" else ""}`, C.gold, 16)
	end
	if view.back then
		Panel.button(side, "Back", view.back, { LayoutOrder = Panel.nextOrder(side) })
	end
end

function PaintingPanel.open(view: View)
	local work = Paintings.byId[view.id]
	if not work then
		return
	end
	if Panel.current() == "painting" then
		Panel.close()
	end
	Panel.open({
		key = "painting",
		title = work.title,
		tabs = { {
			name = "Painting",
			build = function(body)
				build(body, view)
			end,
		} },
	})
end

function PaintingPanel.start()
	Net.event("Painting").OnClientEvent:Connect(function(message)
		if (message.embers or 0) > 0 then
			Sounds.play("gift")
		end
		PaintingPanel.open(message)
	end)
end

return PaintingPanel
