--!strict
-- The one floating tooltip of the HUD. Hover shows it (after a short delay, so sweeping the mouse across the shop does not
-- flicker), a click pins it (it stays, with a close mark, until you click elsewhere or pin something else), and on touch a
-- hold shows it. It is placed beside the thing it explains (right of it, else left, else above), clamped to the screen,
-- and never covers that thing. It fades in and out as one piece (CanvasGroup).
local RunService = game:GetService("RunService")

local Style = require(script.Parent:WaitForChild("Style"))

export type Anchor = { position: Vector2, size: Vector2 } -- screen pixels (AbsolutePosition / AbsoluteSize)

export type Builder = (body: Frame) -> ()

local Tooltip = {}
Tooltip.__index = Tooltip

local WIDTH = 360
local GAP = 12
local EDGE = 10

export type Tooltip = typeof(setmetatable(
	{} :: {
		root: Frame, -- the scaled HUD root (design pixels)
		scale: () -> number,
		group: CanvasGroup,
		body: Frame,
		close: TextButton,
		owner: any,
		pinned: boolean,
		anchor: Anchor?,
		token: number,
		visible: boolean,
	},
	Tooltip
))

function Tooltip.new(root: Frame, scale: () -> number): Tooltip
	local group = Style.new("CanvasGroup", {
		Name = "Tooltip",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 50,
		Parent = root,
	})
	local panel = Style.Panel({
		Name = "Panel",
		Size = UDim2.fromOffset(WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(14, 17, 28),
		BackgroundTransparency = 0.02,
		Parent = group,
	})
	local body = Style.new("Frame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = panel,
	}, {
		Style.padding(14, 14, 12, 14),
		Style.list(Enum.FillDirection.Vertical, 8),
	})
	local close = Style.new("TextButton", {
		Name = "Close",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = Style.RAISED,
		BackgroundTransparency = 0.2,
		Text = "×",
		FontFace = Style.BODY_HEAVY,
		TextSize = 18,
		TextColor3 = Style.DIM,
		Visible = false,
		ZIndex = 3,
		Parent = panel,
	}, { Style.round() })
	local self = setmetatable({
		root = root,
		scale = scale,
		group = group,
		body = body,
		close = close,
		owner = nil,
		pinned = false,
		anchor = nil,
		token = 0,
		visible = false,
	}, Tooltip)
	close.Activated:Connect(function()
		self:Unpin()
	end)
	return self
end

-- Places the tooltip beside the anchor once its height is known.
function Tooltip._place(self: Tooltip)
	local anchor = self.anchor
	if anchor == nil then
		return
	end
	local s = self.scale()
	local rootAt = self.root.AbsolutePosition
	local view = self.root.AbsoluteSize / s
	local at = (anchor.position - rootAt) / s
	local size = anchor.size / s
	local w, h = WIDTH, self.group.AbsoluteSize.Y / s
	local x: number
	local y = at.Y + size.Y / 2 - h / 2
	if at.X + size.X + GAP + w <= view.X - EDGE then
		x = at.X + size.X + GAP
	elseif at.X - GAP - w >= EDGE then
		x = at.X - GAP - w
	else
		x = at.X + size.X / 2 - w / 2
		y = at.Y - GAP - h
		if y < EDGE then
			y = at.Y + size.Y + GAP
		end
	end
	x = math.clamp(x, EDGE, math.max(EDGE, view.X - w - EDGE))
	y = math.clamp(y, EDGE, math.max(EDGE, view.Y - h - EDGE))
	self.group.Position = UDim2.fromOffset(math.floor(x + 0.5), math.floor(y + 0.5))
end

-- Shows content for `owner` (any key: the hovered thing). A pinned tooltip ignores hovers of other owners.
function Tooltip.Show(self: Tooltip, owner: any, build: Builder, anchor: Anchor, pin: boolean?)
	if self.pinned and not pin and owner ~= self.owner then
		return
	end
	self.token += 1
	local token = self.token
	self.owner = owner
	self.anchor = anchor
	if pin then
		self.pinned = true
	end
	for _, child in self.body:GetChildren() do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
	build(self.body)
	self.close.Visible = self.pinned
	self.group.Visible = true
	-- Measure after layout, then place and fade in.
	task.defer(function()
		if token ~= self.token then
			return
		end
		RunService.RenderStepped:Wait()
		if token ~= self.token then
			return
		end
		self:_place()
		if not self.visible then
			self.visible = true
			Style.tween(self.group, 0.12, { GroupTransparency = 0 })
		end
	end)
end

-- Hides it if `owner` (nil = anyone) is what it shows and it is not pinned.
function Tooltip.Hide(self: Tooltip, owner: any?)
	if self.pinned or (owner ~= nil and owner ~= self.owner) then
		return
	end
	self:_hide()
end

function Tooltip._hide(self: Tooltip)
	self.token += 1
	local token = self.token
	self.owner = nil
	self.visible = false
	local t = Style.tween(self.group, 0.1, { GroupTransparency = 1 })
	t.Completed:Connect(function()
		if token == self.token then
			self.group.Visible = false
		end
	end)
end

function Tooltip.Unpin(self: Tooltip)
	self.pinned = false
	self:_hide()
end

function Tooltip.Pinned(self: Tooltip): boolean
	return self.pinned
end

function Tooltip.Owner(self: Tooltip): any
	return self.owner
end

-- Rebuilds the current content in place (the state changed under an open tooltip).
function Tooltip.Refresh(self: Tooltip, owner: any, build: Builder)
	if self.owner ~= owner or not self.group.Visible then
		return
	end
	local anchor = self.anchor
	if anchor then
		self:Show(owner, build, anchor, self.pinned)
	end
end

-- Is a screen point over the tooltip (clicks there must not unpin it)?
function Tooltip.Contains(self: Tooltip, point: Vector2): boolean
	if not self.group.Visible then
		return false
	end
	local at, size = self.group.AbsolutePosition, self.group.AbsoluteSize
	return point.X >= at.X and point.X <= at.X + size.X and point.Y >= at.Y and point.Y <= at.Y + size.Y
end

-- The anchor of a GuiObject.
function Tooltip.Of(gui: GuiObject): Anchor
	return { position = gui.AbsolutePosition, size = gui.AbsoluteSize }
end

return Tooltip
