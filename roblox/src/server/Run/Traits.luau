--!nonstrict
-- The six elite traits that wake in the tower (Shared/Waking). Each one
-- changes how you have to fight the foe that has it, and each has a tell:
--
--   mirrored    its shell shines, and the next spell to hit it flies back
--   tethered    a chain to a dead lantern; nothing hurts it until you light it
--   leeching    it heals whenever it hurts you
--   blinking    hit it and it steps out behind you a moment later
--   stormbound  lightning falls where you stood a moment ago
--   haunted     its ghost fights on for five seconds
--
-- Foes calls these at its own moments: begin, step, guard (before a blow
-- lands), hit (after one), landed (it hurt a climber) and death.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local FoeKinds = require(Shared.Foes)

local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Traits = {}

local S = Config.STUDS_PER_METRE

Traits.MIRROR_EVERY = 4.5
Traits.BLINK_EVERY = 3.5
Traits.STORM_EVERY = 3.2
Traits.STORM_WARNING = 1.0
Traits.GHOST_SECONDS = 5
Traits.LEECH_SHARE = 0.3

-- What counts as a spell for a mirror: not fire, blasts, dashes or bites.
local SPELLS = { shot = true, ray = true, lightning = true, eruption = true, sky = true }

local function word(run, foe, text: string, color: Color3)
	table.insert(run.hitQueue, { p = run.Foes.center(foe) + Vector3.new(0, 4, 0), r = text, c = color })
end

local function color(trait: string): Color3
	return (FoeKinds.ELITE_COLOR :: any)[trait]
end

local traits = {}
Traits.list = traits

-- Mirrored ------------------------------------------------------------------------

traits.mirrored = {
	begin = function(run, foe)
		foe.mirrorWait = 1.5
		foe.mirror = run.Foes.addPiece(
			foe,
			"Mirror",
			Vector3.one * (foe.radius * 2 + 2.4),
			color("mirrored"),
			Enum.Material.Glass,
			0.98,
			CFrame.identity,
			{ shape = Enum.PartType.Ball }
		)
		foe.mirror.Reflectance = 0.4
	end,
	step = function(run, foe, dt)
		if foe.mirrorUp then
			return
		end
		foe.mirrorWait -= dt
		if foe.mirrorWait <= 0 then
			foe.mirrorUp = true
			foe.mirror.Transparency = 0.45
			run.Spells.fx(run, { t = "burst", p = run.Foes.center(foe), c = color("mirrored"), n = 6 })
		end
	end,
	guard = function(run, foe, info)
		if not foe.mirrorUp or not SPELLS[info.cause or ""] or not info.owner then
			return false
		end
		foe.mirrorUp = false
		foe.mirrorWait = Traits.MIRROR_EVERY
		foe.mirror.Transparency = 0.98
		word(run, foe, "Reflected", color("mirrored"))
		local root = Party.root(info.owner)
		if root then
			local from = run.Foes.center(foe)
			local to = root.Position + Vector3.new(0, 0.5, 0) - from
			if to.Magnitude > 0.1 then
				local actor = run.actor
				run.actor = foe
				run.Spells.hostile(run, from + to.Unit * (foe.radius + 1), to.Unit, Config.HOSTILE_SHOT_SPEED * 1.15)
				run.actor = actor
			end
		end
		return true
	end,
}

-- Tethered --------------------------------------------------------------------------

local LEASH = 8 * S

traits.tethered = {
	-- False when the room has no lantern to chain it to.
	begin = function(run, foe)
		local best, near = nil, math.huge
		for _, lantern in foe.room and foe.room.lanterns or {} do
			local d = run.Foes.dist2(lantern.position, foe.position) + (if lantern.burning then 1000 else 0)
			if not lantern.tether and d < near then
				best, near = lantern, d
			end
		end
		if not best then
			return false
		end
		best.tether = foe
		if best.burning then
			run.Director.snuff(run, foe.room, best)
		end
		foe.tether = best
		local hook = Instance.new("Part")
		hook.Name = "TetherHook"
		hook.Anchored = true
		hook.CanCollide = false
		hook.CanQuery = false
		hook.CanTouch = false
		hook.Transparency = 1
		hook.Size = Vector3.one * 0.4
		hook.CFrame = CFrame.new(best.position + Vector3.new(0, 7.6, 0))
		hook.Parent = run.world.foes
		run.Foes.own(foe, hook)
		local a, b = Instance.new("Attachment"), Instance.new("Attachment")
		a.Parent = foe.body
		b.Parent = hook
		local chain = Instance.new("Beam")
		chain.Attachment0 = a
		chain.Attachment1 = b
		chain.Color = ColorSequence.new(color("tethered"))
		chain.Width0 = 0.35
		chain.Width1 = 0.35
		chain.LightEmission = 0.8
		chain.FaceCamera = true
		chain.Parent = hook
		foe.tetherHook = hook
		return true
	end,
	step = function(run, foe, _dt)
		local lantern = foe.tether
		if not lantern then
			return
		end
		-- A climber who walks up to the lantern lights it by hand.
		if not lantern.burning then
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and run.Foes.dist2(root.Position, lantern.position) < 5 then
					run.Director.relight(run, foe.room, lantern, climber)
					break
				end
			end
		end
		if lantern.burning then
			lantern.tether = nil
			foe.tether = nil
			foe.tetherHook:Destroy()
			word(run, foe, "Unchained", color("tethered"))
			run.Spells.fx(run, { t = "beam", a = lantern.position + Vector3.new(0, 8, 0), b = run.Foes.center(foe), c = color("tethered") })
			return
		end
		-- The chain only reaches so far.
		local gap = Vector3.new(foe.position.X - lantern.position.X, 0, foe.position.Z - lantern.position.Z)
		if gap.Magnitude > LEASH then
			local back = lantern.position + gap.Unit * LEASH
			foe.position = Vector3.new(back.X, foe.position.Y, back.Z)
		end
	end,
	guard = function(_run, foe, _info)
		return foe.tether ~= nil
	end,
	death = function(_run, foe)
		if foe.tether then
			foe.tether.tether = nil
			foe.tether = nil
		end
	end,
}

-- Leeching ----------------------------------------------------------------------------

traits.leeching = {
	landed = function(run, foe, climber)
		if not foe.alive or foe.hp >= foe.maxHp then
			return
		end
		foe.hp = math.min(foe.maxHp, foe.hp + foe.maxHp * Traits.LEECH_SHARE)
		if foe.healthFill then
			foe.healthFill.Size = UDim2.fromScale(math.clamp(foe.hp / foe.maxHp, 0, 1), 1)
		end
		word(run, foe, "Fed", color("leeching"))
		local root = Party.root(climber)
		if root then
			run.Spells.fx(run, { t = "beam", a = root.Position, b = run.Foes.center(foe), c = color("leeching") })
		end
	end,
}

-- Blinking ------------------------------------------------------------------------------

local function behind(run, foe, climber): Vector3?
	local root = Party.root(climber)
	if not root then
		return nil
	end
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
	local at = run.Foes.groundOf(run, root.Position)
	for _, turn in { 0, 0.7, -0.7, 1.6, -1.6 } do
		local spot = at - run.Spells.yaw(look, turn) * 3.2 * S
		if WorldBuilder.inside(run.world, foe.room, spot, foe.radius + 1) then
			return spot
		end
	end
	return nil
end

traits.blinking = {
	begin = function(_run, foe)
		foe.blinkWait = 0.5
	end,
	step = function(run, foe, dt)
		foe.blinkWait -= dt
		if foe.blinkTo then
			foe.blinkLeft -= dt
			if foe.blinkLeft <= 0 then
				foe.position = Vector3.new(foe.blinkTo.X, foe.position.Y, foe.blinkTo.Z)
				foe.blinkTo = nil
				foe.targetable = true
				foe.graceUntil = os.clock() + 0.5 -- seen before it can touch
				foe.timer = math.max(foe.timer, 0.5)
				run.Foes.setFade(foe, 0)
				run.Spells.fx(run, { t = "burst", p = run.Foes.center(foe), c = color("blinking"), n = 10 })
			end
		end
	end,
	hit = function(run, foe, info)
		if foe.blinkWait > 0 or foe.blinkTo or not foe.alive or info.cause == "dot" or not info.owner then
			return
		end
		if foe.windup > 0 or foe.chargeTime > 0 or foe.def.speed == 0 or not foe.targetable then
			return
		end
		local spot = behind(run, foe, info.owner)
		if not spot then
			return
		end
		foe.blinkWait = Traits.BLINK_EVERY
		foe.blinkTo = spot
		foe.blinkLeft = 0.55
		foe.targetable = false
		run.Foes.setFade(foe, 0.97)
		run.Spells.fx(run, { t = "burst", p = run.Foes.center(foe), c = color("blinking"), n = 10 })
		run.Spells.fx(run, { t = "warn", p = spot, r = foe.radius + 1, d = 0.55, c = color("blinking") })
	end,
}

-- Stormbound ------------------------------------------------------------------------------

traits.stormbound = {
	begin = function(_run, foe)
		foe.stormWait = 1.6
	end,
	step = function(run, foe, dt)
		foe.stormWait -= dt
		if foe.stormWait > 0 or foe.frozenUntil > os.clock() then
			return
		end
		foe.stormWait = Traits.STORM_EVERY
		local at = run.Foes.targetPosition(run, foe)
		if not at then
			return
		end
		local radius = 1.2 * S
		run.Foes.lob(run, foe, at, Traits.STORM_WARNING, radius, color("stormbound"), function(p)
			run.Spells.fx(run, { t = "beam", a = p + Vector3.new(0, 34, 0), b = p, c = color("stormbound"), s = "crack" })
			run.Spells.fx(run, { t = "ring", p = p, r = radius, c = color("stormbound") })
			run.Foes.hurtNear(run, p, radius + 1, "its lightning")
		end)
	end,
}

-- Haunted -----------------------------------------------------------------------------------

traits.haunted = {
	death = function(run, foe)
		if foe.ghostly or not foe.room then
			return
		end
		local ghost = run.Foes.spawn(run, foe.kind, foe.room, foe.position, { summoned = true })
		ghost.ghostly = os.clock() + Traits.GHOST_SECONDS
		ghost.targetable = false
		ghost.harmName = "a ghost"
		run.Foes.setFade(ghost, 0.6)
		word(run, ghost, "Haunted", color("haunted"))
	end,
}

-- Ghosts of any kind leave when their time is up.
function Traits.stepGhost(run, foe)
	foe.targetable = false
	if foe.fade < 0.6 then
		run.Foes.setFade(foe, 0.6)
	end
	if os.clock() >= foe.ghostly then
		run.Foes.banish(run, foe)
	end
end

return Traits
