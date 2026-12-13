--!strict
-- Protocol/UnitStats: the HUD tooltip's stats come from the engine's own baking.
local Check = require("./check")
local Data = require("../src/Shared/Data")
local Types = require("../src/Shared/Engine/Types")
local UnitStats = require("../src/Shared/Protocol/UnitStats")

local lib = UnitStats.Library(Data.champions, Data.monsters, Data.specials, Data.traits, Data.items)

local function membersOf(trait: string): { Types.ChampionDef }
	local out: { Types.ChampionDef } = {}
	for _, id in Data.championIds do
		local def = Data.champions[id]
		if table.find(def.traits, trait) then
			table.insert(out, def)
		end
	end
	return out
end

return function()
	local def = Data.champions[Data.championIds[1]]
	local alone = UnitStats.Alone(lib, { id = 7, champion = def.id, star = 2, x = 0, y = 0, items = {} })
	assert(alone, "alone: stats for a champion")
	Check.equal(alone.maxHp, def.hp[2], "alone: 2-star Health")
	Check.equal(alone.ad, def.ad[2], "alone: 2-star AD")
	Check.equal(alone.armor, def.armor, "alone: armor")
	Check.equal(alone.mr, def.mr, "alone: MR")
	Check.equal(alone.attackSpeed, def.attackSpeed, "alone: attack speed")
	Check.equal(alone.range, def.range, "alone: range")
	Check.equal(alone.manaMax, def.mana.max, "alone: max mana")
	Check.equal(alone.ap, 100, "alone: everyone starts at 100 AP")

	-- A component's flat stats land on the holder.
	local component: Types.ItemDef? = nil
	for _, item in Data.items do
		if item.component and item.stats.armor > 0 and (component == nil or item.id < component.id) then
			component = item
		end
	end
	assert(component, "an armor component exists")
	local armored =
		UnitStats.Alone(lib, { id = 7, champion = def.id, star = 1, x = 0, y = 0, items = { component.id } })
	assert(armored, "alone with an item")
	Check.equal(armored.armor, def.armor + component.stats.armor, "item armor is added")

	Check.equal(
		UnitStats.Alone(lib, { id = 1, champion = -5, star = 1, x = 0, y = 0, items = {} }),
		nil,
		"unknown champion"
	)

	-- Two Bastions on a board reach the first breakpoint: their armor is higher than alone.
	local bastions = membersOf("Bastion")
	assert(#bastions >= 2, "two Bastion champions exist")
	local a, b = bastions[1], bastions[2]
	local board = UnitStats.Board(lib, {
		{ id = 11, champion = a.id, star = 1, x = 2, y = 3, items = {} },
		{ id = 12, champion = b.id, star = 1, x = 4, y = 3, items = {} },
	}, { level = 2, seliniGold = 0, modules = {} })
	local solo = UnitStats.Alone(lib, { id = 11, champion = a.id, star = 1, x = 2, y = 3, items = {} })
	assert(board[11] and board[12] and solo, "board stats by roster id")
	Check.truthy(board[11].armor > solo.armor, "Bastion (2) raises armor on the board")
	Check.equal(next(UnitStats.Board(lib, {}, nil)), nil, "an empty board has no stats")
end
