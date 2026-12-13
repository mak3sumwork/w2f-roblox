--!strict
-- A unit in the world: a team disc at its feet (green = your side, red = the other side), its body, and a BillboardGui with
-- the name, star pips, item badges and the HP / mana bars (a fixed size in pixels, so it stays readable at the camera's
-- distance). The body is the unit's art (`Look.Unit(...).model` in ReplicatedStorage.Assets.Units, scaled to the
-- placeholder's height, feet on the ground, animated through an AnimationController) or, without art, the placeholder:
-- a game piece (pedestal ringed in the cost colour, body, trait band, head; bigger per star). Anchored root, no Humanoid, physics off; it only shows what it is
-- told. One Highlight per unit shows (strongest first) a hit flash, a cast glow, then a tint. The pivot is at the feet.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Look = require(script.Parent.Parent:WaitForChild("Look"))
local Ui = require(script.Parent.Parent:WaitForChild("Ui"))

local BODY = Vector3.new(3.2, 4, 3.2)
local HEAD = 2.3
local PEDESTAL = Color3.fromRGB(30, 34, 48)
local TEAM_MINE = Color3.fromRGB(96, 214, 150)
local TEAM_THEIRS = Color3.fromRGB(236, 92, 104)
local STAR_SCALE = { 1, 1.18, 1.36 }
local STAR_COLOR = { Color3.fromRGB(205, 140, 90), Color3.fromRGB(200, 210, 225), Color3.fromRGB(255, 215, 80) }

export type Info = { champion: number, star: number, items: { number }?, name: string? }

-- One part of the placeholder: where it sits from the body's centre; `tint` = recoloured by Tint (DoTs, death).
type Piece = { part: BasePart, offset: CFrame, tint: boolean }

local UnitModel = {}
UnitModel.__index = UnitModel

export type UnitModel = typeof(setmetatable(
	{} :: {
		model: Model,
		body: Part,
		pieces: { Piece },
		pieceColor: { [BasePart]: Color3 },
		disc: Part,
		parts: { BasePart },
		baseFade: { [BasePart]: number },
		art: Model?,
		artOffset: CFrame,
		look: Look.UnitLook?,
		animator: Animator?,
		tracks: { [string]: AnimationTrack },
		highlight: Highlight?,
		tint: Color3?,
		glow: Color3?,
		flashUntil: number,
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
	return Data.champions[champion] or Data.monsters[champion] or Data.specials[champion]
end

-- Readies a clone of a unit's art: no Humanoid or scripts, physics off, the root anchored (other parts stay loose only when animated
-- joints hold them: Motor6D, or AnimationConstraint in upgraded R15 rigs; a skinned mesh animates its Bones), scaled to `height` studs. Returns the pivot offset that puts its feet (bounding box bottom) on a feet CFrame.
local function fitArt(art: Model, height: number, yaw: number): CFrame
	local motors = false
	for _, d in art:GetDescendants() do
		if d:IsA("Humanoid") or d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
			motors = true
		end
	end
	local root = art.PrimaryPart or art:FindFirstChildWhichIsA("BasePart", true)
	for _, d in art:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d == root or not motors
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			d.CastShadow = true
		end
	end
	local _, size = art:GetBoundingBox()
	if size.Y > 0 then
		art:ScaleTo(art:GetScale() * height / size.Y)
	end
	local box, scaled = art:GetBoundingBox()
	local pivot = art:GetPivot()
	local feet = CFrame.new(box.Position - Vector3.new(0, scaled.Y / 2, 0)) * pivot.Rotation
	return CFrame.Angles(0, math.rad(yaw), 0) * feet:ToObjectSpace(pivot)
end

-- `mine` colours the HP bar (green = your side, red = the other side).
function UnitModel.new(parent: Instance, info: Info, mine: boolean): UnitModel
	local d = def(info.champion)
	local cost = if d then d.cost else 0
	local color = Ui.COST[cost] or Ui.CELL
	local scale = STAR_SCALE[info.star] or 1
	local model = Instance.new("Model")
	model.Name = info.name or (if d then d.name else `#{info.champion}`)

	local height = (BODY.Y + HEAD) * scale
	local look = Look.Unit(info.champion)
	local units = ReplicatedStorage:FindFirstChild("Assets")
		and (ReplicatedStorage :: any).Assets:FindFirstChild("Units")
	local source = if look and look.model and units then units:FindFirstChild(look.model) else nil
	local art: Model? = if source and source:IsA("Model") then source:Clone() else nil

	local body = part(model, "Body", Enum.PartType.Block, BODY * scale, color)
	body.Transparency = 1 -- the pivot and the bounds; the look is the pieces (placeholder) or the art
	local pieces: { Piece } = {}
	local parts: { BasePart } = {}
	local artOffset = CFrame.identity
	if art then
		art.Name = "Art"
		artOffset = fitArt(art, height, look and look.yaw or 0)
		art.Parent = model
		for _, inst in art:GetDescendants() do
			if inst:IsA("BasePart") then
				table.insert(parts, inst)
			end
		end
	else
		-- The placeholder game piece: a dark pedestal ringed in the cost colour, a rounded body in the cost colour with a band
		-- in its first trait's colour, and a lighter head. Offsets are from the body's centre.
		local half = BODY.Y * scale / 2
		local trait = Look.Color(info.champion)
		local function piece(
			name: string,
			shape: Enum.PartType,
			size: Vector3,
			offset: CFrame,
			c: Color3,
			tint: boolean,
			material: Enum.Material?
		)
			local p: BasePart = part(model, name, shape, size, c)
			if material then
				p.Material = material
			end
			table.insert(pieces, { part = p, offset = offset, tint = tint })
			table.insert(parts, p)
		end
		local upright = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's axis is X: stand it up
		local pedestal = 0.5 * scale
		piece(
			"Pedestal",
			Enum.PartType.Cylinder,
			Vector3.new(pedestal, 3.6 * scale, 3.6 * scale),
			CFrame.new(0, -half + pedestal / 2, 0) * upright,
			PEDESTAL,
			false
		)
		piece(
			"CostRing",
			Enum.PartType.Cylinder,
			Vector3.new(0.3 * scale, 4 * scale, 4 * scale),
			CFrame.new(0, -half + 0.15 * scale, 0) * upright,
			color,
			false
		)
		local torso = BODY.Y * scale - pedestal - 0.2 * scale
		piece(
			"Torso",
			Enum.PartType.Cylinder,
			Vector3.new(torso, 2.7 * scale, 2.7 * scale),
			CFrame.new(0, -half + pedestal + torso / 2, 0) * upright,
			color,
			true
		)
		piece(
			"Shoulders",
			Enum.PartType.Ball,
			Vector3.one * 2.7 * scale,
			CFrame.new(0, -half + pedestal + torso, 0),
			color,
			true
		)
		piece(
			"Band",
			Enum.PartType.Cylinder,
			Vector3.new(0.5 * scale, 2.84 * scale, 2.84 * scale),
			CFrame.new(0, -half + pedestal + torso * 0.55, 0) * upright,
			trait,
			false
		)
		piece(
			"Head",
			Enum.PartType.Ball,
			Vector3.one * HEAD * scale,
			CFrame.new(0, half + HEAD * scale * 0.32, 0),
			color:Lerp(Color3.new(1, 1, 1), 0.3),
			true
		)
	end
	local disc = part(
		model,
		"Team",
		Enum.PartType.Cylinder,
		Vector3.new(0.1, 4.6 * scale, 4.6 * scale),
		if mine then TEAM_MINE else TEAM_THEIRS
	)
	disc.Material = Enum.Material.Neon
	disc.Transparency = 0.55
	table.insert(parts, disc)
	model.PrimaryPart = body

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
		pieces = pieces,
		pieceColor = {},
		disc = disc,
		parts = parts,
		baseFade = {},
		art = art,
		artOffset = artOffset,
		look = look,
		animator = nil :: Animator?,
		tracks = {},
		highlight = nil :: Highlight?,
		tint = nil :: Color3?,
		glow = nil :: Color3?,
		flashUntil = 0,
		hp = hp,
		mana = mana,
		manaBack = manaBack,
		billboard = gui,
		color = color,
		move = nil,
	}, UnitModel)
	for _, p in parts do
		self.baseFade[p] = p.Transparency
	end
	if art then
		local controller = art:FindFirstChildOfClass("AnimationController") or Instance.new("AnimationController")
		controller.Parent = art
		local animator = controller:FindFirstChildOfClass("Animator") or Instance.new("Animator")
		animator.Parent = controller
		self.animator = animator
	end
	self:SetHp(1)
	self:SetMana(0, 0)
	model.Parent = parent
	self:Animate("idle")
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
	for _, piece in self.pieces do
		piece.part.CFrame = cf * piece.offset
	end
	local art = self.art
	if art then
		art:PivotTo(feet * self.artOffset)
	end
	self.disc.CFrame = feet * CFrame.new(0, 0.15, 0) * CFrame.Angles(0, 0, math.rad(90))
end

function UnitModel.Feet(self: UnitModel): CFrame
	return self.body.CFrame * CFrame.new(0, -self.body.Size.Y / 2, 0)
end

-- Slides the feet to `feet` over `seconds` (a CFrameValue drives every part); `walk` plays the walk animation meanwhile.
function UnitModel.MoveTo(self: UnitModel, feet: CFrame, seconds: number, walk: boolean?)
	if self.move then
		self.move:Cancel()
	end
	local value = Instance.new("CFrameValue")
	value.Value = self:Feet()
	value.Changed:Connect(function(cf: CFrame)
		self:_place(cf)
	end)
	local tween = TweenService:Create(value, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Value = feet })
	tween.Completed:Connect(function(state: Enum.PlaybackState)
		value:Destroy()
		if walk and state == Enum.PlaybackState.Completed then
			self:Animate("idle")
		end
	end)
	if walk then
		self:Animate("walk")
	end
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

local function refreshHighlight(self: UnitModel)
	local color: Color3? = nil
	local fill = 0.45
	if os.clock() < self.flashUntil then
		color, fill = Color3.new(1, 1, 1), 0.25
	elseif self.glow then
		color = self.glow
	elseif self.art and self.tint then
		color, fill = self.tint, 0.55
	end
	if color == nil then
		if self.highlight then
			self.highlight.Enabled = false
		end
		return
	end
	local h = self.highlight
	if h == nil then
		local made = Instance.new("Highlight")
		made.DepthMode = Enum.HighlightDepthMode.Occluded
		made.Adornee = self.model
		made.Parent = self.model
		self.highlight = made
		h = made
	end
	assert(h, "highlight")
	h.FillColor = color
	h.OutlineColor = color
	h.FillTransparency = fill
	h.OutlineTransparency = if self.glow or os.clock() < self.flashUntil then 0 else 1
	h.Enabled = true
end

-- Tints the unit (DoTs, death; nil = back to normal). The placeholder recolours its body, art gets a coloured overlay.
function UnitModel.Tint(self: UnitModel, color: Color3?)
	self.tint = color
	for _, piece in self.pieces do
		if piece.tint then
			local known: Color3? = self.pieceColor[piece.part]
			local base: Color3 = known or piece.part.Color
			self.pieceColor[piece.part] = base
			piece.part.Color = if color then base:Lerp(color, 0.85) else base
		end
	end
	refreshHighlight(self)
end

-- A glowing outline while a spell channels (nil = off).
function UnitModel.Glow(self: UnitModel, color: Color3?)
	self.glow = color
	refreshHighlight(self)
end

-- A short white flash (a hit landed).
function UnitModel.Flash(self: UnitModel)
	self.flashUntil = os.clock() + 0.08
	refreshHighlight(self)
	task.delay(0.09, function()
		if self.model.Parent then
			refreshHighlight(self)
		end
	end)
end

-- Fades the whole unit (0 = as built, 1 = gone).
function UnitModel.SetFade(self: UnitModel, fade: number)
	for _, p in self.parts do
		local base = self.baseFade[p] or 0
		p.Transparency = base + (1 - base) * fade
	end
	self.billboard.Enabled = fade < 0.5
	if self.highlight then
		self.highlight.Enabled = fade < 0.5 and self.highlight.Enabled
	end
end

local LOOPED = { idle = true, walk = true }

-- Plays one of the unit's animations ("idle" | "walk" | "attack" | "cast") if its art has that id; otherwise nothing.
-- `skip` starts it that many seconds in (a cast whose moment comes later than the channel allows). Returns the track.
function UnitModel.Animate(self: UnitModel, name: string, skip: number?): AnimationTrack?
	local look, animator = self.look, self.animator
	if look == nil or animator == nil then
		return nil
	end
	local id = (look :: any)[name] :: string?
	if id == nil or id == "" then
		return nil
	end
	local track: AnimationTrack? = self.tracks[name]
	if track == nil then
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		local ok, loaded = pcall(animator.LoadAnimation, animator, animation)
		if not ok then
			warn(`[W2F] animation {name} {id} did not load: {loaded}`)
			return nil
		end
		loaded.Looped = LOOPED[name] == true
		loaded.Priority = if LOOPED[name] then Enum.AnimationPriority.Core else Enum.AnimationPriority.Action
		self.tracks[name] = loaded
		track = loaded
	end
	assert(track, "track")
	if LOOPED[name] then
		for other, t in self.tracks do
			if other ~= name and LOOPED[other] and t.IsPlaying then
				t:Stop(0.15)
			end
		end
	end
	track:Play(0.1)
	if skip and skip > 0 then
		track.TimePosition = math.min(skip, track.Length)
	end
	return track
end

function UnitModel.Destroy(self: UnitModel)
	if self.move then
		self.move:Cancel()
	end
	self.model:Destroy()
end

return UnitModel
