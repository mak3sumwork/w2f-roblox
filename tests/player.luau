--!strict
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local Fixtures = require("./fixtures")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Rng = require("../src/Shared/Engine/Rng")
local SharedPool = require("../src/Shared/Match/SharedPool")

local champions = Fixtures.library({
	Fixtures.champion(1, { cost = 1 }),
	Fixtures.champion(2, { cost = 2 }),
	Fixtures.champion(3, { cost = 3 }),
})

local function newPlayer(overrides: { [string]: any }?): (PlayerState.PlayerState, SharedPool.SharedPool, { string })
	local config = Config.new(overrides)
	local pool = SharedPool.new(champions, config.poolCopies)
	local events: { string } = {}
	local p = PlayerState.new({
		seat = 1,
		config = config,
		champions = champions,
		items = Data.items,
		pool = pool,
		rng = Rng.new(9),
		fire = function(name: string)
			table.insert(events, name)
		end,
	})
	return p, pool, events
end

-- Takes a copy from the pool and gives it to the player, as the shop or a drop would.
local function give(
	p: PlayerState.PlayerState,
	pool: SharedPool.SharedPool,
	champion: number,
	benchOnly: boolean?
): string
	Check.truthy(pool:Take(champion, 1), "a copy is available")
	local result = p:AcquireUnit(champion, 0, benchOnly == true)
	if result ~= "Ok" then
		pool:Return(champion, 1)
	end
	return result
end

local function consistent(p: PlayerState.PlayerState, pool: SharedPool.SharedPool, label: string)
	local held: { [number]: number } = {}
	p:CountHeld(held)
	local errors = pool:VerifyIntegrity(held)
	Check.equal(#errors, 0, `{label}: pool integrity ({errors[1] or "ok"})`)
	local layout = p.roster:CheckInvariants()
	Check.equal(#layout, 0, `{label}: roster layout ({layout[1] or "ok"})`)
end

return function()
	local p, pool, events = newPlayer()
	Check.equal(p.health, 100, "100 Health")
	Check.equal(p.gold, 0, "0 gold")
	Check.equal(p.level, 1, "level 1")
	Check.equal(p.roster:BoardCapacity(), 1, "level 1 fields 1 unit")

	-- Income: base + interest + streak; passive XP from round 2.
	local income = p:CalculateIncome(1)
	Check.equal(income.total, 2, "round 1 pays 2")
	Check.equal(income.passiveXp, 0, "no passive XP in round 1")
	p.gold = 37
	p.streak = -4
	income = p:CalculateIncome(5)
	Check.equal(income.base, 5, "round 5 base 5")
	Check.equal(income.interest, 3, "37 gold: 3 interest")
	Check.equal(income.streak, 2, "a 4-loss streak pays +2")
	Check.equal(income.passiveXp, 2, "passive XP 2")
	p.gold = 90
	p.streak = 7
	Check.equal(p:CalculateIncome(5).interest, 5, "interest caps at 5")
	Check.equal(p:CalculateIncome(5).streak, 3, "5+ streak pays +3")
	p.streak = 1
	Check.equal(p:CalculateIncome(5).streak, 0, "a streak of 1 pays nothing")
	p.gold = 0
	p.streak = 0
	p:GrantRoundIncome(2)
	Check.equal(p.gold, 2, "income paid")
	Check.equal(p.xp, 0, "2 XP finishes level 1 (needs 2)")
	Check.equal(p.level, 2, "level 2")
	Check.equal(p.roster:BoardCapacity(), 2, "level 2 fields 2 units")
	Check.truthy(table.find(events, "OnIncomeGranted") ~= nil, "income is announced")
	Check.truthy(table.find(events, "OnLevelUp") ~= nil, "level-up is announced")

	-- Buying XP: 4 gold for 4 XP, levels cascade, max level stops it.
	p.gold = 100
	Check.equal(p:TryBuyXp(), "Ok", "buy XP")
	Check.equal(p.gold, 96, "4 gold")
	Check.equal(p.level, 3, "2 + 2 XP... level 3 with 2 to spare")
	Check.equal(p.xp, 2, "XP carries over")
	p:AddXp(10000)
	Check.equal(p.level, 10, "XP caps at level 10")
	Check.equal(p.xp, 0, "no stale XP at max level")
	Check.equal(p:TryBuyXp(), "MaxLevel", "nothing to buy at max level")
	Check.equal(p.gold, 96, "...and no gold taken")
	p.gold = 3
	p.level, p.xp = 1, 0
	Check.equal(p:TryBuyXp(), "NotEnoughGold", "3 gold cannot buy XP")
	Check.equal(p.level, 1, "nothing changed")

	-- Streaks.
	p:RecordResult("Win")
	p:RecordResult("Win")
	Check.equal(p.streak, 2, "two wins")
	p:RecordResult("Draw")
	Check.equal(p.streak, 2, "a draw changes nothing")
	p:RecordResult("Loss")
	Check.equal(p.streak, -1, "a loss restarts as a loss streak")

	-- Health.
	p:ApplyDamage(30)
	Check.equal(p.health, 70, "damage")
	Check.equal(p:Heal(50), 30, "heal never passes the starting Health")
	Check.equal(p.health, 100, "full")

	-- Shop: buy needs room first, then gold; the copy leaves the shop but stays out of the pool.
	p, pool = newPlayer()
	p.shop:Refresh(1)
	consistent(p, pool, "fresh shop")
	p.gold = 0
	Check.equal(p:TryBuy(1, false), "NotEnoughGold", "no gold")
	Check.truthy(p.shop:Slots()[1] ~= 0, "the offer stays")
	p.gold = 10
	Check.equal(p:TryBuy(1, false), "Ok", "buy")
	Check.equal(p.gold, 9, "a 1-cost costs 1")
	Check.equal(p.shop:Slots()[1], 0, "the slot empties")
	Check.equal(p:TryBuy(1, false), "EmptySlot", "nothing left in that slot")
	Check.equal(p:TryBuy(0, false), "InvalidSlot", "slot 0 does not exist")
	Check.equal(p:TryBuy(6, false), "InvalidSlot", "slot 6 does not exist")
	Check.equal(p:TryBuy(1.5, false), "InvalidSlot", "slot 1.5 does not exist")
	consistent(p, pool, "after a buy")
	Check.equal(p:TryReroll(), "Ok", "reroll")
	Check.equal(p.gold, 7, "reroll costs 2")
	consistent(p, pool, "after a reroll")
	p.gold = 1
	Check.equal(p:TryReroll(), "NotEnoughGold", "1 gold cannot reroll")

	-- Selling returns every copy and pays the sell value; items go to the bag.
	Check.equal(PlayerState.SellValue(1, 1), 1, "1-cost 1-star sells for 1")
	Check.equal(PlayerState.SellValue(1, 2), 3, "1-cost 2-star sells for 3")
	Check.equal(PlayerState.SellValue(3, 2), 8, "3-cost 2-star sells for 9 - 1")
	Check.equal(PlayerState.SellValue(2, 3), 17, "2-cost 3-star sells for 18 - 1")
	p, pool = newPlayer()
	for _ = 1, 3 do
		give(p, pool, 2)
	end
	local twoStar = p.roster:Units()[1]
	Check.equal(twoStar.star, 2, "three copies made a 2-star")
	p:AddItemToBag(3)
	Check.equal(p:TryEquip(twoStar.id, 3), "Ok", "equip a sword")
	Check.equal(#p.bag, 0, "it left the bag")
	p.gold = 0
	Check.equal(p:TrySell(twoStar.id), "Ok", "sell")
	Check.equal(p.gold, 5, "a 2-cost 2-star sells for 5")
	Check.equal(pool:Remaining(2), 22, "all three copies are back")
	Check.equal(p.bag[1], 3, "the sword is back in the bag")
	Check.equal(p:TrySell(twoStar.id), "InvalidUnit", "selling twice fails")
	consistent(p, pool, "after selling")

	-- Items: bag checks, recipes, NoRecipe, unequip, bag combines.
	Check.equal(give(p, pool, 1), "Ok", "a unit to hold items")
	local holder = p.roster:Units()[1]
	Check.equal(p:TryEquip(holder.id, 99), "InvalidItem", "an item that is not in the bag")
	Check.equal(p:AddItemToBag(99), false, "unknown items never enter the bag")
	p:AddItemToBag(3)
	Check.equal(p:TryEquip(holder.id, 3), "Ok", "first sword")
	Check.equal(p:TryEquip(holder.id, 3), "Ok", "second sword combines")
	Check.equal(holder.items[1], 25, "into Soul's Sword")
	p:AddItemToBag(1)
	p:AddItemToBag(3)
	Check.equal(p:TryEquip(holder.id, 1), "Ok", "a helmet takes slot 2")
	Check.equal(p:TryEquip(holder.id, 3), "NoRecipe", "helmet + sword is not an MVP item")
	Check.equal(#holder.items, 2, "nothing changed")
	Check.truthy(table.find(p.bag, 3) ~= nil, "the sword stays in the bag")
	Check.equal(p:TryUnequip(holder.id, 2), "Ok", "take the helmet off")
	Check.equal(p:TryUnequip(holder.id, 2), "InvalidSlot", "slot 2 is empty now")
	p.bag = { 8, 4, 8 }
	Check.equal(p:TryCombineBagItems(8, 8), "Ok", "two hearts in the bag combine")
	Check.equal(table.concat(p.bag, ","), "4,45", "into Pulsing Heart")
	Check.equal(p:TryCombineBagItems(4, 4), "InvalidItem", "one vest cannot combine with itself")
	Check.equal(p:TryCombineBagItems(4, 45), "InvalidItem", "finished items never combine")
	p.bag = { 1, 3 }
	Check.equal(p:TryCombineBagItems(1, 3), "NoRecipe", "helmet + sword: no MVP recipe")
	Check.equal(#p.bag, 2, "the bag is unchanged")

	-- Bench-only purchases (the board is locked during Combat / Resolution).
	p, pool = newPlayer()
	p:AddXp(2)
	Check.equal(give(p, pool, 1), "Ok", "a copy on the bench")
	local fighter = p.roster:Units()[1]
	Check.equal(p:TryMove(fighter.id, "Board", 3, 3), "Ok", "it goes onto the board")
	Check.equal(give(p, pool, 1), "Ok", "a second copy on the bench")
	Check.equal(give(p, pool, 1, true), "UnitInCombat", "a third copy would merge into the fighting unit: refused")
	Check.equal(p.roster:CountOf(1, 1), 2, "nothing merged")
	Check.equal(give(p, pool, 2, true), "Ok", "another champion may go to the bench")
	consistent(p, pool, "bench-only")
	Check.equal(give(p, pool, 1), "Ok", "in Planning the merge is allowed")
	Check.equal(p.roster:CountOf(1, 2), 1, "a 2-star on the board")
	local survivor = p.roster:Units()[1]
	Check.equal(survivor.location, "Board", "the board copy survives")
	consistent(p, pool, "merge in planning")

	-- A full bench with a free board slot: in Planning the unit goes onto the board, while locked it is refused.
	p, pool = newPlayer({ benchSlots = 1 })
	p:AddXp(2)
	give(p, pool, 1)
	Check.equal(give(p, pool, 2, true), "RosterFull", "bench full while the board is locked: no room")
	Check.equal(give(p, pool, 2, false), "Ok", "in Planning it may land on the board")
	Check.equal(p.roster:BoardCount(), 1, "on the board")
	consistent(p, pool, "full bench")

	-- Elimination returns the shop and every unit to the pool; items leave with the player.
	p, pool = newPlayer()
	p.shop:Refresh(1)
	for _ = 1, 4 do
		give(p, pool, 1)
	end
	p:AddItemToBag(5)
	p:Eliminate(8)
	Check.truthy(not p:IsAlive(), "eliminated")
	Check.equal(p.placement, 8, "placement kept")
	Check.equal(#p.roster:Units(), 0, "no units left")
	Check.equal(#p.bag, 0, "items left the match")
	Check.equal(pool:Remaining(1), 29, "every copy is back")
	consistent(p, pool, "after elimination")
	Check.equal(p:TryBuyXp(), "PlayerEliminated", "an eliminated player cannot act")
	Check.equal(p:TryReroll(), "PlayerEliminated", "...or reroll")
	Check.equal(p:TrySell(1), "PlayerEliminated", "...or sell")
	Check.equal(p:GrantRoundIncome(5), nil, "...or earn")
	local before = p.health
	p:ApplyDamage(10)
	Check.equal(p.health, before, "...or take damage")

	-- Roster.Clone is independent.
	p, pool = newPlayer()
	give(p, pool, 1)
	local copy = p.roster:Clone()
	copy:Add(2, 1)
	copy:Units()[1].items[1] = 7
	Check.equal(#p.roster:Units(), 1, "adding to a clone leaves the real roster alone")
	Check.equal(#p.roster:Units()[1].items, 0, "a clone's items are its own")
	Check.equal(#copy:CheckInvariants(), 0, "the clone is consistent")
end
