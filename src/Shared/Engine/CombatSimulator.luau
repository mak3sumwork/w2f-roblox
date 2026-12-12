--!strict
-- Simulate(setup) -> CombatLog. A pure function: same setup + seed = same log, nothing outside is touched.
--
-- Each tick has three phases:
--   expire:  statuses and shields that ran out are removed.
--   act:     every living unit, in ascending id, only DECLARES what it does (cast, attack or move).
--   resolve: damage over time, then the declarations in ascending id: mana, effects, damage, statuses.
--            Units that reach 0 Health this tick still finish their declared action; deaths are processed
--            together at the end of the tick, so unit id never decides who gets the last hit in.

local Ability = require("./Ability")
local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Damage = require("./Damage")
local Fixed = require("./Fixed")
local Hex = require("./Hex")
local Rng = require("./Rng")
local Statuses = require("./Statuses")
local Targeting = require("./Targeting")
local Types = require("./Types")
local Unit = require("./Unit")

type Declaration = {
	kind: "attack" | "move" | "cast",
	unit: Types.Unit,
	target: Types.Unit?,
	toX: number?,
	toY: number?,
	windup: number?,
	flight: number?,
}

local CombatSimulator = {}

local function key(x: number, y: number): number
	return y * Hex.WIDTH + x
end

local function buildUnits(setup: Types.Setup, sim: Types.Sim)
	local function place(board: { Types.Placement }, side: Types.Side)
		for i, p in ipairs(board) do
			local where = `board{side}[{i}]`
			local def = setup.champions[p.champion]
			assert(def ~= nil, `{where}: unknown champion {p.champion}`)
			assert(p.star == 1 or p.star == 2 or p.star == 3, `{where}: star must be 1, 2 or 3 (got {p.star})`)
			assert(Hex.InBounds(p.x, p.y), `{where}: ({p.x}, {p.y}) is outside the arena`)
			assert(sim.grid[key(p.x, p.y)] == nil, `{where}: hex ({p.x}, {p.y}) is already taken`)
			local unit = Unit.new(#sim.units + 1, side, def, p.star, p.x, p.y)
			table.insert(sim.units, unit)
			sim.grid[key(p.x, p.y)] = unit.id
		end
	end
	place(setup.boardA, "A")
	place(setup.boardB, "B")
end

local function emit(sim: Types.Sim, event: Types.Event)
	table.insert(sim.events, event)
end

local function countAlive(sim: Types.Sim): (number, number)
	local a, b = 0, 0
	for _, u in ipairs(sim.units) do
		if u.hp > 0 then
			if u.side == "A" then
				a += 1
			else
				b += 1
			end
		end
	end
	return a, b
end

local function totalHp(sim: Types.Sim, side: Types.Side): number
	local sum = 0
	for _, u in ipairs(sim.units) do
		if u.side == side and u.hp > 0 then
			sum += u.hp
		end
	end
	return sum
end

local function expirePhase(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if u.hp > 0 then
			Statuses.Expire(u, sim.tick)
			Damage.ExpireShields(u, sim.tick)
		end
	end
end

local function actPhase(sim: Types.Sim): { Declaration }
	local declarations: { Declaration } = {}
	local overtime = sim.overtime

	local function isBlocked(x: number, y: number): boolean
		return sim.grid[key(x, y)] ~= nil
	end

	for _, u in ipairs(sim.units) do
		if u.hp > 0 and sim.tick >= u.busyUntil and Unit.CanAct(u) then
			local target = if u.target then sim.units[u.target] else nil
			if target == nil or target.hp <= 0 then
				target = Targeting.Nearest(sim, u)
				u.target = if target then target.id else nil
			end
			if target then
				local distance = Hex.Distance(u.x, u.y, target.x, target.y)
				local ability = u.ability
				if ability and u.manaMax > 0 and u.mana >= u.manaMax and Ability.CanCast(sim, u, ability) then
					table.insert(declarations, { kind = "cast", unit = u })
				elseif distance <= u.range then
					if sim.tick >= u.attackReady then
						local interval = Unit.AttackInterval(u, overtime)
						u.attackReady = sim.tick + interval
						table.insert(declarations, {
							kind = "attack",
							unit = u,
							target = target,
							windup = math.max(1, math.min(Config.MAX_WINDUP, interval // 4)),
							flight = if u.range > 1 then 2 * distance else 0,
						})
					end
				elseif Unit.CanMove(u) then
					local path = Hex.Path(u.x, u.y, target.x, target.y, isBlocked)
					if path and #path >= 1 then
						table.insert(declarations, { kind = "move", unit = u, toX = path[1].x, toY = path[1].y })
					end
				end
			end
		end
	end
	return declarations
end

local function resolveDots(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if u.hp > 0 then
			for i = #u.dots, 1, -1 do
				local dot = u.dots[i]
				if sim.tick >= dot.nextTick then
					local amount = dot.per
					dot.ticksLeft -= 1
					dot.nextTick += Config.DOT_INTERVAL
					if dot.ticksLeft == 0 then
						amount += dot.remainder
						table.remove(u.dots, i)
					end
					Damage.Deal(sim, sim.units[dot.source], u, amount, dot.damageType, "DoT")
				end
			end
		end
	end
end

local function resolveAttack(sim: Types.Sim, d: Declaration)
	local attacker = d.unit
	local target = d.target :: Types.Unit
	if target.hp <= 0 then
		return
	end
	local crit = sim.rng:Chance(attacker.critChance)
	local miss = Statuses.Has(attacker, "Blind")
	emit(
		sim,
		CombatLog.Attack(
			sim.tick,
			attacker.id,
			target.id,
			miss,
			crit and not miss,
			d.windup :: number,
			d.flight :: number
		)
	)
	if not miss then
		local amount = Unit.AttackDamage(attacker)
		if crit then
			amount = Fixed.PercentOf(amount, attacker.critDamage)
		end
		Damage.Deal(sim, attacker, target, amount, "Physical", "Attack")
	end
	Damage.GainMana(sim, attacker, Config.ATTACK_MANA)
end

local function resolveMove(sim: Types.Sim, d: Declaration)
	local u = d.unit
	local toX, toY = d.toX :: number, d.toY :: number
	if sim.grid[key(toX, toY)] ~= nil then
		return
	end
	local duration = Unit.MoveTicks(sim.overtime)
	sim.grid[key(u.x, u.y)] = nil
	emit(sim, CombatLog.Move(sim.tick, u.id, u.x, u.y, toX, toY, duration))
	u.x, u.y = toX, toY
	sim.grid[key(toX, toY)] = u.id
	u.busyUntil = sim.tick + duration
end

local function resolveCast(sim: Types.Sim, d: Declaration)
	local u = d.unit
	local ability = u.ability :: Types.Ability
	u.mana = 0
	emit(sim, CombatLog.Mana(sim.tick, u.id, 0))
	u.busyUntil = sim.tick + ability.castTicks
	Ability.Cast(sim, u, ability)
end

local function processDeaths(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if u.hp <= 0 and not u.dead then
			u.dead = true
			sim.grid[key(u.x, u.y)] = nil
			u.statuses = {}
			u.shields = {}
			u.dots = {}
			emit(sim, CombatLog.Death(sim.tick, u.id, u.lastHitBy or 0))
		end
	end
end

local function resolvePhase(sim: Types.Sim, declarations: { Declaration })
	resolveDots(sim)
	for _, d in declarations do
		if d.kind == "attack" then
			resolveAttack(sim, d)
		elseif d.kind == "move" then
			resolveMove(sim, d)
		else
			resolveCast(sim, d)
		end
	end
	processDeaths(sim)
end

local function checkEnd(sim: Types.Sim): (("A" | "B" | "Draw")?, ("Wipe" | "Limit")?)
	local a, b = countAlive(sim)
	if a == 0 and b == 0 then
		return "Draw", "Wipe"
	elseif b == 0 then
		return "A", "Wipe"
	elseif a == 0 then
		return "B", "Wipe"
	end
	return nil
end

function CombatSimulator.Simulate(setup: Types.Setup): Types.CombatLog
	local sim: Types.Sim = {
		tick = 0,
		units = {},
		grid = {},
		rng = Rng.new(setup.seed):Stream("combat"),
		events = {},
		overtime = false,
	}
	buildUnits(setup, sim)

	local infos: { Types.UnitInfo } = {}
	for _, u in ipairs(sim.units) do
		table.insert(infos, {
			id = u.id,
			side = u.side,
			champion = u.champion,
			name = u.name,
			star = u.star,
			x = u.x,
			y = u.y,
			hp = u.hp,
			maxHp = u.maxHp,
			mana = u.mana,
			manaMax = u.manaMax,
			range = u.range,
		})
	end

	local winner: ("A" | "B" | "Draw")?, reason: ("Wipe" | "Limit")? = checkEnd(sim)
	while winner == nil and sim.tick < Config.HARD_LIMIT_TICK do
		sim.tick += 1
		if sim.tick == Config.OVERTIME_TICK then
			sim.overtime = true
			emit(sim, CombatLog.Overtime(sim.tick))
		end
		expirePhase(sim)
		resolvePhase(sim, actPhase(sim))
		winner, reason = checkEnd(sim)
	end
	local finalWinner: "A" | "B" | "Draw" = "Draw"
	local finalReason: "Wipe" | "Limit" = "Limit"
	if winner ~= nil then
		finalWinner = winner
		finalReason = reason or "Wipe"
	else
		local hpA, hpB = totalHp(sim, "A"), totalHp(sim, "B")
		if hpA > hpB then
			finalWinner = "A"
		elseif hpB > hpA then
			finalWinner = "B"
		end
	end

	emit(sim, CombatLog.End(sim.tick, finalWinner, finalReason))
	return {
		seed = setup.seed,
		units = infos,
		events = sim.events,
		winner = finalWinner,
		reason = finalReason,
		endTick = sim.tick,
		checksum = CombatLog.Checksum(setup.seed, infos, sim.events),
	}
end

return CombatSimulator
