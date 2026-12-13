--!strict
-- The fight recap, above the shop's right end (left of the player list): damage each of your units dealt in the last fight, as bars split by
-- damage type (physical, magic, true), sorted by total. It fills live as the replay plays (only what has happened so
-- far), stays open through the results, and folds to its header in Planning (click the header to open it again).
local Atoms = require(script.Parent:WaitForChild("Atoms"))
local Style = require(script.Parent:WaitForChild("Style"))

local Recap = {}

local WIDTH = 256
local ROW = 32
local MAX_ROWS = 8

local TYPE_COLOR: { [string]: Color3 } = {
	Physical = Style.PHYSICAL,
	Magic = Style.MAGIC,
	True = Color3.fromRGB(240, 240, 240),
}
local TYPES = { "Physical", "Magic", "True" }

export type Recap = {
	frame: Frame,
	Load: (log: any, mySide: string) -> (),
	Tick: (tick: number?) -> (),
	SetOpen: (open: boolean) -> (),
}

type Entry = { id: number, champion: number, star: number, total: number, by: { [string]: number } }

function Recap.new(root: Frame): Recap
	local frame = Style.Panel({
		Name = "Recap",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -(16 + 230 + 20), 1, -(262 + 34)),
		Size = UDim2.fromOffset(WIDTH, 34),
		ClipsDescendants = true,
		Visible = false,
		Parent = root,
	})
	local header = Style.new("TextButton", {
		Name = "Header",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Text = "",
		Size = UDim2.new(1, 0, 0, 34),
		Parent = frame,
	})
	Style.Text("DAMAGE DEALT", 13, {
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.DIM,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -40, 1, 0),
		Parent = header,
	})
	local chevron = Style.Text("▾", 16, {
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.DIM,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -30, 0, 0),
		Size = UDim2.new(0, 20, 1, 0),
		Parent = header,
	})
	local list = Style.new("Frame", {
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 34),
		Size = UDim2.new(1, -20, 0, MAX_ROWS * ROW),
		Parent = frame,
	}, { Style.list(Enum.FillDirection.Vertical, 2) })

	local entries: { [number]: Entry } = {}
	local events: { any } = {}
	local cursor = 1
	local open = true
	local loaded = false

	local function layout()
		local count = 0
		for _ in entries do
			count += 1
		end
		local rows = math.min(MAX_ROWS, count)
		local h = if open and rows > 0 then 34 + rows * (ROW + 2) + 8 else 34
		Style.tween(frame, 0.2, { Size = UDim2.fromOffset(WIDTH, h) })
		chevron.Text = if open then "▾" else "▸"
	end

	local function draw()
		for _, c in list:GetChildren() do
			if not c:IsA("UIListLayout") then
				c:Destroy()
			end
		end
		local sorted: { Entry } = {}
		local top = 1
		for _, e in entries do
			table.insert(sorted, e)
			top = math.max(top, e.total)
		end
		table.sort(sorted, function(a: Entry, b: Entry): boolean
			if a.total ~= b.total then
				return a.total > b.total
			end
			return a.id < b.id
		end)
		for i, e in sorted do
			if i > MAX_ROWS then
				break
			end
			local row = Style.new("Frame", {
				LayoutOrder = i,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, ROW),
				Parent = list,
			})
			Atoms.Portrait(e.champion, Vector2.new(28, 28), { Position = UDim2.fromOffset(0, 2), Parent = row })
			local def = Atoms.Champion(e.champion)
			Style.Text(if def then def.name else "?", 13, {
				FontFace = Style.BODY_BOLD,
				Position = UDim2.fromOffset(36, 0),
				Size = UDim2.new(1, -90, 0, 16),
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = row,
			})
			Style.Text(tostring(e.total), 15, {
				FontFace = Style.DISPLAY_BOLD,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.new(1, -54, 0, 0),
				Size = UDim2.fromOffset(54, 16),
				Parent = row,
			})
			local track = Style.new("Frame", {
				Position = UDim2.fromOffset(36, 19),
				Size = UDim2.new(1, -36, 0, 8),
				BackgroundColor3 = Style.INK,
				Parent = row,
			}, { Style.round(), Style.list(Enum.FillDirection.Horizontal, 0) })
			local width = e.total / top
			for t, kind in TYPES do
				local part = e.by[kind] or 0
				if part > 0 then
					Style.new("Frame", {
						LayoutOrder = t,
						BackgroundColor3 = TYPE_COLOR[kind],
						Size = UDim2.fromScale(width * part / math.max(1, e.total), 1),
						Parent = track,
					})
				end
			end
		end
		layout()
	end

	local function load(log: any, mySide: string)
		entries = {}
		events = {}
		cursor = 1
		for _, u in log.units do
			if u.side == mySide and not u.summon then
				entries[u.id] = { id = u.id, champion = u.champion, star = u.star, total = 0, by = {} }
			end
		end
		for _, e in log.events do
			if e.t == "Damage" and entries[e.source] then
				table.insert(events, e)
			end
		end
		loaded = true
		frame.Visible = true
		open = true
		draw()
	end

	local function tick(now: number?)
		if not loaded then
			return
		end
		local changed = false
		while cursor <= #events and (now == nil or events[cursor].tick <= now) do
			local e = events[cursor]
			local entry = entries[e.source]
			local dealt = e.amount + e.absorbed
			entry.total += dealt
			entry.by[e.damageType] = (entry.by[e.damageType] or 0) + dealt
			cursor += 1
			changed = true
		end
		if changed then
			draw()
		end
	end

	header.Activated:Connect(function()
		open = not open
		layout()
	end)
	header.MouseEnter:Connect(function()
		chevron.TextColor3 = Style.TEXT
	end)
	header.MouseLeave:Connect(function()
		chevron.TextColor3 = Style.DIM
	end)

	return {
		frame = frame,
		Load = load,
		Tick = tick,
		SetOpen = function(v: boolean)
			if open ~= v then
				open = v
				layout()
			end
		end,
	}
end

return Recap
