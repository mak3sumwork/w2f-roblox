--!strict
-- How units and spells LOOK (client only, never rules). Colours per trait (a spell takes its caster's first trait colour, so
-- a cast reads by who threw it) and the art slots of every unit, copied from `docs/units/<unit>.md`. A unit with no entry,
-- or whose model is not in `ReplicatedStorage.Assets.Units`, is drawn as the placeholder. Animation and sound ids are
-- uploaded under the ONE asset owner (docs/DECISIONS.md), else they never load.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))

export type UnitLook = {
	model: string?, -- name of a Model in ReplicatedStorage.Assets.Units
	yaw: number?, -- degrees to turn the model so it faces -Z (Roblox forward)
	idle: string?,
	walk: string?,
	attack: string?,
	cast: string?,
	castMoment: number?, -- seconds into the cast animation where the spell goes off
	castSound: string?,
	impactSound: string?,
	attackSound: string?,
}

local Look = {}

local TRAIT_COLOR: { [string]: Color3 } = {
	Assassin = Color3.fromRGB(190, 60, 230),
	Bastion = Color3.fromRGB(120, 170, 255),
	Bruiser = Color3.fromRGB(230, 110, 60),
	Duelist = Color3.fromRGB(240, 230, 120),
	Marksman = Color3.fromRGB(90, 230, 160),
	Mystic = Color3.fromRGB(110, 230, 255),
	Sorcerer = Color3.fromRGB(200, 120, 255),
	Helios = Color3.fromRGB(255, 190, 60),
	Selini = Color3.fromRGB(170, 190, 255),
	Phaisa = Color3.fromRGB(150, 70, 210),
	Coregons = Color3.fromRGB(150, 200, 120),
	Hexagon = Color3.fromRGB(60, 220, 230),
	Najmi = Color3.fromRGB(255, 130, 200),
	Nature = Color3.fromRGB(80, 190, 80),
	Omnilium = Color3.fromRGB(245, 240, 215),
	["Blade Brothers"] = Color3.fromRGB(200, 210, 240),
	Hexa = Color3.fromRGB(255, 120, 60),
}
Look.TRAIT_COLOR = TRAIT_COLOR
Look.NEUTRAL = Color3.fromRGB(220, 220, 230)

-- Filled from docs/units/<unit>.md as the art arrives (key = champion name).
local UNITS: { [string]: UnitLook } = {}
Look.UNITS = UNITS

local function def(champion: number): any
	return Data.champions[champion] or Data.monsters[champion] or Data.specials[champion]
end

-- The spell / element colour of a champion (monsters and trait-less units are neutral).
function Look.Color(champion: number): Color3
	local d = def(champion)
	local traits: { string } = if d and d.traits then d.traits else {}
	return if traits[1] then TRAIT_COLOR[traits[1]] or Look.NEUTRAL else Look.NEUTRAL
end

function Look.Unit(champion: number): UnitLook?
	local d = def(champion)
	return if d then UNITS[d.name] else nil
end

return Look
