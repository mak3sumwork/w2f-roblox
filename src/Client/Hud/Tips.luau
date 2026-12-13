--!strict
-- What the tooltip says: a unit (portrait, stars, cost, traits, every stat, the ability with each star's numbers and the
-- unit's own star lit, the passive, its items, Sell), an item (stats, effect, recipe, what a component builds into with
-- what you hold) and a trait (breakpoints, text, members you field lit, your origin state). Every rules text is the
-- design docs' own words (`Data.texts`); numbers come from the data and the engine (Protocol/UnitStats), never retyped.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Atoms = require(script.Parent:WaitForChild("Atoms"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Items = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Engine"):WaitForChild("Items"))
local Look = require(script.Parent.Parent:WaitForChild("Look"))
local Style = require(script.Parent:WaitForChild("Style"))
local UnitStats = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("UnitStats"))

local Tips = {}

local rules = Items.Rules(Data.items)

local STAT_LABEL: { [string]: string } = {
	health = "Health",
	attackDamage = "Attack Damage",
	abilityPower = "Ability Power",
	armor = "Armor",
	magicResist = "Magic Resist",
	attackSpeed = "% Attack Speed",
	critChance = "% Crit Chance",
	manaRegen = "Mana per second",
}
local STAT_ORDER =
	{ "health", "attackDamage", "abilityPower", "armor", "magicResist", "attackSpeed", "critChance", "manaRegen" }

local KIND_LABEL: { [string]: string } = {
	Component = "Component",
	Item = "Finished item",
	Catalyst = "Catalyst",
	Emblem = "Emblem",
	Prototype = "Prototype",
	Consumable = "Consumable",
}

local function order(): () -> number
	local n = 0
	return function(): number
		n += 1
		return n
	end
end

local function divider(body: Frame, at: number)
	Style.new("Frame", {
		Name = "Divider",
		LayoutOrder = at,
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Style.LINE,
		BackgroundTransparency = 0.2,
		Parent = body,
	})
end

local function row(body: Frame, at: number, height: number, pad: number?): Frame
	return Style.new("Frame", {
		LayoutOrder = at,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, height),
		Parent = body,
	}, { Style.list(Enum.FillDirection.Horizontal, pad or 6, nil, Enum.VerticalAlignment.Center) })
end

-- "200/300/450" -> each star's number, the unit's own star bright and bold, the others faint. Works on any run of 2+
-- slash-separated numbers (with decimals, % or s attached).
function Tips.StarText(text: string, star: number): string
	local faint = Style.Hex(Style.FAINT)
	local lit = Style.Hex(Style.GOLD)
	local gsub: any = string.gsub
	return (
		gsub(text, "(%d[%d%.]*%%?)((/%d[%d%.]*%%?)+)", function(first: string, rest: string, _last: string): string
			local values = { first }
			for v in string.gmatch(rest, "/(%d[%d%.]*%%?)") do
				table.insert(values, v)
			end
			local parts: { string } = {}
			for i, v in values do
				if i == star then
					table.insert(parts, `<b><font color="{lit}">{v}</font></b>`)
				else
					table.insert(parts, `<font color="{faint}">{v}</font>`)
				end
			end
			return table.concat(parts, `<font color="{faint}">/</font>`)
		end)
	)
end

-- ---- Unit ----
export type UnitInfo = {
	champion: number,
	star: number,
	items: { number },
	stats: UnitStats.Stats?,
	health: number?, -- current Health (in a fight)
	owner: string?, -- whose unit, when it is not yours
	sell: number?, -- your unit's sell value (nil = not yours / cannot be sold)
	onSell: (() -> ())?,
	onUnequip: ((slot: number) -> ())?,
	planned: boolean?,
}

local function statCell(parent: Instance, at: number, label: string, value: string, color: Color3)
	local cell = Style.new("Frame", {
		LayoutOrder = at,
		BackgroundColor3 = Style.PANEL_HI,
		BackgroundTransparency = 0.25,
		Size = UDim2.new(0.5, -3, 0, 26),
		Parent = parent,
	}, {
		Style.corner(5),
		Style.padding(8, 8, 0, 0),
	})
	Style.new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(3, 14),
		BackgroundColor3 = color,
		Parent = cell,
	}, { Style.round() })
	Style.Text(label, 14, {
		Position = UDim2.fromOffset(9, 0),
		Size = UDim2.new(1, -9, 1, 0),
		TextColor3 = Style.DIM,
		Parent = cell,
	})
	Style.Text(value, 16, {
		Size = UDim2.fromScale(1, 1),
		FontFace = Style.BODY_HEAVY,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = cell,
	})
end

local function fmt(n: number, decimals: number): string
	return string.format(`%.{decimals}f`, n)
end

function Tips.Unit(body: Frame, info: UnitInfo)
	local def = Atoms.Champion(info.champion)
	if def == nil then
		return
	end
	local seq = order()
	local texts: { ability: string?, passive: string? } = Data.texts.champions[def.id] or {}

	-- Header: portrait, name + stars, cost, traits.
	local header = Style.new("Frame", {
		LayoutOrder = seq(),
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 72),
		Parent = body,
	})
	Atoms.Portrait(def.id, Vector2.new(72, 72), { Parent = header })
	local right = Style.new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(84, 0),
		Size = UDim2.new(1, -84, 1, 0),
		Parent = header,
	}, { Style.list(Enum.FillDirection.Vertical, 3) })
	local title = Style.new("Frame", {
		LayoutOrder = 1,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -26, 0, 30),
		Parent = right,
	}, { Style.list(Enum.FillDirection.Horizontal, 8, nil, Enum.VerticalAlignment.Center) })
	Style.Text(def.name, 26, {
		LayoutOrder = 1,
		FontFace = Style.DISPLAY_BOLD,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30),
		Parent = title,
	})
	Style.Text(Atoms.Stars(info.star), 18, {
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30),
		Parent = title,
	})
	local meta = Style.new("Frame", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 20),
		Parent = right,
	}, { Style.list(Enum.FillDirection.Horizontal, 10, nil, Enum.VerticalAlignment.Center) })
	if def.cost > 0 then
		Atoms.Price(def.cost, 18, Style.Cost(def.cost), { LayoutOrder = 1, Parent = meta })
	end
	local tag = if info.owner then info.owner elseif def.cost == 0 then "Special unit" else nil
	if tag then
		Style.Text(tag, 14, {
			LayoutOrder = 2,
			TextColor3 = Style.DIM,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			Parent = meta,
		})
	end
	if info.planned then
		Style.Text("In your plan", 14, {
			LayoutOrder = 3,
			FontFace = Style.BODY_BOLD,
			TextColor3 = Style.XP,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			Parent = meta,
		})
	end
	local traits = Style.new("Frame", {
		LayoutOrder = 3,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 18),
		Parent = right,
	}, { Style.list(Enum.FillDirection.Horizontal, 10, nil, Enum.VerticalAlignment.Center) })
	for i, t in def.traits do
		Atoms.TraitChip(t, 15, { LayoutOrder = i, Parent = traits })
	end

	local about = Data.texts.specials[def.id]
	if about then
		Style.Paragraph(about, 15, { LayoutOrder = seq(), TextColor3 = Style.DIM, Parent = body })
	end

	-- Stats.
	local s = info.stats
	if s then
		local grid = Style.new("Frame", {
			LayoutOrder = seq(),
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = body,
		}, {
			Style.new("UIGridLayout", {
				CellSize = UDim2.new(0.5, -3, 0, 26),
				CellPadding = UDim2.fromOffset(6, 5),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})
		local hp = if info.health then `{info.health} / {s.maxHp}` else tostring(s.maxHp)
		statCell(grid, 1, "Health", hp, Style.GOOD)
		statCell(grid, 2, "Mana", if s.manaMax > 0 then `{s.mana} / {s.manaMax}` else "None", Style.MANA)
		statCell(grid, 3, "Attack Damage", tostring(s.ad), Style.PHYSICAL)
		statCell(grid, 4, "Ability Power", tostring(s.ap), Style.MAGIC)
		statCell(grid, 5, "Armor", tostring(s.armor), Color3.fromRGB(230, 180, 110))
		statCell(grid, 6, "Magic Resist", tostring(s.mr), Color3.fromRGB(170, 140, 255))
		statCell(grid, 7, "Attack Speed", fmt(s.attackSpeed / 100, 2), Color3.fromRGB(250, 220, 120))
		statCell(grid, 8, "Crit", `{s.critChance}% · {s.critDamage}%`, Style.BAD)
		statCell(grid, 9, "Range", `{s.range} hex{if s.range == 1 then "" else "es"}`, Style.DIM)
		statCell(grid, 10, "Mana / s", if s.manaRegen > 0 then tostring(s.manaRegen) else "—", Style.MANA)
	end

	-- Ability and passive.
	if def.ability and texts.ability then
		divider(body, seq())
		local color = Look.Color(def.id)
		local head = row(body, seq(), 22, 8)
		Style.Text(def.ability.name, 19, {
			LayoutOrder = 1,
			FontFace = Style.DISPLAY_BOLD,
			TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.25),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 22),
			Parent = head,
		})
		if def.mana.max > 0 then
			Style.Text(`{def.mana.max} mana`, 14, {
				LayoutOrder = 2,
				FontFace = Style.BODY_BOLD,
				TextColor3 = Style.MANA,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 22),
				Parent = head,
			})
		end
		Style.Paragraph(Tips.StarText(texts.ability, info.star), 15, { LayoutOrder = seq(), Parent = body })
	end
	if texts.passive then
		Style.Text("Passive", 15, {
			LayoutOrder = seq(),
			FontFace = Style.BODY_HEAVY,
			TextColor3 = Style.GOLD,
			Parent = body,
		})
		Style.Paragraph(Tips.StarText(texts.passive, info.star), 15, { LayoutOrder = seq(), Parent = body })
	end

	-- Items.
	if #info.items > 0 then
		divider(body, seq())
		for slot, id in info.items do
			local line = row(body, seq(), 30, 8)
			Atoms.ItemToken(id, 28, { LayoutOrder = 1, Parent = line })
			local item = Data.items[id]
			Style.Text(if item then item.name else "?", 15, {
				LayoutOrder = 2,
				FontFace = Style.BODY_BOLD,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 30),
				Parent = line,
			})
			local onUnequip = info.onUnequip
			if onUnequip then
				local take = Style.Button({
					LayoutOrder = 3,
					Size = UDim2.fromOffset(74, 22),
					TextSize = 13,
					Text = "Take off",
					BackgroundColor3 = Style.RAISED,
				}, function()
					onUnequip(slot)
				end)
				take.button.Parent = line
			end
		end
	end

	-- Sell.
	local onSell = info.onSell
	if info.sell and onSell then
		local sell = Style.Button({
			LayoutOrder = seq(),
			Size = UDim2.new(1, 0, 0, 34),
			TextSize = 17,
			Text = `Sell for <font color="{Style.Hex(Style.GOLD)}">{info.sell} gold</font>`,
			BackgroundColor3 = Color3.fromRGB(96, 38, 48),
		}, onSell)
		sell.button.Parent = body
	end
end

-- ---- Item ----
local function statLines(stats: { [string]: number }): string
	local parts: { string } = {}
	for _, k in STAT_ORDER do
		local v = stats[k] or 0
		if v ~= 0 then
			table.insert(parts, `<b>+{v}</b> {STAT_LABEL[k]}`)
		end
	end
	return table.concat(parts, "   ")
end

local componentIds: { number } = {}
for id, def in Data.items do
	if def.component then
		table.insert(componentIds, id)
	end
end
table.sort(componentIds)

-- `held` = the other items you hold (bag + nothing else): components among them light up their recipes.
function Tips.Item(body: Frame, id: number, held: { number })
	local def = Data.items[id]
	if def == nil then
		return
	end
	local seq = order()
	local header = row(body, seq(), 46, 12)
	Atoms.ItemToken(id, 46, { LayoutOrder = 1, Parent = header })
	local titles = Style.new("Frame", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -60, 1, 0),
		Parent = header,
	}, { Style.list(Enum.FillDirection.Vertical, 0, nil, Enum.VerticalAlignment.Center) })
	Style.Text(def.name, 22, {
		LayoutOrder = 1,
		FontFace = Style.DISPLAY_BOLD,
		Size = UDim2.new(1, -24, 0, 26),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = titles,
	})
	local kind = KIND_LABEL[def.kind or (if def.component then "Component" else "Item")] or "Item"
	if def.tier then
		kind = `{kind} · tier {def.tier}`
	end
	Style.Text(kind, 14, { LayoutOrder = 2, TextColor3 = Atoms.ItemColor(id), Parent = titles })

	local stats = statLines(def.stats :: any)
	if stats ~= "" then
		Style.Paragraph(stats, 15, { LayoutOrder = seq(), TextColor3 = Style.DIM, Parent = body })
	end
	local text = Data.texts.items[id]
	if text and text ~= "" then
		Style.Paragraph(text, 15, { LayoutOrder = seq(), Parent = body })
	end

	local parts = def.components
	if parts then
		divider(body, seq())
		local recipe = row(body, seq(), 30, 6)
		Style.Text("Recipe", 14, {
			LayoutOrder = 0,
			TextColor3 = Style.DIM,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 30),
			Parent = recipe,
		})
		for i, part in parts do
			Atoms.ItemToken(part, 26, { LayoutOrder = i * 2, Parent = recipe })
			if i == 1 then
				Style.Text("+", 16, {
					LayoutOrder = 3,
					TextColor3 = Style.DIM,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 30),
					Parent = recipe,
				})
			end
		end
	elseif def.component then
		divider(body, seq())
		Style.Text("Builds into", 14, {
			LayoutOrder = seq(),
			FontFace = Style.BODY_BOLD,
			TextColor3 = Style.DIM,
			Parent = body,
		})
		local have: { [number]: boolean } = {}
		for _, other in held do
			have[other] = true
		end
		local grid = Style.new("Frame", {
			LayoutOrder = seq(),
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = body,
		}, {
			Style.new("UIGridLayout", {
				CellSize = UDim2.new(0.5, -3, 0, 28),
				CellPadding = UDim2.fromOffset(6, 4),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})
		for i, other in componentIds do
			local made = rules.recipe(id, other)
			if made then
				local lit = have[other] == true
				local cell = Style.new("Frame", {
					LayoutOrder = if lit then i else 100 + i,
					BackgroundColor3 = if lit then Style.RAISED else Style.PANEL_HI,
					BackgroundTransparency = if lit then 0 else 0.4,
					Parent = grid,
				}, {
					Style.corner(5),
					Style.padding(3, 6, 0, 0),
					Style.list(Enum.FillDirection.Horizontal, 5, nil, Enum.VerticalAlignment.Center),
				})
				if lit then
					Style.stroke(Style.GOLD, 1, 0.3).Parent = cell
				end
				Atoms.ItemToken(other, 20, { LayoutOrder = 1, Parent = cell })
				Style.Text("›", 14, {
					LayoutOrder = 2,
					TextColor3 = Style.FAINT,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 20),
					Parent = cell,
				})
				Style.Text(Data.items[made].name, 13, {
					LayoutOrder = 3,
					FontFace = if lit then Style.BODY_BOLD else Style.BODY,
					TextColor3 = if lit then Style.TEXT else Style.FAINT,
					TextTruncate = Enum.TextTruncate.AtEnd,
					Size = UDim2.new(1, -40, 0, 20),
					Parent = cell,
				})
			end
		end
	end
end

-- ---- Trait ----
export type TraitInfo = {
	name: string,
	count: number,
	note: string?, -- the player's own origin state
	fielded: { [number]: boolean }, -- champion ids on the board (members lit)
}

function Tips.Trait(body: Frame, info: TraitInfo)
	local def = Data.traits[info.name]
	local seq = order()
	local color = Look.TRAIT_COLOR[info.name] or Style.DIM
	local header = row(body, seq(), 40, 10)
	local badge = Style.Diamond(38, color, string.sub(info.name, 1, 1))
	badge.LayoutOrder = 1
	badge.Parent = header
	local titles = Style.new("Frame", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -50, 1, 0),
		Parent = header,
	}, { Style.list(Enum.FillDirection.Vertical, 0, nil, Enum.VerticalAlignment.Center) })
	Style.Text(info.name, 22, { LayoutOrder = 1, FontFace = Style.DISPLAY_BOLD, Parent = titles })
	Style.Text(if def then def.kind else "", 14, { LayoutOrder = 2, TextColor3 = Style.DIM, Parent = titles })

	if def then
		local steps = row(body, seq(), 24, 6)
		local reached = 0
		for i, bp in def.breakpoints do
			if info.count >= bp then
				reached = i
			end
		end
		for i, bp in def.breakpoints do
			local on = i <= reached
			local tier = Style.TierOf(i, #def.breakpoints)
			Style.Text(`({bp})`, 15, {
				LayoutOrder = i,
				FontFace = if on then Style.BODY_HEAVY else Style.BODY,
				TextColor3 = if on then Style.TIER[tier] else Style.FAINT,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				Parent = steps,
			})
		end
		Style.Text(`{info.count} on your board`, 14, {
			LayoutOrder = 99,
			TextColor3 = Style.DIM,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 24),
			Parent = steps,
		})
	end
	Style.Paragraph(Data.texts.traits[info.name] or "", 15, { LayoutOrder = seq(), Parent = body })
	if info.note then
		Style.Paragraph(info.note, 15, {
			LayoutOrder = seq(),
			FontFace = Style.BODY_BOLD,
			TextColor3 = Style.GOLD,
			Parent = body,
		})
	end
	if def then
		local members = Style.new("Frame", {
			LayoutOrder = seq(),
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = body,
		}, {
			Style.new("UIGridLayout", {
				CellSize = UDim2.fromOffset(52, 64),
				CellPadding = UDim2.fromOffset(6, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})
		local ids: { number } = {}
		for _, id in Data.championIds do
			local c = Data.champions[id]
			if table.find(def.members, c.name) then
				table.insert(ids, id)
			end
		end
		table.sort(ids, function(a: number, b: number): boolean
			local ca, cb = Data.champions[a].cost, Data.champions[b].cost
			if ca ~= cb then
				return ca < cb
			end
			return a < b
		end)
		for i, id in ids do
			local on = info.fielded[id] == true
			local cell = Style.new("Frame", { LayoutOrder = i, BackgroundTransparency = 1, Parent = members })
			local p = Atoms.Portrait(id, Vector2.new(46, 46), {
				Position = UDim2.fromOffset(3, 0),
				Parent = cell,
			})
			Style.stroke(if on then Style.Cost(Data.champions[id].cost) else Style.LINE, if on then 2 else 1, 0).Parent =
				p
			if not on then
				Style.new("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Style.INK,
					BackgroundTransparency = 0.45,
					Parent = p,
				}, { Style.corner(6) })
			end
			Style.Text(Data.champions[id].name, 12, {
				Position = UDim2.fromOffset(0, 48),
				Size = UDim2.new(1, 0, 0, 16),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = if on then Style.TEXT else Style.FAINT,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = cell,
			})
		end
	end
end

return Tips
