--!strict
-- Bots play whole matches through the public actions; pool and roster integrity are checked after EVERY action.
local Bot = require("../src/Shared/Match/Bot")
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")

local ACTIONS = { "TryBuy", "TrySell", "TryMove", "TryEquip", "TryUnequip", "TryReroll", "TryBuyXp", "TryCombineItems" }

type Stats = {
	actions: number,
	problems: { string },
	itemsEquipped: number,
	maxLevel: number,
	fullBoards: number,
	boards: number,
}

-- Wraps the match's actions so every one is followed by the integrity checks.
local function watch(m: MatchManager.MatchManager, stats: Stats)
	local raw = m :: any
	for _, name in ACTIONS do
		local original = MatchManager[name]
		raw[name] = function(self: any, ...: any)
			local result = original(self, ...)
			stats.actions += 1
			for _, e in m:VerifyPoolIntegrity() do
				table.insert(stats.problems, `{name}: {e}`)
			end
			for _, e in m:VerifyRosters() do
				table.insert(stats.problems, `{name}: {e}`)
			end
			if name == "TryEquip" and result == "Ok" then
				stats.itemsEquipped += 1
			end
			return result
		end
	end
end

local function play(seed: number): (MatchManager.MatchManager, Stats)
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = seed })
	local stats: Stats = { actions = 0, problems = {}, itemsEquipped = 0, maxLevel = 1, fullBoards = 0, boards = 0 }
	watch(m, stats)
	local bots = {}
	for seat = 1, 8 do
		bots[seat] = Bot.new(seat, seed)
	end
	m:Start()
	while not m:IsFinished() and m:Round() <= 80 do
		if m:Phase() == "Planning" then
			for _, bot in bots do
				bot:Tick(m)
			end
			for _, p in m:Players() do
				if p:IsAlive() then
					stats.boards += 1
					if p.roster:BoardCount() == p.level then
						stats.fullBoards += 1
					end
					stats.maxLevel = math.max(stats.maxLevel, p.level)
				end
			end
		end
		m:SkipPhase()
	end
	return m, stats
end

return function()
	local m, stats = play(11)
	Check.truthy(m:IsFinished(), `a bot match finishes (round {m:Round()})`)
	Check.equal(#stats.problems, 0, `integrity holds after all {stats.actions} actions ({stats.problems[1] or "ok"})`)
	Check.truthy(stats.actions > 500, `bots act a lot ({stats.actions} actions)`)
	Check.truthy(stats.itemsEquipped > 10, `bots equip their items ({stats.itemsEquipped})`)
	Check.truthy(stats.maxLevel >= 8, `bots level up (max level {stats.maxLevel})`)
	Check.truthy(
		stats.fullBoards >= stats.boards * 0.9,
		`bots fill their boards ({stats.fullBoards} of {stats.boards})`
	)
	local places: { [number]: boolean } = {}
	for _, p in m:Players() do
		places[p.placement] = true
	end
	for place = 1, 8 do
		Check.truthy(places[place], `placement {place} was given out`)
	end
	Check.equal(m:Player(m:Winner()).placement, 1, "the winner placed first")

	-- Bots only act in Planning, once per round.
	local idle = MatchManager.new({ config = Config.new(), data = Data, seed = 3 })
	local bot = Bot.new(1, 3)
	bot:Tick(idle)
	Check.equal(idle:Player(1).gold, 0, "a bot does nothing before the match starts")
	idle:Start()
	bot:Tick(idle)
	local after = idle:Player(1).gold
	bot:Tick(idle)
	Check.equal(idle:Player(1).gold, after, "a bot plays once per round")

	-- Same seed, same match.
	local function summary(seed: number): string
		local match = play(seed)
		local parts = { `{match:Winner()}@{match:Round()}` }
		for seat, p in match:Players() do
			table.insert(parts, `{seat}:{p.placement}:{p.health}`)
		end
		return table.concat(parts, " ")
	end
	Check.equal(summary(21), summary(21), "bot matches are deterministic")
end
