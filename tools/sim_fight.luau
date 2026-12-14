--!strict
-- Prints a fight between two hand-written boards as text.
-- Usage: lune run tools/sim_fight [-- --seed 7] [-- --quiet]

local process = require("@lune/process")

local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Data = require("../src/Shared/Data")
local Types = require("../src/Shared/Engine/Types")

local seed = 1
local quiet = false
local args = process.args
local i = 1
while i <= #args do
	if args[i] == "--seed" then
		seed = tonumber(args[i + 1]) or seed
		i += 1
	elseif args[i] == "--quiet" then
		quiet = true
	end
	i += 1
end

-- A rows 0..3, B rows 4..7. Champion ids: see src/Shared/Data/Generated/Champions.luau.
local boardA: { Types.Placement } = {
	{ champion = 102, star = 2, x = 2, y = 3 }, -- Bone
	{ champion = 104, star = 1, x = 4, y = 3 }, -- Nyx
	{ champion = 105, star = 1, x = 1, y = 1 }, -- Syra
	{ champion = 106, star = 1, x = 3, y = 1 }, -- Rot
	{ champion = 201, star = 1, x = 5, y = 0 }, -- Fern
}
local boardB: { Types.Placement } = {
	{ champion = 305, star = 1, x = 3, y = 4 }, -- Soul
	{ champion = 303, star = 1, x = 5, y = 4 }, -- Faire
	{ champion = 301, star = 1, x = 2, y = 6 }, -- Baira
	{ champion = 302, star = 1, x = 4, y = 7 }, -- Cyla
	{ champion = 101, star = 1, x = 1, y = 5 }, -- Bit
}

local log = CombatSimulator.Simulate({ boardA = boardA, boardB = boardB, seed = seed, champions = Data.champions })

local function who(id: number): string
	if id == 0 then
		return "(nobody)"
	end
	local u = log.units[id]
	return `{u.side}{id}:{u.name}`
end

local function time(tick: number): string
	return string.format("%5.1fs", tick / 30)
end

print(`seed {seed}: {#log.units} units, {#log.events} events`)
for _, u in log.units do
	print(`  {u.side}{u.id} {u.name} {u.star}* hp {u.maxHp} at ({u.x},{u.y})`)
end
print()

if not quiet then
	for _, e in log.events do
		local line: string? = nil
		if e.t == "Attack" then
			line = `{who(e.unit)} {if e.miss then "misses" else if e.crit then "crits" else "hits"} {who(e.target)}`
		elseif e.t == "Damage" then
			line =
				`  {who(e.target)} takes {e.amount}{if e.absorbed > 0 then ` (+{e.absorbed} absorbed)` else ""} {e.damageType} from {who(
					e.source
				)} [{e.cause}] -> {e.hp} hp`
		elseif e.t == "SpellCast" then
			local names = {}
			for _, id in e.targets do
				table.insert(names, who(id))
			end
			line = `{who(e.unit)} CASTS {e.ability} on {table.concat(names, ", ")}`
		elseif e.t == "Heal" then
			line = `  {who(e.target)} healed {e.amount} by {who(e.source)} -> {e.hp} hp`
		elseif e.t == "Shield" then
			line = `  {who(e.target)} gains a {e.amount} shield`
		elseif e.t == "Status" then
			line = `  {who(e.target)} is {e.status} for {e.duration / 30}s`
		elseif e.t == "Dot" then
			line = `  {who(e.target)} {e.visual}ed for {e.total} over {e.duration / 30}s`
		elseif e.t == "Death" then
			line = `X {who(e.unit)} DIES (killed by {who(e.killer)})`
		elseif e.t == "Overtime" then
			line = "== OVERTIME =="
		elseif e.t == "End" then
			line = `== {e.winner} wins ({e.reason}) ==`
		end
		if line then
			print(`{time(e.tick)} {line}`)
		end
	end
	print()
end

local counts: { [string]: number } = {}
for _, e in log.events do
	counts[e.t] = (counts[e.t] or 0) + 1
end
local dead = counts.Death or 0
print(string.format("winner %s by %s after %.1fs", log.winner, log.reason, log.endTick / 30))
print(`{counts.Attack or 0} attacks, {counts.SpellCast or 0} casts, {counts.Move or 0} moves, {dead} deaths`)
print(`checksum {log.checksum}`)
local errors = CombatLog.Validate(log)
print(if #errors == 0 then "replay check: ok" else "replay check FAILED:\n  " .. table.concat(errors, "\n  "))
