--!strict
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Fixtures = require("./fixtures")
local Hex = require("../src/Shared/Engine/Hex")
local Types = require("../src/Shared/Engine/Types")

local at, find, count = Fixtures.at, Fixtures.find, Fixtures.count

local function run(
	defs: { Types.ChampionDef },
	a: { Types.Placement },
	b: { Types.Placement },
	seed: number?
): Types.CombatLog
	local log = CombatSimulator.Simulate(Fixtures.setup(Fixtures.library(defs), a, b, seed))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `log replays cleanly ({errors[1] or "ok"})`)
	return log
end

local function ability(name: string, effects: { Types.Effect }): Types.Ability
	return { name = name, trigger = "Mana", castTicks = 15, effects = effects }
end

local function eventsOf(log: Types.CombatLog, t: string, pred: ((Types.Event) -> boolean)?): { Types.Event }
	local out = {}
	for _, e in log.events do
		if e.t == t and (pred == nil or pred(e)) then
			table.insert(out, e)
		end
	end
	return out
end

-- The tick of the second SpellCast (casters regain mana and cast again), or the end of the fight.
local function secondCast(log: Types.CombatLog): number
	local seen = 0
	for _, e in log.events do
		if e.t == "SpellCast" then
			seen += 1
			if seen == 2 then
				return e.tick
			end
		end
	end
	return log.endTick + 1
end

return function()
	local brute = Fixtures.champion(1)
	local weakling = Fixtures.champion(2, { hp = { 300, 300, 300 } })

	-- A plain duel: the stronger unit wins, one death, the log is complete.
	local log = run({ brute, weakling }, { at(1, 3, 3) }, { at(2, 3, 4) })
	Check.equal(log.winner, "A", "the unit with more Health wins the duel")
	Check.equal(log.reason, "Wipe", "ended by wipe")
	Check.equal(count(log, "Death"), 1, "exactly one death")
	Check.equal(count(log, "End"), 1, "exactly one End event")
	Check.equal(log.events[#log.events].t, "End", "End is the last event")
	Check.equal(log.endTick, log.events[#log.events].tick, "endTick matches End")
	Check.equal(count(log, "Move"), 0, "adjacent units never move")
	Check.equal(#log.units, 2, "log lists both units")
	Check.equal(log.units[1].side, "A", "A units come first")
	Check.equal(log.units[2].id, 2, "ids are 1..n")

	-- Attacks happen at the attack interval, starting on tick 1.
	local attacks = eventsOf(log, "Attack", function(e)
		return e.unit == 1
	end)
	Check.equal(attacks[1].tick, 1, "first attack on tick 1")
	Check.equal(attacks[2].tick, 31, "AS 1.0 attacks every 30 ticks")
	Check.equal(attacks[3].tick, 61, "...and keeps that rhythm")
	Check.equal(attacks[1].windup, 6, "attack windup is 6 ticks (presentation only)")
	Check.equal(attacks[1].flight, 0, "melee attacks have no flight")

	-- Armor: 50 AD into 100 armor = 25. Units start with 0% crit chance, so no hit ever crits without items or traits.
	local armored = Fixtures.champion(4, { armor = 100, hp = { 1000, 1000, 1000 } })
	local noCrit = run({ brute, armored }, { at(1, 3, 3) }, { at(4, 3, 4) }, 5)
	local hits = eventsOf(noCrit, "Damage", function(e)
		return e.source == 1
	end)
	Check.truthy(#hits >= 8, "the brute lands many hits")
	for _, h in hits do
		Check.equal(h.amount, 25, "50 AD vs 100 armor deals 25")
	end
	Check.equal(#eventsOf(noCrit, "Attack", function(e)
		return e.crit
	end), 0, "0% base crit chance: no crits")

	-- Ranged units stop at their range and shoot; melee units close the distance.
	local archer = Fixtures.champion(5, { range = 4, hp = { 400, 400, 400 } })
	log = run({ brute, archer }, { at(1, 3, 0) }, { at(5, 3, 6) })
	local firstShot = find(log, "Attack", function(e)
		return e.unit == 2
	end)
	Check.truthy(firstShot ~= nil, "the archer shoots")
	local firstShotEvent = firstShot :: Types.Event
	Check.truthy(firstShotEvent.flight > 0, "ranged attacks have flight time")
	Check.equal(firstShotEvent.flight, 10, "projectiles fly 12 hexes/s: 4 hexes take 10 ticks")
	local moves = eventsOf(log, "Move", function(e)
		return e.unit == 1
	end)
	Check.truthy(#moves > 0, "the brute walks toward the archer")
	Check.equal(moves[2].tick - moves[1].tick, 15, "a step takes 15 ticks")
	Check.equal(moves[1].duration, 15, "the Move event carries the step time")
	for i = 1, #moves - 1 do
		Check.equal(moves[i].toX, moves[i + 1].fromX, "moves chain: each starts where the last ended")
	end

	-- Stun: a cast that stuns stops the target acting until it expires.
	local stunner = Fixtures.champion(6, {
		mana = { start = 50, max = 50 },
		ability = ability("Bash", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Physical", amount = 100 },
			{ type = "Status", target = { kind = "CurrentTarget" }, status = "Stun", duration = 60 },
		}),
	})
	log = run({ stunner, brute }, { at(6, 3, 3) }, { at(1, 3, 4) })
	local cast = find(log, "SpellCast") :: Types.Event
	Check.equal(cast.tick, 1, "full mana casts on tick 1")
	Check.equal(cast.ability, "Bash", "cast names the ability")
	Check.equal(cast.targets[1], 2, "cast lists its targets")
	Check.equal(cast.castTicks, 15, "cast carries its cast time")
	Check.equal(cast.windup, 9, "cast windup is 9 ticks (presentation only)")
	local stun = find(log, "Status") :: Types.Event
	Check.equal(stun.status, "Stun", "stun status event")
	Check.equal(stun.duration, 60, "stun duration")
	Check.equal(stun.target, 2, "stun target")
	local stunnedAttacks = eventsOf(log, "Attack", function(e)
		return e.unit == 2 and e.tick > 1 and e.tick < 61
	end)
	Check.equal(#stunnedAttacks, 0, "a stunned unit does not attack until the stun ends")
	local resumed = eventsOf(log, "Attack", function(e)
		return e.unit == 2 and e.tick >= 61
	end)
	Check.truthy(#resumed > 0 and resumed[1].tick == 61, "it attacks again the tick the stun ends")
	Check.equal(find(log, "Mana", function(e)
		return e.unit == 1 and e.mana == 0
	end) ~= nil, true, "casting resets mana to 0")

	-- Blind: attacks miss.
	local blinder = Fixtures.champion(7, {
		mana = { start = 50, max = 50 },
		ability = ability("Dust", {
			{ type = "Status", target = { kind = "AdjacentEnemies" }, status = "Blind", duration = 90 },
		}),
	})
	log = run({ blinder, brute }, { at(7, 3, 3) }, { at(1, 3, 4) })
	local blindAttacks = eventsOf(log, "Attack", function(e)
		return e.unit == 2 and e.tick > 1 and e.tick < 91
	end)
	Check.truthy(#blindAttacks >= 2, "blinded unit keeps attacking")
	for _, e in blindAttacks do
		Check.equal(e.miss, true, "blinded attacks miss")
		Check.equal(e.crit, false, "a miss cannot crit")
	end
	local blindHits = eventsOf(log, "Damage", function(e)
		return e.source == 2 and e.tick > 1 and e.tick < 91
	end)
	Check.equal(#blindHits, 0, "a miss deals no damage")
	local after = find(log, "Attack", function(e)
		return e.unit == 2 and e.tick >= 91
	end) :: Types.Event
	Check.equal(after.miss, false, "attacks land again once blind ends")

	-- Shield: soaks damage and expires.
	local warder = Fixtures.champion(8, {
		mana = { start = 50, max = 50 },
		ability = ability("Ward", { { type = "Shield", target = { kind = "Self" }, amount = 120, duration = 300 } }),
	})
	log = run({ warder, brute }, { at(8, 3, 3) }, { at(1, 3, 4) })
	local shieldEvent = find(log, "Shield") :: Types.Event
	Check.equal(shieldEvent.amount, 120, "shield amount")
	Check.equal(shieldEvent.expires, 301, "shield lasts 300 ticks from the cast")
	local cutoff = secondCast(log)
	local soaked = eventsOf(log, "Damage", function(e)
		return e.target == 1 and e.absorbed > 0 and e.tick < cutoff
	end)
	Check.truthy(#soaked >= 2, "hits are absorbed")
	local totalAbsorbed = 0
	for _, e in soaked do
		totalAbsorbed += e.absorbed
	end
	Check.equal(totalAbsorbed, 120, "shield absorbs exactly its amount")

	-- DoT: pays out once a second, total exact, remainder on the last payout.
	local poisoner = Fixtures.champion(9, {
		mana = { start = 50, max = 50 },
		ability = ability("Venom", {
			{
				type = "DoT",
				target = { kind = "CurrentTarget" },
				damageType = "True",
				amount = 301,
				duration = 90,
				visual = "Poison",
			},
		}),
	})
	local sponge = Fixtures.champion(10, { hp = { 5000, 5000, 5000 }, ad = { 0, 0, 0 } })
	log = run({ poisoner, sponge }, { at(9, 3, 3) }, { at(10, 3, 4) })
	local dotEvent = find(log, "Dot") :: Types.Event
	Check.equal(dotEvent.total, 301, "DoT total")
	Check.equal(dotEvent.duration, 90, "DoT duration in ticks")
	Check.equal(dotEvent.visual, "Poison", "DoT visual")
	cutoff = secondCast(log)
	local payouts = eventsOf(log, "Damage", function(e)
		return e.cause == "DoT" and e.tick < cutoff
	end)
	Check.equal(#payouts, 3, "3 payouts over 90 ticks")
	Check.equal(payouts[1].tick, 31, "first payout one second after the cast")
	Check.equal(payouts[2].tick, 61, "second payout")
	Check.equal(payouts[3].tick, 91, "third payout")
	Check.equal(payouts[1].amount + payouts[2].amount + payouts[3].amount, 301, "payouts add up to the total")
	Check.equal(payouts[3].amount, 101, "the remainder lands on the last payout")

	-- Heal: lowest-Health allies, capped at missing Health.
	local healer = Fixtures.champion(11, {
		range = 4,
		mana = { start = 0, max = 20 },
		ability = ability("Mend", { { type = "Heal", target = { kind = "LowestHpAllies", count = 1 }, amount = 100 } }),
	})
	log = run({ healer, brute, weakling }, { at(11, 3, 0), at(1, 3, 3) }, { at(2, 3, 4) })
	local heal = find(log, "Heal") :: Types.Event
	Check.truthy(heal ~= nil, "the healer heals")
	Check.truthy(heal.amount > 0 and heal.amount <= 100, "heal is at most the spell value")

	-- Mana from attacks: 10 per attack, so a 30-mana caster casts on the tick after its third attack.
	local timed = Fixtures.champion(12, {
		mana = { start = 0, max = 30 },
		ability = ability(
			"Pulse",
			{ { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 10 } }
		),
	})
	log = run({ timed, sponge }, { at(12, 3, 3) }, { at(10, 3, 4) })
	local pulse = find(log, "SpellCast") :: Types.Event
	Check.equal(pulse.tick, 62, "attacks at 1, 31, 61 give 30 mana; the cast follows at tick 62")

	-- A cast pauses the attack timer: the next attack comes castTicks later than it would have.
	local quick = Fixtures.champion(20, {
		mana = { start = 0, max = 10 },
		ability = ability(
			"Jab",
			{ { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 10 } }
		),
	})
	log = run({ quick, sponge }, { at(20, 3, 3) }, { at(10, 3, 4) })
	local jab = find(log, "SpellCast") :: Types.Event
	Check.equal(jab.tick, 2, "the first attack fills the 10 mana; the cast follows at tick 2")
	local quickAttacks = eventsOf(log, "Attack", function(e)
		return e.unit == 1
	end)
	Check.equal(quickAttacks[1].tick, 1, "first attack on tick 1")
	Check.equal(quickAttacks[2].tick, 46, "the second attack waits 30 + the 15-tick cast (tick 46, not 31)")

	-- No mana from damage while locked in a cast, and at most 20 per tick.
	local burst = Fixtures.champion(21, { ad = { 500, 500, 500 }, attackSpeed = 100 })
	local battery = Fixtures.champion(22, {
		hp = { 100000, 100000, 100000 },
		ad = { 0, 0, 0 },
		mana = { start = 0, max = 1000 },
	})
	log = run({ burst, battery }, { at(21, 3, 3) }, { at(22, 3, 4) })
	local tickOne = eventsOf(log, "Mana", function(e)
		return e.unit == 2 and e.tick == 1
	end)
	Check.equal(#tickOne, 2, "tick 1: mana from its own attack, then from the damage it took")
	Check.equal(tickOne[1].mana, 10, "its own attack gives 10")
	Check.equal(tickOne[2].mana, 30, "the 500 hit adds 20, not 50 (per-tick cap), at the end of the tick")

	-- Stat statuses change attack speed.
	local hasty = Fixtures.champion(13, {
		mana = { start = 50, max = 50 },
		ability = ability(
			"Haste",
			{ { type = "Status", target = { kind = "Self" }, status = "AttackSpeed", amount = 100, duration = 600 } }
		),
	})
	log = run({ hasty, sponge }, { at(13, 3, 3) }, { at(10, 3, 4) })
	local hastyAttacks = eventsOf(log, "Attack", function(e)
		return e.unit == 1 and e.tick > 30
	end)
	Check.equal(hastyAttacks[2].tick - hastyAttacks[1].tick, 15, "+100% Attack Speed: one attack every 15 ticks")

	-- Root: the rooted melee unit cannot walk, but a ranged unit would still shoot.
	local rooter = Fixtures.champion(14, {
		range = 4,
		mana = { start = 50, max = 50 },
		ability = ability(
			"Snare",
			{ { type = "Status", target = { kind = "CurrentTarget" }, status = "Root", duration = 200 } }
		),
	})
	log = run({ rooter, sponge }, { at(14, 3, 0) }, { at(10, 3, 4) })
	local rootedMoves = eventsOf(log, "Move", function(e)
		return e.unit == 2 and e.tick > 13 and e.tick < 201
	end)
	Check.equal(#rootedMoves, 0, "a rooted unit does not move")
	Check.truthy(count(log, "Move") > 0, "units did move before the root landed")

	-- No route: the unit waits REPATH_BACKOFF_TICKS before searching again.
	local walker = Fixtures.champion(23)
	log = run({ walker, sponge }, { at(23, 0, 0), at(23, 1, 0), at(23, 0, 1) }, { at(10, 6, 7) })
	local boxedMoves = eventsOf(log, "Move", function(e)
		return e.unit == 1
	end)
	Check.truthy(#boxedMoves > 0, "the boxed-in unit walks once its neighbours leave")
	Check.equal(boxedMoves[1].tick, 9, "boxed in on tick 1, it searches again only at tick 1 + 8")
	Check.equal(
		(find(log, "Move", function(e)
			return e.unit == 2
		end) :: Types.Event).tick,
		1,
		"its free neighbours walk at once"
	)

	-- Out of reach: a unit whose target is out of range switches to an enemy that IS in range (C++ ClosestEnemyInRange).
	local runner = Fixtures.champion(26, { hp = { 100000, 100000, 100000 }, ad = { 0, 0, 0 } })
	local blocker = Fixtures.champion(27, { hp = { 100000, 100000, 100000 }, ad = { 0, 0, 0 } })
	local probe = CombatSimulator.Prepare(
		Fixtures.setup(Fixtures.library({ brute, runner, blocker }), { at(1, 3, 3) }, { at(26, 3, 6), at(27, 4, 4) })
	).sim
	probe.units[1].target = 2 -- locked on the unit 3 hexes away
	CombatSimulator.Step(probe)
	Check.equal(probe.units[1].target, 3, "an enemy in range beats a target out of reach")
	Check.truthy(find({ events = probe.events } :: any, "Attack", function(e)
		return e.unit == 1 and e.target == 3
	end) ~= nil, "it attacks the enemy in range at once")

	-- A caster with 0 AD still casts physical spells at full value (no division by zero).
	local pacifist = Fixtures.champion(18, {
		ad = { 0, 0, 0 },
		mana = { start = 50, max = 50 },
		ability = ability(
			"Slam",
			{ { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Physical", amount = 100 } }
		),
	})
	log = run({ pacifist, sponge }, { at(18, 3, 3) }, { at(10, 3, 4) })
	local slam = find(log, "Damage", function(e)
		return e.cause == "Spell"
	end) :: Types.Event
	Check.equal(slam.amount, 100, "0 AD caster: physical spell deals its full 100 (no NaN)")

	-- A buffed caster hits harder with physical spells: +100% AD doubles them.
	local rager = Fixtures.champion(19, {
		mana = { start = 50, max = 50 },
		ability = ability("Rage Slam", {
			{ type = "Status", target = { kind = "Self" }, status = "AttackDamage", amount = 100, duration = 300 },
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Physical", amount = 100 },
		}),
	})
	log = run({ rager, sponge }, { at(19, 3, 3) }, { at(10, 3, 4) })
	local rageHit = find(log, "Damage", function(e)
		return e.cause == "Spell"
	end) :: Types.Event
	Check.equal(rageHit.amount, 200, "+100% AD doubles a physical spell")

	-- A DoT recast refreshes instead of stacking.
	log = run({ poisoner, sponge }, { at(9, 3, 3) }, { at(10, 3, 4) })
	local dotEvents = eventsOf(log, "Dot")
	local liveAtOnce = 0
	for _, e in log.events do
		if e.t == "Damage" and e.cause == "DoT" then
			liveAtOnce += 1
		end
	end
	Check.truthy(#dotEvents >= 2, "the poisoner casts more than once")
	Check.truthy(
		liveAtOnce <= #dotEvents * 3,
		"each recast replaces the old poison, so payouts never exceed 3 per cast"
	)

	-- Overtime and the hard limit: two units that cannot hurt each other.
	local rich = Fixtures.champion(15, { hp = { 900, 900, 900 }, ad = { 0, 0, 0 } })
	local poor = Fixtures.champion(16, { hp = { 800, 800, 800 }, ad = { 0, 0, 0 } })
	log = run({ rich, poor }, { at(15, 3, 3) }, { at(16, 3, 4) })
	Check.equal(log.reason, "Limit", "a stalemate ends at the hard limit")
	Check.equal(log.endTick, 3600, "hard limit is 120 s = 3600 ticks")
	Check.equal(log.winner, "A", "same survivors: more remaining Health wins at the limit")
	Check.equal(count(log, "Overtime"), 1, "overtime starts once")
	Check.equal((find(log, "Overtime") :: Types.Event).tick, 900, "overtime starts at 30 s")
	Check.truthy(find(log, "Attack", function(e)
		return e.unit == 1 and e.tick == 900
	end) ~= nil, "a running attack timer is shortened when overtime starts (due at 901, 1 // 4 = 0 left)")
	local late = eventsOf(log, "Attack", function(e)
		return e.unit == 1 and e.tick > 900
	end)
	Check.equal(late[2].tick - late[1].tick, 7, "overtime attacks come 4x as fast")
	Check.equal(late[1].windup, 1, "overtime windup is 6 // 4 ticks")

	-- More survivors beat more Health at the limit.
	local huge = Fixtures.champion(24, { hp = { 5000, 5000, 5000 }, ad = { 0, 0, 0 } })
	log = run({ poor, huge }, { at(16, 3, 3), at(16, 4, 3) }, { at(24, 3, 4) })
	Check.equal(log.reason, "Limit", "a stalemate with two against one")
	Check.equal(log.winner, "A", "2 survivors (1600 Health) beat 1 survivor (5000 Health)")
	local function withWinner(source: Types.CombatLog, winner: string): number
		local events = {}
		for i, e in source.events do
			events[i] = table.clone(e)
		end
		events[#events].winner = winner
		local copy = table.clone(source)
		copy.events = events
		return #CombatLog.Validate(copy)
	end
	Check.equal(withWinner(log, "A"), 0, "Validate accepts the right limit winner")
	Check.truthy(withWinner(log, "B") > 0, "Validate catches a limit winner with fewer survivors")
	Check.truthy(withWinner(log, "Draw") > 0, "Validate catches a draw at the limit")
	local richPoor = run({ rich, poor }, { at(15, 3, 3) }, { at(16, 3, 4) })
	Check.truthy(withWinner(richPoor, "B") > 0, "Validate catches a limit winner with less Health")

	-- A full tie is decided by a coin from the fight's seed: never a draw, the same seed gives the same winner.
	local coins = { A = 0, B = 0, Draw = 0 }
	for seed = 1, 20 do
		local tied = run({ rich }, { at(15, 3, 3) }, { at(15, 3, 4) }, seed)
		coins[tied.winner] += 1
		if seed == 1 then
			Check.equal(tied.reason, "Limit", "the tie goes to the limit")
		end
		Check.equal(run({ rich }, { at(15, 3, 3) }, { at(15, 3, 4) }, seed).winner, tied.winner, "the coin repeats")
		Check.equal(
			withWinner(tied, if tied.winner == "A" then "B" else "A"),
			0,
			"Validate leaves a full tie to the coin"
		)
	end
	Check.equal(coins.Draw, 0, "the hard limit never ends in a draw")
	Check.truthy(coins.A > 0 and coins.B > 0, `the coin lands both ways (A {coins.A}, B {coins.B})`)

	-- Sudden death: every hit grows +10% per whole second of overtime (doubled after 10 s).
	local wall = Fixtures.champion(25, { hp = { 100000, 100000, 100000 } })
	log = run({ wall }, { at(25, 3, 3) }, { at(25, 3, 4) })
	local early = find(log, "Damage", function(e)
		return e.source == 1 and e.tick < 900
	end) :: Types.Event
	Check.equal(early.amount, 50, "a 50 AD hit in regulation")
	local doubled = find(log, "Damage", function(e)
		return e.source == 1 and e.tick >= 1200 and e.tick < 1230
	end) :: Types.Event
	Check.equal(doubled.amount, 100, "the same hit lands for 100 after 10 s of overtime")
	Check.truthy(log.endTick < 3600, `sudden death ends a 100k-Health mirror before the limit (tick {log.endTick})`)

	-- Simultaneous kills: both die on the same tick, so it is a draw, not an id-order win.
	local glass = Fixtures.champion(17, { hp = { 40, 40, 40 }, ad = { 50, 50, 50 }, attackSpeed = 100 })
	log = run({ glass }, { at(17, 3, 3) }, { at(17, 3, 4) })
	Check.equal(log.winner, "Draw", "units that kill each other on the same tick draw")
	Check.equal(count(log, "Death"), 2, "both died")
	Check.equal(log.endTick, 1, "on tick 1")

	-- Empty boards end at once.
	local empty = run({ brute }, {}, { at(1, 3, 4) })
	Check.equal(empty.winner, "B", "an empty side loses")
	Check.equal(empty.endTick, 0, "...immediately")
	Check.equal(run({ brute }, {}, {}).winner, "Draw", "two empty boards draw")

	-- Stars: a 2-star champion uses the second stat.
	log = run({ brute, weakling }, { at(1, 3, 3, 2) }, { at(2, 3, 4) })
	Check.equal(log.units[1].hp, 1800, "2-star Health from the data")
	local damageOut = find(log, "Damage", function(e)
		return e.source == 1
	end) :: Types.Event
	Check.equal(damageOut.amount, 75, "2-star AD 75")

	-- Determinism.
	local setup = Fixtures.setup(
		Fixtures.library({ brute, archer, weakling }),
		{ at(1, 3, 3), at(5, 2, 1), at(1, 4, 2) },
		{ at(2, 3, 5), at(5, 2, 6), at(1, 5, 4) },
		77
	)
	local one, two = CombatSimulator.Simulate(setup), CombatSimulator.Simulate(setup)
	Check.equal(one.checksum, two.checksum, "same setup, same checksum")
	Check.equal(#one.events, #two.events, "same setup, same event count")
	setup.seed = 78
	local other = CombatSimulator.Simulate(setup)
	Check.truthy(other.checksum ~= one.checksum, "the seed is part of the checksum")

	-- Bad input is a loud error, not a silent fix.
	local function fails(a: { Types.Placement }, b: { Types.Placement }, expected: string, label: string)
		local ok, err = pcall(CombatSimulator.Simulate, Fixtures.setup(Fixtures.library({ brute }), a, b))
		Check.equal(ok, false, `{label}: errors`)
		Check.truthy(
			string.find(tostring(err), expected, 1, true) ~= nil,
			`{label}: message mentions '{expected}' (got {tostring(err)})`
		)
	end
	fails({ at(99, 1, 1) }, {}, "unknown champion 99", "unknown champion")
	fails({ at(1, 1, 1, 4) }, {}, "star must be 1, 2 or 3", "bad star")
	fails({ at(1, 7, 1) }, {}, "outside the arena", "x out of bounds")
	fails({ at(1, 1, 8) }, {}, "outside the arena", "y out of bounds")
	fails({ at(1, 1, 1), at(1, 1, 1) }, {}, "already taken", "same hex twice")
	fails({ at(1, 1, 1) }, { at(1, 1, 1) }, "already taken", "same hex on both sides")

	-- Replay validation catches a doctored log.
	log = run({ brute, weakling }, { at(1, 3, 3) }, { at(2, 3, 4) })
	local function doctored(change: (Types.CombatLog) -> ()): number
		local copy = table.clone(log)
		local events = {}
		for i, e in log.events do
			events[i] = table.clone(e)
		end
		copy.events = events
		change(copy)
		return #CombatLog.Validate(copy)
	end
	Check.equal(doctored(function() end), 0, "an untouched copy is valid")
	Check.truthy(doctored(function(l)
		(find(l, "Damage") :: Types.Event).hp += 1
	end) > 0, "wrong Health after damage is caught")
	Check.truthy(doctored(function(l)
		table.remove(l.events)
	end) > 0, "a missing End is caught")
	Check.truthy(doctored(function(l)
		(find(l, "End") :: Types.Event).winner = "B"
	end) > 0, "a wrong winner is caught")
	Check.truthy(doctored(function(l)
		(find(l, "Death") :: Types.Event).unit = 1
	end) > 0, "a death of the wrong unit is caught")
	Check.truthy(doctored(function(l)
		l.events[2].tick = 0
		l.events[1].tick = 5
	end) > 0, "ticks going backwards are caught")
	local walk = run({ brute, archer }, { at(1, 3, 0) }, { at(5, 3, 6) })
	local walkErrors = #CombatLog.Validate({
		seed = walk.seed,
		units = walk.units,
		events = (function()
			local copy = {}
			for i, e in walk.events do
				copy[i] = table.clone(e)
			end
			local m = find({ events = copy } :: any, "Move") :: Types.Event
			m.toX, m.toY = Hex.WIDTH - 1, 7
			return copy
		end)(),
		winner = walk.winner,
		reason = walk.reason,
		endTick = walk.endTick,
		checksum = walk.checksum,
	})
	Check.truthy(walkErrors > 0, "a move that jumps more than one hex is caught")
end
