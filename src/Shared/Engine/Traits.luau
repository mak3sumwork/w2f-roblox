--!strict
-- Traits in a fight: count DISTINCT champions per side, take the highest breakpoint reached, and hand each scope's mods
-- to its units (members = units with the trait, team = every ally, others = allies without it).

local Mods = require("./Mods")
local Types = require("./Types")

export type Active = { name: string, count: number, tier: number } -- tier 0 = below the first breakpoint

local Traits = {}

-- The breakpoint index `count` reaches (0 = none).
function Traits.Tier(trait: Types.TraitDef, count: number): number
	local tier = 0
	for i, need in trait.breakpoints do
		if count >= need then
			tier = i
		end
	end
	return tier
end

-- Every trait carried by at least one of the champions (ids, repeats allowed), with its distinct-champion count and tier,
-- sorted by name.
function Traits.Count(
	championIds: { number },
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef }
): { Active }
	local seen: { [string]: { [number]: boolean } } = {}
	local counts: { [string]: number } = {}
	for _, id in championIds do
		for _, name in champions[id].traits do
			if traits[name] ~= nil then
				seen[name] = seen[name] or {}
				if not seen[name][id] then
					seen[name][id] = true
					counts[name] = (counts[name] or 0) + 1
				end
			end
		end
	end
	local out: { Active } = {}
	for name, count in counts do
		table.insert(out, { name = name, count = count, tier = Traits.Tier(traits[name], count) })
	end
	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end

-- Adds every active trait's mods to the units of one side (all of `units` are allies). Returns the trait list.
function Traits.Apply(
	units: { Types.Unit },
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef }
): { Active }
	local ids: { number } = {}
	for _, u in units do
		table.insert(ids, u.champion)
	end
	local active = Traits.Count(ids, champions, traits)
	for _, a in active do
		if a.tier > 0 then
			local tier = traits[a.name].tiers[a.tier]
			for _, u in units do
				local member = table.find(champions[u.champion].traits, a.name) ~= nil
				if tier.team then
					Mods.Add(u.mods, tier.team)
				end
				if member and tier.members then
					Mods.Add(u.mods, tier.members)
				elseif not member and tier.others then
					Mods.Add(u.mods, tier.others)
				end
			end
		end
	end
	return active
end

return Traits
