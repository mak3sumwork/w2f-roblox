--!strict
-- Small hand-made champions and boards for mechanics tests. Never the production roster.

local Rng = require("../src/Shared/Engine/Rng")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")

local Fixtures = {}

function Fixtures.champion(id: number, overrides: { [string]: any }?): Types.ChampionDef
	local def: { [string]: any } = {
		id = id,
		name = `Fixture{id}`,
		cost = 1,
		role = "Fighter",
		traits = {},
		hp = { 1000, 1800, 3240 },
		ad = { 50, 75, 113 },
		armor = 0,
		mr = 0,
		attackSpeed = 100,
		range = 1,
		mana = { start = 0, max = 0 },
	}
	if overrides then
		for k, v in overrides do
			def[k] = v
		end
	end
	return def :: any
end

-- A hand-built simulator state: units get ids 1..n in order, side "A" or "B", at the given hexes.
function Fixtures.sim(
	units: { { def: Types.ChampionDef, side: Types.Side, x: number, y: number, star: number? } }
): Types.Sim
	local sim: Types.Sim = {
		tick = 0,
		units = {},
		grid = {},
		rng = Rng.new(1),
		events = {},
		overtime = false,
		deaths = { A = 0, B = 0 },
		teamMaxHp = { A = 0, B = 0 },
		rallies = { A = 0, B = 0 },
		pending = {},
		defs = {},
		traps = {},
		echoes = {},
		sanctuaries = {},
		recasts = {},
	}
	for i, u in units do
		local unit = Unit.new(i, u.side, u.def, u.star or 1, u.x, u.y)
		table.insert(sim.units, unit)
		sim.grid[u.y * 7 + u.x] = i
	end
	return sim
end

function Fixtures.library(defs: { Types.ChampionDef }): { [number]: Types.ChampionDef }
	local out: { [number]: Types.ChampionDef } = {}
	for _, d in defs do
		out[d.id] = d
	end
	return out
end

function Fixtures.setup(
	champions: { [number]: Types.ChampionDef },
	boardA: { Types.Placement },
	boardB: { Types.Placement },
	seed: number?
): Types.Setup
	return { boardA = boardA, boardB = boardB, seed = seed or 1, champions = champions }
end

function Fixtures.at(champion: number, x: number, y: number, star: number?): Types.Placement
	return { champion = champion, star = star or 1, x = x, y = y }
end

-- First event of a type (and optional predicate), or nil.
function Fixtures.find(log: Types.CombatLog, t: string, pred: ((Types.Event) -> boolean)?): Types.Event?
	for _, e in log.events do
		if e.t == t and (pred == nil or pred(e)) then
			return e
		end
	end
	return nil
end

function Fixtures.count(log: Types.CombatLog, t: string): number
	local n = 0
	for _, e in log.events do
		if e.t == t then
			n += 1
		end
	end
	return n
end

return Fixtures
