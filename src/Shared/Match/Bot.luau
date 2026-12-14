--!strict
-- A simple player for bot seats and the balance simulator (C++ `AIBotController`, simplified). It uses ONLY the public
-- MatchManager actions, exactly like a human, so it cannot bypass a rule. Once per round, in Planning:
--   1. XP: buys XP with everything above `levelUpAboveGold`.
--   2. Units: buys the best offers (a third copy > a second copy > a synergy gain > strength), keeping its interest savings
--      ((stage - 1) x 10, at most 50, none at low Health) except to complete a star-up; sells its weakest lone unit for a
--      better offer when the roster is full; levels to the stage's target; rerolls (up to 8, from stage 2) with the gold above its savings.
--   3. Board: fields the best `level` units by strength + synergy (melee front rows, ranged back rows, centre out).
--   4. Items: puts every bag item on the fielded unit it suits best (defence on tanks, magic on casters, attack on the rest),
--      finishing items before starting new ones.
-- Its only randomness is the order it looks at shop slots in (its own stream), so a match with bots is reproducible.

local Config = require("./Config")
local Contracts = require("./Contracts")
local MatchManager = require("./MatchManager")
local Origins = require("./Origins")
local PlayerState = require("./PlayerState")
local Rng = require("../Engine/Rng")
local Roster = require("./Roster")
local Types = require("../Engine/Types")

export type Profile = {
	levelUpAboveGold: number,
	interestStepGold: number,
	maxInterestGold: number,
	lowHealth: number,
	maxRerolls: number,
	benchSlack: number, -- buys any unit while it owns fewer than board size + this
	targetLevelByStage: { number }, -- stage 1 first; later stages use the last entry
}

local DEFAULT_PROFILE: Profile = {
	levelUpAboveGold = 50,
	interestStepGold = 10,
	maxInterestGold = 50,
	lowHealth = 50,
	maxRerolls = 8,
	benchSlack = 2,
	targetLevelByStage = { 3, 5, 6, 7, 8, 9, 10 },
}

local COLUMN_ORDER: { number } = { 3, 2, 4, 1, 5, 0, 6 } -- centre out
local FRONT_FIRST: { number } = { 3, 2, 1, 0 } -- y = 3 is the front row
local BACK_FIRST: { number } = { 0, 1, 2, 3 }
local STAR_FACTOR = { 1, 3, 9 }
local TIER_VALUE = 12 -- synergy points per breakpoint, linear in between
local NOT_WANTED = -1000000

type Fields = { seat: number, rng: Rng.Rng, profile: Profile, lastRound: number }

local Bot = {}
Bot.__index = Bot

export type Bot = typeof(setmetatable({} :: Fields, Bot))

function Bot.new(seat: number, matchSeed: number, profile: Profile?): Bot
	return setmetatable(
		{
			seat = seat,
			rng = Rng.new(matchSeed):Stream(`bot{seat}`),
			profile = profile or DEFAULT_PROFILE,
			lastRound = 0,
		} :: Fields,
		Bot
	)
end

-- ---- Scoring ----

type Context = {
	match: MatchManager.MatchManager,
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef },
}

local function synergyValue(trait: Types.TraitDef?, count: number): number
	if trait == nil or count <= 0 then
		return 0
	end
	local reachedCount, reachedValue = 0, 0
	for tier, need in trait.breakpoints do
		if count >= need then
			reachedCount, reachedValue = need, TIER_VALUE * tier
		else
			return reachedValue + TIER_VALUE * (count - reachedCount) // (need - reachedCount)
		end
	end
	return reachedValue
end

-- trait -> the DIFFERENT champions carrying it.
type TagSets = { [string]: { number } }

local function synergyGain(ctx: Context, sets: TagSets, champion: number): number
	local gain = 0
	for _, name in ctx.champions[champion].traits do
		local members = sets[name] or {}
		if not table.find(members, champion) then
			gain += synergyValue(ctx.traits[name], #members + 1) - synergyValue(ctx.traits[name], #members)
		end
	end
	return gain
end

local function addToSets(ctx: Context, sets: TagSets, champion: number)
	for _, name in ctx.champions[champion].traits do
		sets[name] = sets[name] or {}
		if not table.find(sets[name], champion) then
			table.insert(sets[name], champion)
		end
	end
end

-- Plants are worth nothing to field (they stand anyway); a reward unit (Vyolith, the Queen) counts as a 5-cost.
local function unitPower(ctx: Context, u: Roster.Unit): number
	if u.plant then
		return 0
	end
	local cost = ctx.champions[u.champion].cost
	return (if cost == 0 then 5 else cost) * 4 * STAR_FACTOR[u.star] + #u.items * 3
end

-- The `capacity` units to field: repeatedly the one whose strength + 1.5 x the synergy it adds is highest (ties: lowest id).
local function chooseBoard(ctx: Context, roster: Roster.Roster, capacity: number): { Roster.Unit }
	local remaining: { Roster.Unit } = {}
	for _, u in roster:Units() do
		if not u.plant then
			table.insert(remaining, u)
		end
	end
	local chosen: { Roster.Unit } = {}
	local sets: TagSets = {}
	while #chosen < capacity and #remaining > 0 do
		local best, bestScore = 1, 0
		for i, u in remaining do
			local score = unitPower(ctx, u) + synergyGain(ctx, sets, u.champion) * 3 // 2
			if i == 1 or score > bestScore or (score == bestScore and u.id < remaining[best].id) then
				best, bestScore = i, score
			end
		end
		local pick = table.remove(remaining, best) :: Roster.Unit
		addToSets(ctx, sets, pick.champion)
		table.insert(chosen, pick)
	end
	return chosen
end

-- How well item stats suit a champion: tanks want defence, casters magic, everyone else attack (C++ ItemFit).
local function itemFit(def: Types.ChampionDef, s: Types.ItemStats): number
	local physical = s.attackDamage * 3 + s.attackSpeed * 2 + s.critChance * 2
	local magical = s.abilityPower * 3 + s.manaRegen * 25
	local defence = s.health // 4 + s.armor * 2 + s.magicResist * 2
	if def.role == "Tank" then
		return defence * 2 + (physical + magical) // 4
	end
	local caster = def.mana.max > 0 and (def.role == "Caster" or def.role == "Support")
	return (if caster then magical * 2 + physical // 2 else physical * 2 + magical // 2) + defence // 3
end

-- Points for putting `item` on `u`, or NOT_WANTED when it would be refused (full, or a component pair with no recipe).
local function scoreItem(ctx: Context, p: PlayerState.PlayerState, u: Roster.Unit, item: number): number
	local items = ctx.match.data.items
	local landing = item
	local finishes = false
	if p.rules.isComponent(item) then
		for _, held in u.items do
			if p.rules.isComponent(held) then
				local made = p.rules.recipe(held, item)
				if made == nil then
					return NOT_WANTED
				end
				landing, finishes = made, true
				break
			end
		end
	end
	if not finishes and #u.items >= ctx.match.config.maxItemsPerUnit then
		return NOT_WANTED
	end
	local def = ctx.champions[u.champion]
	local points = itemFit(def, items[landing].stats) + (if finishes then 15 else 0)
	return points * 4 + def.cost * u.star * 3
end

-- ---- Turn ----

local function keepGold(self: Bot, ctx: Context, p: PlayerState.PlayerState): number
	if p.health <= self.profile.lowHealth then
		return 0
	end
	local stage = Config.StageOf(ctx.match.config, ctx.match:Round())
	return math.min(self.profile.maxInterestGold, (stage - 1) * self.profile.interestStepGold)
end

-- The unit it would part with first: never a 2-star+ or one of a pair about to merge; items last, bench before board,
-- cheapest, lowest id. nil when nothing qualifies.
local function weakestSellable(ctx: Context, roster: Roster.Roster): Roster.Unit?
	local weakest: Roster.Unit? = nil
	local function key(u: Roster.Unit): { number }
		return { #u.items, if u.location == "Board" then 1 else 0, ctx.champions[u.champion].cost, u.id }
	end
	for _, u in roster:Units() do
		if u.star == 1 and not u.plant and ctx.champions[u.champion].cost > 0 and roster:CountOf(u.champion, 1) < 2 then
			if weakest == nil then
				weakest = u
			else
				local a, b = key(u), key(weakest)
				for i = 1, 4 do
					if a[i] ~= b[i] then
						if a[i] < b[i] then
							weakest = u
						end
						break
					end
				end
			end
		end
	end
	return weakest
end

local function sellCandidateFor(ctx: Context, roster: Roster.Roster, offered: number): Roster.Unit?
	local weakest = weakestSellable(ctx, roster)
	if weakest == nil or weakest.champion == offered then
		return nil
	end
	local have, want = ctx.champions[weakest.champion].cost, ctx.champions[offered].cost
	if want > have or (want == have and roster:CountOf(offered, 1) >= 1) then
		return weakest
	end
	return nil
end

local function buyWanted(self: Bot, ctx: Context, p: PlayerState.PlayerState, keep: number)
	local m = ctx.match
	while true do
		local roster = p.roster
		local sets: TagSets = {}
		for _, u in chooseBoard(ctx, roster, roster:BoardCapacity()) do
			addToSets(ctx, sets, u.champion)
		end
		local needBodies = #roster:Units() < roster:BoardCapacity() + self.profile.benchSlack
		local weakest = weakestSellable(ctx, roster)
		local order: { number } = {}
		for slot = 1, #p.shop:Slots() do
			order[slot] = slot
		end
		for i = #order, 2, -1 do
			local j = self.rng:Below(i) + 1
			order[i], order[j] = order[j], order[i]
		end
		local pickSlot, pickScore = 0, 0
		for _, slot in order do
			local offered = p.shop:Slots()[slot]
			if offered ~= 0 then
				local cost = ctx.champions[offered].cost
				local copies = roster:CountOf(offered, 1)
				local limit = if copies >= 2 then 0 else keep
				if p.gold - cost >= limit then
					local gain = synergyGain(ctx, sets, offered)
					local upgrade = weakest ~= nil
						and weakest.champion ~= offered
						and cost > ctx.champions[weakest.champion].cost
					local wanted = copies > 0 or gain > 0 or needBodies or upgrade
					local fits = p:AcquireBlocked(offered, false) == nil
						or sellCandidateFor(ctx, roster, offered) ~= nil
					if wanted and fits then
						local score = (if copies >= 2 then 60 elseif copies == 1 then 14 else 0)
							+ gain * 3 // 2
							+ cost * 4
						if pickSlot == 0 or score > pickScore then
							pickSlot, pickScore = slot, score
						end
					end
				end
			end
		end
		if pickSlot == 0 then
			return
		end
		local pick = p.shop:Slots()[pickSlot]
		if p:AcquireBlocked(pick, false) ~= nil then
			local sell = sellCandidateFor(ctx, roster, pick)
			if sell == nil or m:TrySell(self.seat, sell.id) ~= "Ok" or p:AcquireBlocked(pick, false) ~= nil then
				return
			end
		end
		if m:TryBuy(self.seat, pickSlot) ~= "Ok" then
			return
		end
	end
end

local function buyUnits(self: Bot, ctx: Context, p: PlayerState.PlayerState)
	local m = ctx.match
	local keep = keepGold(self, ctx, p)
	buyWanted(self, ctx, p, keep)
	local stage = Config.StageOf(m.config, m:Round())
	local targets = self.profile.targetLevelByStage
	local target = targets[math.min(stage, #targets)]
	while p.level < target and p.gold - m.config.buyXpCost >= keep do
		if m:TryBuyXp(self.seat) ~= "Ok" then
			break
		end
	end
	if stage < 2 then
		return
	end
	for _ = 1, self.profile.maxRerolls do
		if p.gold - m.config.rerollCost < keep or p.roster:BenchCount() >= m.config.benchSlots then
			break
		end
		if m:TryReroll(self.seat) ~= "Ok" then
			break
		end
		buyWanted(self, ctx, p, keep)
	end
end

local function arrangeBoard(self: Bot, ctx: Context, p: PlayerState.PlayerState)
	local m = ctx.match
	local roster = p.roster
	local capacity = roster:BoardCapacity()
	local chosen: { [number]: boolean } = {}
	local order: { number } = {}
	for _, u in chooseBoard(ctx, roster, capacity) do
		chosen[u.id] = true
		table.insert(order, u.id)
	end
	for _, id in order do
		local u = roster:Find(id) :: Roster.Unit
		if u.location ~= "Board" then
			if roster:BoardCount() >= capacity then
				-- Full: it takes the place of the weakest fielded unit that did not make the cut.
				local out: Roster.Unit? = nil
				for _, other in roster:Units() do
					if other.location == "Board" and not chosen[other.id] and not other.plant then
						if
							out == nil
							or unitPower(ctx, other) < unitPower(ctx, out)
							or (unitPower(ctx, other) == unitPower(ctx, out) and other.id < out.id)
						then
							out = other
						end
					end
				end
				if out then
					m:TryMove(self.seat, id, "Board", out.x, out.y)
				end
			else
				local rows: { number } = if ctx.champions[u.champion].range <= 1 then FRONT_FIRST else BACK_FIRST
				local placed = false
				for _, y in rows do
					for _, x in COLUMN_ORDER do
						if not placed and roster:At("Board", x, y) == nil then
							placed = m:TryMove(self.seat, id, "Board", x, y) == "Ok"
						end
					end
				end
			end
		end
	end
end

local function equipItems(self: Bot, ctx: Context, p: PlayerState.PlayerState)
	for _, item in table.clone(p.bag) do
		local best: Roster.Unit? = nil
		local bestScore = NOT_WANTED
		for _, u in p.roster:Units() do
			if u.location == "Board" and not u.plant and ctx.match.data.items[item].kind ~= "Consumable" then
				local score = scoreItem(ctx, p, u, item)
				if score > bestScore or (score == bestScore and best ~= nil and u.id < best.id) then
					best, bestScore = u, score
				end
			end
		end
		if best and bestScore > NOT_WANTED then
			ctx.match:TryEquip(self.seat, best.id, item)
		end
	end
end

-- Call every tick (or at least once per Planning phase); it plays once per round.
function Bot.Tick(self: Bot, match: MatchManager.MatchManager)
	if match:Phase() ~= "Planning" or match:Round() == self.lastRound then
		return
	end
	local p = match:Player(self.seat)
	if p == nil or not p:IsAlive() then
		return
	end
	self.lastRound = match:Round()
	local ctx: Context = { match = match, champions = match.library, traits = match.data.traits }
	while p.gold > self.profile.levelUpAboveGold do
		if match:TryBuyXp(self.seat) ~= "Ok" then
			break
		end
	end
	-- Contracts: an economy one at the first offer of the match, a combat one after that (the first of its kind on offer).
	local want = if #p.contracts.signed == 0 then "Economy" else "Combat"
	local choice = 1
	for i, id in p.contracts.offer do
		local def = Contracts.Get(id)
		if def and def.kind == want then
			choice = i
			break
		end
	end
	match:TrySignContract(self.seat, choice)
	buyUnits(self, ctx, p)
	-- Origin offers: the first module and prototype on offer; the special unit when it leaves the savings intact.
	match:TryPickModule(self.seat, 1)
	match:TryPickPrototype(self.seat, 1)
	if p.origins.specialOffer ~= 0 and p.gold - Origins.SPECIAL_COST >= keepGold(self, ctx, p) then
		match:TryBuySpecial(self.seat)
	end
	arrangeBoard(self, ctx, p)
	equipItems(self, ctx, p)
end

return Bot
