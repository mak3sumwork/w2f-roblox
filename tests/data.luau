--!strict
local Check = require("./check")
local Data = require("../src/Shared/Data")

return function()
	Check.truthy(type(Data.champions) == "table", "Data.champions is a table")
	Check.truthy(type(Data.traits) == "table", "Data.traits is a table")
	Check.truthy(type(Data.items) == "table", "Data.items is a table")
end
