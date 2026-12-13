--!strict
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")
local PlayerState = require("../src/Shared/Match/PlayerState")

local function newMatch(seed: number, overrides: { [string]: any }?): MatchManager.MatchManager
	return MatchManager.new({ config = Config.new(overrides), data = Data, seed = seed })
end

local function clean(m: MatchManager.MatchManager, label: string): boolean
	local pool = m:VerifyPoolIntegrity()
	local rosters = m:VerifyRosters()
	if #pool > 0 or #rosters > 0 then
		Check.truthy(false, `{label}: {pool[1] or rosters[1]}`)
		return false
	end
	return true
end

-- Moves bench units onto free board cells (front row first) while the level allows.
local function fillBoard(m: MatchManager.MatchManager, seat: number)
	local p = m:Player(seat) :: PlayerState.PlayerState
	for _, u in table.clone(p.roster:Units()) do
		if u.location == "Bench" and p.roster:BoardCount() < p.level then
			local placed = false
			for y = 3, 0, -1 do
				for x = 0, 6 do
					if not placed and p.roster:At("Board", x, y) == nil then
						placed = m:TryMove(seat, u.id, "Board", x, y) == "Ok"
					end
				end
			end
		end
	end
end

-- A simple player: buy what it can afford (keeping 0 gold), level when rich, fill the board.
local function autoplay(m: MatchManager.MatchManager, seat: number)
	local p = m:Player(seat) :: PlayerState.PlayerState
	if not p:IsAlive() then
		return
	end
	while p.gold >= 8 and not p:IsMaxLevel() and p.level < 6 do
		m:TryBuyXp(seat)
	end
	for slot = 1, 5 do
		m:TryBuy(seat, slot)
	end
	fillBoard(m, seat)
end

-- Plays the match to the end with every seat on autoplay. Checks integrity after every phase; returns false on a problem.
local function playOut(m: MatchManager.MatchManager, maxRounds: number): boolean
	local ok = true
	while not m:IsFinished() and m:Round() <= maxRounds do
		if m:Phase() == "Planning" then
			for seat = 1, #m:Players() do
				autoplay(m, seat)
			end
		end
		m:SkipPhase()
		ok = clean(m, `round {m:Round()} {m:Phase()}`) and ok
	end
	return ok
end

return function()
	-- Before Start nothing can act.
	local m = newMatch(1)
	Check.equal(m:Phase(), "NotStarted", "a new match has not started")
	Check.equal(m:TryBuyXp(1), "WrongPhase", "no actions before Start")
	m:Tick()
	Check.equal(m:Phase(), "NotStarted", "Tick does nothing before Start")

	-- Start: the opening unit, round 1 income, shops.
	m:Start()
	Check.equal(m:Round(), 1, "round 1")
	Check.equal(m:Phase(), "Planning", "Planning")
	for seat, p in m:Players() do
		Check.equal(#p.roster:Units(), 1, `seat {seat} was dealt one opening unit`)
		Check.equal(Data.champions[p.roster:Units()[1].champion].cost, 1, "a 1-cost")
		Check.equal(p.gold, 2, "round 1 income")
		Check.truthy(p.shop:Slots()[1] ~= 0, "the shop is open in round 1")
	end
	clean(m, "after Start")

	-- Hostile input.
	Check.equal(m:TryBuyXp(0), "InvalidPlayer", "seat 0")
	Check.equal(m:TryBuyXp(9), "InvalidPlayer", "seat 9")
	Check.equal(m:TryBuyXp(1.5), "InvalidPlayer", "seat 1.5")
	Check.equal(m:TryBuyXp("1" :: any), "InvalidPlayer", "a string seat")
	Check.equal(m:TryBuy(1, 0 / 0), "InvalidSlot", "NaN slot")
	Check.equal(m:TryBuy(1, math.huge), "InvalidSlot", "infinite slot")
	Check.equal(m:TryMove(1, 1.5, "Board", 0, 0), "InvalidUnit", "fractional unit id")
	Check.equal(m:TryMove(1, 100001, "Sky" :: any, 0, 0), "InvalidSlot", "unknown location")
	Check.equal(m:TryMove(1, 100001, "Board", 0, 0 / 0), "InvalidSlot", "NaN cell")
	Check.equal(m:TryMove(1, 200001, "Board", 0, 0), "InvalidUnit", "another player's unit")
	Check.equal(m:TryEquip(1, 100001, "sword" :: any), "InvalidItem", "a string item")
	Check.equal(m:TryUnequip(1, 100001, -1), "InvalidSlot", "negative item slot")
	Check.equal(m:TrySell(1, {} :: any), "InvalidUnit", "a table as unit id")
	clean(m, "after hostile input")

	-- Phase timing: Planning lasts 30 s of ticks.
	for _ = 1, 899 do
		m:Tick()
	end
	Check.equal(m:Phase(), "Planning", "still Planning after 899 ticks")
	Check.equal(m:TicksRemaining(), 1, "1 tick left")
	m:Tick()
	Check.equal(m:Phase(), "Combat", "Combat after 900 ticks")

	-- Round 1 is PvE: everyone fights encounter 1 (nobody placed a unit, so the monsters win).
	local outcomes = m:Outcomes()
	Check.equal(#outcomes, 8, "8 PvE fights")
	for _, o in outcomes do
		Check.truthy(o.matchup.pve and o.matchup.encounter == 1, "1-1 is the Gloop Nest")
		Check.equal(o.winner, "Away", "an empty board loses to the monsters")
	end
	local longest = 0
	for _, o in outcomes do
		longest = math.max(longest, (o.log :: any).endTick)
	end
	Check.equal(m:PhaseTicks(), math.max(90, longest + 60), "Combat lasts the longest fight + 2 s (at least 3 s)")
	Check.equal(m:TryMove(1, 100001, "Board", 0, 3), "UnitInCombat", "the board is locked during Combat")
	m:SkipPhase()
	Check.equal(m:Phase(), "Resolution", "Resolution")
	for seat, p in m:Players() do
		Check.equal(p.health, 100, `seat {seat}: losing a stage-1 PvE round is free`)
		Check.equal(p.streak, 0, "PvE never changes a streak")
	end
	m:SkipPhase()
	Check.equal(m:Round(), 2, "round 2")
	Check.equal(m:Player(1).gold, 2 + 2, "round 2 income on top (no interest under 10)")

	-- Round 2: place the units and beat the Gloops and the Spitter; the win pays a drop, the encounter its 3 components.
	m = newMatch(2)
	m:Start()
	local drops: { [number]: number } = {}
	m:AddListener({
		OnPveDrop = function(seat: number)
			drops[seat] = (drops[seat] or 0) + 1
		end,
	})
	for seat = 1, 8 do
		local p = m:Player(seat) :: PlayerState.PlayerState
		p.gold = 50
		p:AddXp(100)
		autoplay(m, seat)
	end
	m:SkipPhase()
	m:SkipPhase()
	m:SkipPhase()
	Check.equal(m:Round(), 2, "round 2")
	table.clear(drops)
	for seat = 1, 8 do
		autoplay(m, seat)
	end
	m:SkipPhase()
	local wins = 0
	for _, o in m:Outcomes() do
		Check.equal(o.matchup.encounter, 2, "1-2 is Gloops and a Spitter")
		if o.winner == "Home" then
			wins += 1
		end
	end
	Check.truthy(wins > 0, `strong boards beat round 2 ({wins} of 8)`)
	m:SkipPhase()
	for _, o in m:Outcomes() do
		local seat = o.matchup.home
		Check.equal(#o.loot, 3, "1-2 always pays three components")
		for _, d in o.loot do
			Check.truthy(d.type == "Item" and (d.item :: number) >= 1 and (d.item :: number) <= 8, "a component")
		end
		if o.winner == "Home" then
			Check.truthy(o.drop ~= nil, "a win adds one random drop")
			Check.equal(drops[seat], 5, "OnPveDrop for the Item Remover, the 3 components + the drop")
		else
			Check.equal(o.drop, nil, "a loss drops nothing extra")
			Check.equal(drops[seat], 4, "OnPveDrop for the Item Remover + the 3 components")
		end
	end
	clean(m, "after PvE drops")

	-- Round 4 (2-1) is PvP: 8 players, 4 pairs, everyone exactly once, no ghost.
	m:SkipPhase()
	m:SkipPhase()
	m:SkipPhase()
	m:SkipPhase()
	Check.equal(m:Round(), 4, "round 4")
	local healthBefore: { number } = {}
	for seat, p in m:Players() do
		healthBefore[seat] = p.health
	end
	m:SkipPhase()
	Check.equal(m:Phase(), "Combat", "Combat")
	local seen: { [number]: number } = {}
	for _, mu in m:Matchups() do
		Check.truthy(not mu.pve and not mu.ghost, "a real PvP pairing")
		seen[mu.home] = (seen[mu.home] or 0) + 1
		seen[mu.away] = (seen[mu.away] or 0) + 1
	end
	for seat = 1, 8 do
		Check.equal(seen[seat], 1, `seat {seat} fights exactly once`)
	end
	-- Buying during Combat: the copy goes to the bench, never the board.
	local buyer = m:Player(1) :: PlayerState.PlayerState
	buyer.gold = 20
	local boardBefore = buyer.roster:BoardCount()
	for slot = 1, 5 do
		m:TryBuy(1, slot)
	end
	Check.equal(buyer.roster:BoardCount(), boardBefore, "units bought during Combat never join the board")
	clean(m, "buying during Combat")
	m:SkipPhase()
	for _, o in m:Outcomes() do
		local mu = o.matchup
		local home, away = m:Player(mu.home) :: PlayerState.PlayerState, m:Player(mu.away) :: PlayerState.PlayerState
		if o.winner == "Home" then
			Check.equal(away.health, healthBefore[mu.away] - (2 + o.winnerSurvivors), "the loser takes 2 + survivors")
			Check.equal(home.health, healthBefore[mu.home], "the winner takes nothing")
			Check.equal(o.damage, 2 + o.winnerSurvivors, "the outcome records the damage")
		elseif o.winner == "Away" then
			Check.equal(home.health, healthBefore[mu.home] - (2 + o.winnerSurvivors), "the loser takes 2 + survivors")
		else
			Check.equal(home.health + away.health, healthBefore[mu.home] + healthBefore[mu.away], "a draw hurts nobody")
		end
	end

	-- Ghosts: with 7, 5 and 3 players alive the odd one fights a copy of another living player.
	local sawWin, sawLoss = false, false
	for _, alive in { 7, 5, 3 } do
		for seed = 1, 12 do
			local g = newMatch(100 + seed)
			g:Start()
			for seat = alive + 1, 8 do
				(g:Player(seat) :: PlayerState.PlayerState):Eliminate(seat)
			end
			for seat = 1, alive do
				local p = g:Player(seat) :: PlayerState.PlayerState
				p.gold = 10 + seat * 6
				p:AddXp(seat * 4)
				autoplay(g, seat)
			end
			while g:Round() < 4 do
				g:SkipPhase()
			end
			for seat = 1, alive do
				autoplay(g, seat)
			end
			local before: { number } = {}
			local streaks: { number } = {}
			for seat, p in g:Players() do
				before[seat] = p.health
				streaks[seat] = p.streak
			end
			g:SkipPhase()
			local ghostCount, fights = 0, 0
			local ghost: MatchManager.Matchup? = nil
			for _, mu in g:Matchups() do
				fights += 1
				if mu.ghost then
					ghostCount += 1
					ghost = mu
				end
			end
			Check.equal(ghostCount, 1, `{alive} alive: exactly one ghost fight`)
			Check.equal(fights, (alive + 1) // 2, `{alive} alive: {(alive + 1) // 2} fights`)
			local gm = ghost :: MatchManager.Matchup
			Check.truthy(
				gm.home ~= gm.away and gm.away >= 1 and gm.away <= alive,
				"the ghost copies another living player"
			)
			g:SkipPhase()
			-- Expected Health and streak change of every seat, from the real fights only.
			local expected: { number } = table.clone(before)
			local expectedStreak: { [number]: string } = {}
			for _, o in g:Outcomes() do
				local mu = o.matchup
				if o.winner == "Home" then
					expectedStreak[mu.home] = "Win"
					if not mu.ghost then
						expected[mu.away] -= o.damage
						expectedStreak[mu.away] = "Loss"
					end
				elseif o.winner == "Away" then
					expected[mu.home] -= o.damage
					expectedStreak[mu.home] = "Loss"
					if not mu.ghost then
						expectedStreak[mu.away] = "Win"
					end
				end
				if mu.ghost then
					if o.winner == "Home" then
						sawWin = true
						Check.equal(o.damage, 0, "beating the ghost hurts nobody")
					elseif o.winner == "Away" then
						sawLoss = true
						Check.equal(
							o.damage,
							Config.PlayerDamage(Config.new(), 4, o.winnerSurvivors),
							"losing to the ghost costs normal damage"
						)
					end
				end
			end
			for seat = 1, alive do
				local p = g:Player(seat) :: PlayerState.PlayerState
				Check.equal(p.health, expected[seat], `{alive} alive, seat {seat}: Health follows its own fight only`)
				local want = expectedStreak[seat]
				if want == "Win" then
					Check.truthy(p.streak > 0, `seat {seat}: a win`)
				elseif want == "Loss" then
					Check.truthy(p.streak < 0, `seat {seat}: a loss`)
				else
					Check.equal(p.streak, streaks[seat], `seat {seat}: no result, no streak change`)
				end
			end
			clean(g, "ghost round")
		end
	end
	Check.truthy(sawWin, "a player beat a ghost in some seed")
	Check.truthy(sawLoss, "a player lost to a ghost in some seed")

	-- The board lock while units fight.
	m = newMatch(3)
	m:Start()
	local p1 = m:Player(1) :: PlayerState.PlayerState
	p1.gold = 30
	p1:AddXp(10)
	autoplay(m, 1)
	local onBoard, onBench = nil, nil
	for _, u in p1.roster:Units() do
		if u.location == "Board" then
			onBoard = u
		else
			onBench = u
		end
	end
	assert(onBoard and onBench, "the test needs a unit on the board and one on the bench")
	m:SkipPhase()
	Check.equal(m:TrySell(1, onBoard.id), "UnitInCombat", "a fighting unit cannot be sold")
	Check.equal(m:TryMove(1, onBoard.id, "Bench", 8, 0), "UnitInCombat", "...or pulled off the board")
	Check.equal(m:TryMove(1, onBench.id, "Board", 6, 0), "UnitInCombat", "...and nothing joins the board")
	Check.equal(m:TryMove(1, onBench.id, "Bench", 8, 0), "Ok", "bench -> bench is fine")
	p1:AddItemToBag(3)
	Check.equal(m:TryEquip(1, onBoard.id, 3), "Ok", "items may go onto a fighting unit (they count next fight)")
	Check.equal(m:TryUnequip(1, onBoard.id, 1), "UnitInCombat", "...but not come off it")
	Check.equal(m:TrySell(1, onBench.id), "Ok", "a bench unit can be sold")
	p1.gold = 10
	Check.equal(m:TryBuyXp(1), "Ok", "XP can be bought")
	Check.equal(m:TrySetShopLock(1, true), "Ok", "the shop can be locked")
	m:SkipPhase()
	Check.equal(m:TrySell(1, onBoard.id), "UnitInCombat", "still locked in Resolution")
	local offer = table.clone(p1.shop:Slots())
	m:SkipPhase()
	Check.equal(m:Phase(), "Planning", "Planning again")
	Check.equal(table.concat(p1.shop:Slots(), ","), table.concat(offer, ","), "a locked shop keeps its offer")
	Check.equal(m:TrySell(1, onBoard.id), "Ok", "in Planning the board is free again")
	clean(m, "board lock")

	-- Eliminations and the end of the match: lowest Health places worst; equal Health, the higher seat.
	m = newMatch(4, { playerCount = 4 })
	m:Start()
	local placements: { [number]: number } = {}
	local ended = 0
	m:AddListener({
		OnPlayerEliminated = function(seat: number, placement: number)
			placements[seat] = placement
		end,
		OnMatchEnded = function(winner: number)
			ended = winner
		end,
	})
	while m:Round() < 4 do
		m:SkipPhase()
	end
	m:SkipPhase()
	local players = m:Players()
	players[2].health, players[3].health, players[4].health = -5, -5, -1
	m:SkipPhase()
	Check.equal(placements[3], 4, "equal Health: the higher seat places worse")
	Check.equal(placements[2], 3, "...the lower seat better")
	Check.equal(placements[4], 2, "less overkill places best of the fallen")
	m:SkipPhase()
	Check.equal(m:Phase(), "MatchOver", "one player left: the match is over")
	Check.equal(m:Winner(), 1, "seat 1 wins")
	Check.equal(ended, 1, "OnMatchEnded names the winner")
	Check.equal(players[1].placement, 1, "the winner places first")
	Check.equal(m:TryBuyXp(1), "WrongPhase", "nothing to do after the match")
	clean(m, "after the end")

	-- Everyone falls in the same round: the least overkill wins.
	m = newMatch(5, { playerCount = 2 })
	m:Start()
	while m:Round() < 4 do
		m:SkipPhase()
	end
	m:SkipPhase()
	m:Players()[1].health, m:Players()[2].health = -3, -1
	m:SkipPhase()
	m:SkipPhase()
	Check.equal(m:Winner(), 2, "both fell: the one with more Health left wins")

	-- Whole matches: autoplay to the end, integrity after every phase, and the same seed plays the same match.
	local function summary(seed: number): (string, boolean)
		local match = newMatch(seed)
		match:Start()
		local ok = playOut(match, 60)
		local parts = { `winner {match:Winner()}`, `round {match:Round()}` }
		for seat, p in match:Players() do
			table.insert(parts, `{seat}:{p.placement}:{p.health}:{p.gold}:{p.level}`)
		end
		return table.concat(parts, " "), ok and match:IsFinished()
	end
	local first, finished = summary(77)
	Check.truthy(finished, `an autoplay match finishes cleanly ({first})`)
	Check.equal(summary(77), first, "the same seed plays the same match")
	Check.truthy(summary(78) ~= first, "another seed plays another match")
end
