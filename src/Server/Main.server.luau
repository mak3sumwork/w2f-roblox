--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("Data"))

print(`[W2F server] loaded {#Data.championIds} champions, {#Data.traitNames} traits`)
