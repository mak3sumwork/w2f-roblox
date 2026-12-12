--!strict
-- Hex <-> world math for the 3D arena (presentation only: nothing here touches the fight). Pure Luau, returns plain numbers
-- so Lune can test it; the client turns them into world positions. Pointy-top hexes in the engine's odd-r coordinates.
-- The arena is centred on the origin of the ground plane (wx, wz). Side A (rows 0..3) lies toward +wz, side B toward -wz, and
-- column x grows toward +wx, so a camera on the +wz side looking toward -wz sees A's board like the 2D client did.
-- Seen from side B everything is turned 180 degrees about the centre: Mirror(x, y) lands exactly on -ToWorld(x, y).

local HexLayout = {}

HexLayout.WIDTH = 7
HexLayout.HEIGHT = 8
HexLayout.SIZE = 4 -- hex circumradius in studs
HexLayout.COLUMN = HexLayout.SIZE * math.sqrt(3) -- centre to centre along a row
HexLayout.ROW = HexLayout.SIZE * 1.5 -- centre to centre between rows
HexLayout.BENCH_SLOTS = 9
HexLayout.BENCH_SPACING = 6
HexLayout.BENCH_GAP = 10 -- from the centre of row 0 to the bench line

local CENTRE_X = (HexLayout.WIDTH - 1) / 2 + 0.25
local CENTRE_Y = (HexLayout.HEIGHT - 1) / 2

-- The point turned 180 degrees about the centre (same rule as the match's away boards).
function HexLayout.Mirror(x: number, y: number): (number, number)
	return HexLayout.WIDTH - 1 - x, HexLayout.HEIGHT - 1 - y
end

-- Centre of hex (x, y) on the ground plane.
function HexLayout.ToWorld(x: number, y: number): (number, number)
	local wx = (x + 0.5 * (y % 2) - CENTRE_X) * HexLayout.COLUMN
	local wz = (CENTRE_Y - y) * HexLayout.ROW
	return wx, wz
end

-- The hex under a ground point, or nil outside the arena.
function HexLayout.FromWorld(wx: number, wz: number): (number?, number?)
	local r = CENTRE_Y - wz / HexLayout.ROW
	local q = wx / HexLayout.COLUMN + CENTRE_X - r / 2
	local s = -q - r
	local rq, rr, rs = math.round(q), math.round(r), math.round(s)
	local dq, dr, ds = math.abs(rq - q), math.abs(rr - r), math.abs(rs - s)
	if dq > dr and dq > ds then
		rq = -rr - rs
	elseif dr > ds then
		rr = -rq - rs
	end
	local x = rq + (rr - rr % 2) // 2
	if x < 0 or x >= HexLayout.WIDTH or rr < 0 or rr >= HexLayout.HEIGHT then
		return nil, nil
	end
	return x, rr
end

-- Centre of bench slot `slot` (0-based) for side "A" or "B". Each bench lies behind its own back row; B's is A's turned around.
function HexLayout.BenchToWorld(slot: number, side: string): (number, number)
	local wx = (slot - (HexLayout.BENCH_SLOTS - 1) / 2) * HexLayout.BENCH_SPACING
	local _, row0 = HexLayout.ToWorld(0, 0)
	local wz = row0 + HexLayout.BENCH_GAP
	if side == "B" then
		return -wx, -wz
	end
	return wx, wz
end

return HexLayout
