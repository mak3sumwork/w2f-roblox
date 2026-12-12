--!strict
-- The arena (7 x 8 hexes, odd-r rows) and the bench, drawn as flat GUI cells, plus the combat replay on top of them.
-- Planning: your board is arena rows 0..3 (y = 3 is the front row, nearest the middle). Combat: the replay draws the log's
-- units as coloured blocks. The away player sees the arena turned 180 degrees so its own units stay at the bottom.
-- The replay only READS the log (positions, Health, deaths); it never simulates.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Ui = require(script.Parent:WaitForChild("Ui"))

local COLUMNS, ROWS = 7, 8
local TICKS_PER_SECOND = 30
local CELL_W, CELL_H = 1 / (COLUMNS + 0.5), 1 / ROWS

export type UnitView = { id: number, champion: number, star: number, x: number, y: number, items: { number } }

type Block = { frame: Frame, hp: Frame, mana: Frame, maxHp: number, manaMax: number, mine: boolean }

local Arena = {}
Arena.__index = Arena

export type Arena = typeof(setmetatable(
	{} :: {
		board: Frame,
		cells: { [number]: TextButton }, -- key y * COLUMNS + x
		strokes: { [number]: UIStroke },
		benchSlots: { TextButton },
		benchStrokes: { UIStroke },
		layer: Frame,
		flip: boolean,
		replay: {
			log: any,
			start: number,
			index: number,
			blocks: { [number]: Block },
			banner: TextLabel,
			mySide: string,
		}?,
	},
	Arena
))

local function key(x: number, y: number): number
	return y * COLUMNS + x
end

-- Centre of arena hex (x, y) in the board frame's Scale, turned 180 degrees when flipped.
local function centre(x: number, y: number, flip: boolean): UDim2
	local cx = (x + 0.5 + (if y % 2 == 1 then 0.5 else 0)) * CELL_W
	local cy = (ROWS - 1 - y + 0.5) * CELL_H
	if flip then
		cx, cy = 1 - cx, 1 - cy
	end
	return UDim2.fromScale(cx, cy)
end

function Arena.new(
	board: Frame,
	bench: Frame,
	onCell: (x: number, y: number) -> (),
	onBench: (slot: number) -> ()
): Arena
	local self = setmetatable({
		board = board,
		cells = {},
		strokes = {},
		benchSlots = {},
		benchStrokes = {},
		layer = Ui.Frame(board, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5 }),
		flip = false,
		replay = nil,
	}, Arena)
	for y = 0, ROWS - 1 do
		for x = 0, COLUMNS - 1 do
			local cell = Ui.Button(board, "", function()
				onCell(x, y)
			end, {
				Name = `Hex{x}_{y}`,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromScale(CELL_W * 0.94, CELL_H * 0.9),
				ZIndex = 2,
			})
			self.cells[key(x, y)] = cell
			self.strokes[key(x, y)] = Ui.Stroke(cell, Ui.SELECT, 3)
		end
	end
	for slot = 0, 8 do
		local b = Ui.Button(bench, "", function()
			onBench(slot)
		end, {
			Name = `Bench{slot}`,
			Size = UDim2.fromScale(1 / 9 - 0.01, 0.9),
			Position = UDim2.fromScale(slot / 9 + 0.005, 0.05),
		})
		self.benchSlots[slot + 1] = b
		self.benchStrokes[slot + 1] = Ui.Stroke(b, Ui.SELECT, 3)
	end
	self:Layout(false)
	return self
end

-- Places the cells for the current orientation and colours each half (yours / theirs).
function Arena.Layout(self: Arena, flip: boolean)
	self.flip = flip
	for y = 0, ROWS - 1 do
		for x = 0, COLUMNS - 1 do
			local cell = self.cells[key(x, y)]
			cell.Position = centre(x, y, flip)
			local mine = (y <= 3) ~= flip
			cell.BackgroundColor3 = if mine then Ui.CELL else Ui.CELL_ENEMY
		end
	end
end

local function unitText(u: UnitView): string
	local def = Data.champions[u.champion]
	local name = if def then def.name else `#{u.champion}`
	local items = if #u.items > 0 then ` +{#u.items}` else ""
	return `{name}\n{Ui.Stars(u.star)}{items}`
end

local function unitColor(u: UnitView): Color3
	local def = Data.champions[u.champion]
	return Ui.COST[if def then def.cost else 0] or Ui.CELL
end

-- Draws your board + bench (planning view). `selected` = the selected unit id (0 = none).
function Arena.ShowRoster(self: Arena, board: { UnitView }, bench: { UnitView }, selected: number)
	if self.replay == nil then
		self:Layout(false)
		for k, cell in self.cells do
			cell.Text = ""
			self.strokes[k].Enabled = false
		end
		for _, u in board do
			local k = key(u.x, u.y)
			local cell = self.cells[k]
			if cell then
				cell.Text = unitText(u)
				cell.BackgroundColor3 = unitColor(u)
				self.strokes[k].Enabled = u.id == selected
			end
		end
	end
	for i, slot in self.benchSlots do
		slot.Text = ""
		slot.BackgroundColor3 = Ui.CELL
		self.benchStrokes[i].Enabled = false
	end
	for _, u in bench do
		local slot = self.benchSlots[u.x + 1]
		if slot then
			slot.Text = unitText(u)
			slot.BackgroundColor3 = unitColor(u)
			self.benchStrokes[u.x + 1].Enabled = u.id == selected
		end
	end
end

function Arena.InReplay(self: Arena): boolean
	return self.replay ~= nil
end

local function bar(parent: Frame, color: Color3, y: number): Frame
	local back = Ui.Frame(parent, {
		BackgroundColor3 = Color3.new(0, 0, 0),
		Size = UDim2.fromScale(0.9, 0.1),
		Position = UDim2.fromScale(0.05, y),
		ZIndex = 7,
	})
	return Ui.Frame(back, { BackgroundColor3 = color, Size = UDim2.fromScale(1, 1), ZIndex = 8 })
end

-- Starts replaying `log`. `mySide` = "A" when you are home, "B" when away (then the arena is turned around).
function Arena.Play(self: Arena, log: any, mySide: string)
	self:Stop()
	self:Layout(mySide == "B")
	for k, cell in self.cells do
		cell.Text = ""
		self.strokes[k].Enabled = false
	end
	local blocks: { [number]: Block } = {}
	for _, u in log.units do
		local mine = u.side == mySide
		local def = Data.champions[u.champion] or Data.monsters[u.champion]
		local frame = Ui.Frame(self.layer, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromScale(CELL_W * 0.8, CELL_H * 0.8),
			Position = centre(u.x, u.y, self.flip),
			BackgroundColor3 = Ui.COST[if def then def.cost else 0] or Ui.CELL,
			ZIndex = 6,
		})
		Ui.Stroke(frame, if mine then Ui.GOOD else Ui.BAD, 2).Enabled = true
		Ui.Label(frame, `{u.name} {Ui.Stars(u.star)}`, {
			Size = UDim2.fromScale(1, 0.55),
			Position = UDim2.fromScale(0, 0.3),
			ZIndex = 7,
		})
		blocks[u.id] = {
			frame = frame,
			hp = bar(frame, if mine then Ui.GOOD else Ui.BAD, 0.05),
			mana = bar(frame, Ui.MAGIC, 0.85),
			maxHp = math.max(1, u.maxHp),
			manaMax = u.manaMax,
			mine = mine,
		}
		blocks[u.id].hp.Size = UDim2.fromScale(u.hp / math.max(1, u.maxHp), 1)
		blocks[u.id].mana.Size = UDim2.fromScale(if u.manaMax > 0 then u.mana / u.manaMax else 0, 1)
	end
	local banner = Ui.Label(self.layer, "", {
		Size = UDim2.fromScale(1, 0.12),
		Position = UDim2.fromScale(0, 0.44),
		ZIndex = 9,
		TextStrokeTransparency = 0,
	})
	self.replay = { log = log, start = os.clock(), index = 1, blocks = blocks, banner = banner, mySide = mySide }
end

function Arena.Stop(self: Arena)
	self.replay = nil
	Ui.Clear(self.layer)
end

local function float(self: Arena, at: Frame, text: string, color: Color3)
	local l = Ui.Label(self.layer, text, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(CELL_W, CELL_H * 0.45),
		Position = at.Position,
		TextColor3 = color,
		TextStrokeTransparency = 0.2,
		ZIndex = 10,
	})
	local goal =
		{ Position = at.Position - UDim2.fromScale(0, CELL_H * 0.7), TextTransparency = 1, TextStrokeTransparency = 1 }
	local tween = TweenService:Create(l, TweenInfo.new(0.9), goal)
	tween.Completed:Connect(function()
		l:Destroy()
	end)
	tween:Play()
end

local DAMAGE_COLOR: { [string]: Color3 } = {
	Physical = Color3.fromRGB(255, 150, 90),
	Magic = Ui.MAGIC,
	True = Color3.new(1, 1, 1),
}

local function handle(self: Arena, e: any, behind: boolean)
	local r = self.replay
	if r == nil then
		return
	end
	local kind = e.t
	if kind == "Move" then
		local b = r.blocks[e.unit]
		if b then
			local goal = centre(e.toX, e.toY, self.flip)
			if behind then
				b.frame.Position = goal
			else
				TweenService:Create(b.frame, TweenInfo.new(e.duration / TICKS_PER_SECOND), { Position = goal }):Play()
			end
		end
	elseif kind == "Damage" then
		local b = r.blocks[e.target]
		if b then
			b.hp.Size = UDim2.fromScale(e.hp / b.maxHp, 1)
			if not behind and e.amount + e.absorbed > 0 then
				local text = if e.crit then `{e.amount + e.absorbed}!` else tostring(e.amount + e.absorbed)
				float(self, b.frame, text, if e.crit then Ui.SELECT else DAMAGE_COLOR[e.damageType] or Ui.TEXT)
			end
		end
	elseif kind == "Heal" then
		local b = r.blocks[e.target]
		if b then
			b.hp.Size = UDim2.fromScale(e.hp / b.maxHp, 1)
			if not behind and e.amount > 0 then
				float(self, b.frame, `+{e.amount}`, Ui.GOOD)
			end
		end
	elseif kind == "Mana" then
		local b = r.blocks[e.unit]
		if b and b.manaMax > 0 then
			b.mana.Size = UDim2.fromScale(math.min(1, e.mana / b.manaMax), 1)
		end
	elseif kind == "SpellCast" then
		local b = r.blocks[e.unit]
		if b and not behind then
			float(self, b.frame, e.ability, Ui.ITEM)
		end
	elseif kind == "Death" then
		local b = r.blocks[e.unit]
		if b then
			b.frame.Visible = false
		end
	elseif kind == "Overtime" then
		r.banner.Text = "OVERTIME"
	elseif kind == "End" then
		local text = if e.winner == "Draw" then "DRAW" elseif e.winner == r.mySide then "VICTORY" else "DEFEAT"
		r.banner.Text = text
		r.banner.TextColor3 = if e.winner == r.mySide then Ui.GOOD elseif e.winner == "Draw" then Ui.TEXT else Ui.BAD
	end
end

-- Call every frame: applies every event up to the replay clock. Far behind = state only, no animations.
function Arena.Step(self: Arena)
	local r = self.replay
	if r == nil then
		return
	end
	local now = (os.clock() - r.start) * TICKS_PER_SECOND
	local events = r.log.events
	while r.index <= #events and events[r.index].tick <= now do
		local e = events[r.index]
		handle(self, e, now - e.tick > TICKS_PER_SECOND)
		r.index += 1
	end
end

return Arena
