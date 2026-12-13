--!strict
-- Your items (the bag) as tokens in the far-left column (ten slots from the top; more items wrap to a second column). Drag a token onto a unit to give it the item
-- (onto another component to combine the two); while dragging, the unit's hex lights and a label says what happens
-- ("Gives Bone a Wardplate", "Makes Final Rampart"). Tap a token to pick it, then tap a unit (the old way still works).
-- Hover = the item tooltip with its recipe hints.
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Atoms = require(script.Parent:WaitForChild("Atoms"))
local Style = require(script.Parent:WaitForChild("Style"))
local Tooltip = require(script.Parent:WaitForChild("Tooltip"))

local ItemBench = {}

local TOKEN = 57
local GAP = 7
local SLOTS = 10
local DRAG_PIXELS = 8

export type ItemBench = { frame: Frame, Render: () -> (), Dragging: () -> boolean }

local function guiPoint(input: InputObject): Vector2
	local inset = GuiService:GetGuiInset()
	return Vector2.new(input.Position.X, input.Position.Y) + inset
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

function ItemBench.new(root: Frame, ctx: any): ItemBench
	-- The reference's far-left column: ten slots from the top (empty ones show as dark sockets).
	local frame = Style.new("Frame", {
		Name = "Items",
		Position = UDim2.fromOffset(13, 96),
		Size = UDim2.fromOffset(TOKEN, SLOTS * (TOKEN + GAP)),
		BackgroundTransparency = 1,
		Parent = root,
	})
	for k = 1, SLOTS do
		Style.new("Frame", {
			Name = `Socket{k}`,
			Position = UDim2.fromOffset(0, (k - 1) * (TOKEN + GAP)),
			Size = UDim2.fromOffset(TOKEN, TOKEN),
			BackgroundColor3 = Style.INK,
			BackgroundTransparency = 0.45,
			Parent = frame,
		}, { Style.corner(6), Style.stroke(Style.LINE, 1, 0.4) })
	end
	local ghost: Frame? = nil
	local hint = Style.Text("", 15, {
		Name = "DropHint",
		FontFace = Style.BODY_HEAVY,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 26),
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.1,
		Visible = false,
		ZIndex = 60,
		Parent = root,
	}, { Style.corner(13), Style.padding(10, 10, 0, 0), Style.stroke(Style.GOLD, 1, 0.3) })
	local dragging = false
	local signature = ""

	local function toDesign(point: Vector2): Vector2
		return (point - root.AbsolutePosition) / ctx.scale()
	end

	local function render()
		local you = ctx.you()
		local bag: { number } = if you then you.bag else {}
		local selected: number? = ctx.itemSelected()
		local sig = `{table.concat(bag, ",")}|{selected or 0}`
		if sig == signature then
			return
		end
		signature = sig
		for _, c in frame:GetChildren() do
			if c:IsA("GuiButton") then
				c:Destroy()
			end
		end
		for index, id in bag do
			local button: TextButton = Style.new("TextButton", {
				Name = `Bag{index}`,
				LayoutOrder = index,
				AutoButtonColor = false,
				Text = "",
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(
					((index - 1) // SLOTS) * (TOKEN + GAP),
					((index - 1) % SLOTS) * (TOKEN + GAP)
				),
				Size = UDim2.fromOffset(TOKEN, TOKEN),
				ZIndex = 2,
				Parent = frame,
			})
			local token = Atoms.ItemToken(id, TOKEN, { Parent = button, Size = UDim2.fromScale(1, 1) })
			local scale = Style.new("UIScale", { Parent = token }) :: UIScale
			if selected == index then
				Style.stroke(Style.GOLD, 3, 0).Parent = button
				Style.corner(10).Parent = button
				scale.Scale = 1.06
			end
			local function others(): { number }
				local out: { number } = {}
				for i, other in bag do
					if i ~= index then
						table.insert(out, other)
					end
				end
				return out
			end
			button.MouseEnter:Connect(function()
				if dragging then
					return
				end
				Style.tween(scale, 0.1, { Scale = 1.08 })
				ctx.tooltip:Show(`item:{index}`, function(body: Frame)
					ctx.tips.item(body, id, others())
				end, Tooltip.Of(button))
			end)
			button.MouseLeave:Connect(function()
				Style.tween(scale, 0.1, { Scale = if ctx.itemSelected() == index then 1.06 else 1 })
				ctx.tooltip:Hide(`item:{index}`)
			end)

			-- Press: a tap selects, a drag carries the token.
			button.InputBegan:Connect(function(input: InputObject)
				if not isPointer(input) or dragging then
					return
				end
				local from = guiPoint(input)
				local moved = false
				local moveConn: RBXScriptConnection? = nil
				local endConn: RBXScriptConnection? = nil
				local function follow(point: Vector2)
					local g = ghost
					if g == nil then
						return
					end
					local at = toDesign(point)
					g.Position = UDim2.fromOffset(at.X, at.Y)
					local text: string? = ctx.previewItem(id, point)
					hint.Visible = text ~= nil
					hint.Text = text or ""
					hint.Position = UDim2.fromOffset(at.X + TOKEN * 0.7, at.Y - 13)
				end
				moveConn = UserInputService.InputChanged:Connect(function(change: InputObject)
					local mine = change == input
						or (
							input.UserInputType == Enum.UserInputType.MouseButton1
							and change.UserInputType == Enum.UserInputType.MouseMovement
						)
					if not mine then
						return
					end
					local point = guiPoint(change)
					if not moved and (point - from).Magnitude >= DRAG_PIXELS then
						moved = true
						dragging = true
						ctx.tooltip:Hide()
						local g = Atoms.ItemToken(id, TOKEN, {
							Name = "DragGhost",
							AnchorPoint = Vector2.new(0.5, 0.5),
							ZIndex = 59,
							Parent = root,
						})
						for _, d in g:GetDescendants() do
							if d:IsA("GuiObject") then
								d.ZIndex = 59
							end
						end
						ghost = g
						token.Visible = false
					end
					if moved then
						follow(point)
					end
				end)
				endConn = UserInputService.InputEnded:Connect(function(ended: InputObject)
					if ended ~= input then
						return
					end
					if moveConn then
						moveConn:Disconnect()
					end
					if endConn then
						endConn:Disconnect()
					end
					local point = guiPoint(ended)
					if moved then
						dragging = false
						local g = ghost
						if g then
							g:Destroy()
						end
						ghost = nil
						hint.Visible = false
						token.Visible = true
						ctx.dropItem(index, id, point)
					else
						ctx.selectItem(index, id)
					end
				end)
			end)
		end
	end

	return {
		frame = frame,
		Render = render,
		Dragging = function(): boolean
			return dragging
		end,
	}
end

return ItemBench
