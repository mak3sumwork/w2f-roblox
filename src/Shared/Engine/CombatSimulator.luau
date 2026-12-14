--!strict
-- Simulate(setup) -> CombatLog. A pure function: same setup + seed = same log, nothing outside is touched.
--
-- Each tick has three phases:
--   expire:  statuses and shields that ran out are removed.
--   act:     every living unit, in ascending id, only DECLARES what it does (cast, attack or move).
--   resolve: timers (mana regeneration, pulses), damage over time, then the declarations in ascending id: mana,
--            effects, damage, statuses; then mana from the damage taken this tick, then team rallies. Units that
--            reach 0 Health this tick still finish their declared action; deaths are processed together at the end
--            of the tick (with their hooks: takedowns, last ally standing), so unit id never decides who gets the
--            last hit in.
--
-- Before tick 1 every unit collects its mods (items, traits, row auras: Engine/Mods) and bakes them into its stats.

local Ability = require("./Ability")
local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Control = require("./Control")
local Damage = require("./Damage")
local Fixed = require("./Fixed")
local Hex = require("./Hex")
local Items = require("./Items")
local Mods = require("./Mods")
local Rng = require("./Rng")
local Statuses = require("./Statuses")
local Targeting = require("./Targeting")
local Traits = require("./Traits")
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

local SIDES: { Types.Side } = { "A", "B" }
local invention: (sim: Types.Sim) -> ()
local FOREVER = Config.HARD_LIMIT_TICK + 1

local function key(x: number, y: number): number
	return y * Hex.WIDTH + x
end

-- Returns each fighter's roster unit id (Placement.unit) and items, by fight unit id.
local function buildUnits(setup: Types.Setup, sim: Types.Sim): ({ [number]: number }, { [number]: { number } })
	local refs: { [number]: number } = {}
	local items: { [number]: { number } } = {}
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
			if p.unit ~= nil then
				refs[unit.id] = p.unit
			end
			if p.bonusHealth ~= nil and p.bonusHealth > 0 then
				Mods.Add(unit.mods, { health = p.bonusHealth })
			end
			if p.items ~= nil and #p.items > 0 then
				local catalog = setup.items
				assert(catalog ~= nil, `{where}: carries items but the setup has no item data`)
				for _, id in p.items do
					assert(catalog[id] ~= nil, `{where}: unknown item {id}`)
				end
				items[unit.id] = table.clone(p.items)
			end
		end
	end
	place(setup.boardA, "A")
	place(setup.boardB, "B")
	return refs, items
end

local function emit(sim: Types.Sim, event: Types.Event)
	table.insert(sim.events, event)
end

-- A downed unit (waiting to revive) still counts: its side has not lost it yet.
local function countAlive(sim: Types.Sim): (number, number)
	local a, b = 0, 0
	for _, u in ipairs(sim.units) do
		if u.hp > 0 or (u.reviveAt ~= nil and not u.dead) then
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

-- 1 in regulation, OVERTIME_MULTIPLIER in overtime.
local function speedFactor(sim: Types.Sim): number
	return if sim.overtime then Config.OVERTIME_MULTIPLIER else 1
end

-- Regulation is over: attack speed, movement and mana regeneration run faster from now on. Attack and move timers
-- that are already running are shortened to match, so the change is felt at once. Casts keep their length.
local function enterOvertime(sim: Types.Sim)
	sim.overtime = true
	for _, u in ipairs(sim.units) do
		u.attackReady = sim.tick + math.max(0, u.attackReady - sim.tick) // Config.OVERTIME_MULTIPLIER
		u.moveUntil = sim.tick + math.max(0, u.moveUntil - sim.tick) // Config.OVERTIME_MULTIPLIER
	end
	emit(sim, CombatLog.Overtime(sim.tick))
end

-- Presentation only: ticks a projectile flies (0 for melee), at PROJECTILE_SPEED_MILLI thousandths of a hex per second.
local function flightTicks(sim: Types.Sim, u: Types.Unit, distance: number): number
	if u.range < 2 then
		return 0
	end
	local hexMilli = math.max(1, distance) * Fixed.TICKS_PER_SECOND * 1000
	local ticks = (hexMilli + Config.PROJECTILE_SPEED_MILLI - 1) // Config.PROJECTILE_SPEED_MILLI
	return math.max(1, ticks // speedFactor(sim))
end

local function emitStatus(
	sim: Types.Sim,
	source: Types.Unit,
	target: Types.Unit,
	kind: Types.StatusKind,
	amount: number,
	duration: number
)
	emit(sim, CombatLog.Status(sim.tick, source.id, target.id, kind, duration, amount))
end

-- A champion with a pilot seat takes the ally on the hex directly behind it (toward its own side; the straight-behind hex
-- of the two first, ties: lower column): the pilot leaves the fight, the champion gains a share of the pilot's max
-- Health and the bonus of the pilot's first listed class, at the pilot's star.
local PILOT_BONUS: { [string]: (u: Types.Unit, value: number) -> () } = {
	omnivamp = function(u, v)
		Mods.Add(u.mods, { omnivamp = v })
	end,
	damageAmp = function(u, v)
		Mods.Add(u.mods, { damageAmp = v })
	end,
	critChance = function(u, v)
		u.critChance += v
	end,
	manaRegen = function(u, v)
		u.manaRegen += v
	end,
	attackDamagePercent = function(u, v)
		u.ad = Fixed.PercentOf(u.ad, 100 + v)
	end,
}
CombatSimulator.PILOT_BONUS = PILOT_BONUS

local function boardPilot(sim: Types.Sim, u: Types.Unit)
	local def = u.def.pilot
	if def == nil or not Mods.Has(u.mods, "pilotSeat") then
		return
	end
	local backRow = if u.side == "A" then u.y - 1 else u.y + 1
	local seats: { Hex.Pos } = {}
	for _, n in Hex.Neighbors(u.x, u.y) do
		if n.y == backRow then
			table.insert(seats, n)
		end
	end
	table.sort(seats, function(a, b)
		local da, db = math.abs(a.x - u.x), math.abs(b.x - u.x)
		if da ~= db then
			return da < db
		end
		return a.x < b.x
	end)
	for _, seat in seats do
		local id = sim.grid[key(seat.x, seat.y)]
		local pilot = if id then sim.units[id] else nil
		if pilot and pilot.side == u.side and pilot.def.pilot == nil then
			Ability.TakeOut(sim, pilot, math.huge, "Pilot")
			u.pilot = pilot.id
			emit(sim, CombatLog.Passive(sim.tick, u.id, "Pilot"))
			local added = Fixed.PercentOf(pilot.maxHp, def.healthPercent)
			u.maxHp += added
			u.hp = u.maxHp
			sim.teamMaxHp[u.side] += added
			for _, trait in pilot.traits do
				local bonus = def.classes[trait]
				if bonus then
					local names: { string } = {}
					for name in bonus do
						table.insert(names, name)
					end
					table.sort(names)
					for _, name in names do
						PILOT_BONUS[name](u, bonus[name][pilot.star])
					end
					break
				end
			end
			return
		end
	end
end

-- Fickle Heart's bonuses, rolled per unit from the fight's seed (stream "fickle<id>").
local FICKLE: { { name: string, apply: (u: Types.Unit) -> () } } = {
	{
		name = "+30% AD",
		apply = function(u)
			u.ad = Fixed.PercentOf(u.ad, 130)
		end,
	},
	{
		name = "+30 AP",
		apply = function(u)
			u.ap += 30
		end,
	},
	{
		name = "+30% Attack Speed",
		apply = function(u)
			u.attackSpeedBonus += 30
		end,
	},
	{
		name = "+25% max Health",
		apply = function(u)
			u.maxHp = Fixed.PercentOf(u.maxHp, 125)
			u.hp = u.maxHp
		end,
	},
	{
		name = "20% Omnivamp",
		apply = function(u)
			Mods.Add(u.mods, { omnivamp = 20 })
		end,
	},
	{
		name = "+40 Armor and MR",
		apply = function(u)
			u.armor += 40
			u.mr += 40
		end,
	},
}

-- Items that act once at the start: Fickle Heart rolls its bonus, Sanctuary Stone blesses the starting hex.
local function fightStartItems(setup: Types.Setup, sim: Types.Sim, u: Types.Unit)
	local startMana = Mods.Get(u.mods, "startManaPercent")
	if startMana > 0 and u.manaMax > 0 then
		u.mana = math.max(u.mana, Fixed.PercentOf(u.manaMax, startMana))
	end
	local hidden = Mods.Get(u.mods, "startUntargetableTicks")
	if hidden > 0 then
		Statuses.Apply(u, "Untargetable", 0, hidden, u.id, "veil")
		emitStatus(sim, u, u, "Untargetable", 0, hidden)
		u.flags.ambush = true
	end
	if Mods.Has(u.mods, "fickle") then
		local before = u.maxHp
		local roll = FICKLE[Rng.new(setup.seed):Stream(`fickle{u.id}`):Below(#FICKLE) + 1]
		roll.apply(u)
		sim.teamMaxHp[u.side] += u.maxHp - before
		emit(sim, CombatLog.Passive(sim.tick, u.id, `Fickle: {roll.name}`))
	end
	local ticks = Mods.Get(u.mods, "sanctuaryTicks")
	if ticks > 0 then
		table.insert(sim.sanctuaries, {
			x = u.x,
			y = u.y,
			side = u.side,
			source = u.id,
			expires = ticks,
			reduction = Mods.Get(u.mods, "sanctuaryReduction"),
			heal = Mods.Get(u.mods, "sanctuaryHeal"),
		})
		emit(sim, CombatLog.Zone(sim.tick, u.id, u.x, u.y, 1, ticks))
	end
end

-- Origins and special units at the start (after the bake): Selini's AD / AP from the side's path, the Soul Zone's mana tax
-- on enemies, plants' extra Health, health per player level, permanent crowd-control immunity.
local function fightStartOrigins(setup: Types.Setup, sim: Types.Sim)
	local sides = setup.sides or {}
	local tax = { A = 0, B = 0 }
	for _, u in ipairs(sim.units) do
		local m = u.mods
		local context: Types.SideContext? = sides[u.side]
		tax[u.side] = math.max(tax[u.side], Mods.Get(m, "enemyManaTax"))
		local base = Mods.Get(m, "seliniBase")
		if base > 0 then
			local percent = base
			if context and context.seliniPath == "Enlightenment" then
				percent += Mods.Get(m, "seliniPerLevel") * context.level
			elseif context and context.seliniPath == "Prosperity" then
				percent += Mods.Get(m, "seliniPerGoldTenths") * context.seliniGold // 10
			end
			u.ad = Fixed.PercentOf(u.ad, 100 + percent)
			u.ap += percent
		end
		local plantHealth = Mods.Get(m, "plantHealthPercent")
		local perLevel = Mods.Get(m, "healthPerLevel")
		local grow = (if u.plant then plantHealth else 0) + (if context then perLevel * context.level else 0)
		if grow > 0 then
			local before = u.maxHp
			u.maxHp = Fixed.PercentOf(u.maxHp, 100 + grow)
			u.hp = u.maxHp
			if not u.plant then
				sim.teamMaxHp[u.side] += u.maxHp - before
			end
		end
		if Mods.Has(m, "startCcImmune") then
			Statuses.Apply(u, "CcImmune", 0, FOREVER, u.id, "startCcImmune")
		end
	end
	for _, u in ipairs(sim.units) do
		local t = if u.side == "A" then tax.B else tax.A
		if t > 0 and u.manaMax > 0 then
			u.manaMax += t
		end
	end
end

-- Before tick 1: items, traits and row auras become mods, then every unit bakes them into its stats.
-- Returns each side's traits.
local function prepare(
	setup: Types.Setup,
	sim: Types.Sim,
	items: { [number]: { number } }
): { A: { Types.TraitCount }, B: { Types.TraitCount } }
	for _, u in ipairs(sim.units) do
		local carried: { number } = items[u.id] or {}
		for _, id in carried do
			Mods.Add(u.mods, Items.Mods((setup.items :: { [number]: Types.ItemDef })[id]))
		end
	end
	-- Emblems give their trait (Items carry it in `trait`), once per unit.
	for _, u in ipairs(sim.units) do
		local carried: { number } = items[u.id] or {}
		for _, id in carried do
			local trait = (setup.items :: { [number]: Types.ItemDef })[id].trait
			if trait and not table.find(u.traits, trait) then
				table.insert(u.traits, trait)
			end
		end
	end
	local traits = { A = {}, B = {} }
	if setup.traits then
		for _, side in SIDES do
			local mine: { Types.Unit } = {}
			for _, u in ipairs(sim.units) do
				if u.side == side then
					table.insert(mine, u)
				end
			end
			traits[side] = Traits.Apply(mine, setup.traits)
		end
	end
	-- Side-wide mods (signed combat contracts): every unit of that side.
	for _, u in ipairs(sim.units) do
		local context: Types.SideContext? = if setup.sides then setup.sides[u.side] else nil
		if context and context.teamMods then
			Mods.Add(u.mods, context.teamMods)
		end
	end
	-- Row auras: every ally that starts in the holder's row (the holder too).
	for _, holder in ipairs(sim.units) do
		local aura: Mods.Mods = {}
		local regen, mr = Mods.Get(holder.mods, "rowManaRegen"), Mods.Get(holder.mods, "rowMagicResist")
		if regen > 0 then
			aura.manaRegen = regen
		end
		if mr > 0 then
			aura.magicResist = mr
		end
		if next(aura) ~= nil then
			for _, ally in ipairs(sim.units) do
				if ally.side == holder.side and ally.startRow == holder.startRow then
					Mods.Add(ally.mods, aura)
				end
			end
		end
		-- Column aura (Star Map): every ally that starts in the holder's column (the holder too).
		local column = Mods.Get(holder.mods, "columnAmp")
		if column > 0 then
			for _, ally in ipairs(sim.units) do
				if ally.side == holder.side and ally.x == holder.x then
					Mods.Add(ally.mods, { damageAmp = column })
				end
			end
		end
	end
	for _, u in ipairs(sim.units) do
		Unit.Bake(u)
		if not u.plant then
			sim.teamMaxHp[u.side] += u.maxHp
		end
		local early = Mods.Get(u.mods, "earlyResist")
		if early > 0 then
			local untilTick = Mods.Get(u.mods, "earlyResistTicks")
			Statuses.Apply(u, "Armor", early, untilTick, u.id, "earlyResist")
			Statuses.Apply(u, "MagicResist", early, untilTick, u.id, "earlyResist")
			emitStatus(sim, u, u, "Armor", early, untilTick)
			emitStatus(sim, u, u, "MagicResist", early, untilTick)
		end
		local shell = Mods.Get(u.mods, "startShieldPercent")
		if shell > 0 then
			local amount = Fixed.PercentOf(u.maxHp, shell)
			Damage.GrantShield(
				sim,
				u,
				u,
				amount,
				Config.HARD_LIMIT_TICK + 1,
				{ key = "shell", cap = amount, raw = true }
			)
		end
	end
	for _, u in ipairs(sim.units) do
		boardPilot(sim, u)
	end
	for _, u in ipairs(sim.units) do
		fightStartItems(setup, sim, u)
	end
	fightStartOrigins(setup, sim)
	-- Hexagon: which modules each side's Invention fires, and how often.
	local hexagon = if setup.traits then setup.traits.Hexagon else nil
	if hexagon and hexagon.modules and setup.sides then
		for _, side in SIDES do
			local context: Types.SideContext? = setup.sides[side]
			local fires = 0
			for _, u in ipairs(sim.units) do
				if u.side == side then
					fires = math.max(fires, Mods.Get(u.mods, "inventionFires"))
				end
			end
			if context and fires > 0 and #context.modules > 0 then
				local modules: { Types.ModuleDef } = {}
				for _, id in context.modules do
					for _, m in hexagon.modules do
						if m.id == id then
							table.insert(modules, m)
						end
					end
				end
				sim.inventions = sim.inventions or {}
				local plans = sim.inventions :: { [string]: Types.Invention }
				plans[side] = { fires = fires, modules = modules }
				local x = if side == "A" then Hex.WIDTH - 1 else 0
				local y = if side == "A" then 0 else Hex.HEIGHT - 1
				emit(sim, CombatLog.Zone(0, 0, x, y, 0, Config.INVENTION_TICKS))
			end
		end
	end
	return traits
end

-- Mods adjacentAllyResist: Armor and Magic Resist per adjacent living ally (up to adjacentAllyMax), as one status that
-- follows the board every tick.
local function adjacentAllies(sim: Types.Sim, u: Types.Unit)
	local per = Mods.Get(u.mods, "adjacentAllyResist")
	if per <= 0 then
		return
	end
	local count = 0
	for _, ally in ipairs(sim.units) do
		if ally ~= u and ally.side == u.side and Unit.InFight(ally) and Hex.Distance(u.x, u.y, ally.x, ally.y) == 1 then
			count += 1
		end
	end
	local bonus = math.min(count, Mods.Get(u.mods, "adjacentAllyMax")) * per
	if bonus ~= u.adjacentBonus then
		u.adjacentBonus = bonus
		local forever = Config.HARD_LIMIT_TICK + 1
		Statuses.Apply(u, "Armor", bonus, forever, u.id, "adjacentAllies")
		Statuses.Apply(u, "MagicResist", bonus, forever, u.id, "adjacentAllies")
		emit(sim, CombatLog.Status(sim.tick, u.id, u.id, "Armor", forever - sim.tick, bonus))
		emit(sim, CombatLog.Status(sim.tick, u.id, u.id, "MagicResist", forever - sim.tick, bonus))
	end
end

local function expirePhase(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if u.hp > 0 then
			for _, st in u.statuses do
				if st.kind == "HealthPercent" and st.expires <= sim.tick then
					Ability.ShrinkMaxHealth(sim, u, st)
				end
			end
			Statuses.Expire(u, sim.tick)
			Damage.ExpireShields(sim, u)
			if u.outUntil == nil then
				adjacentAllies(sim, u)
			end
		end
	end
end

local function actPhase(sim: Types.Sim): { Declaration }
	local declarations: { Declaration } = {}
	local overtime = sim.overtime
	local tick = sim.tick

	local function isBlocked(x: number, y: number): boolean
		return sim.grid[key(x, y)] ~= nil
	end

	for _, u in ipairs(sim.units) do
		if
			Unit.InFight(u)
			and tick >= u.castUntil
			and tick >= u.moveUntil
			and Unit.CanAct(u)
			and not Mods.Has(u.mods, "noAttack")
		then
			local target = if u.target then sim.units[u.target] else nil
			local taunt = Statuses.First(u, "Taunt")
			local taunter = if taunt then sim.units[taunt.source] else nil
			if taunter == nil then
				-- An adjacent enemy that taunts its neighbours (Stonebark), lowest id.
				for _, e in ipairs(sim.units) do
					if
						e.side ~= u.side
						and Mods.Has(e.mods, "tauntAdjacent")
						and Targeting.CanBeTargeted(e)
						and Hex.Distance(u.x, u.y, e.x, e.y) == 1
					then
						taunter = e
						break
					end
				end
			end
			if taunter and Targeting.CanBeTargeted(taunter) then
				target = taunter
				u.target = taunter.id
			elseif target == nil or not Targeting.CanBeTargeted(target) then
				target = Targeting.Nearest(sim, u)
				u.target = if target then target.id else nil
			elseif Hex.Distance(u.x, u.y, target.x, target.y) > u.range then
				-- Out of reach: switch to an enemy that is in range, if there is one (C++ ClosestEnemyInRange).
				local nearby = Targeting.NearestInRange(sim, u)
				if nearby then
					target = nearby
					u.target = nearby.id
				end
			end
			if target then
				local distance = Hex.Distance(u.x, u.y, target.x, target.y)
				local ability = u.ability
				if ability and u.manaMax > 0 and u.mana >= u.manaMax and Ability.CanCast(sim, u, ability) then
					table.insert(declarations, { kind = "cast", unit = u })
				elseif distance <= u.range then
					if tick >= u.attackReady then
						u.attackReady = tick + Unit.AttackInterval(u, overtime)
						table.insert(declarations, {
							kind = "attack",
							unit = u,
							target = target,
							windup = Config.ATTACK_WINDUP_TICKS // speedFactor(sim),
							flight = flightTicks(sim, u, distance),
						})
					end
				elseif Unit.CanMove(u) and tick >= u.pathRetry then
					local path = Hex.Path(u.x, u.y, target.x, target.y, isBlocked)
					if path and #path >= 1 then
						table.insert(declarations, { kind = "move", unit = u, toX = path[1].x, toY = path[1].y })
					else
						u.pathRetry = tick + Config.REPATH_BACKOFF_TICKS
					end
				end
			end
		end
	end
	return declarations
end

-- Armed traps catch the first living enemy (lowest id) standing on their hex: root, then damage. A trap that caught
-- someone, or ran out, is gone.
local function resolveTraps(sim: Types.Sim)
	if #sim.traps == 0 then
		return
	end
	local kept: { Types.Trap } = {}
	for _, trap in sim.traps do
		local caught: Types.Unit? = nil
		if sim.tick >= trap.armAt then
			for _, u in ipairs(sim.units) do
				if u.side ~= trap.side and Unit.InFight(u) and u.x == trap.x and u.y == trap.y then
					caught = u
					break
				end
			end
		end
		if caught then
			local source = sim.units[trap.source]
			emit(sim, CombatLog.Area(sim.tick, trap.source, trap.x, trap.y, 0, "Trap"))
			Control.Apply(sim, source, caught, "Root", trap.root, `{trap.source}:trap`)
			Damage.Deal(sim, if source.hp > 0 then source else nil, caught, trap.damage, trap.damageType, "Trap")
		elseif sim.tick < trap.expires then
			table.insert(kept, trap)
		end
	end
	sim.traps = kept
end

local function resolveDots(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if Unit.InFight(u) then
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
					local source = sim.units[dot.source]
					local lost = Damage.Deal(sim, source, u, amount, dot.damageType, "DoT")
					if dot.healPercent > 0 and source.hp > 0 and lost > 0 then
						Damage.Heal(sim, source, source, Fixed.PercentOf(lost, dot.healPercent))
					end
				end
			end
		end
	end
end

-- Hexagon modules by id: what each does when the Invention fires (`m` = the module's numbers, `side` = its side).
local MODULES: { [string]: (sim: Types.Sim, side: Types.Side, m: Types.ModuleDef, anchor: Types.Unit) -> () } = {
	Overload = function(sim, side, m, anchor)
		for _, e in ipairs(sim.units) do
			if e.side ~= side and Unit.InFight(e) then
				Damage.Deal(sim, anchor, e, Fixed.PercentOf(e.maxHp, m.amount), "True", "Invention")
			end
		end
	end,
	BlastShield = function(sim, side, m, _anchor)
		for _, a in ipairs(sim.units) do
			if a.side == side and Unit.InFight(a) then
				Damage.GrantShield(sim, a, a, Fixed.PercentOf(a.maxHp, m.amount), sim.tick + (m.duration or 0))
			end
		end
	end,
	Nets = function(sim, side, m, anchor)
		local list: { Types.Unit } = {}
		for _, e in ipairs(sim.units) do
			if e.side ~= side and Unit.InFight(e) then
				table.insert(list, e)
			end
		end
		table.sort(list, function(a, b)
			if a.totalDealt ~= b.totalDealt then
				return a.totalDealt > b.totalDealt
			end
			return a.id < b.id
		end)
		for i = 1, math.min(m.count or 1, #list) do
			Control.Apply(sim, anchor, list[i], "Stun", m.duration or 0, "invention:nets")
		end
	end,
	EMP = function(sim, side, m, _anchor)
		for _, e in ipairs(sim.units) do
			if e.side ~= side and Unit.InFight(e) and e.mana > 0 then
				e.mana = math.max(0, e.mana - m.amount)
				emit(sim, CombatLog.Mana(sim.tick, e.id, e.mana))
			end
		end
	end,
	Overclock = function(sim, side, m, _anchor)
		for _, a in ipairs(sim.units) do
			if a.side == side and Unit.InFight(a) then
				Statuses.Apply(a, "AttackSpeed", m.amount, sim.tick + (m.duration or 0), a.id, "invention:overclock")
				emitStatus(sim, a, a, "AttackSpeed", m.amount, m.duration or 0)
			end
		end
	end,
	Oscillator = function(sim, side, m, _anchor)
		for _, a in ipairs(sim.units) do
			if a.side == side and a.hp > 0 then
				Mods.Add(a.mods, { healingReceived = m.amount, shieldingReceived = m.amount })
			end
		end
	end,
}
CombatSimulator.MODULES = MODULES

-- The Invention (Hexagon) fires its side's installed modules at INVENTION_TICKS, and again at twice that with
-- Mods inventionFires 2. It stands on the side's back-right hex (untargetable: only shown).
invention = function(sim: Types.Sim)
	local every = Config.INVENTION_TICKS
	if sim.tick % every ~= 0 or sim.inventions == nil then
		return
	end
	for _, side in SIDES do
		local plan = sim.inventions[side]
		if plan and sim.tick // every <= plan.fires then
			local anchor: Types.Unit? = nil
			for _, u in ipairs(sim.units) do
				if u.side == side and u.hp > 0 then
					anchor = u
					break
				end
			end
			if anchor then
				local x = if side == "A" then Hex.WIDTH - 1 else 0
				local y = if side == "A" then 0 else Hex.HEIGHT - 1
				for _, m in plan.modules do
					emit(sim, CombatLog.Area(sim.tick, anchor.id, x, y, 0, `Invention: {m.name}`))
					MODULES[m.id](sim, side :: Types.Side, m, anchor)
				end
			end
		end
	end
end

-- A banished unit comes back onto its hex (or the nearest free one) and takes what its banisher left for it: damage,
-- then an execute below a share of its max Health.
local function comeBack(sim: Types.Sim, u: Types.Unit)
	if not Ability.BringBack(sim, u, u.x, u.y) then
		return
	end
	local back = u.back
	u.back = nil
	if back == nil then
		return
	end
	local source = sim.units[back.source]
	Damage.Deal(sim, source, u, back.damage, back.damageType, "Spell")
	if u.hp > 0 and back.executeBelow > 0 and u.hp * 100 < back.executeBelow * u.maxHp then
		Damage.Execute(sim, source, u)
	end
end

-- Mana regeneration (x4 in overtime, carried in thirtieths, nothing while casting) and pulses (Mods pulseTicks).
local function resolveTimers(sim: Types.Sim)
	local factor = speedFactor(sim)
	invention(sim)
	for _, u in ipairs(sim.units) do
		if Unit.InFight(u) then
			local m = u.mods
			local regen = Mods.Get(m, "regenPercent")
			if regen > 0 and sim.tick % Fixed.TICKS_PER_SECOND == 0 then
				Damage.Heal(sim, u, u, Fixed.PercentOf(u.maxHp, regen))
			end
			local bloom = Mods.Get(m, "bloomTicks")
			if bloom > 0 and sim.tick % bloom == 0 then
				local amount = Mods.Get(m, "bloomBase") + Mods.Get(m, "bloomStep") * (sim.tick // bloom - 1)
				emit(sim, CombatLog.Passive(sim.tick, u.id, "Bloom"))
				for _, a in ipairs(sim.units) do
					if a.side == u.side and a.hp > 0 and table.find(a.traits, "Nature") then
						Statuses.Apply(a, "AttackDamage", amount, FOREVER, u.id, `{u.id}:bloom`)
						Statuses.Apply(a, "AbilityPower", amount, FOREVER, u.id, `{u.id}:bloom`)
					end
				end
			end
			local every = Mods.Get(m, "intervalCastTicks")
			local ability = u.ability
			if every > 0 and ability and sim.tick % every == 0 and Ability.CanCast(sim, u, ability) then
				Ability.Cast(sim, u, ability, Config.CAST_WINDUP_TICKS // speedFactor(sim))
			end
		end
	end
	for _, place in sim.sanctuaries do
		if sim.tick < place.expires and sim.tick % Fixed.TICKS_PER_SECOND == 0 and place.heal > 0 then
			for _, a in ipairs(sim.units) do
				if a.side == place.side and Unit.InFight(a) and Hex.Distance(place.x, place.y, a.x, a.y) <= 1 then
					Damage.Heal(sim, sim.units[place.source], a, Fixed.PercentOf(a.maxHp, place.heal))
				end
			end
		end
	end
	for _, u in ipairs(sim.units) do
		local outUntil = u.outUntil
		if outUntil and u.hp > 0 and sim.tick >= outUntil then
			comeBack(sim, u)
		end
		local surfaceAt = u.surfaceAt
		if surfaceAt and sim.tick >= surfaceAt then
			u.surfaceAt = nil
			if Unit.InFight(u) then
				emit(sim, CombatLog.Passive(sim.tick, u.id, "Surface"))
				local ticks = Mods.Get(u.mods, "diveKnockTicks")
				for _, e in ipairs(sim.units) do
					if e.side ~= u.side and Unit.InFight(e) and Hex.Distance(u.x, u.y, e.x, e.y) == 1 then
						Control.Apply(sim, u, e, "Stun", ticks, `{u.id}:surface`, true)
					end
				end
			end
		end
		if u.reviveAt ~= nil and not u.dead and sim.tick >= u.reviveAt then
			u.reviveAt = nil
			u.hp = math.max(1, Fixed.PercentOf(u.maxHp, Mods.Get(u.mods, "revivePercent")))
			emit(sim, CombatLog.Revive(sim.tick, u.id, u.hp))
		end
		if u.hp > 0 then
			if u.manaRegen > 0 then
				u.manaFraction += u.manaRegen * factor
				local gain = u.manaFraction // Fixed.TICKS_PER_SECOND
				u.manaFraction -= gain * Fixed.TICKS_PER_SECOND
				if gain > 0 and sim.tick >= u.castUntil then
					Damage.GainMana(sim, u, gain)
				end
			end
			local every = Mods.Get(u.mods, "pulseTicks")
			if every > 0 and sim.tick % every == 0 then
				local heal = Mods.Get(u.mods, "pulseHeal")
				if heal > 0 then
					Damage.Heal(sim, u, u, Fixed.PercentOf(u.maxHp, heal))
				end
				local damage = Fixed.PercentOf(u.maxHp, Mods.Get(u.mods, "pulseDamage"))
				if damage > 0 then
					for _, e in ipairs(sim.units) do
						if e.side ~= u.side and e.hp > 0 and Hex.Distance(u.x, u.y, e.x, e.y) == 1 then
							Damage.Deal(sim, u, e, damage, "Magic", "Pulse")
						end
					end
				end
			end
		end
	end
end

-- Mods attackWound: every bullet Wounds the target.
local function woundOnHit(sim: Types.Sim, attacker: Types.Unit, target: Types.Unit)
	local wound = Mods.Get(attacker.mods, "attackWound")
	if wound > 0 and target.hp > 0 then
		local duration = Mods.Get(attacker.mods, "attackWoundTicks")
		Statuses.Apply(target, "Wound", wound, sim.tick + duration, attacker.id, `{attacker.id}:attackWound`)
		emitStatus(sim, attacker, target, "Wound", wound, duration)
	end
end

local bulletLanded: (sim: Types.Sim, attacker: Types.Unit, target: Types.Unit) -> ()
local attackExtras: (sim: Types.Sim, attacker: Types.Unit, target: Types.Unit) -> ()

-- The enemies nearest `target` (not it), ties: lowest id, at most `count`.
local function nearestTo(sim: Types.Sim, side: Types.Side, target: Types.Unit, count: number): { Types.Unit }
	local list: { Types.Unit } = {}
	for _, e in ipairs(sim.units) do
		if e ~= target and e.side ~= side and Targeting.CanBeTargeted(e) then
			table.insert(list, e)
		end
	end
	table.sort(list, function(a, b)
		local da = Hex.Distance(target.x, target.y, a.x, a.y)
		local db = Hex.Distance(target.x, target.y, b.x, b.y)
		if da ~= db then
			return da < db
		end
		return a.id < b.id
	end)
	local out: { Types.Unit } = {}
	for i = 1, math.min(count, #list) do
		out[i] = list[i]
	end
	return out
end

-- On-hit effects of every bullet (the twin shot too): Wound (Mods attackWound) and Void Marks (markDetonate: at N marks
-- from this attacker they detonate for magic damage and a Wound).
bulletLanded = function(sim: Types.Sim, attacker: Types.Unit, target: Types.Unit)
	woundOnHit(sim, attacker, target)
	local m = attacker.mods
	local detonate = Mods.Get(m, "markDetonate")
	if detonate > 0 and target.hp > 0 then
		local marks = (target.marks[attacker.id] or 0) + 1
		if marks >= detonate then
			target.marks[attacker.id] = 0
			emit(sim, CombatLog.Area(sim.tick, attacker.id, target.x, target.y, 0, "Detonate"))
			Damage.Deal(sim, attacker, target, Mods.Get(m, "markDamage"), "Magic", "Detonate")
			if target.hp > 0 then
				local ticks = Mods.Get(m, "markWoundTicks")
				local wound = Mods.Get(m, "markWound")
				Statuses.Apply(target, "Wound", wound, sim.tick + ticks, attacker.id, `{attacker.id}:marks`)
				emitStatus(sim, attacker, target, "Wound", wound, ticks)
			end
		else
			target.marks[attacker.id] = marks
		end
	end
end

-- Once per attack that hit: a water jet every Nth attack (Mods jetEvery: magic damage and mana burn along the line
-- through the target) and a charged attack's chain lightning (chargedAttacks, after a cast).
attackExtras = function(sim: Types.Sim, attacker: Types.Unit, target: Types.Unit)
	local m = attacker.mods
	local jet = Mods.Get(m, "jetEvery")
	if jet > 0 and attacker.attackCount % jet == 0 and Targeting.CanBeTargeted(target) then
		local saved = attacker.target
		attacker.target = target.id
		local line = Targeting.Select(sim, attacker, { kind = "PierceLine", radius = Mods.Get(m, "jetReach") })
		attacker.target = saved
		emit(sim, CombatLog.Area(sim.tick, attacker.id, target.x, target.y, 0, "Jet"))
		local burn = Mods.Get(m, "jetManaBurn")
		for _, e in line do
			Damage.Deal(sim, attacker, e, Mods.Get(m, "jetDamage"), "Magic", "Jet")
			local lost = math.min(e.mana, burn)
			if lost > 0 and e.hp > 0 then
				e.mana -= lost
				emit(sim, CombatLog.Mana(sim.tick, e.id, e.mana))
			end
		end
	end
	local pulse = Mods.Get(m, "pulseAttackEvery")
	if pulse > 0 and attacker.attackCount % pulse == 0 then
		local radius = Mods.Get(m, "pulseAttackRadius")
		emit(sim, CombatLog.Area(sim.tick, attacker.id, attacker.x, attacker.y, radius, "Pulse"))
		for _, e in ipairs(sim.units) do
			if
				e.side ~= attacker.side
				and Targeting.CanBeTargeted(e)
				and Hex.Distance(attacker.x, attacker.y, e.x, e.y) <= radius
			then
				Damage.Deal(sim, attacker, e, Mods.Get(m, "pulseAttackDamage"), "Magic", "Pulse")
			end
		end
	end
	if attacker.charges > 0 then
		attacker.charges -= 1
		for _, e in nearestTo(sim, attacker.side, target, Mods.Get(m, "chainCount")) do
			Damage.Deal(sim, attacker, e, Mods.Get(m, "chainDamage"), "Magic", "Chain")
		end
	end
end

local function resolveAttack(sim: Types.Sim, d: Declaration)
	local attacker = d.unit
	local target = d.target :: Types.Unit
	if not Unit.InFight(target) or attacker.outUntil ~= nil then
		return
	end
	local m = attacker.mods
	local crit = sim.rng:Chance(attacker.critChance) and Unit.Critable(target)
	local ambush = attacker.flags.ambush and not Statuses.Has(attacker, "Untargetable")
	if ambush then
		attacker.flags.ambush = false
		crit = Unit.Critable(target)
	end
	local miss = Statuses.Has(attacker, "Blind")
	if not miss and Mods.Has(target.mods, "dodgeFirst") and not target.dodged[attacker.id] then
		target.dodged[attacker.id] = true -- the first attack of each enemy slips off
		miss = true
	end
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
	attacker.attackCount += 1
	local rocketAfter = Mods.Get(m, "rocketAfter")
	local rockets = rocketAfter > 0 and attacker.attackCount > rocketAfter
	-- Same-target streak (Mods sameTargetDamage): +X% per previous attack in a row on this target.
	local streakMax = Mods.Get(m, "sameTargetMax")
	if streakMax > 0 then
		if attacker.streakTarget == target.id then
			attacker.streakCount = math.min(attacker.streakCount + 1, streakMax)
		else
			attacker.streakTarget = target.id
			attacker.streakCount = 0
		end
	end
	if rockets and not miss then
		-- Rockets replace the bullet: each picks a random targetable enemy and rolls its own crit.
		for _ = 1, Mods.Get(m, "rocketCount") do
			local enemies: { Types.Unit } = {}
			for _, e in ipairs(sim.units) do
				if e.side ~= attacker.side and Targeting.CanBeTargeted(e) then
					table.insert(enemies, e)
				end
			end
			if #enemies == 0 then
				break
			end
			local victim = enemies[sim.rng:Below(#enemies) + 1]
			local rocketCrit = sim.rng:Chance(attacker.critChance) and Unit.Critable(victim)
			local damage = Mods.Get(m, "rocketDamage")
			Damage.Deal(
				sim,
				attacker,
				victim,
				if rocketCrit then Unit.CritAmount(attacker, damage) else damage,
				"Physical",
				"Rocket",
				rocketCrit
			)
		end
	elseif not miss then
		local amount =
			Fixed.PercentOf(Unit.AttackDamage(attacker), 100 + attacker.streakCount * Mods.Get(m, "sameTargetDamage"))
		if crit then
			amount = Unit.CritAmount(attacker, amount)
			if ambush then
				amount = Fixed.PercentOf(amount, 100 + Mods.Get(m, "ambushCritBonus"))
			end
		end
		Damage.Deal(sim, attacker, target, amount, "Physical", "Attack", crit)
		bulletLanded(sim, attacker, target)
		-- Twin shot: every Nth attack a second bullet hits the same target for a share of the first one.
		local every = Mods.Get(m, "twinShotEvery")
		if every > 0 and attacker.attackCount % every == 0 and target.hp > 0 then
			local twin = Fixed.PercentOf(amount, Mods.Get(m, "twinShotDamage"))
			Damage.Deal(sim, attacker, target, twin, "Physical", "TwinShot", crit)
			bulletLanded(sim, attacker, target)
		end
		attackExtras(sim, attacker, target)
		local cleave = Mods.Get(m, "cleave")
		if cleave > 0 then
			for _, e in ipairs(sim.units) do
				if
					e ~= target
					and e.side ~= attacker.side
					and Targeting.CanBeTargeted(e)
					and Hex.Distance(target.x, target.y, e.x, e.y) == 1
				then
					Damage.Deal(sim, attacker, e, Fixed.PercentOf(amount, cleave), "Physical", "Cleave")
				end
			end
		end
		-- Splash: every Nth attack also hits the targetable enemy nearest the target (ties: lowest id).
		local splashEvery = Mods.Get(m, "splashEvery")
		if splashEvery > 0 and attacker.attackCount % splashEvery == 0 then
			local near: Types.Unit? = nil
			local nearDist = math.huge
			for _, e in ipairs(sim.units) do
				if e ~= target and e.side ~= attacker.side and Targeting.CanBeTargeted(e) then
					local dist = Hex.Distance(target.x, target.y, e.x, e.y)
					if dist < nearDist then
						near = e
						nearDist = dist
					end
				end
			end
			if near then
				local splash = Fixed.PercentOf(Unit.AttackDamage(attacker), Mods.Get(m, "splashDamage"))
				Damage.Deal(sim, attacker, near, splash, "Physical", "Splash")
			end
		end
	end
	local stacksMax = Mods.Get(m, "attackStacksMax")
	if stacksMax > 0 then
		attacker.attackStacks = math.min(attacker.attackStacks + 1, stacksMax)
	end
	if rocketAfter > 0 and attacker.attackCount == rocketAfter then
		emit(sim, CombatLog.Passive(sim.tick, attacker.id, "Rockets"))
	end
	local refill = Mods.Get(m, "attackShieldPercent")
	if refill > 0 then
		local cap = Fixed.PercentOf(attacker.maxHp, Mods.Get(m, "startShieldPercent"))
		Damage.GrantShield(
			sim,
			attacker,
			attacker,
			Fixed.PercentOf(attacker.maxHp, refill),
			Config.HARD_LIMIT_TICK + 1,
			{ key = "shell", cap = cap, raw = true }
		)
	end
	Statuses.CountAttack(attacker)
	Damage.GainMana(sim, attacker, Config.ATTACK_MANA)
	local castEvery = Mods.Get(m, "attackCastEvery")
	local ability = attacker.ability
	if
		castEvery > 0
		and ability
		and attacker.attackCount % castEvery == 0
		and Ability.CanCast(sim, attacker, ability)
	then
		Ability.Cast(sim, attacker, ability, 0)
	end
end

local function resolveMove(sim: Types.Sim, d: Declaration)
	local u = d.unit
	local toX, toY = d.toX :: number, d.toY :: number
	-- Taken, or the unit was displaced (swap, throw, knock-back) or left the fight since it declared the step.
	if sim.grid[key(toX, toY)] ~= nil or not Unit.InFight(u) or Hex.Distance(u.x, u.y, toX, toY) ~= 1 then
		return
	end
	local duration = Unit.MoveTicks(sim.overtime)
	sim.grid[key(u.x, u.y)] = nil
	emit(sim, CombatLog.Move(sim.tick, u.id, u.x, u.y, toX, toY, duration))
	u.x, u.y = toX, toY
	sim.grid[key(toX, toY)] = u.id
	u.moveUntil = sim.tick + duration
end

local function resolveCast(sim: Types.Sim, d: Declaration)
	local u = d.unit
	if u.outUntil ~= nil then
		return -- banished since it declared the cast (it keeps its mana)
	end
	local ability = u.ability :: Types.Ability
	u.mana = 0
	emit(sim, CombatLog.Mana(sim.tick, u.id, 0))
	u.castUntil = sim.tick + ability.castTicks
	u.attackReady = math.max(u.attackReady, sim.tick) + ability.castTicks -- the attack timer pauses during the cast
	local m = u.mods
	local strength = 100
	local book = Mods.Get(m, "bookEvery")
	if book > 0 and (u.casts + 1) % book == 0 then
		strength = 200 -- written in the Book: double power
		emit(sim, CombatLog.Passive(sim.tick, u.id, "Book"))
	end
	Ability.Cast(sim, u, ability, Config.CAST_WINDUP_TICKS // speedFactor(sim), strength)
	u.spellBonus = 0
	u.charges = math.max(u.charges, Mods.Get(m, "chargedAttacks"))
	-- Mana share: the caster and its adjacent ally closest to casting.
	local share = Mods.Get(m, "castManaShare")
	if share > 0 then
		Damage.GainMana(sim, u, share)
		local best: Types.Unit? = nil
		local bestShare = -1
		for _, a in ipairs(sim.units) do
			if
				a ~= u
				and a.side == u.side
				and Unit.InFight(a)
				and a.manaMax > 0
				and Hex.Distance(u.x, u.y, a.x, a.y) == 1
			then
				local fill = a.mana * 1000 // a.manaMax
				if a.mana < a.manaMax and fill > bestShare then
					best = a
					bestShare = fill
				end
			end
		end
		if best then
			Damage.GainMana(sim, best, share)
		end
	end
	-- Echo cast: the same cast again later, weaker.
	local echoTicks = Mods.Get(m, "echoCastTicks")
	if echoTicks > 0 then
		local name, effects = Ability.Phase(ability, u.casts)
		table.insert(sim.recasts, {
			at = sim.tick + echoTicks,
			unit = u,
			ability = ability,
			strength = Mods.Get(m, "echoCastStrength"),
			name = name,
			effects = effects,
		})
	end
end

-- A side lost another rallyStep percent of its starting Health: every living unit that rallies heals and gains mana,
-- and with a smite every living enemy takes a share of its own max Health as true damage (once per rally).
local function rally(sim: Types.Sim, side: Types.Side)
	emit(sim, CombatLog.Rally(sim.tick, side, sim.rallies[side]))
	local smite, smiter = 0, nil :: Types.Unit?
	for _, u in ipairs(sim.units) do
		if u.side == side and u.hp > 0 then
			local heal = Mods.Get(u.mods, "rallyHeal")
			if heal > 0 then
				Damage.Heal(sim, u, u, Fixed.PercentOf(u.maxHp, heal))
			end
			Damage.GainMana(sim, u, Mods.Get(u.mods, "rallyMana") + Mods.Get(u.mods, "rallyManaBonus"))
			local recast = Mods.Get(u.mods, "rallyRecast")
			local ability = u.ability
			if recast > 0 and ability and Ability.CanCast(sim, u, ability) then
				Ability.Cast(sim, u, ability, Config.CAST_WINDUP_TICKS // speedFactor(sim), recast)
			end
			if Mods.Get(u.mods, "rallySmite") > smite then
				smite = Mods.Get(u.mods, "rallySmite")
				smiter = u
			end
		end
	end
	if smiter then
		for _, e in ipairs(sim.units) do
			if e.side ~= side and e.hp > 0 then
				Damage.Deal(sim, smiter, e, Fixed.PercentOf(e.maxHp, smite), "True", "Rally")
			end
		end
	end
end

local function checkRallies(sim: Types.Sim)
	for _, side in SIDES do
		local step, cap, current = 0, 0, 0
		for _, u in ipairs(sim.units) do
			if u.side == side and u.hp > 0 then
				step = math.max(step, Mods.Get(u.mods, "rallyStep"))
				cap = math.max(cap, Mods.Get(u.mods, "rallyMax"))
				if not u.plant and not u.summon then
					current += u.hp
				end
			end
		end
		local max = sim.teamMaxHp[side]
		if step > 0 and max > 0 then
			local lost = math.max(0, max - current)
			local steps = math.min(cap, (lost * 100) // (max * step))
			while sim.rallies[side] < steps do
				sim.rallies[side] += 1
				rally(sim, side :: Types.Side)
			end
		end
	end
end

-- A DoT that jumps starts again, fresh, on the living ally of the dead holder nearest to it (ties: lowest id).
local function jumpDots(sim: Types.Sim, holder: Types.Unit)
	for _, dot in holder.dots do
		if dot.jumps then
			local best: Types.Unit? = nil
			local bestDist = math.huge
			for _, u in ipairs(sim.units) do
				if u.side == holder.side and Unit.InFight(u) then
					local d = Hex.Distance(holder.x, holder.y, u.x, u.y)
					if d < bestDist then
						best = u
						bestDist = d
					end
				end
			end
			if best then
				Ability.StartDot(
					sim,
					sim.units[dot.source],
					best,
					dot.key,
					dot.damageType,
					dot.total,
					dot.duration,
					dot.visual,
					true
				)
			end
		end
	end
end

-- A unit that dies under a DoT with convertPercent rises for the DoT's side as a Thrall on its hex: that share of its
-- max Health, its own attack and stats, no ability (the first such DoT counts).
local function raiseThrall(sim: Types.Sim, u: Types.Unit)
	for _, dot in u.dots do
		if dot.convertPercent > 0 then
			local source = sim.units[dot.source]
			if source == nil or source.side == u.side or sim.grid[key(u.x, u.y)] ~= nil then
				return
			end
			local thrall = Unit.new(#sim.units + 1, source.side, u.def, u.star, u.x, u.y)
			thrall.name = `{u.name} Thrall`
			thrall.maxHp = math.max(1, Fixed.PercentOf(u.maxHp, dot.convertPercent))
			thrall.hp = thrall.maxHp
			thrall.ad, thrall.baseAd = u.ad, u.ad
			thrall.armor, thrall.mr = u.armor, u.mr
			thrall.attackSpeedBonus = u.attackSpeedBonus
			thrall.critChance, thrall.critDamage = u.critChance, u.critDamage
			thrall.ability = nil
			thrall.mana, thrall.manaMax = 0, 0
			thrall.attackReady = sim.tick + 1
			Ability.Spawn(sim, thrall, source)
			emit(sim, CombatLog.Passive(sim.tick, thrall.id, "Thrall"))
			return
		end
	end
end

-- A piloted unit fell: its pilot ejects onto its hex, and every adjacent enemy is knocked back (one hex straight away, if
-- free) and stunned (the wreck).
local function eject(sim: Types.Sim, u: Types.Unit)
	local pilotId = u.pilot
	local def = u.def.pilot
	if pilotId == nil or def == nil then
		return
	end
	u.pilot = nil
	local pilot = sim.units[pilotId]
	if pilot.hp <= 0 or pilot.outUntil == nil or not Ability.BringBack(sim, pilot, u.x, u.y) then
		return
	end
	emit(sim, CombatLog.Passive(sim.tick, u.id, "Wreck"))
	for _, e in ipairs(sim.units) do
		if e.side ~= u.side and Unit.InFight(e) and Hex.Distance(u.x, u.y, e.x, e.y) == 1 then
			local away = Hex.Behind(u.x, u.y, e.x, e.y)
			local free = Hex.InBounds(away.x, away.y) and sim.grid[key(away.x, away.y)] == nil
			if free and Control.Displace(sim, u, e) then
				sim.grid[key(e.x, e.y)] = nil
				emit(sim, CombatLog.Dash(sim.tick, e.id, e.x, e.y, away.x, away.y, Config.DASH_TICKS))
				e.x, e.y = away.x, away.y
				sim.grid[key(e.x, e.y)] = e.id
			end
			Control.Apply(sim, u, e, "Stun", def.wreckStun, `{u.id}:wreck`)
		end
	end
end

-- Item hooks on a death: the killer takes retribution (Mods deathRetribution) or gets its kill reward (killMana,
-- killSpellBonus); adjacent allies with adjacentDeathAttackDamage grow for the rest of the fight.
local function deathItems(sim: Types.Sim, u: Types.Unit)
	local explosion = Mods.Get(u.mods, "deathExplosion")
	if explosion > 0 then
		local radius = Mods.Get(u.mods, "deathExplosionRadius")
		emit(sim, CombatLog.Area(sim.tick, u.id, u.x, u.y, radius, "Supernova"))
		for _, e in ipairs(sim.units) do
			if e.side ~= u.side and Unit.InFight(e) and Hex.Distance(u.x, u.y, e.x, e.y) <= radius then
				Damage.Deal(sim, u, e, Fixed.PercentOf(u.maxHp, explosion), "Magic", "Supernova")
			end
		end
	end
	local killer = if u.lastHitBy then sim.units[u.lastHitBy] else nil
	if killer and killer.side ~= u.side and killer.hp > 0 then
		local retribution = Mods.Get(u.mods, "deathRetribution")
		if retribution > 0 then
			Damage.Deal(sim, u, killer, Fixed.PercentOf(u.maxHp, retribution), "True", "Retribution")
		end
		if killer.hp > 0 and Mods.Get(killer.mods, "killMana") > 0 then
			Damage.GainMana(sim, killer, Mods.Get(killer.mods, "killMana"))
			killer.spellBonus = math.max(killer.spellBonus, Mods.Get(killer.mods, "killSpellBonus"))
		end
	end
	for _, a in ipairs(sim.units) do
		local grow = Mods.Get(a.mods, "adjacentDeathAttackDamage")
		if grow > 0 and a.side == u.side and Unit.InFight(a) and Hex.Distance(a.x, a.y, u.x, u.y) == 1 then
			local stacks = (a.stacks.adjacentDeaths or 0) + 1
			a.stacks.adjacentDeaths = stacks
			local resist = Mods.Get(a.mods, "adjacentDeathResist") * stacks
			Statuses.Apply(a, "AttackDamage", grow * stacks, FOREVER, a.id, "adjacentDeaths")
			Statuses.Apply(a, "Armor", resist, FOREVER, a.id, "adjacentDeaths")
			Statuses.Apply(a, "MagicResist", resist, FOREVER, a.id, "adjacentDeaths")
			emit(sim, CombatLog.Passive(sim.tick, a.id, "Vengeance"))
		end
	end
end

-- What special units do as they die: a stun on the nearest enemies (Mods deathStunCount), and allies that rage when a
-- Nature ally falls (natureDeathAttackSpeed).
local function lastAct(sim: Types.Sim, u: Types.Unit)
	local stuns = Mods.Get(u.mods, "deathStunCount")
	if stuns > 0 then
		local ticks = Mods.Get(u.mods, "deathStunTicks")
		for _, e in nearestTo(sim, u.side, u, stuns) do
			Control.Apply(sim, u, e, "Stun", ticks, `{u.id}:lastAct`)
		end
	end
	if table.find(u.traits, "Nature") then
		for _, a in ipairs(sim.units) do
			local rage = Mods.Get(a.mods, "natureDeathAttackSpeed")
			if rage > 0 and a ~= u and a.side == u.side and Unit.InFight(a) then
				local ticks = Mods.Get(a.mods, "natureDeathTicks")
				Statuses.Apply(a, "AttackSpeed", rage, sim.tick + ticks, a.id, "natureRage")
				emitStatus(sim, a, a, "AttackSpeed", rage, ticks)
			end
		end
	end
end

-- A unit dropped during a duel: the living winner heals a share of its max Health and keeps the AD for the fight.
local function duelLost(sim: Types.Sim, u: Types.Unit)
	for _, st in u.statuses do
		local reward = st.reward
		if st.kind == "Duel" and reward then
			local winner = sim.units[reward.unit]
			if winner and winner.hp > 0 then
				emit(sim, CombatLog.Passive(sim.tick, winner.id, "Duel won"))
				Damage.Heal(sim, winner, winner, Fixed.PercentOf(winner.maxHp, reward.healPercent))
				if reward.attackDamage > 0 then
					winner.ad += reward.attackDamage
					emit(sim, CombatLog.Steal(sim.tick, winner.id, u.id, "AttackDamage", reward.attackDamage))
				end
			end
		end
	end
end

-- One pass over the units: returns true if anyone died (a death cast can kill more, so the caller loops).
local function deathPass(sim: Types.Sim, died: { A: boolean, B: boolean }): boolean
	local any = false
	for _, u in ipairs(sim.units) do
		if u.hp <= 0 and not u.dead and u.reviveAt == nil then
			duelLost(sim, u)
			u.statuses = {}
			u.shields = {}
			if not u.revived and Mods.Get(u.mods, "revivePercent") > 0 then
				-- Down, not dead: keeps its hex, gets up after reviveTicks (resolveTimers).
				u.revived = true
				u.reviveAt = sim.tick + Mods.Get(u.mods, "reviveTicks")
				u.dots = {}
				emit(sim, CombatLog.Passive(sim.tick, u.id, "Revive"))
				continue
			end
			any = true
			u.dead = true
			if u.outUntil == nil then
				sim.grid[key(u.x, u.y)] = nil
			end
			jumpDots(sim, u)
			emit(sim, CombatLog.Death(sim.tick, u.id, u.lastHitBy or 0))
			raiseThrall(sim, u)
			u.dots = {}
			eject(sim, u)
			deathItems(sim, u)
			sim.deaths[u.side] += 1
			died[u.side] = true
			for _, e in ipairs(sim.units) do
				local at = u.recentHits[e.id]
				if at ~= nil and e.hp > 0 and sim.tick - at < Config.TAKEDOWN_TICKS then
					Damage.GainMana(sim, e, Mods.Get(e.mods, "manaOnTakedown"))
					-- Partners that gain mana on this champion's takedowns (Blade Brothers).
					for _, a in ipairs(sim.units) do
						if
							a ~= e
							and a.side == e.side
							and a.hp > 0
							and Mods.Get(a.mods, "allyTakedownFrom") == e.champion
						then
							Damage.GainMana(sim, a, Mods.Get(a.mods, "allyTakedownMana"))
						end
					end
				end
			end
			lastAct(sim, u)
			local ability = u.ability
			if ability and Mods.Has(u.mods, "castOnDeath") and Ability.CanCast(sim, u, ability) then
				Ability.Cast(sim, u, ability, 0)
			end
		end
	end
	return any
end

-- Deaths with their hooks: takedown mana for every enemy that hurt the unit in the last TAKEDOWN_TICKS, DoTs that jump,
-- casts on death (which can kill more: repeated until nobody new dies), a first death that only downs a reviving unit,
-- and the last ally standing (Mods lastStanding*, once per fight).
local function processDeaths(sim: Types.Sim)
	local died = { A = false, B = false }
	local again = true
	while again do
		again = deathPass(sim, died)
	end
	for _, side in SIDES do
		if died[side] then
			local alive, last = 0, nil :: Types.Unit?
			for _, u in ipairs(sim.units) do
				if u.side == side and u.hp > 0 then
					alive += 1
					last = u
				end
			end
			if alive == 1 and last and not last.lastStandingDone then
				local heal = Mods.Get(last.mods, "lastStandingHeal")
				local speed = Mods.Get(last.mods, "lastStandingAttackSpeed")
				if heal > 0 or speed > 0 then
					last.lastStandingDone = true
					if heal > 0 then
						Damage.Heal(sim, last, last, Fixed.PercentOf(last.maxHp, heal))
					end
					if speed > 0 then
						local forever = Config.HARD_LIMIT_TICK + 1
						Statuses.Apply(last, "AttackSpeed", speed, forever, last.id, "lastStanding")
						emitStatus(sim, last, last, "AttackSpeed", speed, forever - sim.tick)
					end
				end
			end
		end
	end
end

local function resolvePhase(sim: Types.Sim, declarations: { Declaration })
	resolveTimers(sim)
	Ability.ResolvePending(sim)
	resolveTraps(sim)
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
	Damage.ApplyDamageMana(sim)
	checkRallies(sim)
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

-- The safety net for a fight that cannot end: more surviving units, then more total Health, then a coin from the
-- fight's own random stream. Never a draw.
local function decideAtLimit(sim: Types.Sim): "A" | "B"
	local a, b = countAlive(sim)
	if a ~= b then
		return if a > b then "A" else "B"
	end
	local hpA, hpB = totalHp(sim, "A"), totalHp(sim, "B")
	if hpA ~= hpB then
		return if hpA > hpB then "A" else "B"
	end
	return if sim.rng:Below(2) == 0 then "A" else "B"
end

-- Tick 1, before anyone acts: opening leaps (Mods openingLeap), in ascending id. Each jumps behind the farthest enemy
-- (ties: lowest id) and is untargetable for a while.
local function openers(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		if Unit.InFight(u) and Mods.Has(u.mods, "openingLeap") then
			local far: Types.Unit? = nil
			local farDist = -1
			for _, e in ipairs(sim.units) do
				if e.side ~= u.side and Unit.InFight(e) then
					local d = Hex.Distance(u.x, u.y, e.x, e.y)
					if d > farDist then
						far = e
						farDist = d
					end
				end
			end
			if far then
				emit(sim, CombatLog.Passive(sim.tick, u.id, "Leap"))
				Ability.JumpBehind(sim, u, far)
				local ticks = Mods.Get(u.mods, "openingUntargetableTicks")
				Statuses.Apply(u, "Untargetable", 0, sim.tick + ticks, u.id, "openingLeap")
				emitStatus(sim, u, u, "Untargetable", 0, ticks)
			end
		end
	end
end

-- One tick: expire -> act -> resolve. (Simulate loops it; tests step a prepared fight to look inside.)
function CombatSimulator.Step(sim: Types.Sim)
	sim.tick += 1
	if sim.tick == Config.OVERTIME_TICK then
		enterOvertime(sim)
	end
	expirePhase(sim)
	if sim.tick == 1 then
		openers(sim)
	end
	resolvePhase(sim, actPhase(sim))
end

export type Prepared = {
	sim: Types.Sim,
	refs: { [number]: number },
	items: { [number]: { number } },
	traits: { A: { Types.TraitCount }, B: { Types.TraitCount } },
}

-- The fight as it stands before tick 1: units placed, mods collected and baked. (Simulate starts from this; tests
-- use it to look at baked stats.)
function CombatSimulator.Prepare(setup: Types.Setup): Prepared
	local sim: Types.Sim = {
		tick = 0,
		units = {},
		grid = {},
		rng = Rng.new(setup.seed):Stream("combat"),
		events = {},
		overtime = false,
		deaths = { A = 0, B = 0 },
		teamMaxHp = { A = 0, B = 0 },
		rallies = { A = 0, B = 0 },
		pending = {},
		defs = setup.champions,
		traps = {},
		echoes = {},
		sanctuaries = {},
		recasts = {},
	}
	local refs, items = buildUnits(setup, sim)
	local traits = prepare(setup, sim, items)
	return { sim = sim, refs = refs, items = items, traits = traits }
end

function CombatSimulator.Simulate(setup: Types.Setup): Types.CombatLog
	local prepared = CombatSimulator.Prepare(setup)
	local sim, refs, items, traits = prepared.sim, prepared.refs, prepared.items, prepared.traits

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
			unit = refs[u.id],
			items = items[u.id],
		})
	end

	local winner: ("A" | "B" | "Draw")?, reason: ("Wipe" | "Limit")? = checkEnd(sim)
	while winner == nil and sim.tick < Config.HARD_LIMIT_TICK do
		CombatSimulator.Step(sim)
		winner, reason = checkEnd(sim)
	end
	local finalWinner: "A" | "B" | "Draw" = "Draw"
	local finalReason: "Wipe" | "Limit" = "Limit"
	if winner ~= nil then
		finalWinner = winner
		finalReason = reason or "Wipe"
	else
		finalWinner = decideAtLimit(sim)
	end

	emit(sim, CombatLog.End(sim.tick, finalWinner, finalReason))
	local aliveA, aliveB = 0, 0
	for _, u in ipairs(sim.units) do
		if not u.summon and not u.plant and (u.hp > 0 or (u.reviveAt ~= nil and not u.dead)) then
			if u.side == "A" then
				aliveA += 1
			else
				aliveB += 1
			end
		end
	end
	return {
		seed = setup.seed,
		units = infos,
		events = sim.events,
		winner = finalWinner,
		reason = finalReason,
		endTick = sim.tick,
		survivors = { A = aliveA, B = aliveB },
		traits = traits,
		checksum = CombatLog.Checksum(setup.seed, infos, sim.events),
	}
end

return CombatSimulator
