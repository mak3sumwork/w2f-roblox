--!strict
-- The Team Planner: every champion grouped by cost; click to add one to your plan (up to 10), click again to take it
-- out. The right side shows the planned team's traits with their breakpoints. Planned champions are tagged on shop cards
-- and the shop flashes when one appears. Client only: it never changes the game.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Atoms = require(script.Parent:WaitForChild("Atoms"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Look = require(script.Parent.Parent:WaitForChild("Look"))
local Style = require(script.Parent:WaitForChild("Style"))
local Tooltip = require(script.Parent:WaitForChild("Tooltip"))

local Planner = {}

Planner.MAX = 10
local TILE = Vector2.new(76, 92)

export type Planner = {
	frame: Frame,
	Open: () -> (),
	Close: () -> (),
	Toggle: () -> (),
	IsOpen: () -> boolean,
	Has: (champion: number) -> boolean,
	Changed: (listener: () -> ()) -> (),
}

function Planner.new(root: Frame, ctx: any): Planner
	local plan: { number } = {}
	local listeners: { () -> () } = {}

	local frame = Style.Panel({
		Name = "Planner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromOffset(1040, 640),
		Visible = false,
		ZIndex = 40,
		Parent = root,
	})
	local title = Style.Text("TEAM PLANNER", 26, {
		FontFace = Style.DISPLAY_BOLD,
		Position = UDim2.fromOffset(22, 14),
		Size = UDim2.fromOffset(300, 32),
		Parent = frame,
	})
	local _ = title
	local counter = Style.Text("0 / 10", 18, {
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.XP,
		Position = UDim2.fromOffset(212, 18),
		Size = UDim2.fromOffset(100, 26),
		Parent = frame,
	})
	local clear = Style.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -60, 0, 16),
		Size = UDim2.fromOffset(90, 30),
		TextSize = 15,
		Text = "Clear",
		Parent = frame,
	}, function()
		table.clear(plan)
		for _, l in listeners do
			l()
		end
	end)
	local _clear = clear
	local close = Style.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 16),
		Size = UDim2.fromOffset(32, 30),
		TextSize = 20,
		Text = "×",
		Parent = frame,
	}, function()
		frame.Visible = false
	end)
	local _close = close

	local grid = Style.new("ScrollingFrame", {
		Name = "Champions",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(22, 60),
		Size = UDim2.new(1, -22 - 300, 1, -76),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Style.LINE_HI,
		Parent = frame,
	}, { Style.list(Enum.FillDirection.Vertical, 10) })
	local side = Style.new("Frame", {
		Name = "Preview",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -18, 0, 60),
		Size = UDim2.new(0, 270, 1, -76),
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.35,
		Parent = frame,
	}, { Style.corner(8), Style.padding(12, 12, 10, 10), Style.list(Enum.FillDirection.Vertical, 6) })

	local tiles: { [number]: { stroke: UIStroke, check: Frame, shade: Frame } } = {}

	local function has(id: number): boolean
		return table.find(plan, id) ~= nil
	end

	local function refresh()
		counter.Text = `{#plan} / {Planner.MAX}`
		for id, t in tiles do
			local on = has(id)
			local def = Data.champions[id]
			t.stroke.Color = if on then Style.Cost(def.cost) else Style.LINE
			t.stroke.Thickness = if on then 3 else 1
			t.check.Visible = on
			t.shade.Visible = not on and #plan >= Planner.MAX
		end
		for _, c in side:GetChildren() do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		Style.Text(
			"PLANNED TRAITS",
			13,
			{ LayoutOrder = 0, FontFace = Style.BODY_HEAVY, TextColor3 = Style.DIM, Parent = side }
		)
		local counts: { [string]: number } = {}
		for _, id in plan do
			for _, t in Data.champions[id].traits do
				counts[t] = (counts[t] or 0) + 1
			end
		end
		local names: { string } = {}
		for name in counts do
			table.insert(names, name)
		end
		local function reachedOf(name: string): number
			local def = Data.traits[name]
			local reached = 0
			if def then
				for i, bp in def.breakpoints do
					if counts[name] >= bp then
						reached = i
					end
				end
			end
			return reached
		end
		table.sort(names, function(a: string, b: string): boolean
			local ra, rb = reachedOf(a), reachedOf(b)
			if (ra > 0) ~= (rb > 0) then
				return ra > 0
			end
			if counts[a] ~= counts[b] then
				return counts[a] > counts[b]
			end
			return a < b
		end)
		for i, name in names do
			local def = Data.traits[name]
			local reached = reachedOf(name)
			local tier = if def then Style.TierOf(reached, #def.breakpoints) else 0
			local row = Style.new("Frame", {
				LayoutOrder = i,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 30),
				Parent = side,
			})
			local badge =
				Style.Diamond(28, if reached > 0 then Style.TIER[tier] else Style.TIER[0], string.sub(name, 1, 1))
			badge.Parent = row
			local steps: { string } = {}
			if def then
				for b, bp in def.breakpoints do
					table.insert(
						steps,
						Style.Paint(
							tostring(bp),
							if b <= reached then Style.TIER[Style.TierOf(b, #def.breakpoints)] else Style.FAINT
						)
					)
				end
			end
			Style.Text(
				`<b>{counts[name]}</b>  {Style.Paint(name, (Look.TRAIT_COLOR[name] or Style.TEXT):Lerp(Style.TEXT, 0.3))}   {table.concat(
					steps,
					Style.Paint(" › ", Style.FAINT)
				)}`,
				15,
				{ Position = UDim2.fromOffset(36, 0), Size = UDim2.new(1, -36, 1, 0), Parent = row }
			)
		end
		if #names == 0 then
			Style.Paragraph("Click champions on the left to plan a team.", 15, {
				LayoutOrder = 1,
				TextColor3 = Style.FAINT,
				Parent = side,
			})
		end
	end

	-- Build the grid once: one row per cost.
	local byCost: { [number]: { number } } = {}
	for _, id in Data.championIds do
		local def = Data.champions[id]
		byCost[def.cost] = byCost[def.cost] or {}
		table.insert(byCost[def.cost], id)
	end
	for cost = 1, 5 do
		local ids = byCost[cost]
		if ids then
			table.sort(ids, function(a: number, b: number): boolean
				return Data.champions[a].name < Data.champions[b].name
			end)
			local section = Style.new("Frame", {
				LayoutOrder = cost,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -8, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Parent = grid,
			}, { Style.list(Enum.FillDirection.Vertical, 6) })
			Atoms.Price(cost, 18, Style.Cost(cost), { LayoutOrder = 0, Parent = section })
			local wrap = Style.new("Frame", {
				LayoutOrder = 1,
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Parent = section,
			}, {
				Style.new("UIGridLayout", {
					CellSize = UDim2.fromOffset(TILE.X, TILE.Y),
					CellPadding = UDim2.fromOffset(8, 8),
					SortOrder = Enum.SortOrder.LayoutOrder,
				}),
			})
			for i, id in ids do
				local def = Data.champions[id]
				local tile: TextButton = Style.new("TextButton", {
					LayoutOrder = i,
					AutoButtonColor = false,
					Text = "",
					BackgroundTransparency = 1,
					Parent = wrap,
				})
				local portrait = Atoms.Portrait(id, Vector2.new(TILE.X, TILE.X - 6), { Parent = tile })
				local stroke = Style.stroke(Style.LINE, 1, 0)
				stroke.Parent = portrait
				local check = Style.new("Frame", {
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -4, 0, 4),
					Size = UDim2.fromOffset(18, 18),
					BackgroundColor3 = Style.XP,
					Visible = false,
					Parent = portrait,
				}, { Style.round() })
				Style.Text("✓", 13, {
					FontFace = Style.BODY_HEAVY,
					TextColor3 = Style.INK,
					TextXAlignment = Enum.TextXAlignment.Center,
					Size = UDim2.fromScale(1, 1),
					Parent = check,
				})
				local shade = Style.new("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Style.INK,
					BackgroundTransparency = 0.5,
					Visible = false,
					Parent = portrait,
				}, { Style.corner(6) })
				Style.Text(def.name, 13, {
					FontFace = Style.BODY_BOLD,
					TextXAlignment = Enum.TextXAlignment.Center,
					Position = UDim2.fromOffset(0, TILE.X - 4),
					Size = UDim2.new(1, 0, 0, 18),
					TextTruncate = Enum.TextTruncate.AtEnd,
					Parent = tile,
				})
				tiles[id] = { stroke = stroke, check = check, shade = shade }
				tile.MouseEnter:Connect(function()
					ctx.tooltip:Show(`plan:{id}`, function(body: Frame)
						ctx.tips.unit(body, { champion = id, star = 1, items = {}, shop = true })
					end, Tooltip.Of(tile))
				end)
				tile.MouseLeave:Connect(function()
					ctx.tooltip:Hide(`plan:{id}`)
				end)
				tile.Activated:Connect(function()
					local at = table.find(plan, id)
					if at then
						table.remove(plan, at)
					elseif #plan < Planner.MAX then
						table.insert(plan, id)
					end
					for _, l in listeners do
						l()
					end
				end)
			end
		end
	end

	table.insert(listeners, refresh)
	refresh()

	return {
		frame = frame,
		Open = function()
			frame.Visible = true
		end,
		Close = function()
			frame.Visible = false
		end,
		Toggle = function()
			frame.Visible = not frame.Visible
		end,
		IsOpen = function(): boolean
			return frame.Visible
		end,
		Has = has,
		Changed = function(listener: () -> ())
			table.insert(listeners, listener)
		end,
	}
end

return Planner
