--!strict
local Check = require("./check")
local Items = require("../src/Shared/Engine/Items")
local Roster = require("../src/Shared/Match/Roster")

local function new(rules: Items.Rules?): Roster.Roster
	return Roster.new({ owner = 1, benchSlots = 9, columns = 7, rows = 4, maxItems = 3, rules = rules })
end

local function clean(r: Roster.Roster, label: string)
	local errors = r:CheckInvariants()
	Check.equal(#errors, 0, `{label}: invariants hold ({errors[1] or "ok"})`)
end

return function()
	-- Adding fills the bench from slot 0; ids are unique and carry the owner.
	local r = new()
	local first = r:Add(10, 1) :: Roster.AddResult
	Check.truthy(first ~= nil and first.placed, "a unit is added and placed")
	Check.equal(first.unit.location, "Bench", "new units go to the bench")
	Check.equal(first.unit.x, 0, "first bench slot")
	Check.equal(first.unit.id, 100001, "id = owner * 100000 + serial")
	local second = r:Add(11, 1) :: Roster.AddResult
	Check.equal(second.unit.x, 1, "next bench slot")
	Check.equal(r:BenchCount(), 2, "two on the bench")
	clean(r, "two units")

	-- Three copies merge into a 2-star; the survivor is the lowest bench slot.
	r:Add(10, 1)
	local third = r:Add(10, 1) :: Roster.AddResult
	Check.equal(#third.merges, 1, "the third copy merges")
	local merge = third.merges[1]
	Check.equal(merge.upgraded.star, 2, "into a 2-star")
	Check.equal(merge.upgraded.id, first.unit.id, "the survivor is the copy in the lowest slot")
	Check.equal(#merge.consumed, 2, "two copies are consumed")
	Check.equal(r:CountOf(10, 1), 0, "no 1-star copies are left")
	Check.equal(r:CountOf(10, 2), 1, "one 2-star")
	Check.equal(#r:Units(), 2, "the 2-star and the other champion")
	clean(r, "after a merge")

	-- Nine copies cascade into a 3-star.
	r = new()
	local cascades = 0
	for _ = 1, 9 do
		local added = r:Add(20, 1) :: Roster.AddResult
		cascades += #added.merges
	end
	Check.equal(cascades, 4, "nine 1-stars: three 2-star merges + one 3-star merge")
	Check.equal(r:CountOf(20, 3), 1, "one 3-star")
	Check.equal(#r:Units(), 1, "nothing else is left")
	local three = r:Add(20, 3) :: Roster.AddResult
	Check.equal(#three.merges, 0, "3-stars never merge")
	clean(r, "3-stars")

	-- The survivor prefers the board (a merge never pulls a fielded unit off it), then the lower row.
	r = new()
	local a = (r:Add(30, 1) :: Roster.AddResult).unit
	local b = (r:Add(30, 1) :: Roster.AddResult).unit
	Check.equal(r:Move(b.id, "Board", 3, 2), "Ok", "a copy goes onto the board")
	Check.equal(r:Move(a.id, "Board", 5, 3), "Ok", "another copy goes onto the board, further forward")
	local m = (r:Add(30, 1) :: Roster.AddResult).merges[1]
	Check.equal(m.upgraded.id, b.id, "the board copy in the lower row survives")
	Check.equal(m.upgraded.location, "Board", "the 2-star stays on the board")
	Check.equal(m.upgraded.y, 2, "where it stood")
	clean(r, "board merge")

	-- A full roster refuses new units, except a copy that completes a set of three (it merges on arrival).
	r = new()
	r:SetBoardCapacity(1)
	for champion = 1, 7 do
		r:Add(100 + champion, 1)
	end
	r:Add(200, 1)
	r:Add(200, 1)
	Check.equal(r:BenchCount(), 9, "bench full")
	local onBoard = r:Add(300, 1) :: Roster.AddResult
	Check.equal(onBoard.unit.location, "Board", "with the bench full, a new unit goes onto the board")
	Check.equal(onBoard.unit.y, 0, "first free cell, row 0")
	Check.truthy(not r:CanAdd(400, 1), "bench full and board at capacity: no room")
	Check.equal(r:Add(400, 1), nil, "Add refuses")
	Check.truthy(r:CanAdd(200, 1), "a third copy can still come in")
	local arrival = r:Add(200, 1) :: Roster.AddResult
	Check.truthy(not arrival.placed, "it merged on arrival, never taking a slot")
	Check.equal(#arrival.merges, 1, "one merge")
	Check.truthy(arrival.merges[1].upgraded.id ~= arrival.unit.id, "the new copy is consumed, a placed copy survives")
	Check.equal(r:CountOf(200, 2), 1, "the 2-star is there")
	clean(r, "merge on arrival")

	-- Moves: plain, swap, capacity, bad input.
	r = new()
	local u1 = (r:Add(1, 1) :: Roster.AddResult).unit
	local u2 = (r:Add(2, 1) :: Roster.AddResult).unit
	r:SetBoardCapacity(1)
	local result, moves = r:Move(u1.id, "Board", 0, 3)
	Check.equal(result, "Ok", "bench -> board")
	Check.equal(#moves, 1, "one unit moved")
	Check.equal(moves[1].fromLocation, "Bench", "move reports where it came from")
	Check.equal(r:BoardCount(), 1, "one on the board")
	Check.equal((r:Move(u2.id, "Board", 1, 3)), "BoardFull", "at capacity a second unit cannot join")
	result, moves = r:Move(u2.id, "Board", 0, 3)
	Check.equal(result, "Ok", "but it can swap with the board unit")
	Check.equal(#moves, 2, "a swap moves two units")
	Check.equal((r:Find(u1.id) :: Roster.Unit).location, "Bench", "the board unit went to the bench")
	Check.equal((r:Find(u1.id) :: Roster.Unit).x, 1, "into the slot the other one left")
	Check.equal(r:BoardCount(), 1, "a swap never changes the board count")
	result, moves = r:Move(u2.id, "Board", 0, 3)
	Check.equal(result, "Ok", "moving onto its own cell is fine")
	Check.equal(#moves, 0, "...and moves nothing")
	Check.equal((r:Move(u2.id, "Board", 6, 3)), "Ok", "board -> board is always allowed")
	Check.equal((r:Move(u2.id, "Board", 7, 0)), "InvalidSlot", "x 7 is off the board")
	Check.equal((r:Move(u2.id, "Board", 0, 4)), "InvalidSlot", "y 4 is off the board")
	Check.equal((r:Move(u2.id, "Bench", 9, 0)), "InvalidSlot", "bench slot 9 does not exist")
	Check.equal((r:Move(u2.id, "Bench", 1.5, 0)), "InvalidSlot", "fractional slots are refused")
	Check.equal((r:Move(u2.id, "Bench", 0 / 0, 0)), "InvalidSlot", "NaN is refused")
	Check.equal((r:Move(999, "Bench", 0, 0)), "InvalidUnit", "unknown unit")
	r:SetBoardCapacity(-5)
	Check.equal(r:BoardCapacity(), 0, "capacity never goes below 0")
	r:SetBoardCapacity(99)
	Check.equal(r:BoardCapacity(), 28, "capacity never passes the board")
	clean(r, "after moves")

	-- Remove frees the slot.
	local removed = r:Remove(u1.id) :: Roster.Unit
	Check.equal(removed.champion, 1, "Remove returns the unit")
	Check.equal(r:At("Bench", 1, 0), nil, "its slot is free")
	Check.equal(r:Remove(u1.id), nil, "removing twice finds nothing")
	clean(r, "after remove")

	-- Items: 3 slots; combining with a held item works even at the limit; merges carry items to the survivor.
	-- Test rules: components 1..8; every pair makes 100 + low * 10 + high, except 7 + 8 (no recipe yet).
	local rules: Items.Rules = {
		isComponent = function(id: number): boolean
			return id >= 1 and id <= 8
		end,
		recipe = function(x: number, y: number): number?
			local low, high = math.min(x, y), math.max(x, y)
			if low == 7 and high == 8 then
				return nil
			end
			return 100 + low * 10 + high
		end,
	}
	r = new(rules)
	local holder = (r:Add(50, 1) :: Roster.AddResult).unit
	Check.equal((r:Equip(holder.id, 101)), "Ok", "a finished item takes a slot")
	Check.equal((r:Equip(holder.id, 102)), "Ok", "a second")
	local equipResult, combo = r:Equip(holder.id, 3)
	Check.equal(equipResult, "Ok", "a component takes the third slot")
	Check.equal(combo, nil, "finished items never combine again")
	Check.equal((r:Equip(holder.id, 104)), "ItemsFull", "a fourth item does not fit")
	equipResult, combo = r:Equip(holder.id, 5)
	Check.equal(equipResult, "Ok", "a component that combines fits even at the limit")
	Check.equal((combo :: Roster.Combination).result, 135, "3 + 5 make item 135")
	Check.equal((r:Find(holder.id) :: Roster.Unit).items[3], 135, "the result takes the partner's slot")
	local unequipResult, taken = r:Unequip(holder.id, 1)
	Check.equal(unequipResult, "Ok", "unequip")
	Check.equal(taken, 101, "it returns the item")
	Check.equal(#(r:Find(holder.id) :: Roster.Unit).items, 2, "later items move up")
	Check.equal((r:Unequip(holder.id, 3)), "InvalidSlot", "an empty slot")
	Check.equal((r:Equip(999, 1)), "InvalidUnit", "equip on an unknown unit")

	-- A component meets the FIRST component the unit holds; a pair with no recipe is refused and changes nothing.
	local picky = new(rules)
	local p1 = (picky:Add(70, 1) :: Roster.AddResult).unit
	picky:Equip(p1.id, 7)
	picky:Equip(p1.id, 101)
	Check.equal((picky:Equip(p1.id, 8)), "NoRecipe", "7 + 8 has no recipe")
	Check.equal(#(picky:Find(p1.id) :: Roster.Unit).items, 2, "...and nothing was added")
	Check.equal((picky:Equip(p1.id, 3)), "Ok", "3 combines with the held 7")
	Check.equal((picky:Find(p1.id) :: Roster.Unit).items[1], 137, "into 137, in the 7's slot")
	Check.equal((picky:Equip(p1.id, 8)), "Ok", "with no component left, 8 takes a free slot")

	local c2 = (r:Add(50, 1) :: Roster.AddResult).unit
	r:Equip(c2.id, 1)
	r:Equip(c2.id, 106)
	local mergeWithItems = ((r:Add(50, 1) :: Roster.AddResult).merges[1]) :: Roster.Merge
	local merged = r:Units()[1]
	Check.equal(merged.id, holder.id, "the copy in slot 0 survives")
	Check.equal(merged.star, 2, "the three copies merged")
	Check.equal(#merged.items, 3, "the survivor keeps 3 items")
	Check.equal(merged.items[1], 102, "its own items stay first")
	Check.equal(merged.items[2], 135, "...in order")
	Check.equal(merged.items[3], 1, "the carried component fills the free slot")
	Check.equal(#mergeWithItems.overflowItems, 1, "what does not fit overflows (to the owner's bag)")
	Check.equal(mergeWithItems.overflowItems[1], 106, "the carried finished item")

	-- A carried component combines with a component the survivor holds.
	r = new(rules)
	local s1 = (r:Add(60, 1) :: Roster.AddResult).unit
	local s2 = (r:Add(60, 1) :: Roster.AddResult).unit
	r:Equip(s1.id, 2)
	r:Equip(s2.id, 4)
	local carryMerge = ((r:Add(60, 1) :: Roster.AddResult).merges[1]) :: Roster.Merge
	Check.equal(#carryMerge.combinations, 1, "the carried component combined")
	Check.equal(carryMerge.combinations[1].result, 124, "2 + 4 make 124")
	Check.equal((r:Find(s1.id) :: Roster.Unit).items[1], 124, "on the survivor")
	clean(r, "items after merge")
end
