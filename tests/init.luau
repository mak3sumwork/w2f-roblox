--!strict
-- Run all: `lune run tests`. One file: `lune run tests -- isolation`.
local process = require("@lune/process")
local Check = require("@self/check")

local suites: { [string]: () -> () } = {
	isolation = require("@self/isolation"),
	data = require("@self/data"),
	fixed = require("@self/fixed"),
	rng = require("@self/rng"),
	hex = require("@self/hex"),
}
local order = { "isolation", "data", "fixed", "rng", "hex" }

local filter = process.args[1]
for _, name in order do
	if filter == nil or filter == name then
		suites[name]()
	end
end

local passed, failed = Check.totals()
print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
