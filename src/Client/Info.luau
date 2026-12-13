--!strict
-- The info panel on the right: what the tapped (or hovered) thing is and does, in the design docs' own words
-- (`Data.texts`). A champion: cost, stars, traits, ability + passive, its items (tap to take one off) and Sell. An item:
-- its stats, its effect, and for a component what it makes with each other component in your bag. A trait: its text.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Items = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Engine"):WaitForChild("Items"))
local Look = require(script.Parent:WaitForChild("Look"))
local Ui = require(script.Parent:WaitForChild("Ui"))

export type Content =
	{ kind: "none" }
	| {
		kind: "champion",
		champion: number,
		star: number,
		items: { number }?,
		onUnequip: ((slot: number) -> ())?,
		sell: number?, -- sell value, nil = not yours to sell
		onSell: (() -> ())?,
	}
	| { kind: "item", id: number, bag: { number } }
	| { kind: "trait", name: string, count: number, note: string? } -- note: the player's own origin state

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
local STAT_ORDER = {
	"health",
	"attackDamage",
	"abilityPower",
	"armor",
	"magicResist",
	"attackSpeed",
	"critChance",
	"manaRegen",
}

local rules = Items.Rules(Data.items)
local builtNames: { [string]: boolean } = {}
for _, id in Data.championIds do
	builtNames[Data.champions[id].name] = true
end

local Info = {}

function Info.Hex(c: Color3): string
	return string.format("#%02X%02X%02X", c.R * 255, c.G * 255, c.B * 255)
end

-- Trait names in their colours, for RichText labels.
function Info.TraitList(traits: { string }): string
	local parts: { string } = {}
	for _, t in traits do
		table.insert(parts, `<font color="{Info.Hex(Look.TRAIT_COLOR[t] or Ui.DIM)}">{t}</font>`)
	end
	return table.concat(parts, "  ")
end

local function statLine(stats: { [string]: number }): string
	local parts: { string } = {}
	for _, k in STAT_ORDER do
		local v = stats[k] or 0
		if v ~= 0 then
			table.insert(parts, `+{v} {STAT_LABEL[k]}`)
		end
	end
	return table.concat(parts, ", ")
end

-- Fills `panel` (a ScrollingFrame with a UIListLayout) with `content`; `size` = body text size in pixels.
function Info.Render(panel: ScrollingFrame, content: Content, size: number)
	Ui.Clear(panel)
	local order = 0
	local function text(body: string, props: Ui.Props?): TextLabel
		order += 1
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamMedium
		l.TextColor3 = Ui.TEXT
		l.TextSize = size
		l.TextWrapped = true
		l.RichText = true
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextYAlignment = Enum.TextYAlignment.Top
		l.AutomaticSize = Enum.AutomaticSize.Y
		l.Size = UDim2.fromScale(1, 0)
		l.LayoutOrder = order
		l.Text = body
		local extra: Ui.Props = props or {}
		for k, v in extra do
			(l :: any)[k] = v
		end
		l.Parent = panel
		return l
	end
	local function button(label: string, color: Color3, onClick: () -> ())
		order += 1
		Ui.Button(panel, label, onClick, {
			Size = UDim2.new(1, 0, 0, size * 2),
			LayoutOrder = order,
			BackgroundColor3 = color,
			TextScaled = false,
			TextSize = size,
		})
	end

	if content.kind == "champion" then
		local def = Data.champions[content.champion] or Data.specials[content.champion]
		if def == nil then
			return
		end
		local texts: { ability: string?, passive: string? } = Data.texts.champions[def.id] or {}
		local price = if def.cost > 0
			then `<font color="{Info.Hex(Ui.COST[def.cost])}">{def.cost} gold</font>`
			else `<font color="{Info.Hex(Ui.DIM)}">special unit</font>`
		text(`<b>{def.name}</b>  {string.rep("★", content.star)}   {price}`, { TextSize = size + 4 })
		text(Info.TraitList(def.traits))
		local about = Data.texts.specials[def.id]
		if about then
			text(about)
		end
		if def.ability and texts.ability then
			local mana = if def.mana.max > 0 then ` ({def.mana.max} Mana)` else ""
			text(`<font color="{Info.Hex(Look.Color(def.id))}"><b>{def.ability.name}</b>{mana}</font>\n{texts.ability}`)
		end
		if texts.passive then
			text(`<font color="{Info.Hex(Ui.SELECT)}"><b>Passive</b></font>\n{texts.passive}`)
		end
		local held: { number } = content.items or {}
		for i, item in held do
			local onUnequip = content.onUnequip
			if onUnequip then
				button(`Take off {Data.items[item].name}`, Ui.ITEM, function()
					onUnequip(i)
				end)
			end
		end
		local onSell = content.onSell
		if content.sell and onSell then
			button(`Sell for {content.sell} gold`, Ui.BAD, onSell)
		end
	elseif content.kind == "item" then
		local def = Data.items[content.id]
		text(`<b>{def.name}</b>`, { TextSize = size + 4, TextColor3 = Ui.ITEM })
		text(statLine(def.stats), { TextColor3 = Ui.DIM })
		if def.component then
			local lines: { string } = {}
			for _, other in content.bag do
				local made = rules.recipe(content.id, other)
				local name = Data.items[other].name
				table.insert(
					lines,
					if made then `+ {name} = <b>{Data.items[made].name}</b>` else `+ {name} = (not in this build)`
				)
			end
			text("A component. Two components make a finished item.")
			if #lines > 0 then
				text(`<b>With your bag:</b>\n{table.concat(lines, "\n")}`)
			end
			text("Tap a unit to give it, or another bag item to combine them.", { TextColor3 = Ui.DIM })
		else
			text(Data.texts.items[content.id] or "")
			text("Tap a unit to give it this item.", { TextColor3 = Ui.DIM })
		end
	elseif content.kind == "trait" then
		local def = Data.traits[content.name]
		text(
			`<font color="{Info.Hex(Look.TRAIT_COLOR[content.name] or Ui.TEXT)}"><b>{content.name}</b></font>  {content.count} on your board`,
			{ TextSize = size + 4 }
		)
		text(Data.texts.traits[content.name] or "")
		if content.note then
			text(content.note, { TextColor3 = Ui.SELECT })
		end
		if def then
			local built: { string } = {}
			for _, name in def.members do
				if builtNames[name] then
					table.insert(built, name)
				end
			end
			text(`Members: {table.concat(built, ", ")}`, { TextColor3 = Ui.DIM })
		end
	else
		local hint = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
			then "Tap a unit, an item or a trait to read what it does. Hold a shop card to read it."
			else "Tap a unit, an item or a trait to read what it does. Hover a shop card to read it."
		text(hint, { TextColor3 = Ui.DIM })
	end
end

return Info
