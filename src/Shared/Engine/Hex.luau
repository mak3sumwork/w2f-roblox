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

local function fromCube(q: number, r: number): (number, number)
	return q + (r - (r % 2)) // 2, r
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

-- n / d rounded to the nearest integer, halves up (integers only).
local function roundDiv(n: number, d: number): number
	return (2 * n + d) // (2 * d)
end

-- The hexes on the straight line from a through b and beyond, steps 1..`steps` (step i = a + (b - a) * i / distance; step
-- `distance` is b). Integer cube rounding: the component that rounded furthest is rebuilt from the other two, ties fixed in
-- the order q, r, s, so the line is the same every time. Hexes off the arena are included; callers stop at the edge.
function Hex.Ray(ax: number, ay: number, bx: number, by: number, steps: number): { Pos }
	local d = Hex.Distance(ax, ay, bx, by)
	local out: { Pos } = {}
	if d == 0 then
		return out
	end
	local aq, ar, as = toCube(ax, ay)
	local bq, br, bs = toCube(bx, by)
	for i = 1, steps do
		local Q, R, S = aq * d + (bq - aq) * i, ar * d + (br - ar) * i, as * d + (bs - as) * i
		local q, r, s = roundDiv(Q, d), roundDiv(R, d), roundDiv(S, d)
		local eq, er, es = math.abs(q * d - Q), math.abs(r * d - R), math.abs(s * d - S)
		if eq >= er and eq >= es then
			q = -r - s
		elseif er >= es then
			r = -q - s
		end
		local x, y = fromCube(q, r)
		table.insert(out, { x = x, y = y })
	end
	return out
end

-- The hex one step past b on the line from a through b (may be off the arena).
function Hex.Behind(ax: number, ay: number, bx: number, by: number): Pos
	local d = Hex.Distance(ax, ay, bx, by)
	return Hex.Ray(ax, ay, bx, by, d + 1)[d + 1]
end

-- In-bounds hexes of a cone from (x, y) toward (tx, ty), `length` hexes long: at distance k from the origin, every hex
-- within k - 1 of the cone's axis (1 hex, then 3, then 5...). Sorted by y, then x.
function Hex.Cone(x: number, y: number, tx: number, ty: number, length: number): { Pos }
	local out: { Pos } = {}
	if x == tx and y == ty then
		return out
	end
	local first = Hex.Ray(x, y, tx, ty, 1)[1]
	local oq, orr = toCube(x, y)
	local fq, fr = toCube(first.x, first.y)
	local dq, dr = fq - oq, fr - orr
	for hy = 0, Hex.HEIGHT - 1 do
		for hx = 0, Hex.WIDTH - 1 do
			local k = Hex.Distance(x, y, hx, hy)
			if k >= 1 and k <= length then
				local axX, axY = fromCube(oq + dq * k, orr + dr * k)
				if Hex.Distance(hx, hy, axX, axY) <= k - 1 then
					table.insert(out, { x = hx, y = hy })
				end
			end
		end
	end
	return out
end

-- The free in-bounds hex nearest to (x, y) (itself if free); ties: lowest y, then x. Nil if the arena is full.
function Hex.NearestFree(x: number, y: number, isBlocked: (number, number) -> boolean): Pos?
	local best: Pos? = nil
	local bestDist = math.huge
	for hy = 0, Hex.HEIGHT - 1 do
		for hx = 0, Hex.WIDTH - 1 do
			if not isBlocked(hx, hy) then
				local d = Hex.Distance(x, y, hx, hy)
				if d < bestDist then
					best = { x = hx, y = hy }
					bestDist = d
				end
			end
		end
	end
	return best
end

return Hex
