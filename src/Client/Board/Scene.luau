--!strict
-- The world around the board, set from code so git owns it (Lighting otherwise lives in the place file): a bright
-- afternoon over the floating island, and the island's moving parts: the waterfall pouring off the front-left edge
-- beside your bench (a sheet with the arena's own water texture scrolling down, foam at the lip, mist at the bottom),
-- brazier fires that flicker, the Sun Shrine's disc turning, the Moon Gate's moonstone bobbing with rocks orbiting it, and
-- the small islets drifting. Look only: nothing here touches the rules.
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local Scene = {}

local STUDS = 6.928 -- studs per metre of tools/blender/arena.py
-- The waterfall's lip (arena.py FALL, Blender metres, turned into Roblox: x stays, z = -y): it falls into the clouds.
local FALL = { x0 = -7.35, x1 = -5.85, z = 7.6, top = -0.97, bottom = -11.5 }
local BRAZIERS = { { -4.47, 5.0 }, { 4.47, 5.0 }, { -4.47, -5.0 }, { 4.47, -5.0 } } -- metres (x, z)

local function make<T>(class: string, props: { [string]: any }, parent: Instance?): T
	local inst = Instance.new(class)
	for k, v in props do
		(inst :: any)[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return (inst :: any) :: T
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
	Lighting.ClockTime = 14.3
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(112, 118, 132)
	Lighting.OutdoorAmbient = Color3.fromRGB(146, 150, 162)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.ExposureCompensation = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25
	Lighting.FogEnd = 100000
	make("Sky", { Name = "Sky", CelestialBodiesShown = true, SunAngularSize = 12, StarCount = 0 }, Lighting)
	make("Atmosphere", {
		Name = "Atmosphere",
		Density = 0.28,
		Offset = 0.15,
		Color = Color3.fromRGB(205, 220, 240),
		Decay = Color3.fromRGB(150, 170, 205),
		Glare = 0.15,
		Haze = 1.2,
	}, Lighting)
	make("ColorCorrectionEffect", {
		Name = "Grade",
		Brightness = 0.02,
		Contrast = 0.08,
		Saturation = 0.12,
		TintColor = Color3.fromRGB(255, 252, 246),
	}, Lighting)
	make("BloomEffect", { Name = "Bloom", Intensity = 0.4, Size = 20, Threshold = 1.7 }, Lighting)
	make("SunRaysEffect", { Name = "SunRays", Intensity = 0.04, Spread = 0.6 }, Lighting)
end

local function anchoredPart(props: { [string]: any }, parent: Instance): Part
	local p = make("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.SmoothPlastic,
	}, nil) :: Part
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- The waterfall: a tall sheet with the water texture on both faces, scrolled down every frame; foam and mist emitters.
local function waterfall(folder: Instance, waterTexture: string): { Texture }
	local x0, x1 = FALL.x0 * STUDS, FALL.x1 * STUDS
	local top, bottom = FALL.top * STUDS, FALL.bottom * STUDS
	local z = FALL.z * STUDS
	local sheet = anchoredPart({
		Name = "Waterfall",
		Size = Vector3.new(x1 - x0, top - bottom, 0.6),
		CFrame = CFrame.new((x0 + x1) / 2, (top + bottom) / 2, z),
		Color = Color3.fromRGB(110, 190, 215),
		Transparency = 0.15,
	}, folder)
	local textures: { Texture } = {}
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		table.insert(
			textures,
			make("Texture", {
				Texture = waterTexture,
				Face = face,
				StudsPerTileU = 9,
				StudsPerTileV = 14,
				Transparency = 0.05,
			}, sheet)
		)
	end
	local lip = anchoredPart({
		Name = "FoamLip",
		Size = Vector3.new(x1 - x0, 0.6, 0.6),
		CFrame = CFrame.new((x0 + x1) / 2, top - 0.3, z),
		Transparency = 1,
	}, folder)
	make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(240, 250, 255)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.6, 1.0),
		Rate = 30,
		Speed = NumberRange.new(4, 7),
		EmissionDirection = Enum.NormalId.Bottom,
		SpreadAngle = Vector2.new(20, 20),
		LightInfluence = 0.4,
	}, lip)
	local mist = anchoredPart({
		Name = "Mist",
		Size = Vector3.new(x1 - x0 + 6, 1, 6),
		CFrame = CFrame.new((x0 + x1) / 2, bottom + 2, z),
		Transparency = 1,
	}, folder)
	make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(235, 245, 255)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 6), NumberSequenceKeypoint.new(1, 14) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(2, 3.5),
		Rate = 12,
		Speed = NumberRange.new(2, 5),
		EmissionDirection = Enum.NormalId.Top,
		SpreadAngle = Vector2.new(60, 60),
		LightInfluence = 0.5,
	}, mist)
	return textures
end

-- Warm flickering lights in the corner braziers.
local function braziers(folder: Instance): { PointLight }
	local lights: { PointLight } = {}
	for _, xz in BRAZIERS do
		local p = anchoredPart({
			Name = "BrazierLight",
			Size = Vector3.one,
			CFrame = CFrame.new(xz[1] * STUDS, 1.35 * STUDS, xz[2] * STUDS),
			Transparency = 1,
		}, folder)
		table.insert(
			lights,
			make(
				"PointLight",
				{ Color = Color3.fromRGB(255, 160, 70), Brightness = 1.6, Range = 16, Shadows = false },
				p
			)
		)
		make("ParticleEmitter", {
			Texture = "rbxasset://textures/particles/fire_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(255, 190, 90), Color3.fromRGB(255, 90, 30)),
			LightEmission = 1,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0.2) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.35, 0.6),
			Rate = 22,
			Speed = NumberRange.new(2, 4),
			EmissionDirection = Enum.NormalId.Top,
			SpreadAngle = Vector2.new(10, 10),
		}, p)
	end
	return lights
end

-- The stage's named pieces, as models that can move as one (the importer wraps each mesh in "<Name>_Node").
local function piece(stage: Model, name: string): Model?
	local node = stage:FindFirstChild(name .. "_Node")
	return if node and node:IsA("Model") then node else nil
end

local function centreOf(m: Model): Vector3
	local cf, _ = m:GetBoundingBox()
	return cf.Position
end

-- Lights the world and starts the island's motion. `stage` = the arena model (nil = only the lighting).
function Scene.Apply(parent: Instance, stage: Model?)
	lighting()
	local folder = Instance.new("Folder")
	folder.Name = "Scene"
	folder.Parent = parent
	if stage == nil then
		return
	end
	local water = stage:FindFirstChild("Water_09", true)
	local textures: { Texture } = if water and water:IsA("MeshPart") then waterfall(folder, water.TextureID) else {}
	local lights = braziers(folder)

	local sun = piece(stage, "SunDisc")
	local moon = piece(stage, "Moonstone")
	local orbiters: { Model } = {}
	for k = 1, 3 do
		local o = piece(stage, `Orbiter{k}`)
		if o then
			table.insert(orbiters, o)
		end
	end
	local islets: { Model } = {}
	for k = 1, 4 do
		local m = piece(stage, `Islet{k}`)
		if m then
			table.insert(islets, m)
		end
	end
	local sunPivot = if sun then sun:GetPivot() else CFrame.identity
	local sunCentre = if sun then centreOf(sun) else Vector3.zero
	local moonPivot = if moon then moon:GetPivot() else CFrame.identity
	local moonCentre = if moon then centreOf(moon) else Vector3.zero
	local orbitBase: { { pivot: CFrame, offset: Vector3 } } = {}
	for _, o in orbiters do
		local c = centreOf(o)
		table.insert(
			orbitBase,
			{ pivot = o:GetPivot(), offset = Vector3.new(c.X - moonCentre.X, 0, c.Z - moonCentre.Z) }
		)
	end
	local isletBase: { CFrame } = {}
	for _, m in islets do
		table.insert(isletBase, m:GetPivot())
	end

	local t = 0
	RunService.Heartbeat:Connect(function(dt: number)
		t += dt
		for _, tex in textures do
			tex.OffsetStudsV = (tex.OffsetStudsV - dt * 22) % tex.StudsPerTileV
		end
		for i, l in lights do
			l.Brightness = 1.4 + 0.35 * math.sin(t * 9 + i * 1.7) + 0.2 * math.sin(t * 23 + i)
		end
		if sun then
			-- turn the disc in its own plane (it faces the board along z)
			local spin = CFrame.new(sunCentre) * CFrame.Angles(0, 0, t * 0.35) * CFrame.new(-sunCentre)
			sun:PivotTo(spin * sunPivot)
		end
		local bob = math.sin(t * 1.4) * 0.8
		if moon then
			local turn = CFrame.new(moonCentre) * CFrame.Angles(0, t * 0.6, 0) * CFrame.new(-moonCentre)
			moon:PivotTo(CFrame.new(0, bob, 0) * turn * moonPivot)
		end
		for i, o in orbiters do
			local base = orbitBase[i]
			local turned = CFrame.Angles(0, t * 0.7, 0):VectorToWorldSpace(base.offset)
			local move = turned - base.offset + Vector3.new(0, bob * 0.6 + math.sin(t * 2 + i) * 0.4, 0)
			o:PivotTo(CFrame.new(move) * base.pivot)
		end
		for i, m in islets do
			m:PivotTo(CFrame.new(0, math.sin(t * 0.5 + i * 1.9) * 1.6, 0) * isletBase[i])
		end
	end)
end

return Scene
