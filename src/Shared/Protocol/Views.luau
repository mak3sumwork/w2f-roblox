--!strict
-- What each player may see of a match (the privacy rule): gold, shop, bench and bag only to their owner; boards, Health,
-- levels and traits to everyone. Every view is a fresh, wire-safe table (no references into the match).

local Config = require("../Match/Config")
local Fixed = require("../Engine/Fixed")
local MatchManager = require("../Match/MatchManager")
local Origins = require("../Match/Origins")
local Protocol = require("../Protocol")
local Roster = require("../Match/Roster")

local Views = {}

function Views.Unit(u: Roster.Unit): Protocol.UnitView
	return {
		id = u.id,
		champion = u.champion,
		star = u.star,
		x = u.x,
		y = u.y,
		items = table.clone(u.items),
		bonusHealth = if u.bonusHealth > 0 then u.bonusHealth else nil,
		plant = if u.plant then true else nil,
		slots = if u.slots > 1 then u.slots else nil,
	}
end

-- Units of one location, sorted by id (pairs order never leaks into a message).
local function unitsAt(roster: Roster.Roster, location: Roster.Location): { Protocol.UnitView }
	local out: { Protocol.UnitView } = {}
	for _, u in roster:Units() do
		if u.location == location then
			table.insert(out, Views.Unit(u))
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- The owner's own view (nil for a seat that does not exist).
function Views.Private(match: MatchManager.MatchManager, seat: number): Protocol.PrivateView?
	local p = match:Player(seat)
	if p == nil then
		return nil
	end
	return {
		seat = seat,
		gold = p.gold,
		level = p.level,
		xp = p.xp,
		xpToNext = p:XpToNext(),
		shop = table.clone(p.shop:Slots()),
		shopLocked = p.shopLocked,
		bench = unitsAt(p.roster, "Bench"),
		bag = table.clone(p.bag),
		origins = {
			seliniPath = p.origins.seliniPath,
			seliniGold = p.origins.seliniGold,
			starDust = p.origins.starDust,
			dustTier = 1 + p.origins.dustSaves,
			prototypeOffer = table.clone(p.origins.prototypeOffer),
			modules = table.clone(p.origins.modules),
			moduleOffer = table.clone(p.origins.moduleOffer),
			specialOffer = p.origins.specialOffer,
			specialCost = Origins.SPECIAL_COST,
		},
		contracts = {
			offer = table.clone(p.contracts.offer),
			offerTier = p.contracts.offerTier,
			signed = table.clone(p.contracts.signed),
		},
	}
end

function Views.Player(match: MatchManager.MatchManager, seat: number, name: string): Protocol.PlayerView
	local p = match:Player(seat)
	assert(p, `Views.Player: no seat {seat}`)
	local board = unitsAt(p.roster, "Board")
	local traits: { { name: string, count: number, tier: number } } = {}
	for _, a in Origins.BoardTraits(p, match.data) do
		table.insert(traits, { name = a.name, count = a.count, tier = a.tier })
	end
	return {
		seat = seat,
		name = name,
		health = math.max(0, p.health), -- the match keeps negatives (they order same-round eliminations)
		-- Interest coins (0..cap) are public, like the gold piles beside a board (user, 2026-12-13); the gold itself stays private.
		interest = math.min(match.config.interestCap, math.max(0, p.gold) // match.config.interestStepGold),
		level = p.level,
		streak = p.streak,
		alive = p:IsAlive(),
		placement = p.placement,
		board = board,
		traits = traits,
	}
end

-- The public view of the whole match. `names[seat]` is shown for each seat (default "Seat N").
function Views.Match(match: MatchManager.MatchManager, names: { [number]: string }): Protocol.MatchView
	local players: { Protocol.PlayerView } = {}
	for seat in match:Players() do
		table.insert(players, Views.Player(match, seat, names[seat] or `Seat {seat}`))
	end
	local fights: { Protocol.FightView } = {}
	for _, m in match:Matchups() do
		table.insert(fights, { home = m.home, away = m.away, ghost = m.ghost, pve = m.pve, encounter = m.encounter })
	end
	local stage, inStage = 0, 0
	if match:Round() > 0 then
		stage, inStage = Config.StageOf(match.config, match:Round())
	end
	return {
		round = match:Round(),
		stage = stage,
		inStage = inStage,
		phase = match:Phase(),
		phaseTicks = match:PhaseTicks(),
		ticksLeft = match:TicksRemaining(),
		winner = match:Winner(),
		players = players,
		fights = fights,
	}
end

function Views.Rules(c: Config.MatchConfig): Protocol.RulesView
	local odds: { { number } } = {}
	for i, row in c.shopOdds do
		odds[i] = table.clone(row)
	end
	return {
		ticksPerSecond = Fixed.TICKS_PER_SECOND,
		boardColumns = c.boardColumns,
		boardRows = c.boardRows,
		benchSlots = c.benchSlots,
		shopSlots = c.shopSlots,
		maxItemsPerUnit = c.maxItemsPerUnit,
		rerollCost = c.rerollCost,
		buyXpCost = c.buyXpCost,
		maxLevel = c.maxLevel,
		startingHealth = c.startingHealth,
		firstStageRounds = c.firstStageRounds,
		roundsPerStage = c.roundsPerStage,
		firstStagePveRounds = c.firstStagePveRounds,
		pveRoundInLaterStages = c.pveRoundInLaterStages,
		interestStepGold = c.interestStepGold,
		interestCap = c.interestCap,
		shopOdds = odds,
	}
end

return Views
