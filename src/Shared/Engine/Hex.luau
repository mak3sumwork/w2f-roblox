--!strict
-- Hex grid in "odd-r" offset coordinates (odd rows shifted right). Coordinates are 0-based:
-- x 0..6, y 0..7 for the 7 x 8 arena. Neighbour and path order is fixed, so results are deterministic.

export type Pos = { x: number, y: number }

local Hex = {}

Hex.WIDTH = 7
Hex.HEIGHT = 8

-- Order: E, NE, NW, W, SW, SE.
local EVEN_ROW: { { number } } = { { 1, 0 }, { 0, -1 }, { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 } }
local ODD_ROW: { { number } } = { { 1, 0 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { 0, 1 }, { 1, 1 } }

function Hex.InBounds(x: number, y: number): boolean
	return x >= 0 and x < Hex.WIDTH and y >= 0 and y < Hex.HEIGHT
end

-- In-bounds neighbours in fixed order.
function Hex.Neighbors(x: number, y: number): { Pos }
	local offsets: { { number } } = EVEN_ROW
	if y % 2 ~= 0 then
		offsets = ODD_ROW
	end
	local out: { Pos } = {}
	for _, o in offsets do
		local nx, ny = x + o[1], y + o[2]
		if Hex.InBounds(nx, ny) then
			table.insert(out, { x = nx, y = ny })
		end
	end
	return out
end

local function toCube(x: number, y: number): (number, number, number)
	local q = x - (y - (y % 2)) // 2
	local r = y
	return q, r, -q - r
end

function Hex.Distance(ax: number, ay: number, bx: number, by: number): number
	local aq, ar, as = toCube(ax, ay)
	local bq, br, bs = toCube(bx, by)
	return math.max(math.abs(aq - bq), math.abs(ar - br), math.abs(as - bs))
end

-- Shortest path from (sx, sy) to (gx, gy) by BFS in fixed neighbour order. The result excludes the start and
-- includes the goal; the goal itself may be blocked (it is usually the target's hex). Nil if unreachable.
function Hex.Path(sx: number, sy: number, gx: number, gy: number, isBlocked: (number, number) -> boolean): { Pos }?
	if sx == gx and sy == gy then
		return {}
	end
	local function key(x: number, y: number): number
		return y * Hex.WIDTH + x
	end
	local cameFrom: { [number]: number } = { [key(sx, sy)] = -1 }
	local queue: { Pos } = { { x = sx, y = sy } }
	local head = 1
	while head <= #queue do
		local cur = queue[head]
		head += 1
		for _, n in Hex.Neighbors(cur.x, cur.y) do
			local k = key(n.x, n.y)
			if cameFrom[k] == nil and ((n.x == gx and n.y == gy) or not isBlocked(n.x, n.y)) then
				cameFrom[k] = key(cur.x, cur.y)
				if n.x == gx and n.y == gy then
					local path: { Pos } = {}
					local at = k
					while at ~= key(sx, sy) do
						table.insert(path, 1, { x = at % Hex.WIDTH, y = at // Hex.WIDTH })
						at = cameFrom[at]
					end
					return path
				end
				table.insert(queue, n)
			end
		end
	end
	return nil
end

return Hex
