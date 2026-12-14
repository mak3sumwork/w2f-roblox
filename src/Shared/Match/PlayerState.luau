--!strict
-- One player's economy and units (C++ `PlayerState`): gold, XP and level, Health, streak, the shop, the roster and the item bag.
-- Every action returns a Roster.Result; a refused action changes nothing. Events go out through `fire(name, seat, ...)`.

local Config = require("./Config")
local Items = require("../Engine/Items")
local Rng = require("../Engine/Rng")
local Roster = require("./Roster")
local SharedPool = require("./SharedPool")
local Shop = require("./Shop")
local Types = require("../Engine/Types")

export type Fire = (name: string, seat: number, ...any) -> ()

export type Income = { base: number, interest: number, streak: number, passiveXp: number, total: number }

-- The origins' match-level state (Match/Origins): Selini's path and what it made, Najmi's star dust and offer, Hexagon's
-- modules and offer, Phaisa's progress and the special shop offer. `rng` draws the offers (the player's own stream).
export type OriginState = {
	seliniPath: string, -- "Enlightenment" | "Prosperity" (picked at the start from the match seed)
	seliniGold: number, -- gold the Prosperity path made this match
	seliniTakedowns: number, -- Selini takedowns not paid out yet
	starDust: number,
	dustSaves: number, -- offers saved in a row (the next offer is that many tiers higher, at most 3)
	prototypeOffer: { number }, -- item ids on offer (empty = none)
	modules: { string }, -- Hexagon modules installed
	moduleOffer: { string }, -- module ids on offer (empty = none)
	phaisaCombats: number, -- player combats fought with Phaisa (4)
	specialOffer: number, -- a special champion on offer in the special shop slot (0 = none)
	rng: Rng.Rng,
}

-- Contracts (Match/Contracts): the offer on the table and the ones signed, in order. `rng` draws the offers.
export type ContractState = {
	offer: { string }, -- contract ids on offer (empty = none)
	offerTier: number, -- 1 Coal, 2 Ruby, 3 Diamond (0 = no offer)
	signed: { { id: string, tier: number } },
	rng: Rng.Rng,
}

type Fields = {
	seat: number,
	config: Config.MatchConfig,
	champions: { [number]: Types.ChampionDef },
	items: { [number]: Types.ItemDef },
	rules: Items.Rules,
	pool: SharedPool.SharedPool,
	shop: Shop.Shop,
	roster: Roster.Roster,
	fire: Fire,
	health: number,
	gold: number,
	level: number,
	xp: number,
	streak: number, -- > 0 wins in a row, < 0 losses in a row
	bag: { number }, -- item ids
	shopLocked: boolean,
	eliminated: boolean,
	placement: number, -- 0 while alive and unplaced
	origins: OriginState,
	contracts: ContractState,
}

local PlayerState = {}
PlayerState.__index = PlayerState

export type PlayerState = typeof(setmetatable({} :: Fields, PlayerState))

export type Options = {
	seat: number,
	config: Config.MatchConfig,
	champions: { [number]: Types.ChampionDef },
	items: { [number]: Types.ItemDef },
	pool: SharedPool.SharedPool,
	rng: Rng.Rng, -- the shop's own stream
	originRng: Rng.Rng?, -- the origin offers' own stream (Match/Origins)
	contractRng: Rng.Rng?, -- the contract offers' own stream (Match/Contracts)
	seliniPath: string?,
	fire: Fire?,
}

function PlayerState.new(o: Options): PlayerState
	local c = o.config
	local rules = Items.Rules(o.items)
	local self: Fields = {
		seat = o.seat,
		config = c,
		champions = o.champions,
		items = o.items,
		rules = rules,
		pool = o.pool,
		shop = Shop.new(o.pool, c.shopSlots, c.shopOdds, o.rng),
		roster = Roster.new({
			owner = o.seat,
			benchSlots = c.benchSlots,
			columns = c.boardColumns,
			rows = c.boardRows,
			maxItems = c.maxItemsPerUnit,
			rules = rules,
		}),
		fire = o.fire or function() end,
		health = c.startingHealth,
		gold = c.startingGold,
		level = 1,
		xp = 0,
		streak = 0,
		bag = {},
		shopLocked = false,
		eliminated = false,
		placement = 0,
		origins = {
			seliniPath = o.seliniPath or "Enlightenment",
			seliniGold = 0,
			seliniTakedowns = 0,
			starDust = 0,
			dustSaves = 0,
			prototypeOffer = {},
			modules = {},
			moduleOffer = {},
			phaisaCombats = 0,
			specialOffer = 0,
			rng = o.originRng or Rng.new(o.seat):Stream("origins"),
		},
		contracts = {
			offer = {},
			offerTier = 0,
			signed = {},
			rng = o.contractRng or Rng.new(o.seat):Stream("contracts"),
		},
	}
	self.roster:SetBoardCapacity(1)
	return setmetatable(self, PlayerState)
end

function PlayerState.IsAlive(self: PlayerState): boolean
	return not self.eliminated
end

-- ---- Leveling ----

function PlayerState.IsMaxLevel(self: PlayerState): boolean
	return self.level >= self.config.maxLevel
end

-- XP still needed for the next level (0 at max level).
function PlayerState.XpToNext(self: PlayerState): number
	if self:IsMaxLevel() then
		return 0
	end
	return self.config.xpToNextLevel[self.level]
end

function PlayerState.AddXp(self: PlayerState, amount: number)
	if amount <= 0 or self:IsMaxLevel() then
		return
	end
	self.xp += amount
	local before = self.level
	while not self:IsMaxLevel() and self.xp >= self:XpToNext() do
		self.xp -= self:XpToNext()
		self.level += 1
	end
	if self:IsMaxLevel() then
		self.xp = 0
	end
	self.roster:SetBoardCapacity(self.level)
	if self.level ~= before then
		self.fire("OnLevelUp", self.seat, self.level)
	end
end

function PlayerState.TryBuyXp(self: PlayerState): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	elseif self:IsMaxLevel() then
		return "MaxLevel"
	elseif not self:TrySpendGold(self.config.buyXpCost) then
		return "NotEnoughGold"
	end
	self:AddXp(self.config.buyXpAmount)
	return "Ok"
end

-- ---- Gold, Health, streak ----

function PlayerState.AddGold(self: PlayerState, amount: number)
	if amount > 0 then
		self.gold += amount
	end
end

function PlayerState.TrySpendGold(self: PlayerState, amount: number): boolean
	if amount < 0 or self.gold < amount then
		return false
	end
	self.gold -= amount
	return true
end

-- What the start of `round` pays: base + interest (on the gold banked) + streak bonus, and passive XP.
function PlayerState.CalculateIncome(self: PlayerState, round: number): Income
	local c = self.config
	local base = Config.BaseIncome(c, round)
	local interest = math.min((self.gold // c.interestStepGold) * c.interestPerStep, c.interestCap)
	local streakGold = 0
	for _, bonus in c.streakBonuses do
		if math.abs(self.streak) >= bonus.minStreak then
			streakGold = bonus.gold
		end
	end
	local passiveXp = if round >= c.firstPassiveXpRound and not self:IsMaxLevel() then c.passiveXpPerRound else 0
	return {
		base = base,
		interest = interest,
		streak = streakGold,
		passiveXp = passiveXp,
		total = base + interest + streakGold,
	}
end

function PlayerState.GrantRoundIncome(self: PlayerState, round: number): Income?
	if self.eliminated then
		return nil
	end
	local income = self:CalculateIncome(round)
	self:AddGold(income.total)
	self:AddXp(income.passiveXp)
	self.fire("OnIncomeGranted", self.seat, round, income)
	return income
end

function PlayerState.ApplyDamage(self: PlayerState, amount: number)
	if amount > 0 and not self.eliminated then
		self.health -= amount
	end
end

-- Restores Health, never above the starting Health. Returns what was restored.
function PlayerState.Heal(self: PlayerState, amount: number): number
	if amount <= 0 or self.eliminated or self.health >= self.config.startingHealth then
		return 0
	end
	local restored = math.min(amount, self.config.startingHealth - self.health)
	self.health += restored
	return restored
end

-- A win extends a win streak, a loss a loss streak (the other kind restarts at 1); a draw changes nothing.
function PlayerState.RecordResult(self: PlayerState, result: "Win" | "Loss" | "Draw")
	if result == "Win" then
		self.streak = if self.streak > 0 then self.streak + 1 else 1
	elseif result == "Loss" then
		self.streak = if self.streak < 0 then self.streak - 1 else -1
	end
end

-- ---- Units ----

-- 1-cost units sell for the copies they are made of; others lose 1 gold once merged (as TFT).
function PlayerState.SellValue(cost: number, star: number): number
	local copies = SharedPool.CopiesForStar(star)
	return copies * cost - (if star > 1 and cost > 1 then 1 else 0)
end

-- While the board is locked (benchOnly), a new unit must land on the bench and may only merge bench units.
local function benchOnlyFits(self: PlayerState, champion: number): boolean
	local trial = self.roster:Clone()
	local added = trial:Add(champion, 1)
	if added == nil or (added.placed and added.unit.location == "Board") then
		return false
	end
	for _, merge in added.merges do
		if merge.upgraded.location == "Board" then
			return false
		end
		for _, id in merge.consumed do
			local existing = self.roster:Find(id)
			if existing ~= nil and existing.location == "Board" then
				return false
			end
		end
	end
	return true
end

-- Why a unit cannot join: RosterFull, or UnitInCombat when only a merge into a board unit stands in the way.
function PlayerState.AcquireBlocked(self: PlayerState, champion: number, benchOnly: boolean): Roster.Result?
	if self.eliminated then
		return "PlayerEliminated"
	elseif not self.roster:CanAdd(champion, 1) then
		return "RosterFull"
	elseif benchOnly and not benchOnlyFits(self, champion) then
		return if self.roster:BenchCount() < self.config.benchSlots then "UnitInCombat" else "RosterFull"
	end
	return nil
end

-- Adds a 1-star copy the caller already took from the pool (shop, drop, opening). Merged-away items go to the bag.
function PlayerState.AcquireUnit(
	self: PlayerState,
	champion: number,
	goldSpent: number,
	benchOnly: boolean
): Roster.Result
	local blocked = self:AcquireBlocked(champion, benchOnly)
	if blocked then
		return blocked :: Roster.Result
	end
	local added = self.roster:Add(champion, 1) :: Roster.AddResult
	for _, merge in added.merges do
		for _, item in merge.overflowItems do
			table.insert(self.bag, item)
		end
	end
	self.fire("OnUnitBought", self.seat, added.unit, goldSpent)
	for _, merge in added.merges do
		self.fire("OnUnitMerged", self.seat, merge)
	end
	return "Ok"
end

-- ---- Shop ----

function PlayerState.TryReroll(self: PlayerState): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	elseif not self:TrySpendGold(self.config.rerollCost) then
		return "NotEnoughGold"
	end
	self.shop:Refresh(self.level)
	self.fire("OnShopChanged", self.seat, self.shop:Slots())
	return "Ok"
end

-- Buys shop slot `slot` (1-based). Room is checked before gold, so a refused purchase changes nothing.
function PlayerState.TryBuy(self: PlayerState, slot: number, benchOnly: boolean): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local id = self.shop:Slots()[slot]
	if id == nil then
		return "InvalidSlot"
	elseif id == 0 then
		return "EmptySlot"
	end
	local blocked = self:AcquireBlocked(id, benchOnly)
	if blocked then
		return blocked :: Roster.Result
	end
	local price = self.champions[id].cost
	if not self:TrySpendGold(price) then
		return "NotEnoughGold"
	end
	self.shop:Take(slot)
	local result = self:AcquireUnit(id, price, benchOnly)
	assert(result == "Ok", "PlayerState: a checked purchase failed")
	self.fire("OnShopChanged", self.seat, self.shop:Slots())
	return "Ok"
end

function PlayerState.SetShopLocked(self: PlayerState, locked: boolean)
	self.shopLocked = locked
end

-- ---- Roster actions ----

function PlayerState.TrySell(self: PlayerState, unitId: number): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local unit = self.roster:Find(unitId)
	if unit and unit.plant then
		return "PlantLocked"
	end
	local sold = self.roster:Remove(unitId)
	if sold == nil then
		return "InvalidUnit"
	end
	local def = self.champions[sold.champion]
	if def then
		assert(
			self.pool:Return(sold.champion, SharedPool.CopiesForStar(sold.star)),
			"PlayerState: sold more copies than exist"
		)
	end
	for _, item in sold.items do
		table.insert(self.bag, item)
	end
	-- A special unit (no pool copy) sells for nothing.
	local value = if def then PlayerState.SellValue(def.cost, sold.star) else 0
	self.gold += value
	self.fire("OnUnitSold", self.seat, sold, value)
	return "Ok"
end

function PlayerState.TryMove(
	self: PlayerState,
	unitId: number,
	location: Roster.Location,
	x: number,
	y: number
): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local result, moves = self.roster:Move(unitId, location, x, y)
	for _, move in moves do
		self.fire("OnUnitMoved", self.seat, move)
	end
	return result :: Roster.Result
end

local function bagIndex(self: PlayerState, item: number, skip: number?): number?
	for i, held in self.bag do
		if held == item and i ~= skip then
			return i
		end
	end
	return nil
end

function PlayerState.AddItemToBag(self: PlayerState, item: number): boolean
	if self.items[item] == nil then
		return false
	end
	table.insert(self.bag, item)
	return true
end

-- Puts an item from the bag on a unit (combining it with a component the unit holds, see Roster).
function PlayerState.TryEquip(self: PlayerState, unitId: number, item: number): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local index = bagIndex(self, item)
	local def = self.items[item]
	if index == nil or def == nil then
		return "InvalidItem"
	end
	local unit = self.roster:Find(unitId)
	if unit == nil or unit.plant then
		return "InvalidUnit" -- plants hold no items
	end
	if def.kind == "Consumable" then
		-- The Item Remover: every item on the unit goes back to the bag; the remover is used up.
		table.remove(self.bag, index)
		while #unit.items > 0 do
			table.insert(self.bag, table.remove(unit.items, 1) :: number)
		end
		self.fire("OnItemEquipped", self.seat, unitId, item, nil)
		return "Ok"
	end
	-- An emblem never gives a unit a trait it already has (tried on a copy first).
	local trial = self.roster:Clone()
	local tried = trial:Equip(unitId, item)
	if tried == "Ok" then
		local seen: { [string]: boolean } = {}
		local champion = self.champions[unit.champion]
		local own: { string } = if champion then champion.traits else {}
		for _, t in own do
			seen[t] = true
		end
		for _, held in (trial:Find(unitId) :: Roster.Unit).items do
			local trait = self.items[held].trait
			if trait and seen[trait] then
				return "AlreadyHasTrait"
			elseif trait then
				seen[trait] = true
			end
		end
	end
	local result, combo = self.roster:Equip(unitId, item)
	if result ~= "Ok" then
		return result :: Roster.Result
	end
	table.remove(self.bag, index)
	self.fire("OnItemEquipped", self.seat, unitId, item, combo)
	return "Ok"
end

-- Traits a roster unit fights with: its champion's, then its emblems' (no repeats).
function PlayerState.UnitTraits(self: PlayerState, u: Roster.Unit): { string }
	local out: { string } = {}
	local champion = self.champions[u.champion]
	local own: { string } = if champion then champion.traits else {}
	for _, t in own do
		table.insert(out, t)
	end
	for _, held in u.items do
		local trait = self.items[held].trait
		if trait and not table.find(out, trait) then
			table.insert(out, trait)
		end
	end
	return out
end

-- Takes the item in `slot` (1-based) off a unit, back into the bag.
function PlayerState.TryUnequip(self: PlayerState, unitId: number, slot: number): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local result, item = self.roster:Unequip(unitId, slot)
	if result ~= "Ok" then
		return result :: Roster.Result
	end
	table.insert(self.bag, item :: number)
	self.fire("OnItemUnequipped", self.seat, unitId, item)
	return "Ok"
end

-- Combines two components in the bag (two different entries) into a finished item.
function PlayerState.TryCombineBagItems(self: PlayerState, first: number, second: number): Roster.Result
	if self.eliminated then
		return "PlayerEliminated"
	end
	local a = bagIndex(self, first)
	local b = if a then bagIndex(self, second, a) else nil
	if a == nil or b == nil or not self.rules.isComponent(first) or not self.rules.isComponent(second) then
		return "InvalidItem"
	end
	local made = self.rules.recipe(first, second)
	if made == nil then
		return "NoRecipe"
	end
	table.remove(self.bag, math.max(a, b))
	table.remove(self.bag, math.min(a, b))
	table.insert(self.bag, made)
	self.fire("OnBagItemsCombined", self.seat, first, second, made)
	return "Ok"
end

-- ---- Lifecycle ----

-- Out of the match: the shop offer and every unit go back to the pool; items leave with the player.
function PlayerState.Eliminate(self: PlayerState, placement: number)
	if self.eliminated then
		return
	end
	self.shopLocked = false
	self.shop:Clear()
	for _, u in self.roster:Units() do
		if self.champions[u.champion] then
			assert(
				self.pool:Return(u.champion, SharedPool.CopiesForStar(u.star)),
				"PlayerState: returned more copies than exist"
			)
		end
	end
	self.roster:Clear()
	self.bag = {}
	self.eliminated = true
	self.placement = placement
end

-- Copies this player holds outside the pool, added into `out` (for SharedPool.VerifyIntegrity).
function PlayerState.CountHeld(self: PlayerState, out: { [number]: number })
	for _, id in self.shop:Slots() do
		if id ~= 0 then
			out[id] = (out[id] or 0) + 1
		end
	end
	for _, u in self.roster:Units() do
		if self.champions[u.champion] then
			out[u.champion] = (out[u.champion] or 0) + SharedPool.CopiesForStar(u.star)
		end
	end
end

return PlayerState
