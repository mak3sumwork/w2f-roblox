--!strict
-- One match (C++ `MatchManager`): the shared pool, every player, and the phase loop
--   Planning -> Combat -> Resolution -> (next round | MatchOver)
-- advanced only by Tick() (30 per second). Player actions go through the Try* methods, which check the phase and the
-- input and return a Roster.Result; a refused action changes nothing. Knows nothing about Roblox: it reports through
-- listener tables (any subset of the On* functions, called as listener.OnX(...)).
--
-- Fights are simulated when Combat begins and applied when Resolution begins. While units fight (Combat, Resolution)
-- the board is locked: the shop, XP and bench-only actions still work; a champion bought then goes to the bench.

local CombatSimulator = require("../Engine/CombatSimulator")
local Config = require("./Config")
local Contracts = require("./Contracts")
local Origins = require("./Origins")
local PlayerState = require("./PlayerState")
local Pve = require("./Pve")
local Rng = require("../Engine/Rng")
local Roster = require("./Roster")
local SharedPool = require("./SharedPool")
local Types = require("../Engine/Types")

export type Phase = "NotStarted" | "Planning" | "Combat" | "Resolution" | "MatchOver"
export type Result = Roster.Result | "InvalidPlayer"

-- Who fights whom this round. `away` = 0 for PvE; a ghost is a copy of `away`'s board (away is not hurt and gets no result).
export type Matchup = { home: number, away: number, ghost: boolean, pve: boolean, encounter: number }

export type Outcome = {
	matchup: Matchup,
	log: Types.CombatLog?, -- nil when nothing was fought (a PvE round with no encounter)
	winner: "Home" | "Away" | "Draw",
	winnerSurvivors: number,
	damage: number, -- what the loser took (0 = nobody)
	drop: Pve.Drop?, -- PvE: the random drop for a win
	loot: { Pve.Drop }, -- PvE: the guaranteed drops (win or lose)
}

export type MatchData = {
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef },
	items: { [number]: Types.ItemDef },
	monsters: { [number]: Types.ChampionDef },
	specials: { [number]: Types.ChampionDef }?,
	itemIds: { number }?,
	encounters: { [number]: Types.Encounter },
	encounterIds: { number },
	defaultDrops: { Types.DropLine },
}

export type Options = { config: Config.MatchConfig, data: MatchData, seed: number }

type Fields = {
	config: Config.MatchConfig,
	data: MatchData,
	library: { [number]: Types.ChampionDef }, -- champions + monsters + specials, for the simulator
	seed: number,
	rng: Rng.Rng, -- pairings
	pool: SharedPool.SharedPool,
	players: { PlayerState.PlayerState },
	listeners: { { [string]: any } },
	phase: Phase,
	round: number,
	ticksInPhase: number,
	combatTicks: number,
	matchups: { Matchup },
	outcomes: { Outcome },
	winner: number,
	contractTiers: { number }, -- the tier of each contract round (Config.contractRounds), the same for every player
}

local MatchManager = {}
MatchManager.__index = MatchManager

export type MatchManager = typeof(setmetatable({} :: Fields, MatchManager))

function MatchManager.new(o: Options): MatchManager
	local library: { [number]: Types.ChampionDef } = table.clone(o.data.champions)
	for id, def in o.data.monsters do
		assert(library[id] == nil, `MatchManager: monster id {id} is also a champion`)
		library[id] = def
	end
	local specials: { [number]: Types.ChampionDef } = o.data.specials or {}
	for id, def in specials do
		assert(library[id] == nil, `MatchManager: special id {id} is also a champion`)
		library[id] = def
	end
	local root = Rng.new(o.seed)
	local self: Fields = {
		config = o.config,
		data = o.data,
		library = library,
		seed = o.seed,
		rng = root:Stream("pairings"),
		pool = SharedPool.new(o.data.champions, o.config.poolCopies),
		players = {},
		listeners = {},
		phase = "NotStarted",
		round = 0,
		ticksInPhase = 0,
		combatTicks = o.config.combatMaxTicks,
		matchups = {},
		outcomes = {},
		winner = 0,
		contractTiers = Contracts.RollTiers(root:Stream("contract_tiers"), #o.config.contractRounds),
	}
	local match = setmetatable(self, MatchManager)
	local function fire(name: string, ...: any)
		match:Fire(name, ...)
	end
	local paths = root:Stream("selini")
	for seat = 1, o.config.playerCount do
		table.insert(
			self.players,
			PlayerState.new({
				seat = seat,
				config = o.config,
				champions = o.data.champions,
				items = o.data.items,
				pool = self.pool,
				rng = root:Stream(`shop{seat}`),
				originRng = root:Stream(`origins{seat}`),
				contractRng = root:Stream(`contracts{seat}`),
				seliniPath = Origins.PATHS[paths:Below(#Origins.PATHS) + 1],
				fire = fire,
			})
		)
	end
	return match
end

-- ---- Listeners ----

function MatchManager.AddListener(self: MatchManager, listener: { [string]: any })
	table.insert(self.listeners, listener)
end

function MatchManager.RemoveListener(self: MatchManager, listener: { [string]: any })
	local i = table.find(self.listeners, listener)
	if i then
		table.remove(self.listeners, i)
	end
end

-- Calls `name` on every listener that has it.
function MatchManager.Fire(self: MatchManager, name: string, ...: any)
	for _, l in self.listeners do
		local f = l[name]
		if f then
			f(...)
		end
	end
end

-- ---- Queries ----

function MatchManager.Phase(self: MatchManager): Phase
	return self.phase
end

function MatchManager.Round(self: MatchManager): number
	return self.round
end

function MatchManager.Player(self: MatchManager, seat: number): PlayerState.PlayerState?
	return self.players[seat]
end

function MatchManager.Players(self: MatchManager): { PlayerState.PlayerState }
	return self.players
end

function MatchManager.Pool(self: MatchManager): SharedPool.SharedPool
	return self.pool
end

function MatchManager.Matchups(self: MatchManager): { Matchup }
	return self.matchups
end

-- This round's fights, logs included (from the start of Combat until the next Combat).
function MatchManager.Outcomes(self: MatchManager): { Outcome }
	return self.outcomes
end

function MatchManager.Winner(self: MatchManager): number
	return self.winner
end

function MatchManager.IsFinished(self: MatchManager): boolean
	return self.phase == "MatchOver"
end

-- How long the current phase lasts. Combat lasts as long as the round's longest fight + the linger (known when it begins).
function MatchManager.PhaseTicks(self: MatchManager): number
	local c = self.config
	if self.phase == "Planning" then
		local contract = Config.ContractIndex(c, self.round) > 0
		return c.planningTicks + if contract then c.contractPlanningBonusTicks else 0
	elseif self.phase == "Combat" then
		return self.combatTicks
	elseif self.phase == "Resolution" then
		return c.resolutionTicks
	end
	return 0
end

function MatchManager.TicksRemaining(self: MatchManager): number
	return math.max(0, self:PhaseTicks() - self.ticksInPhase)
end

function MatchManager.AliveSeats(self: MatchManager): { number }
	local out: { number } = {}
	for seat, p in self.players do
		if p:IsAlive() then
			table.insert(out, seat)
		end
	end
	return out
end

-- ---- Phase loop ----

local enterPhase: (self: MatchManager, phase: Phase) -> ()

-- Before round 1 every player, in seat order, is dealt one random unit of each opening cost from the pool, free.
local function dealOpeningUnits(self: MatchManager)
	local rng = Rng.new(self.seed):Stream("opening")
	for _, p in self.players do
		for _, cost in self.config.openingUnitCosts do
			local id = self.pool:Draw(cost, rng)
			if id ~= nil and p:AcquireUnit(id, 0, false) ~= "Ok" then
				assert(self.pool:Return(id, 1), "MatchManager: opening copy could not go back")
			end
		end
	end
end

local function beginRound(self: MatchManager)
	for _, p in self.players do
		p:GrantRoundIncome(self.round)
		Contracts.RoundStart(p)
	end
	enterPhase(self, "Planning")
end

function MatchManager.Start(self: MatchManager)
	if self.phase ~= "NotStarted" then
		return
	end
	self.round = 1
	dealOpeningUnits(self)
	beginRound(self)
end

local function advancePhase(self: MatchManager)
	if self.phase == "Planning" then
		enterPhase(self, "Combat")
	elseif self.phase == "Combat" then
		enterPhase(self, "Resolution")
	elseif self.phase == "Resolution" then
		if #self:AliveSeats() <= 1 then
			enterPhase(self, "MatchOver")
		else
			self.round += 1
			beginRound(self)
		end
	end
end

function MatchManager.Tick(self: MatchManager)
	if self.phase == "NotStarted" or self.phase == "MatchOver" then
		return
	end
	self.ticksInPhase += 1
	if self.ticksInPhase >= self:PhaseTicks() then
		advancePhase(self)
	end
end

-- Ends the current phase now (tests, tools and the balance simulator; the server never calls it).
function MatchManager.SkipPhase(self: MatchManager)
	if self.phase ~= "NotStarted" and self.phase ~= "MatchOver" then
		advancePhase(self)
	end
end

-- ---- Combat ----

-- Pairings: PvE rounds put every living player against the round's encounter. PvP rounds shuffle the living players
-- into pairs; with an odd count the last one fights a ghost of a random other living player.
local function buildMatchups(self: MatchManager)
	self.matchups = {}
	local seats = self:AliveSeats()
	if Config.IsPveRound(self.config, self.round) then
		local stage, inStage = Config.StageOf(self.config, self.round)
		local roll = Rng.new(self.seed):Stream(`pve{self.round}`):NextU32()
		local e = Pve.Select(self.data.encounters, self.data.encounterIds, stage, inStage, roll)
		for _, seat in seats do
			table.insert(
				self.matchups,
				{ home = seat, away = 0, ghost = false, pve = true, encounter = if e then e.id else 0 }
			)
		end
		return
	end
	for i = #seats, 2, -1 do
		local j = self.rng:Below(i) + 1
		seats[i], seats[j] = seats[j], seats[i]
	end
	for i = 1, #seats - 1, 2 do
		table.insert(self.matchups, { home = seats[i], away = seats[i + 1], ghost = false, pve = false, encounter = 0 })
	end
	if #seats % 2 == 1 then
		local lonely = seats[#seats]
		local ghostOf = seats[self.rng:Below(#seats - 1) + 1]
		table.insert(self.matchups, { home = lonely, away = ghostOf, ghost = true, pve = false, encounter = 0 })
	end
end

-- A player's board as fight placements: home rows 0..3 as they are, away mirrored to rows 4..7 (both see their front row y = 3).
local function boardOf(self: MatchManager, seat: number, away: boolean): { Types.Placement }
	local out: { Types.Placement } = {}
	for _, u in self.players[seat].roster:Units() do
		if u.location == "Board" then
			table.insert(out, {
				champion = u.champion,
				star = u.star,
				x = if away then self.config.boardColumns - 1 - u.x else u.x,
				y = if away then 2 * self.config.boardRows - 1 - u.y else u.y,
				unit = u.id,
				items = table.clone(u.items),
				bonusHealth = if u.bonusHealth > 0 then u.bonusHealth else nil,
			})
		end
	end
	return out
end

local function monsterBoard(self: MatchManager, encounter: Types.Encounter): { Types.Placement }
	local out: { Types.Placement } = {}
	for _, m in encounter.units do
		table.insert(out, {
			champion = m.monster,
			star = m.star,
			x = self.config.boardColumns - 1 - m.x,
			y = 2 * self.config.boardRows - 1 - m.y,
		})
	end
	return out
end

local function runCombat(self: MatchManager)
	self.outcomes = {}
	local lastEnd = 0
	for index, m in self.matchups do
		local outcome: Outcome =
			{ matchup = m, log = nil, winner = "Draw", winnerSurvivors = 0, damage = 0, drop = nil, loot = {} }
		local away: { Types.Placement }? = nil
		if m.pve then
			local e = self.data.encounters[m.encounter]
			if e then
				away = monsterBoard(self, e)
			end
		else
			away = boardOf(self, m.away, true)
		end
		if away then
			local log = CombatSimulator.Simulate({
				boardA = boardOf(self, m.home, false),
				boardB = away,
				seed = Rng.new(self.seed):Stream(`fight{self.round}:{index}`):NextU32(),
				champions = self.library,
				traits = self.data.traits,
				items = self.data.items,
				sides = {
					A = Origins.Context(self.players[m.home]),
					B = if m.pve then nil else Origins.Context(self.players[m.away]),
				},
			})
			outcome.log = log
			outcome.winner = if log.winner == "A" then "Home" elseif log.winner == "B" then "Away" else "Draw"
			outcome.winnerSurvivors = if log.winner == "A"
				then log.survivors.A
				elseif log.winner == "B" then log.survivors.B
				else 0
			lastEnd = math.max(lastEnd, log.endTick)
		end
		table.insert(self.outcomes, outcome)
	end
	local c = self.config
	self.combatTicks = math.min(c.combatMaxTicks, math.max(c.combatMinTicks, lastEnd + c.combatLingerTicks))
	for _, outcome in self.outcomes do
		self:Fire("OnCombatSimulated", self.round, outcome)
	end
end

local function hurt(self: MatchManager, seat: number, outcome: Outcome)
	local p = self.players[seat]
	local damage = Config.PlayerDamage(self.config, self.round, outcome.winnerSurvivors)
	p:ApplyDamage(damage)
	outcome.damage = damage
	self:Fire("OnPlayerDamaged", seat, damage, p.health)
end

-- A fight's Grow events (permanent gains) go to the roster units that earned them: home is side A, away side B. A ghost's
-- units are a copy and earn nothing, nor do monsters.
local function applyGrowth(self: MatchManager, outcome: Outcome)
	local log = outcome.log
	if log == nil then
		return
	end
	local m = outcome.matchup
	for _, e in log.events do
		if e.t == "Grow" and e.stat == "Health" then
			local info = log.units[e.unit]
			local seat = if info == nil or info.unit == nil
				then nil
				elseif info.side == "A" then m.home
				elseif not m.pve and not m.ghost then m.away
				else nil
			if seat and info and info.unit then
				self.players[seat].roster:Grow(info.unit, e.amount)
			end
		end
	end
end

-- The Item Remover's id (the consumable in the item data), or nil.
local function removerId(self: MatchManager): number?
	local ids: { number } = self.data.itemIds or {}
	for _, id in ids do
		if self.data.items[id].kind == "Consumable" then
			return id
		end
	end
	return nil
end

local function applyOutcomes(self: MatchManager)
	local dropRng = Rng.new(self.seed):Stream(`drops{self.round}`)
	for _, outcome in self.outcomes do
		applyGrowth(self, outcome)
		local m = outcome.matchup
		local home = self.players[m.home]
		if m.pve then
			-- Item Removers on a fixed schedule, the same for every player, win or lose.
			local remover = removerId(self)
			for _ = 1, if remover then Config.RemoversFor(self.config, self.round) else 0 do
				home:AddItemToBag(remover :: number)
				self:Fire("OnPveDrop", m.home, { type = "Item", item = remover })
			end
			local e = self.data.encounters[m.encounter]
			if e then
				outcome.loot = Pve.GrantGuaranteed(home, self.pool, self.data.champions, e, dropRng)
				for _, drop in outcome.loot do
					self:Fire("OnPveDrop", m.home, drop)
				end
				if outcome.winner == "Home" then
					outcome.drop =
						Pve.GrantDrop(home, self.pool, self.data.champions, e.drops or self.data.defaultDrops, dropRng)
					if outcome.drop then
						self:Fire("OnPveDrop", m.home, outcome.drop)
					end
				elseif outcome.winner == "Away" and Config.PveLossHurts(self.config, self.round) then
					hurt(self, m.home, outcome)
				end
			end
		else
			local away = self.players[m.away]
			if outcome.winner == "Home" then
				home:RecordResult("Win")
				if not m.ghost then
					away:RecordResult("Loss")
					hurt(self, m.away, outcome)
				end
			elseif outcome.winner == "Away" then
				home:RecordResult("Loss")
				hurt(self, m.home, outcome)
				if not m.ghost then
					away:RecordResult("Win")
				end
			end
			local log = outcome.log
			if log then
				Origins.AfterFight(home, self.data, log, "A", true, outcome.winner == "Away")
				if not m.ghost then
					Origins.AfterFight(away, self.data, log, "B", true, outcome.winner == "Home")
				end
			end
		end
	end

	-- Everyone at 0 Health or below is out. Several at once: the lowest Health places worst; equal Health, the higher seat.
	local dying: { number } = {}
	for _, seat in self:AliveSeats() do
		if self.players[seat].health <= 0 then
			table.insert(dying, seat)
		end
	end
	table.sort(dying, function(a, b)
		local ha, hb = self.players[a].health, self.players[b].health
		if ha ~= hb then
			return ha < hb
		end
		return a > b
	end)
	local placement = #self:AliveSeats()
	for _, seat in dying do
		self.players[seat]:Eliminate(placement)
		self:Fire("OnPlayerEliminated", seat, placement)
		placement -= 1
	end
end

local function endMatch(self: MatchManager)
	local alive = self:AliveSeats()
	if #alive == 1 then
		self.winner = alive[1]
		self.players[alive[1]].placement = 1
		return
	end
	for seat, p in self.players do
		if p.placement == 1 then
			self.winner = seat
		end
	end
end

enterPhase = function(self: MatchManager, phase: Phase)
	local previous = self.phase
	self.phase = phase
	self.ticksInPhase = 0
	if phase == "Planning" then
		local contract = Config.ContractIndex(self.config, self.round)
		for seat, p in self.players do
			if contract > 0 and p:IsAlive() then
				Contracts.Offer(p, self.contractTiers[contract])
			end
			if p:IsAlive() and not p.shopLocked then
				p.shop:Refresh(p.level)
				self:Fire("OnShopChanged", seat, p.shop:Slots())
			end
			Origins.Upkeep(p, self.data)
		end
	elseif phase == "Combat" then
		for _, p in self.players do
			Contracts.SignOpenOffer(p)
		end
		buildMatchups(self)
		runCombat(self)
	elseif phase == "Resolution" then
		applyOutcomes(self)
	elseif phase == "MatchOver" then
		endMatch(self)
	end
	self:Fire("OnPhaseChanged", previous, phase, self.round)
	if phase == "MatchOver" then
		self:Fire("OnMatchEnded", self.winner)
	end
end

-- ---- Player actions ----

-- "Planning": only in Planning. "Shop": also while units fight. "Bench": also while units fight, but never a board unit.
type Rule = "Planning" | "Shop" | "Bench"

local function actor(self: MatchManager, seat: any, rule: Rule): (Result, PlayerState.PlayerState?)
	local planning = self.phase == "Planning"
	local fighting = self.phase == "Combat" or self.phase == "Resolution"
	if not planning and not (fighting and rule ~= "Planning") then
		return "WrongPhase", nil
	end
	local p = if type(seat) == "number" then self.players[seat] else nil
	if p == nil then
		return "InvalidPlayer", nil
	elseif not p:IsAlive() then
		return "PlayerEliminated", nil
	end
	return "Ok", p
end

-- True while the board is locked and `unit` stands on it.
local function boardLocked(self: MatchManager, p: PlayerState.PlayerState, unit: number): boolean
	if self.phase == "Planning" then
		return false
	end
	local u = p.roster:Find(unit)
	return u ~= nil and u.location == "Board"
end

-- An action changed the player: plants, board slots and offers follow (only while the board may change).
local function upkeep(self: MatchManager, p: PlayerState.PlayerState, result: Result): Result
	if result == "Ok" and self.phase == "Planning" then
		Origins.Upkeep(p, self.data)
	end
	return result
end

local function isInt(v: any): boolean
	return type(v) == "number" and v == v // 1
end

function MatchManager.TryReroll(self: MatchManager, seat: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	end
	return p:TryReroll()
end

function MatchManager.TryBuy(self: MatchManager, seat: number, slot: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	elseif not isInt(slot) then
		return "InvalidSlot"
	end
	return upkeep(self, p, p:TryBuy(slot, self.phase ~= "Planning"))
end

function MatchManager.TryBuyXp(self: MatchManager, seat: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	end
	return upkeep(self, p, p:TryBuyXp())
end

-- A locked shop keeps its offer through the next round's refresh.
function MatchManager.TrySetShopLock(self: MatchManager, seat: number, locked: boolean): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	end
	p:SetShopLocked(locked == true)
	return "Ok"
end

function MatchManager.TrySell(self: MatchManager, seat: number, unit: number): Result
	local check, p = actor(self, seat, "Bench")
	if p == nil then
		return check :: Result
	elseif not isInt(unit) then
		return "InvalidUnit"
	elseif boardLocked(self, p, unit) then
		return "UnitInCombat"
	end
	return upkeep(self, p, p:TrySell(unit))
end

-- To bench slot (x, 0) or board cell (x, y); swaps with whatever is there. While the board is locked only bench <-> bench.
function MatchManager.TryMove(
	self: MatchManager,
	seat: number,
	unit: number,
	location: any,
	x: number,
	y: number
): Result
	local check, p = actor(self, seat, "Bench")
	if p == nil then
		return check :: Result
	elseif not isInt(unit) then
		return "InvalidUnit"
	elseif (location ~= "Bench" and location ~= "Board") or not isInt(x) or not isInt(y) then
		return "InvalidSlot"
	elseif self.phase ~= "Planning" and (location == "Board" or boardLocked(self, p, unit)) then
		return "UnitInCombat"
	end
	return upkeep(self, p, p:TryMove(unit, location, x, y))
end

-- Items may go onto board units while they fight too: the round's fight is already simulated, so it counts from the next one.
function MatchManager.TryEquip(self: MatchManager, seat: number, unit: number, item: number): Result
	local check, p = actor(self, seat, "Bench")
	if p == nil then
		return check :: Result
	elseif not isInt(unit) then
		return "InvalidUnit"
	elseif not isInt(item) then
		return "InvalidItem"
	end
	return upkeep(self, p, p:TryEquip(unit, item))
end

function MatchManager.TryUnequip(self: MatchManager, seat: number, unit: number, slot: number): Result
	local check, p = actor(self, seat, "Bench")
	if p == nil then
		return check :: Result
	elseif not isInt(unit) then
		return "InvalidUnit"
	elseif not isInt(slot) then
		return "InvalidSlot"
	elseif boardLocked(self, p, unit) then
		return "UnitInCombat"
	end
	return upkeep(self, p, p:TryUnequip(unit, slot))
end

function MatchManager.TryCombineItems(self: MatchManager, seat: number, first: number, second: number): Result
	local check, p = actor(self, seat, "Bench")
	if p == nil then
		return check :: Result
	elseif not isInt(first) or not isInt(second) then
		return "InvalidItem"
	end
	return upkeep(self, p, p:TryCombineBagItems(first, second))
end

-- ---- Origin choices ----

function MatchManager.TryPickModule(self: MatchManager, seat: number, index: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	elseif not isInt(index) then
		return "NoOffer"
	end
	return upkeep(self, p, Origins.PickModule(p, index))
end

function MatchManager.TryPickPrototype(self: MatchManager, seat: number, index: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	elseif not isInt(index) then
		return "NoOffer"
	end
	return upkeep(self, p, Origins.PickPrototype(p, index))
end

function MatchManager.TrySaveDust(self: MatchManager, seat: number): Result
	local check, p = actor(self, seat, "Shop")
	if p == nil then
		return check :: Result
	end
	return upkeep(self, p, Origins.SaveDust(p))
end

function MatchManager.TryBuySpecial(self: MatchManager, seat: number): Result
	local check, p = actor(self, seat, "Planning")
	if p == nil then
		return check :: Result
	end
	return upkeep(self, p, Origins.BuySpecial(p, self.data))
end

-- ---- Contracts ----

-- Signs contract `index` of the player's offer (Planning only).
function MatchManager.TrySignContract(self: MatchManager, seat: number, index: number): Result
	local check, p = actor(self, seat, "Planning")
	if p == nil then
		return check :: Result
	elseif not isInt(index) then
		return "NoOffer"
	end
	return Contracts.Sign(p, index)
end

-- The tier of the contract this round offers (1 Coal, 2 Ruby, 3 Diamond), 0 when it offers none.
function MatchManager.ContractTier(self: MatchManager): number
	local index = Config.ContractIndex(self.config, self.round)
	return if index > 0 then self.contractTiers[index] else 0
end

-- ---- Diagnostics ----

-- Every champion copy is in exactly one place: the pool, a shop slot or a unit (empty list = consistent).
function MatchManager.VerifyPoolIntegrity(self: MatchManager): { string }
	local held: { [number]: number } = {}
	for _, p in self.players do
		p:CountHeld(held)
	end
	return self.pool:VerifyIntegrity(held)
end

-- Every roster's layout is consistent and no board holds more units than its owner's level.
function MatchManager.VerifyRosters(self: MatchManager): { string }
	local errors: { string } = {}
	for seat, p in self.players do
		for _, e in p.roster:CheckInvariants() do
			table.insert(errors, `player {seat}: {e}`)
		end
		if p:IsAlive() and p.roster:BoardCount() > p.level then
			table.insert(errors, `player {seat}: {p.roster:BoardCount()} units on the board at level {p.level}`)
		end
	end
	return errors
end

return MatchManager
