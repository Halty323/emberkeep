--!strict
-- A climber's dashes: usually one, two with Moth Wings, each coming back
-- on its own. The climber's screen and the server both keep one of these,
-- so a dash can start at once and still be checked.
--
-- A dash in use is the time it will be back; the rest are ready.

local Dashes = {}

export type Dashes = { back: { number } }

function Dashes.new(): Dashes
	return { back = {} }
end

local function settle(d: Dashes, now: number)
	while d.back[1] and d.back[1] <= now do
		table.remove(d.back, 1)
	end
end

-- How many are ready, of `count`.
function Dashes.ready(d: Dashes, now: number, count: number): number
	settle(d, now)
	return math.max(0, count - #d.back)
end

-- Spends one. False if none is ready. They come back one after the other,
-- `rest` seconds apart. `early` forgives a little the network ate.
function Dashes.use(d: Dashes, now: number, count: number, rest: number, early: number?): boolean
	settle(d, now + (early or 0))
	if #d.back >= count then
		return false
	end
	table.insert(d.back, math.max(now, d.back[#d.back] or 0) + rest)
	return true
end

-- Seconds until one is ready.
function Dashes.left(d: Dashes, now: number, count: number): number
	if Dashes.ready(d, now, count) > 0 then
		return 0
	end
	return d.back[#d.back - count + 1] - now
end

-- Second Wind: the last one spent is ready again at once.
function Dashes.give(d: Dashes)
	table.remove(d.back)
end

return Dashes
