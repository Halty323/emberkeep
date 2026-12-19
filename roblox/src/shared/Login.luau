--!strict
-- Showing up: the Ember Calendar, the login streak and its Ember Candle,
-- the welcome-back gift and First Light. All of it pays Embers, a few
-- Glimmers and cosmetics; none of it is ever sold.
--
-- The calendar follows login days, not dates: each day you come back
-- opens the next of its 28 boxes, so a missed day delays it but loses
-- nothing. The streak is the harsher, smaller bonus on top, and one Ember
-- Candle a week saves a single missed day by itself.

local Cosmetics = require(script.Parent.Cosmetics)
local Daily = require(script.Parent.Daily)

export type Box = {
	number: number, -- counted from the very first box, 1, 2, 3...
	day: number, -- 1 to 28 within its cycle
	cycle: number,
	embers: number,
	glimmers: number,
	cosmetic: string?,
}

export type State = { loginDay: number, streak: number, candleWeek: number }

export type Login = {
	streak: number,
	streakEmbers: number,
	candleUsed: boolean,
	welcomeBack: boolean,
	daysAway: number,
}

local Login = {}

Login.BOXES = 28
Login.STREAK_EMBERS = { 20, 25, 30, 35, 40, 50, 100 }
Login.WELCOME_DAYS = 14 -- away this long earns the welcome-back gift
Login.WELCOME_EMBERS = 300
Login.WELCOME_BOOST_DAYS = 3 -- days of double XP
Login.WELCOME_TITLE = "title_returned"

-- The special boxes, by day of the cycle. Each cycle takes the next entry.
Login.SPECIAL = {
	[7] = { "trail_cinder", "trail_rime", "trail_static" },
	[14] = { "title_hearthbound", "title_faithful", "title_unbroken" },
	[21] = { "familiar_wisp", "familiar_moth", "familiar_finch" },
	[28] = { "lantern_first", "lantern_tide", "lantern_dawn" },
}
Login.DAY_28_GLIMMERS = 50

-- What box number `n` holds.
function Login.box(n: number): Box
	local number = math.max(1, math.floor(n))
	local cycle = (number - 1) // Login.BOXES + 1
	local day = (number - 1) % Login.BOXES + 1
	local special = Login.SPECIAL[day]
	local box: Box = {
		number = number,
		day = day,
		cycle = cycle,
		-- Embers grow through the month: 40, 60, 80, then 100 a box.
		embers = if special then 0 else 40 + 20 * ((day - 1) // 7),
		glimmers = if day == 28 then Login.DAY_28_GLIMMERS else 0,
		cosmetic = if special then special[(cycle - 1) % #special + 1] else nil,
	}
	-- A bigger pile mid-week.
	if not special and day % 7 == 4 then
		box.embers *= 2
	end
	return box
end

-- What a box pays a player who may already own its cosmetic: the
-- duplicate turns into Embers.
function Login.payout(box: Box, owned: { [string]: boolean }): (number, number, string?)
	local embers, cosmetic = box.embers, box.cosmetic
	if cosmetic and owned[cosmetic] then
		local def = Cosmetics.byId[cosmetic]
		embers += if def then Cosmetics.DUPLICATE_EMBERS[def.rarity] or 100 else 100
		cosmetic = nil
	end
	return embers, box.glimmers, cosmetic
end

function Login.streakEmbers(streak: number): number
	return Login.STREAK_EMBERS[((math.max(1, streak) - 1) % #Login.STREAK_EMBERS) + 1]
end

-- Whether this week's Ember Candle is still unlit.
function Login.candleReady(state: State, today: number): boolean
	return state.candleWeek ~= Daily.weekOf(today)
end

-- A login on `today`. Changes `state` and says what happened, or returns
-- nil if this player already logged in today.
function Login.onLogin(state: State, today: number): Login?
	if state.loginDay == today then
		return nil
	end
	local gap = if state.loginDay > 0 then today - state.loginDay else 0
	local candleUsed = false
	if gap == 1 then
		state.streak += 1
	elseif gap == 2 and Login.candleReady(state, today) then
		-- One missed day, and the candle burns in its place.
		state.streak += 1
		state.candleWeek = Daily.weekOf(today)
		candleUsed = true
	else
		state.streak = 1
	end
	state.loginDay = today
	return {
		streak = state.streak,
		streakEmbers = Login.streakEmbers(state.streak),
		candleUsed = candleUsed,
		welcomeBack = gap >= Login.WELCOME_DAYS,
		daysAway = gap,
	}
end

-- XP multiplier from First Light (the first climb each day) and the
-- welcome-back days. They do not stack: double is the most.
function Login.xpScale(firstLight: boolean, boosted: boolean): number
	return if firstLight or boosted then 2 else 1
end

return Login
