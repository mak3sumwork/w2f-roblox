--!strict
-- The origins' match-level systems (docs/design/ROSTER_V2.md "Traits"). The fight does the combat part (Engine); this
-- module keeps what lasts between fights, for one player at a time:
--   * Selini: the path (picked at the start), XP after player combats (Enlightenment) or gold for takedowns (Prosperity);
--   * Najmi: star dust after player combats; at 100, an offer of 3 Prototypes (or save it for a better one);
--   * Hexagon: a module offer at every breakpoint the player reaches; installed modules ride into every fight;
--   * Nature: plants on free board cells, following the breakpoint (they take no slot and never leave the board);
--   * Phaisa: Vyolith joins after 2 player combats at (4) and leaves when (4) is gone; at (5) and level 9+ the Phaisa
--     Queen is offered in the special shop slot;
--   * Crown of the Seed: one more board slot for each one on a fielded unit.
-- Every function is pure match logic (no Roblox): MatchManager calls them, tests run them headless.

local Contracts = require("./Contracts")
local Mods = require("../Engine/Mods")
local PlayerState = require("./PlayerState")
local Roster = require("./Roster")
local Traits = require("../Engine/Traits")
local Types = require("../Engine/Types")

export type Data = {
	champions: { [number]: Types.ChampionDef },
	specials: { [number]: Types.ChampionDef }?,
	traits: { [string]: Types.TraitDef },
	items: { [number]: Types.ItemDef },
}

local Origins = {}

Origins.PATHS = { "Enlightenment", "Prosperity" }
Origins.DUST_PER_OFFER = 100
Origins.MAX_SAVES = 3
Origins.OFFER_SIZE = 3
Origins.QUEEN_LEVEL = 9
Origins.SPECIAL_COST = 7 -- the Phaisa Queen's price
Origins.VYOLITH_COMBATS = 2
-- Board columns from the centre out: where plants grow first.
local COLUMNS_FROM_CENTRE = { 3, 2, 4, 1, 5, 0, 6 }

local function specials(data: Data): { [number]: Types.ChampionDef }
	return data.specials or {}
end

-- The special champion of a kind, by name (Vyolith, Phaisa Queen) or every plant (sorted by id).
local function special(data: Data, name: string): Types.ChampionDef?
	for _, def in specials(data) do
		if def.name == name then
			return def
		end
	end
	return nil
end

local function plants(data: Data): { Types.ChampionDef }
	local out: { Types.ChampionDef } = {}
	for _, def in specials(data) do
		if def.special == "Plant" then
			table.insert(out, def)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- The traits on the player's board (fielded units, plants excluded; emblems included).
function Origins.BoardTraits(p: PlayerState.PlayerState, data: Data): { Traits.Active }
	local entries: { Traits.Entry } = {}
	for _, u in p.roster:Units() do
		if u.location == "Board" and not u.plant then
			local twice = false
			for _, item in u.items do
				local effects = data.items[item].effects
				twice = twice or (effects ~= nil and effects.classCountsTwice == true)
			end
			table.insert(entries, { champion = u.champion, traits = p:UnitTraits(u), twice = twice })
		end
	end
	return Traits.CountEntries(entries, data.traits)
end

-- The board trait's tier mods (match keys like seliniXp), or empty.
local function tierMods(p: PlayerState.PlayerState, data: Data, name: string): Mods.Mods
	return Traits.TierMods(Origins.BoardTraits(p, data), data.traits, name)
end

-- What the fight needs to know about this player's side.
function Origins.Context(p: PlayerState.PlayerState): Types.SideContext
	local o = p.origins
	return {
		level = p.level,
		seliniPath = o.seliniPath,
		seliniGold = o.seliniGold,
		modules = table.clone(o.modules),
		teamMods = Contracts.TeamMods(p),
	}
end

local function owns(p: PlayerState.PlayerState, champion: number): Roster.Unit?
	for _, u in p.roster:Units() do
		if u.champion == champion then
			return u
		end
	end
	return nil
end

-- Removes a unit that is not the player's to keep any more; its items go back to the bag.
local function drop(p: PlayerState.PlayerState, u: Roster.Unit)
	for _, item in u.items do
		table.insert(p.bag, item)
	end
	p.roster:Remove(u.id)
end

-- `count` distinct entries of `list` from the player's offer stream.
local function pick<T>(p: PlayerState.PlayerState, list: { T }, count: number): { T }
	local pool = table.clone(list)
	local out: { T } = {}
	while #out < count and #pool > 0 do
		table.insert(out, table.remove(pool, p.origins.rng:Below(#pool) + 1) :: T)
	end
	return out
end

-- Plants follow the Nature breakpoint: the first `plantKinds` plants (by id) stand on the board, the rest go. A missing
-- plant grows on a free cell: tanks in the front row, the rest in the back row, centre first; a full board waits.
local function syncPlants(p: PlayerState.PlayerState, data: Data)
	local kinds = Mods.Get(tierMods(p, data, "Nature"), "plantKinds")
	local wanted: { [number]: boolean } = {}
	local list = plants(data)
	for i = 1, math.min(kinds, #list) do
		wanted[list[i].id] = true
	end
	for _, u in table.clone(p.roster:Units()) do
		if u.plant and not wanted[u.champion] then
			drop(p, u)
		end
	end
	local rows = p.config.boardRows
	for i = 1, math.min(kinds, #list) do
		local def = list[i]
		if owns(p, def.id) == nil then
			local front = def.role == "Tank"
			local placed = false
			for pass = 0, rows - 1 do
				local y = if front then rows - 1 - pass else pass
				for _, x in COLUMNS_FROM_CENTRE do
					if not placed and x < p.config.boardColumns and p.roster:At("Board", x, y) == nil then
						placed = p.roster:AddSpecial(def.id, 1, true, x, y) ~= nil
					end
				end
				if placed then
					break
				end
			end
		end
	end
end

-- Board slots: the level, plus one per Crown of the Seed on a fielded unit.
local function syncCapacity(p: PlayerState.PlayerState, data: Data)
	local extra = 0
	for _, u in p.roster:Units() do
		if u.location == "Board" then
			for _, item in u.items do
				local effects = data.items[item].effects
				extra += if effects and type(effects.extraBoardSlot) == "number" then effects.extraBoardSlot else 0
			end
		end
	end
	p.roster:SetBoardCapacity(p.level + extra)
end

-- Upkeep while the board may change (Planning, after every action): plants, board slots, Vyolith's stay, the special
-- shop offer, a Hexagon module offer, a Najmi prototype offer.
function Origins.Upkeep(p: PlayerState.PlayerState, data: Data)
	if not p:IsAlive() then
		return
	end
	local o = p.origins
	syncPlants(p, data)
	syncCapacity(p, data)
	local phaisa = Mods.Get(tierMods(p, data, "Phaisa"), "phaisaReward")
	local vyolith = special(data, "Vyolith")
	local mine = if vyolith then owns(p, vyolith.id) else nil
	if mine and phaisa < 1 then
		drop(p, mine)
	end
	local queen = special(data, "Phaisa Queen")
	o.specialOffer = if queen
			and phaisa >= 2
			and p.level >= Origins.QUEEN_LEVEL
			and owns(p, queen.id) == nil
		then queen.id
		else 0
	-- Hexagon: one module per breakpoint reached (kept for the match).
	local hexagon = data.traits.Hexagon
	local slots = Mods.Get(tierMods(p, data, "Hexagon"), "moduleSlots")
	if hexagon and hexagon.modules and #o.moduleOffer == 0 and #o.modules < slots then
		local free: { string } = {}
		for _, m in hexagon.modules do
			if not table.find(o.modules, m.id) then
				table.insert(free, m.id)
			end
		end
		o.moduleOffer = pick(p, free, Origins.OFFER_SIZE)
	end
	-- Najmi: 100 star dust buys an offer of 3 prototypes at tier 1 + saves.
	if #o.prototypeOffer == 0 and o.starDust >= Origins.DUST_PER_OFFER then
		local tier = 1 + o.dustSaves
		local choices: { number } = {}
		for _, id in Origins.PrototypeIds(data, tier) do
			table.insert(choices, id)
		end
		o.prototypeOffer = pick(p, choices, Origins.OFFER_SIZE)
	end
end

-- Prototype item ids of a tier, by id.
function Origins.PrototypeIds(data: Data, tier: number): { number }
	local out: { number } = {}
	for id, item in data.items do
		if item.kind == "Prototype" and item.tier == tier then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

-- Takedowns in a fight by this side's units that carry `trait` (Death events whose killer is one of them).
local function takedowns(p: PlayerState.PlayerState, log: Types.CombatLog, side: Types.Side, trait: string): number
	local carriers: { [number]: boolean } = {}
	for _, info in log.units do
		if info.side == side and info.unit then
			local u = p.roster:Find(info.unit)
			if u and table.find(p:UnitTraits(u), trait) then
				carriers[info.id] = true
			end
		end
	end
	local n = 0
	for _, e in log.events do
		if e.t == "Death" and carriers[e.killer] then
			n += 1
		end
	end
	return n
end

-- After one of the player's fights: `side` is where it fought, `pvp` whether it was a player combat (a ghost counts),
-- `lost` whether it lost. Selini pays its path, Najmi collects dust, Phaisa counts towards Vyolith.
function Origins.AfterFight(
	p: PlayerState.PlayerState,
	data: Data,
	log: Types.CombatLog,
	side: Types.Side,
	pvp: boolean,
	lost: boolean
)
	if not p:IsAlive() or not pvp then
		return
	end
	local o = p.origins
	local selini = tierMods(p, data, "Selini")
	if Mods.Get(selini, "seliniBase") > 0 then
		if o.seliniPath == "Enlightenment" then
			p:AddXp(Mods.Get(selini, "seliniXp"))
		else
			o.seliniTakedowns += takedowns(p, log, side, "Selini")
			local per = math.max(1, Mods.Get(selini, "seliniTakedowns"))
			while o.seliniTakedowns >= per do
				o.seliniTakedowns -= per
				o.seliniGold += 1
				p:AddGold(1)
			end
		end
	end
	local dust = Mods.Get(tierMods(p, data, "Najmi"), "starDustPercent")
	if dust > 0 then
		local gain = 2 * takedowns(p, log, side, "Najmi")
		if lost then
			gain += 20 + 5 * math.max(0, -p.streak)
		end
		o.starDust += gain * dust // 100
	end
	if Mods.Get(tierMods(p, data, "Phaisa"), "phaisaReward") >= 1 then
		o.phaisaCombats += 1
		local vyolith = special(data, "Vyolith")
		if vyolith and o.phaisaCombats >= Origins.VYOLITH_COMBATS and owns(p, vyolith.id) == nil then
			p.roster:AddSpecial(vyolith.id, vyolith.slots or 1, false)
		end
	end
end

-- ---- Player choices ----

function Origins.PickModule(p: PlayerState.PlayerState, index: number): Roster.Result
	local o = p.origins
	local id = o.moduleOffer[index]
	if id == nil then
		return "NoOffer"
	end
	table.insert(o.modules, id)
	o.moduleOffer = {}
	return "Ok"
end

-- Takes one prototype of the offer into the bag (100 dust; the saves are spent).
function Origins.PickPrototype(p: PlayerState.PlayerState, index: number): Roster.Result
	local o = p.origins
	local id = o.prototypeOffer[index]
	if id == nil then
		return "NoOffer"
	end
	table.insert(p.bag, id)
	o.starDust -= Origins.DUST_PER_OFFER
	o.dustSaves = 0
	o.prototypeOffer = {}
	return "Ok"
end

-- Passes on the offer (100 dust) so the next one is a tier higher (at most 3 saves).
function Origins.SaveDust(p: PlayerState.PlayerState): Roster.Result
	local o = p.origins
	if #o.prototypeOffer == 0 or o.dustSaves >= Origins.MAX_SAVES then
		return "NoOffer"
	end
	o.starDust -= Origins.DUST_PER_OFFER
	o.dustSaves += 1
	o.prototypeOffer = {}
	return "Ok"
end

-- Buys the special shop offer (the Phaisa Queen) onto the bench.
function Origins.BuySpecial(p: PlayerState.PlayerState, data: Data): Roster.Result
	local o = p.origins
	local def = specials(data)[o.specialOffer]
	if def == nil then
		return "NoOffer"
	elseif p.gold < Origins.SPECIAL_COST then
		return "NotEnoughGold"
	end
	if p.roster:AddSpecial(def.id, def.slots or 1, false) == nil then
		return "RosterFull"
	end
	p.gold -= Origins.SPECIAL_COST
	o.specialOffer = 0
	return "Ok"
end

return Origins
