--!strict
local Check = require("./check")
local Rng = require("../src/Shared/Engine/Rng")

return function()
	-- Reference vectors from an independent Python xoshiro128** + splitmix32 implementation.
	local expected = { 518667457, 440444462, 4232892992, 3757857622, 3939018813 }
	local r = Rng.new(12345)
	for i, want in expected do
		Check.equal(r:NextU32(), want, `seed 12345 output {i}`)
	end
	local zero = Rng.new(0)
	Check.equal(zero:NextU32(), 3809008728, "seed 0 first output")
	Check.equal(zero:NextU32(), 1133695204, "seed 0 second output")

	local a, b = Rng.new(99), Rng.new(99)
	local same = true
	for _ = 1, 100 do
		if a:NextU32() ~= b:NextU32() then
			same = false
		end
	end
	Check.truthy(same, "same seed gives same sequence")

	local s1 = Rng.new(7):Stream("shop")
	local s2 = Rng.new(7):Stream("shop")
	local s3 = Rng.new(7):Stream("combat")
	local first = s1:NextU32()
	Check.equal(first, s2:NextU32(), "same stream name is reproducible")
	Check.truthy(first ~= s3:NextU32(), "different stream names differ")

	local c = Rng.new(5)
	local inRange, sawLo, sawHi = true, false, false
	for _ = 1, 2000 do
		local v = c:Range(3, 6)
		if v < 3 or v > 6 then
			inRange = false
		end
		sawLo = sawLo or v == 3
		sawHi = sawHi or v == 6
	end
	Check.truthy(inRange, "Range stays inside bounds")
	Check.truthy(sawLo and sawHi, "Range reaches both ends")
	Check.equal(Rng.new(1):Below(1), 0, "Below(1) is 0")

	local d = Rng.new(11)
	local hits = 0
	for _ = 1, 10000 do
		if d:Chance(30) then
			hits += 1
		end
	end
	Check.truthy(hits > 2700 and hits < 3300, "Chance(30) is about 30%")
	Check.equal(Rng.new(1):Chance(0), false, "Chance(0)")
	Check.equal(Rng.new(1):Chance(100), true, "Chance(100)")
end
