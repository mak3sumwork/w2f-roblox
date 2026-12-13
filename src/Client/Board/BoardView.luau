--!strict
-- Your units in the 3D world outside a replay: the board (your coordinates, rows 0..3 = side A) and the bench of the viewer's
-- side. Models are kept per unit id and rebuilt only when the champion, star or items change. A unit always stands where the
-- last server state put it: a drag moves the model for show, and `Show` puts it back.
local Arena = require(script.Parent:WaitForChild("Arena"))
local UnitModel = require(script.Parent:WaitForChild("UnitModel"))

export type UnitView = {
	id: number,
	champion: number,
	star: number,
	x: number,
	y: number,
	items: { number },
	bonusHealth: number?,
}

type Entry = { model: UnitModel.UnitModel, signature: string, unit: UnitView, home: CFrame }

local BoardView = {}
BoardView.__index = BoardView

export type BoardView = typeof(setmetatable(
	{} :: {
		folder: Folder,
		entries: { [number]: Entry },
	},
	BoardView
))

function BoardView.new(parent: Instance): BoardView
	local folder = Instance.new("Folder")
	folder.Name = "Roster"
	folder.Parent = parent
	return setmetatable({ folder = folder, entries = {} }, BoardView)
end

-- Feet CFrame on a spot, facing the other side of the arena.
function BoardView.Facing(position: Vector3, side: string): CFrame
	local forward = if side == "B" then Vector3.zAxis else -Vector3.zAxis
	return CFrame.lookAt(position, position + forward)
end

local function signature(u: UnitView): string
	return `{u.champion}:{u.star}:{table.concat(u.items, ",")}:{u.bonusHealth or 0}`
end

-- `board` is hidden while a replay owns the arena (showBoard = false); the bench always follows the viewer's side.
function BoardView.Show(self: BoardView, board: { UnitView }, bench: { UnitView }, side: string, showBoard: boolean)
	local wanted: { [number]: { unit: UnitView, home: CFrame } } = {}
	if showBoard then
		for _, u in board do
			wanted[u.id] = { unit = u, home = BoardView.Facing(Arena.HexPosition(u.x, u.y), side) }
		end
	end
	for _, u in bench do
		wanted[u.id] = { unit = u, home = BoardView.Facing(Arena.BenchPosition(u.x, side), side) }
	end
	for id, entry in self.entries do
		local w = wanted[id]
		if w == nil or signature(w.unit) ~= entry.signature then
			entry.model:Destroy()
			self.entries[id] = nil
		end
	end
	for id, w in wanted do
		local entry = self.entries[id]
		if entry == nil then
			entry = {
				model = UnitModel.new(self.folder, {
					champion = w.unit.champion,
					star = w.unit.star,
					items = w.unit.items,
					bonusHealth = w.unit.bonusHealth,
				}, true),
				signature = signature(w.unit),
				unit = w.unit,
				home = w.home,
			}
			self.entries[id] = entry
		end
		entry.unit = w.unit
		entry.home = w.home
		entry.model:SetCFrame(w.home)
		entry.model:SetHp(1)
	end
end

function BoardView.Model(self: BoardView, id: number): UnitModel.UnitModel?
	local entry = self.entries[id]
	return if entry then entry.model else nil
end

-- Lights the units whose champion is in `champions` (a hovered trait), or none.
function BoardView.Light(self: BoardView, champions: { [number]: boolean }?, color: Color3?)
	for _, entry in self.entries do
		local on = champions ~= nil and champions[entry.unit.champion] == true
		entry.model:Glow(if on then color else nil)
	end
end

-- The shown unit with this id (its last state), or nil.
function BoardView.Unit(self: BoardView, id: number): UnitView?
	local entry = self.entries[id]
	return if entry then entry.unit else nil
end

-- Puts a unit back where the last state has it (after a drag).
function BoardView.Reset(self: BoardView, id: number)
	local entry = self.entries[id]
	if entry then
		entry.model:SetCFrame(entry.home)
	end
end

return BoardView
