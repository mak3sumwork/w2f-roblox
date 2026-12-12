--!strict
-- A placeholder unit: a team disc at its feet (green = your side, red = the other side), a body coloured by cost (bigger per
-- star), a head, and a BillboardGui with the name, star pips, item
-- badges and the HP / mana bars (a fixed size in pixels, so it stays readable at the camera's distance). Anchored, no Humanoid, physics off; it only shows what it is told. The pivot is at the feet.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Ui = require(script.Parent.Parent:WaitForChild("Ui"))

local BODY = Vector3.new(3.2, 4, 3.2)
local HEAD = 2.3
local STAR_SCALE = { 1, 1.18, 1.36 }
local STAR_COLOR = { Color3.fromRGB(205, 140, 90), Color3.fromRGB(200, 210, 225), Color3.fromRGB(255, 215, 80) }

export type Info = { champion: number, star: number, items: { number }?, name: string? }

local UnitModel = {}
UnitModel.__index = UnitModel

export type UnitModel = typeof(setmetatable(
	{} :: {
		model: Model,
		body: Part,
		head: Part,
		disc: Part,
		parts: { BasePart },
		hp: Frame,
		mana: Frame,
		manaBack: Frame,
		billboard: BillboardGui,
		color: Color3,
		move: Tween?,
	},
	UnitModel
))

local function part(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	p.Size = size
	p.Color = color
	p.Parent = parent
	return p
end

local function bar(parent: Instance, color: Color3, y: number, height: number): (Frame, Frame)
	local back = Instance.new("Frame")
	back.BorderSizePixel = 0
	back.BackgroundColor3 = Color3.new(0, 0, 0)
	back.BackgroundTransparency = 0.25
	back.Position = UDim2.fromScale(0.08, y)
	back.Size = UDim2.fromScale(0.84, height)
	back.Parent = parent
	local fill = Instance.new("Frame")
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = color
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = back
	return fill, back
end

local function def(champion: number): any
	return Data.champions[champion] or Data.monsters[champion]
end

-- `mine` colours the HP bar (green = your side, red = the other side).
function UnitModel.new(parent: Instance, info: Info, mine: boolean): UnitModel
	local d = def(info.champion)
	local cost = if d then d.cost else 0
	local color = Ui.COST[cost] or Ui.CELL
	local scale = STAR_SCALE[info.star] or 1
	local model = Instance.new("Model")
	model.Name = info.name or (if d then d.name else `#{info.champion}`)

	local body = part(model, "Body", Enum.PartType.Block, BODY * scale, color)
	local head =
		part(model, "Head", Enum.PartType.Ball, Vector3.one * HEAD * scale, color:Lerp(Color3.new(1, 1, 1), 0.25))
	local disc = part(
		model,
		"Team",
		Enum.PartType.Cylinder,
		Vector3.new(0.25, BODY.X * scale + 1.4, BODY.X * scale + 1.4),
		if mine then Ui.GOOD else Ui.BAD
	)
	disc.Transparency = 0.15
	model.PrimaryPart = body

	local height = (BODY.Y + HEAD) * scale
	local gui = Instance.new("BillboardGui")
	gui.Name = "Bars"
	gui.Size = UDim2.fromOffset(96, 46)
	gui.StudsOffsetWorldSpace = Vector3.new(0, height + 0.6, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 400
	gui.Adornee = body
	gui.Parent = model

	Ui.Label(gui, model.Name, { Name = "Name", Size = UDim2.fromScale(1, 0.34), TextStrokeTransparency = 0.3 })
	Ui.Label(gui, string.rep("★", info.star), {
		Name = "Stars",
		Position = UDim2.fromScale(0, 0.3),
		Size = UDim2.fromScale(1, 0.24),
		TextColor3 = STAR_COLOR[info.star] or Ui.TEXT,
		TextStrokeTransparency = 0.3,
	})
	local hp, _ = bar(gui, if mine then Ui.GOOD else Ui.BAD, 0.56, 0.16)
	local mana, manaBack = bar(gui, Ui.MAGIC, 0.74, 0.08)

	local items: { number } = info.items or {}
	for i, item in items do
		local itemDef = Data.items[item]
		local badge = Instance.new("TextLabel")
		badge.Name = `Item{i}`
		badge.BorderSizePixel = 0
		badge.BackgroundColor3 = Ui.ITEM
		badge.TextColor3 = Color3.new(0, 0, 0)
		badge.Font = Enum.Font.GothamBold
		badge.TextScaled = true
		badge.Text = if itemDef then string.sub(itemDef.name, 1, 2) else "?"
		badge.AnchorPoint = Vector2.new(0.5, 0)
		badge.Position = UDim2.fromScale(0.5 + (i - (#items + 1) / 2) * 0.2, 0.84)
		badge.Size = UDim2.fromScale(0.18, 0.16)
		badge.Parent = gui
	end

	local self = setmetatable({
		model = model,
		body = body,
		head = head,
		disc = disc,
		parts = { body, head, disc } :: { BasePart },
		hp = hp,
		mana = mana,
		manaBack = manaBack,
		billboard = gui,
		color = color,
		move = nil,
	}, UnitModel)
	self:SetHp(1)
	self:SetMana(0, 0)
	model.Parent = parent
	return self
end

local function bodyCFrame(self: UnitModel, feet: CFrame): CFrame
	return feet * CFrame.new(0, self.body.Size.Y / 2, 0)
end

-- Places the feet at `feet` (position + facing). Stops a running move.
function UnitModel.SetCFrame(self: UnitModel, feet: CFrame)
	if self.move then
		self.move:Cancel()
		self.move = nil
	end
	self:_place(feet)
end

function UnitModel._place(self: UnitModel, feet: CFrame)
	local cf = bodyCFrame(self, feet)
	self.body.CFrame = cf
	self.head.CFrame = cf * CFrame.new(0, self.body.Size.Y / 2 + self.head.Size.Y / 2 - 0.1, 0)
	self.disc.CFrame = feet * CFrame.new(0, 0.15, 0) * CFrame.Angles(0, 0, math.rad(90))
end

function UnitModel.Feet(self: UnitModel): CFrame
	return self.body.CFrame * CFrame.new(0, -self.body.Size.Y / 2, 0)
end

-- Walks the feet to `feet` over `seconds` (a CFrameValue drives both parts).
function UnitModel.MoveTo(self: UnitModel, feet: CFrame, seconds: number)
	if self.move then
		self.move:Cancel()
	end
	local value = Instance.new("CFrameValue")
	value.Value = self:Feet()
	value.Changed:Connect(function(cf: CFrame)
		self:_place(cf)
	end)
	local tween = TweenService:Create(value, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Value = feet })
	tween.Completed:Connect(function()
		value:Destroy()
	end)
	self.move = tween
	tween:Play()
end

function UnitModel.SetHp(self: UnitModel, fraction: number)
	self.hp.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
end

function UnitModel.SetMana(self: UnitModel, mana: number, manaMax: number)
	self.manaBack.Visible = manaMax > 0
	self.mana.Size = UDim2.fromScale(if manaMax > 0 then math.clamp(mana / manaMax, 0, 1) else 0, 1)
end

-- Colours the body (nil = back to the cost colour).
function UnitModel.Tint(self: UnitModel, color: Color3?)
	self.body.Color = color or self.color
end

-- Fades the whole unit (0 = solid, 1 = gone).
function UnitModel.SetFade(self: UnitModel, fade: number)
	for _, p in self.parts do
		p.Transparency = fade
	end
	self.billboard.Enabled = fade < 0.5
end

function UnitModel.Destroy(self: UnitModel)
	if self.move then
		self.move:Cancel()
	end
	self.model:Destroy()
end

return UnitModel
