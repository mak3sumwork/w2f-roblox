--!strict
-- The arena: the user's floating-island stage (`ReplicatedStorage.Assets.Arena`, made by tools/blender/arena.py and imported
-- once; the board's floor is at y = 0, centred on the origin, home side toward +z) plus the parts the game draws on it:
-- the drag grid (thin hex outlines on the viewer's half and outlines round the viewer's bench slots, shown only while a
-- unit is held; the spot under it lights gold, a bad spot red) and the gold coins hovering over each player's five
-- sockets (one per 10 gold). Picking does not raycast parts: the pointer ray meets the ground plane and HexLayout says
-- which hex or bench slot is there. The arena never turns with the viewer: a viewer on side B looks from the other end.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local HexLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("HexLayout"))

local GROUND_Y = 0 -- the board's floor: units stand here
local STUDS = 6.928 -- studs per metre of the Blender layout (tools/blender/arena.py)
local GRID = Color3.fromRGB(110, 205, 215)
local SLOT_SIZE = 4.9 -- bench slot outline (the painted slots are 0.7 m)
-- Gold sockets (arena.py: x = -5.05 m on the home side, y = -(0.85 + k * 0.6) m, top at 0.17 m), in studs; side B is turned 180.
local SOCKET_X = 5.05 * STUDS
local SOCKET_Z0, SOCKET_STEP = 0.85 * STUDS, 0.6 * STUDS
local COIN_Y = 0.17 * STUDS + 2.4

export type Spot = { kind: "Board", x: number, y: number } | { kind: "Bench", slot: number }

type Outline = { parts: { BasePart }, fill: { BasePart }, base: Color3, side: string }

local Arena = {}
Arena.__index = Arena

export type Arena = typeof(setmetatable(
	{} :: {
		folder: Folder,
		model: Model?,
		hexes: { [number]: Outline }, -- key y * WIDTH + x
		benches: { [string]: { Outline } }, -- side -> slot + 1
		viewer: string,
		gridOn: boolean,
		lit: { Outline },
		coins: { [string]: { Part } }, -- side -> 5 coins
		coinCount: { [string]: number },
	},
	Arena
))

local function key(x: number, y: number): number
	return y * HexLayout.WIDTH + x
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Transparency = 1
	p.Parent = parent
	return p
end

-- A thin outline along a closed ring of points on the floor, plus an optional filled hexagon (three bars) under it.
local function outline(parent: Instance, name: string, side: string, points: { Vector3 }, fillRadius: number?): Outline
	local parts: { BasePart } = {}
	for i, a in points do
		local b = points[i % #points + 1]
		local mid = (a + b) / 2
		table.insert(
			parts,
			part(parent, name, Vector3.new(0.28, 0.06, (b - a).Magnitude + 0.28), CFrame.lookAt(mid, b), GRID)
		)
	end
	local fill: { BasePart } = {}
	if fillRadius then
		local centre = Vector3.zero
		for _, p in points do
			centre += p
		end
		centre /= #points
		for k = 0, 2 do
			local cf = CFrame.new(centre - Vector3.new(0, 0.02, 0)) * CFrame.Angles(0, math.rad(60 * k), 0)
			table.insert(
				fill,
				part(parent, name .. "Fill", Vector3.new(fillRadius * math.sqrt(3), 0.04, fillRadius), cf, GRID)
			)
		end
	end
	return { parts = parts, fill = fill, base = GRID, side = side }
end

local function ground(wx: number, wz: number): Vector3
	return Vector3.new(wx, GROUND_Y, wz)
end

function Arena.HexPosition(x: number, y: number): Vector3
	return ground(HexLayout.ToWorld(x, y))
end

function Arena.BenchPosition(slot: number, side: string): Vector3
	return ground(HexLayout.BenchToWorld(slot, side))
end

-- What the camera must keep on screen: both benches (yours at the bottom, the enemy's at the top) and the board's width.
function Arena.Extents(): { halfWidth: number, benchEdge: number, farEdge: number }
	local walk = 4.95 * STUDS -- the bench walkways' outer edge (arena.py WALK_Y1)
	return { halfWidth = 4.5 * STUDS, benchEdge = walk, farEdge = -walk }
end

function Arena.new(parent: Instance): Arena
	local folder = Instance.new("Folder")
	folder.Name = "Arena"
	local self = setmetatable({
		folder = folder,
		model = nil :: Model?,
		hexes = {},
		benches = {},
		viewer = "A",
		gridOn = false,
		lit = {},
		coins = {},
		coinCount = { A = 0, B = 0 },
	}, Arena)

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local source = assets and assets:FindFirstChild("Arena")
	if source and source:IsA("Model") then
		local model = source:Clone()
		model.Parent = folder
		self.model = model
	else
		warn("[W2F] ReplicatedStorage.Assets.Arena is missing: the board has no stage")
	end

	-- The drag grid: hex outlines (pointy-top, a little inside each hex) and bench slot squares.
	local grid = Instance.new("Folder")
	grid.Name = "Grid"
	local r = HexLayout.SIZE * 0.93
	for y = 0, HexLayout.HEIGHT - 1 do
		for x = 0, HexLayout.WIDTH - 1 do
			local c = Arena.HexPosition(x, y) + Vector3.new(0, 0.05, 0)
			local pts: { Vector3 } = {}
			for i = 0, 5 do
				local a = math.rad(60 * i + 30)
				table.insert(pts, c + Vector3.new(r * math.cos(a), 0, r * math.sin(a)))
			end
			self.hexes[key(x, y)] = outline(grid, `Hex{x}_{y}`, if y <= 3 then "A" else "B", pts, r)
		end
	end
	for _, side in { "A", "B" } do
		local slots: { Outline } = {}
		for slot = 0, HexLayout.BENCH_SLOTS - 1 do
			local c = Arena.BenchPosition(slot, side) + Vector3.new(0, 0.6, 0) -- above the walkway's slot stones
			local h = SLOT_SIZE / 2
			slots[slot + 1] = outline(grid, `Bench{side}{slot}`, side, {
				c + Vector3.new(-h, 0, -h),
				c + Vector3.new(h, 0, -h),
				c + Vector3.new(h, 0, h),
				c + Vector3.new(-h, 0, h),
			}, nil)
		end
		self.benches[side] = slots
	end
	grid.Parent = folder

	-- Gold coins over the sockets: side A's on its left (-x, +z), side B's turned 180.
	for _, side in { "A", "B" } do
		local sign = if side == "A" then 1 else -1
		local coins: { Part } = {}
		for k = 0, 4 do
			local c = Instance.new("Part")
			c.Name = `Coin{side}{k + 1}`
			c.Shape = Enum.PartType.Cylinder
			c.Size = Vector3.new(0.55, 2.7, 2.7)
			c.Material = Enum.Material.Metal
			c.Color = Color3.fromRGB(255, 196, 70)
			c.Anchored = true
			c.CanCollide = false
			c.CanQuery = false
			c.CanTouch = false
			c.Transparency = 1
			local home = Vector3.new(-SOCKET_X * sign, COIN_Y, (SOCKET_Z0 + k * SOCKET_STEP) * sign)
			c:SetAttribute("Home", home)
			c.CFrame = CFrame.new(home)
			c.Parent = folder
			table.insert(coins, c)
		end
		self.coins[side] = coins
	end
	local t = 0
	RunService.Heartbeat:Connect(function(dt: number)
		t += dt
		for side, coins in self.coins do
			for k, c in coins do
				if c.Transparency < 1 then
					local home = c:GetAttribute("Home") :: Vector3
					local phase = t * 2.2 + k * 0.7 + (if side == "B" then 1.3 else 0)
					c.CFrame = CFrame.new(home + Vector3.new(0, math.sin(phase) * 0.35, 0))
						* CFrame.Angles(0, t * 1.6 + k, 0)
				end
			end
		end
	end)
	local made: any = self
	made:SetViewer("A")
	folder.Parent = parent
	return self
end

local FADE = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function paint(o: Outline, color: Color3, lineT: number, fillT: number, instant: boolean?)
	for _, p in o.parts do
		if instant then
			p.Color, p.Transparency = color, lineT
		else
			TweenService:Create(p, FADE, { Color = color, Transparency = lineT }):Play()
		end
	end
	for _, p in o.fill do
		if instant then
			p.Color, p.Transparency = color, fillT
		else
			TweenService:Create(p, FADE, { Color = color, Transparency = fillT }):Play()
		end
	end
end

-- The resting look of every outline: the viewer's half and bench show while the grid is on, everything else is hidden.
local function rest(self: Arena, instant: boolean?)
	for y = 0, HexLayout.HEIGHT - 1 do
		local mine = (y <= 3) == (self.viewer == "A")
		for x = 0, HexLayout.WIDTH - 1 do
			paint(self.hexes[key(x, y)], GRID, if self.gridOn and mine then 0.45 else 1, 1, instant)
		end
	end
	for side, slots in self.benches do
		for _, o in slots do
			paint(o, GRID, if self.gridOn and side == self.viewer then 0.45 else 1, 1, instant)
		end
	end
	self.lit = {}
end

-- Which half and bench are the viewer's (grid and highlights follow it).
function Arena.SetViewer(self: Arena, side: string)
	self.viewer = side
	rest(self, true)
end

-- Shows the drag grid (while a unit is held) or hides it.
function Arena.ShowGrid(self: Arena, on: boolean)
	if self.gridOn ~= on then
		self.gridOn = on
		rest(self)
	end
end

local function outlineAt(self: Arena, spot: Spot): Outline?
	if spot.kind == "Board" then
		return self.hexes[key(spot.x, spot.y)]
	end
	return self.benches[self.viewer][spot.slot + 1]
end

-- Lights one spot in `color` (bright outline, soft fill); nil = every spot back to rest.
function Arena.Highlight(self: Arena, spot: Spot?, color: Color3?)
	if spot == nil or color == nil then
		if #self.lit > 0 then
			rest(self)
		end
		return
	end
	local o = outlineAt(self, spot)
	-- Only the spot under the pointer is lit: whatever was lit before goes back to its resting look.
	for _, old in self.lit do
		if old ~= o then
			paint(old, GRID, if self.gridOn and old.side == self.viewer then 0.45 else 1, 1)
		end
	end
	self.lit = {}
	if o then
		paint(o, color, 0, 0.8)
		table.insert(self.lit, o)
	end
end

-- Coins over a side's sockets (0..5): they fade in one by one and out when spent.
function Arena.SetCoins(self: Arena, side: string, count: number)
	count = math.clamp(count, 0, 5)
	if self.coinCount[side] == count then
		return
	end
	self.coinCount[side] = count
	for k, c in self.coins[side] do
		TweenService:Create(c, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = if k <= count then 0 else 1,
		}):Play()
	end
end

-- The stage model (for the scene's animations), or nil when the asset is missing.
function Arena.Model(self: Arena): Model?
	return self.model
end

-- Where a ray meets the ground plane (nil if it points away from it).
function Arena.GroundPoint(origin: Vector3, direction: Vector3): Vector3?
	if math.abs(direction.Y) < 1e-6 then
		return nil
	end
	local t = (GROUND_Y - origin.Y) / direction.Y
	if t < 0 then
		return nil
	end
	return origin + direction * t
end

-- The spot under a ray (absolute arena coordinates; bench slots of the viewer's side only), or nil.
function Arena.Pick(self: Arena, origin: Vector3, direction: Vector3): Spot?
	local hit = Arena.GroundPoint(origin, direction)
	if hit == nil then
		return nil
	end
	local x, y = HexLayout.FromWorld(hit.X, hit.Z)
	if x and y then
		return { kind = "Board", x = x, y = y }
	end
	for slot = 0, HexLayout.BENCH_SLOTS - 1 do
		local p = Arena.BenchPosition(slot, self.viewer)
		if math.abs(hit.X - p.X) <= SLOT_SIZE / 2 + 0.4 and math.abs(hit.Z - p.Z) <= SLOT_SIZE / 2 + 0.4 then
			return { kind = "Bench", slot = slot }
		end
	end
	return nil
end

function Arena.Destroy(self: Arena)
	self.folder:Destroy()
end

return Arena
