--!nonstrict
-- The Training Yard's dummies (Run/Yard places them). None of them ever
-- strikes back, none drops anything, and each stands up again a moment
-- after it falls, so a build can be tried for as long as you like.
--   dummy         stands still
--   dummy_walker  paces between two posts, for aiming at something moving
--   dummy_marked  carries an element's mark, a new one every few seconds,
--                 so any spell can set off a reaction on it

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Tree = require(Shared.Tree)

return function(Foes, _Spells, _Party, _WorldBuilder)
	local S = Foes.S
	local flat = Foes.flat
	local kinds = {}

	local function still()
		return Vector3.zero
	end

	-- Counts each hit for the damage meter.
	local function onHit(run, _foe, dealt, info)
		if run.yard and info.owner then
			run.yard.record(run, info.owner, dealt)
		end
	end

	-- Stands up again where it stood.
	local function onDeath(run, foe)
		local home, opts = foe.home, foe.homeOpts
		task.delay(1.4, function()
			if run.alive and run.yard and home then
				Foes.spawn(run, foe.kind, foe.room, home, opts)
			end
		end)
	end

	local function setup(_run, foe, opts)
		foe.home = foe.position
		foe.homeOpts = opts
	end

	kinds.dummy = { moves = false, turns = false, behave = still, setup = setup, onHit = onHit, onDeath = onDeath }

	kinds.dummy_walker = {
		setup = function(run, foe, opts)
			setup(run, foe, opts)
			foe.path = opts and opts.path or { foe.position, foe.position + Vector3.new(0, 0, 10 * S) }
			foe.leg = 2
		end,
		behave = function(_run, foe)
			local to = foe.path[foe.leg]
			local d = flat(to - foe.position)
			if d.Magnitude < 1 then
				foe.leg = if foe.leg == 1 then 2 else 1
				return Vector3.zero
			end
			return d.Unit
		end,
		onHit = onHit,
		onDeath = onDeath,
	}

	local MARK_SECONDS = 4

	kinds.dummy_marked = {
		moves = false,
		turns = false,
		behave = still,
		setup = function(run, foe, opts)
			setup(run, foe, opts)
			foe.markIndex = 0
			foe.markAt = 0
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(160, 26)
			gui.StudsOffset = Vector3.new(0, foe.height / 2 + 2.4, 0)
			gui.LightInfluence = 0
			gui.MaxDistance = 80
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Font = Enum.Font.FredokaOne
			label.TextScaled = true
			label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
			label.TextStrokeTransparency = 0
			label.Text = ""
			label.Parent = gui
			gui.Parent = foe.body
			foe.markLabel = label
		end,
		after = function(_run, foe)
			local now = os.clock()
			if now < foe.markAt then
				return
			end
			foe.markAt = now + MARK_SECONDS
			foe.markIndex = foe.markIndex % #Tree.ELEMENTS + 1
			local element = Tree.ELEMENTS[foe.markIndex]
			local info = Tree.INFO[element]
			foe.marks = { [element] = now + MARK_SECONDS + 0.2 }
			foe.markOwners = {}
			foe.tint = info.color
			foe.markLabel.Text = `Marked: {info.name}`
			foe.markLabel.TextColor3 = info.color
		end,
		onHit = onHit,
		onDeath = onDeath,
	}

	return kinds
end
