--!strict
-- Mouse and touch on the 3D board, one code path for both. A press that moves less than DRAG_PIXELS is a TAP (select / place,
-- as in the debug client). Pressing on one of your units and moving drags it: the model follows the pointer, the hex or bench
-- slot under it lights gold (the move looks legal) or red (it does not), and the shop bar lights for a sale. The drop only
-- SENDS a request (`onDrop`); the model goes straight back to its spot and moves only when the server's next state says so.
-- Pointer input is read with UserInputService because a drag needs the pointer position every frame; it is UI-style input,
-- not a gameplay action for the Input Action System.
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Arena = require(script.Parent:WaitForChild("Arena"))
local BoardView = require(script.Parent:WaitForChild("BoardView"))

local DRAG_PIXELS = 8
local LIFT = 1.5
local VALID = Color3.fromRGB(255, 200, 60) -- gold, like the reference
local INVALID = Color3.fromRGB(240, 90, 90)

export type Target = Arena.Spot | "Sell"

export type Options = {
	unitAt: (spot: Arena.Spot) -> number?, -- your unit on that spot that may be picked up now
	canDrop: (unit: number, from: Arena.Spot, to: Arena.Spot) -> boolean, -- a hint only: the server decides
	overShop: (screen: Vector2) -> boolean, -- screen = GUI coordinates (inset included)
	onDrop: (unit: number, to: Target) -> (),
	onTap: (spot: Arena.Spot?) -> (),
	onDragChanged: (dragging: boolean, overShop: boolean, unit: number?) -> (), -- re-render highlights / the sell zone
}

type Press = { input: InputObject, from: Vector2, spot: Arena.Spot?, unit: number?, dragging: boolean }

local DragDrop = {}

local function same(a: Arena.Spot?, b: Arena.Spot?): boolean
	if a == nil or b == nil then
		return a == b
	end
	if a.kind == "Board" and b.kind == "Board" then
		return a.x == b.x and a.y == b.y
	elseif a.kind == "Bench" and b.kind == "Bench" then
		return a.slot == b.slot
	end
	return false
end

local function ray(screen: Vector3): Ray
	return workspace.CurrentCamera:ScreenPointToRay(screen.X, screen.Y)
end

local function guiPoint(screen: Vector3): Vector2
	local inset = GuiService:GetGuiInset()
	return Vector2.new(screen.X, screen.Y) + inset
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

function DragDrop.Start(arena: Arena.Arena, view: BoardView.BoardView, opts: Options)
	local press: Press? = nil

	local function target(input: InputObject): (Target?, boolean)
		if opts.overShop(guiPoint(input.Position)) then
			return "Sell", true
		end
		local r = ray(input.Position)
		return arena:Pick(r.Origin, r.Direction), false
	end

	local function follow(p: Press, input: InputObject)
		local unit = p.unit :: number
		local r = ray(input.Position)
		local model = view:Model(unit)
		local hit = Arena.GroundPoint(r.Origin, r.Direction)
		if model and hit then
			model:SetCFrame(CFrame.new(hit + Vector3.new(0, LIFT, 0)) * (model:Feet() - model:Feet().Position))
		end
		local to, shop = target(input)
		opts.onDragChanged(true, shop, unit)
		if to ~= nil and to ~= "Sell" and p.spot then
			local spot = to :: Arena.Spot
			local ok = not same(spot, p.spot) and opts.canDrop(unit, p.spot, spot)
			arena:Highlight(spot, if ok then VALID else INVALID)
		end
	end

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or press ~= nil or not isPointer(input) then
			return
		end
		local r = ray(input.Position)
		local spot = arena:Pick(r.Origin, r.Direction)
		press = {
			input = input,
			from = Vector2.new(input.Position.X, input.Position.Y),
			spot = spot,
			unit = if spot then opts.unitAt(spot) else nil,
			dragging = false,
		}
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		local p = press
		if p == nil or p.unit == nil then
			return
		end
		local mine = input == p.input
			or (
				p.input.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			)
		if not mine then
			return
		end
		if not p.dragging and (Vector2.new(input.Position.X, input.Position.Y) - p.from).Magnitude >= DRAG_PIXELS then
			p.dragging = true
			local lifted = view:Model(p.unit :: number)
			if lifted then
				lifted:Glow(Color3.fromRGB(255, 255, 255))
			end
		end
		if p.dragging then
			follow(p, input)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		local p = press
		if p == nil or input ~= p.input then
			return
		end
		press = nil
		if not p.dragging then
			opts.onTap(p.spot)
			return
		end
		local unit = p.unit :: number
		local to = target(input)
		local lifted = view:Model(unit)
		if lifted then
			lifted:Glow(nil)
		end
		view:Reset(unit)
		opts.onDragChanged(false, false, nil)
		if to == "Sell" then
			opts.onDrop(unit, "Sell")
		elseif to ~= nil and p.spot and not same(to :: Arena.Spot, p.spot) then
			opts.onDrop(unit, to :: Target)
		end
	end)
end

return DragDrop
