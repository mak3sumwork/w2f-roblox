--!strict
-- The client: the 3D arena (Board/*, Camera, Combat/Replayer) under the HUD (Hud/*). Everything shown comes from the
-- server's last `state`; every input only SENDS a command (docs/PROTOCOL.md) and the world changes when the next `state`
-- arrives. The HUD follows the user's reference screenshot, in design pixels for a 1080-pixel-tall screen scaled to the
-- real one (bigger on touch screens), and tells the camera how much of the screen it covers so the board always fits.
--
-- Layout: the top strip (stage, rounds, players left), items far left with traits beside them, players on the right, the
-- gear top right, the shop bar along the bottom (planner button to its left, fight recap above its right end), the unit
-- count "3 / 5" in the middle while you drag a unit. Hover anything for its tooltip (board units too), click to pin it;
-- drag units (onto the shop to sell) and items (onto units). Hotkeys: D refresh, F buy XP, E sell / W move the unit under
-- the pointer, Space back from scouting.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Arena = require(script.Parent:WaitForChild("Board"):WaitForChild("Arena"))
local Atoms = require(script.Parent:WaitForChild("Hud"):WaitForChild("Atoms"))
local BoardView = require(script.Parent:WaitForChild("Board"):WaitForChild("BoardView"))
local Camera = require(script.Parent:WaitForChild("Camera"))
local Contracts = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Match"):WaitForChild("Contracts"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local DragDrop = require(script.Parent:WaitForChild("Board"):WaitForChild("DragDrop"))
local Hotkeys = require(script.Parent:WaitForChild("Hud"):WaitForChild("Hotkeys"))
local ItemBench = require(script.Parent:WaitForChild("Hud"):WaitForChild("ItemBench"))
local Items = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Engine"):WaitForChild("Items"))
local Net = require(script.Parent:WaitForChild("Net"))
local Planner = require(script.Parent:WaitForChild("Hud"):WaitForChild("Planner"))
local PlayerList = require(script.Parent:WaitForChild("Hud"):WaitForChild("PlayerList"))
local PlayerState = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Match"):WaitForChild("PlayerState"))
local Prefs = require(script.Parent:WaitForChild("Prefs"))
local Recap = require(script.Parent:WaitForChild("Hud"):WaitForChild("Recap"))
local Replayer = require(script.Parent:WaitForChild("Combat"):WaitForChild("Replayer"))
local Scene = require(script.Parent:WaitForChild("Board"):WaitForChild("Scene"))
local Settings = require(script.Parent:WaitForChild("Hud"):WaitForChild("Settings"))
local ShopBar = require(script.Parent:WaitForChild("Hud"):WaitForChild("ShopBar"))
local StageTracker = require(script.Parent:WaitForChild("Hud"):WaitForChild("StageTracker"))
local Style = require(script.Parent:WaitForChild("Hud"):WaitForChild("Style"))
local Tips = require(script.Parent:WaitForChild("Hud"):WaitForChild("Tips"))
local Tooltip = require(script.Parent:WaitForChild("Hud"):WaitForChild("Tooltip"))
local TraitTracker = require(script.Parent:WaitForChild("Hud"):WaitForChild("TraitTracker"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Engine"):WaitForChild("Types"))
local UnitStats = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"):WaitForChild("UnitStats"))

local App = {}

local DESIGN_HEIGHT = 1080
local MIN_DESIGN_WIDTH = 1500 -- the shop bar (1324) plus the planner button always fit
local TOUCH_BOOST = 1.35 -- touch screens get a bigger HUD
local HOVER_DELAY = 0.18
-- Contract tiers on the offer buttons: Coal, Ruby, Diamond.
local CONTRACT_COLOR = { Color3.fromRGB(44, 44, 48), Color3.fromRGB(96, 22, 40), Color3.fromRGB(32, 78, 104) }

type Selection = { kind: "none" } | { kind: "unit", id: number } | { kind: "item", index: number, id: number }

type Hovered = {
	key: string,
	where: "board" | "bench" | "scout" | "fight",
	unit: any,
	feet: Vector3,
	fight: any?,
}

local rules = Items.Rules(Data.items)
local library = UnitStats.Library(Data.champions, Data.monsters, Data.specials, Data.traits, Data.items)

function App.Start(gui: ScreenGui)
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local player = Players.LocalPlayer

	-- ---- State (the last messages) ----
	local seat = 0
	local rulesView: any = nil
	local match: any = nil
	local you: any = nil
	local stateAt = os.clock()
	local selection: Selection = { kind = "none" }
	local lastRound = { round = -1, phase = "" }
	local viewer = "A"
	local scoutSeat = 0
	local traitLit: string? = nil
	local hovered: Hovered? = nil
	local hoverToken = 0
	local boardStats: { [number]: UnitStats.Stats } = {}
	local scoutStats: { [number]: UnitStats.Stats } = {}
	local draggingUnit = false

	-- ---- Root: design pixels, scaled to the screen ----
	local scaleObj = Instance.new("UIScale")
	local root = Style.new("Frame", {
		Name = "Root",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(1920, 1080),
		Parent = gui,
	})
	scaleObj.Parent = root
	local function scale(): number
		return scaleObj.Scale
	end

	-- ---- World ----
	local world = Arena.new(workspace)
	Scene.Apply(workspace, world:Model())
	local view = BoardView.new(workspace)
	local replayer = Replayer.new(workspace, root)
	Camera.Point(viewer)

	-- ---- Lookups into the last state ----
	local function playerOf(s: number): any
		if match == nil then
			return nil
		end
		for _, p in match.players do
			if p.seat == s then
				return p
			end
		end
		return nil
	end
	local function me(): any
		return playerOf(seat)
	end
	local function scouting(): boolean
		return scoutSeat ~= 0 and scoutSeat ~= seat
	end
	local function opponent(): number
		if match == nil then
			return 0
		end
		for _, f in match.fights do
			if f.home == seat then
				return if f.pve then -1 else f.away
			elseif f.away == seat then
				return f.home
			end
		end
		return 0
	end
	local function fightingMonsters(): boolean
		if match == nil then
			return false
		end
		for _, f in match.fights do
			if f.home == seat and f.pve then
				return true
			end
		end
		return false
	end
	local function fieldedSlots(board: { any }): number
		local n = 0
		for _, u in board do
			n += if u.plant then 0 else (u.slots or 1)
		end
		return n
	end
	local function findUnit(id: number): (any, string?)
		local p = me()
		if p then
			for _, u in p.board do
				if u.id == id then
					return u, "board"
				end
			end
		end
		if you then
			for _, u in you.bench do
				if u.id == id then
					return u, "bench"
				end
			end
		end
		return nil, nil
	end
	local function boardUnitAt(board: { any }, x: number, y: number): any
		for _, u in board do
			if u.x == x and u.y == y then
				return u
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
	local function myBoard(): { any }
		local p = me()
		return if p then p.board else {}
	end
	local function shownBoard(): { any }
		if scouting() then
			local p = playerOf(scoutSeat)
			return if p then p.board else {}
		end
		return myBoard()
	end
	local function starUp(champion: number): number
		local ones, twos = 0, 0
		local function count(list: { any })
			for _, u in list do
				if u.champion == champion then
					if u.star == 1 then
						ones += 1
					elseif u.star == 2 then
						twos += 1
					end
				end
			end
		end
		count(myBoard())
		if you then
			count(you.bench)
		end
		if ones >= 2 then
			return if twos >= 2 then 3 else 2
		end
		return 0
	end
	local function sideContext(): Types.SideContext?
		local p = me()
		if p == nil or you == nil then
			return nil
		end
		local o = you.origins
		return {
			level = p.level,
			seliniPath = if o then o.seliniPath else nil,
			seliniGold = if o then o.seliniGold else 0,
			modules = if o then table.clone(o.modules) else {},
			teamMods = Contracts.SignedMods(you.contracts.signed),
		}
	end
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

	-- ---- Shared context for the HUD modules ----
	local render: () -> ()
	local tooltip: Tooltip.Tooltip
	local planner: Planner.Planner
	local players: PlayerList.PlayerList
	local ctx: any = {}
	ctx.scale = scale
	ctx.you = function(): any
		return you
	end
	ctx.me = me
	ctx.match = function(): any
		return match
	end
	ctx.rules = function(): any
		return rulesView
	end
	ctx.seat = function(): number
		return seat
	end
	ctx.phase = function(): string
		return if match then match.phase else ""
	end
	ctx.opponent = opponent
	ctx.scouting = function(): number
		return if scouting() then scoutSeat else 0
	end
	ctx.viewedPlayer = function(): any
		return if scouting() then playerOf(scoutSeat) else me()
	end
	ctx.send = function(c: { [string]: any })
		Net.Send(c)
	end
	ctx.starUp = starUp
	ctx.planned = function(champion: number): boolean
		return planner ~= nil and planner.Has(champion)
	end
	ctx.onPrefs = function(fn: () -> ())
		Prefs.Changed(function()
			fn()
		end)
	end
	ctx.repaintPlayers = function()
		if players then
			players.Render()
		end
	end
	local function traitSet(name: string?): { [number]: boolean }?
		if name == nil then
			return nil
		end
		local set: { [number]: boolean } = {}
		for _, id in Data.championIds do
			if table.find(Data.champions[id].traits, name) then
				set[id] = true
			end
		end
		return set
	end
	ctx.setTraitLit = function(name: string?)
		traitLit = name
		ctx.traitLit = name
		view:Light(traitSet(name), if name then Color3.fromRGB(255, 236, 170) else nil)
		render()
	end
	ctx.tips = {
		unit = function(body: Frame, info: any)
			local stats = UnitStats.Alone(library, {
				id = 0,
				champion = info.champion,
				star = info.star,
				x = 3,
				y = 0,
				items = info.items or {},
			})
			Tips.Unit(body, {
				champion = info.champion,
				star = info.star,
				items = info.items or {},
				stats = stats,
				planned = info.shop and ctx.planned(info.champion),
			})
		end,
		item = function(body: Frame, id: number, held: { number })
			Tips.Item(body, id, held)
		end,
		trait = function(body: Frame, name: string)
			local viewed = ctx.viewedPlayer()
			local count = 0
			local fielded: { [number]: boolean } = {}
			if viewed then
				for _, tr in viewed.traits do
					if tr.name == name then
						count = tr.count
					end
				end
				for _, u in viewed.board do
					fielded[u.champion] = true
				end
			end
			Tips.Trait(body, {
				name = name,
				count = count,
				note = if scouting() then nil else originNote(name),
				fielded = fielded,
			})
		end,
		odds = function(body: Frame)
			local level = if you then you.level else 1
			Style.Text(`Shop odds at level {level}`, 18, { FontFace = Style.BODY_HEAVY, Parent = body })
			Style.Paragraph("The chance that each card in a new shop is a 1, 2, 3, 4 or 5 cost champion.", 15, {
				TextColor3 = Style.DIM,
				Parent = body,
			})
		end,
	}

	-- ---- HUD modules (back to front) ----
	local stage = StageTracker.new(root, ctx)
	local items = ItemBench.new(root, ctx)
	local traits = TraitTracker.new(root, ctx)
	players = PlayerList.new(root, ctx)
	local shop = ShopBar.new(root, ctx)
	local recap = Recap.new(root)

	-- The unit count in the middle while you hold a unit: "3 / 5" (fielded / level).
	local countLabel = Style.Text("", 76, {
		Name = "UnitCount",
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 150),
		Size = UDim2.fromOffset(500, 90),
		TextColor3 = Color3.fromRGB(150, 205, 255),
		Visible = false,
		Parent = root,
	})
	Style.new("UIStroke", { Color = Style.INK, Thickness = 3, Transparency = 0.2, Parent = countLabel })

	-- Toasts (loot, damage, level up) under the top strip.
	local toasts = Style.new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, StageTracker.HEIGHT + 14),
		Size = UDim2.fromOffset(760, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = root,
	}, { Style.list(Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Center) })
	local scoutNote = Style.Text("", 17, {
		Name = "Scouting",
		LayoutOrder = 0,
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.XP,
		TextXAlignment = Enum.TextXAlignment.Center,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 32),
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.2,
		Visible = false,
		Parent = toasts,
	}, { Style.corner(16), Style.padding(16, 16, 0, 0), Style.stroke(Style.XP, 1, 0.3) })
	local function say(text: string, color: Color3?)
		local l = Style.Text(text, 18, {
			LayoutOrder = 1,
			FontFace = Style.BODY_HEAVY,
			TextColor3 = color or Style.TEXT,
			TextXAlignment = Enum.TextXAlignment.Center,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 32),
			BackgroundColor3 = Style.INK,
			BackgroundTransparency = 0.15,
			Parent = toasts,
		}, { Style.corner(16), Style.padding(16, 16, 0, 0), Style.stroke(color or Style.LINE, 1, 0.4) })
		local count = 0
		for _, c in toasts:GetChildren() do
			if c:IsA("TextLabel") and c ~= scoutNote then
				count += 1
			end
		end
		if count > 3 then
			for _, c in toasts:GetChildren() do
				if c:IsA("TextLabel") and c ~= scoutNote and c ~= l then
					c:Destroy()
					break
				end
			end
		end
		task.delay(2.6, function()
			if l.Parent then
				Style.tween(l, 0.4, { TextTransparency = 1, BackgroundTransparency = 1 })
				local s = l:FindFirstChildOfClass("UIStroke")
				if s then
					Style.tween(s, 0.4, { Transparency = 1 })
				end
				task.delay(0.45, function()
					l:Destroy()
				end)
			end
		end)
	end

	-- Phase banner (centre).
	local banner = Style.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromOffset(900, 92),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	Style.new("UIGradient", {
		Color = ColorSequence.new(Style.INK),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.25),
			NumberSequenceKeypoint.new(0.75, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = banner,
	})
	local bannerTitle = Style.Text("", 52, {
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 60),
		Position = UDim2.fromOffset(0, 4),
		Parent = banner,
	})
	local bannerSub = Style.Text("", 18, {
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.DIM,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 64),
		Parent = banner,
	})
	local bannerScale = Style.new("UIScale", { Parent = banner }) :: UIScale
	local bannerToken = 0
	local function showBanner(title: string, sub: string, color: Color3)
		bannerToken += 1
		local token = bannerToken
		banner.Visible = true
		bannerTitle.Text = title
		bannerTitle.TextColor3 = color
		bannerSub.Text = sub
		banner.BackgroundTransparency = 0
		bannerTitle.TextTransparency = 1
		bannerSub.TextTransparency = 1
		bannerScale.Scale = 0.92
		Style.tween(bannerScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		Style.tween(bannerTitle, 0.25, { TextTransparency = 0 })
		Style.tween(bannerSub, 0.25, { TextTransparency = 0 })
		task.delay(1.5, function()
			if token ~= bannerToken then
				return
			end
			Style.tween(bannerTitle, 0.4, { TextTransparency = 1 })
			Style.tween(bannerSub, 0.4, { TextTransparency = 1 })
			Style.tween(banner, 0.4, { BackgroundTransparency = 1 }).Completed:Connect(function()
				if token == bannerToken then
					banner.Visible = false
				end
			end)
		end)
	end

	-- Origin offers (Hexagon modules, Najmi prototypes + Save, the special shop slot): a row above the shop.
	local offers = Style.new("Frame", {
		Name = "Offers",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(ShopBar.HEIGHT + 40)),
		Size = UDim2.fromOffset(0, 62),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Style.PANEL,
		BackgroundTransparency = 0.05,
		Visible = false,
		Parent = root,
	}, {
		Style.corner(6),
		Style.stroke(Style.LINE, 1.5, 0),
		Style.padding(14, 14, 10, 10),
		Style.list(Enum.FillDirection.Horizontal, 10, nil, Enum.VerticalAlignment.Center),
	})
	local offersKey = ""

	planner = Planner.new(root, ctx)
	local settings = Settings.new(root)
	-- Gear (top right) and the round planner button left of the shop.
	local gear: TextButton = Style.new("TextButton", {
		Name = "SettingsButton",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 10),
		Size = UDim2.fromOffset(57, 57),
		BackgroundColor3 = Style.PANEL,
		FontFace = Style.BODY_HEAVY,
		TextSize = 30,
		TextColor3 = Style.DIM,
		Text = "⚙",
		Parent = root,
	}, { Style.round(), Style.stroke(Style.LINE, 1.5, 0) })
	gear.Activated:Connect(function()
		planner.Close()
		settings.Toggle()
	end)
	local planButton: TextButton = Style.new("TextButton", {
		Name = "PlannerButton",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(0.5, -(ShopBar.WIDTH / 2 + 12), 1, -ShopBar.HEIGHT + 4),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = Style.PANEL,
		FontFace = Style.BODY_HEAVY,
		TextSize = 26,
		TextColor3 = Style.DIM,
		Text = "▶",
		Parent = root,
	}, { Style.round(), Style.stroke(Style.LINE, 1.5, 0) })
	planButton.Activated:Connect(function()
		settings.Close()
		planner.Toggle()
	end)
	for _, b in { gear, planButton } do
		b.MouseEnter:Connect(function()
			Style.tween(b, 0.12, { TextColor3 = Style.TEXT })
			local text = if b == gear then "Settings" else "Team Planner"
			tooltip:Show(`button:{text}`, function(body: Frame)
				Style.Text(text, 17, { FontFace = Style.BODY_HEAVY, Parent = body })
			end, Tooltip.Of(b))
		end)
		b.MouseLeave:Connect(function()
			Style.tween(b, 0.12, { TextColor3 = Style.DIM })
			tooltip:Hide(if b == gear then "button:Settings" else "button:Team Planner")
		end)
	end

	-- End screen.
	local endScreen = Style.new("Frame", {
		Name = "EndScreen",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(520, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Style.PANEL,
		Visible = false,
		ZIndex = 45,
		Parent = root,
	}, {
		Style.corner(8),
		Style.stroke(Style.LINE_HI, 2, 0),
		Style.padding(24, 24, 22, 22),
		Style.list(Enum.FillDirection.Vertical, 8, Enum.HorizontalAlignment.Center),
	})

	tooltip = Tooltip.new(root, scale)
	ctx.tooltip = tooltip

	-- ---- Fit the HUD to the screen, and the camera to the HUD ----
	local function fit()
		local size = gui.AbsoluteSize
		if size.X < 2 or size.Y < 2 then
			return
		end
		local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		local s = size.Y / DESIGN_HEIGHT * (Prefs.Get("uiScale") or 1) * (if touch then TOUCH_BOOST else 1)
		s = math.min(s, size.X / MIN_DESIGN_WIDTH)
		scaleObj.Scale = s
		root.Size = UDim2.fromOffset(math.floor(size.X / s + 0.5), math.floor(size.Y / s + 0.5))
		local top = (StageTracker.HEIGHT + 10) * s / size.Y
		local bottom = (ShopBar.HEIGHT + 12) * s / size.Y
		local side = (TraitTracker.X + 210) * s / size.X
		Camera.SetSafe(top, bottom, side, Prefs.Get("cameraClose") == true)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(fit)
	Prefs.Changed(function(key: string, value: any)
		if key == "uiScale" or key == "cameraClose" then
			fit()
		elseif key == "accessibleCosts" then
			Style.SetAccessibleCosts(value == true)
			render()
		end
	end)
	fit()

	-- Pointer over a HUD panel? (then the board under it gets no hover / clicks)
	local blockers: { GuiObject } = {
		stage.frame,
		shop.frame,
		recap.frame,
		offers,
		gear,
		planButton,
		planner.frame,
		settings.frame,
		endScreen,
	}
	local function visibleChain(g: GuiObject): boolean
		local node: Instance? = g
		while node and node ~= gui do
			if node:IsA("GuiObject") and not node.Visible then
				return false
			end
			node = node.Parent
		end
		return true
	end
	local function inside(g: GuiObject, point: Vector2): boolean
		local at, size = g.AbsolutePosition, g.AbsoluteSize
		return point.X >= at.X and point.X <= at.X + size.X and point.Y >= at.Y and point.Y <= at.Y + size.Y
	end
	local function overGui(point: Vector2): boolean
		if tooltip:Contains(point) or shop.Contains(point) then
			return true
		end
		for _, g in blockers do
			if visibleChain(g) and inside(g, point) then
				return true
			end
		end
		for _, holder in { traits.frame, items.frame, players.frame } do
			for _, d in holder:GetChildren() do
				if d:IsA("GuiButton") and inside(d, point) then
					return true
				end
			end
		end
		return false
	end

	-- ---- Unit tooltips ----
	local function stopReplay()
		replayer:Stop()
		viewer = "A"
		world:SetViewer(viewer)
		Camera.Point(viewer)
	end

	local function boardOpen(): boolean
		return match ~= nil and match.phase == "Planning" and viewer == "A" and not replayer:Active() and not scouting()
	end

	local function unitTip(h: Hovered): Tooltip.Builder
		return function(body: Frame)
			local u = h.unit
			if h.where == "fight" then
				local f = h.fight
				local base = UnitStats.Alone(library, {
					id = 0,
					champion = u.champion,
					star = u.star,
					x = 3,
					y = 0,
					items = u.items or {},
				})
				if base then
					base.maxHp = f.maxHp
					base.manaMax = u.manaMax
					base.range = u.range
				end
				Tips.Unit(body, {
					champion = u.champion,
					star = u.star,
					items = u.items or {},
					stats = base,
					health = f.hp,
					owner = if f.mine then nil else "Enemy",
				})
				return
			end
			local stats = if h.where == "board"
				then boardStats[u.id]
				elseif h.where == "scout" then scoutStats[u.id]
				else UnitStats.Alone(library, u)
			local mine = h.where == "board" or h.where == "bench"
			local def = Data.champions[u.champion]
			local canSell = mine and not u.plant and (h.where == "bench" or boardOpen())
			local owner: string? = nil
			if h.where == "scout" then
				local p = playerOf(scoutSeat)
				owner = if p then `{p.name}'s unit` else nil
			end
			Tips.Unit(body, {
				champion = u.champion,
				star = u.star,
				items = u.items,
				stats = stats,
				owner = owner,
				sell = if canSell then (if def then PlayerState.SellValue(def.cost, u.star) else 0) else nil,
				onSell = if canSell
					then function()
						Net.Send({ t = "sell", unit = u.id })
						tooltip:Unpin()
					end
					else nil,
				onUnequip = if mine and (h.where == "bench" or boardOpen())
					then function(slot: number)
						Net.Send({ t = "unequip", unit = u.id, slot = slot })
					end
					else nil,
			})
		end
	end

	local function anchorAt(feet: Vector3): Tooltip.Anchor
		local cam = workspace.CurrentCamera
		local top = cam:WorldToViewportPoint(feet + Vector3.new(0, 7, 0))
		local bottom = cam:WorldToViewportPoint(feet)
		local h = math.max(40, bottom.Y - top.Y)
		local w = h * 0.8
		return { position = Vector2.new(bottom.X - w / 2, top.Y), size = Vector2.new(w, h) }
	end

	local function unitUnder(point: Vector2): Hovered?
		local ray = workspace.CurrentCamera:ViewportPointToRay(point.X, point.Y)
		if replayer:Active() then
			local ground = Arena.GroundPoint(ray.Origin, ray.Direction)
			local f = if ground then replayer:FighterAt(ground) else nil
			if f then
				return {
					key = `fight:{f.info.id}`,
					where = "fight",
					unit = f.info,
					feet = f.model:Feet().Position,
					fight = f,
				}
			end
			local spot = world:Pick(ray.Origin, ray.Direction)
			if spot and spot.kind == "Bench" then
				local u = benchUnitAt(spot.slot)
				if u then
					return {
						key = `unit:{u.id}`,
						where = "bench",
						unit = u,
						feet = Arena.BenchPosition(spot.slot, viewer),
					}
				end
			end
			return nil
		end
		local spot = world:Pick(ray.Origin, ray.Direction)
		if spot == nil then
			return nil
		end
		if spot.kind == "Bench" then
			if scouting() then
				return nil
			end
			local u = benchUnitAt(spot.slot)
			return if u
				then { key = `unit:{u.id}`, where = "bench", unit = u, feet = Arena.BenchPosition(spot.slot, viewer) }
				else nil
		end
		if spot.y > 3 then
			return nil
		end
		local u = boardUnitAt(shownBoard(), spot.x, spot.y)
		if u == nil then
			return nil
		end
		return {
			key = `{if scouting() then "scout" else "unit"}:{u.id}`,
			where = if scouting() then "scout" else "board",
			unit = u,
			feet = Arena.HexPosition(spot.x, spot.y),
		}
	end

	local function showUnit(h: Hovered, pin: boolean?)
		tooltip:Show(h.key, unitTip(h), anchorAt(h.feet), pin)
	end

	-- ---- Selection (tap flows) ----
	local function choose(s: Selection)
		selection = s
		render()
	end
	ctx.itemSelected = function(): number?
		local s = selection
		return if s.kind == "item" then s.index else nil
	end
	ctx.selectItem = function(index: number, id: number)
		local s = selection
		if s.kind == "item" and s.index == index then
			choose({ kind = "none" })
		elseif s.kind == "item" then
			Net.Send({ t = "combine", a = s.id, b = id })
			choose({ kind = "none" })
		else
			choose({ kind = "item", index = index, id = id })
		end
	end

	-- ---- Item drag ----
	local function myUnitAtPoint(point: Vector2): (any, Arena.Spot?)
		if scouting() then
			return nil, nil
		end
		local ray = workspace.CurrentCamera:ViewportPointToRay(point.X, point.Y)
		local spot = world:Pick(ray.Origin, ray.Direction)
		if spot == nil then
			return nil, nil
		end
		if spot.kind == "Bench" then
			return benchUnitAt(spot.slot), spot
		end
		if viewer ~= "A" or replayer:Active() or spot.y > 3 then
			return nil, nil
		end
		return boardUnitAt(myBoard(), spot.x, spot.y), spot
	end
	local function bagTokenAt(point: Vector2, except: number): number?
		for _, d in items.frame:GetChildren() do
			if d:IsA("GuiButton") and d.LayoutOrder ~= except and inside(d, point) then
				return d.LayoutOrder
			end
		end
		return nil
	end
	ctx.previewItem = function(id: number, point: Vector2): string?
		world:Highlight(nil)
		local item = Data.items[id]
		local other = bagTokenAt(point, -1)
		if other and you then
			local otherId = you.bag[other]
			local made = if otherId then rules.recipe(id, otherId) else nil
			return if made then `Makes {Data.items[made].name}` else nil
		end
		local u, spot = myUnitAtPoint(point)
		if u == nil or spot == nil then
			return nil
		end
		local def = Atoms.Champion(u.champion)
		local name = if def then def.name else "it"
		local color = Style.GOOD
		local text = `Give {name} {item.name}`
		local makes = false
		if item.kind == "Consumable" then
			text = `Use {item.name} on {name}`
		elseif item.component then
			for _, held in u.items do
				local made = rules.recipe(id, held)
				if made and Data.items[held].component then
					text = `{name}: makes {Data.items[made].name}`
					makes = true
					break
				end
			end
		end
		local full = #u.items >= (rulesView and rulesView.maxItemsPerUnit or 3)
		if item.kind ~= "Consumable" and full and not makes then
			text = `{name} holds 3 items`
			color = Style.BAD
		end
		world:Highlight(spot, color)
		return text
	end
	ctx.dropItem = function(index: number, id: number, point: Vector2)
		world:Highlight(nil)
		local other = bagTokenAt(point, index)
		if other and you and you.bag[other] then
			Net.Send({ t = "combine", a = id, b = you.bag[other] })
			return
		end
		local u = myUnitAtPoint(point)
		if u then
			Net.Send({ t = "equip", unit = u.id, item = id })
		end
	end

	-- ---- Scouting ----
	local function scout(s: number)
		if s == seat or s == scoutSeat or replayer:Active() then
			scoutSeat = 0
		else
			scoutSeat = s
		end
		tooltip:Unpin()
		selection = { kind = "none" }
		render()
	end
	ctx.scout = scout

	-- ---- Render everything from the last state ----
	render = function()
		if match == nil then
			return
		end
		if scouting() and (playerOf(scoutSeat) == nil or replayer:Active()) then
			scoutSeat = 0
		end
		boardStats = UnitStats.Board(library, myBoard(), sideContext())
		local scouted = if scouting() then playerOf(scoutSeat) else nil
		scoutStats = if scouted
			then UnitStats.Board(library, scouted.board, { level = scouted.level, seliniGold = 0, modules = {} })
			else {}

		stage.Render()
		traits.Render()
		players.Render()
		shop.Render()
		items.Render()

		local mine = me()
		if you and mine then
			countLabel.Text = `{fieldedSlots(mine.board)} / {you.level}`
		end
		-- Gold coins over the sockets: yours on your side; during a fight the opponent's on theirs (interest is public).
		local mySide = if viewer == "B" then "B" else "A"
		local theirSide = if mySide == "A" then "B" else "A"
		world:SetCoins(mySide, if mine then mine.interest or 0 else 0)
		local fightOpp = if replayer:Active() then playerOf(opponent()) else nil
		world:SetCoins(theirSide, if fightOpp then fightOpp.interest or 0 else 0)
		countLabel.Visible = draggingUnit

		if scouted then
			scoutNote.Visible = true
			scoutNote.Text = `Scouting {scouted.name}  ·  {Hotkeys.KeyName("Home")} or click yourself to return`
		else
			scoutNote.Visible = false
		end

		-- Origin offers.
		local o = if you then you.origins else nil
		local dealKey = if you then `{table.concat(you.contracts.offer, ",")}|{you.contracts.offerTier}` else ""
		local key = if o
			then `{table.concat(o.moduleOffer, ",")}|{table.concat(o.prototypeOffer, ",")}|{o.dustTier}|{o.specialOffer}|{o.specialCost}|{dealKey}`
			else ""
		if key ~= offersKey then
			offersKey = key
			for _, c in offers:GetChildren() do
				if c:IsA("GuiObject") then
					c:Destroy()
				end
			end
			local count = 0
			local function title(text: string)
				Style.Text(text, 16, {
					LayoutOrder = 0,
					FontFace = Style.BODY_HEAVY,
					TextColor3 = Style.GOLD,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 40),
					Parent = offers,
				})
			end
			local function option(
				label: string,
				color: Color3,
				onClick: () -> (),
				tip: Tooltip.Builder?,
				itemId: number?
			)
				count += 1
				local b = Style.Button({
					LayoutOrder = count,
					Size = UDim2.fromOffset(0, 42),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundColor3 = color,
					TextSize = 16,
					Text = label,
					Parent = offers,
				}, onClick)
				Style.padding(if itemId then 44 else 14, 14, 0, 0).Parent = b.button
				if itemId then
					Atoms.ItemToken(itemId, 30, {
						AnchorPoint = Vector2.new(0, 0.5),
						Position = UDim2.new(0, -36, 0.5, 0),
						Parent = b.button,
					})
				end
				if tip then
					local owner = `offer:{count}`
					b.button.MouseEnter:Connect(function()
						tooltip:Show(owner, tip, Tooltip.Of(b.button))
					end)
					b.button.MouseLeave:Connect(function()
						tooltip:Hide(owner)
					end)
				end
			end
			local deal = if you then you.contracts else nil
			if deal and #deal.offer > 0 then
				local tierName = string.upper(Contracts.TIERS[deal.offerTier] or "")
				title(`{tierName} CONTRACT · SIGN ONE`)
				for i, id in deal.offer do
					local def = Contracts.Get(id)
					if def then
						option(
							`{def.name}  ·  {Style.Paint(Contracts.Describe(def, deal.offerTier), Style.DIM)}`,
							CONTRACT_COLOR[deal.offerTier] or Style.RAISED,
							function()
								Net.Send({ t = "sign_contract", index = i })
							end
						)
					end
				end
			elseif o and #o.moduleOffer > 0 then
				title("HEXAGON · PICK A MODULE")
				local hexagon = Data.traits.Hexagon
				local modules: { Types.ModuleDef } = if hexagon and hexagon.modules then hexagon.modules else {}
				for i, id in o.moduleOffer do
					local name = id
					for _, m in modules do
						if m.id == id then
							name = m.name
						end
					end
					option(name, Style.RAISED, function()
						Net.Send({ t = "pick_module", index = i })
					end, function(body: Frame)
						ctx.tips.trait(body, "Hexagon")
					end)
				end
			elseif o and #o.prototypeOffer > 0 then
				title("NAJMI · PICK A PROTOTYPE")
				for i, id in o.prototypeOffer do
					option(Data.items[id].name, Style.RAISED, function()
						Net.Send({ t = "pick_prototype", index = i })
					end, function(body: Frame)
						Tips.Item(body, id, {})
					end, id)
				end
				if o.dustTier < 4 then
					option(`Save (next: tier {o.dustTier + 1})`, Style.PANEL_HI, function()
						Net.Send({ t = "save_dust" })
					end)
				end
			end
			if o and o.specialOffer ~= 0 then
				local def = Data.specials[o.specialOffer]
				local special = o.specialOffer
				option(
					`{def and def.name or "?"}  ·  {Style.Paint(`{o.specialCost} gold`, Style.GOLD)}`,
					Color3.fromRGB(60, 50, 26),
					function()
						Net.Send({ t = "buy_special" })
					end,
					function(body: Frame)
						Tips.Unit(body, { champion = special, star = 1, items = {} })
					end
				)
			end
			offers.Visible = count > 0
		end

		-- Round banners.
		if match.round ~= lastRound.round or match.phase ~= lastRound.phase then
			local first = lastRound.round == -1
			lastRound = { round = match.round, phase = match.phase }
			if not first then
				if match.phase == "Planning" then
					showBanner(`ROUND {match.stage}-{match.inStage}`, "Plan your board", Style.TEXT)
					recap.SetOpen(false)
				elseif match.phase == "Combat" then
					local pve = fightingMonsters()
					local opp = playerOf(opponent())
					showBanner(
						if pve then "MONSTERS" else "FIGHT",
						if pve then "Creep round: winning drops loot" elseif opp then `against {opp.name}` else "",
						if pve then Color3.fromRGB(140, 220, 150) else Style.BAD
					)
				end
			end
		end

		-- The world: your board (or the scouted one) and your bench, outside a replay.
		local board = if scouted then scouted.board else myBoard()
		view:Show(board, if you then you.bench else {}, viewer, not replayer:Active())
		world:Highlight(nil)
		local s = selection
		if s.kind == "unit" then
			local u, where = findUnit(s.id)
			if u == nil then
				selection = { kind = "none" }
			elseif where == "bench" then
				world:Highlight({ kind = "Bench", slot = u.x }, Style.GOLD)
			elseif not replayer:Active() and not scouted then
				world:Highlight({ kind = "Board", x = u.x, y = u.y }, Style.GOLD)
			end
		end
		if traitLit then
			view:Light(traitSet(traitLit), Color3.fromRGB(255, 236, 170))
		end
		-- An open tooltip follows the state (a sold unit's tooltip closes; numbers update).
		local h = hovered
		if h and tooltip:Owner() == h.key and h.where ~= "fight" then
			local u: any = nil
			local list: { any } = if h.where == "scout" then shownBoard() else myBoard()
			for _, su in list do
				if su.id == h.unit.id then
					u = su
				end
			end
			if u == nil and h.where == "bench" and you then
				for _, bu in you.bench do
					if bu.id == h.unit.id then
						u = bu
					end
				end
			end
			if u == nil then
				tooltip:Unpin()
				hovered = nil
			else
				h.unit = u
				tooltip:Refresh(h.key, unitTip(h))
			end
		end
	end

	-- ---- Hover over 3D units (mouse) ----
	local function setHover(h: Hovered?)
		local old = hovered
		if (old and old.key) == (h and h.key) then
			if h and old then
				old.fight = h.fight
				old.feet = h.feet
			end
			return
		end
		hovered = h
		hoverToken += 1
		local token = hoverToken
		if old then
			tooltip:Hide(old.key)
		end
		if h then
			task.delay(HOVER_DELAY, function()
				if token == hoverToken and hovered == h then
					showUnit(h)
				end
			end)
		end
	end

	-- ---- Frame loop ----
	RunService.RenderStepped:Connect(function()
		replayer:Step()
		recap.Tick(replayer:Clock())
		if match then
			local tps = if rulesView then rulesView.ticksPerSecond else 30
			local left = math.max(0, match.ticksLeft - (os.clock() - stateAt) * tps)
			local total = math.max(1, match.phaseTicks or match.ticksLeft)
			stage.Tick(left / tps, left / total)
			shop.Tick(left / tps)
		end
		if
			UserInputService.PreferredInput ~= Enum.PreferredInput.Touch
			and not items.Dragging()
			and not draggingUnit
		then
			local point = UserInputService:GetMouseLocation()
			if overGui(point) or planner.IsOpen() or settings.IsOpen() then
				setHover(nil)
			else
				setHover(unitUnder(point))
			end
			local h = hovered
			if h and h.where == "fight" and tooltip:Owner() == h.key then
				local now = unitUnder(point)
				if now and now.key == h.key and now.fight and h.fight and now.fight.hp ~= h.fight.hp then
					h.fight = now.fight
					tooltip:Refresh(h.key, unitTip(h))
				end
			end
		end
	end)

	-- ---- Hotkeys ----
	local function pointerUnit(): Hovered?
		local h = hovered
		if h and (h.where == "board" or h.where == "bench") then
			return h
		end
		return nil
	end
	local function hotkeysLive(): boolean
		return not settings.IsOpen() and not planner.IsOpen() and you ~= nil
	end
	Hotkeys.Start(player:WaitForChild("PlayerScripts"), {
		Reroll = function()
			if hotkeysLive() then
				Net.Send({ t = "reroll" })
			end
		end,
		BuyXp = function()
			if hotkeysLive() then
				Net.Send({ t = "buy_xp" })
			end
		end,
		Sell = function()
			local h = pointerUnit()
			if hotkeysLive() and h and not h.unit.plant and (h.where == "bench" or boardOpen()) then
				Net.Send({ t = "sell", unit = h.unit.id })
				setHover(nil)
				tooltip:Unpin()
			end
		end,
		Move = function()
			local h = pointerUnit()
			if not hotkeysLive() or h == nil or not boardOpen() then
				return
			end
			local u = h.unit
			if h.where == "board" then
				for slot = 0, (rulesView and rulesView.benchSlots or 9) - 1 do
					if benchUnitAt(slot) == nil then
						Net.Send({ t = "move", unit = u.id, location = "Bench", x = slot, y = 0 })
						return
					end
				end
				say("Your bench is full", Style.BAD)
			else
				local def = Atoms.Champion(u.champion)
				local melee = def ~= nil and (def.range or 1) <= 1
				local rows: { number } = if melee then { 3, 2, 1, 0 } else { 0, 1, 2, 3 }
				for _, y in rows do
					for _, x in { 3, 2, 4, 1, 5, 0, 6 } do
						if boardUnitAt(myBoard(), x, y) == nil then
							Net.Send({ t = "move", unit = u.id, location = "Board", x = x, y = y })
							return
						end
					end
				end
			end
		end,
		Home = function()
			if scouting() then
				scout(seat)
			end
		end,
	})

	-- ---- Mouse / touch on the board ----
	DragDrop.Start(world, view, {
		unitAt = function(spot: Arena.Spot): number?
			if you == nil or scouting() then
				return nil
			end
			if spot.kind == "Bench" then
				local u = benchUnitAt(spot.slot)
				return if u then u.id else nil
			end
			if viewer ~= "A" or replayer:Active() then
				return nil
			end
			local u = boardUnitAt(myBoard(), spot.x, spot.y)
			return if u then u.id else nil
		end,
		canDrop = function(_unit: number, from: Arena.Spot, to: Arena.Spot): boolean
			if to.kind == "Bench" then
				return from.kind == "Bench" or boardOpen()
			end
			if not boardOpen() or to.y > 3 then
				return false
			end
			if from.kind == "Bench" and boardUnitAt(myBoard(), to.x, to.y) == nil then
				local mine = me()
				return mine ~= nil and you ~= nil and fieldedSlots(mine.board) < you.level
			end
			return true
		end,
		overShop = function(point: Vector2): boolean
			return shop.Contains(point)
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
			local point = UserInputService:GetMouseLocation()
			local s = selection
			local unit: any = nil
			local location, x, y = "Board", 0, 0
			if spot and spot.kind == "Bench" then
				unit = benchUnitAt(spot.slot)
				location, x, y = "Bench", spot.slot, 0
			elseif spot and spot.kind == "Board" and spot.y <= 3 and not replayer:Active() and viewer == "A" then
				unit = boardUnitAt(shownBoard(), spot.x, spot.y)
				location, x, y = "Board", spot.x, spot.y
			end
			if scouting() then
				local h = unitUnder(point)
				if h then
					hovered = h
					showUnit(h, true)
				else
					tooltip:Unpin()
				end
				return
			end
			if s.kind == "item" then
				if unit then
					Net.Send({ t = "equip", unit = unit.id, item = s.id })
				end
				choose({ kind = "none" })
			elseif s.kind == "unit" and spot then
				if not (unit and unit.id == s.id) then
					Net.Send({ t = "move", unit = s.id, location = location, x = x, y = y })
				end
				choose({ kind = "none" })
				tooltip:Unpin()
			elseif unit then
				choose({ kind = "unit", id = unit.id })
				local h: Hovered = unitUnder(point)
					or {
						key = `unit:{unit.id}`,
						where = if location == "Bench" then "bench" else "board",
						unit = unit,
						feet = if location == "Bench" then Arena.BenchPosition(x, viewer) else Arena.HexPosition(x, y),
					}
				hovered = h
				showUnit(h, true)
			else
				local h = unitUnder(point)
				if h and h.where == "fight" then
					hovered = h
					showUnit(h, true)
				else
					tooltip:Unpin()
					if s.kind ~= "none" then
						choose({ kind = "none" })
					end
				end
			end
		end,
		onDragChanged = function(dragging: boolean, overShop: boolean, unit: number?)
			local value: number? = nil
			if unit then
				local u = findUnit(unit)
				local def = if u then Data.champions[u.champion] else nil
				value = if u and u.plant then nil elseif def then PlayerState.SellValue(def.cost, u.star) else 0
				tooltip:Unpin()
				setHover(nil)
			end
			if draggingUnit ~= dragging then
				draggingUnit = dragging
				countLabel.Visible = dragging
				world:ShowGrid(dragging)
			end
			shop.SetSelling(dragging, overShop, value)
		end,
	})

	-- Right-click pins a unit's tooltip.
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or input.UserInputType ~= Enum.UserInputType.MouseButton2 then
			return
		end
		local point = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
		if overGui(point) then
			return
		end
		local h = unitUnder(point)
		if h then
			hovered = h
			showUnit(h, true)
		else
			tooltip:Unpin()
		end
	end)

	planner.Changed(function()
		render()
	end)

	-- ---- Messages ----
	Net.OnMessage(function(msg: any)
		if type(msg) ~= "table" then
			return
		end
		if msg.t == "welcome" then
			seat = msg.seat
			rulesView = msg.rules
			endScreen.Visible = false
			scoutSeat = 0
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
			scoutSeat = 0
			viewer = if msg.fight.away == seat then "B" else "A"
			world:SetViewer(viewer)
			Camera.Point(viewer)
			replayer:Play(msg.log, viewer)
			recap.Load(msg.log, viewer)
			tooltip:Unpin()
			render()
		elseif msg.t == "refused" then
			say(`Can't do that: {msg.code}`, Style.BAD)
		elseif msg.t == "notice" then
			local n = msg.notice
			if n.kind == "Damaged" then
				say(`You lost {n.amount} Health  ·  {n.health} left`, Style.BAD)
			elseif n.kind == "Eliminated" then
				local p = playerOf(n.seat)
				local who = if n.seat == seat then "You are" else `{if p then p.name else `Seat {n.seat}`} is`
				say(`{who} out  ·  #{n.placement}`, Style.DIM)
			elseif n.kind == "Drop" then
				local parts: { string } = {}
				if n.gold > 0 then
					table.insert(parts, Style.Paint(`{n.gold} gold`, Style.GOLD))
				end
				if n.champion > 0 then
					local def = Data.champions[n.champion]
					table.insert(parts, if def then def.name else "?")
				end
				if n.item > 0 then
					table.insert(parts, Data.items[n.item].name)
				end
				say(`Loot: {table.concat(parts, ", ")}`, Style.GOLD)
			elseif n.kind == "LevelUp" then
				say(`Level {n.level}: you can field {n.level} units`, Style.XP)
			elseif n.kind == "StarUp" then
				say(`{Data.champions[n.champion].name} is now {Atoms.Stars(n.star)}`, Style.GOLD)
			end
		elseif msg.t == "match_over" then
			for _, c in endScreen:GetChildren() do
				if c:IsA("GuiObject") then
					c:Destroy()
				end
			end
			local headline = if msg.placement == 1
				then "VICTORY"
				elseif msg.placement > 0 then `#{msg.placement}`
				else "MATCH OVER"
			Style.Text(headline, 56, {
				LayoutOrder = 1,
				FontFace = Style.DISPLAY_BOLD,
				TextColor3 = if msg.placement == 1 then Style.GOLD else Style.TEXT,
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, 0, 0, 64),
				Parent = endScreen,
			})
			local standings: { any } = if match then table.clone(match.players) else {}
			table.sort(standings, function(a: any, b: any): boolean
				local pa = if a.alive then 1 else a.placement
				local pb = if b.alive then 1 else b.placement
				if pa ~= pb then
					return pa < pb
				end
				return a.seat < b.seat
			end)
			for i, p in standings do
				local place = if p.alive then 1 else p.placement
				local row = Style.new("Frame", {
					LayoutOrder = 10 + i,
					Size = UDim2.new(1, 0, 0, 38),
					BackgroundColor3 = if p.seat == seat then Color3.fromRGB(60, 48, 22) else Style.PANEL_HI,
					Parent = endScreen,
				}, { Style.corner(6) })
				Style.Text(`#{place}`, 22, {
					FontFace = Style.DISPLAY_BOLD,
					TextColor3 = if place == 1 then Style.GOLD else Style.TEXT,
					Position = UDim2.fromOffset(14, 0),
					Size = UDim2.new(0, 60, 1, 0),
					Parent = row,
				})
				Style.Text(p.name, 18, {
					FontFace = Style.BODY_HEAVY,
					Position = UDim2.fromOffset(74, 0),
					Size = UDim2.new(1, -90, 1, 0),
					Parent = row,
				})
			end
			Style.Text("A new match starts in 15 s", 15, {
				LayoutOrder = 99,
				TextColor3 = Style.FAINT,
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = endScreen,
			})
			endScreen.Visible = true
		end
	end)

	Net.Send({ t = "sync" })
end

return App
