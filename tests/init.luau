--!strict
-- Run all: `lune run tests`. One file: `lune run tests isolation` (no `--`).
local process = require("@lune/process")
local Check = require("@self/check")

local suites: { [string]: () -> () } = {
	isolation = require("@self/isolation"),
	data = require("@self/data"),
	fixed = require("@self/fixed"),
	rng = require("@self/rng"),
	hex = require("@self/hex"),
	hex_layout = require("@self/hex_layout"),
	validate = require("@self/validate"),
	unit = require("@self/unit"),
	targeting = require("@self/targeting"),
	damage = require("@self/damage"),
	combat = require("@self/combat"),
	abilities = require("@self/abilities"),
	roster_r7 = require("@self/roster_r7"),
	fuzz = require("@self/fuzz"),
	golden = require("@self/golden"),
	match_config = require("@self/match_config"),
	pool = require("@self/pool"),
	roster = require("@self/roster"),
	shop = require("@self/shop"),
	player = require("@self/player"),
	match = require("@self/match"),
	traits = require("@self/traits"),
	items = require("@self/items"),
	items_r7 = require("@self/items_r7"),
	origins = require("@self/origins"),
	origins_match = require("@self/origins_match"),
	contracts = require("@self/contracts"),
	bot = require("@self/bot"),
	protocol = require("@self/protocol"),
	views = require("@self/views"),
	session = require("@self/session"),
	replay_timing = require("@self/replay_timing"),
	coach = require("@self/coach"),
	unit_stats = require("@self/unit_stats"),
}
local order = {
	"isolation",
	"data",
	"fixed",
	"rng",
	"hex",
	"hex_layout",
	"validate",
	"unit",
	"targeting",
	"damage",
	"combat",
	"abilities",
	"roster_r7",
	"fuzz",
	"golden",
	"match_config",
	"pool",
	"roster",
	"shop",
	"player",
	"match",
	"traits",
	"items",
	"items_r7",
	"origins",
	"origins_match",
	"contracts",
	"bot",
	"protocol",
	"views",
	"session",
	"replay_timing",
	"coach",
	"unit_stats",
}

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
