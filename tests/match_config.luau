--!strict
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")

return function()
	local c = Config.new()
	Check.equal(#Config.Validate(c), 0, "the defaults are valid")
	Check.equal(c.playerCount, 8, "8 players")
	Check.equal(c.startingHealth, 100, "100 starting Health")
	Check.equal(c.benchSlots, 9, "bench 9")
	Check.equal(c.maxItemsPerUnit, 3, "3 items per unit")
	Check.equal(c.planningTicks, 900, "Planning 30 s")
	Check.equal(c.resolutionTicks, 90, "Resolution 3 s")
	Check.equal(c.combatMaxTicks, 3750, "Combat at most 125 s (the 120 s fight limit + linger)")
	Check.equal(c.rerollCost, 2, "reroll 2 gold")
	Check.equal(c.buyXpCost, 4, "buy XP: 4 gold...")
	Check.equal(c.buyXpAmount, 4, "...for 4 XP")
	Check.equal(c.poolCopies[1], 29, "29 copies of each 1-cost")
	Check.equal(c.poolCopies[5], 10, "10 copies of each 5-cost")
	Check.equal(#c.xpToNextLevel, 9, "XP table covers levels 1..9")

	-- Every shop-odds row is a percent table.
	for level, row in c.shopOdds do
		local total = 0
		for _, w in row do
			total += w
		end
		Check.equal(total, 100, `shop odds at level {level} sum to 100`)
	end

	-- Stage-round naming.
	local function sr(round: number): string
		local stage, inStage = Config.StageOf(c, round)
		return `{stage}-{inStage}`
	end
	Check.equal(sr(1), "1-1", "round 1 is 1-1")
	Check.equal(sr(3), "1-3", "round 3 is 1-3")
	Check.equal(sr(4), "2-1", "round 4 is 2-1")
	Check.equal(sr(10), "2-7", "round 10 is 2-7")
	Check.equal(sr(11), "3-1", "round 11 is 3-1")
	Check.equal(sr(0), "1-1", "round 0 is treated as 1-1")

	-- PvE rounds: 1-1..1-3 only in the MVP (no X-7 rounds until there are more monsters).
	Check.truthy(Config.IsPveRound(c, 1) and Config.IsPveRound(c, 2) and Config.IsPveRound(c, 3), "1-1..1-3 are PvE")
	Check.truthy(not Config.IsPveRound(c, 4), "2-1 is PvP")
	Check.truthy(not Config.IsPveRound(c, 10), "2-7 is PvP in the MVP")
	local withBosses = Config.new({ pveRoundInLaterStages = 7 })
	Check.truthy(Config.IsPveRound(withBosses, 10), "with pveRoundInLaterStages = 7, 2-7 is PvE")
	Check.truthy(Config.IsPveRound(withBosses, 17), "...and 3-7")
	Check.truthy(not Config.IsPveRound(withBosses, 11), "...but not 3-1")
	Check.truthy(not Config.PveLossHurts(c, 3), "losing a stage-1 PvE round is free")
	Check.truthy(Config.PveLossHurts(c, 10), "from stage 2, losing PvE hurts")

	-- Player damage: stage base + 1 per surviving winner unit; the last entry repeats.
	Check.equal(Config.PlayerDamage(c, 4, 0), 2, "2-1 base damage 2")
	Check.equal(Config.PlayerDamage(c, 4, 3), 5, "2-1 with 3 survivors: 2 + 3")
	Check.equal(Config.PlayerDamage(c, 11, 1), 6, "3-1: 5 + 1")
	Check.equal(Config.PlayerDamage(c, 46, 0), 18, "stage 7: 18")
	Check.equal(Config.PlayerDamage(c, 200, 2), 20, "stages past the table use the last entry")
	Check.equal(Config.PlayerDamage(c, 4, -3), 2, "negative survivors count as 0")

	-- Income.
	Check.equal(Config.BaseIncome(c, 1), 2, "round 1 income 2")
	Check.equal(Config.BaseIncome(c, 3), 3, "round 3 income 3")
	Check.equal(Config.BaseIncome(c, 4), 4, "round 4 income 4")
	Check.equal(Config.BaseIncome(c, 5), 5, "then 5 every round")

	-- Overrides are checked; the defaults are never shared.
	local small = Config.new({ playerCount = 3 })
	Check.equal(small.playerCount, 3, "an override applies")
	small.xpToNextLevel[1] = 99
	Check.equal(Config.new().xpToNextLevel[1], 2, "a config's tables are its own copy")
	local function rejects(overrides: { [string]: any }, expected: string)
		local ok, err = pcall(Config.new, overrides)
		Check.equal(ok, false, `{expected}: rejected`)
		Check.truthy(string.find(tostring(err), expected, 1, true) ~= nil, `message mentions '{expected}' ({err})`)
	end
	rejects({ playerCount = 9 }, "playerCount")
	rejects({ playerCount = 1 }, "playerCount")
	rejects({ nonsense = 1 }, "unknown field nonsense")
	rejects({ xpToNextLevel = { 2, 2 } }, "xpToNextLevel")
	rejects({ shopOdds = { { 0, 0, 0, 0, 0 } } }, "shopOdds")
	rejects({ streakBonuses = { { minStreak = 3, gold = 1 }, { minStreak = 2, gold = 1 } } }, "streakBonuses")
	rejects({ poolCopies = { 29, 22, 0, 12, 10 } }, "poolCopies")
	rejects({ damageByStage = {} }, "damageByStage")
	rejects({ firstStagePveRounds = 4 }, "firstStagePveRounds")
	rejects({ openingUnitCosts = { 6 } }, "openingUnitCosts")
end
