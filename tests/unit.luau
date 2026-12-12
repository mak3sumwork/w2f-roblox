--!strict
local Check = require("./check")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")
local Unit = require("../src/Shared/Engine/Unit")

return function()
	local def = Fixtures.champion(1, {
		hp = { 600, 1080, 1940 },
		ad = { 60, 90, 135 },
		armor = 35,
		mr = 20,
		attackSpeed = 75,
		mana = { start = 20, max = 70 },
	})

	Check.equal(Unit.Value(7, 2), 7, "a plain value is the same at every star")
	Check.equal(Unit.Value({ 10, 20, 30 }, 1), 10, "per-star value, 1 star")
	Check.equal(Unit.Value({ 10, 20, 30 }, 3), 30, "per-star value, 3 star")

	local one = Unit.new(1, "A", def, 1, 2, 3)
	local three = Unit.new(2, "B", def, 3, 4, 5)
	Check.equal(one.hp, 600, "1-star Health")
	Check.equal(one.maxHp, 600, "1-star max Health")
	Check.equal(three.hp, 1940, "3-star Health")
	Check.equal(three.ad, 135, "3-star AD")
	Check.equal(one.mana, 20, "starting mana")
	Check.equal(one.manaMax, 70, "max mana")
	Check.equal(one.x, 2, "x")
	Check.equal(one.y, 3, "y")
	Check.equal(one.side, "A", "side")
	Check.equal(one.ap, 100, "everyone starts with 100 AP")
	Check.truthy(Unit.IsAlive(one), "alive at full Health")

	Check.equal(Unit.AttackInterval(one, false), 40, "AS 0.75 = 40 ticks")
	local fast = Unit.new(3, "A", Fixtures.champion(2, { attackSpeed = 100 }), 1, 0, 0)
	Check.equal(Unit.AttackInterval(fast, false), 30, "AS 1.0 = 30 ticks")
	Check.equal(Unit.AttackInterval(fast, true), 7, "overtime attacks 4x as often (30 // 4)")
	Statuses.Apply(fast, "AttackSpeed", 100, 100, 9, "buff")
	Check.equal(Unit.AttackInterval(fast, false), 15, "+100% Attack Speed halves the interval")
	local slow = Unit.new(4, "A", Fixtures.champion(3, { attackSpeed = 10 }), 1, 0, 0)
	Statuses.Apply(slow, "AttackSpeed", -90, 100, 9, "slow")
	Check.equal(Unit.AttackInterval(slow, false), 300, "attack speed never drops below the floor")

	Check.equal(Unit.Armor(one), 35, "base armor")
	Statuses.Apply(one, "Armor", -50, 100, 9, "shred")
	Check.equal(Unit.Armor(one), 0, "armor cannot go below 0")
	Check.equal(Unit.MagicResist(one), 20, "base magic resist")
	Statuses.Apply(one, "MagicResist", 15, 100, 9, "aura")
	Check.equal(Unit.MagicResist(one), 35, "flat magic resist bonus")
	Check.equal(Unit.AttackDamage(one), 60, "base AD")
	Statuses.Apply(one, "AttackDamage", 50, 100, 9, "rage")
	Check.equal(Unit.AttackDamage(one), 90, "+50% Attack Damage")

	Check.truthy(Unit.CanAct(three), "free unit can act")
	Check.truthy(Unit.CanMove(three), "free unit can move")
	Statuses.Apply(three, "Root", 0, 50, 9, "root")
	Check.truthy(Unit.CanAct(three), "rooted unit can still act")
	Check.truthy(not Unit.CanMove(three), "rooted unit cannot move")
	Statuses.Apply(three, "Stun", 0, 50, 9, "stun")
	Check.truthy(not Unit.CanAct(three), "stunned unit cannot act")
	Check.truthy(not Unit.CanMove(three), "stunned unit cannot move")
	Check.equal(Unit.MoveTicks(false), 12, "one hex takes 12 ticks")
	Check.equal(Unit.MoveTicks(true), 3, "overtime movement is 4x faster")

	-- Statuses: same key refreshes, different keys stack, expiry is exact.
	local u = Unit.new(5, "A", def, 1, 0, 0)
	Statuses.Apply(u, "Armor", 10, 100, 1, "a")
	Statuses.Apply(u, "Armor", 10, 150, 1, "a")
	Check.equal(#u.statuses, 1, "same key refreshes instead of stacking")
	Check.equal(u.statuses[1].expires, 150, "refresh takes the new expiry")
	Statuses.Apply(u, "Armor", 5, 120, 2, "b")
	Check.equal(Statuses.Sum(u, "Armor"), 15, "different keys stack")
	Statuses.Apply(u, "Wound", 33, 80, 1, "w1")
	Statuses.Apply(u, "Wound", 50, 80, 2, "w2")
	Check.equal(Statuses.Max(u, "Wound"), 50, "Wound uses the strongest")
	Check.truthy(Statuses.Has(u, "Wound"), "Has finds an active status")
	Check.truthy(not Statuses.Has(u, "Stun"), "Has is false for others")
	Statuses.Expire(u, 79)
	Check.equal(#u.statuses, 4, "nothing expires before its tick")
	Statuses.Expire(u, 80)
	Check.equal(#u.statuses, 2, "both Wounds expire exactly at tick 80")
	Check.truthy(not Statuses.Has(u, "Wound"), "expired status is gone")
	Statuses.Expire(u, 150)
	Check.equal(#u.statuses, 0, "everything expires eventually")
end
