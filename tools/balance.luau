--!strict
-- Balance simulator: N matches of 8 bots, headless. Checks pool and roster integrity after every action and reports
-- fight lengths and, per champion and per active trait, how the boards that fielded it placed.
-- Usage: lune run tools/balance -- --matches 200 --seed 1000
-- A champion counts once per final board (the player's last board before they were eliminated, or the winner's).

local process = require("@lune/process")

local Bot = require("../src/Shared/Match/Bot")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")
local Origins = require("../src/Shared/Match/Origins")
local Traits = require("../src/Shared/Engine/Traits")

local matches, firstSeed = 200, 1000
local args = process.args
local i = 1
while i <= #args do
	if args[i] == "--matches" then
		matches = tonumber(args[i + 1]) or matches
		i += 1
	elseif args[i] == "--seed" then
		firstSeed = tonumber(args[i + 1]) or firstSeed
		i += 1
	end
	i += 1
end

local ACTIONS = { "TryBuy", "TrySell", "TryMove", "TryEquip", "TryUnequip", "TryReroll", "TryBuyXp", "TryCombineItems" }

type Tally = { boards: number, top4: number, wins: number, placeSum: number }

local function tally(t: { [any]: Tally }, key: any, placement: number)
	local row = t[key] or { boards = 0, top4 = 0, wins = 0, placeSum = 0 }
	row.boards += 1
	row.placeSum += placement
	if placement <= 4 then
		row.top4 += 1
	end
	if placement == 1 then
		row.wins += 1
	end
	t[key] = row
end

local byChampion: { [number]: Tally } = {}
local byTrait: { [string]: Tally } = {}
local errors: { string } = {}
local actions, rounds, minRounds, maxRounds = 0, 0, math.huge, 0
local fights, fightTicks, overtimeFights, limitFights = 0, 0, 0, 0

for seed = firstSeed, firstSeed + matches - 1 do
	local ok, err = pcall(function()
		local m = MatchManager.new({ config = Config.new(), data = Data, seed = seed })
		local raw = m :: any
		for _, name in ACTIONS do
			local original = MatchManager[name]
			raw[name] = function(self: any, ...: any)
				local result = original(self, ...)
				actions += 1
				local problems = m:VerifyPoolIntegrity()
				for _, e in m:VerifyRosters() do
					table.insert(problems, e)
				end
				if #problems > 0 then
					error(`seed {seed}, {name}: {problems[1]}`)
				end
				return result
			end
		end
		local bots = {}
		for seat = 1, 8 do
			bots[seat] = Bot.new(seat, seed)
		end
		local lastBoard: { [number]: { number } } = {}
		local lastTraits: { [number]: { Traits.Active } } = {}
		m:Start()
		while not m:IsFinished() do
			assert(m:Round() <= 100, `seed {seed}: the match did not end by round 100`)
			if m:Phase() == "Planning" then
				for _, bot in bots do
					bot:Tick(m)
				end
			end
			m:SkipPhase()
			if m:Phase() == "Combat" then
				for seat, p in m:Players() do
					if p:IsAlive() then
						local board: { number } = {}
						for _, u in p.roster:Units() do
							local real = Data.champions[u.champion] ~= nil -- plants and rewards are not in the table
							if u.location == "Board" and real and not table.find(board, u.champion) then
								table.insert(board, u.champion)
							end
						end
						lastBoard[seat] = board
						lastTraits[seat] = Origins.BoardTraits(p, m.data)
					end
				end
				for _, o in m:Outcomes() do
					local log = o.log
					if log and not o.matchup.pve then
						fights += 1
						fightTicks += log.endTick
						if log.endTick > 900 then
							overtimeFights += 1
						end
						if log.reason == "Limit" then
							limitFights += 1
						end
					end
				end
			end
			local problems = m:VerifyPoolIntegrity()
			if #problems > 0 then
				error(`seed {seed}, phase {m:Phase()}: {problems[1]}`)
			end
		end
		rounds += m:Round()
		minRounds = math.min(minRounds, m:Round())
		maxRounds = math.max(maxRounds, m:Round())
		for seat, p in m:Players() do
			local board = lastBoard[seat] or {}
			for _, champion in board do
				tally(byChampion, champion, p.placement)
			end
			for _, a in lastTraits[seat] or {} do
				if a.tier > 0 then
					tally(byTrait, `{a.name} ({Data.traits[a.name].breakpoints[a.tier]})`, p.placement)
				end
			end
		end
	end)
	if not ok then
		table.insert(errors, tostring(err))
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f%%", 100 * a / b) else "    -"
end

local played = matches - #errors
print(
	`{matches} matches (seeds {firstSeed}..{firstSeed + matches - 1}), 8 bots each: {#errors} errors, {actions} actions checked`
)
for k = 1, math.min(3, #errors) do
	print(`  error: {errors[k]}`)
end
if played > 0 then
	print(string.format("rounds per match: mean %.1f (min %d, max %d)", rounds / played, minRounds, maxRounds))
end
print(
	string.format(
		"PvP fights: %d, mean %.1f s, %s reach overtime, %d hard-limit ends",
		fights,
		fightTicks / math.max(1, fights) / 30,
		pct(overtimeFights, fights),
		limitFights
	)
)

local function report(title: string, rows: { [any]: Tally }, label: (any) -> string)
	local keys: { any } = {}
	for k in rows do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		local ra, rb = rows[a], rows[b]
		if ra.top4 * rb.boards ~= rb.top4 * ra.boards then
			return ra.top4 * rb.boards > rb.top4 * ra.boards
		end
		return tostring(a) < tostring(b)
	end)
	print()
	print(string.format("%-18s %6s %7s %7s %6s", title, "boards", "top 4", "wins", "place"))
	for _, k in keys do
		local r = rows[k]
		print(
			string.format(
				"%-18s %6d %7s %7s %6.2f",
				label(k),
				r.boards,
				pct(r.top4, r.boards),
				pct(r.wins, r.boards),
				r.placeSum / r.boards
			)
		)
	end
end

report("champion", byChampion, function(id: any): string
	return `{Data.champions[id].name} ({Data.champions[id].cost})`
end)
report("trait (tier)", byTrait, function(name: any): string
	return name
end)

if #errors > 0 then
	process.exit(1)
end
