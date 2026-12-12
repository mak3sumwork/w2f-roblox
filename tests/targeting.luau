--!strict
local Check = require("./check")
local Fixtures = require("./fixtures")
local Targeting = require("../src/Shared/Engine/Targeting")
local Types = require("../src/Shared/Engine/Types")

local function ids(list: { Types.Unit }): string
	local out = {}
	for _, u in list do
		table.insert(out, u.id)
	end
	return table.concat(out, ",")
end

return function()
	local def = Fixtures.champion(1)
	-- ids 1,2,3 are side A; 4,5,6 are side B.
	local sim = Fixtures.sim({
		{ def = def, side = "A", x = 3, y = 3 },
		{ def = def, side = "A", x = 2, y = 3 },
		{ def = def, side = "A", x = 5, y = 1 },
		{ def = def, side = "B", x = 4, y = 3 },
		{ def = def, side = "B", x = 3, y = 4 },
		{ def = def, side = "B", x = 0, y = 7 },
	})
	local caster = sim.units[1]

	Check.equal(ids(Targeting.Select(sim, caster, { kind = "Self" })), "1", "Self")
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "AllEnemies" })), "4,5,6", "AllEnemies in id order")
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "AllAllies" })), "1,2,3", "AllAllies includes the caster")
	Check.equal(
		ids(Targeting.Select(sim, caster, { kind = "AdjacentEnemies" })),
		"4,5",
		"AdjacentEnemies (3,3) touches (4,3) and (3,4)"
	)
	Check.equal(
		ids(Targeting.Select(sim, caster, { kind = "NearestEnemies", count = 2 })),
		"4,5",
		"NearestEnemies count 2"
	)
	Check.equal(
		ids(Targeting.Select(sim, caster, { kind = "NearestEnemies", count = 9 })),
		"4,5,6",
		"count larger than the list"
	)
	Check.equal(
		Targeting.Nearest(sim, caster) and (Targeting.Nearest(sim, caster) :: any).id,
		4,
		"Nearest ties go to the lowest id"
	)

	sim.units[2].hp = 100
	sim.units[3].hp = 100
	sim.units[5].hp = 40
	sim.units[6].hp = 900
	Check.equal(
		ids(Targeting.Select(sim, caster, { kind = "LowestHpAllies", count = 2 })),
		"2,3",
		"LowestHpAllies ties by id"
	)
	Check.equal(
		ids(Targeting.Select(sim, caster, { kind = "LowestHpAllies", count = 1 })),
		"2",
		"LowestHpAllies count 1"
	)
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "LowestHpEnemy" })), "5", "LowestHpEnemy")
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "HighestHpEnemy" })), "4", "HighestHpEnemy: 1000 beats 900")

	caster.target = 6
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "CurrentTarget" })), "6", "CurrentTarget")
	sim.units[6].hp = 0
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "CurrentTarget" })), "", "a dead CurrentTarget is nobody")
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "AllEnemies" })), "4,5", "dead units are never targeted")
	sim.units[4].hp = 0
	sim.units[5].hp = 0
	Check.equal(Targeting.Nearest(sim, caster), nil, "no enemies left")
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "LowestHpEnemy" })), "", "empty enemy list")
	caster.hp = 0
	Check.equal(ids(Targeting.Select(sim, caster, { kind = "Self" })), "", "a dead caster targets nobody")

	local ok = pcall(function()
		Targeting.Select(sim, sim.units[2], { kind = "Everyone" :: any })
	end)
	Check.equal(ok, false, "unknown target kinds are an error")
end
