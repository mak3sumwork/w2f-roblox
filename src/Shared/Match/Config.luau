--!strict
-- Every number of the match rules (C++ `GameConfig`, ../w2f/server/include/w2f/Config.h). Time is integer ticks (30 per second).
-- `Config.new(overrides)` returns a validated copy, so a test or a story mission can change a rule without touching the defaults.

local Fixed = require("../Engine/Fixed")

export type StreakBonus = { minStreak: number, gold: number }

export type MatchConfig = {
	-- Players and boards
	playerCount: number,
	startingHealth: number,
	startingGold: number,
	benchSlots: number,
	boardColumns: number,
	boardRows: number,
	maxItemsPerUnit: number,
	maxLevel: number,
	maxCost: number,

	-- Leveling: xpToNextLevel[L] = XP needed to go from level L to L + 1.
	buyXpCost: number,
	buyXpAmount: number,
	xpToNextLevel: { number },
	firstPassiveXpRound: number,
	passiveXpPerRound: number,

	-- Income: incomeByRound[r] is the base income of round r; later rounds get incomeAfterTable.
	incomeByRound: { number },
	incomeAfterTable: number,
	interestStepGold: number,
	interestPerStep: number,
	interestCap: number,
	streakBonuses: { StreakBonus }, -- ascending minStreak; the highest one reached applies (win or loss streaks)

	-- Shop and pool: shopOdds[level][cost] = relative weight; poolCopies[cost] = copies of EACH champion of that cost.
	shopSlots: number,
	rerollCost: number,
	shopOdds: { { number } },
	poolCopies: { number },
	openingUnitCosts: { number }, -- before round 1 every player is dealt one random unit of each of these costs, free

	-- Phases
	planningTicks: number,
	-- Contracts (Match/Contracts): offered in the Planning of these rounds ({stage, round in stage}), which lasts
	-- contractPlanningBonusTicks longer. Only these three per match (user, 2026-12-14).
	contractRounds: { { number } },
	contractPlanningBonusTicks: number,
	combatMaxTicks: number, -- the longest a Combat phase can last (covers the fight hard limit + the linger)
	combatLingerTicks: number, -- the phase ends this long after the round's last fight ended...
	combatMinTicks: number, -- ...but never sooner than this
	resolutionTicks: number,

	-- Stages: stage 1 has firstStageRounds rounds (1-1..1-3), every later stage roundsPerStage (2-1..2-7).
	firstStageRounds: number,
	roundsPerStage: number,
	firstStagePveRounds: number, -- the first N rounds of stage 1 are PvE
	pveRoundInLaterStages: number, -- round X-N of every later stage is PvE (0 = none)
	pveLossDamageFromStage: number, -- from this stage on, losing a PvE round hurts like a PvP loss (0 = never)
	-- Item Removers every living player gets in each creep (PvE) round, by creep round (1st, 2nd, ...); past the list, the
	-- last value repeats. The same for everyone: never a random drop.
	removersPerCreepRound: { number },

	-- Player damage: the loser takes damageByStage[stage] (the last entry repeats) + damagePerSurvivor per surviving winner unit.
	damageByStage: { number },
	damagePerSurvivor: number,
}

local Config = {}

local function defaults(): MatchConfig
	return {
		playerCount = 8,
		startingHealth = 100,
		startingGold = 0,
		benchSlots = 9,
		boardColumns = 7,
		boardRows = 4,
		maxItemsPerUnit = 3,
		maxLevel = 10,
		maxCost = 5,

		buyXpCost = 4,
		buyXpAmount = 4,
		xpToNextLevel = { 2, 2, 6, 10, 20, 36, 48, 76, 84 },
		firstPassiveXpRound = 2,
		passiveXpPerRound = 2,

		incomeByRound = { 2, 2, 3, 4 },
		incomeAfterTable = 5,
		interestStepGold = 10,
		interestPerStep = 1,
		interestCap = 5,
		streakBonuses = { { minStreak = 2, gold = 1 }, { minStreak = 4, gold = 2 }, { minStreak = 5, gold = 3 } },

		shopSlots = 5,
		rerollCost = 2,
		shopOdds = {
			{ 100, 0, 0, 0, 0 }, -- level 1
			{ 100, 0, 0, 0, 0 },
			{ 75, 25, 0, 0, 0 },
			{ 55, 30, 15, 0, 0 },
			{ 45, 33, 20, 2, 0 }, -- level 5
			{ 30, 40, 25, 5, 0 },
			{ 19, 30, 35, 15, 1 },
			{ 16, 20, 35, 25, 4 },
			{ 9, 15, 30, 30, 16 },
			{ 5, 10, 20, 40, 25 }, -- level 10
		},
		poolCopies = { 29, 22, 18, 12, 10 },
		openingUnitCosts = { 1 },

		planningTicks = 30 * Fixed.TICKS_PER_SECOND,
		contractRounds = { { 2, 1 }, { 3, 2 }, { 4, 2 } },
		contractPlanningBonusTicks = 20 * Fixed.TICKS_PER_SECOND,
		combatMaxTicks = 125 * Fixed.TICKS_PER_SECOND,
		combatLingerTicks = 2 * Fixed.TICKS_PER_SECOND,
		combatMinTicks = 3 * Fixed.TICKS_PER_SECOND,
		resolutionTicks = 3 * Fixed.TICKS_PER_SECOND,

		firstStageRounds = 3,
		roundsPerStage = 7,
		firstStagePveRounds = 3,
		pveRoundInLaterStages = 0,
		pveLossDamageFromStage = 2,
		removersPerCreepRound = { 1, 1, 1, 2, 1 },

		damageByStage = { 0, 2, 5, 8, 11, 14, 18 },
		damagePerSurvivor = 1,
	}
end

-- Every problem with a config, as readable lines (empty = valid).
function Config.Validate(c: MatchConfig): { string }
	local errors: { string } = {}
	local function need(ok: boolean, message: string)
		if not ok then
			table.insert(errors, message)
		end
	end
	local function allAtLeast(list: { number }, min: number): boolean
		for _, v in list do
			if v < min then
				return false
			end
		end
		return true
	end

	need(c.playerCount >= 2 and c.playerCount <= 8, "playerCount must be 2..8")
	need(c.startingHealth > 0, "startingHealth must be > 0")
	need(c.startingGold >= 0, "startingGold must be >= 0")
	need(c.benchSlots >= 1, "benchSlots must be >= 1")
	need(c.boardColumns == 7 and c.boardRows == 4, "the board is 7 x 4 (the arena is built from it)")
	need(c.maxItemsPerUnit >= 0, "maxItemsPerUnit must be >= 0")
	need(c.maxLevel >= 1 and c.maxLevel <= c.boardColumns * c.boardRows, "maxLevel must be 1..board cells")
	need(c.maxCost >= 1, "maxCost must be >= 1")

	need(c.buyXpCost >= 0 and c.buyXpAmount > 0, "buyXpCost must be >= 0 and buyXpAmount > 0")
	need(#c.xpToNextLevel == c.maxLevel - 1, "xpToNextLevel needs maxLevel - 1 entries")
	need(allAtLeast(c.xpToNextLevel, 1), "xpToNextLevel entries must be > 0")
	need(c.firstPassiveXpRound >= 1 and c.passiveXpPerRound >= 0, "invalid passive XP values")

	need(allAtLeast(c.incomeByRound, 0) and c.incomeAfterTable >= 0, "income must be >= 0")
	need(
		c.interestStepGold > 0 and c.interestPerStep >= 0 and c.interestCap >= 0,
		"interestStepGold must be > 0, interestPerStep and interestCap >= 0"
	)
	local lastStreak = 0
	for _, b in c.streakBonuses do
		need(b.minStreak > lastStreak, "streakBonuses must be strictly ascending and > 0")
		need(b.gold >= 0, "streak bonus gold must be >= 0")
		lastStreak = b.minStreak
	end

	need(c.shopSlots >= 1 and c.rerollCost >= 0, "shopSlots must be >= 1 and rerollCost >= 0")
	need(#c.shopOdds == c.maxLevel, "shopOdds needs one row per level")
	for level, row in c.shopOdds do
		local total = 0
		for _, w in row do
			total += w
		end
		need(
			#row == c.maxCost and allAtLeast(row, 0) and total > 0,
			`shopOdds[{level}] needs maxCost weights >= 0, sum > 0`
		)
	end
	need(#c.poolCopies == c.maxCost and allAtLeast(c.poolCopies, 1), "poolCopies needs maxCost entries > 0")
	need(
		#c.removersPerCreepRound >= 1 and allAtLeast(c.removersPerCreepRound, 0),
		"removersPerCreepRound needs at least one entry >= 0"
	)
	for _, cost in c.openingUnitCosts do
		need(cost >= 1 and cost <= c.maxCost, "openingUnitCosts entries must be 1..maxCost")
	end

	need(c.planningTicks > 0 and c.combatMaxTicks > 0 and c.resolutionTicks > 0, "phase durations must be > 0 ticks")
	need(c.combatLingerTicks >= 0 and c.combatMinTicks >= 1, "combatLingerTicks must be >= 0, combatMinTicks >= 1")
	need(c.combatMinTicks <= c.combatMaxTicks, "combatMinTicks must be <= combatMaxTicks")

	need(c.firstStageRounds >= 1 and c.roundsPerStage >= 1, "stages need at least one round")
	need(
		c.firstStagePveRounds >= 0 and c.firstStagePveRounds <= c.firstStageRounds,
		"firstStagePveRounds must be 0..firstStageRounds"
	)
	need(
		c.pveRoundInLaterStages >= 0 and c.pveRoundInLaterStages <= c.roundsPerStage,
		"pveRoundInLaterStages must be 0..roundsPerStage"
	)
	need(c.pveLossDamageFromStage >= 0, "pveLossDamageFromStage must be >= 0")
	need(c.contractPlanningBonusTicks >= 0, "contractPlanningBonusTicks must be >= 0")
	for _, at in c.contractRounds do
		need(
			#at == 2 and at[1] >= 2 and at[2] >= 1 and at[2] <= c.roundsPerStage,
			"contractRounds entries are {stage >= 2, 1..roundsPerStage}"
		)
	end

	need(#c.damageByStage >= 1 and allAtLeast(c.damageByStage, 0), "damageByStage needs entries >= 0")
	need(c.damagePerSurvivor >= 0, "damagePerSurvivor must be >= 0")
	return errors
end

-- The defaults with `overrides` applied (a shallow merge). Errors with every problem if the result is invalid.
function Config.new(overrides: { [string]: any }?): MatchConfig
	local c: { [string]: any } = defaults()
	if overrides then
		for k, v in overrides do
			assert(c[k] ~= nil, `Config: unknown field {k}`)
			c[k] = v
		end
	end
	local config = c :: MatchConfig
	local errors = Config.Validate(config)
	assert(#errors == 0, `Config: {table.concat(errors, "; ")}`)
	return config
end

-- Round 1 is 1-1, round 4 is 2-1, round 11 is 3-1 (with the default 3 + 7 layout).
function Config.StageOf(c: MatchConfig, round: number): (number, number)
	local r = math.max(1, round)
	if r <= c.firstStageRounds then
		return 1, r
	end
	local after = r - c.firstStageRounds - 1
	return 2 + after // c.roundsPerStage, 1 + after % c.roundsPerStage
end

-- Which contract this round offers (1 for the match's first, ...), 0 when it offers none.
function Config.ContractIndex(c: MatchConfig, round: number): number
	local stage, inStage = Config.StageOf(c, round)
	for index, at in c.contractRounds do
		if at[1] == stage and at[2] == inStage then
			return index
		end
	end
	return 0
end

function Config.IsPveRound(c: MatchConfig, round: number): boolean
	local stage, inStage = Config.StageOf(c, round)
	if stage == 1 then
		return inStage <= c.firstStagePveRounds
	end
	return c.pveRoundInLaterStages > 0 and inStage == c.pveRoundInLaterStages
end

-- Which creep (PvE) round this is: 1 for the first one of the match, ... (0 for a PvP round).
function Config.CreepRoundIndex(c: MatchConfig, round: number): number
	if not Config.IsPveRound(c, round) then
		return 0
	end
	local n = 0
	for r = 1, round do
		if Config.IsPveRound(c, r) then
			n += 1
		end
	end
	return n
end

-- Item Removers every living player gets in this round (0 outside creep rounds).
function Config.RemoversFor(c: MatchConfig, round: number): number
	local index = Config.CreepRoundIndex(c, round)
	if index == 0 then
		return 0
	end
	local list = c.removersPerCreepRound
	return list[math.min(index, #list)]
end

-- Does losing this PvE round cost Health?
function Config.PveLossHurts(c: MatchConfig, round: number): boolean
	local stage = Config.StageOf(c, round)
	return c.pveLossDamageFromStage > 0 and stage >= c.pveLossDamageFromStage
end

-- Damage the loser of a round takes, given how many units the winner has left alive.
function Config.PlayerDamage(c: MatchConfig, round: number, winnerSurvivors: number): number
	local stage = Config.StageOf(c, round)
	local base = c.damageByStage[math.min(stage, #c.damageByStage)]
	return base + math.max(0, winnerSurvivors) * c.damagePerSurvivor
end

-- Base income paid at the start of `round` (before interest and streak).
function Config.BaseIncome(c: MatchConfig, round: number): number
	return c.incomeByRound[round] or c.incomeAfterTable
end

return Config
