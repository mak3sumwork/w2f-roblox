--!strict
-- Contracts (Match/Contracts): three per match at 2-1, 3-2, 4-2, one tier per contract round for the whole lobby,
-- 3 offers of that tier per player, a longer Planning, an open offer signed when Planning ends, pay and team stats.
local Bot = require("../src/Shared/Match/Bot")
local Check = require("./check")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Config = require("../src/Shared/Match/Config")
local Contracts = require("../src/Shared/Match/Contracts")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Protocol = require("../src/Shared/Protocol")
local Session = require("../src/Shared/Protocol/Session")
local Views = require("../src/Shared/Protocol/Views")

local function newMatch(seed: number): MatchManager.MatchManager
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = seed })
	m:Start()
	return m
end

-- Skips phases until Planning of `round`.
local function toPlanning(m: MatchManager.MatchManager, round: number)
	while not (m:Round() == round and m:Phase() == "Planning") do
		m:SkipPhase()
	end
end

-- Puts one chosen contract on the player's table at `tier`.
local function offerOnly(p: PlayerState.PlayerState, id: string, tier: number)
	p.contracts.offer = { id }
	p.contracts.offerTier = tier
end

local function def(id: string): Contracts.ContractDef
	return Contracts.Get(id) :: Contracts.ContractDef
end

return function()
	-- Rounds: only 2-1, 3-2 and 4-2 offer one (round 4 = 2-1 with 3 + 7 rounds).
	local c = Config.new()
	local offering: { number } = {}
	for round = 1, 60 do
		if Config.ContractIndex(c, round) > 0 then
			table.insert(offering, round)
		end
	end
	Check.equal(#offering, 3, "three contract rounds per match")
	Check.equal(offering[1], 4, "the first is 2-1")
	Check.equal(offering[2], 12, "the second is 3-2")
	Check.equal(offering[3], 19, "the third is 4-2")

	-- Every value grows Coal < Ruby < Diamond; ids are unique and every contract has an economy or combat effect.
	for _, d in Contracts.LIST do
		Check.truthy(d.values[1] < d.values[2] and d.values[2] < d.values[3], `{d.id} scales with its tier`)
		Check.truthy(d.gold or d.goldPerRound or d.xpPerRound or d.mods ~= nil, `{d.id} does something`)
	end
	Check.equal(Contracts.Describe(def("signing_bonus"), 2), "Gain 14 gold now.", "text with the tier's value")

	-- The offer: same tier for the whole lobby, 3 different contracts each, a longer Planning.
	local m = newMatch(42)
	toPlanning(m, 3)
	Check.equal(m:PhaseTicks(), c.planningTicks, "a normal round has the normal Planning")
	Check.equal(#(m:Player(1) :: PlayerState.PlayerState).contracts.offer, 0, "no offer before 2-1")
	toPlanning(m, 4)
	local tier = m:ContractTier()
	Check.truthy(tier >= 1 and tier <= 3, "2-1 has a tier")
	Check.equal(m:PhaseTicks(), c.planningTicks + c.contractPlanningBonusTicks, "the contract round plans longer")
	for _, p in m:Players() do
		local o = p.contracts
		Check.equal(#o.offer, 3, `seat {p.seat}: 3 contracts on offer`)
		Check.equal(o.offerTier, tier, `seat {p.seat}: the lobby's tier`)
		Check.truthy(
			o.offer[1] ~= o.offer[2] and o.offer[2] ~= o.offer[3] and o.offer[1] ~= o.offer[3],
			"all different"
		)
	end

	-- Signing: a signing bonus pays at once; the offer is gone; a second sign is refused.
	local p1 = m:Player(1) :: PlayerState.PlayerState
	offerOnly(p1, "signing_bonus", 3)
	local gold = p1.gold
	Check.equal(m:TrySignContract(1, 1), "Ok", "sign")
	Check.equal(p1.gold, gold + def("signing_bonus").values[3], "Diamond signing bonus paid")
	Check.equal(#p1.contracts.offer, 0, "offer closed")
	Check.equal(m:TrySignContract(1, 1), "NoOffer", "nothing left to sign")
	Check.equal(m:TrySignContract(2, 4), "NoOffer", "index outside the offer")
	Check.equal(m:TrySignContract(99, 1), "InvalidPlayer", "no such seat")

	-- Through the protocol and the private view.
	local p2 = m:Player(2) :: PlayerState.PlayerState
	local view = Views.Private(m, 2) :: Protocol.PrivateView
	Check.equal(#view.contracts.offer, 3, "the view shows the offer")
	Check.equal(view.contracts.offerTier, tier, "...and its tier")
	local cmd = Protocol.Validate({ t = "sign_contract", index = 2 })
	Check.truthy(cmd ~= nil, "sign_contract validates")
	local chosen = p2.contracts.offer[2]
	Check.equal(Protocol.Apply(m, 2, cmd :: Protocol.Command), "Ok", "sign through the protocol")
	Check.equal(p2.contracts.signed[1].id, chosen, "the second one was signed")
	Check.equal(Protocol.Validate({ t = "sign_contract", index = 4 }), nil, "index 4 is refused")

	-- An open offer is signed (the first one) when Planning ends; contracts cannot be signed during Combat.
	local p3 = m:Player(3) :: PlayerState.PlayerState
	local first = p3.contracts.offer[1]
	m:SkipPhase()
	Check.equal(m:Phase(), "Combat", "in Combat")
	Check.equal(#p3.contracts.signed, 1, "the open offer was signed")
	Check.equal(p3.contracts.signed[1].id, first, "...the first contract")
	Check.equal(m:TrySignContract(3, 1), "WrongPhase", "no signing in Combat")

	-- Wages and training pay at the start of every round, after the normal income.
	local w = PlayerState.new({
		seat = 1,
		config = c,
		champions = Data.champions,
		items = Data.items,
		pool = m:Pool(),
		rng = m.rng,
	})
	offerOnly(w, "steady_wage", 2)
	Check.equal(Contracts.Sign(w, 1), "Ok", "sign wage")
	offerOnly(w, "training_course", 1)
	Check.equal(Contracts.Sign(w, 1), "Ok", "sign training")
	local g, xp = w.gold, w.xp
	Contracts.RoundStart(w)
	Check.equal(w.gold, g + 2, "Ruby wage: +2 gold")
	Check.equal(w.xp, xp + 1, "Coal training: +1 XP")

	-- A signed contract is never offered again.
	Contracts.Offer(w, 3)
	for _, id in w.contracts.offer do
		Check.truthy(id ~= "steady_wage" and id ~= "training_course", "signed contracts stay off the table")
	end
	Check.equal(#w.contracts.offer, 3, "still 3 others to choose from")

	-- Combat contracts: every unit of the side gets the stats; the other side gets nothing.
	offerOnly(w, "hazard_gear", 2)
	Contracts.Sign(w, 1)
	offerOnly(w, "health_plan", 3)
	Contracts.Sign(w, 1)
	local mods = Contracts.TeamMods(w) :: { [string]: number }
	Check.equal(mods.armor, 20, "Ruby Hazard Gear: +20 Armor")
	Check.equal(mods.magicResist, 20, "...and +20 Magic Resist")
	Check.equal(mods.health, 280, "Diamond Health Plan: +280 Health")
	local someone = Data.championIds[1]
	local function setup(sides: { A: any, B: any }?): any
		return {
			boardA = { { champion = someone, star = 1, x = 3, y = 0 } },
			boardB = { { champion = someone, star = 1, x = 3, y = 7 } },
			seed = 1,
			champions = Data.champions,
			items = Data.items,
			sides = sides,
		}
	end
	local plain = CombatSimulator.Prepare(setup(nil)).sim.units
	local signed = CombatSimulator.Prepare(
		setup({ A = { level = 1, seliniGold = 0, modules = {}, teamMods = mods }, B = nil })
	).sim.units
	Check.equal(signed[1].maxHp, plain[1].maxHp + 280, "side A unit: +280 max Health")
	Check.equal(signed[1].armor, plain[1].armor + 20, "side A unit: +20 Armor")
	Check.equal(signed[2].maxHp, plain[2].maxHp, "side B unit unchanged")

	-- Tiers come from the match seed: the same seed gives the same tiers, and tiers do change between games.
	local seen: { [string]: boolean } = {}
	for seed = 1, 30 do
		local a = MatchManager.new({ config = c, data = Data, seed = seed })
		local b = MatchManager.new({ config = c, data = Data, seed = seed })
		Check.equal(table.concat(a.contractTiers, ","), table.concat(b.contractTiers, ","), "deterministic tiers")
		seen[table.concat(a.contractTiers, ",")] = true
	end
	local kinds = 0
	for _ in seen do
		kinds += 1
	end
	Check.truthy(kinds > 1, "tiers change from game to game")

	-- The server resends the state after a signature (signing fires no match event of its own).
	local session = Session.new({ seed = 77, data = Data, humans = { [1] = "Me" } })
	session:Start()
	toPlanning(session:Match(), 4)
	session:Drain({ 1 })
	session:Handle(1, { t = "sign_contract", index = 1 })
	local resent = false
	for _, out in session:Drain({ 1 }) do
		local msg = out.message
		if msg.t == "state" and msg.you then
			resent = #msg.you.contracts.signed == 1 and #msg.you.contracts.offer == 0
		end
	end
	Check.truthy(resent, "a state with the signed contract goes out")

	-- Whole bot matches: nobody ever holds more than 3 contracts, everyone alive at 4-2 holds 3.
	for seed = 1, 2 do
		local whole = MatchManager.new({ config = c, data = Data, seed = 900 + seed })
		local bots = {}
		for seat = 1, 8 do
			bots[seat] = Bot.new(seat, seed * 10 + seat)
		end
		whole:Start()
		local guard = 0
		local fullAt42 = true
		while not whole:IsFinished() and guard < 400 do
			guard += 1
			for _, bot in bots do
				bot:Tick(whole)
			end
			if whole:Round() == 20 and whole:Phase() == "Planning" then
				for _, p in whole:Players() do
					fullAt42 = fullAt42 and (not p:IsAlive() or #p.contracts.signed == 3)
				end
			end
			whole:SkipPhase()
		end
		local most = 0
		for _, p in whole:Players() do
			most = math.max(most, #p.contracts.signed)
		end
		Check.truthy(most <= 3, `bot match {seed}: at most 3 contracts`)
		Check.truthy(fullAt42, `bot match {seed}: 3 contracts each after 4-2`)
	end
end
