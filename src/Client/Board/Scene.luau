--!strict
-- The world around the arena, set from code so git owns it (Lighting lives in the place file otherwise): light, sky,
-- atmosphere and post effects, and the board's surroundings: the board floats over a deep haze, ringed below by a slow
-- celestial orrery (thin gold and pale rings with turning tick marks) and drifting motes. Client only, look only: nothing
-- here touches the rules. Replaces whatever the place file had under Lighting, so every place looks the same.
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local Scene = {}

local GOLD = Color3.fromRGB(226, 182, 96)
local PALE = Color3.fromRGB(150, 170, 220)
local VOID = Color3.fromRGB(13, 15, 26)

local function make<T>(class: string, props: { [string]: any }, parent: Instance): T
	local inst = Instance.new(class)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return (inst :: any) :: T
end

local function part(parent: Instance, props: { [string]: any }): Part
	local p = make("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.SmoothPlastic,
		TopSurface = Enum.SurfaceType.Smooth,
		BottomSurface = Enum.SurfaceType.Smooth,
	}, parent) :: Part
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

-- A thin glowing ring on the ground plane, made of short segments (a big cylinder shows its facets), in a Model so it can
-- turn as one. `gaps` leaves every n-th segment out (0 = none), which reads as a slow dashed orbit.
local function ring(
	parent: Instance,
	radius: number,
	width: number,
	y: number,
	color: Color3,
	transparency: number,
	gaps: number
): Model
	local model = Instance.new("Model")
	model.Name = "Ring"
	local count = math.max(48, math.floor(radius * 2.4))
	local chord = 2 * radius * math.sin(math.pi / count) + 0.05
	for i = 0, count - 1 do
		if gaps == 0 or i % gaps ~= 0 then
			local a = (i + 0.5) / count * math.pi * 2
			part(model, {
				Name = "Segment",
				Material = Enum.Material.Neon,
				Color = color,
				Transparency = transparency,
				Size = Vector3.new(width, 0.05, chord),
				CFrame = CFrame.new(math.cos(a) * radius, y, math.sin(a) * radius) * CFrame.Angles(0, -a, 0),
			})
		end
	end
	local pivot = part(model, { Name = "Pivot", Transparency = 1, Size = Vector3.one, CFrame = CFrame.new(0, y, 0) })
	model.PrimaryPart = pivot
	model.Parent = parent
	return model
end

-- Small marks around a circle (the orrery's hours), in a Model that can turn as one.
local function ticks(parent: Instance, radius: number, count: number, y: number, size: Vector3, color: Color3): Model
	local model = Instance.new("Model")
	model.Name = "Ticks"
	for i = 0, count - 1 do
		local a = i / count * math.pi * 2
		part(model, {
			Name = "Tick",
			Material = Enum.Material.Neon,
			Color = color,
			Transparency = 0.62,
			Size = size,
			CFrame = CFrame.new(math.cos(a) * radius, y, math.sin(a) * radius) * CFrame.Angles(0, -a, 0),
		})
	end
	local pivot = part(model, { Name = "Pivot", Transparency = 1, Size = Vector3.one, CFrame = CFrame.new(0, y, 0) })
	model.PrimaryPart = pivot
	model.Parent = parent
	return model
end

local function lighting()
	for _, child in Lighting:GetChildren() do
		if
			child:IsA("Sky")
			or child:IsA("Atmosphere")
			or child:IsA("PostEffect")
			or child:IsA("Clouds")
			or child.ClassName == "ColorGradingEffect"
		then
			child:Destroy()
		end
	end
	Lighting.ClockTime = 15.2
	Lighting.GeographicLatitude = 28
	Lighting.Brightness = 2.2
	Lighting.Ambient = Color3.fromRGB(52, 56, 76)
	Lighting.OutdoorAmbient = Color3.fromRGB(112, 118, 150)
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.35
	Lighting.ExposureCompensation = 0
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3
	Lighting.FogEnd = 100000

	make("Sky", { Name = "Sky", CelestialBodiesShown = false, StarCount = 0 }, Lighting)
	-- A deep, slightly violet haze instead of the default blue sky: it fills everything behind and under the board.
	make("Atmosphere", {
		Name = "Atmosphere",
		Density = 0.36,
		Offset = 0.12,
		Color = Color3.fromRGB(24, 28, 46),
		Decay = Color3.fromRGB(44, 34, 70),
		Glare = 0,
		Haze = 1.4,
	}, Lighting)
	make("ColorCorrectionEffect", {
		Name = "Grade",
		Brightness = 0.01,
		Contrast = 0.1,
		Saturation = -0.04,
		TintColor = Color3.fromRGB(255, 250, 244),
	}, Lighting)
	make("BloomEffect", { Name = "Bloom", Intensity = 0.6, Size = 24, Threshold = 1.4 }, Lighting)
end

-- The surroundings under and around the board. Returns the folder; the orrery turns on its own.
local function surroundings(parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = "Scene"
	-- The void floor far below, so the haze has something to fade.
	part(folder, {
		Name = "Void",
		Shape = Enum.PartType.Cylinder,
		Color = VOID,
		Size = Vector3.new(1, 900, 900),
		CFrame = CFrame.new(0, -70, 0) * CFrame.Angles(0, 0, math.rad(90)),
	})
	local y = -7
	ring(folder, 58, 0.3, y, GOLD, 0.72, 0)
	local orbit = ring(folder, 64, 0.16, y, PALE, 0.78, 3)
	ring(folder, 84, 0.2, y - 2, GOLD, 0.86, 0)
	local hours = ticks(folder, 61, 24, y, Vector3.new(1.6, 0.05, 0.3), GOLD)

	-- Motes drifting up through the haze around the board.
	local emitterPart = part(folder, {
		Name = "Motes",
		Transparency = 1,
		Size = Vector3.new(170, 1, 150),
		CFrame = CFrame.new(0, -24, 0),
	})
	make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 150), Color3.fromRGB(170, 190, 255)),
		LightEmission = 1,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.2, 0.45),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Transparency = NumberSequence.new(0.2),
		Lifetime = NumberRange.new(9, 14),
		Rate = 9,
		Speed = NumberRange.new(1.5, 3),
		SpreadAngle = Vector2.new(15, 15),
		EmissionDirection = Enum.NormalId.Top,
		LightInfluence = 0,
	}, emitterPart)

	folder.Parent = parent
	local orbitPivot = orbit:GetPivot()
	local hoursPivot = hours:GetPivot()
	local t = 0
	RunService.Heartbeat:Connect(function(dt: number)
		t += dt
		orbit:PivotTo(orbitPivot * CFrame.Angles(0, t * 0.03, 0))
		hours:PivotTo(hoursPivot * CFrame.Angles(0, -t * 0.015, 0))
	end)
	return folder
end

function Scene.Apply(parent: Instance): Folder
	lighting()
	return surroundings(parent)
end

return Scene
