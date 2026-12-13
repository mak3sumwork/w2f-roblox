--!strict
-- A player's units: the bench and the 7 x 4 board, 3-copy star-ups and item slots (C++ `UnitRoster`).
-- Pure bookkeeping: no gold, no pool, no listeners (PlayerState does those). `CheckInvariants` proves the tables agree.
--
-- Board coordinates are the player's own: x 0..6, y 0..3 with y = 3 the front row. Bench slots are x 0..benchSlots-1, y 0.

export type Location = "Bench" | "Board"
export type Result =
	"Ok"
	| "WrongPhase"
	| "PlayerEliminated"
	| "NotEnoughGold"
	| "InvalidSlot"
	| "EmptySlot"
	| "RosterFull"
	| "BoardFull"
	| "MaxLevel"
	| "InvalidUnit"
	| "ItemsFull"
	| "InvalidItem"
	| "NoRecipe"
	| "UnitInCombat"
	| "PlantLocked" -- plants stay on the board: never benched or sold
	| "AlreadyHasTrait" -- an emblem of a trait the unit already has
	| "NoOffer" -- no offer to pick from (Hexagon modules, Najmi prototypes, the special shop slot)

export type Unit = {
	id: number,
	champion: number,
	star: number,
	location: Location,
	x: number,
	y: number,
	items: { number }, -- item ids, at most maxItems, in slot order
	bonusHealth: number, -- permanent max Health it earned in fights (Grow events); a star-up keeps every copy's
	slots: number, -- board slots it takes (the Phaisa Queen: 2)
	plant: boolean, -- a Nature plant: on the board without taking a slot, never benched, sold or merged
}

-- Three copies became one. `consumed` are the two that vanished; `upgraded` is the survivor afterwards.
export type Merge = {
	upgraded: Unit,
	consumed: { number },
	fromStar: number,
	overflowItems: { number }, -- items of the consumed copies that did not fit: they go to the owner's bag
	combinations: { Combination },
}

export type Combination = { first: number, second: number, result: number }

local Items = require("../Engine/Items")

export type Move = {
	unit: number,
	fromLocation: Location,
	fromX: number,
	fromY: number,
	location: Location,
	x: number,
	y: number,
}

export type AddResult = { unit: Unit, placed: boolean, merges: { Merge } }

type Fields = {
	owner: number,
	benchSlots: number,
	columns: number,
	rows: number,
	maxItems: number,
	capacity: number,
	nextSerial: number,
	units: { Unit },
	bench: { [number]: number }, -- slot -> unit id
	board: { [number]: number }, -- y * columns + x -> unit id
	rules: Items.Rules?,
}

export type Options = {
	owner: number,
	benchSlots: number,
	columns: number,
	rows: number,
	maxItems: number,
	rules: Items.Rules?, -- nil: items only take slots, nothing combines
}

local MAX_STAR = 3
local SERIAL_BASE = 100000 -- unit ids are owner * SERIAL_BASE + serial: unique in the whole match

local Roster = {}
Roster.__index = Roster

export type Roster = typeof(setmetatable({} :: Fields, Roster))

function Roster.new(options: Options): Roster
	local self: Fields = {
		owner = options.owner,
		benchSlots = options.benchSlots,
		columns = options.columns,
		rows = options.rows,
		maxItems = options.maxItems,
		capacity = options.columns * options.rows,
		nextSerial = 1,
		units = {},
		bench = {},
		board = {},
		rules = options.rules,
	}
	return setmetatable(self, Roster)
end

-- ---- Queries ----

function Roster.Units(self: Roster): { Unit }
	return self.units
end

function Roster.Find(self: Roster, id: number): Unit?
	for _, u in self.units do
		if u.id == id then
			return u
		end
	end
	return nil
end

function Roster.InRange(self: Roster, location: Location, x: number, y: number): boolean
	if location == "Bench" then
		return y == 0 and x >= 0 and x < self.benchSlots and x // 1 == x
	end
	return x >= 0 and x < self.columns and y >= 0 and y < self.rows and x // 1 == x and y // 1 == y
end

function Roster.At(self: Roster, location: Location, x: number, y: number): Unit?
	if not self:InRange(location, x, y) then
		return nil
	end
	local id = if location == "Bench" then self.bench[x] else self.board[y * self.columns + x]
	return if id then self:Find(id) else nil
end

function Roster.BenchCount(self: Roster): number
	local n = 0
	for _, u in self.units do
		if u.location == "Bench" then
			n += 1
		end
	end
	return n
end

-- Board slots in use: every fielded unit's slots, plants excluded.
function Roster.BoardCount(self: Roster): number
	local n = 0
	for _, u in self.units do
		if u.location == "Board" and not u.plant then
			n += u.slots
		end
	end
	return n
end

function Roster.BoardCapacity(self: Roster): number
	return self.capacity
end

function Roster.SetBoardCapacity(self: Roster, capacity: number)
	self.capacity = math.clamp(capacity, 0, self.columns * self.rows)
end

function Roster.CountOf(self: Roster, champion: number, star: number): number
	local n = 0
	for _, u in self.units do
		if u.champion == champion and u.star == star and not u.plant then
			n += 1
		end
	end
	return n
end

local function hasFreeSlot(self: Roster): boolean
	return self:BenchCount() < self.benchSlots or self:BoardCount() < self.capacity
end

-- Would Add succeed? A free spot, or the unit completes a set of three (it merges without ever taking a slot).
function Roster.CanAdd(self: Roster, champion: number, star: number): boolean
	if star < 1 or star > MAX_STAR then
		return false
	end
	return hasFreeSlot(self) or (star < MAX_STAR and self:CountOf(champion, star) >= 2)
end

-- ---- Placement helpers ----

local function cellKey(self: Roster, x: number, y: number): number
	return y * self.columns + x
end

local function place(self: Roster, u: Unit, location: Location, x: number, y: number)
	if location == "Bench" then
		self.bench[x] = u.id
	else
		self.board[cellKey(self, x, y)] = u.id
	end
	u.location, u.x, u.y = location, x, y
end

local function unplace(self: Roster, u: Unit)
	if u.location == "Bench" then
		if self.bench[u.x] == u.id then
			self.bench[u.x] = nil
		end
	elseif self.board[cellKey(self, u.x, u.y)] == u.id then
		self.board[cellKey(self, u.x, u.y)] = nil
	end
end

-- First free bench slot; with the bench full, the first free board cell (row by row from y = 0) under the capacity.
local function placeInFirstFree(self: Roster, u: Unit): boolean
	for slot = 0, self.benchSlots - 1 do
		if self.bench[slot] == nil then
			place(self, u, "Bench", slot, 0)
			return true
		end
	end
	if self:BoardCount() + u.slots > self.capacity then
		return false
	end
	for y = 0, self.rows - 1 do
		for x = 0, self.columns - 1 do
			if self.board[cellKey(self, x, y)] == nil then
				place(self, u, "Board", x, y)
				return true
			end
		end
	end
	return false
end

-- Which copy survives a merge: units on the board first (a merge never pulls a fielded unit off the board), then the
-- lower row, then the lower column; bench units by slot; a unit with no slot yet last.
local function rank(u: Unit, placed: boolean): (number, number, number)
	if not placed then
		return 2, 0, 0
	elseif u.location == "Board" then
		return 0, u.y, u.x
	end
	return 1, 0, u.x
end

-- Puts an item on a unit. A component combines with the FIRST component the unit holds (both are consumed, the result
-- takes the partner's slot; this works even at the item limit); if that pair has no recipe the answer is NoRecipe and
-- nothing changes. Anything else takes a free slot (ItemsFull when there is none).
local function placeItem(self: Roster, u: Unit, item: number): (Result, Combination?)
	local rules = self.rules
	if rules and rules.isComponent(item) then
		for i, held in u.items do
			if rules.isComponent(held) then
				local made = rules.recipe(held, item)
				if made == nil then
					return "NoRecipe", nil
				end
				u.items[i] = made
				return "Ok", { first = held, second = item, result = made }
			end
		end
	end
	if #u.items < self.maxItems then
		table.insert(u.items, item)
		return "Ok", nil
	end
	return "ItemsFull", nil
end

-- ---- Mutations ----

local function removeById(self: Roster, id: number): Unit?
	for i, u in self.units do
		if u.id == id then
			unplace(self, u)
			table.remove(self.units, i)
			return u
		end
	end
	return nil
end

-- One merge of three copies (lowest star first). The caller loops, so nine 1-stars cascade into a 3-star.
local function mergeOnce(self: Roster, champion: number, pending: Unit?): Merge?
	for star = 1, MAX_STAR - 1 do
		local candidates: { Unit } = {}
		for _, u in self.units do
			if u.champion == champion and u.star == star then
				table.insert(candidates, u)
			end
		end
		if #candidates >= 3 then
			table.sort(candidates, function(a, b)
				local ga, ya, xa = rank(a, a ~= pending)
				local gb, yb, xb = rank(b, b ~= pending)
				if ga ~= gb then
					return ga < gb
				elseif ya ~= yb then
					return ya < yb
				end
				return xa < xb
			end)
			local survivor = candidates[1]
			local carried: { number } = {}
			local consumed: { number } = {}
			for i = 2, 3 do
				local c = candidates[i]
				for _, item in c.items do
					table.insert(carried, item)
				end
				table.insert(consumed, c.id)
				survivor.bonusHealth += c.bonusHealth
				removeById(self, c.id)
			end
			survivor.star = star + 1
			local merge: Merge =
				{ upgraded = survivor, consumed = consumed, fromStar = star, overflowItems = {}, combinations = {} }
			for _, item in carried do
				local result, combo = placeItem(self, survivor, item)
				if result ~= "Ok" then
					table.insert(merge.overflowItems, item)
				elseif combo then
					table.insert(merge.combinations, combo)
				end
			end
			return merge
		end
	end
	return nil
end

-- Adds a new unit (first free bench slot, else the board) and merges as far as it can. A unit that completes a set of
-- three merges on arrival without ever taking a slot. Returns nil if CanAdd is false. `unit` is the new unit as first
-- placed (`placed` false if it merged on arrival); merges are listed in the order they happened.
function Roster.Add(self: Roster, champion: number, star: number): AddResult?
	if not self:CanAdd(champion, star) then
		return nil
	end
	local u: Unit = {
		id = self.owner * SERIAL_BASE + self.nextSerial,
		champion = champion,
		star = star,
		location = "Bench",
		x = -1,
		y = -1,
		items = {},
		bonusHealth = 0,
		slots = 1,
		plant = false,
	}
	self.nextSerial += 1
	local placed = placeInFirstFree(self, u)
	table.insert(self.units, u)
	local result: AddResult = { unit = table.clone(u), placed = placed, merges = {} }
	local merge = mergeOnce(self, champion, if placed then nil else u)
	while merge do
		table.insert(result.merges, merge)
		merge = mergeOnce(self, champion, nil)
	end
	for _, unit in self.units do
		assert(unit.x >= 0, "Roster: an unplaced unit survived Add")
	end
	return result
end

-- Moves a unit. An empty target is a plain move; an occupied one swaps the two. A bench -> board move onto an empty
-- cell fails with BoardFull at capacity; swaps never change the board population.
function Roster.Move(self: Roster, id: number, location: Location, x: number, y: number): (Result, { Move })
	if not self:InRange(location, x, y) then
		return "InvalidSlot", {}
	end
	local u = self:Find(id)
	if u == nil then
		return "InvalidUnit", {}
	end
	if u.location == location and u.x == x and u.y == y then
		return "Ok", {}
	end
	local first: Move =
		{ unit = u.id, fromLocation = u.location, fromX = u.x, fromY = u.y, location = location, x = x, y = y }
	local other = self:At(location, x, y)
	if (u.plant and location ~= "Board") or (other and other.plant and u.location ~= "Board") then
		return "PlantLocked", {}
	end
	-- Board slots after the move (a swap can change them when the two take different slots).
	local count = self:BoardCount()
	local function slotsOf(unit: Unit): number
		return if unit.plant then 0 else unit.slots
	end
	if u.location ~= "Board" and location == "Board" then
		count += slotsOf(u) - (if other then slotsOf(other) else 0)
	elseif u.location == "Board" and location ~= "Board" and other then
		count += slotsOf(other) - slotsOf(u)
	end
	if count > self.capacity and count > self:BoardCount() then
		return "BoardFull", {}
	end
	if other == nil then
		unplace(self, u)
		place(self, u, location, x, y)
		return "Ok", { first }
	end
	local second: Move = {
		unit = other.id,
		fromLocation = other.location,
		fromX = other.x,
		fromY = other.y,
		location = u.location,
		x = u.x,
		y = u.y,
	}
	unplace(self, u)
	unplace(self, other)
	place(self, u, location, x, y)
	place(self, other, second.location, second.x, second.y)
	return "Ok", { first, second }
end

-- A unit that never comes from the pool: a plant on a free board cell (x, y), or a reward (bench first, then the board)
-- that takes `slots` board slots. Nil if there is no room.
function Roster.AddSpecial(self: Roster, champion: number, slots: number, plant: boolean, x: number?, y: number?): Unit?
	local u: Unit = {
		id = self.owner * SERIAL_BASE + self.nextSerial,
		champion = champion,
		star = 1,
		location = "Bench",
		x = -1,
		y = -1,
		items = {},
		bonusHealth = 0,
		slots = slots,
		plant = plant,
	}
	if plant then
		if x == nil or y == nil or not self:InRange("Board", x, y) or self:At("Board", x, y) ~= nil then
			return nil
		end
		place(self, u, "Board", x, y)
	elseif not placeInFirstFree(self, u) then
		return nil
	end
	self.nextSerial += 1
	table.insert(self.units, u)
	return u
end

-- Removes a unit and frees its slot. Returns it (nil if the id is unknown).
function Roster.Remove(self: Roster, id: number): Unit?
	return removeById(self, id)
end

function Roster.Equip(self: Roster, id: number, item: number): (Result, Combination?)
	local u = self:Find(id)
	if u == nil then
		return "InvalidUnit", nil
	end
	return placeItem(self, u, item)
end

-- Takes the item in `slot` (1-based) off the unit; later items move up one slot.
function Roster.Unequip(self: Roster, id: number, slot: number): (Result, number?)
	local u = self:Find(id)
	if u == nil then
		return "InvalidUnit", nil
	end
	if u.items[slot] == nil then
		return "InvalidSlot", nil
	end
	return "Ok", table.remove(u.items, slot)
end

-- A permanent max Health gain for a unit (a fight's Grow event). False if the unit is gone.
function Roster.Grow(self: Roster, id: number, amount: number): boolean
	local u = self:Find(id)
	if u == nil or amount <= 0 then
		return false
	end
	u.bonusHealth += amount
	return true
end

-- An independent copy (to try an action out without changing the real roster).
function Roster.Clone(self: Roster): Roster
	local units: { Unit } = {}
	for i, u in self.units do
		local copy = table.clone(u)
		copy.items = table.clone(u.items)
		units[i] = copy
	end
	local fields: Fields = {
		owner = self.owner,
		benchSlots = self.benchSlots,
		columns = self.columns,
		rows = self.rows,
		maxItems = self.maxItems,
		capacity = self.capacity,
		nextSerial = self.nextSerial,
		units = units,
		bench = table.clone(self.bench),
		board = table.clone(self.board),
		rules = self.rules,
	}
	return setmetatable(fields, Roster)
end

function Roster.Clear(self: Roster)
	self.units = {}
	self.bench = {}
	self.board = {}
end

-- ---- Diagnostics ----

-- Every inconsistency between the units and the occupancy tables (empty = consistent).
function Roster.CheckInvariants(self: Roster): { string }
	local errors: { string } = {}
	local seen: { [number]: boolean } = {}
	local cells = 0
	for _, u in self.units do
		local name = `unit {u.id}`
		if seen[u.id] then
			table.insert(errors, `{name}: duplicate id`)
		end
		seen[u.id] = true
		if u.id // SERIAL_BASE ~= self.owner then
			table.insert(errors, `{name}: not owned by player {self.owner}`)
		end
		if u.star < 1 or u.star > MAX_STAR then
			table.insert(errors, `{name}: star {u.star}`)
		end
		if #u.items > self.maxItems then
			table.insert(errors, `{name}: {#u.items} items`)
		end
		if not self:InRange(u.location, u.x, u.y) then
			table.insert(errors, `{name}: not placed`)
		elseif (self:At(u.location, u.x, u.y) or {} :: any).id ~= u.id then
			table.insert(errors, `{name}: its cell holds someone else`)
		end
		if u.star < MAX_STAR and self:CountOf(u.champion, u.star) > 2 then
			table.insert(errors, `{name}: 3 or more {u.star}-star copies of champion {u.champion} did not merge`)
		end
	end
	for _ in self.bench do
		cells += 1
	end
	for _ in self.board do
		cells += 1
	end
	if cells ~= #self.units then
		table.insert(errors, `{cells} occupied cells for {#self.units} units`)
	end
	return errors
end

return Roster
