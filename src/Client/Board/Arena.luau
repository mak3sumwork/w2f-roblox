--!strict
-- The 3D arena, built in code: 7 x 8 hex tiles in the engine's odd-r coordinates (HexLayout does the math), a bench row of
-- round pads behind each side and a plinth that follows the hex outline. Each tile is a dark rim with a lighter face
-- raised on it; the plinth is a larger dark hex under every tile, so the base hugs the board with no empty slab around it.
-- Everything is anchored with physics off. Picking does not raycast parts: the pointer ray meets the ground plane and
-- HexLayout says which hex or bench slot is there, so gaps between tiles never miss and no part needs CanQuery.
-- The arena never changes with the viewer: a viewer on side B looks at it from the other end (Camera), and `SetViewer` only
-- recolours the halves and shows that side's bench.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local HexLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("HexLayout"))

local GROUND_Y = 0 -- top of the tile faces: units stand here
local FACE_HEIGHT = 0.3
local FACE_SCALE = 0.84 -- face radius / hex radius
local RIM_HEIGHT = 0.9
local RIM_SCALE = 0.965
local PLINTH_HEIGHT = 3
local PLINTH_SCALE = 1.13 -- neighbours overlap: one continuous base with a scalloped hex edge
local PAD_RADIUS = 2.45 -- bench pad face
local PAD_RIM = 2.85

-- Our own arena palette: cool slate for your half, muted rose for theirs, alternating like a board.
local MINE = Color3.fromRGB(104, 122, 150)
local MINE_ALT = Color3.fromRGB(96, 113, 140)
local THEIRS = Color3.fromRGB(138, 108, 122)
local THEIRS_ALT = Color3.fromRGB(127, 99, 113)
local RIM = Color3.fromRGB(30, 34, 48)
local PLINTH = Color3.fromRGB(21, 24, 34)
local PAD = Color3.fromRGB(88, 100, 124)
local TRIM = Color3.fromRGB(214, 176, 98) -- the thin gold line around the plinth

export type Spot = { kind: "Board", x: number, y: number } | { kind: "Bench", slot: number }

type Tile = { faces: { BasePart }, color: Color3, lift: number }

local Arena = {}
Arena.__index = Arena

export type Arena = typeof(setmetatable(
	{} :: {
		folder: Folder,
		tiles: { [number]: Tile }, -- key y * WIDTH + x
		benches: { [string]: { Tile } }, -- side -> slot + 1
		benchParts: { [string]: { BasePart } }, -- side -> every part of that bench (shown for the viewer only)
		viewer: string,
		lit: { Tile },
	},
	Arena
))

local function key(x: number, y: number): number
	return y * HexLayout.WIDTH + x
end

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Shape = shape or Enum.PartType.Block
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Parent = parent
	return p
end

-- A pointy-top hexagonal prism = three bars across opposite edges, turned 0 / 60 / 120 degrees. `top` = y of its top face.
local function hexPrism(
	parent: Instance,
	name: string,
	centre: Vector3,
	radius: number,
	height: number,
	top: number,
	color: Color3,
	material: Enum.Material?
): { BasePart }
	local across = radius * math.sqrt(3)
	local parts: { BasePart } = {}
	for i = 0, 2 do
		local cf = CFrame.new(centre.X, top - height / 2, centre.Z) * CFrame.Angles(0, math.rad(60 * i), 0)
		table.insert(parts, part(parent, `{name}{i}`, Vector3.new(across, height, radius), cf, color, material))
	end
	return parts
end

-- A flat disc lying on the ground, top face at `top`.
local function disc(
	parent: Instance,
	name: string,
	centre: Vector3,
	radius: number,
	height: number,
	top: number,
	color: Color3,
	material: Enum.Material?
): Part
	local cf = CFrame.new(centre.X, top - height / 2, centre.Z) * CFrame.Angles(0, 0, math.rad(90))
	return part(parent, name, Vector3.new(height, radius * 2, radius * 2), cf, color, material, Enum.PartType.Cylinder)
end

local function paint(tile: Tile, color: Color3)
	for _, p in tile.faces do
		p.Color = color
	end
end

-- World position of a point on the ground plane (y = top of the tile faces).
local function ground(wx: number, wz: number): Vector3
	return Vector3.new(wx, GROUND_Y, wz)
end

function Arena.HexPosition(x: number, y: number): Vector3
	return ground(HexLayout.ToWorld(x, y))
end

function Arena.BenchPosition(slot: number, side: string): Vector3
	return ground(HexLayout.BenchToWorld(slot, side))
end

-- The board's outline on the ground (for the camera): x half-width, and z of the near / far edges of side A's view,
-- bench included.
function Arena.Extents(): { halfWidth: number, benchEdge: number, farEdge: number, frontRow: number }
	local _, benchZ = HexLayout.BenchToWorld(0, "A")
	local _, farZ = HexLayout.ToWorld(0, HexLayout.HEIGHT - 1)
	local _, frontZ = HexLayout.ToWorld(0, 3)
	local rightX = HexLayout.ToWorld(HexLayout.WIDTH - 1, 1)
	return {
		halfWidth = rightX + HexLayout.COLUMN / 2,
		benchEdge = benchZ + PAD_RIM,
		farEdge = farZ - HexLayout.SIZE,
		frontRow = frontZ,
	}
end

function Arena.new(parent: Instance): Arena
	local folder = Instance.new("Folder")
	folder.Name = "Arena"
	local self = setmetatable({
		folder = folder,
		tiles = {},
		benches = {},
		benchParts = {},
		viewer = "A",
		lit = {},
	}, Arena)

	local r = HexLayout.SIZE
	local plinthTop = GROUND_Y - FACE_HEIGHT - RIM_HEIGHT + 0.35
	local rimTop = GROUND_Y - FACE_HEIGHT + 0.05
	local board = Instance.new("Model")
	board.Name = "Board"
	for y = 0, HexLayout.HEIGHT - 1 do
		for x = 0, HexLayout.WIDTH - 1 do
			local centre = Arena.HexPosition(x, y)
			local tile = Instance.new("Model")
			tile.Name = `Hex{x}_{y}`
			hexPrism(board, `Plinth{x}_{y}_`, centre, r * PLINTH_SCALE, PLINTH_HEIGHT, plinthTop, PLINTH)
			hexPrism(tile, "Rim", centre, r * RIM_SCALE, RIM_HEIGHT, rimTop, RIM)
			local faces = hexPrism(tile, "Face", centre, r * FACE_SCALE, FACE_HEIGHT, GROUND_Y, MINE)
			tile.Parent = board
			self.tiles[key(x, y)] = { faces = faces, color = MINE, lift = 0 }
		end
	end
	-- A thin gold trim just under the plinth's top edge, following the same scalloped outline.
	for y = 0, HexLayout.HEIGHT - 1 do
		for x = 0, HexLayout.WIDTH - 1 do
			local edge = x == 0 or y == 0 or x == HexLayout.WIDTH - 1 or y == HexLayout.HEIGHT - 1
			if edge then
				hexPrism(
					board,
					`Trim{x}_{y}_`,
					Arena.HexPosition(x, y),
					r * PLINTH_SCALE + 0.18,
					0.25,
					plinthTop - 0.35,
					TRIM,
					Enum.Material.Neon
				)
			end
		end
	end
	board.Parent = folder

	-- Benches: a rounded strip with a pad per slot, behind each side's back row.
	for _, side in { "A", "B" } do
		local bench = Instance.new("Model")
		bench.Name = `Bench{side}`
		local slots: { Tile } = {}
		local parts: { BasePart } = {}
		local first = Arena.BenchPosition(0, side)
		local last = Arena.BenchPosition(HexLayout.BENCH_SLOTS - 1, side)
		local mid = (first + last) / 2
		local length = (last - first).Magnitude
		local stripTop = GROUND_Y - FACE_HEIGHT - 0.25
		table.insert(
			parts,
			part(
				bench,
				"Strip",
				Vector3.new(length, PLINTH_HEIGHT, PAD_RIM * 2 + 0.8),
				CFrame.new(mid.X, stripTop - PLINTH_HEIGHT / 2, mid.Z),
				PLINTH
			)
		)
		for _, endPoint in { first, last } do
			table.insert(parts, disc(bench, "Cap", endPoint, PAD_RIM + 0.4, PLINTH_HEIGHT, stripTop, PLINTH))
		end
		for slot = 0, HexLayout.BENCH_SLOTS - 1 do
			local at = Arena.BenchPosition(slot, side)
			table.insert(parts, disc(bench, `Rim{slot}`, at, PAD_RIM, RIM_HEIGHT, rimTop, RIM))
			local face = disc(bench, `Pad{slot}`, at, PAD_RADIUS, FACE_HEIGHT, GROUND_Y, PAD)
			table.insert(parts, face)
			slots[slot + 1] = { faces = { face }, color = PAD, lift = 0 }
		end
		bench.Parent = folder
		self.benches[side] = slots
		self.benchParts[side] = parts
	end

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
	for benchSide, parts in self.benchParts do
		for _, p in parts do
			p.Transparency = if benchSide == side then 0 else 1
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

local FADE = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function fadeTo(tile: Tile, color: Color3)
	for _, p in tile.faces do
		TweenService:Create(p, FADE, { Color = color }):Play()
	end
end

-- Tints one spot (nil = clear every tint). The face eases to the colour, so a drag across the board feels smooth.
function Arena.Highlight(self: Arena, spot: Spot?, color: Color3?)
	if spot == nil or color == nil then
		for _, tile in self.lit do
			fadeTo(tile, tile.color)
		end
		self.lit = {}
		return
	end
	local tile = tileAt(self, spot)
	if tile then
		fadeTo(tile, tile.color:Lerp(color, 0.75))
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
		if (Vector2.new(hit.X, hit.Z) - Vector2.new(p.X, p.Z)).Magnitude <= PAD_RIM + 0.3 then
			return { kind = "Bench", slot = slot }
		end
	end
	return nil
end

function Arena.Destroy(self: Arena)
	self.folder:Destroy()
end

return Arena
