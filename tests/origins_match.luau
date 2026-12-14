--!strict
-- R7 origins between fights (Match/Origins): Selini paths, Najmi dust and prototypes, Hexagon modules, Nature plants,
-- Vyolith and the Phaisa Queen, emblems, the Item Remover and Crown of the Seed. Production data.
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")
local Origins = require("../src/Shared/Match/Origins")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Protocol = require("../src/Shared/Protocol")
local Roster = require("../src/Shared/Match/Roster")
local Types = require("../src/Shared/Engine/Types")
local Views = require("../src/Shared/Protocol/Views")

local ID: { [string]: number } = {}
for id, def in Data.champions do
	ID[def.name] = id
end
for id, def in Data.specials do
	ID[def.name] = id
end
local ITEM: { [string]: number } = {}
for _, id in Data.itemIds do
	ITEM[Data.items[id].name] = id
end

local function newMatch(seed: number): MatchManager.MatchManager
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = seed })
	m:Start()
	return m
end

local function clean(m: MatchManager.MatchManager, label: string)
	local problems = m:VerifyPoolIntegrity()
	for _, e in m:VerifyRosters() do
		table.insert(problems, e)
	end
	Check.equal(#problems, 0, `{label} ({problems[1] or "clean"})`)
end

-- Gives seat `seat` a fresh board: the named champions (1-star, taken from the pool) on board cells in order.
local function field(m: MatchManager.MatchManager, seat: number, names: { string }): PlayerState.PlayerState
	local p = m:Player(seat) :: PlayerState.PlayerState
	for _, u in table.clone(p.roster:Units()) do
		if Data.champions[u.champion] then
			m:Pool():Return(u.champion, 1)
		end
		p.roster:Remove(u.id)
	end
	p.level = math.max(p.level, #names)
	p.roster:SetBoardCapacity(p.level)
	for i, name in names do
		assert(m:Pool():Take(ID[name], 1), name)
		local added = (p.roster:Add(ID[name], 1) :: Roster.AddResult).unit
		Check.equal(p.roster:Move(added.id, "Board", (i - 1) % 7, (i - 1) // 7), "Ok", `{name} fielded`)
	end
	Origins.Upkeep(p, Data)
	return p
end

local function find(p: PlayerState.PlayerState, name: string): Roster.Unit?
	for _, u in p.roster:Units() do
		if u.champion == ID[name] then
			return u
		end
	end
	return nil
end

local function fakeLog(units: { Types.UnitInfo }, events: { Types.Event }): Types.CombatLog
	return {
		seed = 1,
		units = units,
		events = events,
		winner = "A",
		reason = "Wipe",
		endTick = 10,
		survivors = { A = 1, B = 0 },
		traits = { A = {}, B = {} },
		checksum = 0,
	}
end

return function()
	-- Selini paths come from the match seed (the same seed, the same paths), and each is one of the two.
	local a, b = newMatch(41), newMatch(41)
	local paths: { [string]: boolean } = {}
	for seat = 1, 8 do
		local path = (a:Player(seat) :: PlayerState.PlayerState).origins.seliniPath
		Check.equal(
			path,
			(b:Player(seat) :: PlayerState.PlayerState).origins.seliniPath,
			`seat {seat}: same seed, same path`
		)
		paths[path] = true
	end
	Check.equal(paths.Enlightenment == true or paths.Prosperity == true, true, "paths are Enlightenment / Prosperity")

	-- Enlightenment: XP after a player combat with Selini active; Prosperity: gold for takedowns.
	local m = newMatch(7)
	local p = field(m, 1, { "Nyx", "Lunis" })
	p.origins.seliniPath = "Enlightenment"
	local xp, level = p.xp, p.level
	Origins.AfterFight(p, Data, fakeLog({}, {}), "A", true, false)
	Check.equal(p.xp + p.level * 100 > xp + level * 100, true, "Enlightenment: XP after a player combat")
	p.origins.seliniPath = "Prosperity"
	local nyx = find(p, "Nyx") :: Roster.Unit
	local units: { Types.UnitInfo } = {
		{
			id = 1,
			side = "A",
			champion = ID.Nyx,
			name = "Nyx",
			star = 1,
			x = 0,
			y = 0,
			hp = 1,
			maxHp = 1,
			mana = 0,
			manaMax = 0,
			range = 1,
			unit = nyx.id,
		},
	}
	local deaths: { Types.Event } = {}
	for i = 1, 4 do
		table.insert(deaths, { t = "Death", tick = i, unit = 10 + i, killer = 1 })
	end
	local gold = p.gold
	Origins.AfterFight(p, Data, fakeLog(units, deaths), "A", true, false)
	Check.equal(p.gold, gold + 1, "Prosperity (2): 4 Selini takedowns pay 1 gold")
	Check.equal(p.origins.seliniGold, 1, "...counted for the path's AD / AP")
	Check.equal(Origins.Context(p).seliniGold, 1, "...and sent to the fight")

	-- Najmi: dust after a lost player combat; 100 dust makes an offer; pick or save.
	m = newMatch(8)
	p = field(m, 1, { "Mira", "Orion" })
	p.streak = -1
	Origins.AfterFight(p, Data, fakeLog({}, {}), "A", true, true)
	Check.equal(p.origins.starDust, 25, "Najmi (2): a loss in a 1-loss streak gives 20 + 5 dust")
	p.origins.starDust = 100
	Origins.Upkeep(p, Data)
	Check.equal(#p.origins.prototypeOffer, 3, "100 dust: an offer of 3 prototypes")
	Check.equal(Data.items[p.origins.prototypeOffer[1]].tier, 1, "...tier I")
	Check.equal(Origins.SaveDust(p), "Ok", "save it")
	p.origins.starDust = 100
	Origins.Upkeep(p, Data)
	Check.equal(Data.items[p.origins.prototypeOffer[1]].tier, 2, "...the next offer is tier II")
	local offered = p.origins.prototypeOffer[2]
	Check.equal(Origins.PickPrototype(p, 2), "Ok", "pick one")
	Check.equal(p.bag[#p.bag], offered, "...it goes to the bag")
	Check.equal(p.origins.dustSaves, 0, "...and the saves are spent")
	Check.equal(Origins.PickPrototype(p, 1), "NoOffer", "no offer, nothing to pick")

	-- Hexagon: a module offer at the first breakpoint; picked modules go into the fight context.
	m = newMatch(9)
	p = field(m, 1, { "Bit", "Cyla" })
	Check.equal(#p.origins.moduleOffer, 3, "Hexagon (2): an offer of 3 modules")
	local chosen = p.origins.moduleOffer[1]
	Check.equal(m:TryPickModule(1, 1), "Ok", "pick a module")
	Check.equal(Origins.Context(p).modules[1], chosen, "...it rides into the fight")
	Check.equal(#p.origins.moduleOffer, 0, "...no new offer until the next breakpoint")

	-- Nature: plants grow on free cells (front row for the tank), take no slot, are never sold, move like units.
	m = newMatch(10)
	p = field(m, 1, { "Moss", "Thorn" })
	local stump = find(p, "Stonebark")
	Check.truthy(stump, "Nature (2): a Stonebark grew")
	if stump then
		Check.equal(stump.location == "Board" and stump.y == 3, true, "...in the front row")
		Check.equal(p.roster:BoardCount(), 2, "...taking no board slot")
		Check.equal(m:TrySell(1, stump.id), "PlantLocked", "...it cannot be sold")
		Check.equal(m:TryMove(1, stump.id, "Board", 6, 0), "Ok", "...it moves anywhere on the board like a unit")
		Check.equal(m:TryMove(1, stump.id, "Bench", 8, 0), "Ok", "...and onto the bench")
		Check.equal(#p.roster:Units(), 3, "...a benched plant is not grown again")
		Check.equal(m:TryMove(1, stump.id, "Board", 5, 2), "Ok", "...and back onto the board")
		Check.equal(p.roster:BoardCount(), 2, "...still taking no board slot")
	end
	local thorn = find(p, "Thorn") :: Roster.Unit
	Check.equal(m:TryMove(1, thorn.id, "Bench", 0, 0), "Ok", "bench a Nature unit")
	Check.equal(find(p, "Stonebark"), nil, "...below Nature (2) the plant is gone")
	clean(m, "plants keep the pool and rosters consistent")

	-- Phaisa (4): Vyolith joins after 2 player combats and leaves without (4).
	m = newMatch(11)
	p = field(m, 1, { "Null", "Xul", "Ravik", "Kryx" })
	Origins.AfterFight(p, Data, fakeLog({}, {}), "A", true, false)
	Check.equal(find(p, "Vyolith"), nil, "one combat: no Vyolith yet")
	Origins.AfterFight(p, Data, fakeLog({}, {}), "A", true, false)
	Check.truthy(find(p, "Vyolith"), "two combats: Vyolith joins")
	local kryx = find(p, "Kryx") :: Roster.Unit
	m:TryMove(1, kryx.id, "Bench", 1, 0)
	Check.equal(find(p, "Vyolith"), nil, "...and leaves when Phaisa (4) is gone")
	clean(m, "Vyolith never touches the pool")

	-- Phaisa (5) at level 9: the Queen in the special slot, 7 gold, 2 board slots.
	m = newMatch(12)
	p = field(m, 1, { "Null", "Xul", "Ravik", "Kryx", "Nihila" })
	p.level = 9
	p.roster:SetBoardCapacity(9)
	Origins.Upkeep(p, Data)
	Check.equal(p.origins.specialOffer, ID["Phaisa Queen"], "Phaisa (5), level 9: the Queen is offered")
	p.gold = 7
	Check.equal(m:TryBuySpecial(1), "Ok", "buy her")
	Check.equal(p.gold, 0, "...for 7 gold")
	local queen = find(p, "Phaisa Queen") :: Roster.Unit
	Check.equal(queen.slots, 2, "...she takes 2 board slots")
	Check.equal(m:TryMove(1, queen.id, "Board", 0, 3), "Ok", "...and fits with 9 slots")
	Check.equal(p.roster:BoardCount(), 7, "5 units + the Queen's 2 slots")
	Check.equal(p.origins.specialOffer, 0, "no second Queen")
	clean(m, "the Queen never touches the pool")

	-- Emblems: a trait the unit lacks; never one it has. The Item Remover; Crown of the Seed.
	m = newMatch(13)
	p = field(m, 1, { "Syra" })
	local syra = find(p, "Syra") :: Roster.Unit
	p.bag = { ITEM["Helios Emblem"], ITEM["Selini Emblem"], ITEM["Item Remover"], ITEM["Crown of the Seed"] }
	Check.equal(m:TryEquip(1, syra.id, ITEM["Helios Emblem"]), "AlreadyHasTrait", "Syra is Helios already")
	Check.equal(m:TryEquip(1, syra.id, ITEM["Selini Emblem"]), "Ok", "a Selini Emblem fits")
	Check.equal(table.find(p:UnitTraits(syra), "Selini") ~= nil, true, "...and Syra is Selini now")
	Check.equal(m:TryEquip(1, syra.id, ITEM["Item Remover"]), "Ok", "the Item Remover...")
	Check.equal(#syra.items, 0, "...takes every item off")
	Check.equal(table.find(p.bag, ITEM["Selini Emblem"]) ~= nil, true, "...back into the bag")
	Check.equal(table.find(p.bag, ITEM["Item Remover"]), nil, "...and is used up")
	local capacity = p.roster:BoardCapacity()
	Check.equal(m:TryEquip(1, syra.id, ITEM["Crown of the Seed"]), "Ok", "Crown of the Seed on a fielded unit")
	Check.equal(p.roster:BoardCapacity(), capacity + 1, "...one more board slot")
	p.bag = { ITEM["Omnilium Seed"], ITEM["Phaisa's Bow"], ITEM["Omnilium Orb"] }
	Check.equal(m:TryCombineItems(1, ITEM["Omnilium Seed"], ITEM["Phaisa's Bow"]), "Ok", "Seed + Bow...")
	Check.equal(table.find(p.bag, ITEM["Phaisa Emblem"]) ~= nil, true, "...make a Phaisa Emblem")

	-- Views and the wire: the owner sees its origin state; the new commands validate.
	local view = Views.Private(m, 1) :: Protocol.PrivateView
	Check.equal(view.origins.seliniPath, p.origins.seliniPath, "the private view carries the origin state")
	Check.equal(Protocol.WireProblem(view), nil, "...and survives a remote")
	for _, raw in
		{
			{ t = "pick_module", index = 2 },
			{ t = "pick_prototype", index = 3 },
			{ t = "save_dust" },
			{ t = "buy_special" },
		}
	do
		local c = Protocol.Validate(raw)
		Check.truthy(c, `{raw.t} validates`)
	end
	Check.equal(Protocol.Validate({ t = "pick_module", index = 4 }), nil, "an offer index past 3 is refused")

	-- Item Removers: 1, 1, 1 in the first three creep rounds, 2 in the fourth, then 1; random drops never pay items, so
	-- every player ends a creep round with the same number of items.
	local cfg = Config.new({ firstStagePveRounds = 3, pveRoundInLaterStages = 1 })
	local schedule: { number } = {}
	for round = 1, 30 do
		local n = Config.RemoversFor(cfg, round)
		if n > 0 then
			table.insert(schedule, n)
		end
	end
	Check.equal(table.concat(schedule, ","), "1,1,1,2,1,1,1", "removers per creep round")
	Check.equal(Config.RemoversFor(cfg, 5), 0, "none in a player round")
	m = MatchManager.new({ config = Config.new(), data = Data, seed = 77 })
	m:Start()
	for _ = 1, 9 do -- the three creep rounds: Planning -> Combat -> Resolution each
		m:SkipPhase()
	end
	local counts: { [number]: number } = {}
	for seat = 1, 8 do
		local bag = (m:Player(seat) :: PlayerState.PlayerState).bag
		local removers, items = 0, 0
		for _, id in bag do
			if id == ITEM["Item Remover"] then
				removers += 1
			else
				items += 1
			end
		end
		Check.equal(removers, 3, `seat {seat}: 3 Item Removers after 3 creep rounds`)
		counts[items] = (counts[items] or 0) + 1
	end
	local kinds = 0
	for _ in counts do
		kinds += 1
	end
	Check.equal(kinds, 1, "every player got the same number of items")
	local bad = table.clone(Data.defaultDrops)
	table.insert(bad, { type = "Item", weight = 1, count = 1, items = { 1 } })
	local Validate = require("../src/Shared/Data/Validate")
	Check.equal(
		#Validate.Pve(Data.encounters, bad, Data.monsters, Data.items) > 0,
		true,
		"a random drop that pays items is refused"
	)

	-- Whole matches with every origin in play: pools and rosters stay consistent.
	for seed = 1, 3 do
		local whole = MatchManager.new({ config = Config.new(), data = Data, seed = 500 + seed })
		local Bot = require("../src/Shared/Match/Bot")
		local bots = {}
		for seat = 1, 8 do
			bots[seat] = Bot.new(seat, seed * 10 + seat)
		end
		whole:Start()
		local guard = 0
		while not whole:IsFinished() and guard < 400 do
			guard += 1
			for _, bot in bots do
				bot:Tick(whole)
			end
			whole:SkipPhase()
		end
		Check.equal(whole:IsFinished(), true, `bot match {seed} finishes`)
		clean(whole, `bot match {seed}`)
	end
end
