--!strict
-- Numbers as players should read them: 11.6, not 11.600000000000001.

local Format = {}

-- At most `decimals` places, without trailing zeros: 12, 12.3, 0.43.
function Format.number(value: number, decimals: number?): string
	local places = decimals or 1
	local text = string.format(`%.{places}f`, value)
	if places > 0 then
		text = string.gsub(text, "0+$", "")
		text = string.gsub(text, "%.$", "")
	end
	if text == "-0" then
		text = "0"
	end
	return text
end

-- "once", "twice", "3 times".
function Format.times(n: number): string
	return if n == 1 then "once" elseif n == 2 then "twice" else `{n} times`
end

-- "Warm Wax", "Warm Wax and Twin Flame", "A, B and C".
function Format.list(names: { string }): string
	if #names < 2 then
		return names[1] or ""
	end
	return `{table.concat(names, ", ", 1, #names - 1)} and {names[#names]}`
end

return Format
