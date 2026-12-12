--!strict
local Check = require("./check")
local Hex = require("../src/Shared/Engine/Hex")

local function open(_x: number, _y: number): boolean
	return false
end

return function()
	Check.equal(#Hex.Neighbors(3, 3), 6, "interior hex has 6 neighbours")
	Check.equal(#Hex.Neighbors(0, 0), 2, "corner hex has 2 neighbours")
	Check.equal(Hex.Neighbors(3, 2)[1].x, 4, "first neighbour is East")
	Check.equal(Hex.Neighbors(3, 2)[2].y, 1, "second neighbour is North-East")

	local allOne = true
	for y = 0, Hex.HEIGHT - 1 do
		for x = 0, Hex.WIDTH - 1 do
			for _, n in Hex.Neighbors(x, y) do
				if Hex.Distance(x, y, n.x, n.y) ~= 1 then
					allOne = false
				end
				if Hex.Distance(n.x, n.y, x, y) ~= 1 then
					allOne = false
				end
			end
		end
	end
	Check.truthy(allOne, "every neighbour is at distance 1, both ways")

	Check.equal(Hex.Distance(0, 0, 0, 0), 0, "distance to self")
	Check.equal(Hex.Distance(0, 0, 6, 0), 6, "along a row")
	Check.equal(Hex.Distance(0, 0, 0, 7), 7, "down the left edge")
	Check.equal(Hex.Distance(2, 1, 5, 6), Hex.Distance(5, 6, 2, 1), "distance is symmetric")

	local path = Hex.Path(0, 0, 4, 5, open)
	Check.truthy(path ~= nil, "path exists on an empty board")
	if path then
		Check.equal(#path, Hex.Distance(0, 0, 4, 5), "path length equals distance")
		Check.equal(path[#path].x, 4, "path ends at goal x")
		Check.equal(path[#path].y, 5, "path ends at goal y")
		local prevX, prevY = 0, 0
		local linked = true
		for _, p in path do
			if Hex.Distance(prevX, prevY, p.x, p.y) ~= 1 then
				linked = false
			end
			prevX, prevY = p.x, p.y
		end
		Check.truthy(linked, "every step moves to a neighbour")
	end

	local again = Hex.Path(0, 0, 4, 5, open)
	local same = path ~= nil and again ~= nil and #path == #again
	if same and path and again then
		for i, p in path do
			if p.x ~= again[i].x or p.y ~= again[i].y then
				same = false
			end
		end
	end
	Check.truthy(same, "path is deterministic")

	local wall = function(x: number, _y: number): boolean
		return x == 3
	end
	Check.equal(Hex.Path(0, 0, 6, 0, wall), nil, "full wall makes the goal unreachable")

	local gap = function(x: number, y: number): boolean
		return x == 3 and y ~= 7
	end
	local around = Hex.Path(0, 0, 6, 0, gap)
	Check.truthy(around ~= nil and #around > 6, "path detours through the gap")

	local blockedGoal = function(x: number, y: number): boolean
		return x == 2 and y == 0
	end
	local toGoal = Hex.Path(0, 0, 2, 0, blockedGoal)
	Check.truthy(toGoal ~= nil and #toGoal == 2, "a blocked goal can still be reached")
	local self = Hex.Path(1, 1, 1, 1, open)
	Check.equal(self ~= nil and #self, 0, "path to self is empty")
end
