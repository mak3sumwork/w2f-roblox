--!strict
local Check = require("./check")
local Data = require("../src/Shared/Data")

return function()
	Check.equal(#Data.championIds, 14, "14 champions in the first batch")
	Check.equal(#Data.traitNames, 8, "7 classes + Helios")
	Check.truthy(type(Data.items) == "table", "Data.items is a table")

	local previous = 0
	local sorted = true
	for _, id in Data.championIds do
		if id <= previous then
			sorted = false
		end
		previous = id
		Check.truthy(Data.champions[id] ~= nil, `champion {id} exists`)
	end
	Check.truthy(sorted, "championIds are sorted")

	local alesk, baira = Data.champions[401], Data.champions[301]
	Check.equal(alesk.name, "Alesk", "Alesk is champion 401")
	Check.equal(baira.name, "Baira", "Baira is champion 301")

	-- Stats are stored exactly as written in ROSTER_V2.md.
	local bit = Data.champions[101]
	Check.equal(bit.hp[1], 600, "Bit 1-star Health")
	Check.equal(bit.hp[2], 1080, "Bit 2-star Health")
	Check.equal(bit.hp[3], 1940, "Bit 3-star Health (rounded to 10)")
	Check.equal(bit.ad[3], 135, "Bit 3-star AD")
	Check.equal(bit.attackSpeed, 75, "Bit AS 0.75 stored as 75")
	Check.equal(Data.champions[302].mana.max, 0, "Cyla has no mana")
	Check.equal(Data.champions[303].range, 2, "Faire range 2")

	-- Seconds became ticks.
	local bone = Data.champions[102].ability
	Check.equal(bone and bone.effects[2].duration, 45, "Skull Bash stun 1.5 s = 45 ticks")
	local nyx = Data.champions[104].ability
	local blind = nyx and nyx.effects[2].duration
	Check.equal(type(blind) == "table" and blind[1], 45, "Nightfall blind 1.5 s")
	Check.equal(type(blind) == "table" and blind[3], 75, "Nightfall blind 2.5 s")

	-- Traits that are not in the MVP were dropped, the rest kept.
	Check.equal(table.concat(Data.champions[105].traits, ","), "Helios,Marksman", "Pyra keeps Helios + Marksman")
	Check.equal(table.concat(Data.champions[101].traits, ","), "Duelist", "Bit loses Hexagon")
	for _, id in Data.championIds do
		for _, t in Data.champions[id].traits do
			Check.truthy(Data.traits[t] ~= nil, `{Data.champions[id].name}: trait {t} exists`)
		end
	end
end
