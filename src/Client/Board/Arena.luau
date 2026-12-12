--!strict
-- The 3D arena, built in code: 7 x 8 hex tiles in the engine's odd-r coordinates (HexLayout does the math), a bench row behind
-- each side and a base slab. Everything is anchored with physics off. Picking does not raycast parts: the pointer ray meets the
-- ground plane and HexLayout says which hex or bench slot is there, so gaps between tiles never miss and no part needs CanQuery.
-- The arena never changes with the viewer: a viewer on side B looks at it from the other end (Camera), and `SetViewer` only
-- recolours the halves and shows that side's bench.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HexLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("HexLayout"))

local TILE_HEIGHT = 1
local TILE_SCALE = 0.93 -- leaves a thin gap between tiles
local SLOT_SIZE = 5
local GROUND_Y = 0 -- top of the tiles: units stand here

local MINE = Color3.fromRGB(70, 92, 120)
local MINE_ALT = Color3.fromRGB(62, 82, 108)
local THEIRS = Color3.fromRGB(112, 72, 78)
local THEIRS_ALT = Color3.fromRGB(100, 64, 70)
local SLOT = Color3.fromRGB(84, 90, 104)
local BASE = Color3.fromRGB(34, 38, 48)

export type Spot = { kind: "Board", x: number, y: number } | { kind: "Bench", slot: number }

type Tile = { parts: { BasePart }, color: Color3 }

local Arena = {}
Arena.__index = Arena

export type Arena = typeof(setmetatable(
	{} :: {
		folder: Folder,
		tiles: { [number]: Tile }, -- key y * WIDTH + x
		benches: { [string]: { Tile } }, -- side -> slot + 1
		viewer: string,
		lit: { Tile },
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
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Parent = parent
	return p
end

-- A pointy-top hexagon = three bars across opposite edges, turned 0 / 60 / 120 degrees.
local function hexTile(parent: Instance, name: string, centre: Vector3, color: Color3): Tile
	local model = Instance.new("Model")
	model.Name = name
	local r = HexLayout.SIZE * TILE_SCALE
	local across = r * math.sqrt(3)
	local parts: { BasePart } = {}
	for i = 0, 2 do
		local cf = CFrame.new(centre) * CFrame.Angles(0, math.rad(60 * i), 0)
		table.insert(parts, part(model, `Bar{i}`, Vector3.new(across, TILE_HEIGHT, r), cf, color))
	end
	model.Parent = parent
	return { parts = parts, color = color }
end

local function paint(tile: Tile, color: Color3)
	for _, p in tile.parts do
		p.Color = color
	end
end

-- World position of a point on the ground plane (y = top of the tiles).
local function ground(wx: number, wz: number): Vector3
	return Vector3.new(wx, GROUND_Y, wz)
end

function Arena.HexPosition(x: number, y: number): Vector3
	return ground(HexLayout.ToWorld(x, y))
end

function Arena.BenchPosition(slot: number, side: string): Vector3
	return ground(HexLayout.BenchToWorld(slot, side))
end

function Arena.new(parent: Instance): Arena
	local folder = Instance.new("Folder")
	folder.Name = "Arena"
	local self = setmetatable({ folder = folder, tiles = {}, benches = {}, viewer = "A", lit = {} }, Arena)

	local half = Vector3.new(0, -TILE_HEIGHT / 2, 0)
	for y = 0, HexLayout.HEIGHT - 1 do
		for x = 0, HexLayout.WIDTH - 1 do
			self.tiles[key(x, y)] = hexTile(folder, `Hex{x}_{y}`, Arena.HexPosition(x, y) + half, MINE)
		end
	end
	for _, side in { "A", "B" } do
		local slots: { Tile } = {}
		for slot = 0, HexLayout.BENCH_SLOTS - 1 do
			local cf = CFrame.new(Arena.BenchPosition(slot, side) + half)
			local p = part(folder, `Bench{side}{slot}`, Vector3.new(SLOT_SIZE, TILE_HEIGHT, SLOT_SIZE), cf, SLOT)
			slots[slot + 1] = { parts = { p }, color = SLOT }
		end
		self.benches[side] = slots
	end
	local _, benchZ = HexLayout.BenchToWorld(0, "A")
	local width = HexLayout.COLUMN * (HexLayout.WIDTH + 1.5)
	local depth = 2 * (benchZ + SLOT_SIZE)
	part(folder, "Base", Vector3.new(width, 2, depth), CFrame.new(0, GROUND_Y - TILE_HEIGHT - 1, 0), BASE)

	self:SetViewer("A")
	folder.Parent = parent
	return self
end

-- Colours the viewer's half as theirs-vs-mine and shows only the viewer's bench (another player's bench is private).
function Arena.SetViewer(self: Arena, side: string)
	self.viewer = side
	for y = 0, HexLayout.HEIGHT - 1 do
		for x = 0, HexLayout.WIDTH - 1 do
			local mine = (y <= 3) == (side == "A")
			local alt = (x + y) % 2 == 1
			local color = if mine then (if alt then MINE_ALT else MINE) else (if alt then THEIRS_ALT else THEIRS)
			local tile = self.tiles[key(x, y)]
			tile.color = color
			paint(tile, color)
		end
	end
	for benchSide, slots in self.benches do
		for _, tile in slots do
			tile.parts[1].Transparency = if benchSide == side then 0 else 1
		end
	end
	self.lit = {}
end

local function tileAt(self: Arena, spot: Spot): Tile?
	if spot.kind == "Board" then
		return self.tiles[key(spot.x, spot.y)]
	end
	return self.benches[self.viewer][spot.slot + 1]
end

-- Tints one spot (nil = clear every tint).
function Arena.Highlight(self: Arena, spot: Spot?, color: Color3?)
	if spot == nil or color == nil then
		for _, tile in self.lit do
			paint(tile, tile.color)
		end
		self.lit = {}
		return
	end
	local tile = tileAt(self, spot)
	if tile then
		paint(tile, color)
		table.insert(self.lit, tile)
	end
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
