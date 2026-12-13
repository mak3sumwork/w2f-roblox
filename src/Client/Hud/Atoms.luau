--!strict
-- Small pieces the HUD repeats everywhere: a champion portrait (placeholder art: cost-coloured plate, the trait colour as a
-- light from below, initials), an item token (kind-coloured square, initials), a trait chip (diamond + name) and star
-- pips. Each is a plain Frame sized by the caller, so R6.5 can swap the placeholder for an image without moving anything.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Look = require(script.Parent.Parent:WaitForChild("Look"))
local Style = require(script.Parent:WaitForChild("Style"))

local Atoms = {}

Atoms.STAR = {
	Color3.fromRGB(214, 150, 98),
	Color3.fromRGB(206, 218, 236),
	Color3.fromRGB(255, 212, 84),
}

local ITEM_KIND: { [string]: Color3 } = {
	Component = Color3.fromRGB(120, 134, 160),
	Item = Color3.fromRGB(214, 168, 76),
	Catalyst = Color3.fromRGB(110, 210, 150),
	Emblem = Color3.fromRGB(170, 130, 240),
	Prototype = Color3.fromRGB(255, 130, 200),
	Consumable = Color3.fromRGB(220, 220, 230),
}

function Atoms.Champion(id: number): any
	return Data.champions[id] or Data.specials[id] or Data.monsters[id]
end

-- Champion portrait placeholder. `size` = (w, h) in design pixels.
function Atoms.Portrait(champion: number, size: Vector2, props: Style.Props?): Frame
	local def = Atoms.Champion(champion)
	local cost = if def then def.cost else 0
	local tint = Look.Color(champion)
	local base = Style.Cost(cost)
	local frame = Style.new("Frame", {
		Name = "Portrait",
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = base,
		ClipsDescendants = true,
	}, { Style.corner(6) })
	-- The trait colour rising from below, the cost colour above.
	Style.new("Frame", {
		Name = "Glow",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = frame,
	}, {
		Style.corner(6),
		Style.new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, base:Lerp(Color3.new(1, 1, 1), 0.12)),
				ColorSequenceKeypoint.new(0.6, base),
				ColorSequenceKeypoint.new(0.85, base:Lerp(tint, 0.18)),
				ColorSequenceKeypoint.new(1, base:Lerp(Style.INK, 0.35)),
			}),
		}),
	})
	Style.Text(if def then Style.Initials(def.name) else "?", math.floor(size.Y * 0.5), {
		Name = "Initials",
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Color3.new(1, 1, 1),
		TextTransparency = 0.72,
		Parent = frame,
	})
	if props then
		for k, v in props do
			(frame :: any)[k] = v
		end
	end
	return frame
end

function Atoms.ItemColor(id: number): Color3
	local def = Data.items[id]
	if def == nil then
		return Style.FAINT
	end
	if def.kind == "Emblem" and def.trait then
		return Look.TRAIT_COLOR[def.trait] or ITEM_KIND.Emblem
	end
	return ITEM_KIND[def.kind or (if def.component then "Component" else "Item")] or ITEM_KIND.Item
end

-- Item token: a rounded square in the item's kind colour with its initials.
function Atoms.ItemToken(id: number, size: number, props: Style.Props?): Frame
	local def = Data.items[id]
	local color = Atoms.ItemColor(id)
	local frame = Style.new("Frame", {
		Name = "Item",
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = color:Lerp(Style.INK, 0.35),
	}, {
		Style.corner(math.max(3, math.floor(size * 0.2))),
		Style.stroke(color, if size >= 30 then 1.5 else 1, 0),
		Style.gradient(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 160)),
	})
	Style.Text(if def then Style.Initials(def.name) else "?", math.floor(size * 0.42), {
		Name = "Initials",
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Color3.new(1, 1, 1),
		Parent = frame,
	})
	if props then
		for k, v in props do
			(frame :: any)[k] = v
		end
	end
	return frame
end

-- "★★" in the star's colour, as rich text.
function Atoms.Stars(star: number): string
	return Style.Paint(string.rep("★", star), Atoms.STAR[star] or Style.TEXT)
end

-- A trait chip: a small diamond in the trait colour and the name.
function Atoms.TraitChip(name: string, size: number, props: Style.Props?): Frame
	local color = Look.TRAIT_COLOR[name] or Style.DIM
	local chip = Style.new("Frame", {
		Name = "Trait",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size + 2),
	}, { Style.list(Enum.FillDirection.Horizontal, 4, nil, Enum.VerticalAlignment.Center) })
	local badge = Style.Diamond(size, color, string.sub(name, 1, 1))
	badge.LayoutOrder = 1
	badge.Parent = chip
	Style.Text(name, size - 1, {
		LayoutOrder = 2,
		FontFace = Style.BODY_BOLD,
		TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size + 2),
		Parent = chip,
	})
	if props then
		for k, v in props do
			(chip :: any)[k] = v
		end
	end
	return chip
end

-- Gold amount with a coin, as a frame (coin + number).
function Atoms.Price(amount: number, size: number, color: Color3?, props: Style.Props?): Frame
	local frame = Style.new("Frame", {
		Name = "Price",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size),
	}, { Style.list(Enum.FillDirection.Horizontal, 4, nil, Enum.VerticalAlignment.Center) })
	local coin = Style.Coin(math.floor(size * 0.72))
	coin.LayoutOrder = 1
	coin.Parent = frame
	Style.Text(tostring(amount), size, {
		Name = "Amount",
		LayoutOrder = 2,
		FontFace = Style.DISPLAY_BOLD,
		TextColor3 = color or Style.GOLD,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size),
		Parent = frame,
	})
	if props then
		for k, v in props do
			(frame :: any)[k] = v
		end
	end
	return frame
end

return Atoms
