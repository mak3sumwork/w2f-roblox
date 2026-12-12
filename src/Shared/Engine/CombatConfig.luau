--!strict
-- Every number of the combat rules. Time is integer ticks (30 per second).

return {
	MOVE_TICKS = 12, -- one hex in 0.4 s
	OVERTIME_TICK = 900, -- 30 s of regulation
	HARD_LIMIT_TICK = 3600, -- 120 s: remaining Health decides
	OVERTIME_MULTIPLIER = 4, -- attack speed, movement and mana gain
	DOT_INTERVAL = 30, -- damage over time pays out once a second
	ATTACK_MANA = 10, -- mana per basic attack
	DAMAGE_PER_MANA = 10, -- 1 mana per 10 pre-mitigation damage taken
	BASE_AP = 100,
	CRIT_CHANCE = 25, -- percent
	CRIT_DAMAGE = 140, -- percent of normal damage
	MIN_ATTACK_SPEED = 10, -- hundredths of an attack per second
	MAX_WINDUP = 10, -- ticks, presentation only
	DEFAULT_CAST_TICKS = 15, -- 0.5 s
}
