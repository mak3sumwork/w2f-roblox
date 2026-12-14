--!strict
-- Contracts: W2F's answer to augments (user, 2026-12-14). Three per match, at the rounds in `Config.contractRounds`.
-- Each contract round has one tier for the whole lobby, rolled from the match seed: Coal < Ruby < Diamond. Every living
-- player is offered 3 different contracts of that tier from their own stream and signs one; an offer still open when
-- Planning ends is signed for them (the first one). A signed contract lasts the whole match.
-- BASIC SET (placeholders, to be reworked with the user): economy (gold now, gold or XP every round) and combat
-- (team-wide stats in every fight). Every number scales with the tier.

local Mods = require("../Engine/Mods")
local PlayerState = require("./PlayerState")
local Rng = require("../Engine/Rng")
local Roster = require("./Roster")

export type Kind = "Economy" | "Combat"

-- `values[tier]`: the contract's number at Coal, Ruby, Diamond. Economy contracts pay `gold` / `goldPerRound` /
-- `xpPerRound`; combat contracts give their `mods` (key -> the same values) to every unit in every fight.
export type ContractDef = {
	id: string,
	name: string,
	kind: Kind,
	text: string, -- "{v}" is replaced by the tier's value
	values: { number },
	gold: boolean?, -- paid once, on signing
	goldPerRound: boolean?,
	xpPerRound: boolean?,
	mods: { string }?, -- Engine/Mods keys that each get the tier's value
}

local Contracts = {}

Contracts.TIERS = { "Coal", "Ruby", "Diamond" }
Contracts.OFFER_SIZE = 3

-- In display order. Ids are stable (saved in replays / views); names are placeholders until the rework.
Contracts.LIST = {
	{
		id = "signing_bonus",
		name = "Signing Bonus",
		kind = "Economy",
		text = "Gain {v} gold now.",
		values = { 8, 14, 22 },
		gold = true,
	},
	{
		id = "steady_wage",
		name = "Steady Wage",
		kind = "Economy",
		text = "Gain {v} extra gold at the start of every round.",
		values = { 1, 2, 3 },
		goldPerRound = true,
	},
	{
		id = "training_course",
		name = "Training Course",
		kind = "Economy",
		text = "Gain {v} extra XP at the start of every round.",
		values = { 1, 2, 3 },
		xpPerRound = true,
	},
	{
		id = "hazard_gear",
		name = "Hazard Gear",
		kind = "Combat",
		text = "Your units gain {v} Armor and Magic Resist.",
		values = { 10, 20, 35 },
		mods = { "armor", "magicResist" },
	},
	{
		id = "health_plan",
		name = "Health Plan",
		kind = "Combat",
		text = "Your units gain {v} max Health.",
		values = { 80, 160, 280 },
		mods = { "health" },
	},
	{
		id = "performance_bonus",
		name = "Performance Bonus",
		kind = "Combat",
		text = "Your units deal {v}% more damage.",
		values = { 6, 12, 20 },
		mods = { "damageAmp" },
	},
} :: { ContractDef }

local byId: { [string]: ContractDef } = {}
for _, def in Contracts.LIST do
	assert(byId[def.id] == nil, `Contracts: duplicate id {def.id}`)
	assert(#def.values == #Contracts.TIERS, `Contracts: {def.id} needs one value per tier`)
	local keys: { string } = def.mods or {}
	for _, key in keys do
		assert(Mods.KEYS[key] == "sum", `Contracts: {def.id} mod {key} must be a summed Mods key`)
	end
	byId[def.id] = def
end

function Contracts.Get(id: string): ContractDef?
	return byId[id]
end

-- The contract's text at a tier ("Gain 14 gold now.").
function Contracts.Describe(def: ContractDef, tier: number): string
	return (string.gsub(def.text, "{v}", tostring(def.values[tier])))
end

-- The tier of each contract round of a match (same for every player), from the match's own stream.
function Contracts.RollTiers(rng: Rng.Rng, count: number): { number }
	local out: { number } = {}
	for _ = 1, count do
		table.insert(out, rng:Below(#Contracts.TIERS) + 1)
	end
	return out
end

-- Puts an offer of 3 contracts of `tier` on the table: never one the player already signed.
function Contracts.Offer(p: PlayerState.PlayerState, tier: number)
	local c = p.contracts
	local pool: { string } = {}
	for _, def in Contracts.LIST do
		local signed = false
		for _, s in c.signed do
			signed = signed or s.id == def.id
		end
		if not signed then
			table.insert(pool, def.id)
		end
	end
	c.offer = {}
	while #c.offer < Contracts.OFFER_SIZE and #pool > 0 do
		table.insert(c.offer, table.remove(pool, c.rng:Below(#pool) + 1) :: string)
	end
	c.offerTier = if #c.offer > 0 then tier else 0
end

-- Signs contract `index` of the offer: one-off pay now, the rest lasts the match.
function Contracts.Sign(p: PlayerState.PlayerState, index: number): Roster.Result
	local c = p.contracts
	local id = c.offer[index]
	local def = if id then byId[id] else nil
	if def == nil then
		return "NoOffer"
	end
	table.insert(c.signed, { id = def.id, tier = c.offerTier })
	if def.gold then
		p:AddGold(def.values[c.offerTier])
	end
	c.offer = {}
	c.offerTier = 0
	return "Ok"
end

-- An offer still open when Planning ends: the first contract is signed.
function Contracts.SignOpenOffer(p: PlayerState.PlayerState)
	if #p.contracts.offer > 0 then
		Contracts.Sign(p, 1)
	end
end

-- Pay at the start of every round (after the normal income): wages and training.
function Contracts.RoundStart(p: PlayerState.PlayerState)
	if not p:IsAlive() then
		return
	end
	for _, s in p.contracts.signed do
		local def = byId[s.id]
		if def and def.goldPerRound then
			p:AddGold(def.values[s.tier])
		elseif def and def.xpPerRound then
			p:AddXp(def.values[s.tier])
		end
	end
end

-- The mods every unit of a side gets in a fight from these signed contracts (nil when none). The client uses it for
-- tooltips from its own view.
function Contracts.SignedMods(signed: { { id: string, tier: number } }): { [string]: number }?
	local out: { [string]: number } = {}
	for _, s in signed do
		local def = byId[s.id]
		local keys: { string } = if def and def.mods then def.mods else {}
		for _, key in keys do
			out[key] = (out[key] or 0) + def.values[s.tier]
		end
	end
	return if next(out) ~= nil then out else nil
end

function Contracts.TeamMods(p: PlayerState.PlayerState): { [string]: number }?
	return Contracts.SignedMods(p.contracts.signed)
end

return Contracts
