--!strict
-- src/Shared must stay pure Luau: no Roblox globals, no wall-clock time, no math.random.
local fs = require("@lune/fs")
local Check = require("./check")

local FORBIDDEN = {
	{ "game", "%f[%w_]game%f[^%w_]" },
	{ "workspace", "%f[%w_]workspace%f[^%w_]" },
	{ "Instance", "%f[%w_]Instance%f[^%w_]" },
	{ "task.", "%f[%w_]task%." },
	{ "Random.", "%f[%w_]Random%." },
	{ "math.random", "math%.random" },
	{ "tick(", "%f[%w_]tick%(" },
	{ "os.clock", "os%.clock" },
	{ "Vector3", "Vector3" },
	{ "CFrame", "CFrame" },
}

local function walk(dir: string, out: { string })
	for _, name in fs.readDir(dir) do
		local path = `{dir}/{name}`
		if fs.isDir(path) then
			walk(path, out)
		elseif name:match("%.luau?$") then
			table.insert(out, path)
		end
	end
end

local files: { string } = {}
walk("src/Shared", files)

return function()
	for _, path in files do
		local source = fs.readFile(path)
		for _, rule in FORBIDDEN do
			Check.equal(source:find(rule[2]), nil, `{path} uses forbidden '{rule[1]}'`)
		end
	end
end
