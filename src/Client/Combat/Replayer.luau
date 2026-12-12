--!strict
-- Plays a combat log in the 3D arena on its own clock (tick = seconds since start x 30). It only READS the log: positions,
-- Health and deaths come from the events, never from a simulation. Presentation follows the contract in ARCHITECTURE: an
-- attack winds up (melee lunge) and, at range, flies a projectile for `flight` ticks to land on the event's tick; a spell
-- channels for `windup` ticks (glow + its name), then marks every target with a ring. DoTs tint the target, shields wrap it,
-- deaths fade, overtime and the result show as a banner. A cue more than a second late applies its state with no effects.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Arena = require(script.Parent.Parent:WaitForChild("Board"):WaitForChild("Arena"))
local HexLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("HexLayout"))
local BoardView = require(script.Parent.Parent:WaitForChild("Board"):WaitForChild("BoardView"))
local ReplayTiming =
	require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("ReplayTiming"))
local Ui = require(script.Parent.Parent:WaitForChild("Ui"))
local UnitModel = require(script.Parent.Parent:WaitForChild("Board"):WaitForChild("UnitModel"))

local TICKS_PER_SECOND = 30
local LATE = TICKS_PER_SECOND -- cues later than this skip their effects
local CHEST = Vector3.new(0, 2.2, 0)
local LUNGE = 1.4

local DAMAGE_COLOR: { [string]: Color3 } = {
	Physical = Color3.fromRGB(255, 160, 100),
	Magic = Ui.MAGIC,
	True = Color3.new(1, 1, 1),
}
local DOT_COLOR: { [string]: Color3 } = {
	Burn = Color3.fromRGB(255, 120, 40),
	Poison = Color3.fromRGB(120, 210, 60),
	Bleed = Color3.fromRGB(200, 30, 40),
	Drain = Color3.fromRGB(150, 70, 200),
}
local SPELL = Color3.fromRGB(200, 140, 255)
local PASSIVE = Color3.fromRGB(255, 215, 120)
local STAT_LABEL: { [string]: string } = { AttackDamage = "AD", Armor = "Armor", MagicResist = "MR" }
local SHIELD = Color3.fromRGB(150, 200, 255)

type Fighter = {
	model: UnitModel.UnitModel,
	side: string,
	feet: CFrame, -- where it stands (the hex it moved to last)
	maxHp: number,
	manaMax: number,
	dead: boolean,
	dotUntil: number,
	dotColor: Color3?,
	shields: { { part: Part, left: number, expires: number } },
}

local Replayer = {}
Replayer.__index = Replayer

export type Replayer = typeof(setmetatable(
	{} :: {
		folder: Folder,
		banner: TextLabel,
		subtitle: TextLabel,
		log: any,
		mySide: string,
		cues: { ReplayTiming.Cue },
		index: number,
		start: number,
		fighters: { [number]: Fighter },
		active: boolean,
	},
	Replayer
))

function Replayer.new(world: Instance, hud: GuiObject): Replayer
	local folder = Instance.new("Folder")
	folder.Name = "Replay"
	folder.Parent = world
	local banner = Ui.Label(hud, "", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.4, 0.09),
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		ZIndex = 15,
	})
	local subtitle = Ui.Label(hud, "", {
		Name = "ReplayStatus",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.075),
		Size = UDim2.fromScale(0.25, 0.04),
		TextStrokeTransparency = 0.2,
		ZIndex = 15,
	})
	return setmetatable({
		folder = folder,
		banner = banner,
		subtitle = subtitle,
		log = nil,
		mySide = "A",
		cues = {},
		index = 1,
		start = 0,
		fighters = {},
		active = false,
	}, Replayer)
end

function Replayer.Active(self: Replayer): boolean
	return self.active
end

local function flash(self: Replayer, text: string, color: Color3, hold: number)
	local b = self.banner
	b.Text = text
	b.TextColor3 = color
	b.TextTransparency = 0
	b.TextStrokeTransparency = 0
	TweenService:Create(
		b,
		TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, hold),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
end

function Replayer.Stop(self: Replayer)
	self.active = false
	self.log = nil
	self.fighters = {}
	self.folder:ClearAllChildren()
	self.banner.TextTransparency = 1
	self.banner.TextStrokeTransparency = 1
	self.subtitle.Text = ""
end

-- Starts `log` from the viewer's side ("A" = home, "B" = away).
function Replayer.Play(self: Replayer, log: any, mySide: string)
	self:Stop()
	self.log = log
	self.mySide = mySide
	self.cues = ReplayTiming.Cues(log.events)
	self.index = 1
	self.start = os.clock()
	self.active = true
	for _, u in log.units do
		local model = UnitModel.new(self.folder, u, u.side == mySide)
		local feet = BoardView.Facing(Arena.HexPosition(u.x, u.y), u.side)
		model:SetCFrame(feet)
		model:SetHp(u.hp / math.max(1, u.maxHp))
		model:SetMana(u.mana, u.manaMax)
		self.fighters[u.id] = {
			model = model,
			side = u.side,
			feet = feet,
			maxHp = math.max(1, u.maxHp),
			manaMax = u.manaMax,
			dead = false,
			dotUntil = -1,
			dotColor = nil,
			shields = {},
		}
	end
	self.subtitle.Text = "FIGHT"
	self.subtitle.TextColor3 = Ui.TEXT
end

-- ---- effects ----

local function popup(f: Fighter, text: string, color: Color3, big: boolean?)
	local gui = Instance.new("BillboardGui")
	gui.Size = if big then UDim2.fromOffset(150, 34) else UDim2.fromOffset(80, 24)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Adornee = f.model.body
	gui.StudsOffsetWorldSpace = Vector3.new((math.random() - 0.5) * 2, 4, 0)
	local label = Ui.Label(gui, text, { TextColor3 = color, TextStrokeTransparency = 0.2, Font = Enum.Font.GothamBold })
	gui.Parent = f.model.model
	local info = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(gui, info, { StudsOffsetWorldSpace = gui.StudsOffsetWorldSpace + Vector3.new(0, 4, 0) }):Play()
	local fade = TweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 })
	fade.Completed:Connect(function()
		gui:Destroy()
	end)
	fade:Play()
end

local function fxPart(self: Replayer, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Parent = self.folder
	return p
end

local function fadeAway(p: BasePart, seconds: number, goal: { [string]: any })
	goal.Transparency = 1
	local t = TweenService:Create(p, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	t.Completed:Connect(function()
		p:Destroy()
	end)
	t:Play()
end

local function sideColor(self: Replayer, f: Fighter): Color3
	return if f.side == self.mySide then Ui.GOOD else Ui.BAD
end

local function windup(self: Replayer, e: any)
	local a, t = self.fighters[e.unit], self.fighters[e.target]
	if a == nil or t == nil or a.dead then
		return
	end
	local here = a.feet.Position
	local there = t.feet.Position
	local dir = (there - here) * Vector3.new(1, 0, 1)
	if dir.Magnitude < 1e-3 then
		return
	end
	a.feet = CFrame.lookAt(here, here + dir)
	local seconds = math.max(1, e.windup) / TICKS_PER_SECOND
	if (e.flight or 0) > 0 then
		a.model:SetCFrame(a.feet)
		a.model:MoveTo(a.feet * CFrame.new(0, 0, 0.4), seconds * 0.6)
	else
		a.model:SetCFrame(a.feet)
		a.model:MoveTo(a.feet * CFrame.new(0, 0, -LUNGE), seconds)
	end
end

local function launch(self: Replayer, e: any)
	local a, t = self.fighters[e.unit], self.fighters[e.target]
	if a == nil or t == nil then
		return
	end
	local from = a.feet.Position + CHEST
	local to = t.feet.Position + CHEST
	local ball = fxPart(self, Enum.PartType.Ball, Vector3.one * 0.7, CFrame.new(from), sideColor(self, a))
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Position, a1.Position = Vector3.new(0.3, 0, 0), Vector3.new(-0.3, 0, 0)
	a0.Parent, a1.Parent = ball, ball
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Color = ColorSequence.new(sideColor(self, a))
	trail.Lifetime = 0.15
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Parent = ball
	local tween = TweenService:Create(
		ball,
		TweenInfo.new(e.flight / TICKS_PER_SECOND, Enum.EasingStyle.Linear),
		{ CFrame = CFrame.new(to) }
	)
	tween.Completed:Connect(function()
		ball:Destroy()
	end)
	tween:Play()
end

local function impact(self: Replayer, e: any, late: boolean)
	local a = self.fighters[e.unit]
	if a and not a.dead then
		a.model:MoveTo(a.feet, 0.12)
	end
	if not late and e.miss then
		local t = self.fighters[e.target]
		if t then
			popup(t, "miss", Ui.DIM)
		end
	end
end

local function channel(self: Replayer, e: any)
	local f = self.fighters[e.unit]
	if f == nil or f.dead then
		return
	end
	local glow = Instance.new("Highlight")
	glow.Adornee = f.model.model
	glow.FillColor = SPELL
	glow.OutlineColor = SPELL
	glow.FillTransparency = 0.45
	glow.DepthMode = Enum.HighlightDepthMode.Occluded
	glow.Parent = f.model.model
	task.delay((math.max(1, e.windup) / TICKS_PER_SECOND) + 0.25, function()
		glow:Destroy()
	end)
	popup(f, e.ability, SPELL, true)
end

local function cast(self: Replayer, e: any)
	local caster = self.fighters[e.unit]
	for _, id in e.targets do
		local t = self.fighters[id]
		if t then
			local at = t.feet.Position + Vector3.new(0, 0.1, 0)
			local ring = fxPart(
				self,
				Enum.PartType.Cylinder,
				Vector3.new(0.2, 3, 3),
				CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)),
				SPELL
			)
			ring.Transparency = 0.2
			fadeAway(ring, 0.6, { Size = Vector3.new(0.2, 7, 7) })
			if caster and caster ~= t then
				local from = caster.feet.Position + CHEST
				local to = t.feet.Position + CHEST
				local beam = fxPart(
					self,
					Enum.PartType.Block,
					Vector3.new(0.25, 0.25, (to - from).Magnitude),
					CFrame.lookAt((from + to) / 2, to),
					SPELL
				)
				beam.Transparency = 0.3
				fadeAway(beam, 0.35, {})
			end
		end
	end
end

local function hitFlash(f: Fighter)
	f.model.head.Color = Color3.new(1, 1, 1)
	task.delay(0.08, function()
		f.model.head.Color = f.model.color:Lerp(Color3.new(1, 1, 1), 0.25)
	end)
end

local function shieldsTake(f: Fighter, absorbed: number)
	while absorbed > 0 and #f.shields > 0 do
		local s = f.shields[1]
		local used = math.min(absorbed, s.left)
		s.left -= used
		absorbed -= used
		if s.left <= 0 then
			fadeAway(s.part, 0.25, {})
			table.remove(f.shields, 1)
		end
	end
end

local function die(self: Replayer, f: Fighter, late: boolean)
	f.dead = true
	for _, s in f.shields do
		s.part:Destroy()
	end
	f.shields = {}
	if late then
		f.model:SetFade(1)
		return
	end
	f.model:Tint(Color3.fromRGB(60, 60, 60))
	local fade = Instance.new("NumberValue")
	fade.Changed:Connect(function(v: number)
		f.model:SetFade(v)
	end)
	local tween = TweenService:Create(fade, TweenInfo.new(0.7), { Value = 1 })
	tween.Completed:Connect(function()
		fade:Destroy()
	end)
	tween:Play()
	f.model:MoveTo(f.feet * CFrame.new(0, -1.5, 0), 0.7)
	popup(f, "✖", sideColor(self, f), true)
end

local function apply(self: Replayer, c: ReplayTiming.Cue, now: number)
	local e = c.event
	local late = now - c.at > LATE
	local kind = c.kind
	if kind == "Windup" then
		if not late then
			windup(self, e)
		end
	elseif kind == "Launch" then
		if not late then
			launch(self, e)
		end
	elseif kind == "Impact" then
		impact(self, e, late)
	elseif kind == "Channel" then
		if not late then
			channel(self, e)
		end
	elseif kind == "Cast" then
		if not late then
			cast(self, e)
		end
	elseif kind == "Move" then
		local f = self.fighters[e.unit]
		if f then
			local to = Arena.HexPosition(e.toX, e.toY)
			local here = f.feet.Position
			f.feet = if (to - here).Magnitude > 1e-3 then CFrame.lookAt(to, to + (to - here)) else f.feet
			if late then
				f.model:SetCFrame(f.feet)
			else
				f.model:SetCFrame(CFrame.lookAt(here, to))
				f.model:MoveTo(f.feet, e.duration / TICKS_PER_SECOND)
			end
		end
	elseif kind == "Damage" then
		local f = self.fighters[e.target]
		if f then
			f.model:SetHp(e.hp / f.maxHp)
			shieldsTake(f, e.absorbed)
			local total = e.amount + e.absorbed
			if not late and total > 0 then
				local color = if e.crit then Ui.SELECT else DAMAGE_COLOR[e.damageType] or Ui.TEXT
				local text = if e.cause == "Execute" then "EXECUTE" elseif e.crit then `{total}!` else tostring(total)
				popup(f, text, color, e.crit or e.cause == "Execute")
				hitFlash(f)
			end
		end
	elseif kind == "Heal" then
		local f = self.fighters[e.target]
		if f then
			f.model:SetHp(e.hp / f.maxHp)
			if not late and e.amount > 0 then
				popup(f, `+{e.amount}`, Ui.GOOD)
			end
		end
	elseif kind == "Shield" then
		local f = self.fighters[e.target]
		if f and not f.dead and e.amount > 0 then
			local bubble = fxPart(self, Enum.PartType.Ball, Vector3.one * 5.5, f.model.body.CFrame, SHIELD)
			bubble.Material = Enum.Material.ForceField
			bubble.Transparency = 0.2
			table.insert(f.shields, { part = bubble, left = e.amount, expires = e.expires })
			if not late then
				popup(f, `shield {e.amount}`, SHIELD)
			end
		end
	elseif kind == "Status" then
		local f = self.fighters[e.target]
		if f and not late and not f.dead then
			popup(f, string.lower(e.status), Ui.DIM)
		end
	elseif kind == "Dot" then
		local f = self.fighters[e.target]
		if f then
			f.dotUntil = math.max(f.dotUntil, e.tick + e.duration)
			f.dotColor = DOT_COLOR[e.visual] or DAMAGE_COLOR[e.damageType]
			if not f.dead then
				f.model:Tint(f.model.color:Lerp(f.dotColor or Ui.BAD, 0.6))
			end
		end
	elseif kind == "Mana" then
		local f = self.fighters[e.unit]
		if f then
			f.model:SetMana(e.mana, f.manaMax)
		end
	elseif kind == "Death" then
		local f = self.fighters[e.unit]
		if f then
			die(self, f, late)
		end
	elseif kind == "Dash" then
		local f = self.fighters[e.unit]
		if f then
			local to = Arena.HexPosition(e.toX, e.toY)
			local here = f.feet.Position
			f.feet = if (to - here).Magnitude > 1e-3 then CFrame.lookAt(to, to + (to - here)) else f.feet
			if late then
				f.model:SetCFrame(f.feet)
			else
				f.model:MoveTo(f.feet, math.max(1, e.duration) / TICKS_PER_SECOND)
			end
		end
	elseif kind == "Revive" then
		local f = self.fighters[e.unit]
		if f then
			f.model:SetFade(0)
			f.model:Tint(nil)
			f.model:SetCFrame(f.feet)
			f.model:SetHp(e.hp / f.maxHp)
			if not late then
				popup(f, "BACK UP", Ui.GOOD, true)
			end
		end
	elseif kind == "Area" then
		if not late then
			local radius = (e.radius + 0.5) * HexLayout.COLUMN
			local ring = fxPart(
				self,
				Enum.PartType.Cylinder,
				Vector3.new(0.2, 2, 2),
				CFrame.new(Arena.HexPosition(e.x, e.y) + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				if e.name == "Burst" then Ui.SELECT else SPELL
			)
			ring.Transparency = 0.25
			fadeAway(ring, 0.5, { Size = Vector3.new(0.2, radius * 2, radius * 2) })
		end
	elseif kind == "Passive" then
		local f = self.fighters[e.unit]
		if f then
			if e.name == "Revive" then
				-- Down, not dead: half faded until the Revive event.
				for _, s in f.shields do
					s.part:Destroy()
				end
				f.shields = {}
				f.model:SetHp(0)
				f.model:SetFade(0.6)
			end
			if not late then
				local text = if e.name == "Revive"
					then "DOWN..."
					elseif e.name == "Rockets" then "ROCKETS!"
					else string.upper(e.name)
				popup(f, text, PASSIVE, true)
			end
		end
	elseif kind == "Steal" then
		local thief, victim = self.fighters[e.source], self.fighters[e.target]
		if not late then
			local stat = STAT_LABEL[e.stat] or e.stat
			if thief then
				popup(thief, `+{e.amount} {stat}`, PASSIVE)
			end
			if victim then
				popup(victim, `-{e.amount} {stat}`, Ui.DIM)
			end
		end
	elseif kind == "Rally" then
		if not late then
			flash(self, if e.side == self.mySide then "RALLY!" else "ENEMY RALLY", Ui.SELECT, 0.4)
		end
	elseif kind == "Overtime" then
		self.subtitle.Text = "OVERTIME — every hit grows"
		self.subtitle.TextColor3 = Ui.BAD
		if not late then
			flash(self, "OVERTIME", Ui.BAD, 0.8)
		end
	elseif kind == "End" then
		local won = e.winner == self.mySide
		local text = if e.winner == "Draw" then "DRAW" elseif won then "VICTORY" else "DEFEAT"
		self.subtitle.Text = text
		self.subtitle.TextColor3 = if won then Ui.GOOD elseif e.winner == "Draw" then Ui.TEXT else Ui.BAD
		flash(self, text, self.subtitle.TextColor3, 1.5)
	end
end

-- Call every frame: plays every cue up to the replay clock, follows shields and DoT tints.
function Replayer.Step(self: Replayer)
	if not self.active then
		return
	end
	local now = (os.clock() - self.start) * TICKS_PER_SECOND
	while self.index <= #self.cues and self.cues[self.index].at <= now do
		apply(self, self.cues[self.index], now)
		self.index += 1
	end
	for _, f in self.fighters do
		if not f.dead and f.dotColor and now >= f.dotUntil then
			f.dotColor = nil
			f.model:Tint(nil)
		end
		for i = #f.shields, 1, -1 do
			local s = f.shields[i]
			if now >= s.expires then
				fadeAway(s.part, 0.25, {})
				table.remove(f.shields, i)
			else
				s.part.CFrame = f.model.body.CFrame
			end
		end
	end
end

return Replayer
