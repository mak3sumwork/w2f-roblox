--!strict
-- The trait tracker on the left (reference layout: right of the item column, 64 px rows): a square trait icon, a badge in
-- the tier's look (grey, bronze, silver, gold, radiant) holding the count, then the name and the breakpoints ("2 / 4 / 6",
-- reached ones lit). Active traits first (by tier, then count), then the ones short of their first breakpoint. Hover = the
-- trait's tooltip, and its units light up on the board and in the shop.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Look = require(script.Parent.Parent:WaitForChild("Look"))
local Style = require(script.Parent:WaitForChild("Style"))
local Tooltip = require(script.Parent:WaitForChild("Tooltip"))

local TraitTracker = {}

TraitTracker.X = 94
TraitTracker.WIDTH = 300
local ROW = 60
local GAP = 6

export type TraitTracker = { frame: Frame, Render: () -> () }

type Row = {
	button: TextButton,
	icon: Frame,
	badge: Frame,
	badgeStroke: UIStroke,
	gradient: UIGradient,
	count: TextLabel,
	name: TextLabel,
	steps: TextLabel,
}

function TraitTracker.new(root: Frame, ctx: any): TraitTracker
	local frame = Style.new("ScrollingFrame", {
		Name = "Traits",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(TraitTracker.X, 96),
		Size = UDim2.new(0, TraitTracker.WIDTH, 1, -96 - 300),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = root,
	}, { Style.list(Enum.FillDirection.Vertical, GAP) })

	local rows: { [string]: Row } = {}

	local function makeRow(name: string): Row
		local color = Look.TRAIT_COLOR[name] or Style.DIM
		local button: TextButton = Style.new("TextButton", {
			Name = `Trait{name}`,
			AutoButtonColor = false,
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, ROW),
			Parent = frame,
		})
		-- The trait's own icon square (placeholder glyph until the trait icons arrive).
		local icon = Style.new("Frame", {
			Name = "Icon",
			Position = UDim2.fromOffset(0, 3),
			Size = UDim2.fromOffset(54, 54),
			BackgroundColor3 = color:Lerp(Style.INK, 0.55),
			Parent = button,
		}, {
			Style.corner(4),
			Style.stroke(Style.LINE, 1.5, 0),
			Style.gradient(Color3.new(1, 1, 1), Color3.fromRGB(140, 140, 150)),
		})
		Style.Text(string.sub(name, 1, 1), 30, {
			FontFace = Style.DISPLAY_BOLD,
			TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35),
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = icon,
		})
		-- Tier badge with the count.
		local holder, badge, glyph = Style.Diamond(50, Style.TIER[0], "")
		holder.Position = UDim2.fromOffset(62, 5)
		holder.Parent = button
		local gradient = Style.new("UIGradient", { Rotation = 45, Enabled = false, Parent = badge }) :: UIGradient
		gradient.Color = Style.RADIANT
		local badgeStroke = badge:FindFirstChildOfClass("UIStroke") :: UIStroke
		glyph.TextSize = 22
		local label = Style.Text(name, 18, {
			Name = "TraitName",
			FontFace = Style.BODY_HEAVY,
			Position = UDim2.fromOffset(122, 7),
			Size = UDim2.new(1, -122, 0, 22),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = button,
		})
		Style.textStroke(0.3).Parent = label
		local steps = Style.Text("", 15, {
			Name = "Steps",
			FontFace = Style.BODY_BOLD,
			Position = UDim2.fromOffset(122, 31),
			Size = UDim2.new(1, -122, 0, 20),
			Parent = button,
		})
		Style.textStroke(0.3).Parent = steps
		local r: Row = {
			button = button,
			icon = icon,
			badge = badge,
			badgeStroke = badgeStroke,
			gradient = gradient,
			count = glyph,
			name = label,
			steps = steps,
		}
		local function show(pin: boolean?)
			ctx.tooltip:Show(`trait:{name}`, function(body: Frame)
				ctx.tips.trait(body, name)
			end, Tooltip.Of(button), pin)
		end
		button.MouseEnter:Connect(function()
			ctx.setTraitLit(name)
			show()
		end)
		button.MouseLeave:Connect(function()
			ctx.setTraitLit(nil)
			ctx.tooltip:Hide(`trait:{name}`)
		end)
		button.Activated:Connect(function()
			show(true)
		end)
		return r
	end

	local function render()
		local viewed = ctx.viewedPlayer()
		local list: { any } = if viewed then table.clone(viewed.traits) else {}
		local seen: { [string]: boolean } = {}
		for _, tr in list do
			seen[tr.name] = true
		end
		for name, r in rows do
			if not seen[name] then
				r.button:Destroy()
				rows[name] = nil
			end
		end
		local function tierOf(tr: any): number
			local d = Data.traits[tr.name]
			return if d then Style.TierOf(tr.tier, #d.breakpoints) else 0
		end
		table.sort(list, function(a: any, b: any): boolean
			if (a.tier > 0) ~= (b.tier > 0) then
				return a.tier > 0
			end
			local ta, tb = tierOf(a), tierOf(b)
			if ta ~= tb then
				return ta > tb
			end
			if a.count ~= b.count then
				return a.count > b.count
			end
			return a.name < b.name
		end)
		for i, tr in list do
			local r = rows[tr.name] or makeRow(tr.name)
			rows[tr.name] = r
			r.button.LayoutOrder = i
			local def = Data.traits[tr.name]
			local breakpoints: { number } = if def then def.breakpoints else {}
			local tier = tierOf(tr)
			local active = tr.tier > 0
			local color = Style.TIER[tier]
			r.badge.BackgroundColor3 = if tier == 4 then Color3.new(1, 1, 1) else color
			r.gradient.Enabled = tier == 4
			r.badgeStroke.Color = if active then Style.INK else Style.LINE
			r.count.Text = tostring(tr.count)
			r.count.TextColor3 = if active then Style.INK else Style.DIM
			r.icon.BackgroundTransparency = if active then 0 else 0.45
			r.name.TextColor3 = if active then Style.TEXT else Style.DIM
			local parts: { string } = {}
			for b, bp in breakpoints do
				local on = b <= tr.tier
				table.insert(parts, Style.Paint(tostring(bp), if on then Style.TEXT else Style.FAINT))
			end
			r.steps.Text = table.concat(parts, Style.Paint(" / ", Style.FAINT))
		end
	end

	return { frame = frame, Render = render }
end

return TraitTracker
