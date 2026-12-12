--!strict
local Check = require("./check")
local Hex = require("../src/Shared/Engine/Hex")
local HexLayout = require("../src/Shared/Protocol/HexLayout")

local EPS = 1e-9

local function near(a: number, b: number): boolean
	return math.abs(a - b) < EPS
end

return function()
	local roundTrips, mirrored = true, true
	local sumX, sumZ = 0, 0
	for y = 0, Hex.HEIGHT - 1 do
		for x = 0, Hex.WIDTH - 1 do
			local wx, wz = HexLayout.ToWorld(x, y)
			sumX += wx
			sumZ += wz
			local bx, by = HexLayout.FromWorld(wx, wz)
			if bx ~= x or by ~= y then
				roundTrips = false
			end
			-- Points well inside the hex (90% of the inner radius, 12 directions) still belong to it.
			for k = 0, 11 do
				local a = k * math.pi / 6
				local r = 0.9 * HexLayout.COLUMN / 2
				local px, py = HexLayout.FromWorld(wx + r * math.cos(a), wz + r * math.sin(a))
				if px ~= x or py ~= y then
					roundTrips = false
				end
			end
			local mx, my = HexLayout.Mirror(x, y)
			local mwx, mwz = HexLayout.ToWorld(mx, my)
			if not near(mwx, -wx) or not near(mwz, -wz) then
				mirrored = false
			end
		end
	end
	Check.truthy(roundTrips, "every hex centre and its inner points map back to the hex")
	Check.truthy(mirrored, "Mirror(x, y) is the hex turned 180 degrees about the centre")
	Check.truthy(near(sumX, 0) and near(sumZ, 0), "the arena is centred on the origin")

	-- World neighbours = engine neighbours: two hexes are adjacent exactly when their centres are one COLUMN apart.
	local adjacencyMatches = true
	for ay = 0, Hex.HEIGHT - 1 do
		for ax = 0, Hex.WIDTH - 1 do
			local awx, awz = HexLayout.ToWorld(ax, ay)
			for by = 0, Hex.HEIGHT - 1 do
				for bx = 0, Hex.WIDTH - 1 do
					local bwx, bwz = HexLayout.ToWorld(bx, by)
					local d = math.sqrt((awx - bwx) ^ 2 + (awz - bwz) ^ 2)
					local adjacent = Hex.Distance(ax, ay, bx, by) == 1
					if adjacent ~= near(d, HexLayout.COLUMN) then
						adjacencyMatches = false
					end
					if not adjacent and (ax ~= bx or ay ~= by) and d < HexLayout.COLUMN - EPS then
						adjacencyMatches = false
					end
				end
			end
		end
	end
	Check.truthy(adjacencyMatches, "adjacent in the engine <=> one column apart in the world")

	local _, row0 = HexLayout.ToWorld(0, 0)
	local _, row7 = HexLayout.ToWorld(0, 7)
	local _, row3 = HexLayout.ToWorld(0, 3)
	local _, row4 = HexLayout.ToWorld(0, 4)
	Check.truthy(row0 > 0 and row3 > 0 and row4 < 0 and row7 < 0, "side A lies toward +z, side B toward -z")
	local ex = HexLayout.ToWorld(1, 0)
	local wx0 = HexLayout.ToWorld(0, 0)
	Check.truthy(ex > wx0, "column x grows toward +x")

	Check.equal(HexLayout.FromWorld(0, row0 + HexLayout.SIZE * 2), nil, "beyond the back row is off the arena")
	Check.equal(HexLayout.FromWorld(100, 0), nil, "far to the side is off the arena")

	local benchOk = true
	for slot = 0, HexLayout.BENCH_SLOTS - 1 do
		local ax, az = HexLayout.BenchToWorld(slot, "A")
		local bx, bz = HexLayout.BenchToWorld(slot, "B")
		if not near(bx, -ax) or not near(bz, -az) then
			benchOk = false
		end
		if az - row0 < HexLayout.SIZE + 1 then
			benchOk = false
		end
		if HexLayout.FromWorld(ax, az) ~= nil then
			benchOk = false
		end
		if slot > 0 and HexLayout.BenchToWorld(slot - 1, "A") >= ax then
			benchOk = false
		end
	end
	Check.truthy(benchOk, "bench slots run left to right behind A's back row, B's bench is A's turned around")
end
