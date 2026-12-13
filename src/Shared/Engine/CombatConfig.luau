--!strict
-- Every number of the combat rules. Time is integer ticks (30 per second). Values match the C++ `CombatConfig`
-- (../w2f/server/include/w2f/Config.h) unless docs/DECISIONS.md says otherwise.

return {
	MOVE_TICKS = 15, -- one hex in 0.5 s
	REPATH_BACKOFF_TICKS = 8, -- no route to the target: wait this long before searching again
	OVERTIME_TICK = 900, -- 30 s of regulation
	HARD_LIMIT_TICK = 3600, -- 120 s: survivors, then total Health, then a coin decide
	OVERTIME_MULTIPLIER = 4, -- attack speed, movement and mana regeneration (casts, DoTs and statuses keep their length)
	OVERTIME_HEALING_CUT = 50, -- sudden death: percent cut from every heal and shield received in overtime
	OVERTIME_DAMAGE_RAMP = 10, -- sudden death: percent added to every hit per whole second of overtime
	DOT_INTERVAL = 30, -- damage over time pays out once a second
	TAKEDOWN_TICKS = 90,
	RECENT_TICKS = 150, -- "damage dealt in the last 5 s" (Mira's tether, Faire's stun)
	DASH_TICKS = 6, -- presentation only: how long a dash / blink / leap takes on screen
	PIERCE_STEPS = 14, -- how far a line spell reaches (past every arena edge) -- an enemy that damaged a unit in the last 3 s gets a takedown when it dies
	ATTACK_MANA = 10, -- mana per basic attack
	DAMAGE_PER_MANA = 10, -- 1 mana per 10 pre-mitigation damage taken
	DAMAGE_MANA_CAP = 20, -- most mana a unit gains from damage taken in one tick
	BASE_AP = 100,
	INVENTION_TICKS = 240, -- Hexagon's Invention fires at 8 s (and 16 s)
	WARD_UNTARGETABLE_TICKS = 30, -- a DeathWard that saves its holder makes it untargetable this long (1 s)
	CRIT_CHANCE = 0, -- percent; crit chance comes only from items and traits
	CRIT_DAMAGE = 140, -- percent of normal damage (+40%)
	MIN_ATTACK_SPEED = 10, -- hundredths of an attack per second
	DEFAULT_CAST_TICKS = 15, -- 0.5 s locked in the cast
	ATTACK_WINDUP_TICKS = 6, -- presentation only: swing before impact
	CAST_WINDUP_TICKS = 9, -- presentation only: wind-up before a spell lands
	PROJECTILE_SPEED_MILLI = 12000, -- presentation only: 12 hexes per second for range >= 2
}
