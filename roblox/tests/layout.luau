-- Works out where Roblox would put every piece of an interface, for Lune,
-- whose instances have no AbsolutePosition or AbsoluteSize. The screen
-- tests use it to check that things fit, and tools/preview.luau to draw the
-- screens without Studio.
--
-- It knows the layout objects this game uses: UIScale, UIPadding,
-- UIListLayout (with wrapping), UIGridLayout, UISizeConstraint,
-- UITextSizeConstraint, AutomaticSize and scrolling frames. Text is measured
-- with the real fonts' widths (tests/font_widths.json).

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Layout = {}

local FONTS = serde.decode("json", fs.readFile("tests/font_widths.json"))
local SUB = { SourceSansSemibold = "SourceSansBold", MerriweatherBold = "Merriweather" }

export type Rect = {
	x: number,
	y: number,
	w: number,
	h: number,
	scale: number,
	text: { size: number, lines: { string } }?,
	canvas: number?, -- a scrolling frame's height of content
}

local function fontOf(item): any
	local name = item.Font.Name
	return FONTS[name] or FONTS[SUB[name] or "SourceSans"]
end

local function widthOf(font, text: string, size: number): number
	local em, w = size / font.line, 0
	for _, code in utf8.codes(text) do
		w += font.w[utf8.char(code)] or 0.55
	end
	return w * em
end

-- Breaks text into lines at spaces, the way TextWrapped does.
local function wrap(font, text: string, size: number, width: number?): ({ string }, number)
	local lines, widest = {}, 0
	for _, paragraph in string.split(text, "\n") do
		local current = ""
		if width then
			for word in string.gmatch(paragraph, "%S+") do
				local longer = if current == "" then word else current .. " " .. word
				if current ~= "" and widthOf(font, longer, size) > width + 0.01 then
					table.insert(lines, current)
					current = word
				else
					current = longer
				end
			end
		else
			current = paragraph
		end
		table.insert(lines, current)
	end
	for _, line in lines do
		widest = math.max(widest, widthOf(font, line, size))
	end
	return lines, widest
end

local function plain(item): string
	local text = item.Text
	if item:IsA("TextBox") and text == "" then
		text = item.PlaceholderText
	end
	if item.RichText then
		text = string.gsub(text, "<[^>]+>", "")
		text = string.gsub(text, "&(%a+);", { lt = "<", gt = ">", amp = "&" })
	end
	return text
end

local function isText(item): boolean
	return item:IsA("TextLabel") or item:IsA("TextButton") or item:IsA("TextBox")
end

local function padding(item, w: number, h: number, scale: number): (number, number, number, number)
	local p = item:FindFirstChildOfClass("UIPadding")
	if not p then
		return 0, 0, 0, 0
	end
	return p.PaddingLeft.Scale * w + p.PaddingLeft.Offset * scale,
		p.PaddingTop.Scale * h + p.PaddingTop.Offset * scale,
		p.PaddingRight.Scale * w + p.PaddingRight.Offset * scale,
		p.PaddingBottom.Scale * h + p.PaddingBottom.Offset * scale
end

local function children(item, layout): { any }
	local list = {}
	for i, child in item:GetChildren() do
		if child:IsA("GuiObject") and (not layout or child.Visible) then
			table.insert(list, { item = child, order = if layout then child.LayoutOrder else 0, i = i })
		end
	end
	if layout then
		table.sort(list, function(a, b)
			return if a.order ~= b.order then a.order < b.order else a.i < b.i
		end)
	end
	local out = {}
	for _, entry in list do
		table.insert(out, entry.item)
	end
	return out
end

-- The rectangles of everything under `root`, on a screen this large.
function Layout.compute(root: any, width: number, height: number): { [any]: Rect }
	local rects: { [any]: Rect } = {}
	local memo: { [any]: { [string]: { number } } } = {}
	local measure, arrange

	-- Where a layout puts the children: a list of { item, x, y, w, h } and the
	-- content's extent.
	function arrange(item, innerW: number, innerH: number, scale: number): ({ any }, number, number)
		local list = item:FindFirstChildOfClass("UIListLayout")
		local grid = item:FindFirstChildOfClass("UIGridLayout")
		local out, right, bottom = {}, 0, 0
		if grid then
			local cw = grid.CellSize.X.Scale * innerW + grid.CellSize.X.Offset * scale
			local ch = grid.CellSize.Y.Scale * innerH + grid.CellSize.Y.Offset * scale
			local px, py = grid.CellPadding.X.Offset * scale, grid.CellPadding.Y.Offset * scale
			local columns = math.max(1, math.floor((innerW + px + 0.01) / (cw + px)))
			for i, child in children(item, grid) do
				local x, y = ((i - 1) % columns) * (cw + px), ((i - 1) // columns) * (ch + py)
				table.insert(out, { item = child, x = x, y = y, w = cw, h = ch })
				right, bottom = math.max(right, x + cw), math.max(bottom, y + ch)
			end
			return out, right, bottom
		end
		if list then
			local across = list.FillDirection.Name == "Horizontal"
			local gap = list.Padding.Offset * scale
			local rows = { { width = 0, height = 0 } :: any }
			local lineLimit = if across then innerW else innerH
			for _, child in children(item, list) do
				local w, h = measure(child, innerW, innerH, scale)
				local row = rows[#rows]
				local main, cross = if across then w else h, if across then h else w
				if list.Wraps and #row > 0 and row.width + gap + main > lineLimit + 0.01 then
					row = { width = 0, height = 0 }
					table.insert(rows, row)
				end
				row.width += (if #row > 0 then gap else 0) + main
				row.height = math.max(row.height, cross)
				table.insert(row, { item = child, w = w, h = h, main = main, cross = cross })
			end
			local crossAll = -gap
			for _, row in rows do
				crossAll += row.height + gap
			end
			crossAll = math.max(0, crossAll)
			local ha, va = list.HorizontalAlignment.Name, list.VerticalAlignment.Name
			local function along(name: string): number
				return if name == "Center" then 0.5 elseif name == "Right" or name == "Bottom" then 1 else 0
			end
			local mainAlign, crossAlign = along(if across then ha else va), along(if across then va else ha)
			local crossRoom = if across then innerH else innerW
			local at = (crossRoom - crossAll) * crossAlign
			for _, row in rows do
				local from = (lineLimit - row.width) * mainAlign
				local tall = if #rows == 1 then math.max(row.height, 0) else row.height
				for _, entry in row do
					if type(entry) == "table" then
						local off = at + (tall - entry.cross) * crossAlign
						entry.x, entry.y = if across then from else off, if across then off else from
						from += entry.main + gap
						table.insert(out, entry)
					end
				end
				at += row.height + gap
				if across then
					right, bottom = math.max(right, row.width), crossAll
				else
					right, bottom = crossAll, math.max(bottom, row.width)
				end
			end
			return out, right, bottom
		end
		for _, child in children(item) do
			local w, h = measure(child, innerW, innerH, scale)
			local at, anchor = child.Position, child.AnchorPoint
			local x = at.X.Scale * innerW + at.X.Offset * scale - anchor.X * w
			local y = at.Y.Scale * innerH + at.Y.Offset * scale - anchor.Y * h
			table.insert(out, { item = child, x = x, y = y, w = w, h = h })
			if child.Visible then
				right, bottom = math.max(right, x + w), math.max(bottom, y + h)
			end
		end
		return out, right, bottom
	end

	function measure(item, pw: number, ph: number, scale: number): (number, number)
		memo[item] = memo[item] or {}
		local key = `{pw}|{ph}|{scale}`
		local known = memo[item][key]
		if known then
			return known[1], known[2]
		end
		local own = item:FindFirstChildOfClass("UIScale")
		local k = if own then own.Scale else 1
		local s = scale * k
		local w = item.Size.X.Scale * pw * k + item.Size.X.Offset * s
		local h = item.Size.Y.Scale * ph * k + item.Size.Y.Offset * s
		local auto = item.AutomaticSize.Name
		if auto ~= "None" then
			local l, t, r, b = padding(item, w, h, s)
			local needW, needH
			if isText(item) then
				local font = fontOf(item)
				local size = item.TextSize * s
				local limit = if item.TextWrapped and auto == "Y" then w - l - r else nil
				local lines, widest = wrap(font, plain(item), size, limit)
				needW, needH = widest, if plain(item) == "" then 0 else #lines * size
				local _, cw, ch = arrange(item, w - l - r, h - t - b, s)
				needW, needH = math.max(needW, cw), math.max(needH, ch)
			else
				local _, cw, ch = arrange(item, w - l - r, h - t - b, s)
				needW, needH = cw, ch
			end
			if auto == "X" or auto == "XY" then
				w = math.max(w, needW + l + r)
			end
			if auto == "Y" or auto == "XY" then
				h = math.max(h, needH + t + b)
			end
		end
		local limit = item:FindFirstChildOfClass("UISizeConstraint")
		if limit then
			w = math.clamp(w, limit.MinSize.X * s, math.max(limit.MinSize.X, limit.MaxSize.X) * s)
			h = math.clamp(h, limit.MinSize.Y * s, math.max(limit.MinSize.Y, limit.MaxSize.Y) * s)
		end
		memo[item][key] = { w, h }
		return w, h
	end

	local function put(item, x: number, y: number, w: number, h: number, scale: number)
		local own = item:FindFirstChildOfClass("UIScale")
		local s = scale * if own then own.Scale else 1
		local rect: Rect = { x = x, y = y, w = w, h = h, scale = s }
		rects[item] = rect
		local l, t, r, b = padding(item, w, h, s)
		local innerW, innerH = w - l - r, h - t - b
		if isText(item) and plain(item) ~= "" then
			local font, text = fontOf(item), plain(item)
			local size = item.TextSize * s
			local lines
			if item.TextScaled then
				local limit = item:FindFirstChildOfClass("UITextSizeConstraint")
				local low, high = if limit then limit.MinTextSize else 1, if limit then limit.MaxTextSize else 100
				size = low * s
				for try = high, low, -1 do
					local tried, widest = wrap(font, text, try * s, innerW)
					if widest <= innerW + 0.5 and #tried * try * s <= innerH + 0.5 then
						size = try * s
						break
					end
				end
				lines = wrap(font, text, size, innerW)
			else
				lines = wrap(font, text, size, if item.TextWrapped then innerW else nil)
				if item.TextTruncate.Name == "AtEnd" and #lines == 1 and widthOf(font, lines[1], size) > innerW + 0.5 then
					local cut = lines[1]
					while #cut > 1 and widthOf(font, cut .. "…", size) > innerW do
						cut = string.sub(cut, 1, (utf8.offset(cut, -1) or #cut) - 1)
					end
					lines[1] = cut .. "…"
				end
			end
			rect.text = { size = size, lines = lines }
		end
		if item:IsA("ScrollingFrame") then
			local canvas = item.CanvasSize
			local cw = math.max(innerW, canvas.X.Scale * w + canvas.X.Offset * s)
			x -= item.CanvasPosition.X * s
			y -= item.CanvasPosition.Y * s
			innerW = if canvas.X.Offset > 0 then cw - l - r else innerW
		end
		local placed, _, bottom = arrange(item, innerW, innerH, s)
		rect.canvas = bottom + t + b
		for _, entry in placed do
			put(entry.item, x + l + entry.x, y + t + entry.y, entry.w, entry.h, s)
		end
	end

	for _, gui in root:GetChildren() do
		if gui:IsA("ScreenGui") then
			rects[gui] = { x = 0, y = 0, w = width, h = height, scale = 1 }
			local placed = arrange(gui, width, height, 1)
			for _, entry in placed do
				put(entry.item, entry.x, entry.y, entry.w, entry.h, 1)
			end
		end
	end
	return rects
end

Layout.widthOf = widthOf
Layout.fontOf = fontOf

return Layout
