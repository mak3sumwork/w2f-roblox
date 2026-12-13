--!strict
-- The client: the 3D arena (Board/*, Camera, Combat/Replayer) under the HUD: players, traits (tap one to read it), the
-- info panel (Info), the bag, the shop cards, a one-line coach hint (Protocol/Coach), round banners and the end screen. Everything shown comes from the server's last `state`; input only sends a command (docs/PROTOCOL.md) and the
-- world changes when the next `state` arrives. Drag a unit to a hex / bench slot (or onto the shop to sell it), or tap it
-- to select and tap where it should go; tap a bag item and then a unit to equip it (another bag item = combine).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Arena = require(script.Parent:WaitForChild("Board"):WaitForChild("Arena"))
local BoardView = require(script.Parent:WaitForChild("Board"):WaitForChild("BoardView"))
local Camera = require(script.Parent:WaitForChild("Camera"))
local Coach = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("Coach"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local DragDrop = require(script.Parent:WaitForChild("Board"):WaitForChild("DragDrop"))
local Info = require(script.Parent:WaitForChild("Info"))
local Look = require(script.Parent:WaitForChild("Look"))
local Net = require(script.Parent:WaitForChild("Net"))
local PlayerState = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Match"):WaitForChild("PlayerState"))
local Replayer = require(script.Parent:WaitForChild("Combat"):WaitForChild("Replayer"))
local Scene = require(script.Parent:WaitForChild("Board"):WaitForChild("Scene"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Engine"):WaitForChild("Types"))
local Ui = require(script.Parent:WaitForChild("Ui"))

local App = {}

local HOLD_SECONDS = 0.35 -- press and hold a shop card this long (touch) to read it instead of buying

type Selection =
	{ kind: "none" }
	| { kind: "unit", id: number }
	| { kind: "item", index: number, id: number }
	| { kind: "trait", name: string }

function App.Start(gui: ScreenGui)
	local seat = 0
	local rules: any = nil
	local match: any = nil
	local you: any = nil
	local stateAt = os.clock()
	local selection: Selection = { kind = "none" }
	local hovered: number? = nil -- shop champion under the mouse (read-only preview)
	local lastRound = { round = -1, phase = "" }
	local viewer = "A" -- the side the camera looks from: "B" only while replaying an away fight

	-- ---- Layout ----
	local root = Ui.Frame(gui, {
		Name = "Root",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 16 / 9
	aspect.Parent = root

	local function region(name: string, x: number, y: number, w: number, h: number, transparent: boolean?): Frame
		return Ui.Frame(root, {
			Name = name,
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromScale(w, h),
			BackgroundTransparency = if transparent then 1 else 0,
		})
	end

	local top = region("Top", 0, 0, 1, 0.06)
	local roundLabel = Ui.Label(top, "Waiting for the server...", {
		Size = UDim2.fromScale(0.4, 1),
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromScale(0.01, 0),
	})
	local statsLabel = Ui.Label(top, "", {
		RichText = true,
		Size = UDim2.fromScale(0.55, 1),
		Position = UDim2.fromScale(0.44, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local playersPanel = region("PlayersPanel", 0.005, 0.07, 0.18, 0.55)
	Ui.List(playersPanel, 0.01)
	local traitsPanel = region("TraitsPanel", 0.815, 0.07, 0.18, 0.33)
	Ui.List(traitsPanel, 0.01)
	local selectPanel = Instance.new("ScrollingFrame")
	selectPanel.Name = "SelectPanel"
	selectPanel.BorderSizePixel = 0
	selectPanel.BackgroundColor3 = Ui.PANEL
	selectPanel.Position = UDim2.fromScale(0.815, 0.41)
	selectPanel.Size = UDim2.fromScale(0.18, 0.37)
	selectPanel.CanvasSize = UDim2.new()
	selectPanel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	selectPanel.ScrollBarThickness = 4
	selectPanel.Parent = root
	local infoPad = Instance.new("UIPadding")
	infoPad.PaddingLeft, infoPad.PaddingRight = UDim.new(0.04, 0), UDim.new(0.06, 0)
	infoPad.PaddingTop = UDim.new(0, 6)
	infoPad.Parent = selectPanel
	Ui.List(selectPanel, 0.02).Padding = UDim.new(0, 6)
	local coach = Ui.Label(root, "", {
		Name = "Coach",
		Position = UDim2.fromScale(0.2, 0.69),
		Size = UDim2.fromScale(0.6, 0.045),
		TextColor3 = Ui.SELECT,
		TextStrokeTransparency = 0.3,
	})
	local bagFrame = region("BagFrame", 0.2, 0.74, 0.6, 0.05, true)
	local offerPanel = region("OfferPanel", 0.2, 0.6, 0.6, 0.07, true)
	Ui.List(offerPanel, 0.01, true)
	offerPanel.Visible = false
	Ui.List(bagFrame, 0.005, true)
	local shopBar = region("ShopBar", 0.005, 0.8, 0.99, 0.19)
	local toast = Ui.Label(root, "", {
		Position = UDim2.fromScale(0.25, 0.125),
		Size = UDim2.fromScale(0.5, 0.05),
		ZIndex = 20,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		TextStrokeColor3 = Color3.new(0, 0, 0),
	})
	local roundBanner = Ui.Label(root, "", {
		Name = "RoundBanner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.5, 0.08),
		ZIndex = 25,
		Font = Enum.Font.GothamBold,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
	})
	local overlay = Ui.Frame(root, {
		Name = "EndScreen",
		Position = UDim2.fromScale(0.3, 0.15),
		Size = UDim2.fromScale(0.4, 0.6),
		ZIndex = 30,
		BackgroundTransparency = 0.08,
		Visible = false,
	})
	Ui.List(overlay, 0.015)

	-- Board slots in use: plants take none, the Phaisa Queen two.
	local function fieldedSlots(board: { any }): number
		local n = 0
		for _, u in board do
			n += if u.plant then 0 else (u.slots or 1)
		end
		return n
	end

	local function textSize(): number
		return math.clamp(math.floor(root.AbsoluteSize.Y * 0.022), 11, 20)
	end

	local function showBanner(text: string, color: Color3)
		roundBanner.Text = text
		roundBanner.TextColor3 = color
		roundBanner.TextTransparency = 0
		roundBanner.TextStrokeTransparency = 0
		TweenService:Create(
			roundBanner,
			TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.4),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		):Play()
	end

	local function say(text: string, color: Color3?)
		toast.Text = text
		toast.TextColor3 = color or Ui.TEXT
		toast.TextTransparency = 0
		toast.TextStrokeTransparency = 0
		TweenService:Create(
			toast,
			TweenInfo.new(2.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		):Play()
	end

	-- ---- Lookups into the last state ----
	local function me(): any
		if match == nil then
			return nil
		end
		for _, p in match.players do
			if p.seat == seat then
				return p
			end
		end
		return nil
	end

	local function findUnit(id: number): any
		local p = me()
		if p then
			for _, u in p.board do
				if u.id == id then
					return u
				end
			end
		end
		if you then
			for _, u in you.bench do
				if u.id == id then
					return u
				end
			end
		end
		return nil
	end

	local function boardUnitAt(x: number, y: number): any
		local p = me()
		if p then
			for _, u in p.board do
				if u.x == x and u.y == y then
					return u
				end
			end
		end
		return nil
	end

	local function benchUnitAt(slot: number): any
		if you then
			for _, u in you.bench do
				if u.x == slot then
					return u
				end
			end
		end
		return nil
	end

	local render: () -> ()

	local function choose(s: Selection)
		selection = s
		render()
	end

	-- A unit (or empty spot) was tapped at `location` (x, y).
	local function tapSpot(unit: any, location: string, x: number, y: number)
		local s = selection
		if s.kind == "item" then
			if unit then
				Net.Send({ t = "equip", unit = unit.id, item = s.id })
			end
			choose({ kind = "none" })
		elseif s.kind == "unit" then
			if unit and unit.id == s.id then
				choose({ kind = "none" })
			else
				Net.Send({ t = "move", unit = s.id, location = location, x = x, y = y })
				choose({ kind = "none" })
			end
		elseif unit then
			choose({ kind = "unit", id = unit.id })
		end
	end

	Scene.Apply(workspace)
	local world = Arena.new(workspace)
	local view = BoardView.new(workspace)
	local replayer = Replayer.new(workspace, root)
	Camera.Point(viewer)

	-- Your board can be changed only in Planning, seen from your own side, outside a replay.
	local function boardOpen(): boolean
		return match ~= nil and match.phase == "Planning" and viewer == "A" and not replayer:Active()
	end

	local function spotUnit(spot: Arena.Spot): any
		if spot.kind == "Bench" then
			return benchUnitAt(spot.slot)
		end
		if viewer ~= "A" or replayer:Active() then
			return nil
		end
		return boardUnitAt(spot.x, spot.y)
	end

	local function highlightSelection()
		world:Highlight(nil)
		local s = selection
		if s.kind ~= "unit" or you == nil then
			return
		end
		for _, u in you.bench do
			if u.id == s.id then
				world:Highlight({ kind = "Bench", slot = u.x }, Ui.SELECT)
			end
		end
		local mine = me()
		if mine and viewer == "A" and not replayer:Active() then
			for _, u in mine.board do
				if u.id == s.id then
					world:Highlight({ kind = "Board", x = u.x, y = u.y }, Ui.SELECT)
				end
			end
		end
	end

	local function stopReplay()
		replayer:Stop()
		viewer = "A"
		world:SetViewer(viewer)
		Camera.Point(viewer)
	end

	-- ---- Shop bar ----
	local rerollButton = Ui.Button(shopBar, "Reroll", function()
		Net.Send({ t = "reroll" })
	end, { Name = "Reroll", Position = UDim2.fromScale(0.005, 0.05), Size = UDim2.fromScale(0.1, 0.27) })
	local xpButton = Ui.Button(shopBar, "Buy XP", function()
		Net.Send({ t = "buy_xp" })
	end, { Name = "BuyXp", Position = UDim2.fromScale(0.005, 0.36), Size = UDim2.fromScale(0.1, 0.27) })
	local lockButton = Ui.Button(shopBar, "Lock", function()
		if you then
			Net.Send({ t = "lock_shop", locked = not you.shopLocked })
		end
	end, { Name = "Lock", Position = UDim2.fromScale(0.005, 0.67), Size = UDim2.fromScale(0.1, 0.27) })
	local readyButton = Ui.Button(shopBar, "Ready", function()
		Net.Send({ t = "ready" })
	end, {
		Name = "Ready",
		Position = UDim2.fromScale(0.885, 0.1),
		Size = UDim2.fromScale(0.11, 0.8),
		BackgroundColor3 = Ui.GOOD,
	})
	local sellHint = Ui.Label(shopBar, "Drop here to sell", {
		Name = "SellHint",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = Ui.PANEL,
		TextColor3 = Ui.BAD,
		ZIndex = 5,
		Visible = false,
	})
	local sellStroke = Ui.Stroke(shopBar, Ui.BAD, 4)
	type Card = {
		button: TextButton,
		stroke: UIStroke,
		name: TextLabel,
		cost: TextLabel,
		traits: TextLabel,
		owned: TextLabel,
	}
	local shopCards: { Card } = {}
	for i = 1, 5 do
		local held = false -- a touch held long enough to read the card: its release must not buy
		local holdToken = 0
		local button = Ui.Button(shopBar, "", function()
			if held then
				held = false
				return
			end
			Net.Send({ t = "buy", slot = i })
		end, {
			Name = `Shop{i}`,
			Position = UDim2.fromScale(0.115 + (i - 1) * 0.154, 0.06),
			Size = UDim2.fromScale(0.148, 0.88),
		})
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 3
		stroke.Parent = button
		local function cardLabel(name: string, x: number, y: number, w: number, h: number, props: Ui.Props?): TextLabel
			local l = Ui.Label(button, "", {
				Name = name,
				Position = UDim2.fromScale(x, y),
				Size = UDim2.fromScale(w, h),
				TextXAlignment = Enum.TextXAlignment.Left,
				RichText = true,
			})
			local extra: Ui.Props = props or {}
			for k, v in extra do
				(l :: any)[k] = v
			end
			return l
		end
		shopCards[i] = {
			button = button,
			stroke = stroke,
			name = cardLabel("ChampName", 0.07, 0.08, 0.66, 0.38, { Font = Enum.Font.GothamBold }),
			cost = cardLabel("Cost", 0.72, 0.08, 0.22, 0.3, { TextXAlignment = Enum.TextXAlignment.Right }),
			traits = cardLabel("Traits", 0.07, 0.55, 0.88, 0.3),
			owned = cardLabel("Owned", 0.45, 0.38, 0.49, 0.18, {
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = Ui.SELECT,
			}),
		}
		button.MouseEnter:Connect(function()
			hovered = i
			if selection.kind == "none" then
				render()
			end
		end)
		-- Touch has no hover: press and hold a card to read it (a tap still buys). The text stays until another card is read.
		button.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			held = false
			holdToken += 1
			local token = holdToken
			task.delay(HOLD_SECONDS, function()
				if token == holdToken then
					held = true
					hovered = i
					if selection.kind == "none" then
						render()
					end
				end
			end)
		end)
		button.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				holdToken += 1
			end
		end)
		button.MouseLeave:Connect(function()
			if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
				return
			end
			if hovered == i then
				hovered = nil
				if selection.kind == "none" then
					render()
				end
			end
		end)
	end

	-- ---- Info panel ----
	local preview: Info.Content? = nil -- an offer under the pointer

	-- The player's own state of an origin, shown under its text.
	local function originNote(name: string): string?
		local o = if you then you.origins else nil
		if o == nil then
			return nil
		elseif name == "Selini" then
			return `Your path: {o.seliniPath}`
				.. (if o.seliniPath == "Prosperity" then ` ({o.seliniGold} gold made)` else "")
		elseif name == "Najmi" then
			return `Star dust: {o.starDust} / 100. Next offer: tier {o.dustTier}.`
		elseif name == "Hexagon" then
			local names: { string } = {}
			local hexagon = Data.traits.Hexagon
			local modules: { Types.ModuleDef } = if hexagon and hexagon.modules then hexagon.modules else {}
			for _, id in o.modules do
				for _, m in modules do
					if m.id == id then
						table.insert(names, m.name)
					end
				end
			end
			return if #names > 0 then `Installed: {table.concat(names, ", ")}` else "No module installed yet."
		end
		return nil
	end

	local function renderSelection()
		local s = selection
		local content: Info.Content = { kind = "none" }
		if s.kind == "unit" then
			local u = findUnit(s.id)
			if u == nil then
				selection = { kind = "none" }
				return renderSelection()
			end
			local def = Data.champions[u.champion]
			content = {
				kind = "champion",
				champion = u.champion,
				star = u.star,
				items = u.items,
				onUnequip = function(slot: number)
					Net.Send({ t = "unequip", unit = u.id, slot = slot })
				end,
				-- Plants are never sold; special units sell for nothing.
				sell = if u.plant then nil elseif def then PlayerState.SellValue(def.cost, u.star) else 0,
				onSell = if u.plant
					then nil
					else function()
						Net.Send({ t = "sell", unit = u.id })
						choose({ kind = "none" })
					end,
			}
		elseif s.kind == "item" then
			local others: { number } = {}
			if you then
				for i, item in you.bag do
					if i ~= s.index then
						table.insert(others, item)
					end
				end
			end
			content = { kind = "item", id = s.id, bag = others }
		elseif s.kind == "trait" then
			local count = 0
			local mine = me()
			local traits: { any } = if mine then mine.traits else {}
			for _, tr in traits do
				if tr.name == s.name then
					count = tr.count
				end
			end
			content = { kind = "trait", name = s.name, count = count, note = originNote(s.name) }
		elseif preview then
			content = preview
		elseif hovered and you and Data.champions[you.shop[hovered] or 0] then
			content = { kind = "champion", champion = you.shop[hovered], star = 1 }
		end
		Info.Render(selectPanel, content, textSize())
	end

	-- ---- Render the whole screen from the last state ----
	render = function()
		if match == nil then
			return
		end
		local mine = me()
		local opponent = 0
		for _, f in match.fights do
			if f.home == seat then
				opponent = if f.pve then -1 else f.away
			elseif f.away == seat then
				opponent = f.home
			end
		end

		Ui.Clear(playersPanel)
		for _, p in match.players do
			local tag = if p.seat == seat then "> " elseif p.seat == opponent then "vs " else ""
			local text = `{tag}{p.name}  {p.health} HP  Lv{p.level}`
			if not p.alive then
				text = `{p.name}  #{p.placement}`
			end
			Ui.Label(playersPanel, text, {
				Size = UDim2.fromScale(1, 0.1),
				LayoutOrder = p.seat,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if not p.alive then Ui.DIM elseif p.seat == seat then Ui.SELECT else Ui.TEXT,
			})
		end

		Ui.Clear(traitsPanel)
		if mine then
			local rows = table.clone(mine.traits)
			table.sort(rows, function(a: any, b: any): boolean
				if a.tier ~= b.tier then
					return a.tier > b.tier
				end
				if a.count ~= b.count then
					return a.count > b.count
				end
				return a.name < b.name
			end)
			for i, tr in rows do
				local def = Data.traits[tr.name]
				local color = Look.TRAIT_COLOR[tr.name] or Ui.TEXT
				local steps: { string } = {}
				local breakpoints: { number } = if def then def.breakpoints else {}
				for _, bp in breakpoints do
					local hex = Info.Hex(if tr.count >= bp then color else Ui.DIM)
					table.insert(steps, `<font color="{hex}">{bp}</font>`)
				end
				local row = Ui.Button(traitsPanel, "", function()
					choose({ kind = "trait", name = tr.name })
				end, {
					Name = `Trait{tr.name}`,
					Size = UDim2.fromScale(1, 0.11),
					LayoutOrder = i,
					BackgroundColor3 = if tr.tier > 0 then Ui.CELL else Ui.PANEL,
				})
				Ui.Label(row, `<b>{tr.count}</b>  {tr.name}`, {
					RichText = true,
					Position = UDim2.fromScale(0.04, 0),
					Size = UDim2.fromScale(0.6, 1),
					TextXAlignment = Enum.TextXAlignment.Left,
					TextColor3 = if tr.tier > 0 then color else Ui.DIM,
				})
				Ui.Label(row, table.concat(steps, " › "), {
					RichText = true,
					Position = UDim2.fromScale(0.6, 0),
					Size = UDim2.fromScale(0.37, 1),
					TextXAlignment = Enum.TextXAlignment.Right,
				})
				local sel = selection
				Ui.Stroke(row, Ui.SELECT, 2).Enabled = sel.kind == "trait" and sel.name == tr.name
			end
			if #rows == 0 then
				Ui.Label(traitsPanel, "Traits: put units on the board", {
					Size = UDim2.fromScale(1, 0.11),
					TextColor3 = Ui.DIM,
				})
			end
		end

		-- Origin offers: Hexagon modules, Najmi prototypes (or save), the special shop slot.
		Ui.Clear(offerPanel)
		local o = if you then you.origins else nil
		local offers = 0
		-- Hovering an offer shows what it is in the info panel (like a shop card).
		local function offerButton(label: string, color: Color3, onClick: () -> (), shows: Info.Content?)
			offers += 1
			local b = Ui.Button(offerPanel, label, onClick, {
				Size = UDim2.fromScale(0.2, 1),
				LayoutOrder = offers,
				BackgroundColor3 = color,
			})
			if shows then
				b.MouseEnter:Connect(function()
					preview = shows
					renderSelection()
				end)
				b.MouseLeave:Connect(function()
					if preview == shows then
						preview = nil
						renderSelection()
					end
				end)
			end
		end
		if o and #o.moduleOffer > 0 then
			Ui.Label(offerPanel, "Hexagon: pick a module", { Size = UDim2.fromScale(0.18, 1), LayoutOrder = 0 })
			local hexagon = Data.traits.Hexagon
			local modules: { Types.ModuleDef } = if hexagon and hexagon.modules then hexagon.modules else {}
			for i, id in o.moduleOffer do
				local name = id
				for _, m in modules do
					if m.id == id then
						name = m.name
					end
				end
				offerButton(name, Ui.CELL, function()
					Net.Send({ t = "pick_module", index = i })
				end, { kind = "trait", name = "Hexagon", count = 0, note = originNote("Hexagon") })
			end
		elseif o and #o.prototypeOffer > 0 then
			Ui.Label(offerPanel, "Najmi: pick a Prototype", { Size = UDim2.fromScale(0.18, 1), LayoutOrder = 0 })
			for i, id in o.prototypeOffer do
				offerButton(Data.items[id].name, Ui.ITEM, function()
					Net.Send({ t = "pick_prototype", index = i })
				end, { kind = "item", id = id, bag = {} })
			end
			if o.dustTier < 4 then
				offerButton(`Save (next: tier {o.dustTier + 1})`, Ui.PANEL, function()
					Net.Send({ t = "save_dust" })
				end)
			end
		end
		if o and o.specialOffer ~= 0 then
			local def = Data.specials[o.specialOffer]
			offerButton(`{def and def.name or "?"}  {o.specialCost}g`, Ui.SELECT, function()
				Net.Send({ t = "buy_special" })
			end, { kind = "champion", champion = o.specialOffer, star = 1 })
		end
		offerPanel.Visible = offers > 0

		local s = selection
		Ui.Clear(bagFrame)
		if you then
			for i, item in you.bag do
				local b = Ui.Button(bagFrame, Data.items[item].name, function()
					local cur = selection
					if cur.kind == "item" and cur.index ~= i then
						Net.Send({ t = "combine", a = cur.id, b = item })
						choose({ kind = "none" })
					elseif cur.kind == "item" then
						choose({ kind = "none" })
					else
						choose({ kind = "item", index = i, id = item })
					end
				end, {
					Name = `Bag{i}`,
					Size = UDim2.fromScale(0.11, 1),
					LayoutOrder = i,
					BackgroundColor3 = Ui.ITEM,
				})
				Ui.Stroke(b, Ui.SELECT, 3).Enabled = s.kind == "item" and s.index == i
			end
			local owned: { any } = table.clone(you.bench)
			local board: { any } = if mine then mine.board else {}
			for _, u in board do
				table.insert(owned, u)
			end
			for i, champion in you.shop do
				local card = shopCards[i]
				if card then
					local def = Data.champions[champion]
					if def then
						local costColor = Ui.COST[def.cost]
						local copies = Coach.Copies(owned, champion)
						card.button.BackgroundColor3 = Ui.PANEL:Lerp(costColor, 0.35)
						card.button.BackgroundTransparency = if you.gold >= def.cost then 0 else 0.5
						card.stroke.Color = if copies >= 2 then Ui.SELECT else costColor
						card.stroke.Thickness = if copies >= 2 then 5 else 3
						card.name.Text = def.name
						card.cost.Text = `{def.cost}g`
						card.cost.TextColor3 = if you.gold >= def.cost then Ui.SELECT else Ui.BAD
						card.traits.Text = Info.TraitList(def.traits)
						card.owned.Text = if copies >= 2 then "★ 2-star!" elseif copies == 1 then "owned 1" else ""
					else
						card.button.BackgroundColor3 = Ui.CELL
						card.button.BackgroundTransparency = 0.5
						card.stroke.Color = Ui.CELL
						card.stroke.Thickness = 1
						card.name.Text = ""
						card.cost.Text = ""
						card.traits.Text = ""
						card.owned.Text = ""
					end
				end
			end
			rerollButton.Text = `Reroll ({rules and rules.rerollCost or 2}g)`
			xpButton.Text = `Buy XP ({rules and rules.buyXpCost or 4}g)`
			lockButton.Text = if you.shopLocked then "Unlock" else "Lock"
		end
		readyButton.Visible = match.phase == "Planning" and you ~= nil and mine ~= nil and mine.alive

		local pve = false
		for _, f in match.fights do
			if f.home == seat and f.pve then
				pve = true
			end
		end
		if you and mine and not overlay.Visible then
			local cheapest: number? = nil
			for _, champion in you.shop do
				local def = Data.champions[champion]
				if def and (cheapest == nil or def.cost < cheapest) then
					cheapest = def.cost
				end
			end
			coach.Text = Coach.Hint({
				phase = match.phase,
				alive = mine.alive,
				level = you.level,
				boardCount = #mine.board,
				benchCount = #you.bench,
				gold = you.gold,
				cheapestOffer = cheapest,
				bagCount = #you.bag,
				pve = pve,
			})
		else
			coach.Text = ""
		end
		if match.round ~= lastRound.round or match.phase ~= lastRound.phase then
			lastRound = { round = match.round, phase = match.phase }
			if match.phase == "Planning" then
				showBanner(`Round {match.stage}-{match.inStage}  ·  Plan your board`, Ui.TEXT)
			elseif match.phase == "Combat" then
				showBanner(if pve then "Monsters!" else "Fight!", if pve then Ui.SELECT else Ui.BAD)
			end
		end

		view:Show(if mine then mine.board else {}, if you then you.bench else {}, viewer, not replayer:Active())
		highlightSelection()
		renderSelection()
	end

	-- The countdown and HUD numbers tick locally between states.
	local function renderHud()
		if match == nil then
			return
		end
		local left = math.max(0, match.ticksLeft - (os.clock() - stateAt) * (rules and rules.ticksPerSecond or 30))
		local secs = math.ceil(left / (rules and rules.ticksPerSecond or 30))
		roundLabel.Text = `Round {match.stage}-{match.inStage}   {match.phase}   {secs}s`
		local mine = me()
		if you and mine then
			local fielded = fieldedSlots(mine.board)
			local boardText = `Board {fielded}/{you.level}`
			if fielded < you.level and #you.bench > 0 and match.phase == "Planning" then
				boardText = `<font color="{Info.Hex(Ui.BAD)}">{boardText}</font>`
			end
			statsLabel.Text =
				`HP {mine.health}    Gold {you.gold}    Level {you.level}  (XP {you.xp}/{you.xpToNext})    {boardText}`
		elseif seat == 0 then
			statsLabel.Text = "Watching"
		end
	end

	-- ---- Messages ----
	Net.OnMessage(function(msg: any)
		if type(msg) ~= "table" then
			return
		end
		if msg.t == "welcome" then
			seat = msg.seat
			rules = msg.rules
			overlay.Visible = false
			stopReplay()
		elseif msg.t == "state" then
			match = msg.match
			you = msg.you
			stateAt = os.clock()
			if match.phase == "Planning" and replayer:Active() then
				stopReplay()
			end
			render()
		elseif msg.t == "combat" then
			viewer = if msg.fight.away == seat then "B" else "A"
			world:SetViewer(viewer)
			Camera.Point(viewer)
			replayer:Play(msg.log, viewer)
			render()
		elseif msg.t == "refused" then
			say(`Refused: {msg.command} ({msg.code})`, Ui.BAD)
		elseif msg.t == "notice" then
			local n = msg.notice
			if n.kind == "Damaged" then
				say(`You lost {n.amount} HP ({n.health} left)`, Ui.BAD)
			elseif n.kind == "Eliminated" then
				local who = if n.seat == seat then "You are" else `Seat {n.seat} is`
				say(`{who} out (#{n.placement})`, Ui.DIM)
			elseif n.kind == "Drop" then
				local parts: { string } = {}
				if n.gold > 0 then
					table.insert(parts, `{n.gold} gold`)
				end
				if n.champion > 0 then
					table.insert(parts, Data.champions[n.champion].name)
				end
				if n.item > 0 then
					table.insert(parts, Data.items[n.item].name)
				end
				say(`Loot: {table.concat(parts, ", ")}`, Ui.SELECT)
			elseif n.kind == "LevelUp" then
				say(`Level {n.level}!`, Ui.GOOD)
			elseif n.kind == "StarUp" then
				say(`{Data.champions[n.champion].name} is now {Ui.Stars(n.star)}`, Ui.SELECT)
			end
		elseif msg.t == "match_over" then
			Ui.Clear(overlay)
			local size = textSize()
			local function line(text: string, color: Color3, big: boolean?)
				local l = Ui.Label(overlay, text, {
					ZIndex = 31,
					Size = UDim2.new(1, 0, 0, if big then size * 3 else size * 1.6),
					TextColor3 = color,
					LayoutOrder = #overlay:GetChildren(),
					Font = if big then Enum.Font.GothamBold else Enum.Font.GothamMedium,
				})
				local limit = l:FindFirstChildOfClass("UITextSizeConstraint")
				if limit then
					limit.MaxTextSize = if big then size * 2 else size
				end
			end
			if msg.placement == 1 then
				line("YOU WIN!", Ui.GOOD, true)
			elseif msg.placement > 0 then
				line(`You placed #{msg.placement}`, if msg.placement <= 4 then Ui.SELECT else Ui.TEXT, true)
			else
				line(`Seat {msg.winner} won`, Ui.TEXT, true)
			end
			local standings: { any } = if match then table.clone(match.players) else {}
			table.sort(standings, function(a: any, b: any): boolean
				local pa = if a.alive then 1 else a.placement
				local pb = if b.alive then 1 else b.placement
				if pa ~= pb then
					return pa < pb
				end
				return a.seat < b.seat
			end)
			for _, p in standings do
				local place = if p.alive then 1 else p.placement
				line(`#{place}   {p.name}`, if p.seat == seat then Ui.SELECT else Ui.TEXT)
			end
			line("A new match starts in 15 s", Ui.DIM)
			overlay.Visible = true
			coach.Text = ""
		end
	end)

	RunService.RenderStepped:Connect(function()
		replayer:Step()
		renderHud()
	end)

	DragDrop.Start(world, view, {
		unitAt = function(spot: Arena.Spot): number?
			local u = if you then spotUnit(spot) else nil
			return if u then u.id else nil
		end,
		canDrop = function(_unit: number, from: Arena.Spot, to: Arena.Spot): boolean
			if to.kind == "Bench" then
				return from.kind == "Bench" or boardOpen()
			end
			if not boardOpen() or to.y > 3 then
				return false
			end
			if from.kind == "Bench" and boardUnitAt(to.x, to.y) == nil then
				local mine = me()
				return mine ~= nil and you ~= nil and fieldedSlots(mine.board) < you.level
			end
			return true
		end,
		overShop = function(point: Vector2): boolean
			local at, size = shopBar.AbsolutePosition, shopBar.AbsoluteSize
			return point.X >= at.X and point.X <= at.X + size.X and point.Y >= at.Y and point.Y <= at.Y + size.Y
		end,
		onDrop = function(unit: number, to: DragDrop.Target)
			if to == "Sell" then
				Net.Send({ t = "sell", unit = unit })
			else
				local spot = to :: Arena.Spot
				if spot.kind == "Bench" then
					Net.Send({ t = "move", unit = unit, location = "Bench", x = spot.slot, y = 0 })
				else
					Net.Send({ t = "move", unit = unit, location = "Board", x = spot.x, y = spot.y })
				end
			end
			choose({ kind = "none" })
		end,
		onTap = function(spot: Arena.Spot?)
			if you == nil then
				return
			end
			if spot == nil then
				if selection.kind ~= "none" then
					choose({ kind = "none" })
				end
			elseif spot.kind == "Bench" then
				tapSpot(benchUnitAt(spot.slot), "Bench", spot.slot, 0)
			elseif viewer == "A" and not replayer:Active() and spot.y <= 3 then
				tapSpot(boardUnitAt(spot.x, spot.y), "Board", spot.x, spot.y)
			end
		end,
		onDragChanged = function(dragging: boolean, overShop: boolean)
			sellHint.Visible = dragging
			sellStroke.Enabled = overShop
			highlightSelection()
		end,
	})

	Net.Send({ t = "sync" })
end

return App
