--!strict
-- Event constructors, checksum and replay validation for the combat log.
-- An event's `tick` is the tick of IMPACT; the client starts animations `windup` (+ `flight`) ticks earlier.

local Fixed = require("./Fixed")
local Hex = require("./Hex")
local Types = require("./Types")

local CombatLog = {}

function CombatLog.Move(
	tick: number,
	unit: number,
	fromX: number,
	fromY: number,
	toX: number,
	toY: number,
	duration: number
): Types.Event
	return {
		t = "Move",
		tick = tick,
		unit = unit,
		fromX = fromX,
		fromY = fromY,
		toX = toX,
		toY = toY,
		duration = duration,
	}
end

function CombatLog.Attack(
	tick: number,
	unit: number,
	target: number,
	miss: boolean,
	crit: boolean,
	windup: number,
	flight: number
): Types.Event
	return {
		t = "Attack",
		tick = tick,
		unit = unit,
		target = target,
		miss = miss,
		crit = crit,
		windup = windup,
		flight = flight,
	}
end

-- amount = Health lost (after shields), absorbed = taken by shields, hp = target Health afterwards.
function CombatLog.Damage(
	tick: number,
	source: number,
	target: number,
	amount: number,
	absorbed: number,
	damageType: string,
	cause: string,
	hp: number,
	crit: boolean?
): Types.Event
	return {
		t = "Damage",
		tick = tick,
		source = source,
		target = target,
		amount = amount,
		absorbed = absorbed,
		damageType = damageType,
		cause = cause,
		hp = hp,
		crit = if crit then true else nil,
	}
end

function CombatLog.Heal(tick: number, source: number, target: number, amount: number, hp: number): Types.Event
	return { t = "Heal", tick = tick, source = source, target = target, amount = amount, hp = hp }
end

function CombatLog.Shield(tick: number, source: number, target: number, amount: number, expires: number): Types.Event
	return { t = "Shield", tick = tick, source = source, target = target, amount = amount, expires = expires }
end

function CombatLog.Status(
	tick: number,
	source: number,
	target: number,
	status: string,
	duration: number,
	amount: number
): Types.Event
	return {
		t = "Status",
		tick = tick,
		source = source,
		target = target,
		status = status,
		duration = duration,
		amount = amount,
	}
end

function CombatLog.Dot(
	tick: number,
	source: number,
	target: number,
	visual: string,
	damageType: string,
	total: number,
	duration: number
): Types.Event
	return {
		t = "Dot",
		tick = tick,
		source = source,
		target = target,
		visual = visual,
		damageType = damageType,
		total = total,
		duration = duration,
	}
end

function CombatLog.Mana(tick: number, unit: number, mana: number): Types.Event
	return { t = "Mana", tick = tick, unit = unit, mana = mana }
end

function CombatLog.SpellCast(
	tick: number,
	unit: number,
	ability: string,
	targets: { number },
	castTicks: number,
	windup: number
): Types.Event
	return {
		t = "SpellCast",
		tick = tick,
		unit = unit,
		ability = ability,
		targets = targets,
		castTicks = castTicks,
		windup = windup,
	}
end

function CombatLog.Death(tick: number, unit: number, killer: number): Types.Event
	return { t = "Death", tick = tick, unit = unit, killer = killer }
end

-- A side lost another step of its starting Health and rallied (`count` = rallies so far). Presentation only.
function CombatLog.Rally(tick: number, side: string, count: number): Types.Event
	return { t = "Rally", tick = tick, side = side, count = count }
end

-- A unit jumps from one hex to another at once (a dash, blink or leap; any distance). `duration` is presentation only.
function CombatLog.Dash(
	tick: number,
	unit: number,
	fromX: number,
	fromY: number,
	toX: number,
	toY: number,
	duration: number
): Types.Event
	return {
		t = "Dash",
		tick = tick,
		unit = unit,
		fromX = fromX,
		fromY = fromY,
		toX = toX,
		toY = toY,
		duration = duration,
	}
end

-- A downed unit (0 Health, not dead) gets up with `hp` Health.
function CombatLog.Revive(tick: number, unit: number, hp: number): Types.Event
	return { t = "Revive", tick = tick, unit = unit, hp = hp }
end

-- Presentation only: an area lands around (x, y) (a wave, a shield burst).
function CombatLog.Area(tick: number, unit: number, x: number, y: number, radius: number, name: string): Types.Event
	return { t = "Area", tick = tick, unit = unit, x = x, y = y, radius = radius, name = name }
end

-- Presentation only: a passive did something visible (`name` says what).
function CombatLog.Passive(tick: number, unit: number, name: string): Types.Event
	return { t = "Passive", tick = tick, unit = unit, name = name }
end

-- `amount` of `stat` moved from target to source for the rest of the fight.
function CombatLog.Steal(tick: number, source: number, target: number, stat: string, amount: number): Types.Event
	return { t = "Steal", tick = tick, source = source, target = target, stat = stat, amount = amount }
end

-- Two units trade hexes at once (`unit` stood on (x, y), `other` on (otherX, otherY)).
function CombatLog.Swap(
	tick: number,
	unit: number,
	x: number,
	y: number,
	other: number,
	otherX: number,
	otherY: number
): Types.Event
	return { t = "Swap", tick = tick, unit = unit, x = x, y = y, other = other, otherX = otherX, otherY = otherY }
end

-- Presentation only: `unit` laid a trap on (x, y); it arms at `arm` and is gone at `expires` (unless it catches someone first).
function CombatLog.Trap(tick: number, unit: number, x: number, y: number, arm: number, expires: number): Types.Event
	return { t = "Trap", tick = tick, unit = unit, x = x, y = y, arm = arm, expires = expires }
end

-- A permanent gain for the unit's ROSTER unit, applied by the match after the fight (`stat` = "Health").
function CombatLog.Grow(tick: number, unit: number, stat: string, amount: number): Types.Event
	return { t = "Grow", tick = tick, unit = unit, stat = stat, amount = amount }
end

-- A unit joins the fight (a summon or a Thrall): `info` is its starting state, as in the log's units.
function CombatLog.Spawn(tick: number, info: Types.UnitInfo, source: number): Types.Event
	return { t = "Spawn", tick = tick, unit = info.id, info = info, source = source }
end

-- A unit leaves the board (banished, or climbed into a pilot seat); `reason` is presentation only.
function CombatLog.Out(tick: number, unit: number, reason: string): Types.Event
	return { t = "Out", tick = tick, unit = unit, reason = reason }
end

-- A unit that was out comes back onto (x, y).
function CombatLog.Return(tick: number, unit: number, x: number, y: number): Types.Event
	return { t = "Return", tick = tick, unit = unit, x = x, y = y }
end

-- A unit's max Health changed for a while (and its Health with it).
function CombatLog.MaxHp(tick: number, unit: number, maxHp: number, hp: number): Types.Event
	return { t = "MaxHp", tick = tick, unit = unit, maxHp = maxHp, hp = hp }
end

-- Presentation only: `unit` marked a zone around (x, y) that lands at tick `lands` (a Delayed effect).
function CombatLog.Zone(tick: number, unit: number, x: number, y: number, radius: number, lands: number): Types.Event
	return { t = "Zone", tick = tick, unit = unit, x = x, y = y, radius = radius, lands = lands }
end

function CombatLog.Overtime(tick: number): Types.Event
	return { t = "Overtime", tick = tick }
end

function CombatLog.End(tick: number, winner: string, reason: string): Types.Event
	return { t = "End", tick = tick, winner = winner, reason = reason }
end

-- Canonical text of a value: tables are written in sorted-key order, so the result never depends on table order.
local function serialize(value: any, out: { string })
	local kind = type(value)
	if kind == "table" then
		local keys: { any } = {}
		for k in value do
			table.insert(keys, k)
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		table.insert(out, "{")
		for _, k in keys do
			table.insert(out, tostring(k))
			table.insert(out, "=")
			serialize(value[k], out)
			table.insert(out, ",")
		end
		table.insert(out, "}")
	elseif kind == "boolean" then
		table.insert(out, if value then "1" else "0")
	else
		table.insert(out, tostring(value))
	end
end

-- FNV-1a 32-bit over the seed, the starting units and every event.
function CombatLog.Checksum(seed: number, units: { Types.UnitInfo }, events: { Types.Event }): number
	local parts: { string } = {}
	serialize({ seed = seed, units = units, events = events }, parts)
	local text = table.concat(parts)
	local hash = 0x811C9DC5
	for i = 1, #text do
		hash = Fixed.Mul32(bit32.bxor(hash, string.byte(text, i)), 0x01000193)
	end
	return hash
end

-- Replays the log and returns every inconsistency found (empty = the log is valid).
function CombatLog.Validate(log: Types.CombatLog): { string }
	local errors: { string } = {}
	local function fail(message: string)
		if #errors < 20 then
			table.insert(errors, message)
		end
	end

	local hp: { [number]: number } = {}
	local maxHp: { [number]: number } = {}
	local side: { [number]: string } = {}
	local px: { [number]: number } = {}
	local py: { [number]: number } = {}
	local dead: { [number]: boolean } = {}
	local grid: { [number]: number } = {}
	local function key(x: number, y: number): number
		return y * Hex.WIDTH + x
	end

	local out: { [number]: boolean } = {}
	local all: { number } = {} -- every unit id: the starting ones, then the spawned ones
	local function enter(u: Types.UnitInfo, what: string)
		if hp[u.id] ~= nil then
			fail(`{what}: unit id {u.id} is already used`)
			return
		end
		table.insert(all, u.id)
		hp[u.id], maxHp[u.id], side[u.id], px[u.id], py[u.id] = u.hp, u.maxHp, u.side, u.x, u.y
		if not Hex.InBounds(u.x, u.y) then
			fail(`{what}: unit {u.id} starts out of bounds`)
		elseif grid[key(u.x, u.y)] ~= nil then
			fail(`{what}: unit {u.id} starts on an occupied hex`)
		end
		grid[key(u.x, u.y)] = u.id
	end
	for _, u in ipairs(log.units) do
		enter(u, "start")
	end

	local lastTick = 0
	local ends = 0
	for i, e in ipairs(log.events) do
		local at = `event {i} ({e.t})`
		if e.tick < lastTick then
			fail(`{at}: tick goes backwards`)
		end
		lastTick = e.tick
		if ends > 0 then
			fail(`{at}: event after End`)
		end

		if e.t == "Move" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: unknown or dead unit {e.unit}`)
			elseif px[e.unit] ~= e.fromX or py[e.unit] ~= e.fromY then
				fail(`{at}: unit {e.unit} was not on the 'from' hex`)
			elseif not Hex.InBounds(e.toX, e.toY) then
				fail(`{at}: destination out of bounds`)
			elseif Hex.Distance(e.fromX, e.fromY, e.toX, e.toY) ~= 1 then
				fail(`{at}: move is not one hex`)
			elseif grid[key(e.toX, e.toY)] ~= nil then
				fail(`{at}: destination hex is occupied`)
			else
				grid[key(e.fromX, e.fromY)] = nil
				grid[key(e.toX, e.toY)] = e.unit
				px[e.unit], py[e.unit] = e.toX, e.toY
			end
		elseif e.t == "Dash" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: unknown or dead unit {e.unit}`)
			elseif px[e.unit] ~= e.fromX or py[e.unit] ~= e.fromY then
				fail(`{at}: unit {e.unit} was not on the 'from' hex`)
			elseif not Hex.InBounds(e.toX, e.toY) then
				fail(`{at}: destination out of bounds`)
			elseif grid[key(e.toX, e.toY)] ~= nil then
				fail(`{at}: destination hex is occupied`)
			else
				grid[key(e.fromX, e.fromY)] = nil
				grid[key(e.toX, e.toY)] = e.unit
				px[e.unit], py[e.unit] = e.toX, e.toY
			end
		elseif e.t == "Swap" then
			if hp[e.unit] == nil or dead[e.unit] or hp[e.other] == nil or dead[e.other] then
				fail(`{at}: unknown or dead unit in a swap`)
			elseif px[e.unit] ~= e.x or py[e.unit] ~= e.y or px[e.other] ~= e.otherX or py[e.other] ~= e.otherY then
				fail(`{at}: the swapped units were not where the log says`)
			else
				grid[key(e.x, e.y)] = e.other
				grid[key(e.otherX, e.otherY)] = e.unit
				px[e.unit], py[e.unit], px[e.other], py[e.other] = e.otherX, e.otherY, e.x, e.y
			end
		elseif e.t == "Spawn" then
			enter(e.info, at)
		elseif e.t == "Out" then
			if hp[e.unit] == nil or dead[e.unit] or out[e.unit] then
				fail(`{at}: unit {e.unit} cannot leave`)
			else
				out[e.unit] = true
				grid[key(px[e.unit], py[e.unit])] = nil
			end
		elseif e.t == "Return" then
			if not out[e.unit] or dead[e.unit] then
				fail(`{at}: unit {e.unit} was not out`)
			elseif not Hex.InBounds(e.x, e.y) or grid[key(e.x, e.y)] ~= nil then
				fail(`{at}: unit {e.unit} comes back onto a taken or missing hex`)
			else
				out[e.unit] = nil
				grid[key(e.x, e.y)] = e.unit
				px[e.unit], py[e.unit] = e.x, e.y
			end
		elseif e.t == "MaxHp" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: unknown or dead unit {e.unit}`)
			elseif e.hp <= 0 or e.hp > e.maxHp then
				fail(`{at}: Health {e.hp} does not fit max Health {e.maxHp}`)
			else
				hp[e.unit], maxHp[e.unit] = e.hp, e.maxHp
			end
		elseif e.t == "Revive" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: unknown or dead unit {e.unit}`)
			elseif hp[e.unit] ~= 0 then
				fail(`{at}: unit {e.unit} revived with {hp[e.unit]} Health`)
			elseif e.hp <= 0 or e.hp > maxHp[e.unit] then
				fail(`{at}: revived with {e.hp} Health`)
			else
				hp[e.unit] = e.hp
			end
		elseif e.t == "Attack" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: attacker {e.unit} unknown or dead`)
			elseif hp[e.target] == nil or hp[e.target] <= 0 then
				fail(`{at}: target {e.target} unknown or already at 0 Health`)
			elseif side[e.unit] == side[e.target] then
				fail(`{at}: attack on an ally`)
			end
		elseif e.t == "Damage" then
			if hp[e.target] == nil then
				fail(`{at}: unknown target {e.target}`)
			else
				if hp[e.target] - e.amount ~= e.hp then
					fail(
						`{at}: Health {hp[e.target]} - {e.amount} should be {hp[e.target] - e.amount}, log says {e.hp}`
					)
				end
				if e.hp < 0 then
					fail(`{at}: negative Health`)
				end
				hp[e.target] = e.hp
			end
		elseif e.t == "Heal" then
			if hp[e.target] == nil then
				fail(`{at}: unknown target {e.target}`)
			else
				if hp[e.target] <= 0 then
					fail(`{at}: healing a unit at 0 Health`)
				end
				if hp[e.target] + e.amount ~= e.hp or e.hp > maxHp[e.target] then
					fail(`{at}: heal does not add up`)
				end
				hp[e.target] = e.hp
			end
		elseif e.t == "Death" then
			if hp[e.unit] == nil or dead[e.unit] then
				fail(`{at}: unknown or already dead unit {e.unit}`)
			else
				if hp[e.unit] ~= 0 then
					fail(`{at}: unit {e.unit} died with {hp[e.unit]} Health`)
				end
				dead[e.unit] = true
				if not out[e.unit] then
					grid[key(px[e.unit], py[e.unit])] = nil
				end
			end
		elseif e.t == "End" then
			ends += 1
			local alive = { A = 0, B = 0 }
			for _, id in all do
				if not dead[id] then
					alive[side[id]] += 1
				end
			end
			if e.reason == "Wipe" then
				local expected = if alive.A > 0 and alive.B == 0
					then "A"
					elseif alive.B > 0 and alive.A == 0 then "B"
					else "Draw"
				if alive.A > 0 and alive.B > 0 then
					fail(`{at}: Wipe with survivors on both sides`)
				elseif e.winner ~= expected then
					fail(`{at}: winner {e.winner}, survivors say {expected}`)
				end
			elseif e.reason == "Limit" then
				-- More survivors win, then more total Health; only a full tie is left to the coin.
				local health = { A = 0, B = 0 }
				for _, id in all do
					if not dead[id] then
						health[side[id]] += hp[id]
					end
				end
				local expected = if alive.A ~= alive.B
					then (if alive.A > alive.B then "A" else "B")
					elseif health.A ~= health.B then (if health.A > health.B then "A" else "B")
					else nil
				if e.winner ~= "A" and e.winner ~= "B" then
					fail(`{at}: the hard limit always has a winner, log says {e.winner}`)
				elseif expected ~= nil and e.winner ~= expected then
					fail(`{at}: winner {e.winner} at the limit, survivors and Health say {expected}`)
				end
			else
				fail(`{at}: unknown end reason {e.reason}`)
			end
		end
	end
	if ends ~= 1 then
		fail(`expected exactly one End event, found {ends}`)
	end
	return errors
end

return CombatLog
