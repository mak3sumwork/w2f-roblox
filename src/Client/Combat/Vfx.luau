--!strict
-- The shared VFX set (ART_PIPELINE "VFX for units and spells"): projectile + trail, burst, ground ring, beam, heal sparkle,
-- shield pop, smoke puff. Built from Roblox's own particle textures (rbxasset://, nothing uploaded), recoloured by the
-- caller. Every effect is fire-and-forget: one-shot `Emit`, then it cleans itself up. Client only; it never decides anything.
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

local Vfx = {}

local function anchor(folder: Instance, at: Vector3): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.one * 0.2
	p.CFrame = CFrame.new(at)
	p.Parent = folder
	return p
end

local function neon(folder: Instance, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3): Part
	local p = anchor(folder, cf.Position)
	p.Shape = shape
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Transparency = 0
	return p
end

local function emitter(parent: Instance, texture: string, color: Color3, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Texture = texture
	e.Color = ColorSequence.new(color, Color3.new(1, 1, 1):Lerp(color, 0.5))
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.35, 0.6)
	e.Speed = NumberRange.new(8, 14)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0) })
	e.Drag = 4
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function fade(p: BasePart, seconds: number, goal: { [string]: any })
	goal.Transparency = 1
	local t = TweenService:Create(p, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	t.Completed:Connect(function()
		p:Destroy()
	end)
	t:Play()
end

local function light(parent: Instance, color: Color3, brightness: number, range: number, seconds: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Shadows = false
	l.Parent = parent
	TweenService:Create(l, TweenInfo.new(seconds), { Brightness = 0 }):Play()
end

-- A glowing bolt with a trail and sparks, from `from` to `to` in `seconds`. `big` for spells.
function Vfx.Projectile(folder: Instance, from: Vector3, to: Vector3, seconds: number, color: Color3, big: boolean?)
	local size = if big then 1.1 else 0.6
	local bolt = neon(folder, Enum.PartType.Ball, Vector3.one * size, CFrame.lookAt(from, to), color)
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Position, a1.Position = Vector3.new(0, size * 0.45, 0), Vector3.new(0, -size * 0.45, 0)
	a0.Parent, a1.Parent = bolt, bolt
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	trail.LightEmission = 1
	trail.Lifetime = if big then 0.25 else 0.14
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.FaceCamera = true
	trail.Parent = bolt
	if big then
		local sparks = emitter(bolt, SPARK, color, {
			Enabled = true,
			Rate = 40,
			Speed = NumberRange.new(1, 3),
			Lifetime = NumberRange.new(0.2, 0.35),
			Size = NumberSequence.new(0.6, 0),
		})
		sparks.LockedToPart = false
	end
	local tween = TweenService:Create(
		bolt,
		TweenInfo.new(math.max(0.03, seconds), Enum.EasingStyle.Linear),
		{ CFrame = CFrame.lookAt(to, to + (to - from)) }
	)
	tween.Completed:Connect(function()
		bolt:Destroy()
	end)
	tween:Play()
end

-- An impact: sparks flying out, a quick flash of light, a small expanding shell. `scale` 1 = a basic hit.
function Vfx.Burst(folder: Instance, at: Vector3, color: Color3, scale: number)
	local p = anchor(folder, at)
	local sparks = emitter(p, SPARK, color, {
		Speed = NumberRange.new(6 * scale, 12 * scale),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.1 * scale), NumberSequenceKeypoint.new(1, 0) }),
	})
	sparks:Emit(math.floor(8 + 8 * scale))
	light(p, color, 3 * scale, 6 + 4 * scale, 0.25)
	local shell = neon(folder, Enum.PartType.Ball, Vector3.one * scale, CFrame.new(at), color)
	shell.Transparency = 0.3
	fade(shell, 0.25, { Size = Vector3.one * 3.2 * scale })
	Debris:AddItem(p, 0.8)
end

-- A flat ring on the ground growing to `radius` studs (areas, spell marks).
function Vfx.Ring(folder: Instance, at: Vector3, radius: number, color: Color3, seconds: number)
	local flat = CFrame.new(at + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	local ring = neon(folder, Enum.PartType.Cylinder, Vector3.new(0.15, 1.5, 1.5), flat, color)
	ring.Transparency = 0.25
	fade(ring, seconds, { Size = Vector3.new(0.15, radius * 2, radius * 2) })
	local p = anchor(folder, at + Vector3.new(0, 0.5, 0))
	local dust = emitter(p, SPARK, color, {
		Speed = NumberRange.new(radius * 2, radius * 3),
		SpreadAngle = Vector2.new(5, 180),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = Vector3.new(0, -10, 0),
	})
	dust.Rotation = NumberRange.new(0, 360)
	dust:Emit(math.floor(6 + radius * 2))
	Debris:AddItem(p, 0.8)
end

-- A beam from `from` to `to` for `seconds` (targeted spells, tethers).
function Vfx.Beam(folder: Instance, from: Vector3, to: Vector3, color: Color3, seconds: number)
	local a, b = anchor(folder, from), anchor(folder, to)
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Parent, a1.Parent = a, b
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = a0, a1
	beam.Color = ColorSequence.new(Color3.new(1, 1, 1):Lerp(color, 0.4), color)
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Width0, beam.Width1 = 0.9, 0.5
	beam.Texture = SPARK
	beam.TextureMode = Enum.TextureMode.Wrap
	beam.TextureLength = 3
	beam.TextureSpeed = 4
	beam.Transparency = NumberSequence.new(0.05)
	beam.Parent = a
	local steps = 6
	for i = 1, steps do
		task.delay(seconds * i / steps, function()
			beam.Transparency = NumberSequence.new(math.min(1, 0.05 + i / steps))
		end)
	end
	Debris:AddItem(a, seconds + 0.05)
	Debris:AddItem(b, seconds + 0.05)
end

-- Green motes rising around a unit (heals).
function Vfx.Sparkle(folder: Instance, at: Vector3, color: Color3)
	local p = anchor(folder, at)
	local motes = emitter(p, SPARK, color, {
		Speed = NumberRange.new(3, 6),
		SpreadAngle = Vector2.new(30, 30),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = Vector3.new(0, 4, 0),
		Lifetime = NumberRange.new(0.6, 0.9),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) }),
		Drag = 1,
	})
	motes.Shape = Enum.ParticleEmitterShape.Cylinder
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	p.Size = Vector3.new(3, 1, 3)
	motes:Emit(12)
	Debris:AddItem(p, 1.2)
end

-- Swirling particles that hang on a caster while it channels.
function Vfx.Channel(folder: Instance, at: Vector3, color: Color3, seconds: number)
	local p = anchor(folder, at)
	local swirl = emitter(p, SPARK, color, {
		Enabled = true,
		Rate = 30,
		Speed = NumberRange.new(2, 4),
		SpreadAngle = Vector2.new(180, 180),
		Lifetime = NumberRange.new(0.3, 0.5),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) }),
	})
	swirl.Shape = Enum.ParticleEmitterShape.Sphere
	swirl.ShapeInOut = Enum.ParticleEmitterShapeInOut.InAndOut
	p.Size = Vector3.one * 4
	light(p, color, 2, 8, seconds + 0.2)
	task.delay(seconds, function()
		swirl.Enabled = false
	end)
	Debris:AddItem(p, seconds + 0.6)
end

-- A puff of dark smoke (deaths) or flames (burn ticks) at a point.
function Vfx.Puff(folder: Instance, at: Vector3, color: Color3, fire: boolean?)
	local p = anchor(folder, at)
	local puff = emitter(p, if fire then FIRE else SMOKE, color, {
		LightEmission = if fire then 1 else 0,
		Speed = NumberRange.new(2, 4),
		EmissionDirection = Enum.NormalId.Top,
		SpreadAngle = Vector2.new(40, 40),
		Lifetime = NumberRange.new(0.5, 0.9),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 3) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) }),
		Drag = 2,
	})
	puff.Color = ColorSequence.new(color)
	puff:Emit(if fire then 5 else 10)
	Debris:AddItem(p, 1.2)
end

return Vfx
